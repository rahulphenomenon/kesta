import Foundation

/// What the athlete wants from training (onboarding step 1).
public enum TrainingGoal: String, CaseIterable, Codable, Sendable {
    case getFitter
    case trainForEvent
    case comeBack
}

/// A way to do cardio. Swimming is out of scope (docs/PRODUCT.md §1).
public enum CardioMode: String, CaseIterable, Codable, Sendable {
    case outdoorRun
    case treadmill
    case outdoorRide
    case indoorBike
    case rower
    case skiErg
    case elliptical
    case airBike
    case walkHike
    /// Pool or open water. The phone stays poolside: no live heart rate or GPS, and cues need
    /// waterproof headphones.
    case swim

    public var isOutdoor: Bool {
        switch self {
        case .outdoorRun, .outdoorRide, .walkHike: true
        default: false
        }
    }

    /// Hill repeats need a hill: outdoor running or walking only.
    public var supportsHills: Bool { self == .outdoorRun || self == .walkHike }

    /// Whether GPS distance and pace make sense: running, riding or walking outside.
    public var usesGPS: Bool { isOutdoor }

    /// Whether the phone can be used during the session (not for swimming).
    public var phoneInHand: Bool { self != .swim }
}

/// Training experience, self-declared and then gated by safety rules (docs/TRAINING.md §3, §6).
public enum TrainingLevel: Int, CaseIterable, Comparable, Codable, Sendable {
    case beginner = 0
    case intermediate = 1
    case advanced = 2

