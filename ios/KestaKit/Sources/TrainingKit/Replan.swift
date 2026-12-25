import Foundation

/// A session that a plan edit changes, for the preview before it's applied.
public struct PlanChange: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case added
        case removed
        case changed
    }

    public var kind: Kind
    public var date: Date
    public var before: PlannedSession?
    public var after: PlannedSession?
}

/// A plan after an edit, with what changed, for the athlete to confirm or undo.
public struct PlanRevision: Sendable {
    public var block: TrainingBlock
    public var changes: [PlanChange]
    public var notes: [PlanNote]

    public var isEmpty: Bool { changes.isEmpty }
}

extension RuleBasedPlanner {
    /// Rebuilds the rest of a block for a changed profile (machines, days, long day, longest
    /// session) without touching what's already happened.
    ///
    /// - The block keeps its start, its starting fitness and its target, so progress still counts.
    /// - Sessions before `date`, every finished or skipped session, and every workout the athlete
    ///   placed themselves stay exactly as they were.
    /// - Sessions from `date` on come from the rules for the new profile, at the same point in the
    ///   block, so the phases and progression carry on rather than starting over.
    /// - A new hard session is never placed the day before or after a kept hard session.
    /// - Everything still to come stays within the athlete's intensity cap, their own workouts
    ///   included.
    /// - An easy-only week after pain or feeling unwell stays easy (§6).
    public func replan(_ block: TrainingBlock, for profile: AthleteProfile, from date: Date, guidance: PlanGuidance? = nil) -> PlanRevision {
        let cutoff = calendar.startOfDay(for: date)
        let startDay = calendar.startOfDay(for: block.startDate)
        let fresh = makeBlock(for: profile, fitness: block.startingFitness, startingOn: startDay, guidance: guidance)

        // A workout the athlete put in the plan themselves stays, like what already happened.
        let kept = block.sessions.filter { $0.date < cutoff || $0.status != .planned || $0.archetype == .custom }
        let keptDays = Set(kept.map { calendar.startOfDay(for: $0.date) })
        let keptHard = kept.filter(\.isHard).map { calendar.startOfDay(for: $0.date) }

        var weeks = fresh.block.weeks.map { week in
            var week = week
            week.sessions = week.sessions.filter { $0.date >= cutoff && !keptDays.contains(calendar.startOfDay(for: $0.date)) }
            return week
        }
        guard !weeks.isEmpty else { return PlanRevision(block: block, changes: [], notes: fresh.notes) }

        // A session the rules already adjusted after a rating (one rep fewer, more rest) keeps
        // that adjustment when the same kind of session stays on the same day.
        let added = profile.modes.subtracting(Set(block.sessions.filter { $0.status == .planned && $0.date >= cutoff }.map(\.mode)))
        let oldByDay = Dictionary(block.sessions.filter { $0.date >= cutoff && $0.status == .planned }.map { (calendar.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { first, _ in first })
        for week in weeks.indices {
            for index in weeks[week].sessions.indices {
                let session = weeks[week].sessions[index]
                if let old = oldByDay[calendar.startOfDay(for: session.date)], old.archetype == session.archetype {
                    weeks[week].sessions[index].id = old.id
                    weeks[week].sessions[index].structure = old.structure
                    // The machine stays too while it's still one of the athlete's, so a new
                    // machine only moves the sessions it has to.
                    // A newly added machine keeps the sessions the rules gave it.
                    if profile.modes.contains(old.mode), !added.contains(session.mode) { weeks[week].sessions[index].mode = old.mode }
                    if session.archetype == .benchmark { weeks[week].sessions[index].benchmark = old.benchmark }
                }
            }
        }

        // Hard days must not meet a kept hard day across the cut.
        for week in weeks.indices {
            let easyMinutes = weeks[week].sessions.first { $0.archetype == .easyAerobic }?.structure.totalMinutes ?? TrainingRules.minimumEasyMinutes
            for index in weeks[week].sessions.indices {
                let session = weeks[week].sessions[index]
                guard session.isHard else { continue }
                let day = calendar.startOfDay(for: session.date)
                let close = keptHard.contains { abs(calendar.dateComponents([.day], from: $0, to: day).day ?? 7) < 2 }
                if close {
                    weeks[week].sessions[index] = PlannedSession(
                        id: session.id, date: session.date, archetype: .easyAerobic, mode: session.mode,
                        structure: SessionBuilder.easyAerobic(minutes: easyMinutes)
                    )
                }
            }
        }

        // What already happened goes back into the week it happened in.
        for session in kept {
            let days = calendar.dateComponents([.day], from: startDay, to: calendar.startOfDay(for: session.date)).day ?? 0
            let week = min(max(days / 7, 0), weeks.count - 1)
            weeks[week].sessions.append(session)
        }
        for week in weeks.indices { weeks[week].sessions.sort { $0.date < $1.date } }

        var revised = block
        revised.goal = profile.goal
        revised.level = fresh.block.level
        revised.weeks = weeks
        revised.revision += 1
        revised.keepEasy(from: cutoff)
        // The athlete's own workouts are kept, but a health answer limits those too (§2).
        revised.capIntensity(for: profile, from: cutoff)
        return PlanRevision(block: revised, changes: Self.changes(from: block, to: revised, after: cutoff, calendar: calendar), notes: fresh.notes)
    }

    /// The planned sessions on or after `cutoff` that differ between two versions of a block.
    public static func changes(from old: TrainingBlock, to new: TrainingBlock, after cutoff: Date, calendar: Calendar) -> [PlanChange] {
        func byDay(_ block: TrainingBlock) -> [Date: PlannedSession] {
            Dictionary(block.sessions.filter { $0.date >= cutoff && $0.status == .planned }.map { (calendar.startOfDay(for: $0.date), $0) }, uniquingKeysWith: { first, _ in first })
        }
        let before = byDay(old)
        let after = byDay(new)
        return Set(before.keys).union(after.keys).sorted().compactMap { day in
            switch (before[day], after[day]) {
            case let (old?, new?):
                let same = old.archetype == new.archetype && old.mode == new.mode && old.structure == new.structure && old.benchmark == new.benchmark && old.customName == new.customName
                return same ? nil : PlanChange(kind: .changed, date: day, before: old, after: new)
            case let (old?, nil):
                return PlanChange(kind: .removed, date: day, before: old, after: nil)
            case let (nil, new?):
                return PlanChange(kind: .added, date: day, before: nil, after: new)
            case (nil, nil):
                return nil
            }
        }
    }
}
