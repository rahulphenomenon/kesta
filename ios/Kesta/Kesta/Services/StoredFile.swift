import Foundation
import os
import Synchronization

/// One value kept as a JSON file, encoded and written off the main thread: a year of sessions
/// takes long enough to encode that it would drop frames.
///
/// Writes land in order. Changes that come quickly are written once, with the newest value, and
/// nothing asked for before `remove()` can bring the file back. A write that fails (no space, or
/// the phone not unlocked since it started) is tried again with the next change or `flush()`.
nonisolated final class StoredFile<Value: Encodable & Sendable>: Sendable {
    nonisolated private struct State {
        /// Counts requests, so an older one can tell it's been replaced.
        var latest = 0
        /// The newest value, until it's in the file.
        var pending: Value?
    }

    let url: URL
    private let state = Mutex(State())
    private let logger = Logger(subsystem: "app.kesta", category: "StoredFile")

    init(url: URL) {
        self.url = url
    }

    /// Writes `value` soon, in the background.
    func save(_ value: Value) {
        let request = request(value)
        Task(priority: .userInitiated) { await write(value, request: request) }
    }

    /// Writes `value` before returning, for what must never be lost. Returns whether it's in the
    /// file; if not, the next change or `flush()` tries again.
    @discardableResult
    func saveNow(_ value: Value) -> Bool {
        _ = request(value)
        return flush()
    }

    /// Writes whatever is still waiting, before returning. Called as Kesta leaves the screen.
    /// Returns whether nothing is left waiting.
    @discardableResult
    func flush() -> Bool {
        state.withLock { state in
            guard let value = state.pending else { return true }
            guard let data = encode(value), put(data) else { return false }
            state.pending = nil
            return true
        }
    }

    /// Deletes the file and forgets anything still waiting to be written.
    func remove() {
        state.withLock { state in
            state.latest += 1
            state.pending = nil
            guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                logger.error("Couldn't remove a file: \(String(describing: type(of: error)), privacy: .public)")
            }
        }
    }

    private func request(_ value: Value) -> Int {
        state.withLock { state in
            state.latest += 1
            state.pending = value
            return state.latest
        }
    }

    @concurrent
    private func write(_ value: Value, request: Int) async {
        guard state.withLock({ $0.latest == request && $0.pending != nil }), let data = encode(value) else { return }
        state.withLock { state in
            guard state.latest == request, state.pending != nil, put(data) else { return }
            state.pending = nil
        }
    }

    private func encode(_ value: Value) -> Data? {
        do {
            return try JSONEncoder().encode(value)
        } catch {
            logger.error("Couldn't encode a file: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }

    private func put(_ data: Data) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Readable once the phone has been unlocked since it started, so a session that
            // saves while the phone is locked (a glasses import, a crash recovery) still lands.
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            logger.error("Couldn't write a file: \(String(describing: type(of: error)), privacy: .public)")
            return false
        }
    }
}
