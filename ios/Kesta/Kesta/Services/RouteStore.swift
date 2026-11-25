import CoreLocation
import Foundation
import os

/// Each outdoor session's route, kept on this phone only, one small file per session. Routes are
/// where the athlete trains, so they never leave the device (Apple Health keeps its own copy).
enum RouteStore {
    private static let logger = Logger(subsystem: "app.kesta", category: "Route")

    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Routes", directoryHint: .isDirectory)
    }

    private static func file(for id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString).json")
    }

    static func save(_ route: [CLLocationCoordinate2D], for id: UUID) {
        guard route.count > 1 else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let points = route.map { [$0.latitude, $0.longitude] }
            try JSONEncoder().encode(points).write(to: file(for: id), options: [.atomic, .completeFileProtection])
        } catch {
            logger.error("Couldn't save a route: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    static func load(for id: UUID) -> [CLLocationCoordinate2D] {
        guard let data = try? Data(contentsOf: file(for: id)),
              let points = try? JSONDecoder().decode([[Double]].self, from: data)
        else { return [] }
        return points.compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
    }
}
