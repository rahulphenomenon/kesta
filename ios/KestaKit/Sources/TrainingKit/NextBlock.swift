import Foundation

/// Setting up the block after this one, from what's already known about the athlete.
public enum NextBlock {
    /// The first day the next block may start: today, unless today's or yesterday's training
    /// says otherwise. Trained today, it starts tomorrow; and never the day after a hard
    /// session, so two hard days can't meet where the blocks join (docs/TRAINING.md §3).
    public static func startDate(after records: [SessionRecord], on now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        func day(_ record: SessionRecord, plus days: Int) -> Date? {
            calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: record.startedAt))
        }
        let recent = records.filter { $0.startedAt <= now }
        let afterLast = recent.max { $0.startedAt < $1.startedAt }.flatMap { day($0, plus: 1) }
        let afterHard = recent
            .filter { IntensitySplit.of($0).hardSeconds > 0 }
            .max { $0.startedAt < $1.startedAt }
            .flatMap { day($0, plus: 2) }
        return [today, afterLast, afterHard].compactMap { $0 }.max() ?? today
    }

    /// The profile the next block is built from. An event that has passed becomes getting
    /// fitter, and a measured VO2 max sets the level, at most one above the block just done.
    /// Everything else, the health answers included, stays as the athlete gave it.
    public static func profile(from profile: AthleteProfile, after block: TrainingBlock, fitness: FitnessEstimate, startingOn start: Date, calendar: Calendar = .current) -> AthleteProfile {
        var next = profile
        if next.goal == .trainForEvent, let event = next.eventDate, calendar.startOfDay(for: event) < calendar.startOfDay(for: start) {
            next.goal = .getFitter
            next.eventDate = nil
            next.eventGoal = nil
        }
        if FitnessTrend.isMeasured(fitness) {
            let suggested = TrainingLevel.suggested(vo2Max: fitness.vo2Max, sex: next.sex, age: next.age(on: start, calendar: calendar))
            let ceiling = TrainingLevel(rawValue: block.level.rawValue + 1) ?? .advanced
            next.current = .matching(min(suggested, ceiling))
        }
        return next
    }
}

/// Whether someone is old enough for Kesta, from a birth year alone.
public enum AgeCheck: Hashable, Sendable {
    case oldEnough
    case tooYoung
    /// They turn the minimum age this year, so it depends on whether their birthday has been.
    case needsBirthday

    public init(birthYear: Int, hadBirthdayThisYear: Bool? = nil, on date: Date, calendar: Calendar = .current) {
        let turning = calendar.component(.year, from: date) - birthYear
        if turning > TrainingRules.minimumAge {
            self = .oldEnough
        } else if turning < TrainingRules.minimumAge {
            self = .tooYoung
        } else if let hadBirthdayThisYear {
            self = hadBirthdayThisYear ? .oldEnough : .tooYoung
        } else {
            self = .needsBirthday
        }
    }
}

extension TrainingRules {
    /// Whether a changed profile makes the plan safer to follow: a lower intensity cap, a lower
    /// level, or a new health answer. Such a change applies at once and is never held for review.
    public static func tightensSafety(from old: AthleteProfile, to new: AthleteProfile, on date: Date) -> Bool {
        func answers(_ health: HealthScreen) -> [Bool] {
            [health.heartCondition, health.chestPain, health.dizziness, health.injury, health.pregnancy]
        }
        let newFlag = zip(answers(old.health), answers(new.health)).contains { !$0 && $1 }
        let clearanceWithdrawn = old.health.clearedByDoctor && !new.health.clearedByDoctor && new.health.hasFlag
        return newFlag || clearanceWithdrawn
            || intensityCap(for: new) < intensityCap(for: old)
            || effectiveLevel(for: new, on: date) < effectiveLevel(for: old, on: date)
    }
}

extension HealthScreen {
    /// These answers with only the safer part of `new` taken on: what now applies is added, a
    /// withdrawn clearance is withdrawn, and nothing that limits intensity is removed. A clearance
    /// given before a new answer doesn't cover it.
    public func tightened(toward new: HealthScreen) -> HealthScreen {
        var safer = self
        safer.heartCondition = heartCondition || new.heartCondition
        safer.chestPain = chestPain || new.chestPain
        safer.dizziness = dizziness || new.dizziness
        safer.injury = injury || new.injury
        safer.pregnancy = pregnancy || new.pregnancy
        let hasNewAnswer = safer != self
        // Clearance only means something while an answer needs it, so removing the last answer
        // withdraws nothing yet: that change is still to be reviewed.
        safer.clearedByDoctor = clearedByDoctor && !hasNewAnswer && (new.clearedByDoctor || !new.hasFlag)
        return safer
    }
}

extension TrainingBlock {
    /// Eases every session still to come from `cutoff` to the athlete's intensity cap, their own
    /// workouts included. A health answer limits what's already in the plan too (§2).
    public mutating func capIntensity(for profile: AthleteProfile, from cutoff: Date) {
        let cap = TrainingRules.intensityCap(for: profile)
        guard cap < .veryHard else { return }
        for week in weeks.indices {
            for index in weeks[week].sessions.indices where weeks[week].sessions[index].status == .planned && weeks[week].sessions[index].date >= cutoff {
                weeks[week].sessions[index].structure = TrainingRules.clamp(weeks[week].sessions[index].structure, to: cap)
            }
        }
    }
}
