import Foundation

/// One change the athlete asks for, in words or in Settings. The rules decide whether it's
/// allowed and what it does to the plan; a model only ever proposes one of these.
public enum PlanEdit: Hashable, Codable, Sendable {
    /// Train on these machines from now on.
    case setMachines(Set<CardioMode>)
    /// Train on these weekdays (1 = Sunday … 7 = Saturday).
    case setDays(Set<Int>)
    case setDaysPerWeek(Int)
    /// The weekday for the long session, or none.
    case setLongDay(Int?)
    case setLongestSession(minutes: Int)
    /// Do one session on a different machine.
    case swapMachine(session: Date, to: CardioMode)
    /// Move one session to another day.
    case move(session: Date, to: Date)
    /// The athlete is away: these days' sessions are skipped, never stacked later.
    case skip(from: Date, through: Date)
    /// Put a workout the athlete built on a day: in place of that day's session, or on a free
    /// day inside the block.
    case place(PlannedSession, on: Date)
}

/// Why the rules turned an edit down, said plainly to the athlete.
public enum PlanEditRefusal: Error, Hashable, Sendable {
    case noSessionThatDay
    case inThePast
    case outsideTheBlock
    case dayTaken
    /// Two hard days would be back to back.
    case hardDaysTooClose
    /// Hard intervals need a machine suited to them (not walking or swimming).
    case machineNotForIntervals
    /// The fitness test needs a machine its protocol allows.
    case machineNotForTest
    case noMachines
    case noDays
    case tooShort(minimumMinutes: Int)
    case nothingToChange
    /// A fitness test stays where it is; a built workout can't take its place.
    case wouldReplaceTest
    /// Hard work the day after a fitness test (§3).
    case tooCloseToTest
}

/// The outcome of an edit: the revised plan and profile, for a preview the athlete confirms.
public struct PlanEditResult: Sendable {
    public var revision: PlanRevision
    public var profile: AthleteProfile

    public init(revision: PlanRevision, profile: AthleteProfile) {
        self.revision = revision
        self.profile = profile
    }
}

