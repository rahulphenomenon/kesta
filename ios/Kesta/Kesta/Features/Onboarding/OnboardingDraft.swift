import Foundation
import TrainingKit

/// A finished setup being changed: onboarding runs again over the current plan, with the last
/// answers filled in, and replaces it only when the new one is accepted.
struct OnboardingSetup {
    /// The profile the last plan was built from, moved on for the next block (`NextBlock`).
    var profile: AthleteProfile
    var fitness: FitnessEstimate
    /// The first day the new block may start.
    var start: Date
    /// Until when every session stays easy, after pain or feeling unwell (docs/TRAINING.md §6).
    var easyUntil: Date?
}

/// Answers given so far, so closing Kesta halfway through onboarding costs nothing. Kept on this
/// iPhone only, and readable only while it's unlocked: it can hold health answers.
struct OnboardingDraft: Codable, Equatable {
    /// The questions answered, in order. What to ask next follows from these.
    var answered: [OnboardingQuestion] = []
    var savedAt: Date
    var declinedHealth = false

    var goal: TrainingGoal?
    var eventDate: Date?
    var eventGoal = ""
    var modes: Set<CardioMode> = []
    var fitnessAnswer: FitnessAnswer = .notSure
    var cooperDistance = ""
    var mileMinutes = ""
    var mileSeconds = ""
    var labValue = ""
    var birthYear = ""
    var hadBirthday: Bool?
    var sex: FormulaSex?
    var heightCm = ""
    var heightFeet = ""
    var heightInches = ""
    var weight = ""
    var knowsHeartRates = false
    var hrMax = ""
    var hrRest = ""
    var weekdays: Set<Int> = Set(1...7)
    var daysPerWeek = 3
    var longDay: Int?
    var maxSessionMinutes: Int?
    var health = HealthScreen()

    /// Old answers say little about today, so a draft lasts a month.
    static let lifetime: TimeInterval = 30 * 86_400

    func isCurrent(on date: Date) -> Bool {
        !answered.isEmpty && date.timeIntervalSince(savedAt) < Self.lifetime
    }
}

/// Where the draft is kept. Best effort: a draft that can't be read or written means starting
/// from the first question, never an error.
struct OnboardingDraftStore {
    var url = URL.applicationSupportDirectory.appending(path: "onboarding-draft.json")

    func load() -> OnboardingDraft? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(OnboardingDraft.self, from: data)
    }

    func save(_ draft: OnboardingDraft) {
        guard let data = try? JSONEncoder().encode(draft) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
        // Half-given answers have no place in a backup.
        var file = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
    }

    func delete() {
        try? FileManager.default.removeItem(at: url)
    }
}

extension OnboardingModel {
    /// The answers as they stand, for the draft. Apple Health's values stay in Health and are
    /// read again.
    func draft(answered: [OnboardingQuestion], declinedHealth: Bool) -> OnboardingDraft {
        OnboardingDraft(
            answered: answered, savedAt: now(), declinedHealth: declinedHealth,
            goal: goal, eventDate: eventDate, eventGoal: eventGoal, modes: modes,
            fitnessAnswer: fitnessAnswer, cooperDistance: cooperDistance, mileMinutes: mileMinutes, mileSeconds: mileSeconds, labValue: labValue,
            birthYear: birthYear, hadBirthday: hadBirthday, sex: sex,
            heightCm: heightCm, heightFeet: heightFeet, heightInches: heightInches, weight: weight,
            knowsHeartRates: knowsHeartRates, hrMax: hrMax, hrRest: hrRest,
            weekdays: weekdays, daysPerWeek: daysPerWeek, longDay: longDay, maxSessionMinutes: maxSessionMinutes, health: health
        )
    }

    func restore(_ draft: OnboardingDraft) {
        goal = draft.goal
        // An event that has passed while Kesta was closed is asked for again.
        eventDate = draft.eventDate.flatMap { $0 > now() ? $0 : nil }
        eventGoal = draft.eventGoal
        modes = draft.modes
        fitnessAnswer = draft.fitnessAnswer
        cooperDistance = draft.cooperDistance
        mileMinutes = draft.mileMinutes
        mileSeconds = draft.mileSeconds
        labValue = draft.labValue
        birthYear = draft.birthYear
        hadBirthday = draft.hadBirthday
        sex = draft.sex
        heightCm = draft.heightCm
        heightFeet = draft.heightFeet
        heightInches = draft.heightInches
        weight = draft.weight
        knowsHeartRates = draft.knowsHeartRates
        hrMax = draft.hrMax
        hrRest = draft.hrRest
        weekdays = draft.weekdays
        daysPerWeek = draft.daysPerWeek
        longDay = draft.longDay
        maxSessionMinutes = draft.maxSessionMinutes
        health = draft.health
    }

    /// Fills in the last setup's answers, to change rather than give again.
    func prefill(from setup: OnboardingSetup) {
        let profile = setup.profile
        self.setup = setup
        goal = profile.goal
        eventDate = profile.eventDate
        eventGoal = profile.eventGoal ?? ""
        modes = profile.modes
        birthYear = String(profile.birthYear)
        sex = profile.sex
        weekdays = profile.availability.weekdays
        daysPerWeek = profile.availability.sessionsPerWeek ?? min(max(profile.current.sessionsPerWeek, 2), 6)
        longDay = profile.availability.longDay
        maxSessionMinutes = profile.availability.maxSessionMinutes
        health = profile.health
    }
}
