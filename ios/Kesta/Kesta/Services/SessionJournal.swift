import CoreLocation
import Foundation
import os
import SessionKit
import TrainingKit

/// A session in progress, saved as it runs, so it can be picked up if Kesta is closed or
/// crashes mid-session. It's cleared once the session is kept or thrown away.
///
/// Not tied to the main actor, so `SessionJournalWriter` can encode it in the background.
nonisolated struct SessionJournal: Codable, Identifiable, Sendable {
    var session: PlannedSession
    var engine: SessionEngine
    var monitor: AdaptationMonitor
    /// Each step's heart rate, as totals.
    var heart: [HeartRateTally]
    var series: [Int]
    var adaptations: [AdaptationRecord]
    var stepDistances: [Double]
    /// The distance when the step under way began, so a distance test carries on from what's
    /// already covered.
    var stepStartDistance: Double
    /// Each step's index in the session as planned, which shifts when a change drops steps.
    var plannedIndex: [Int]
    /// The ID the finished session is saved under, the same however often it's picked up, so it
    /// can't be saved twice.
    var recordID: UUID
    var route: [RoutePoint]
    var distance: Double
    var heartSource: HeartSource
    var startedAt: Date
    var savedAt: Date
    /// The session had ended: only the debrief was left.
    var isFinished: Bool

    var id: Date { startedAt }

    nonisolated enum HeartSource: String, Codable, Sendable {
        case demo, health, none
    }

    /// Latitude, longitude and time, so the route still saves to Apple Health.
    nonisolated struct RoutePoint: Codable, Sendable {
        var latitude: Double
        var longitude: Double
        var time: Date

        init(_ location: CLLocation) {
            latitude = location.coordinate.latitude
            longitude = location.coordinate.longitude
            time = location.timestamp
        }

        var location: CLLocation {
            CLLocation(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), altitude: 0, horizontalAccuracy: 10, verticalAccuracy: -1, timestamp: time)
        }
    }

    /// Picking up mid-session makes sense only soon after it stopped.
    var canResume: Bool { !isFinished && Date.now.timeIntervalSince(savedAt) < 2 * 60 * 60 }

    // MARK: - Storage

    private static let logger = Logger(subsystem: "app.kesta", category: "Journal")
    private static var file: URL { URL.applicationSupportDirectory.appending(path: "session-journal.json") }

    func save() {
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(self).write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            Self.logger.error("Couldn't save the session journal: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// The session that was running when Kesta last stopped, if any.
    static func load() -> SessionJournal? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        guard let journal = try? JSONDecoder().decode(SessionJournal.self, from: data) else {
            // Written by an older version or damaged: nothing to pick up.
            clear()
            return nil
        }
        return journal
    }

    static func clear() {
        try? FileManager.default.removeItem(at: file)
    }
}

/// Writes a running session's journal off the main thread, one at a time and in order. The
/// journal grows with the route, so encoding it must never hold up the clock.
actor SessionJournalWriter {
    /// The newest request handled. Requests are numbered where they're made, so one that arrives
    /// late can't replace a newer journal or bring back one that was cleared.
    private var latest = 0

    func save(_ journal: SessionJournal, request: Int) {
        guard request > latest else { return }
        latest = request
        journal.save()
    }

    func clear(request: Int) {
        guard request > latest else { return }
        latest = request
        SessionJournal.clear()
    }
}
