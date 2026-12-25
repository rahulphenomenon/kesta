import CoachKit
import Foundation
import Observation
import TrainingKit

/// One thing Coach Kai asks in onboarding, roughly in the order of the conversation. Some only
/// follow certain answers (the event date, a fitness test's result, measured heart rates). The
/// raw values are kept in `OnboardingDraft`, so they don't change.
enum OnboardingQuestion: String, Hashable, Codable {
    /// The opening's "Let's go".
    case start
    /// Asked first: Kesta is for adults, so nobody younger is asked anything else.
    case birthYear
    /// Whether this year's birthday has been, only for someone turning 18 this year.
    case birthday
    /// Not a question: where the conversation ends for someone under 18.
    case tooYoung
    case goal
    case eventDate
    /// The event's goal, typed in the athlete's words, or skipped.
    case eventGoal
    case machines
    case appleHealth
    case fitness
    case cooperDistance
    case mileTime
    case labValue
    case height
    case weight
    case sex
    case knowsHeartRates
    case heartRates
    case schedule
    case longestSession
    case longDay
    case safety
    /// Whether Google Gemini may coach, asked once, before anything could be sent.
    case cloudCoaching
    /// The plan is in: "Start training".
    case finish

    /// Answered by typing numbers in the composer.
    var isNumeric: Bool {
        switch self {
        case .cooperDistance, .mileTime, .labValue, .birthYear, .height, .weight, .heartRates: true
        default: false
        }
    }
}

/// One message in the onboarding thread.
struct OnboardingMessage: Identifiable, Equatable {
    enum Content: Equatable {
        /// Words, with the path that wrote them when a model did.
        case text(String, source: CoachSource? = nil)
        /// The picture Kai sends in the opening: how the training works, at a glance.
        case approach
        /// What Apple Health shares with Kesta.
        case healthInfo
        /// What cloud coaching sends to Google Gemini, and what it doesn't.
        case cloudInfo
        /// The finished plan.
        case plan
        /// Kai saying it will start from Apple Health's VO2 max, with a way to give another.
        case healthFitness(String)
    }

    let id: Int
    let side: ChatSide
    let content: Content
    /// For the athlete's answers: the question answered, so tapping it changes the answer.
    var answers: OnboardingQuestion?
}

/// Runs the onboarding conversation: Kai's messages arrive one after another, each question
/// opens the right answer in the composer, and each answer is said back as the athlete's
/// bubble. The answers themselves live in `OnboardingModel`, which builds the plan; this only
/// decides what is said and when. Every line is written here, by code, never by a model.
@MainActor
@Observable
final class OnboardingChat {
    let model: OnboardingModel
    private(set) var messages: [OnboardingMessage] = []
    /// Kai is writing: the typing indicator shows.
    private(set) var isTyping = false
    /// The question whose answer the composer shows, once Kai has finished asking it.
    private(set) var prompt: OnboardingQuestion?
    /// The question Kai is in the middle of asking.
    private(set) var asking: OnboardingQuestion?
    /// The plan is being built, or is built: earlier answers can't change any more.
    private(set) var isBuilding = false
    /// Apple Health's sheet is up, or its answers are being read.
    private(set) var isReadingHealth = false
    /// Counts the athlete's answers, for haptics.
    private(set) var answerCount = 0
    let startedAt: Date
    /// Called with each question as Kai asks it.
    var onMilestone: ((OnboardingQuestion) -> Void)?
    /// Called with the answer to the cloud coaching question.
    var onCloudAnswer: ((_ allowed: Bool) -> Void)?

    private struct Turn {
        let question: OnboardingQuestion
        /// Where the answer's bubble sits in `messages`.
        let answerIndex: Int
    }

    private var history: [Turn] = []
    private var nextID = 0
    private var script: Task<Void, Never>?
    private let health: HealthService
    private let preferences: Preferences
    private let coach: any Coach
    /// Where the answers so far are kept. `nil` keeps nothing: previews, and changing the setup
    /// of a plan that's already there.
    private let drafts: OnboardingDraftStore?
    /// Shorter pauses, for previews.
    private let pace: Double
    /// The athlete asked Kai to get to the point: what's left to say arrives at once.
    private var isHurried = false

    init(model: OnboardingModel = OnboardingModel(), health: HealthService, preferences: Preferences, coach: any Coach, drafts: OnboardingDraftStore? = nil, pace: Double = 1) {
        self.drafts = drafts
        self.model = model
        self.health = health
        self.preferences = preferences
        self.coach = coach
        self.pace = pace
        startedAt = model.now()
    }

    /// The app was here before this version, with a plan that didn't come along. Kai says so.
    var followsEarlierVersion = false

