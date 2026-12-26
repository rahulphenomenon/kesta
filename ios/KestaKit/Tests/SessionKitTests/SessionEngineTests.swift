import Foundation
import Testing
import TrainingKit
@testable import SessionKit

@Suite("Session engine")
struct SessionEngineTests {
    static let fourByFour = SessionBuilder.norwegian4x4(reps: 4)

    @Test("Runs every step in order and finishes on time")
    func runsToTheEnd() {
        var engine = SessionEngine(structure: Self.fourByFour)
        var started = 0
        var finished = false
        for _ in 0..<(engine.totalSeconds * 4) {
            for event in engine.advance(by: 0.25) {
                if case .stepStarted = event { started += 1 }
                if event == .finished { finished = true }
            }
        }
        #expect(finished)
        #expect(started == engine.steps.count - 1)
        #expect(Int(engine.elapsed.rounded()) == engine.totalSeconds)
        #expect(engine.progress == 1)
    }

    @Test("Counts down the last three seconds and marks halfway in long work reps")
    func cues() {
        var engine = SessionEngine(structure: SessionStructure([.step(.minutes(.work, 4, .hard)), .step(.minutes(.coolDown, 5, .recovery))]))
        let events = engine.advance(by: 240)
        #expect(events == [.halfway, .countdown(3), .countdown(2), .countdown(1), .stepStarted(index: 1)])
    }

    @Test("A saved session picks up exactly where it stopped")
    func savedAndRestored() throws {
        var engine = SessionEngine(structure: Self.fourByFour)
        _ = engine.advance(by: 900)
        _ = engine.skip()
        let restored = try JSONDecoder().decode(SessionEngine.self, from: JSONEncoder().encode(engine))
        #expect(restored.index == engine.index)
        #expect(restored.elapsed == engine.elapsed)
        #expect(restored.skipped == engine.skipped)
        var original = engine
        var copy = restored
        #expect(original.advance(by: 600) == copy.advance(by: 600))
        #expect(original.elapsed == copy.elapsed && original.index == copy.index)
    }

    @Test("Pausing stops the clock; skipping marks a cut rep")
    func pauseAndSkip() {
        var engine = SessionEngine(structure: Self.fourByFour)
        engine.pause()
        #expect(engine.advance(by: 30).isEmpty)
        #expect(engine.elapsed == 0)
        engine.resume()
        _ = engine.advance(by: 10)
        _ = engine.skip()
        #expect(engine.skipped[0])
        #expect(engine.index == 1)
    }

    @Test("Numbers work reps")
    func reps() throws {
        let engine = SessionEngine(structure: Self.fourByFour)
        let firstWork = try #require(engine.steps.firstIndex { $0.role == .work })
        #expect(engine.rep(at: firstWork)?.number == 1)
        #expect(engine.rep(at: firstWork)?.total == 4)
        #expect(engine.rep(at: 0) == nil)
    }

    @Test("Ending with work left is ending early; skipping the cool-down isn't")
    func endsEarly() throws {
        var early = SessionEngine(structure: Self.fourByFour)
        _ = early.advance(by: 60)
        #expect(early.finish() == [.finished])
        #expect(early.endedEarly)

        // Stopped 10 s into the last rep: early, and that rep counts as cut.
        var lastRep = SessionEngine(structure: Self.fourByFour)
        let lastWork = try #require(lastRep.steps.lastIndex { $0.role == .work })
        let before = lastRep.steps.prefix(lastWork).map(\.seconds).reduce(0, +)
        _ = lastRep.advance(by: TimeInterval(before + 10))
        _ = lastRep.finish()
        #expect(lastRep.endedEarly)
        #expect(lastRep.skipped[lastWork])

        // A single easy step stopped after five minutes.
        var easy = SessionEngine(structure: SessionBuilder.easyAerobic(minutes: 40))
        _ = easy.advance(by: 300)
        _ = easy.finish()
        #expect(easy.endedEarly)

        // Stopped in the cool-down: done.
        var coolDown = SessionEngine(structure: Self.fourByFour)
        _ = coolDown.advance(by: TimeInterval(coolDown.totalSeconds - 60))
        _ = coolDown.finish()
        #expect(!coolDown.endedEarly)
    }

    @Test("Unseen time is asked about when a step ended in it, or when it was long")
    func unseenTime() {
        // Ninety seconds before the warm-up ends.
        var engine = SessionEngine(structure: Self.fourByFour)
        let warmUp = TimeInterval(engine.steps[0].seconds)
        _ = engine.advance(by: warmUp - 90)
        #expect(!engine.asksAboutUnseen(30))
        #expect(!engine.asksAboutUnseen(80))
        #expect(engine.asksAboutUnseen(90))
        #expect(engine.asksAboutUnseen(3 * 60 * 60))
        engine.pause()
        #expect(!engine.asksAboutUnseen(3 * 60 * 60))

        // Inside one long step, only a long gap is.
        let easy = SessionEngine(structure: SessionBuilder.easyAerobic(minutes: 40))
        #expect(!easy.asksAboutUnseen(299))
        #expect(easy.asksAboutUnseen(300))

        // A step the athlete ends has no time left to compare with.
        let open = SessionEngine(structure: SessionStructure([.step(SessionStep(.work, .open, .veryHard))]))
        #expect(!open.asksAboutUnseen(120))
        #expect(open.asksAboutUnseen(300))
    }

