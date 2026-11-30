import CoachKit
import Foundation
import Observation
import TrainingKit

/// One thing Coach Kai asks in onboarding, in the order of the conversation. Several belong to
/// one `OnboardingStep` (the basics are asked one at a time), and some only follow certain
/// answers (the event date, a fitness test's result, measured heart rates).
enum OnboardingQuestion: Hashable {
    /// The opening's "Let's go".
    case start
    case goal
    case eventDate
    case machines
    case sessionsPerWeek
    case sessionLength
    case usualEffort
    case appleHealth
    case fitness
    case cooperDistance
    case mileTime
    case labValue
    case birthYear
    case height
    case weight
    case sex
    case knowsHeartRates
    case heartRates
    case schedule
    case longestSession
    case longDay
    case safety
    case coaching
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
        /// What cloud coaching sends, to whom, and what happens without it.
        case cloudDisclosure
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
    /// Shorter pauses, for previews.
    private let pace: Double

    init(model: OnboardingModel = OnboardingModel(), health: HealthService, preferences: Preferences, coach: any Coach, pace: Double = 1) {
        self.model = model
        self.health = health
        self.preferences = preferences
        self.coach = coach
        self.pace = pace
        startedAt = model.now()
    }

    var healthAvailable: Bool { health.isAvailable }

    // MARK: - The conversation

    /// Kai's opening, once.
    func start() {
        guard messages.isEmpty, script == nil else { return }
        run {
            await self.say([
                .text(String(localized: "Welcome to Kesta! I'm Coach Kai.")),
                .text(String(localized: "I'll help you improve your VO2 max through a combination of Zone 2 and interval training.")),
                .text(String(localized: "Put simply, I'll help you get fitter and faster.")),
                .approach,
                .text(String(localized: "I'll help you improve from wherever your fitness is today. So if you're new to training, don't worry about all these terms. We'll focus on building a solid base. If you already have experience, I can help you get much fitter and faster.")),
                .text(String(localized: "I'll tweak your program based on how you're doing, and you can talk to me anytime to ask questions or change your plan.")),
                .text(String(localized: "Ready to get started?")),
            ])
            self.prompt = .start
        }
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
    }

    /// Says the athlete's answer, then Kai's reply and the next question.
    private func answer(_ question: OnboardingQuestion, _ text: String, then work: @escaping @MainActor () async -> [OnboardingMessage.Content]? = { [] }) {
        guard prompt == question else { return }
        history.append(Turn(question: question, answerIndex: messages.count))
        append(.athlete, .text(text), answers: question)
        prompt = nil
        answerCount += 1
        run {
            await self.pause(0.35)
            // No reply means the answer couldn't be used and the question is open again.
            guard let reply = await work(), !Task.isCancelled else { return }
            await self.say(reply)
            await self.ask(self.next(after: question))
        }
    }

    /// What follows an answer.
    private func next(after question: OnboardingQuestion) -> OnboardingQuestion? {
        switch question {
        case .start: return .goal
        case .goal: return model.goal == .trainForEvent ? .eventDate : .machines
        case .eventDate: return .machines
        case .machines: return .sessionsPerWeek
        case .sessionsPerWeek: return model.sessionsPerWeek == 0 ? afterRoutine : .sessionLength
        case .sessionLength: return .usualEffort
        case .usualEffort: return afterRoutine
        case .appleHealth: return usesHealthFitness ? .birthYear : .fitness
        case .fitness:
            switch model.fitnessAnswer {
            case .twelveMinuteRun: return .cooperDistance
            case .oneAndHalfMile: return .mileTime
            case .lab: return .labValue
            case .appleHealth, .notSure: return .birthYear
            }
        case .cooperDistance, .mileTime, .labValue: return .birthYear
        case .birthYear: return .height
        case .height: return .weight
        case .weight: return .sex
        case .sex: return .knowsHeartRates
        case .knowsHeartRates: return model.knowsHeartRates ? .heartRates : .schedule
        case .heartRates: return .schedule
        case .schedule: return .longestSession
        case .longestSession: return .longDay
        case .longDay: return .safety
        case .safety: return .coaching
        case .coaching, .finish: return nil
        }
    }

