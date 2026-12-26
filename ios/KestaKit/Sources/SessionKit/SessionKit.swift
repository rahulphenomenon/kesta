// SessionKit: the device-neutral session engine (docs/ARCHITECTURE.md §5). Pure value types
// driven by elapsed time, so the same session runs on a phone, a watch or glasses, and every
// rule is unit-tested without a clock.

import Foundation
import TrainingKit

/// Something the athlete should hear or feel.
public enum SessionEvent: Hashable, Sendable {
    case stepStarted(index: Int)
    /// Halfway through a work rep of a minute or more.
    case halfway
    /// Seconds left in a timed step: 3, 2, 1.
    case countdown(Int)
    case finished
}

/// The live session: which step, how far in, paused or not. Advance it with elapsed time.
/// `Codable`, so a session can be saved as it runs and picked up after the app is closed.
public struct SessionEngine: Codable, Sendable {
    public private(set) var steps: [SessionStep]
    public private(set) var index = 0
    /// Active seconds in the current step.
    public private(set) var stepElapsed: TimeInterval = 0
    /// Active seconds in the whole session.
    public private(set) var elapsed: TimeInterval = 0
    public private(set) var isPaused = false
    public private(set) var isFinished = false
    /// Active seconds spent in each step, and whether it was skipped.
    public private(set) var spent: [TimeInterval]
    public private(set) var skipped: [Bool]
    /// Whether the athlete ended before the session's work was done.
    public private(set) var endedEarly = false

    public init(structure: SessionStructure) {
        // Distance and open steps have no set time but are real steps: the athlete ends them.
        steps = structure.steps.filter { $0.seconds > 0 || $0.measure != .time(seconds: 0) }
        spent = Array(repeating: 0, count: steps.count)
        skipped = Array(repeating: false, count: steps.count)
        if steps.isEmpty { isFinished = true }
    }

    public var current: SessionStep? { isFinished ? nil : steps[safe: index] }
    public var next: SessionStep? { isFinished ? nil : steps[safe: index + 1] }

    /// Seconds left in the current step, for timed steps.
    public var remaining: TimeInterval? {
        guard let current, case .time(let seconds) = current.measure else { return nil }
        return max(0, TimeInterval(seconds) - stepElapsed)
    }

    /// The share of the current step done, 0...1.
    public var stepProgress: Double {
        guard let current, current.seconds > 0 else { return 0 }
        return min(1, stepElapsed / TimeInterval(current.seconds))
    }

    public var totalSeconds: Int { steps.map(\.seconds).reduce(0, +) }

    /// The share of the session done, 0...1, by planned time.
    public var progress: Double {
        let total = TimeInterval(totalSeconds)
        guard total > 0 else { return isFinished ? 1 : 0 }
        let done = TimeInterval(steps.prefix(index).map(\.seconds).reduce(0, +)) + min(stepElapsed, TimeInterval(current?.seconds ?? 0))
        return isFinished ? 1 : min(1, done / total)
    }

    /// For a work step, its number and the number of work steps: rep 2 of 4.
    public func rep(at stepIndex: Int) -> (number: Int, total: Int)? { steps.rep(at: stepIndex) }

    /// The shortest stretch of unseen time worth asking about, when a step ended in it.
    public static let unseenStepSeconds: TimeInterval = 60
    /// Unseen time this long is always asked about, even inside one long step.
    public static let unseenLongSeconds: TimeInterval = 300

    /// Whether `seconds` that passed while nothing was running the session are the athlete's to
    /// vouch for. Kesta didn't see them, so a rep that ended in them isn't credited until the
    /// athlete says it was done. A short gap inside one step just catches up.
    public func asksAboutUnseen(_ seconds: TimeInterval) -> Bool {
        guard !isFinished, !isPaused, seconds >= Self.unseenStepSeconds else { return false }
        if seconds >= Self.unseenLongSeconds { return true }
        return remaining.map { seconds >= $0 } ?? false
    }

    /// Moves time forward and returns what happened, in order.
    public mutating func advance(by seconds: TimeInterval) -> [SessionEvent] {
        guard !isFinished, !isPaused, seconds > 0 else { return [] }
        var events: [SessionEvent] = []
        var left = seconds
        while left > 0, !isFinished, let current {
            guard case .time(let length) = current.measure else {
                stepElapsed += left
                spent[index] += left
                elapsed += left
                break
            }
            let before = stepElapsed
            let step = min(left, TimeInterval(length) - stepElapsed)
            stepElapsed += step
            spent[index] += step
            elapsed += step
            left -= step
            events += cues(for: current, length: length, from: before, to: stepElapsed)
            if stepElapsed >= TimeInterval(length) {
                events += moveToNextStep()
            }
        }
        return events
    }

    public mutating func pause() { if !isFinished { isPaused = true } }
    public mutating func resume() { isPaused = false }

