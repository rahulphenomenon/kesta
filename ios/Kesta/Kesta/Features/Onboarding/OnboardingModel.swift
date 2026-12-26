import CoachKit
import Foundation
import Observation
import TrainingKit

/// How the athlete describes their current fitness.
enum FitnessAnswer: String, Hashable, Codable {
    case appleHealth
    case notSure
    case twelveMinuteRun
    case oneAndHalfMile
    case lab
}

/// Collects onboarding answers, checks each one, and builds the plan.
@MainActor
@Observable
final class OnboardingModel {
    var goal: TrainingGoal?
    var eventDate: Date?
    /// What the athlete is training for, in their words. Empty when they skipped it.
    var eventGoal = ""
    var modes: Set<CardioMode> = []
    var fitnessAnswer: FitnessAnswer = .notSure
    var cooperDistance = ""
    var mileMinutes = ""
    var mileSeconds = ""
    var labValue = ""
    var birthYear = ""
    /// Whether this year's birthday has been. Only asked of someone turning 18 this year.
    var hadBirthday: Bool?
    var sex: FormulaSex?
    var heightCm = ""
    var heightFeet = ""
    var heightInches = ""
    var weight = ""
    var knowsHeartRates = false
    var hrMax = ""
    var hrRest = ""
    /// Days the athlete can train. All of them until they rule some out.
    var weekdays: Set<Int> = Set(1...7)
    var daysPerWeek = 3
    /// The weekday for the long workout, or `nil` for no preference.
    var longDay: Int?
    var maxSessionMinutes: Int? = 45
    var health = HealthScreen()

    // From Apple Health, when the athlete connects it.
    private(set) var healthVO2Max: Measured<Double>?
    private(set) var healthRestingHeartRate: Measured<Int>?
    /// The sex Apple Health has, said back for the athlete to confirm. Never chosen for them.
    private(set) var healthSex: FormulaSex?
    /// Whether Apple Health has been read, so "nothing found" can be said honestly.
    private(set) var checkedHealth = false
    private(set) var filledBodyFromHealth = false

    /// The plan built at the end, shown on the reveal before it's saved.
    private(set) var result: PlanResult?
    private(set) var profile: AthleteProfile?
    private(set) var authorship: PlanAuthorship?

    /// The setup being changed, when there's already a plan. The body answers, heart rates and
    /// fitness then come from it instead of being asked again.
    var setup: OnboardingSetup?

    /// Whether heights and weights are typed in centimetres and kilograms.
    let usesMetric: Bool
    /// Whether running distances are typed in miles. The UK measures bodies in metric and roads
    /// in miles.
    let usesMiles: Bool
    let now: () -> Date
    private let calendar: Calendar

    init(usesMetric: Bool = Locale.current.measurementSystem != .us, usesMiles: Bool = Locale.current.measurementSystem != .metric, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.usesMetric = usesMetric
        self.usesMiles = usesMiles
        self.calendar = calendar
        self.now = now
    }

    // MARK: - Apple Health