    @Test("What's left over after the last step tells when the session really ended")
    func overshoot() {
        var engine = SessionEngine(structure: Self.fourByFour)
        let before = engine.elapsed
        _ = engine.advance(by: TimeInterval(engine.totalSeconds) + 500)
        #expect(engine.isFinished)
        #expect(engine.elapsed - before == TimeInterval(engine.totalSeconds))
    }

    @Test("Ticks within a second change neither the stage nor the clock")
    func quietTicks() {
        var engine = SessionEngine(structure: Self.fourByFour)
        _ = engine.advance(by: 10.1)
        let stage = SessionStage(engine)
        let clock = SessionClock(engine)
        _ = engine.advance(by: 0.5)
        #expect(SessionStage(engine) == stage)
        #expect(SessionClock(engine) == clock)
        #expect(clock.shown == engine.steps[0].seconds - 10)
        _ = engine.advance(by: 0.5)
        #expect(SessionStage(engine) == stage)
        #expect(SessionClock(engine) != clock)
        engine.pause()
        #expect(SessionStage(engine) != stage)
    }

    @Test("A step's heart rate is averaged over the time it was measured")
    func heartRateTally() {
        var tally = HeartRateTally()
        #expect(tally.average == nil && tally.peak == nil)
        for _ in 0..<100 { tally.add(120, for: 0.1) }
        tally.add(160, for: 10)
        #expect(tally.average == 140)
        #expect(tally.peak == 160)
    }
}

@Suite("Mid-session adaptation rules")
struct AdaptationTests {
    @Test("Shortening touches only the remaining work reps, never below the floor")
    func shorten() {
        let steps = SessionBuilder.norwegian4x4(reps: 4).steps
        let firstWork = steps.firstIndex { $0.role == .work }!
        let adapted = TrainingRules.apply(.shortenReps(percent: 25), to: steps, after: firstWork)
        #expect(adapted[firstWork].seconds == 240)
        let laterWork = adapted.indices.filter { $0 > firstWork && adapted[$0].role == .work }
        #expect(laterWork.count == 3)
        #expect(laterWork.allSatisfy { adapted[$0].seconds == 180 })
        #expect(adapted.filter { $0.role != .work } == steps.filter { $0.role != .work })
        // Effort never changes.
        #expect(zip(adapted, steps).allSatisfy { $0.effort == $1.effort })
    }

    @Test("Extra recovery only goes between reps, not into the cool-down")
    func extendRecovery() {
        let steps = SessionBuilder.norwegian4x4(reps: 3).steps
        let adapted = TrainingRules.apply(.extendRecovery(seconds: 30), to: steps, after: 0)
        let recoveries = adapted.filter { $0.role == .recovery }
        #expect(recoveries.allSatisfy { $0.seconds == 210 })
        #expect(adapted.last == steps.last)
    }

    @Test("High heart rate for a minute in a work rep triggers once")
    func monitor() {
        var monitor = AdaptationMonitor(hrMax: 190)
        let work = SessionStep.minutes(.work, 4, .hard)
        // Ceiling for Hard at HRmax 190 is 171; the trigger needs above 176.
        var triggers: [AdaptationTrigger] = []
        for _ in 0..<120 {
            if let trigger = monitor.observe(bpm: 180, seconds: 1, step: work, index: 5) { triggers.append(trigger) }
        }
        #expect(triggers == [.heartRateHigh])
        var calm = AdaptationMonitor(hrMax: 190)
        for _ in 0..<120 {
            #expect(calm.observe(bpm: 170, seconds: 1, step: work, index: 5) == nil)
        }
    }

    @Test("Slow recovery is flagged at the end of a rest")
    func slowRecovery() {
        var monitor = AdaptationMonitor(hrMax: 200)
        let rest = SessionStep.minutes(.recovery, 3, .easy)
        _ = monitor.observe(bpm: 160, seconds: 1, step: rest, index: 6)
        #expect(monitor.recoveryEnded(rest) == .slowRecovery)
        _ = monitor.observe(bpm: 140, seconds: 1, step: rest, index: 6)
        #expect(monitor.recoveryEnded(rest) == nil)
    }

    @Test("A heart rate lost before the end of a rest can't call it slow")
    func lostReading() {
        var monitor = AdaptationMonitor(hrMax: 200)
        let work = SessionStep.minutes(.work, 4, .hard)
        let rest = SessionStep.minutes(.recovery, 3, .easy)
        _ = monitor.observe(bpm: 185, seconds: 1, step: work, index: 5)
        monitor.readingLost()
        #expect(monitor.recoveryEnded(rest) == nil)
    }

    @Test("Demo heart rate climbs into the work zone and comes back down")
    func demoHeartRate() {
        var heart = DemoHeartRate(hrMax: 190)
        let work = SessionStep.minutes(.work, 4, .hard)
        for second in 0..<180 { heart.advance(by: 1, step: work, secondsIntoStep: TimeInterval(second), rep: 1) }
        #expect(EffortLevel.hard.heartRateRange(hrMax: 190).contains(heart.bpm))
        let rest = SessionStep.minutes(.recovery, 3, .easy)
        for second in 0..<180 { heart.advance(by: 1, step: rest, secondsIntoStep: TimeInterval(second), rep: nil) }
        #expect(heart.bpm < 140)
    }
}