    public static func < (lhs: TrainingLevel, rhs: TrainingLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// How hard current training usually feels (onboarding step 3).
public enum UsualEffort: String, CaseIterable, Codable, Sendable {
    case easy
    case moderate
    case hard
}

/// The athlete's current routine (onboarding step 3).
public struct CurrentTraining: Hashable, Codable, Sendable {
    public var sessionsPerWeek: Int
    public var typicalMinutes: Int
    public var usualEffort: UsualEffort

    public init(sessionsPerWeek: Int, typicalMinutes: Int, usualEffort: UsualEffort) {
        self.sessionsPerWeek = sessionsPerWeek
        self.typicalMinutes = typicalMinutes
        self.usualEffort = usualEffort
    }

    /// Onboarding doesn't ask about the current routine. With no measured fitness, Kesta assumes
    /// an average adult: this routine gives the non-exercise estimate a middle activity rating and
    /// starts the plan at the beginner level, the safe default; the week-one fitness test then
    /// sets the real number.
    public static let unasked = CurrentTraining(sessionsPerWeek: 2, typicalMinutes: 30, usualEffort: .moderate)

    /// A routine that starts the plan at `level`, for when a measured VO2 max says where the
    /// athlete is rather than their routine.
    public static func matching(_ level: TrainingLevel) -> CurrentTraining {
        switch level {
        case .beginner: unasked
        case .intermediate: CurrentTraining(sessionsPerWeek: 3, typicalMinutes: 40, usualEffort: .moderate)
        case .advanced: CurrentTraining(sessionsPerWeek: 4, typicalMinutes: 50, usualEffort: .hard)
        }
    }

    /// The level this routine suggests, before safety gates.
    public var suggestedLevel: TrainingLevel {
        let weeklyMinutes = sessionsPerWeek * typicalMinutes
        if sessionsPerWeek >= 4, weeklyMinutes >= 180, usualEffort == .hard { return .advanced }
        if sessionsPerWeek >= 2, weeklyMinutes >= 75, usualEffort != .easy { return .intermediate }
        return .beginner
    }

    /// The NASA/JSC physical-activity rating (PA-R, 0–7) used by the Jackson et al. (1990)
    /// non-exercise VO2 max equation (Med Sci Sports Exerc 22:863–870), mapped from the routine.
    ///
    /// PA-R bands: 0 no regular activity; 2–3 regular light or recreational activity (2 under an
    /// hour a week, 3 an hour or more); 4–7 regular aerobic exercise (4 under 30 min a week,
    /// 5 30–60 min, 6 1–3 h, 7 over 3 h). "Easy" routines map to the light band, "moderate" and
    /// "hard" to the aerobic band.
    public var activityRating: Int {
        let weeklyMinutes = sessionsPerWeek * typicalMinutes
        guard weeklyMinutes > 0 else { return 0 }
        if usualEffort == .easy {
            return weeklyMinutes < 60 ? 2 : 3
        }
        switch weeklyMinutes {
        case ..<30: return 4
        case ..<60: return 5
        case ...180: return 6
        default: return 7
        }
    }
}

/// Biological sex as used by the published formulas. The formulas are binary; when the athlete
/// prefers not to say, Kesta uses the midpoint and labels the result an estimate.
extension TrainingLevel {
    /// The starting level a measured VO2 max suggests, against rough adult norms that fall about
    /// 0.3 ml/kg/min a year after 30. Above the norm for a trained adult: intermediate; well
    /// above: advanced. The safety gates in `TrainingRules.effectiveLevel` still apply.
    public static func suggested(vo2Max: Double, sex: FormulaSex, age: Int) -> TrainingLevel {
        let (intermediate, advanced): (Double, Double) = switch sex {
        case .male: (40, 50)
        case .female: (35, 44)
        case .unspecified: (37.5, 47)
        }
        let drop = Double(max(age - 30, 0)) * 0.3
        if vo2Max >= advanced - drop { return .advanced }
        if vo2Max >= intermediate - drop { return .intermediate }
        return .beginner
    }
}

public enum FormulaSex: String, CaseIterable, Codable, Sendable {
    case female
    case male
    case unspecified

    /// The coefficient the formulas use: 1 for male, 0 for female, 0.5 when unspecified.
    public var coefficient: Double {
        switch self {
        case .male: 1
        case .female: 0
        case .unspecified: 0.5
        }
    }
}

/// When and how long the athlete can train (onboarding step 6).
public struct Availability: Hashable, Codable, Sendable {
    /// Weekdays available, using `Calendar` numbering (1 = Sunday … 7 = Saturday).
    public var weekdays: Set<Int>
    /// The longest session that fits, in minutes. Plans respect it exactly.
    public var maxSessionMinutes: Int
    /// How many days a week the athlete wants to train. `nil` lets the level decide.
    public var sessionsPerWeek: Int?
    /// The weekday for the week's long workout, if the athlete has one.
    public var longDay: Int?

    public init(weekdays: Set<Int>, maxSessionMinutes: Int, sessionsPerWeek: Int? = nil, longDay: Int? = nil) {
        self.weekdays = weekdays
        self.maxSessionMinutes = maxSessionMinutes
        self.sessionsPerWeek = sessionsPerWeek
        self.longDay = longDay
    }
}

/// The PAR-Q+-style health screen (docs/TRAINING.md §6). Any `true` caps intensity at Steady
/// until the athlete confirms medical clearance.
public struct HealthScreen: Hashable, Codable, Sendable {
    public var heartCondition: Bool
    public var chestPain: Bool
    public var dizziness: Bool
    public var injury: Bool
    public var pregnancy: Bool
    public var clearedByDoctor: Bool

    public init(
        heartCondition: Bool = false,
        chestPain: Bool = false,
        dizziness: Bool = false,
        injury: Bool = false,
        pregnancy: Bool = false,
        clearedByDoctor: Bool = false
    ) {
        self.heartCondition = heartCondition
        self.chestPain = chestPain
        self.dizziness = dizziness
        self.injury = injury
        self.pregnancy = pregnancy
        self.clearedByDoctor = clearedByDoctor
    }

    public var hasFlag: Bool { heartCondition || chestPain || dizziness || injury || pregnancy }
}

/// Everything onboarding learns about the athlete.
public struct AthleteProfile: Hashable, Codable, Sendable {
    public var goal: TrainingGoal
    /// The event day, when the goal is an event. The first block is fitted to it.
    public var eventDate: Date?
    /// What the athlete is training for, in their words ("half marathon under 2 hours").
    public var eventGoal: String?
    public var modes: Set<CardioMode>
    public var current: CurrentTraining
    public var birthYear: Int
    public var sex: FormulaSex
    public var weightKg: Double
    public var heightCm: Double
    public var hrMax: Measured<Int>?
    public var hrRest: Measured<Int>?
    public var availability: Availability
    public var health: HealthScreen

    public init(
        goal: TrainingGoal,
        modes: Set<CardioMode>,
        current: CurrentTraining,
        birthYear: Int,
        sex: FormulaSex,
        weightKg: Double,
        heightCm: Double,
        hrMax: Measured<Int>? = nil,
        hrRest: Measured<Int>? = nil,
        availability: Availability,
        health: HealthScreen,
        eventDate: Date? = nil
    ) {
        self.goal = goal
        self.eventDate = eventDate
        self.modes = modes
        self.current = current
        self.birthYear = birthYear
        self.sex = sex
        self.weightKg = weightKg
        self.heightCm = heightCm
        self.hrMax = hrMax
        self.hrRest = hrRest
        self.availability = availability
        self.health = health
    }

    public func age(on date: Date, calendar: Calendar = .current) -> Int {
        calendar.component(.year, from: date) - birthYear
    }

    public var bodyMassIndex: Double {
        let meters = heightCm / 100
        return weightKg / (meters * meters)
    }
}

extension AthleteProfile {
    /// This profile with what an edit changed, for a profile that has moved on since the edit
    /// was worked out from `old`. What the edit left alone stays as it is here, and a health
    /// answer given in the meantime keeps its limit.
    public func applying(changesFrom old: AthleteProfile, to new: AthleteProfile) -> AthleteProfile {
        var merged = self
        func take<Value: Equatable>(_ field: WritableKeyPath<AthleteProfile, Value>) {
            if new[keyPath: field] != old[keyPath: field] { merged[keyPath: field] = new[keyPath: field] }
        }
        take(\.goal)
        take(\.eventDate)
        take(\.eventGoal)
        take(\.modes)
        take(\.current)
        take(\.birthYear)
        take(\.sex)
        take(\.weightKg)
        take(\.heightCm)
        take(\.hrMax)
        take(\.hrRest)
        take(\.availability)
        if new.health != old.health {
            merged.health = health == old.health ? new.health : health.tightened(toward: new.health)
        }
        return merged
    }
}
