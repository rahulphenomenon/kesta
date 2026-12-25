import CoachKit
import Foundation
import TrainingKit

/// The short things Kai says that code writes, from real state: on Today, in session receipts
/// and after a plan change. Nothing here comes from a model, so every word is a fact the app
/// holds.
enum KaiLines {
    // MARK: - Names

    /// How Kai refers to a session in a sentence: "your test", "your 4 × 4 min".
    static func subject(_ session: PlannedSession) -> String {
        if session.benchmark != nil { return String(localized: "your test") }
        return String(localized: "your \(inlineName(session))")
    }

    /// A session's name for the middle of a sentence: archetype names in lower case, a built
    /// workout's own name as typed.
    static func inlineName(_ session: PlannedSession) -> String {
        let name = String(localized: SessionCopy.name(for: session))
        if session.archetype == .custom, let custom = session.customName, !custom.isEmpty { return name }
        guard let first = name.first, first.isUppercase else { return name }
        return first.lowercased() + name.dropFirst()
    }

    static func weekday(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return String(localized: "today") }
        if Calendar.current.isDateInTomorrow(date) { return String(localized: "tomorrow") }
        return date.formatted(.dateTime.weekday(.wide))
    }

    // MARK: - Plan changes

    /// A session the change moves from one day to another.
    struct Move {
        var session: PlannedSession
        var to: Date
    }

    /// Sessions the change moves to another day: the same session leaving one day and
    /// landing on another.
    static func moves(in lines: [ChangeLine]) -> [Move] {
        lines.compactMap { line in
            guard let before = line.before, line.after == nil,
                  let landing = lines.first(where: { $0.after?.id == before.id && !Calendar.current.isDate($0.date, inSameDayAs: line.date) }),
                  let after = landing.after
            else { return nil }
            return Move(session: after, to: landing.date)
        }
    }

    /// How many sessions the change touches, counting a move once.
    static func sessionCount(_ lines: [ChangeLine]) -> Int {
        max(lines.count - moves(in: lines).count, 0)
    }

    /// A plan change's title in plain words: "Your test moves to Tuesday".
    static func changeTitle(_ lines: [ChangeLine], fallback: String) -> String {
        let moves = moves(in: lines)
        if let move = moves.first, sessionCount(lines) == 1 {
            return String(localized: "\(capitalized(subject(move.session))) moves to \(weekday(move.to))")
        }
        let skipped = lines.filter { $0.after == nil && $0.before != nil }.count - moves.count
        let changed = lines.filter { $0.kind == .changed }
        if changed.count == lines.count, changed.count == 1, let after = changed.first?.after {
            return String(localized: "\(capitalized(subject(after))) changes on \(weekday(after.date))")
        }
        if skipped > 0, moves.isEmpty, skipped == lines.count {
            return skipped == 1 ? String(localized: "One session comes out") : String(localized: "\(skipped) sessions come out")
        }
        return fallback
    }

    /// Kai's line once a change is applied: "Done. Your test is on Tuesday."
    static func applied(_ lines: [ChangeLine]) -> String {
        let moves = moves(in: lines)
        if moves.count == 1, let move = moves.first {
            return String(localized: "Done. \(capitalized(subject(move.session))) is on \(weekday(move.to)).")
        }
        if let next = lines.compactMap(\.after).sorted(by: { $0.date < $1.date }).first(where: { $0.date >= Calendar.current.startOfDay(for: .now) }) {
            return String(localized: "Done. Your plan is updated, starting with \(inlineName(next)) \(onDay(next.date)).")
        }
        return String(localized: "Done. Your plan is updated.")
    }

    static let undone = String(localized: "Put back. Your plan is as it was.")

    // MARK: - Session receipts

    /// "4 × 4 min done · 31 min · rated Right"
    static func receipt(_ done: CompletedSession, in block: TrainingBlock) -> String {
        let record = done.record
        let name = String(localized: SessionCopy.name(for: ProgressModel.planned(for: done, in: block)))
        let minutes = max(Int((Double(record.activeSeconds) / 60).rounded()), 1)
        var parts = [record.endedEarly ? String(localized: "\(name) ended early") : String(localized: "\(name) done"), String(localized: "\(minutes) min")]
        if let rating = record.rating {
            parts.append(String(localized: "rated \(String(localized: rating.name))"))
        }
        return parts.joined(separator: " · ")
    }

    /// What Kai changed mid-session and why, one sentence per change.
    static func adaptations(_ record: SessionRecord) -> String? {
        guard !record.adaptations.isEmpty else { return nil }
        return record.adaptations.map { adaptation in
            String(localized: "Mid-session \(adaptation.trigger.because), so I said: “\(adaptation.line)”")
        }.joined(separator: "\n\n")
    }

    /// Kai's word after a session: a short well done, then plainly what it changed in the plan.
    /// "Nice work on the 4 × 4 min. Your 4 × 4 min on Thursday has one rep fewer, 3 instead
    /// of 4, since that one felt too hard." A fitness test reports what it measured instead.
    static func afterSession(_ done: CompletedSession, snapshot: TrainingStore.Snapshot) -> String {
        let record = done.record
        let block = snapshot.block
        // After pain or feeling unwell, no praise: what matters is rest and care.
        if let safety = SessionLines.safetyDebrief(for: record) {
            return "\(safety) \(planChange(done, block: block))"
        }
        if record.archetype == .benchmark {
            return afterTest(record, snapshot: snapshot)
        }
        let name = inlineName(ProgressModel.planned(for: done, in: block))
        let opening: String = if record.endedEarly {
            String(localized: "Thanks for getting the \(name) started.")
        } else {
            switch record.rating {
            case .tooHard?: String(localized: "That \(name) was a tough one, and you got through it.")
            case .hard?: String(localized: "Solid work on the \(name).")
            default: String(localized: "Nice work on the \(name).")
            }
        }
        return "\(opening) \(planChange(done, block: block))"
    }

    /// What a session changed in the plan, as one sentence.
    static func planChange(_ done: CompletedSession, block: TrainingBlock) -> String {
        let record = done.record
        guard let adjustment = done.adjustment else {
            if record.reportedPainOrUnwell { return String(localized: "Only easy sessions for the next week. Your plan already has nothing harder in it.") }
            if record.archetype == .custom { return String(localized: "It was a workout of your own, so your plan stays as it is.") }
            if record.rating == nil { return String(localized: "No rating this time, so your plan carries on as it is.") }
            return String(localized: "Your plan carries on as it is.")
        }
        let next = block.sessions.first { $0.id == adjustment.sessionID }
        let subject = next.map { String(localized: "Your \(inlineName($0)) \(onDay($0.date))") } ?? String(localized: "Your next one")
        let reason = record.cutShort && record.rating != .tooHard
            ? String(localized: "this one was cut short")
            : String(localized: "that one felt too hard")
        switch adjustment.kind {
        case .asPlanned:
            return String(localized: "\(subject) steps up as planned.")
        case .repeatSession:
            return String(localized: "\(subject) repeats this one instead of stepping up, since it felt hard.")
        case .fewerReps(let from, let to):
            return String(localized: "\(subject) has one rep fewer, \(to) instead of \(from), since \(reason).")
        case .moreRecovery(let seconds):
            return String(localized: "\(subject) gets \(seconds) s more rest between reps, since \(reason).")
        case .easyWeek(let sessions, _):
            return sessions == 1
                ? String(localized: "I've made the harder session in the next week easy.")
                : String(localized: "I've made the \(sessions) harder sessions in the next week easy.")
        }
    }

    /// A fitness test's result and what it set: "Baseline done: VO2 max 44.2. I've set your
    /// target to 47.0 for week 8."
    static func afterTest(_ record: SessionRecord, snapshot: TrainingStore.Snapshot) -> String {
        let block = snapshot.block
        let measured = snapshot.fitnessHistory?.last { estimate in
            guard case .benchmark = estimate.source else { return false }
            return estimate.measuredAt >= record.endedAt.addingTimeInterval(-60)
        }
        guard let measured else {
            return String(localized: "Test done. No result was saved, so your VO2 max and target stay as they were.")
        }
        let vo2 = measured.vo2Max.formatted(.number.precision(.fractionLength(1)))
        let target = block.targetVO2Max.formatted(.number.precision(.fractionLength(1)))
        let week = block.weeks.count
        let isBaseline = record.plannedSessionID != nil && block.sessions.first { $0.benchmark != nil }?.id == record.plannedSessionID
        if isBaseline {
            return String(localized: "Baseline done: VO2 max \(vo2). I've set your target to \(target) for week \(week).")
        }
        return String(localized: "Test done: VO2 max \(vo2). Your target is \(target) by week \(week).")
    }

    // MARK: - Today

    /// One honest sentence for the top of Today.
    static func today(snapshot: TrainingStore.Snapshot, lastEdit: TrainingStore.LastEdit?, now: Date = .now) -> String? {
        let calendar = Calendar.current
        let block = snapshot.block
        // A session finished today comes first.
        if let done = snapshot.sessions.first(where: { calendar.isDate($0.record.endedAt, inSameDayAs: now) }) {
            if done.record.reportedPainOrUnwell {
                return String(localized: "Rest today, and take care of yourself. Only easy sessions for the next week.")
            }
            let name = inlineName(ProgressModel.planned(for: done, in: block))
            if done.record.endedEarly {
                return String(localized: "You stopped the \(name) early. That's fine. Rest up.")
            }
            switch done.record.rating {
            case .hard?, .tooHard?:
                return String(localized: "The \(name) was a tough one. Rest up, and I'll keep an eye on what's next.")
            default:
                return String(localized: "Nice work on the \(name). Rest up.")
            }
        }
        // A plan change just made.
        if let lastEdit {
            let before = Dictionary(lastEdit.before.block.sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            if let moved = block.sessions.first(where: { session in
                guard let old = before[session.id] else { return false }
                return session.status == .planned && !calendar.isDate(old.date, inSameDayAs: session.date)
            }) {
                return String(localized: "I moved \(subject(moved)) to \(weekday(moved.date)).")
            }
        }
        if let session = block.sessions.first(where: { calendar.isDate($0.date, inSameDayAs: now) }), session.status == .planned {
            if session.benchmark != nil {
                return String(localized: "Today's test measures your cardio fitness, so we can both see it change.")
            }
            return String(localized: "\(capitalized(inlineName(session))) today. \(String(localized: SessionCopy.purpose(of: session.archetype)))")
        }
        if let next = block.sessions.first(where: { $0.status == .planned && $0.date > now }) {
            return String(localized: "Rest today. Next is \(inlineName(next)) \(onDay(next.date)).")
        }
        return nil
    }

    // MARK: - Helpers

    private static func onDay(_ date: Date) -> String {
        let day = weekday(date)
        return Calendar.current.isDateInToday(date) || Calendar.current.isDateInTomorrow(date) ? day : String(localized: "on \(day)")
    }

    private static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}

extension AdaptationTrigger {
    /// Why Kai changed the session, as a clause: "your heart rate stayed high".
    var because: String {
        switch self {
        case .heartRateHigh: String(localized: "your heart rate stayed high")
        case .slowRecovery: String(localized: "your heart rate was slow to come down")
        case .tooHard: String(localized: "you said it was too hard")
        case .feelingOff: String(localized: "you said you were feeling off")
        case .pain: String(localized: "you said something hurt")
        case .unwell: String(localized: "you said you felt unwell")
        }
    }
}