    /// Takes what Apple Health has. Fields the athlete already typed are kept, and values outside
    /// the ranges typed answers must meet are ignored.
    /// - Parameter choosingFitness: true when the athlete asked for their fitness from Health.
    func fill(from snapshot: HealthService.Snapshot, choosingFitness: Bool = false) {
        checkedHealth = true
        healthVO2Max = snapshot.vo2Max.flatMap { (15...90).contains($0.value) ? $0 : nil }
        healthRestingHeartRate = snapshot.restingHeartRate.flatMap { (30...100).contains($0.value) ? $0 : nil }
        if choosingFitness, healthVO2Max != nil { fitnessAnswer = .appleHealth }
        var filled = false
        if birthYear.isEmpty, let year = snapshot.birthYear { birthYear = String(year); filled = true }
        healthSex = snapshot.sex
        if let cm = snapshot.heightCm {
            if usesMetric, heightCm.isEmpty { heightCm = String(Int(cm.rounded())); filled = true }
            if !usesMetric, heightFeet.isEmpty {
                let inches = Int((cm / 2.54).rounded())
                heightFeet = String(inches / 12)
                heightInches = String(inches % 12)
                filled = true
            }
        }
        if weight.isEmpty, let kg = snapshot.weightKg {
            weight = usesMetric ? kg.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(Locale(identifier: "en_US_POSIX"))) : String(Int((kg * 2.20462).rounded()))
            filled = true
        }
        filledBodyFromHealth = filled
    }

    /// The resting heart rate from Apple Health that the profile will use: only when the
    /// athlete hasn't typed one.
    var usedHealthRestingHeartRate: Measured<Int>? {
        knowsHeartRates && !hrRest.isEmpty ? nil : healthRestingHeartRate
    }

    // MARK: - Validation

    private struct Body {
        let birthYear: Int
        let sex: FormulaSex
        let heightCm: Double
        let weightKg: Double
    }

    private var parsedBody: Body? {
        guard let year = Int(birthYear), birthYear.count == 4, let sex, ageCheck == .oldEnough else { return nil }
        guard let age = typedAge, age <= Self.maximumAge else { return nil }
        guard let height = typedHeightCm, Self.heightRange.contains(height), let weightKg = typedWeightKg, Self.weightRange.contains(weightKg) else { return nil }
        return Body(birthYear: year, sex: sex, heightCm: height, weightKg: weightKg)
    }

    /// Plausible heights and weights, in centimetres and kilograms.
    static let heightRange = 120.0...230.0
    static let weightRange = 35.0...250.0

    /// The typed height in centimetres, whichever units it was typed in.
    var typedHeightCm: Double? {
        usesMetric
            ? Self.number(heightCm)
            : Self.number(heightFeet).map { feet in (feet * 12 + (Self.number(heightInches) ?? 0)) * 2.54 }
    }

    /// The typed weight in kilograms.
    var typedWeightKg: Double? {
        Self.number(weight).map { usesMetric ? $0 : $0 / 2.20462 }
    }

    /// The age the typed birth year gives this year, once all four digits are in.
    var typedAge: Int? {
        guard let year = Int(birthYear), birthYear.count == 4 else { return nil }
        return calendar.component(.year, from: now()) - year
    }

    static let maximumAge = 100

    /// Whether the typed birth year is old enough for Kesta. `nil` until it's a year.
    var ageCheck: AgeCheck? {
        guard let age = typedAge, age >= 0, let year = Int(birthYear) else { return nil }
        return AgeCheck(birthYear: year, hadBirthdayThisYear: hadBirthday, on: now(), calendar: calendar)
    }

    /// Whether the typed heart rates are in range. Either may be left empty.
    var heartRatesInRange: Bool { parsedHeartRates != nil }

    private var parsedHeartRates: (max: Int?, rest: Int?)? {
        let maxValue = Int(hrMax)
        let restValue = Int(hrRest)
        if let maxValue, !(120...220).contains(maxValue) { return nil }
        if let restValue, !(30...100).contains(restValue) { return nil }
        return (maxValue, restValue)
    }

    /// Parses a typed number, accepting either decimal separator the keypad may offer.
    private static func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: "."))
    }

    /// The VO2 max implied by a typed test result, if it's in a plausible range.
    var fitnessValue: Double? {
        switch fitnessAnswer {
        case .notSure:
            return nil
        case .appleHealth:
            return healthVO2Max?.value
        case .twelveMinuteRun:
            guard let distance = Self.number(cooperDistance) else { return nil }
            let meters = usesMiles ? distance * 1609.344 : distance
            guard (800...5000).contains(meters) else { return nil }
            return Formulas.cooperVO2Max(distanceMeters: meters)
        case .oneAndHalfMile:
            guard let minutes = Self.number(mileMinutes) else { return nil }
            let total = minutes + (Self.number(mileSeconds) ?? 0) / 60
            guard (7...30).contains(total) else { return nil }
            return Formulas.oneAndHalfMileVO2Max(timeMinutes: total)
        case .lab:
            guard let value = Self.number(labValue), (15...90).contains(value) else { return nil }
            return value
        }
    }

    // MARK: - Building the plan

    /// The profile from the answers, or `nil` while an answer is missing or out of range.
    func makeProfile() -> AthleteProfile? {
        if let setup { return changedProfile(from: setup.profile) }
        guard let goal, let body = parsedBody, let maxSessionMinutes else { return nil }
        let date = now()
        let heartRates = knowsHeartRates ? parsedHeartRates : nil
        var profile = AthleteProfile(
            goal: goal,
            modes: modes,
            current: currentTraining(sex: body.sex, age: calendar.component(.year, from: date) - body.birthYear),
            birthYear: body.birthYear,
            sex: body.sex,
            weightKg: body.weightKg,
            heightCm: body.heightCm,
            hrMax: heartRates?.max.map { Measured($0, provenance: Self.enteredByAthlete, recordedAt: date) },
            hrRest: heartRates?.rest.map { Measured($0, provenance: Self.enteredByAthlete, recordedAt: date) } ?? usedHealthRestingHeartRate,
            availability: availability(maxSessionMinutes: maxSessionMinutes),
            health: health,
            eventDate: goal == .trainForEvent ? eventDate : nil
        )
        profile.eventGoal = typedEventGoal
        return profile
    }

    /// Where a number the athlete typed came from, as it's shown beside it.
    static var enteredByAthlete: Provenance { .measured(source: String(localized: "Entered by you")) }

    /// The last setup with what was asked again changed: the goal, machines, schedule and
    /// health answers. The rest is kept as it was.
    private func changedProfile(from base: AthleteProfile) -> AthleteProfile? {
        guard let goal, !modes.isEmpty, let maxSessionMinutes else { return nil }
        var profile = base
        profile.goal = goal
        profile.eventDate = goal == .trainForEvent ? eventDate : nil
        profile.eventGoal = typedEventGoal
        profile.modes = modes
        profile.availability = availability(maxSessionMinutes: maxSessionMinutes)
        profile.health = health
        return profile
    }

    private func availability(maxSessionMinutes: Int) -> Availability {
        Availability(
            weekdays: weekdays,
            maxSessionMinutes: maxSessionMinutes,
            sessionsPerWeek: daysPerWeek,
            longDay: longDay.flatMap { weekdays.contains($0) ? $0 : nil }
        )
    }

    private var typedEventGoal: String? {
        let typed = eventGoal.trimmingCharacters(in: .whitespacesAndNewlines)
        return goal == .trainForEvent && !typed.isEmpty ? typed : nil
    }

    /// Onboarding doesn't ask about the current routine. A measured fitness (a test, a lab or
    /// Apple Health's VO2 max) sets the starting level; without one the plan starts from the
    /// population estimate and the safe beginner routine (docs/TRAINING.md §3).
    private func currentTraining(sex: FormulaSex, age: Int) -> CurrentTraining {
        guard fitnessAnswer != .notSure, let vo2Max = fitnessValue else { return .unasked }
        return .matching(.suggested(vo2Max: vo2Max, sex: sex, age: age))
    }

    /// Builds the first plan: the rules set the frame, the coach shapes it, and the rules check
    /// every choice as they build it. Without any model, the rules plan alone.
    func buildPlan(using coach: any Coach) async {
        guard result == nil, let profile = makeProfile() else { return }
        let date = setup?.start ?? now()
        let planner = RuleBasedPlanner(calendar: calendar)
        let outline = await coach.outlineBlock(for: planner.frame(for: profile, startingOn: date))
        guard !Task.isCancelled else { return }
        let fitness = startingFitness(for: profile, on: date)
        self.profile = profile
        authorship = PlanAuthorship(source: outline.source, reason: outline.value.reason, guidance: outline.value.guidance, promptVersion: outline.promptVersion)
        var result = planner.makeBlock(for: profile, fitness: fitness, startingOn: date, guidance: outline.value.guidance)
        if let easyUntil = setup?.easyUntil {
            result.block.easyOnlyUntil = easyUntil
            result.block.keepEasy(from: date)
        }
        self.result = result
    }

    /// The best starting VO2 max available, highest authority first (docs/TRAINING.md §5).
    private func startingFitness(for profile: AthleteProfile, on date: Date) -> FitnessEstimate {
        if let setup { return setup.fitness }
        switch fitnessAnswer {
        case .appleHealth:
            if let measured = healthVO2Max { return FitnessEstimate(vo2Max: measured.value, source: .appleHealth, measuredAt: measured.recordedAt) }
        case .lab:
            if let value = fitnessValue { return FitnessEstimate(vo2Max: value, source: .lab, measuredAt: date) }
        case .twelveMinuteRun:
            if let value = fitnessValue { return FitnessEstimate(vo2Max: value, source: .benchmark(.cooper12Minute), measuredAt: date) }
        case .oneAndHalfMile:
            if let value = fitnessValue { return FitnessEstimate(vo2Max: value, source: .benchmark(.oneAndHalfMile), measuredAt: date) }
        case .notSure:
            break
        }
        if let hrMax = profile.hrMax?.value, let hrRest = profile.hrRest?.value {
            return FitnessEstimate(vo2Max: Formulas.heartRateRatioVO2Max(hrMax: hrMax, hrRest: hrRest), source: .heartRateRatio, measuredAt: date)
        }
        return .nonExercise(for: profile, on: date)
    }
}
