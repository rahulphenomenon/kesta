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
    /// The athlete is away from `from` through `through` but can still train on the days in
    /// `trainOn`. Each of those days gets the most valuable session of its week; the rest are
    /// skipped, never stacked later. After a lighter stretch the first hard session back eases in.
    case away(from: Date, through: Date, trainOn: Set<Date>)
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
    /// What the edit was worked out from, so it can be worked out again if the plan has moved on
    /// by the time the athlete confirms. Set by whoever holds the plan.
    public var basis: PlanEditBasis?

    public init(revision: PlanRevision, profile: AthleteProfile, basis: PlanEditBasis? = nil) {
        self.revision = revision
        self.profile = profile
        self.basis = basis
    }
}

/// The plan and the request behind a previewed edit.
public struct PlanEditBasis: Sendable {
    public var block: TrainingBlock
    public var profile: AthleteProfile
    /// The edit asked for. `nil` when the athlete changed their training setup by hand.
    public var edit: PlanEdit?

    public init(block: TrainingBlock, profile: AthleteProfile, edit: PlanEdit?) {
        self.block = block
        self.profile = profile
        self.edit = edit
    }
}

extension RuleBasedPlanner {
    /// Applies one edit under the training rules, from `today` on. Nothing in the past changes.
    /// While the block is easy-only after pain or feeling unwell (§6), no edit brings hard work
    /// back into those days.
    public func apply(_ edit: PlanEdit, to block: TrainingBlock, profile: AthleteProfile, today: Date, guidance: PlanGuidance? = nil) -> Result<PlanEditResult, PlanEditRefusal> {
        checked(edit, to: block, profile: profile, today: today, guidance: guidance).flatMap { result in
            let today = calendar.startOfDay(for: today)
            var result = result
            guard !result.revision.block.keepEasy(from: today).isEmpty else { return .success(result) }
            result.revision.changes = Self.changes(from: block, to: result.revision.block, after: today, calendar: calendar)
            return result.revision.isEmpty ? .failure(.nothingToChange) : .success(result)
        }
    }

    private func checked(_ edit: PlanEdit, to block: TrainingBlock, profile: AthleteProfile, today: Date, guidance: PlanGuidance?) -> Result<PlanEditResult, PlanEditRefusal> {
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
        case .away(let from, let through, let trainOn):
            return away(from: from, through: through, trainOn: trainOn, in: block, today: today, profile: profile)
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

    /// A stretch away with some days still free to train (`PlanEdit.away`).
    ///
    /// - Every planned session in the stretch is skipped, except on the days the athlete can train.
    /// - Each of those days gets the most valuable session of its week, in this order: a fitness
    ///   test, the hard session with the most hard work, the long session, an easy session. A hard
    ///   session only goes where it keeps a clear day from other hard days and tests (§3); if it
    ///   can't, the next in line goes there instead.
    /// - When the stretch takes out more than one session, the first hard session after it has
    ///   one rep fewer, so the athlete eases back in rather than jumping straight back to full load.
    private func away(from: Date, through: Date, trainOn: Set<Date>, in block: TrainingBlock, today: Date, profile: AthleteProfile) -> Result<PlanEditResult, PlanEditRefusal> {
        let start = max(calendar.startOfDay(for: from), today)
        let end = calendar.startOfDay(for: through)
        guard end >= start else { return .failure(.inThePast) }
        func inStretch(_ date: Date) -> Bool { let day = calendar.startOfDay(for: date); return day >= start && day <= end }
        let affected = block.sessions.filter { $0.status == .planned && inStretch($0.date) }
        guard !affected.isEmpty else { return .failure(.noSessionThatDay) }
        let freeDays = trainOn.map { calendar.startOfDay(for: $0) }.filter(inStretch).sorted()

        func value(_ session: PlannedSession) -> Int {
            if session.benchmark != nil { return 1_000_000 }
            if session.isHard { return 100_000 + session.structure.hardSeconds }
            if session.archetype == .longAerobic { return 10_000 + session.structure.totalSeconds }
            return session.structure.totalSeconds
        }
        func weekIndex(_ date: Date) -> Int {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: block.startDate), to: calendar.startOfDay(for: date)).day ?? 0
            return min(max(days / 7, 0), block.weeks.count - 1)
        }
        func gap(_ a: Date, _ b: Date) -> Int {
            abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day ?? 7)
        }

        func nearestFreeDay(_ date: Date) -> Date? {
            freeDays.min { gap($0, date) < gap($1, date) }
        }

        var revised = block
        var placed: [(session: PlannedSession, day: Date)] = []
        var used = Set<UUID>()
        for day in freeDays {
            // Candidates: the sessions this stretch takes out that are nearer this free day than
            // any other, best first.
            let candidates = affected
                .filter { !used.contains($0.id) && nearestFreeDay($0.date) == day }
                .sorted { value($0) > value($1) }
            // Hard days the athlete will still do: outside the stretch, plus ones placed already.
            let otherHard = block.sessions.filter { $0.status != .skipped && ($0.isHard || $0.benchmark != nil) && !inStretch($0.date) }.map(\.date)
                + placed.filter { $0.session.isHard || $0.session.benchmark != nil }.map(\.day)
            guard let pick = candidates.first(where: { candidate in
                !(candidate.isHard || candidate.benchmark != nil) || !otherHard.contains { gap($0, day) < 2 }
            }) else { continue }
            used.insert(pick.id)
            placed.append((pick, day))
        }

        for session in affected where !used.contains(session.id) {
            revised.mutateSession(session.id) { $0.status = .skipped }
        }
        for (session, day) in placed where !calendar.isDate(session.date, inSameDayAs: day) {
            for week in revised.weeks.indices { revised.weeks[week].sessions.removeAll { $0.id == session.id } }
            var moved = session
            moved.date = day
            let week = weekIndex(day)
            revised.weeks[week].sessions.append(moved)
            revised.weeks[week].sessions.sort { $0.date < $1.date }
        }

        // Easing back in after a lighter stretch.
        // One rep fewer, or more rest between reps when the reps are already at their minimum.
        if affected.count - placed.count >= 2,
           let back = revised.sessions.filter({ $0.status == .planned && $0.isHard && $0.benchmark == nil && calendar.startOfDay(for: $0.date) > end }).min(by: { $0.date < $1.date }),
           let lighter = back.structure.withMainSetReps(delta: -1, minimum: TrainingRules.minimumReps(for: back.archetype))
               ?? back.structure.withMainSetRecovery(extraSeconds: TrainingRules.slowRecoveryExtraSeconds) {
            revised.mutateSession(back.id) { $0.structure = lighter }
        }

        revised.revision += 1
        let changes = Self.changes(from: block, to: revised, after: today, calendar: calendar)
        guard !changes.isEmpty else { return .failure(.nothingToChange) }
        return .success(PlanEditResult(revision: PlanRevision(block: revised, changes: changes, notes: []), profile: profile))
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
