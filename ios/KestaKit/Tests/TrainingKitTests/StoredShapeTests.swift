import Foundation
import Testing
@testable import TrainingKit

// What athletes already have on their iPhones and in their accounts must stay readable. The
// fixture below is frozen: never edit it to make a test pass. A new field in one of these types
// must be optional, or the file needs a new version and a way to read this one.
@Suite("Saved training stays readable")
struct StoredShapeTests {
    /// The parts of the plan file whose types live in TrainingKit, read as the app reads them.
    struct Saved: Decodable {
        var profile: AthleteProfile
        var block: TrainingBlock
        var notes: [PlanNote]
        var history: [Session]
        var lastAdjustment: PlanAdjustment
        var fitnessHistory: [FitnessEstimate]
        var workouts: [CustomWorkout]

        struct Session: Decodable {
            var record: SessionRecord
            var adjustment: PlanAdjustment?
        }
    }

    @Test("The first version of the plan file still loads whole")
    func firstVersion() throws {
        let saved = try JSONDecoder().decode(Saved.self, from: Data(Self.version1.utf8))
        #expect(saved.profile.modes == [.outdoorRun, .rower])
        #expect(saved.profile.hrMax?.value == 188)
        #expect(saved.block.revision == 3)
        #expect(saved.block.sessions.count == 2)
        #expect(saved.block.sessions.first?.status == .completed)
        #expect(saved.block.sessions.last?.benchmark == .cooper12Minute)
        #expect(saved.block.startingFitness.source == .appleHealth)
        #expect(saved.notes == [.intensityCappedForHealth])
        #expect(saved.history.first?.record.plannedSessionID == saved.block.sessions.first?.id)
        #expect(saved.history.first?.record.steps.count == 2)
        #expect(saved.history.first?.adjustment?.kind == .fewerReps(from: 4, to: 3))
        #expect(saved.fitnessHistory.map(\.source) == [.appleHealth, .benchmark(.cooper12Minute)])
        #expect(saved.workouts.first?.name == "Hills")
    }