    /// Ends the current step now and starts the next.
    public mutating func skip() -> [SessionEvent] {
        guard !isFinished else { return [] }
        if let current, stepElapsed < TimeInterval(current.seconds) || current.measure == .open {
            skipped[index] = current.measure != .open && stepElapsed < TimeInterval(current.seconds) * 0.9
        }
        return moveToNextStep()
    }

    /// Adds time to the current timed step.
    public mutating func extend(by seconds: Int) {
        guard let current, case .time(let length) = current.measure else { return }
        steps[index].measure = .time(seconds: length + seconds)
    }

    /// Ends the session where it is. Ending with work still to do counts as ending early, and a
    /// work rep stopped short of 90% counts as cut. Skipping the cool-down doesn't.
    public mutating func finish() -> [SessionEvent] {
        guard !isFinished else { return [] }
        if let current {
            let stepDone = current.seconds > 0 && stepElapsed >= Double(current.seconds) * 0.9
            let workLeft = steps[(index + 1)...].contains { $0.role == .work } || (current.role == .work && !stepDone)
            endedEarly = workLeft
            if current.role == .work, !stepDone { skipped[index] = true }
        }
        isFinished = true
        isPaused = false
        return [.finished]
    }

    /// Replaces the steps after the current one, e.g. after an adaptation.
    public mutating func replaceRemaining(with adapted: [SessionStep]) {
        guard adapted.count == steps.count else { return }
        for position in (index + 1)..<steps.count {
            steps[position] = adapted[position]
        }
    }

    private mutating func moveToNextStep() -> [SessionEvent] {
        if index + 1 < steps.count {
            index += 1
            stepElapsed = 0
            return [.stepStarted(index: index)]
        }
        isFinished = true
        return [.finished]
    }

    private func cues(for step: SessionStep, length: Int, from before: TimeInterval, to after: TimeInterval) -> [SessionEvent] {
        var events: [SessionEvent] = []
        let half = TimeInterval(length) / 2
        if step.role == .work, length >= 60, before < half, after >= half {
            events.append(.halfway)
        }
        if length >= 10 {
            for mark in [3, 2, 1] {
                let at = TimeInterval(length - mark)
                if before < at, after >= at { events.append(.countdown(mark)) }
            }
        }
        return events
    }
}

/// What a session's screen shows that changes only when something happens: the steps, which one,
/// paused or done. Compared before it's published, so the clock's ticks don't redraw a screen.
public struct SessionStage: Equatable, Sendable {
    public let steps: [SessionStep]
    public let index: Int
    public let isPaused: Bool
    public let isFinished: Bool

    public init(_ engine: SessionEngine) {
        steps = engine.steps
        index = engine.index
        isPaused = engine.isPaused
        isFinished = engine.isFinished
    }

    public var current: SessionStep? { isFinished ? nil : steps[safe: index] }
    public var next: SessionStep? { isFinished ? nil : steps[safe: index + 1] }
    public func rep(at stepIndex: Int) -> (number: Int, total: Int)? { steps.rep(at: stepIndex) }
}

/// The clock as it's shown, in whole seconds, so it changes once a second.
public struct SessionClock: Equatable, Sendable {
    /// Seconds left in a timed step, rounded up; `nil` for a step the athlete ends.
    public let remaining: Int?
    /// Seconds into the current step.
    public let stepElapsed: Int
    /// Active seconds in the whole session.
    public let elapsed: Int

    public init(_ engine: SessionEngine) {
        remaining = engine.remaining.map { Int($0.rounded(.up)) }
        stepElapsed = Int(engine.stepElapsed)
        elapsed = Int(engine.elapsed)
    }

    /// What the big number shows: the time left, or the time so far when there's no set end.
    public var shown: Int { remaining ?? stepElapsed }
}

/// A step's heart rate, kept as running totals so a long session stays small: the average over
/// the time it was measured, and the peak.
public struct HeartRateTally: Codable, Hashable, Sendable {
    /// Seconds with a reading.
    public private(set) var seconds: TimeInterval = 0
    private var beatSeconds: Double = 0
    public private(set) var peak: Int?

    public init() {}

    /// Adds a reading that stood for `seconds`.
    public mutating func add(_ bpm: Int, for seconds: TimeInterval) {
        guard seconds > 0 else { return }
        self.seconds += seconds
        beatSeconds += Double(bpm) * seconds
        peak = max(peak ?? bpm, bpm)
    }

    public var average: Int? { seconds > 0 ? Int((beatSeconds / seconds).rounded()) : nil }
}

/// A simulated heart rate for demo mode, always labelled as demo. It moves toward each step's
/// effort zone the way a real heart does: quickly up, more slowly down.
public struct DemoHeartRate: Sendable {
    public let hrMax: Int
    public let resting: Int
    /// When true, heart rate drifts above the zone during later work reps, to show adaptation.
    public var runsHigh: Bool
    public private(set) var value: Double
    private var time: TimeInterval = 0

