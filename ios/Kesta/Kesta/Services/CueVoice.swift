import CoachKit
import CryptoKit
import Foundation
import Observation
import os

/// The coach's voice for session cues: lines rendered by Gemini text-to-speech before the
/// session starts, kept on this iPhone, and played locally mid-workout, so no cue ever waits on
/// the network. A line not ready yet is spoken by the iPhone's own voice (`CueSpeaker`), and
/// lines that finish rendering after Start are picked up as they land.
///
/// Lines repeat across sessions ("Recover. Three minutes, easy."), so the cache keeps cloud
/// requests to the lines a session hasn't heard before.
@MainActor
@Observable
final class CueVoice {
    enum State: Equatable {
        case idle
        case preparing(done: Int, of: Int)
        /// Every line has cloud audio.
        case ready
        /// Some or all lines use the iPhone's voice: offline, the cloud voice off, or failures.
        case partial(cloud: Int, of: Int)
    }

    private(set) var state: State = .idle
    /// Cached audio for each prepared line.
    private(set) var files: [String: URL] = [:]

    /// The most new lines one session may request before it starts, a safety cap on cloud cost.
    /// A guided session says 40 to 70 distinct lines, so this covers a whole session the first
    /// time; later sessions mostly hit the cache.
    static let maxNewLinesPerSession = 80
    /// The most new lines a session may request in all, counting the lines a mid-session change
    /// needs (easier reps, fewer reps, straight to the cool-down).
    static let maxNewLinesWithChanges = 110
    /// Four at a time prepares a first session in well under a minute.
    private static let parallelRequests = 4
    /// Failures tolerated once the voice has answered: a single throttled request shouldn't
    /// cost the rest of the session its voice.
    private static let failuresAllowed = 3

    private let coach: any Coach
    private let voiceKey: String
    /// Lines requested from the cloud so far this session, counted against the caps.
    private var requestedCount = 0
    /// Whether the cloud voice still answers; once it gives up, regenerating isn't tried.
    private var cloudWorks = true
    private var failures = 0
    private let directory: URL
    private let logger = Logger(subsystem: "app.kesta", category: "CueVoice")

    /// - Parameter voiceKey: the configured model and voice; cached audio is per voice.
    init(coach: any Coach, voiceKey: String, directory: URL = CueVoice.defaultDirectory) {
        self.coach = coach
        self.voiceKey = voiceKey
        self.directory = directory
    }

    static var defaultDirectory: URL {
        URL.cachesDirectory.appending(path: "Kesta/voice", directoryHint: .isDirectory)
    }

    /// Prepares `lines`: cached ones at once, new ones from the cloud a few at a time.
    func prepare(_ lines: [String]) async {
        guard state == .idle else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var missing: [String] = []
        for line in lines {
            let url = file(for: line)
            if FileManager.default.fileExists(atPath: url.path) { files[line] = url } else { missing.append(line) }
        }
        let total = lines.count
        let requested = Array(missing.prefix(Self.maxNewLinesPerSession))
        state = files.count == total ? .ready : .preparing(done: files.count, of: total)
        guard !requested.isEmpty else { finish(total: total); return }
        await render(requested, total: total)
        finish(total: total)
    }

    /// After the session changes mid-workout, prepares only the lines it needs that aren't
    /// ready yet. Returns whether every one of `lines` now has the coach's voice.
    @discardableResult
    func update(_ lines: [String]) async -> Bool {
        guard state != .idle else { return false }
        for line in lines where files[line] == nil {
            let url = file(for: line)
            if FileManager.default.fileExists(atPath: url.path) { files[line] = url }
        }
        let missing = lines.filter { files[$0] == nil }
        let room = max(0, Self.maxNewLinesWithChanges - requestedCount)
        if !missing.isEmpty, cloudWorks, room > 0 {
            await render(Array(missing.prefix(room)), total: nil)
        }
        let complete = lines.allSatisfy { files[$0] != nil }
        logger.info("Cue voice after a change: \(complete ? "complete" : "partial", privacy: .public)")
        return complete
    }

    /// The coach voice's audio for `line`, if it's ready.
    func audio(for line: String) -> URL? { files[line] }

    /// Whether any line has the coach's voice, so the session speaks with it.
    var hasCoachVoice: Bool { !files.isEmpty }

    /// Renders `requested` lines from the cloud, a few at a time, and caches them.
    private func render(_ requested: [String], total: Int?) async {
        requestedCount += requested.count
        await withTaskGroup(of: (String, Data?).self) { group in
            var queue = requested[...]
            func next() {
                guard let line = queue.popFirst() else { return }
                group.addTask { [coach] in (line, await coach.speech(for: line)?.wav) }
            }
            for _ in 0..<Self.parallelRequests { next() }
            for await (line, wav) in group {
                if let wav {
                    let url = file(for: line)
                    do {
                        try wav.write(to: url, options: .atomic)
                        files[line] = url
                    } catch {
                        logger.notice("Couldn't cache a cue: \(String(describing: type(of: error)), privacy: .public)")
                    }
                } else {
                    // A failure before any success (offline, voice off) means the rest would
                    // fail too; after one, a few are let through as throttling.
                    failures += 1
                    if files.isEmpty || failures >= Self.failuresAllowed {
                        queue.removeAll()
                        cloudWorks = false
                    }
                }
                if let total, case .preparing = state { state = .preparing(done: files.count, of: total) }
                next()
            }
        }
    }

    private func finish(total: Int) {
        state = files.count == total ? .ready : .partial(cloud: files.count, of: total)
        logger.info("Cue voice: \(self.files.count, privacy: .public) of \(total, privacy: .public) lines from the cloud")
    }

    private func file(for line: String) -> URL {
        let digest = SHA256.hash(data: Data("\(voiceKey)|\(line)".utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "\(digest).wav")
    }
}