    @Test("One session that can't be read costs only itself")
    func oneBadSession() throws {
        var object = try #require(try JSONSerialization.jsonObject(with: Data(Self.version1.utf8)) as? [String: Any])
        let history = try #require(object["history"] as? [Any])
        object["history"] = [["record": ["id": "broken"]]] + history + ["nonsense", 4, NSNull()]
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Saved.self, from: data) }

        struct Salvaged: Decodable {
            var history: LossyList<Saved.Session>
            var workouts: LossyList<CustomWorkout>
            var profile: Lossy<AthleteProfile>
        }
        let salvaged = try JSONDecoder().decode(Salvaged.self, from: data)
        #expect(salvaged.history.elements.count == 1)
        #expect(salvaged.history.skipped == 4)
        #expect(salvaged.workouts.elements.count == 1)
        #expect(salvaged.workouts.skipped == 0)
        #expect(salvaged.profile.value != nil)
    }

    @Test("A list that isn't one reads as empty")
    func notAList() throws {
        let list = try JSONDecoder().decode([String: LossyList<Int>].self, from: Data(#"{"a": {"b": 1}, "c": [1, "x", 3]}"#.utf8))
        #expect(list["a"]?.elements == [])
        #expect(list["a"]?.skipped == 1)
        #expect(list["c"]?.elements == [1, 3])
        #expect(list["c"]?.skipped == 1)
    }

    /// The account refuses a document with a field its rules don't list. When this fails, add the
    /// new field to firebase/firestore.rules too, and deploy the rules before the app.
    @Test("The account's rules know every field")
    func fields() throws {
        #expect(try Self.fields(of: AthleteProfile.self, in: "profile") == ["availability", "birthYear", "current", "eventDate", "eventGoal", "goal", "health", "heightCm", "hrMax", "hrRest", "modes", "sex", "weightKg"])
        #expect(try Self.fields(of: TrainingBlock.self, in: "block") == ["easyOnlyUntil", "goal", "id", "level", "revision", "startDate", "startingFitness", "targetVO2Max", "weeks"])
        #expect(try Self.fields(of: SessionRecord.self, in: "history") == ["adaptations", "archetype", "distanceMeters", "endedAt", "endedEarly", "heartRate", "heartRateProvenance", "id", "mode", "planned", "plannedSessionID", "rating", "startedAt", "steps"])
        #expect(try Self.fields(of: CustomWorkout.self, in: "workouts") == ["coolDownMinutes", "id", "main", "mode", "name", "updatedAt", "warmUpMinutes"])
        #expect(try Self.fields(of: FitnessEstimate.self, in: "fitnessHistory") == ["measuredAt", "source", "vo2Max"])
    }

    /// Every stored property of a type, optionals included: Mirror sees the ones an encoder skips.
    private static func fields<Value>(of type: Value.Type, in key: String) throws -> [String] {
        let saved = try JSONDecoder().decode(Saved.self, from: Data(version1.utf8))
        let value: Any = switch key {
        case "profile": saved.profile
        case "block": saved.block
        case "history": try #require(saved.history.first?.record)
        case "workouts": try #require(saved.workouts.first)
        default: try #require(saved.fitnessHistory.first)
        }
        return Mirror(reflecting: try #require(value as? Value)).children.compactMap(\.label).sorted()
    }

    static let version1 = #"""
    {"block":{"goal":"trainForEvent",
    "id":"00000000-0000-4000-8000-000000000001",
    "level":1,
    "revision":3,
    "startDate":812260800,
    "startingFitness":{"measuredAt":812001600,"source":{"appleHealth":{}},"vo2Max":41.5},
    "targetVO2Max":44,
    "weeks":[{"index":0,"isLighter":false,"phase":"base","sessions":[{"archetype":"longAerobic","date":812260800,"id":"00000000-0000-4000-8000-000000000002","mode":"rower","status":"completed","structure":{"blocks":[{"step":{"_0":{"effort":2,"measure":{"time":{"seconds":600}},"role":"warmUp"}}},{"repeated":{"blocks":[{"step":{"_0":{"effort":5,"measure":{"time":{"seconds":240}},"role":"work"}}}],"count":4,"restBetween":{"effort":2,"measure":{"time":{"seconds":180}},"role":"recovery"}}},{"step":{"_0":{"effort":2,"measure":{"time":{"seconds":300}},"role":"coolDown"}}}]}},{"archetype":"benchmark","benchmark":"cooper12Minute","date":812433600,"id":"00000000-0000-4000-8000-000000000003","mode":"outdoorRun","status":"planned","structure":{"blocks":[{"step":{"_0":{"effort":2,"measure":{"time":{"seconds":600}},"role":"warmUp"}}},{"step":{"_0":{"effort":4,"measure":{"time":{"seconds":720}},"role":"work"}}},{"step":{"_0":{"effort":2,"measure":{"time":{"seconds":300}},"role":"coolDown"}}}]}}]}]},
    "fitnessHistory":[{"measuredAt":812001600,"source":{"appleHealth":{}},"vo2Max":41.5},
    {"measuredAt":812494080,"source":{"benchmark":{"_0":"cooper12Minute"}},"vo2Max":43.25}],
    "history":[{"adjustment":{"kind":{"fewerReps":{"from":4,"to":3}},"rating":"tooHard","sessionDate":812433600,"sessionID":"00000000-0000-4000-8000-000000000003"},"note":"Steady work.","record":{"adaptations":[{"atSecond":700,"change":{"shortenReps":{"percent":25}},"line":"Shorter reps from here.","trigger":"heartRateHigh"}],"archetype":"longAerobic","distanceMeters":4200.5,"endedAt":812323872,"endedEarly":true,"heartRate":[118,121,0,140],"heartRateProvenance":{"measured":{"source":"Apple Watch"}},"id":"00000000-0000-4000-8000-000000000004","mode":"rower","planned":{"blocks":[{"step":{"_0":{"effort":2,"measure":{"time":{"seconds":600}},"role":"warmUp"}}},{"repeated":{"blocks":[{"step":{"_0":{"effort":5,"measure":{"time":{"seconds":240}},"role":"work"}}}],"count":4,"restBetween":{"effort":2,"measure":{"time":{"seconds":180}},"role":"recovery"}}},{"step":{"_0":{"effort":2,"measure":{"time":{"seconds":300}},"role":"coolDown"}}}]},"plannedSessionID":"00000000-0000-4000-8000-000000000002","rating":"tooHard","startedAt":812321280,"steps":[{"actualSeconds":600,"averageHeartRate":121,"effort":2,"peakHeartRate":133,"plannedSeconds":600,"role":"warmUp","skipped":false},{"actualSeconds":180,"effort":5,"plannedSeconds":240,"role":"work","skipped":true}]}}],
    "lastAdjustment":{"kind":{"fewerReps":{"from":4,"to":3}},"rating":"tooHard","sessionDate":812433600,"sessionID":"00000000-0000-4000-8000-000000000003"},
    "notes":[{"intensityCappedForHealth":{}}],
    "profile":{"availability":{"longDay":7,"maxSessionMinutes":90,"sessionsPerWeek":4,"weekdays":[3,4,6,7,1,5,2]},
    "birthYear":1990,
    "current":{"sessionsPerWeek":3,"typicalMinutes":40,"usualEffort":"moderate"},
    "eventDate":818308800,
    "eventGoal":"10 km under 50 minutes",
    "goal":"trainForEvent",
    "health":{"chestPain":false,"clearedByDoctor":false,"dizziness":false,"heartCondition":false,"injury":true,"pregnancy":false},
    "heightCm":168,
    "hrMax":{"provenance":{"measured":{"source":"Apple Health"}},"recordedAt":812001600,"value":188},
    "hrRest":{"provenance":{"estimated":{"method":"answers"}},"recordedAt":812001600,"value":54},
    "modes":["outdoorRun","rower"],
    "sex":"female",
    "weightKg":62},
    "syncedBlockID":"00000000-0000-4000-8000-000000000001",
    "workouts":[{"coolDownMinutes":5,"id":"00000000-0000-4000-8000-000000000005","main":{"intervals":{"_0":{"recoveryEffort":2,"recoverySeconds":120,"reps":6,"setRestSeconds":180,"sets":1,"workEffort":4,"workSeconds":90}}},"mode":"outdoorRun","name":"Hills","updatedAt":812347200,"warmUpMinutes":10}]}
    """#
}
