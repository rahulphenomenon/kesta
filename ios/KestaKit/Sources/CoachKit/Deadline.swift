import Synchronization

/// Thrown by `withDeadline` when the operation doesn't finish in time.
struct DeadlineExceeded: Error {}

/// Runs `operation` and returns its result, or throws `DeadlineExceeded` once `timeout` passes,
/// whichever comes first.
///
/// Unlike racing two children in a task group, this returns at the deadline even if the operation
/// is slow to react to cancellation: the operation is cancelled and left to wind down on its own.
/// That keeps hard latency budgets (such as mid-session adaptation) honest.
func withDeadline<T: Sendable>(
    _ timeout: Duration,
    operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    let race = DeadlineRace<T>()
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { continuation in
            race.start(continuation: continuation, timeout: timeout, operation: operation)
        }
    } onCancel: {
        race.finish(.failure(CancellationError()))
    }
}

/// Resumes its continuation exactly once, with the first of: the operation's result, the
/// deadline, or the caller's cancellation. Whatever loses is cancelled.
private final class DeadlineRace<T: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<T, any Error>?
        var tasks: [Task<Void, Never>] = []
        var finished = false
        /// A result that arrived before `start` stored the continuation.
        var earlyResult: Result<T, any Error>?
    }

    private let state = Mutex(State())

    func start(
        continuation: CheckedContinuation<T, any Error>,
        timeout: Duration,
        operation: @escaping @Sendable () async throws -> T
    ) {
        let work = Task {
            do {
                finish(.success(try await operation()))
            } catch {
                finish(.failure(error))
            }
        }
        let timer = Task {
            do {
                try await Task.sleep(for: timeout)
                finish(.failure(DeadlineExceeded()))
            } catch {
                // Cancelled because the operation finished first.
            }
        }
        let early: Result<T, any Error>? = state.withLock { state in
            if state.finished { return state.earlyResult }
            state.continuation = continuation
            state.tasks = [work, timer]
            return nil
        }
        if let early {
            work.cancel()
            timer.cancel()
            continuation.resume(with: early)
        }
    }

    func finish(_ result: Result<T, any Error>) {
        let (continuation, tasks) = state.withLock { state -> (CheckedContinuation<T, any Error>?, [Task<Void, Never>]) in
            guard !state.finished else { return (nil, []) }
            state.finished = true
            guard let continuation = state.continuation else {
                state.earlyResult = result
                return (nil, [])
            }
            let tasks = state.tasks
            state.continuation = nil
            state.tasks = []
            return (continuation, tasks)
        }
        tasks.forEach { $0.cancel() }
        continuation?.resume(with: result)
    }
}