    var healthAvailable: Bool { health.isAvailable }
    /// There's already a plan, and this changes the setup it's built from.
    var isChangingSetup: Bool { model.setup != nil }

    // MARK: - The conversation

    /// Kai's opening, once: the approach for someone new, the first question for a changed setup,
    /// or where a half-finished conversation stopped.
    func start() {
        guard messages.isEmpty, script == nil else { return }
        if isChangingSetup {
            run {
                await self.say([.text(String(localized: "Let's set up your next block. Your last answers are filled in, so just change what's different."))])
                await self.ask(.goal)
            }
        } else if let draft = drafts?.load(), draft.isCurrent(on: model.now()) {
            resume(draft)
        } else {
            drafts?.delete()
            run {
                var opening: [OnboardingMessage.Content] = [
                    .text(String(localized: "Welcome to Kesta. I'm Coach Kai.")),
                    .text(String(localized: "I'll help you improve your VO2 max through a combination of Zone 2 and interval training.")),
                    .text(String(localized: "Put simply, I'll help you get fitter and faster.")),
                    .approach,
                    .text(String(localized: "I'll help you improve from wherever your fitness is today. So if you're new to training, don't worry about all these terms. We'll focus on building a solid base. If you already have experience, I can help you get much fitter and faster.")),
                    .text(String(localized: "I'll tweak your program based on how you're doing, and you can talk to me anytime to ask questions or change your plan.")),
                    .text(String(localized: "Ready to get started?")),
                ]
                if self.followsEarlierVersion {
                    opening.insert(.text(String(localized: "This is a new version of the app, so we'll build your plan from the start. If you're subscribed, that carries over, and any workouts in Apple Health are still there.")), at: 1)
                }
                await self.say(opening)
                guard !Task.isCancelled else { return }
                self.prompt = .start
                self.onMilestone?(.start)
            }
        }
    }

    /// Puts back a conversation that stopped halfway: the answers given, each still open to
    /// change, then the question that was next.
    private func resume(_ draft: OnboardingDraft) {
        model.restore(draft)
        declinedHealth = draft.declinedHealth
        run {
            // Health's own values are never kept, so they're read again before they're spoken of.
            await self.health.refreshAccess()
            if self.health.access == .asked {
                self.model.fill(from: await self.health.snapshot())
            }
            if self.model.fitnessAnswer == .appleHealth, self.model.healthVO2Max == nil { self.model.fitnessAnswer = .notSure }
            guard !Task.isCancelled else { return }
            let next = self.replay(draft.answered)
            await self.say([.text(String(localized: "Welcome back. Let's pick up where we left off."))])
            await self.ask(next)
        }
    }

    /// Writes the questions already answered back into the thread, in the order they'd be asked
    /// now, and returns the first one that isn't.
    private func replay(_ answered: [OnboardingQuestion]) -> OnboardingQuestion? {
        append(.coach, .text(String(localized: "Welcome to Kesta. I'm Coach Kai.")))
        var question: OnboardingQuestion? = .start
        while let current = question {
            if answered.contains(current), hasAnswer(for: current) {
                for line in lines(for: current) {
                    if case .text = line { append(.coach, line) }
                }
                history.append(Turn(question: current, answerIndex: messages.count))
                append(.athlete, .text(answerText(for: current)), answers: current)
            } else if current != .appleHealth || health.access != .asked {
                return current
            }
            question = next(after: current)
        }
        return nil
    }

    /// Whether a restored answer is still one that can be used.
    private func hasAnswer(for question: OnboardingQuestion) -> Bool {
        switch question {
        case .birthYear: model.ageCheck == .oldEnough
        case .goal: model.goal != nil
        case .eventDate: model.eventDate != nil
        case .machines: !model.modes.isEmpty
        case .cooperDistance, .mileTime, .labValue, .height, .weight, .heartRates: canSubmit(question)
        case .sex: model.sex != nil
        case .longestSession: model.maxSessionMinutes != nil
        case .tooYoung, .finish: false
        default: true
        }
    }

    /// Keeps the answers so far. Only for an adult: nothing about anyone younger is ever saved.
    private func saveDraft() {
        guard let drafts else { return }
        if model.ageCheck == .oldEnough {
            drafts.save(model.draft(answered: history.map(\.question), declinedHealth: declinedHealth))
        } else {
            drafts.delete()
        }
    }

    /// Whether Kai is still on the opening, which can be skipped.
    var canSkipIntro: Bool { history.isEmpty && prompt == nil && !isChangingSetup && !messages.isEmpty && asking == nil && !isHurried }

    /// Shows the rest of what Kai is saying at once.
    func hurry() {
        guard prompt == nil, !isBuilding, !isReadingHealth, script != nil else { return }
        isHurried = true
    }

