import Foundation
import Network
import Observation

/// Whether the device has a usable network path. Used for routing and offline states.
@MainActor
@Observable
final class ConnectivityMonitor {
    /// `nil` until the first path update arrives, a few milliseconds after `start()`.
    private(set) var status: Bool?
    @ObservationIgnored private var monitoring: Task<Void, Never>?

    /// Treats "not known yet" as offline, so a cold launch never routes to the cloud blind.
    var isOnline: Bool { status ?? false }

    func start() {
        guard monitoring == nil else { return }
        monitoring = Task { [weak self] in
            for await path in NWPathMonitor() {
                self?.status = path.status == .satisfied
            }
        }
    }

    func stop() {
        monitoring?.cancel()
        monitoring = nil
    }
}
