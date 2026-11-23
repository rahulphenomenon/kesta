import Foundation
import Testing
import TrainingKit
@testable import CoachKit

@Suite("Block outline")
struct BlockOutlineTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// Monday, 23 November 2026, 00:00 UTC.
    static let start = Date(timeIntervalSince1970: 1_795_392_000)

    static func frame(sessions: Int, minutes: Int, effort: UsualEffort, goal: TrainingGoal = .getFitter) -> PlanFrame {
        let profile = AthleteProfile(
            goal: goal,
            modes: [.indoorBike],
            current: CurrentTraining(sessionsPerWeek: sessions, typicalMinutes: minutes, usualEffort: effort),
            birthYear: 1990,
            sex: .female,
            weightKg: 62,
            heightCm: 168,
            availability: Availability(weekdays: [2, 3, 4, 5, 6, 7, 1], maxSessionMinutes: 60),
            health: HealthScreen(),
            eventDate: goal == .trainForEvent ? start.addingTimeInterval(70 * 86_400) : nil
        )
        return RuleBasedPlanner(calendar: calendar).frame(for: profile, startingOn: start)
    }

    static let beginner = frame(sessions: 0, minutes: 0, effort: .easy)
    static let intermediate = frame(sessions: 3, minutes: 40, effort: .moderate)
    static let advanced = frame(sessions: 5, minutes: 60, effort: .hard, goal: .trainForEvent)

    static let fit = "That builds your endurance first, then sharpens it on the days you have."

    @Test("A valid outline becomes guidance unchanged")
    func valid() {
        let frame = Self.intermediate
        let slots = [
            SlotGuidance(base: .norwegian4x4, build: .longIntervals, peak: .shortIntervals),
            SlotGuidance(base: .longIntervals, build: .shortIntervals, peak: .shortIntervals),
        ]
        let outline = BlockOutline.validated(slots: slots, easyGrowth: .gradual, fit: Self.fit, frame: frame)
        #expect(outline.replacedChoices == 0)
        #expect(outline.guidance?.hardSlots == slots)
        #expect(outline.guidance?.easyMinutes.count == frame.weeks.count)
        #expect(outline.reason == "You start with four-minute efforts and longer efforts, then bring in short, sharp repeats, and make those the focus at the end. That builds your endurance first, then sharpens it on the days you have.")
    }

    @Test("Disallowed types and bad sentences are replaced by the rules, and the reason matches what stands")
    func repaired() {
        let frame = Self.intermediate
        let good = frame.defaults.hardSlots

        // A missing slot comes from the rules; an extra one is ignored.
        let short = BlockOutline.validated(slots: Array(good.prefix(1)), easyGrowth: .hold, fit: Self.fit, frame: frame)
        #expect(short.guidance?.hardSlots == good)
        #expect(short.replacedChoices == 1)
        let long = BlockOutline.validated(slots: good + good, easyGrowth: .hold, fit: Self.fit, frame: frame)
        #expect(long.guidance?.hardSlots == good)
        #expect(long.replacedChoices == 0)

        // Advanced-only work for an intermediate athlete is replaced phase by phase.
        let advancedOnly = [SlotGuidance(base: .ronnestad30_15, build: .ronnestad30_15, peak: .ronnestad30_15), good[1]]
        let repaired = BlockOutline.validated(slots: advancedOnly, easyGrowth: .hold, fit: Self.fit, frame: frame)
        #expect(repaired.guidance?.hardSlots == good)
        #expect(repaired.replacedChoices == 3)
        #expect(!repaired.reason.contains("very short repeats"))

        // Sentences that break the copy rules give way to the standard one.
        for fit in ["You will gain 5 points in 10 weeks.", "Great plan! Let's go.", "One. Two.", "You build strength each week.", "Rowing builds endurance for your race."] {
            let outline = BlockOutline.validated(slots: good, easyGrowth: .hold, fit: fit, frame: frame)
            #expect(outline.reason.hasSuffix(CoachTemplates.planFit))
            #expect(outline.replacedChoices == 1)
        }
    }

    @Test("The prompt lists only allowed types and asks for the exact slot count", arguments: [beginner, intermediate, advanced])
    func prompt(_ frame: PlanFrame) {
        let prompt = PromptLibrary.outlineBlock(frame)
        #expect(prompt.text.contains(frame.hardSessionsPerWeek > 0 ? "\(frame.hardSessionsPerWeek) of them hard" : "no hard sessions"))
        for type in HardTypeOutput.allCases {
            let allowedSomewhere = frame.options.values.contains { $0.contains(type.archetype) }
            #expect(prompt.text.contains("- \(type.rawValue):") == allowedSomewhere)
        }
        // A size proxy for the on-device context: about four characters a token, so this stays
        // well under 1,000 tokens before the schema.
        #expect(prompt.instructions.count + prompt.text.count < 3_200)
    }

    @Test("The rules-only explanation describes the default plan")
    func rulesOnly() {
        #expect(BlockOutline.rulesOnly(frame: Self.beginner).reason == "Your hard sessions are four-minute efforts, adding repeats as you adapt. Every session fits the days and time you have.")
    }

    @Test("Every allowed choice maps back to an archetype the rules know")
    func mapping() {
        for type in HardTypeOutput.allCases {
            #expect(Archetype.allCases.contains(type.archetype))
            #expect(type.archetype.isHard)
        }
    }
}