    /// Whether the back control can reopen the last answer.
    var canGoBack: Bool {
        guard !isBuilding, let last = history.last else { return false }
        return last.question != .start
    }

    /// Reopens the last answer.
    func goBack() {
        guard canGoBack, let last = history.last else { return }
        reopen(last.question)
    }

    /// Whether tapping an earlier answer can change it.
    func canChange(_ question: OnboardingQuestion) -> Bool {
        !isBuilding && question != .start && history.contains { $0.question == question }
    }

    /// Goes back to `question`: the conversation after its answer is taken back, and the
    /// composer opens on it with the answers given so far still filled in.
    func reopen(_ question: OnboardingQuestion) {
        guard canChange(question), let index = history.lastIndex(where: { $0.question == question }) else { return }
        script?.cancel()
        script = nil
        isTyping = false
        asking = nil
        isReadingHealth = false
        messages = Array(messages.prefix(history[index].answerIndex))
        history.removeSubrange(index...)
        prompt = question
        saveDraft()
    }

    /// Says the athlete's answer, then Kai's reply and the next question.
    private func answer(_ question: OnboardingQuestion, then work: @escaping @MainActor () async -> [OnboardingMessage.Content]? = { [] }) {
        guard prompt == question else { return }
        history.append(Turn(question: question, answerIndex: messages.count))
        append(.athlete, .text(answerText(for: question)), answers: question)
        saveDraft()
        prompt = nil
        answerCount += 1
        run {
            await self.pause(0.35)
            // No reply means the answer couldn't be used and the question is open again.
            guard let reply = await work(), !Task.isCancelled else { return }
            // What Apple Health answered counts too.
            self.saveDraft()
            await self.say(reply)
            await self.ask(self.next(after: question))
        }
    }

    /// What follows an answer.
    private func next(after question: OnboardingQuestion) -> OnboardingQuestion? {
        switch question {
        case .start: return .birthYear
        case .birthYear, .birthday:
            switch model.ageCheck {
            case .needsBirthday: return .birthday
            case .tooYoung: return .tooYoung
            case .oldEnough, nil: return .goal
            }
        case .goal: return model.goal == .trainForEvent ? .eventDate : .machines
        case .eventDate: return .eventGoal
        case .eventGoal: return .machines
        case .machines: return afterMachines
        case .appleHealth: return usesHealthFitness ? .height : .fitness
        case .fitness:
            switch model.fitnessAnswer {
            case .twelveMinuteRun: return .cooperDistance
            case .oneAndHalfMile: return .mileTime
            case .lab: return .labValue
            case .appleHealth, .notSure: return .height
            }
        case .cooperDistance, .mileTime, .labValue: return .height
        case .height: return .weight
        case .weight: return .sex
        case .sex: return .knowsHeartRates
        case .knowsHeartRates: return model.knowsHeartRates ? .heartRates : .schedule
        case .heartRates: return .schedule
        case .schedule: return .longestSession
        case .longestSession: return .longDay
        case .longDay: return .safety
        // Asked once, before the plan is built: building it is the first thing the cloud could do.
        case .safety: return preferences.cloudCoaching == nil ? .cloudCoaching : nil
        case .cloudCoaching, .finish, .tooYoung: return nil
        }
    }

    /// A changed setup keeps its fitness and body answers, so it goes on to the schedule.
    private var afterMachines: OnboardingQuestion {
        if isChangingSetup { return .schedule }
        return healthAvailable ? .appleHealth : .fitness
    }

    /// Kai asks `question`, then the composer opens on it. `nil` means the questions are done.
    private func ask(_ question: OnboardingQuestion?) async {
        guard !Task.isCancelled else { return }
        guard let question else { return await build() }
        // Already connected to Apple Health (after a relaunch): no need to ask again.
        if question == .appleHealth {
            await health.refreshAccess()
            if health.access == .asked {
                model.fill(from: await health.snapshot(), choosingFitness: model.fitnessAnswer == .notSure)
                // Kai says what Health had either way, so the next question reads right.
                await say(healthFitnessReply())
                return await ask(usesHealthFitness ? .height : .fitness)
            }
        }
        if question == .birthYear, health.access == .asked, !model.checkedHealth {
            model.fill(from: await health.snapshot())
        }
        onMilestone?(question)
        asking = question
        await say(lines(for: question))
        guard !Task.isCancelled else { return }
        asking = nil
        prompt = question
    }

