import CoreLocation
import Foundation
import os

/// Each outdoor session's route, kept on this phone only, one small file per session. Routes are
/// where the athlete trains, so they never leave the device (Apple Health keeps its own copy).
///
/// A file is a JSON array of `[latitude, longitude, unixTime]`. Routes saved before times were
/// kept are `[latitude, longitude]`; they still draw on the map but have no times, so they give
/// no best efforts.
nonisolated enum RouteStore {
    private static let logger = Logger(subsystem: "app.kesta", category: "Route")

    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Routes", directoryHint: .isDirectory)
    }

    private static func file(for id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString).json")
    }

    static func save(_ route: [CLLocation], for id: UUID) {
        guard route.count > 1 else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let points = route.map { [$0.coordinate.latitude, $0.coordinate.longitude, $0.timestamp.timeIntervalSince1970] }
            try JSONEncoder().encode(points).write(to: file(for: id), options: [.atomic, .completeFileProtection])
        } catch {
            logger.error("Couldn't save a route: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// Removes every route on this phone, when the athlete deletes their data.
    static func eraseAll() {
        guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            logger.error("Couldn't remove the routes: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// The route's coordinates, for the map. Empty when there's no route.
    static func load(for id: UUID) -> [CLLocationCoordinate2D] {
        points(for: id).compactMap { point in
            point.count >= 2 ? CLLocationCoordinate2D(latitude: point[0], longitude: point[1]) : nil
        }
    }

    /// The route with when each point was recorded, or `nil` when there's no route or it was
    /// saved without times.
    static func loadTimed(for id: UUID) -> [CLLocation]? {
        let points = points(for: id)
        guard points.count > 1, points.allSatisfy({ $0.count >= 3 }) else { return nil }
        return points.map { point in
            CLLocation(
                coordinate: CLLocationCoordinate2D(latitude: point[0], longitude: point[1]),
                altitude: 0, horizontalAccuracy: 0, verticalAccuracy: -1,
                timestamp: Date(timeIntervalSince1970: point[2])
            )
        }
    }

    private static func points(for id: UUID) -> [[Double]] {
        guard let data = try? Data(contentsOf: file(for: id)),
              let points = try? JSONDecoder().decode([[Double]].self, from: data)
        else { return [] }
        return points
    }
}
