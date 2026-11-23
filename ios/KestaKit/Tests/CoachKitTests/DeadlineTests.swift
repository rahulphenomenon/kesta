import Dispatch
import Testing
@testable import CoachKit

/// The in-session adaptation budget (1.5 s) depends on the deadline returning on time, even when
/// a model call is slow to honour cancellation.
@Suite("Deadline")
struct DeadlineTests {
    /// Sleeps without observing task cancellation, like a model call that won't stop promptly.
    @Sendable
    static func uncancellableSleep(_ seconds: Double) async -> Int {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { continuation.resume(returning: 42) }
        }
    }

    @Test("Returns the result when the operation finishes in time")
    func finishesInTime() async throws {
        let value = try await withDeadline(.seconds(2)) { 7 }
        #expect(value == 7)
    }

    @Test("Throws at the deadline even if the operation ignores cancellation")
    func throwsAtDeadline() async {
        let clock = ContinuousClock()
        let start = clock.now
        await #expect(throws: DeadlineExceeded.self) {
            _ = try await withDeadline(.milliseconds(100)) { await Self.uncancellableSleep(2) }
        }
        #expect(clock.now - start < .milliseconds(800))
    }

    @Test("Passes the operation's error through")
    func passesErrors() async {
        struct Boom: Error {}
        await #expect(throws: Boom.self) {
            _ = try await withDeadline(.seconds(2)) { () async throws -> Int in throw Boom() }
        }
    }

    @Test("Cancelling the caller returns promptly")
    func callerCancellation() async {
        let clock = ContinuousClock()
        let start = clock.now
        let task = Task { try await withDeadline(.seconds(5)) { await Self.uncancellableSleep(2) } }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        let result = await task.result
        #expect(throws: CancellationError.self) { try result.get() }
        #expect(clock.now - start < .milliseconds(800))
    }
}
