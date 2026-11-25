import CoreLocation
import Foundation
import os
import SessionKit
import TrainingKit

/// A session in progress, saved as it runs, so it can be picked up if Kesta is closed or
/// crashes mid-session. It's cleared once the session is kept or thrown away.
struct SessionJournal: Codable, Identifiable {
    var session: PlannedSession
    var engine: SessionEngine
    var monitor: AdaptationMonitor
    var samples: [[Int]]
    var series: [Int]
    var adaptations: [AdaptationRecord]
    var stepDistances: [Double]
    var route: [RoutePoint]
    var distance: Double
    var heartSource: HeartSource
    var startedAt: Date
    var savedAt: Date
    /// The session had ended: only the debrief was left.
    var isFinished: Bool

    var id: Date { startedAt }

    enum HeartSource: String, Codable {
        case demo, health, none
    }

    /// Latitude, longitude and time, so the route still saves to Apple Health.
    struct RoutePoint: Codable {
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