extension RuleBasedPlanner {
    /// Applies one edit under the training rules, from `today` on. Nothing in the past changes.
    public func apply(_ edit: PlanEdit, to block: TrainingBlock, profile: AthleteProfile, today: Date, guidance: PlanGuidance? = nil) -> Result<PlanEditResult, PlanEditRefusal> {
        let today = calendar.startOfDay(for: today)
        var profile = profile

        func replanned() -> Result<PlanEditResult, PlanEditRefusal> {
            let revision = replan(block, for: profile, from: today, guidance: guidance)
            return revision.isEmpty ? .failure(.nothingToChange) : .success(PlanEditResult(revision: revision, profile: profile))
        }

        switch edit {
        case .setMachines(let modes):
            guard !modes.isEmpty else { return .failure(.noMachines) }
            profile.modes = modes
            return replanned()
        case .setDays(let days):
            let days = days.filter { (1...7).contains($0) }
            guard !days.isEmpty else { return .failure(.noDays) }
            profile.availability.weekdays = days
            if let long = profile.availability.longDay, !days.contains(long) { profile.availability.longDay = nil }
            return replanned()
        case .setDaysPerWeek(let count):
            profile.availability.sessionsPerWeek = min(max(count, 1), 7)
            return replanned()
        case .setLongDay(let day):
            if let day, !profile.availability.weekdays.contains(day) { return .failure(.noDays) }
            profile.availability.longDay = day
            return replanned()
        case .setLongestSession(let minutes):
            guard minutes >= TrainingRules.minimumEasyMinutes else { return .failure(.tooShort(minimumMinutes: TrainingRules.minimumEasyMinutes)) }
            profile.availability.maxSessionMinutes = minutes
            return replanned()
        case .swapMachine(let date, let mode):
            guard let session = planned(on: date, in: block, today: today) else { return refusal(for: date, in: block, today: today) }
            guard session.mode != mode else { return .failure(.nothingToChange) }
            if let test = session.benchmark, !test.modes.contains(mode) { return .failure(.machineNotForTest) }
            if session.isHard, session.benchmark == nil, mode == .swim || mode == .walkHike { return .failure(.machineNotForIntervals) }
            return single(block, today: today, profile: profile) { $0.mutateSession(session.id) { $0.mode = mode } }
        case .move(let date, let target):
            guard let session = planned(on: date, in: block, today: today) else { return refusal(for: date, in: block, today: today) }
            let target = calendar.startOfDay(for: target)
            guard target >= today else { return .failure(.inThePast) }
            guard let end = block.sessions.map(\.date).max(), target <= end, target >= calendar.startOfDay(for: block.startDate) else { return .failure(.outsideTheBlock) }
            guard target != calendar.startOfDay(for: session.date) else { return .failure(.nothingToChange) }
            guard !block.sessions.contains(where: { $0.id != session.id && calendar.isDate($0.date, inSameDayAs: target) }) else { return .failure(.dayTaken) }
            if session.isHard {
                let close = block.sessions.contains { other in
                    other.id != session.id && other.isHard && abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: other.date), to: target).day ?? 7) < 2
                }
                if close { return .failure(.hardDaysTooClose) }
            }
            return single(block, today: today, profile: profile) { moved in
                var copy = session
                copy.date = target
                for week in moved.weeks.indices { moved.weeks[week].sessions.removeAll { $0.id == session.id } }
                let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: moved.startDate), to: target).day ?? 0
                let week = min(max(days / 7, 0), moved.weeks.count - 1)
                moved.weeks[week].sessions.append(copy)
                moved.weeks[week].sessions.sort { $0.date < $1.date }
            }
        case .place(let workout, let date):
            return place(workout, on: date, in: block, today: today, profile: profile)
        case .skip(let from, let through):
            let start = max(calendar.startOfDay(for: from), today)
            let end = calendar.startOfDay(for: through)
            let affected = block.sessions.filter { $0.status == .planned && $0.date >= start && calendar.startOfDay(for: $0.date) <= end }
            guard !affected.isEmpty else { return .failure(.noSessionThatDay) }
            var revised = block
            for session in affected { revised.mutateSession(session.id) { $0.status = .skipped } }
            revised.revision += 1
            let changes = affected.map { PlanChange(kind: .removed, date: calendar.startOfDay(for: $0.date), before: $0, after: nil) }
            return .success(PlanEditResult(revision: PlanRevision(block: revised, changes: changes, notes: []), profile: profile))
        }
    }

    /// A built workout on a day. It replaces a planned session that day (never a fitness test)
    /// or fills a free day. Hard work keeps a clear day from every other hard session and from a
    /// fitness test either side (§3: no hard days back to back, none the day after a test).
    private func place(_ workout: PlannedSession, on date: Date, in block: TrainingBlock, today: Date, profile: AthleteProfile) -> Result<PlanEditResult, PlanEditRefusal> {
        let day = calendar.startOfDay(for: date)
        guard day >= today else { return .failure(.inThePast) }
        guard let end = block.sessions.map(\.date).max(), day <= calendar.startOfDay(for: end), day >= calendar.startOfDay(for: block.startDate) else { return .failure(.outsideTheBlock) }
        let sameDay = block.sessions.filter { calendar.isDate($0.date, inSameDayAs: day) }
        if sameDay.contains(where: { $0.status == .completed }) { return .failure(.dayTaken) }
        if sameDay.contains(where: { $0.status == .planned && $0.benchmark != nil }) { return .failure(.wouldReplaceTest) }
        let replaced = sameDay.first { $0.status == .planned }

        var session = workout
        session.id = replaced?.id ?? workout.id
        session.date = day
        session.status = .planned
        session.structure = TrainingRules.clamp(session.structure, to: TrainingRules.intensityCap(for: profile))
        if session.isHard {
            let others = block.sessions.filter { $0.id != replaced?.id && $0.status != .skipped }
            func gap(_ other: PlannedSession) -> Int {
                abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: other.date), to: day).day ?? 7)
            }
            if others.contains(where: { $0.benchmark != nil && gap($0) < 2 }) { return .failure(.tooCloseToTest) }
            if others.contains(where: { $0.isHard && gap($0) < 2 }) { return .failure(.hardDaysTooClose) }
        }
        return single(block, today: today, profile: profile) { revised in
            for week in revised.weeks.indices {
                revised.weeks[week].sessions.removeAll { $0.id == session.id }
            }
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: revised.startDate), to: day).day ?? 0
            let week = min(max(days / 7, 0), revised.weeks.count - 1)
            revised.weeks[week].sessions.append(session)
            revised.weeks[week].sessions.sort { $0.date < $1.date }
        }
    }

    private func planned(on date: Date, in block: TrainingBlock, today: Date) -> PlannedSession? {
        block.sessions.first { $0.status == .planned && $0.date >= today && calendar.isDate($0.date, inSameDayAs: date) }
    }

    private func refusal(for date: Date, in block: TrainingBlock, today: Date) -> Result<PlanEditResult, PlanEditRefusal> {
        calendar.startOfDay(for: date) < today ? .failure(.inThePast) : .failure(.noSessionThatDay)
    }

    private func single(_ block: TrainingBlock, today: Date, profile: AthleteProfile, _ change: (inout TrainingBlock) -> Void) -> Result<PlanEditResult, PlanEditRefusal> {
        var revised = block
        change(&revised)
        revised.revision += 1
        let changes = Self.changes(from: block, to: revised, after: today, calendar: calendar)
        guard !changes.isEmpty else { return .failure(.nothingToChange) }
        return .success(PlanEditResult(revision: PlanRevision(block: revised, changes: changes, notes: []), profile: profile))
    }
}