    public init(hrMax: Int, resting: Int = 62, runsHigh: Bool = false) {
        self.hrMax = hrMax
        self.resting = resting
        self.runsHigh = runsHigh
        value = Double(resting + 18)
    }

    public var bpm: Int { Int(value.rounded()) }

    /// Moves the simulation forward by `seconds` during `step`, which is rep `rep` of the session.
    public mutating func advance(by seconds: TimeInterval, step: SessionStep, secondsIntoStep: TimeInterval, rep: Int?) {
        guard seconds > 0 else { return }
        time += seconds
        let zone = step.effort.heartRateFraction
        var target = Double(hrMax) * (zone.lowerBound + zone.upperBound) / 2
        if step.role == .work, step.effort.isHard {
            // Cardiac drift: later in a rep, heart rate keeps climbing slowly.
            target += min(6, secondsIntoStep / 40)
            if runsHigh, let rep, rep >= 2 { target = Double(hrMax) * zone.upperBound + 10 }
        }
        if runsHigh, step.role == .recovery { target += 14 }
        let rising = target > value
        let timeConstant: TimeInterval = rising ? 18 : 32
        value += (target - value) * (1 - exp(-seconds / timeConstant))
        value = min(Double(hrMax), max(Double(resting), value))
    }

    /// The reading with a little beat-to-beat wobble, as a sensor would show it.
    public var reading: Int {
        Int((value + sin(time / 3.1) * 1.4 + sin(time / 7.3) * 0.9).rounded())
    }
}

/// Watches heart rate against the rules' triggers (docs/TRAINING.md §4) and says when the
/// remaining session should change. It never changes intensity upward.
public struct AdaptationMonitor: Codable, Sendable {
    public let hrMax: Int
    private var secondsAboveCeiling: TimeInterval = 0
    private var watchedStep = -1
    private var triggeredThisStep = false
    private var lastReading: Int?
    public private(set) var count = 0

    public init(hrMax: Int) {
        self.hrMax = hrMax
    }

    /// Feeds one heart-rate reading taken `seconds` after the last, during step `index`.
    /// Returns a trigger when the rules call for a change.
    public mutating func observe(bpm: Int, seconds: TimeInterval, step: SessionStep, index: Int) -> AdaptationTrigger? {
        lastReading = bpm
        if index != watchedStep {
            watchedStep = index
            secondsAboveCeiling = 0
            triggeredThisStep = false
        }
        guard step.role == .work, !triggeredThisStep, count < TrainingRules.maxAdaptationsPerSession else { return nil }
        let ceiling = step.effort.heartRateRange(hrMax: hrMax).upperBound + TrainingRules.heartRateCeilingMargin
        secondsAboveCeiling = bpm > ceiling ? secondsAboveCeiling + seconds : 0
        if secondsAboveCeiling >= TimeInterval(TrainingRules.heartRateHighSeconds) {
            triggeredThisStep = true // once per rep
            return .heartRateHigh
        }
        return nil
    }

    /// The heart rate stopped arriving. What it was before says nothing about now, so it can't
    /// count towards a change: a recovery is judged only on a reading taken in it.
    public mutating func readingLost() {
        lastReading = nil
        secondsAboveCeiling = 0
    }

    /// Called when a recovery step ends. Returns a trigger if heart rate is still too high.
    public mutating func recoveryEnded(_ step: SessionStep) -> AdaptationTrigger? {
        guard step.role == .recovery, count < TrainingRules.maxAdaptationsPerSession, let lastReading else { return nil }
        return Double(lastReading) > Double(hrMax) * TrainingRules.recoveryCeilingFraction ? .slowRecovery : nil
    }

    /// Records that an adaptation was applied.
    public mutating func didAdapt() { count += 1 }

    public var canAdapt: Bool { count < TrainingRules.maxAdaptationsPerSession }

    /// The change the rules make for a trigger. For "too hard", the athlete picks.
    public static func change(for trigger: AdaptationTrigger) -> AdaptationChange {
        switch trigger {
        case .heartRateHigh: .shortenReps(percent: TrainingRules.shortenRepsPercent)
        case .slowRecovery: .extendRecovery(seconds: TrainingRules.slowRecoveryExtraSeconds)
        case .tooHard: .shortenReps(percent: TrainingRules.shortenRepsPercent)
        case .feelingOff: .easeEffort
        case .pain, .unwell: .coolDownNow
        }
    }
}

extension [SessionStep] {
    func rep(at stepIndex: Int) -> (number: Int, total: Int)? {
        guard self[safe: stepIndex]?.role == .work else { return nil }
        let work = indices.filter { self[$0].role == .work }
        guard work.count > 1, let position = work.firstIndex(of: stepIndex) else { return nil }
        return (position + 1, work.count)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