    /// What Kai says to ask each question.
    private func lines(for question: OnboardingQuestion) -> [OnboardingMessage.Content] {
        switch question {
        case .start, .finish:
            return []
        case .birthday:
            return [.text(String(localized: "Have you had your birthday yet this year?"))]
        case .tooYoung:
            return [.text(String(localized: "Then I can't plan for you yet. Kesta is for adults: its training rules and fitness formulas are made for people 18 and over. Nothing you've told me is saved. Come back once you're 18."))]
        case .goal:
            return [.text(isChangingSetup
                ? String(localized: "What do you want from this block?")
                : String(localized: "What do you want from training?"))]
        case .eventDate:
            return [.text(String(localized: "When is it?"))]
        case .eventGoal:
            return [.text(String(localized: "What's the goal for the event? A race and a time, or just to finish."))]
        case .machines:
            return [.text(String(localized: "What can you train on? Pick everything you have."))]
        case .appleHealth:
            return [
                .text(String(localized: "Can I connect to Apple Health? I'll fill in what it already knows and save each session there.")),
                .healthInfo,
            ]
        case .fitness:
            // After Apple Health had no VO2 max, Kai has already said it'll be estimated.
            if model.checkedHealth, model.healthVO2Max == nil {
                return [.text(String(localized: "Done a fitness test recently? If not, pick Not sure."))]
            }
            return [.text(String(localized: "How should I set your starting VO2 max? A recent test is best, but an estimate is fine."))]
        case .cooperDistance:
            return [.text(String(localized: "How far did you run in 12 minutes?"))]
        case .mileTime:
            return [.text(String(localized: "What's your best recent 1.5-mile time?"))]
        case .labValue:
            return [.text(String(localized: "What VO2 max did the lab measure?"))]
        case .birthYear:
            return [.text(String(localized: "What year were you born? Kesta is for adults, and your heart-rate targets depend on your age."))]
        case .height:
            return [
                .text(model.filledBodyFromHealth
                    ? String(localized: "Now a few basics. I've filled in what Apple Health knows, so just check each one.")
                    : String(localized: "Now a few basics. The fitness formulas depend on them.")),
                .text(String(localized: "How tall are you?")),
            ]
        case .weight:
            return [.text(String(localized: "And your weight?"))]
        case .sex:
            // Apple Health's answer is said, never chosen for them: one tap confirms it.
            switch model.healthSex {
            case .male?:
                return [.text(String(localized: "Apple Health says you're male. Is that right? Your sex makes the fitness formulas more accurate."))]
            case .female?:
                return [.text(String(localized: "Apple Health says you're female. Is that right? Your sex makes the fitness formulas more accurate."))]
            default:
                return [.text(String(localized: "What's your sex? It's needed to make the fitness formulas more accurate."))]
            }
        case .knowsHeartRates:
            return [.text(String(localized: "Do you know your max and resting heart rates? Measured ones sharpen your targets."))]
        case .heartRates:
            return [.text(String(localized: "What are they? Fill in one or both."))]
        case .schedule:
            return [.text(String(localized: "How many days a week can you train? Just cardio, so don't count strength training or anything else."))]
        case .longestSession:
            return [.text(String(localized: "What's the longest session that fits your day?"))]
        case .longDay:
            return [.text(String(localized: "Which day has the most time? The week's longest session goes there."))]
        case .safety:
            return [.text(isChangingSetup
                ? String(localized: "A quick safety check again. Has anything changed? Tap anything that applies now.")
                : String(localized: "A quick safety check. Intervals are demanding, so tap anything that applies."))]
        case .cloudCoaching:
            return [
                .text(String(localized: "Last one. May I use Google Gemini, an AI model in the cloud, to plan and to answer you? It gives you better coaching, and it means some of your training leaves this iPhone.")),
                .cloudInfo,
            ]
        }
    }