    private var afterRoutine: OnboardingQuestion { healthAvailable ? .appleHealth : .fitness }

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
                return await ask(usesHealthFitness ? .birthYear : .fitness)
            }
        }
        if question == .birthYear, health.access == .asked, !model.checkedHealth {
            model.fill(from: await health.snapshot())
        }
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
        case .goal:
            return [.text(String(localized: "First, what do you want from training?"))]
        case .eventDate:
            return [.text(String(localized: "When is it?"))]
        case .machines:
            return [.text(String(localized: "What can you train on? Pick everything you have."))]
        case .sessionsPerWeek:
            return [.text(String(localized: "How many cardio sessions do you do in a usual week?"))]
        case .sessionLength:
            return [.text(String(localized: "How long does each one usually last?"))]
        case .usualEffort:
            return [.text(String(localized: "And how hard do they feel?"))]
        case .appleHealth:
            return [
                .text(String(localized: "Want to connect Apple Health? I'll fill in what it knows and save each session there.")),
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
            return [
                .text(model.filledBodyFromHealth
                    ? String(localized: "Now a few basics. I've filled in what Apple Health knows, so just check each one.")
                    : String(localized: "Now a few basics. Heart-rate targets and fitness norms depend on them.")),
                .text(String(localized: "What year were you born?")),
            ]
        case .height:
            return [.text(String(localized: "How tall are you?"))]
        case .weight:
            return [.text(String(localized: "And your weight?"))]
        case .sex:
            return [.text(String(localized: "Which sex should the fitness formulas use?"))]
        case .knowsHeartRates:
            return [.text(String(localized: "Do you know your max and resting heart rates? Measured ones sharpen your targets."))]
        case .heartRates:
            return [.text(String(localized: "What are they? Fill in one or both."))]
        case .schedule:
            return [.text(String(localized: "Now your week. How many days can you train, and which days are open?"))]
        case .longestSession:
            return [.text(String(localized: "What's the longest session that fits your day?"))]
        case .longDay:
            return [.text(String(localized: "Which day has the most time? The week's longest session goes there."))]
        case .safety:
            return [.text(String(localized: "A quick safety check. Intervals are demanding, so tap anything that applies."))]
        case .coaching:
            return [
                .text(String(localized: "Last one. I can coach with Google's Gemini for richer plans and a natural voice, or stay on this iPhone. The training rules are the same either way.")),
                .cloudDisclosure,
            ]
        }
    }

    // MARK: - Answers

    func begin() {
        answer(.start, String(localized: "Let's go")) {
            [.text(String(localized: "A few quick questions, about two minutes, then I'll build your plan."))]
        }
    }

    func choose(goal: TrainingGoal) {
        model.goal = goal
        answer(.goal, String(localized: goal.choiceName)) {
            switch goal {
            case .getFitter: [.text(String(localized: "Then let's build your engine."))]
            case .trainForEvent: [.text(String(localized: "Nice, something to aim for."))]
            case .comeBack: [.text(String(localized: "Welcome back. We'll rebuild steadily."))]
            }
        }
    }

    func confirmEventDate() {
        guard let date = model.eventDate else { return }
        answer(.eventDate, date.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
            [.text(String(localized: "Got it. I'll plan the weeks back from that day."))]
        }
    }

    func toggle(_ mode: CardioMode) {
        if model.modes.contains(mode) { model.modes.remove(mode) } else { model.modes.insert(mode) }
    }

    func confirmMachines() {
        guard !model.modes.isEmpty else { return }
        let names = CardioMode.allCases.filter(model.modes.contains).map { String(localized: $0.name) }
        let many = model.modes.count > 1
        answer(.machines, names.formatted(.list(type: .and, width: .narrow))) {
            [.text(many ? String(localized: "A good mix. Variety is easier on your joints.") : String(localized: "Good, I'll plan around that."))]
        }
    }

    func choose(sessionsPerWeek count: Int) {
        model.sessionsPerWeek = count
        let text = switch count {
        case 0: String(localized: "None right now")
        case 1: String(localized: "1 session")
        default: String(localized: "\(count) sessions")
        }
        answer(.sessionsPerWeek, text) {
            count == 0 ? [.text(String(localized: "That's fine. Your plan starts gently."))] : []
        }
    }

    func choose(sessionLength minutes: Int) {
        model.typicalMinutes = minutes
        answer(.sessionLength, String(localized: "About \(minutes) min"))
    }

    func choose(effort: UsualEffort) {
        model.usualEffort = effort
        answer(.usualEffort, String(localized: effort.choiceName)) {
            [.text(String(localized: "That tells me where to start."))]
        }
    }

    /// Whether Kesta has asked for Apple Health before, so the answer says Continue.
    var healthAlreadyAsked: Bool { health.access == .asked }

    func connectHealth() {
        declinedHealth = false
        answer(.appleHealth, String(localized: "Connect Apple Health")) {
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
            return [.text(String(localized: "No VO2 max in Apple Health yet, so I'll estimate it. A fitness test in week one makes it precise."))]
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
        answer(.appleHealth, String(localized: "Not now")) {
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
        answer(.fitness, String(localized: fitness.choiceName)) {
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
                    self.history.removeAll { $0.question == .fitness }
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
        answer(.sex, String(localized: sex.choiceName)) {
            sex == .unspecified ? [.text(String(localized: "I'll use the midpoint and label the result an estimate."))] : []
        }
    }

    func choose(knowsHeartRates: Bool) {
        model.knowsHeartRates = knowsHeartRates
        answer(.knowsHeartRates, knowsHeartRates ? String(localized: "Yes, I know them") : String(localized: "No")) {
            if !knowsHeartRates, let resting = self.model.usedHealthRestingHeartRate {
                return [.text(String(localized: "I'll use your resting heart rate from Apple Health, \(resting.value) bpm."))]
            }
            return []
        }
    }

    func confirmSchedule() {
        guard model.weekdays.count >= model.daysPerWeek else { return }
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
        answer(.schedule, String(localized: "\(model.daysPerWeek) days a week, \(days)")) {
            [.text(String(localized: "That works. I'll keep the hard sessions apart."))]
        }
    }

    func choose(longestSession minutes: Int) {
        model.maxSessionMinutes = minutes
        answer(.longestSession, String(localized: "Up to \(minutes) min"))
    }

    func choose(longDay weekday: Int?) {
        model.longDay = weekday
        let text = weekday.map { Calendar.current.weekdaySymbols[$0 - 1] } ?? String(localized: "Any day")
        answer(.longDay, text)
    }

    func confirmSafety() {
        let screen = model.health
        let flags: [LocalizedStringResource] = [
            screen.heartCondition ? "A heart condition" : nil,
            screen.chestPain ? "Chest pain during exercise" : nil,
            screen.dizziness ? "Dizziness or fainting" : nil,
            screen.injury ? "A current injury" : nil,
            screen.pregnancy ? "Pregnancy" : nil,
        ].compactMap { $0 }
        var text = flags.isEmpty ? String(localized: "None of these") : flags.map { String(localized: $0) }.formatted(.list(type: .and))
        if screen.hasFlag, screen.clearedByDoctor { text += String(localized: ". My doctor has cleared me for hard exercise.") }
        answer(.safety, text) {
            if !screen.hasFlag { return [.text(String(localized: "Thanks for checking."))] }
            if screen.clearedByDoctor { return [.text(String(localized: "Thanks for telling me. Stop and get help if anything feels wrong during a session."))] }
            return [.text(String(localized: "Thanks for telling me. Check with your doctor before hard intervals. Until you confirm clearance, every session stays at Steady or easier."))]
        }
    }

    func chooseCoaching(cloud: Bool) {
        preferences.cloudCoaching = cloud
        answer(.coaching, cloud ? String(localized: "Allow and build my plan") : String(localized: "Keep it on this iPhone")) {
            [.text(cloud ? String(localized: "Thanks. You can change this any time in Settings.") : String(localized: "Understood. Everything stays on this iPhone."))]
        }
    }

    /// Saves the plan, which hands over to the main app.
    func startTraining(in store: TrainingStore) {
        guard prompt == .finish, let profile = model.profile, let result = model.result else { return }
        store.save(profile: profile, result: result, authorship: model.authorship)
    }

    // MARK: - Typed answers

    /// Whether the typed answer to `question` can be sent.
    func canSubmit(_ question: OnboardingQuestion) -> Bool {
        switch question {
        case .cooperDistance, .mileTime, .labValue: model.fitnessValue != nil
        case .birthYear: model.typedAge.map { (TrainingRules.minimumAge...100).contains($0) } ?? false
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
            if age < TrainingRules.minimumAge { return "Kesta is for adults 18 and over." }
            if age > 100 { return "Check the year." }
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
            if model.fitnessValue == nil, model.cooperDistance.count >= (metric ? 4 : 3) {
                return metric ? "Between 800 and 5,000 m." : "Between 0.5 and 3.1 mi."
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
        let metric = model.usesMetric
        switch question {
        case .cooperDistance:
            answer(question, metric ? "\(model.cooperDistance) m" : "\(model.cooperDistance) mi") { self.fitnessReply() }
        case .mileTime:
            let seconds = model.mileSeconds.isEmpty ? "00" : model.mileSeconds.count == 1 ? "0" + model.mileSeconds : model.mileSeconds
            answer(question, "\(model.mileMinutes):\(seconds)") { self.fitnessReply() }
        case .labValue:
            answer(question, "\(model.labValue) ml/kg/min") { self.fitnessReply() }
        case .birthYear:
            answer(question, model.birthYear)
        case .height:
            answer(question, metric ? "\(model.heightCm) cm" : "\(model.heightFeet) ft \(model.heightInches.isEmpty ? "0" : model.heightInches) in")
        case .weight:
            answer(question, metric ? "\(model.weight) kg" : "\(model.weight) lb") {
                [.text(String(localized: "Thanks."))]
            }
        case .heartRates:
            let parts = [
                model.hrMax.isEmpty ? nil : String(localized: "Max \(model.hrMax)"),
                model.hrRest.isEmpty ? nil : String(localized: "resting \(model.hrRest)"),
            ].compactMap { $0 }
            answer(question, parts.joined(separator: ", ") + " bpm")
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
            .text(String(localized: "That's your plan. I'll adjust it as you train. Ready when you are.")),
        ])
        prompt = .finish
    }

    // MARK: - Pacing

    private func run(_ work: @escaping @MainActor () async -> Void) {
        script?.cancel()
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
        case .healthInfo, .cloudDisclosure, .plan: 0.8
        }
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds * pace))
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

extension UsualEffort {
    var choiceName: LocalizedStringResource {
        switch self {
        case .easy: "Easy"
        case .moderate: "Steady"
        case .hard: "Hard"
        }
    }

    var choiceDetail: LocalizedStringResource {
        switch self {
        case .easy: "You could chat the whole time."
        case .moderate: "Short sentences, steady breathing."
        case .hard: "A few words at a time, at least in parts."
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
