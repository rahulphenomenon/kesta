import CoachKit
import CryptoKit
import Foundation
import Observation
import os

/// The coach's voice for session cues: lines rendered by Gemini text-to-speech before the
/// session starts, kept on this iPhone, and played locally mid-workout, so no cue ever waits on
/// the network. Anything not ready is spoken by the iPhone's own voice (`CueSpeaker`).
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

    /// The most new lines one session may request, a safety cap on cloud cost.
    static let maxNewLinesPerSession = 24
    /// Two at a time keeps first-time preparation quick without tripping per-minute quotas.
    private static let parallelRequests = 2

    private let coach: any Coach
    private let voiceKey: String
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
                    // The first failure (offline, voice off) means the rest would fail too.
                    queue.removeAll()
                }
                if case .preparing = state { state = .preparing(done: files.count, of: total) }
                next()
            }
        }
        finish(total: total)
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