    /// The athlete's answer in their own bubble, from what the model holds.
    private func answerText(for question: OnboardingQuestion) -> String {
        switch question {
        case .start:
            return String(localized: "Let's go")
        case .birthYear:
            return model.birthYear
        case .birthday:
            return model.hadBirthday == true ? String(localized: "Yes") : String(localized: "Not yet")
        case .goal:
            return model.goal.map { String(localized: $0.choiceName) } ?? ""
        case .eventDate:
            return model.eventDate?.formatted(.dateTime.weekday(.wide).day().month(.wide)) ?? ""
        case .eventGoal:
            return model.eventGoal.isEmpty ? String(localized: "Skip") : model.eventGoal
        case .machines:
            return CardioMode.allCases.filter(model.modes.contains).map { String(localized: $0.name) }.formatted(.list(type: .and, width: .narrow))
        case .appleHealth:
            return declinedHealth ? String(localized: "Not now") : String(localized: "Connect Apple Health")
        case .fitness:
            return String(localized: model.fitnessAnswer.choiceName)
        case .cooperDistance:
            return model.usesMiles ? String(localized: "\(model.cooperDistance) mi") : String(localized: "\(model.cooperDistance) m")
        case .mileTime:
            let seconds = model.mileSeconds.isEmpty ? "00" : model.mileSeconds.count == 1 ? "0" + model.mileSeconds : model.mileSeconds
            return "\(model.mileMinutes):\(seconds)"
        case .labValue:
            return String(localized: "\(model.labValue) ml/kg/min")
        case .height:
            return model.usesMetric
                ? String(localized: "\(model.heightCm) cm")
                : String(localized: "\(model.heightFeet) ft \(model.heightInches.isEmpty ? "0" : model.heightInches) in")
        case .weight:
            return model.usesMetric ? String(localized: "\(model.weight) kg") : String(localized: "\(model.weight) lb")
        case .sex:
            return model.sex.map { String(localized: $0.choiceName) } ?? ""
        case .knowsHeartRates:
            return model.knowsHeartRates ? String(localized: "Yes, I know them") : String(localized: "No")
        case .heartRates:
            switch (model.hrMax.isEmpty, model.hrRest.isEmpty) {
            case (false, false): return String(localized: "Max \(model.hrMax), resting \(model.hrRest) bpm")
            case (false, true): return String(localized: "Max \(model.hrMax) bpm")
            default: return String(localized: "Resting \(model.hrRest) bpm")
            }
        case .schedule:
            return scheduleText
        case .longestSession:
            return String(localized: "Up to \(model.maxSessionMinutes ?? 0) min")
        case .longDay:
            return model.longDay.map { Calendar.current.weekdaySymbols[$0 - 1] } ?? String(localized: "Any day")
        case .safety:
            return safetyText
        case .cloudCoaching:
            return preferences.cloudCoaching == true ? String(localized: "Allow") : String(localized: "Keep it on this iPhone")
        case .tooYoung, .finish:
            return ""
        }
    }

    private var scheduleText: String {
        let calendar = Calendar.current
        let order = WeekdayPicker.weekOrder(calendar)
        let open = order.filter(model.weekdays.contains).map { calendar.shortWeekdaySymbols[$0 - 1] }
        let closed = order.filter { !model.weekdays.contains($0) }.map { calendar.shortWeekdaySymbols[$0 - 1] }
        // Said the short way round: the days ruled out when there are few, else the days open.
        let days: String = if closed.isEmpty {
            String(localized: "any day")
        } else if closed.count <= 2 {
            String(localized: "any day but \(closed.formatted(.list(type: .and)))")
        } else {
            open.formatted(.list(type: .or))
        }
        return String(localized: "\(model.daysPerWeek) days a week, \(days)")
    }

    private var safetyText: String {
        let screen = model.health
        let flags: [LocalizedStringResource] = [
            screen.heartCondition ? "A heart condition" : nil,
            screen.chestPain ? "Chest pain during exercise" : nil,
            screen.dizziness ? "Dizziness or fainting" : nil,
            screen.injury ? "A current injury" : nil,
            screen.pregnancy ? "Pregnancy" : nil,
        ].compactMap { $0 }
        guard !flags.isEmpty else { return String(localized: "None of these") }
        let list = flags.map { String(localized: $0) }.formatted(.list(type: .and))
        return screen.clearedByDoctor ? String(localized: "\(list). My doctor has cleared me for hard exercise.") : list
    }

    // MARK: - Answers

    func begin() {
        answer(.start) {
            [.text(String(localized: "A few quick questions, about two minutes, then I'll build your plan."))]
        }
    }

    func choose(goal: TrainingGoal) {
        model.goal = goal
        answer(.goal) {
            switch goal {
            case .getFitter: [.text(String(localized: "Then let's build your engine."))]
            case .trainForEvent: [.text(String(localized: "Nice, something to aim for."))]
            case .comeBack: [.text(String(localized: "Welcome back. We'll rebuild steadily."))]
            }
        }
    }

    func confirmEventDate() {
        guard model.eventDate != nil else { return }
        answer(.eventDate) {
            [.text(String(localized: "Got it. I'll plan the weeks back from that day."))]
        }
    }

    func confirmEventGoal() {
        let typed = model.eventGoal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        model.eventGoal = typed
        answer(.eventGoal) {
            [.text(String(localized: "Love it. Everything builds toward that."))]
        }
    }

    func skipEventGoal() {
        model.eventGoal = ""
        answer(.eventGoal) {
            [.text(String(localized: "No problem. We'll aim to arrive fit and fresh on the day."))]
        }
    }

    func toggle(_ mode: CardioMode) {
        if model.modes.contains(mode) { model.modes.remove(mode) } else { model.modes.insert(mode) }
    }

    func confirmMachines() {
        guard !model.modes.isEmpty else { return }
        let many = model.modes.count > 1
        answer(.machines) {
            [.text(many ? String(localized: "A good mix. Variety is easier on your joints.") : String(localized: "Good, I'll plan around that."))]
        }
    }

    /// Whether Kesta has asked for Apple Health before, so the answer says Continue.
    var healthAlreadyAsked: Bool { health.access == .asked }

    func connectHealth() {
        declinedHealth = false
        answer(.appleHealth) {
            self.isReadingHealth = true
            await self.health.requestAccess()
            // A VO2 max from Health becomes the fitness answer, unless one was already chosen.
            self.model.fill(from: await self.health.snapshot(), choosingFitness: self.model.fitnessAnswer == .notSure)
            self.isReadingHealth = false
            return self.healthFitnessReply()
        }
    }

    /// The fitness answer comes from Apple Health's VO2 max, so the fitness question is skipped.
    private var usesHealthFitness: Bool {
        model.fitnessAnswer == .appleHealth && model.healthVO2Max != nil
    }

    /// What Kai says once Apple Health has been read: its VO2 max, plainly, or that there isn't
    /// one and the plan starts from an estimate. Never a number Health didn't give.
    private func healthFitnessReply() -> [OnboardingMessage.Content] {
        if usesHealthFitness, let vo2 = model.healthVO2Max {
            let value = vo2.value.formatted(.number.precision(.fractionLength(1)))
            let date = vo2.recordedAt.formatted(.dateTime.day().month(.abbreviated))
            return [.healthFitness(String(localized: "Apple Health has your VO2 max at \(value) from \(date). I'll start your plan from that."))]
        }
        if model.healthVO2Max == nil {
            // Health never says whether a reading is missing or just not shared.
            return [.text(String(localized: "I couldn't find a VO2 max in Apple Health, or it isn't shared with Kesta. I'll estimate it, and a fitness test in week one makes it precise."))]
        }
        return [.text(String(localized: "Thanks, that's connected."))]
    }

    /// Whether the athlete can still swap Apple Health's VO2 max for another answer.
    var canChangeHealthFitness: Bool { !isBuilding && usesHealthFitness }

    /// Sets Apple Health's VO2 max aside and asks the fitness question after all. The
    /// conversation after Kai's message about it is taken back.
    func useDifferentFitness() {
        guard canChangeHealthFitness, let index = messages.lastIndex(where: { if case .healthFitness = $0.content { true } else { false } }) else { return }
        script?.cancel()
        script = nil
        isTyping = false
        asking = nil
        prompt = nil
        messages = Array(messages.prefix(through: index))
        history.removeAll { $0.answerIndex > index }
        model.fitnessAnswer = .notSure
        run { await self.ask(.fitness) }
    }

    /// The athlete said Not now to Apple Health, so it isn't offered again.
    private(set) var declinedHealth = false

    func skipHealth() {
        declinedHealth = true
        answer(.appleHealth) {
            [.text(String(localized: "Sure, we can skip it."))]
        }
    }

    /// Whether "From Apple Health" can be picked: not after Not now, nor once Health has been
    /// read without a VO2 max.
    var canChooseHealthFitness: Bool {
        !declinedHealth && !(model.checkedHealth && model.healthVO2Max == nil)
    }

    func choose(fitness: FitnessAnswer) {
        guard fitness != .appleHealth || canChooseHealthFitness else { return }
        model.fitnessAnswer = fitness
        answer(.fitness) {
            switch fitness {
            case .notSure:
                // Kai already said it'd be estimated when Apple Health had no VO2 max.
                if self.model.checkedHealth, self.model.healthVO2Max == nil {
                    return [.text(String(localized: "That's fine."))]
                }
                return [.text(String(localized: "No problem. I'll estimate it from your answers."))]
            case .appleHealth:
                if self.model.healthVO2Max == nil {
                    self.isReadingHealth = true
                    await self.health.requestAccess()
                    self.model.fill(from: await self.health.snapshot(), choosingFitness: true)
                    self.isReadingHealth = false
                }
                guard let vo2 = self.model.healthVO2Max else {
                    // Nothing to use: ask again, without that choice.
                    self.model.fitnessAnswer = .notSure
                    await self.say([.text(String(localized: "I couldn't find a VO2 max in Apple Health, or it isn't shared with Kesta. Pick another way."))])
                    guard !Task.isCancelled else { return nil }
                    self.history.removeAll { $0.question == .fitness }
                    self.saveDraft()
                    self.prompt = .fitness
                    return nil
                }
                return [.text(String(localized: "I'll start from \(vo2.value.formatted(.number.precision(.fractionLength(1)))) ml/kg/min, from Apple Health."))]
            case .twelveMinuteRun, .oneAndHalfMile, .lab:
                return []
            }
        }
    }

    func choose(sex: FormulaSex) {
        model.sex = sex
        answer(.sex) {
            sex == .unspecified ? [.text(String(localized: "I'll use the midpoint and label the result an estimate."))] : []
        }
    }

    func choose(knowsHeartRates: Bool) {
        model.knowsHeartRates = knowsHeartRates
        answer(.knowsHeartRates) {
            if !knowsHeartRates, let resting = self.model.usedHealthRestingHeartRate {
                return [.text(String(localized: "I'll use your resting heart rate from Apple Health, \(resting.value) bpm."))]
            }
            return []
        }
    }

    func confirmSchedule() {
        guard model.weekdays.count >= model.daysPerWeek else { return }
        answer(.schedule) {
            [.text(String(localized: "That works. I'll keep the hard sessions apart."))]
        }
    }

    func choose(longestSession minutes: Int) {
        model.maxSessionMinutes = minutes
        answer(.longestSession)
    }

    func choose(longDay weekday: Int?) {
        model.longDay = weekday
        answer(.longDay)
    }

    func confirmSafety() {
        let screen = model.health
        answer(.safety) {
            if !screen.hasFlag { return [.text(String(localized: "Thanks for checking."))] }
            if screen.clearedByDoctor { return [.text(String(localized: "Thanks for telling me. Stop and get help if anything feels wrong during a session."))] }
            return [.text(String(localized: "Thanks for telling me. Check with your doctor before hard intervals. Until you confirm clearance, every session stays at Steady or easier."))]
        }
    }

    func choose(hadBirthday: Bool) {
        model.hadBirthday = hadBirthday
        answer(.birthday)
    }

    /// The way back for someone who mistyped the year.
    func changeBirthYear() { reopen(.birthYear) }

    func choose(cloudCoaching allowed: Bool) {
        guard prompt == .cloudCoaching else { return }
        preferences.cloudCoaching = allowed
        onCloudAnswer?(allowed)
        answer(.cloudCoaching) {
            [.text(allowed
                ? String(localized: "Thanks. I'll use it from here on.")
                : String(localized: "That works. I'll coach you from this iPhone."))]
        }
    }

    /// Saves the plan, which hands over to the main app.
    func startTraining(in store: TrainingStore) {
        guard prompt == .finish, let profile = model.profile, let result = model.result else { return }
        store.save(profile: profile, result: result, authorship: model.authorship)
        // Undo belonged to the plan before this one.
        store.dismissLastEdit()
        drafts?.delete()
    }

    // MARK: - Typed answers

    /// Whether the typed answer to `question` can be sent.
    func canSubmit(_ question: OnboardingQuestion) -> Bool {
        switch question {
        case .cooperDistance, .mileTime, .labValue: model.fitnessValue != nil
        // Any year someone could have been born in, so a child gets a proper answer.
        case .birthYear: model.typedAge.map { (0...OnboardingModel.maximumAge).contains($0) } ?? false
        case .height: model.typedHeightCm.map(OnboardingModel.heightRange.contains) ?? false
        case .weight: model.typedWeightKg.map(OnboardingModel.weightRange.contains) ?? false
        case .heartRates: !(model.hrMax.isEmpty && model.hrRest.isEmpty) && model.heartRatesInRange
        default: false
        }
    }

    /// Why a typed answer can't be sent yet, once there's enough typed to say.
    func hint(for question: OnboardingQuestion) -> LocalizedStringResource? {
        let metric = model.usesMetric
        switch question {
        case .birthYear:
            guard let age = model.typedAge else { return nil }
            if !(0...OnboardingModel.maximumAge).contains(age) { return "Check the year." }
        case .height:
            guard let height = model.typedHeightCm, !OnboardingModel.heightRange.contains(height), height >= 100 || !metric else { return nil }
            return metric ? "Between 120 and 230 cm." : "Between 4 ft and 7 ft 6 in."
        case .weight:
            guard let weight = model.typedWeightKg, !OnboardingModel.weightRange.contains(weight), model.weight.count >= 2 else { return nil }
            return metric ? "Between 35 and 250 kg." : "Between 78 and 550 lb."
        case .heartRates:
            if !model.heartRatesInRange, model.hrMax.count >= 3 || model.hrRest.count >= 2 {
                return "Max is usually 120–220 bpm and resting 30–100 bpm."
            }
        case .cooperDistance:
            if model.fitnessValue == nil, model.cooperDistance.count >= (model.usesMiles ? 3 : 4) {
                return model.usesMiles ? "Between 0.5 and 3.1 mi." : "Between 800 and 5,000 m."
            }
        case .mileTime:
            if model.fitnessValue == nil, !model.mileMinutes.isEmpty, model.mileSeconds.count == 2 || model.mileMinutes.count == 2 {
                return "Between 7 and 30 minutes."
            }
        case .labValue:
            if model.fitnessValue == nil, model.labValue.count >= 2 { return "Between 15 and 90 ml/kg/min." }
        default:
            break
        }
        return nil
    }

    /// Sends the typed answer.
    func submit(_ question: OnboardingQuestion) {
        guard canSubmit(question) else { return }
        switch question {
        case .cooperDistance, .mileTime, .labValue:
            answer(question) { self.fitnessReply() }
        case .birthYear:
            model.hadBirthday = nil
            answer(question)
        case .weight:
            answer(question) {
                [.text(String(localized: "Thanks."))]
            }
        case .height, .heartRates:
            answer(question)
        default:
            break
        }
    }

    private func fitnessReply() -> [OnboardingMessage.Content] {
        guard let value = model.fitnessValue else { return [] }
        let figure = value.formatted(.number.precision(.fractionLength(1)))
        return [.text(model.fitnessAnswer == .lab
            ? String(localized: "Thanks. I'll start from your lab result.")
            : String(localized: "Thanks. From that run, your VO2 max is about \(figure) ml/kg/min."))]
    }

    // MARK: - Building the plan

    private func build() async {
        isBuilding = true
        await say([.text(String(localized: "One moment, I'm building your plan…"))])
        guard !Task.isCancelled else { return }
        isTyping = true
        let started = ContinuousClock.now
        await model.buildPlan(using: coach)
        // Long enough to read as work being done, even when the rules answer at once.
        let minimum = Duration.seconds(1.8 * pace)
        let elapsed = ContinuousClock.now - started
        if elapsed < minimum { try? await Task.sleep(for: minimum - elapsed) }
        isTyping = false
        guard let result = model.result, let authorship = model.authorship else {
            isBuilding = false
            await say([.text(String(localized: "I couldn't build a plan from those answers. Tap one to change it."))])
            return
        }
        append(.coach, .text(authorship.reason, source: authorship.source))
        await say([.plan] + result.notes.map { .text(String(localized: $0.message)) } + [
            .text(isChangingSetup
                ? String(localized: "That's your next block. Your current plan stays until you start it.")
                : String(localized: "That's your plan. I'll adjust it as you train. Ready when you are.")),
        ])
        guard !Task.isCancelled else { return }
        prompt = .finish
        onMilestone?(.finish)
    }

    // MARK: - Pacing

    private func run(_ work: @escaping @MainActor () async -> Void) {
        script?.cancel()
        isHurried = false
        script = Task { await work() }
    }

    /// Kai writes each message in turn: the typing indicator, then the message.
    private func say(_ contents: [OnboardingMessage.Content]) async {
        for (index, content) in contents.enumerated() {
            guard !Task.isCancelled else { return }
            if index > 0 { await pause(0.3) }
            isTyping = true
            await pause(typingTime(for: content))
            guard !Task.isCancelled else { return }
            isTyping = false
            append(.coach, content)
        }
    }

    /// Roughly how long Kai takes to write a message: longer for longer ones, never a wait.
    private func typingTime(for content: OnboardingMessage.Content) -> Double {
        switch content {
        case .text(let text, _), .healthFitness(let text): min(max(0.5 + Double(text.count) * 0.01, 0.65), 1.5)
        case .approach: 1.2
        case .healthInfo, .cloudInfo, .plan: 0.8
        }
    }

    private func pause(_ seconds: Double) async {
        // In short steps, so a pause under way ends as soon as Kai is asked to hurry.
        let end = ContinuousClock.now + .seconds(seconds * pace)
        while !isHurried, !Task.isCancelled, ContinuousClock.now < end {
            try? await Task.sleep(for: min(.milliseconds(50), end - ContinuousClock.now))
        }
    }

    private func append(_ side: ChatSide, _ content: OnboardingMessage.Content, answers: OnboardingQuestion? = nil) {
        messages.append(OnboardingMessage(id: nextID, side: side, content: content, answers: answers))
        nextID += 1
    }
}

// MARK: - Choice names

extension TrainingGoal {
    var choiceName: LocalizedStringResource {
        switch self {
        case .getFitter: "Get fitter"
        case .trainForEvent: "Train for an event"
        case .comeBack: "Come back from a break"
        }
    }

    var choiceDetail: LocalizedStringResource {
        switch self {
        case .getFitter: "Raise your cardio fitness and keep it there."
        case .trainForEvent: "A race, a ride, a big hike."
        case .comeBack: "Rebuild steadily after time off."
        }
    }
}

extension FitnessAnswer {
    var choiceName: LocalizedStringResource {
        switch self {
        case .appleHealth: "From Apple Health"
        case .notSure: "Not sure"
        case .twelveMinuteRun: "12-minute run"
        case .oneAndHalfMile: "1.5-mile run"
        case .lab: "Lab test"
        }
    }
}
