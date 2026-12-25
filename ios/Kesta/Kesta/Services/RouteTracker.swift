import CoreLocation
import Foundation
import Observation
import os

/// GPS for outdoor sessions: the distance covered, the current pace and the route.
///
/// It starts on the start screen, so the fix is ready by the first step, but counts distance only
/// while the session is recording and not paused. Nothing is ever estimated: without a good fix,
/// distance stays where it was.
@MainActor
@Observable
final class RouteTracker {
    enum Status: Equatable {
        case idle
        /// Waiting for a fix accurate enough to measure with.
        case searching
        case ready
        /// Precise Location is off for Kesta, so no fix is good enough to measure with.
        case imprecise
        /// Location is off for Kesta, or for the phone.
        case denied
    }

    private(set) var status: Status = .idle
    /// Metres covered while recording.
    private(set) var distance: CLLocationDistance = 0
    /// Metres per second over the last half minute, once there's enough to say.
    private(set) var speed: CLLocationSpeed?
    /// Every location counted, in order.
    private(set) var route: [CLLocation] = []
    /// Paused sessions don't count the distance covered while paused.
    var isPaused = false {
        didSet {
            guard isPaused else { return }
            last = nil
            // The pace after a pause is the pace since it, not averaged over standing still.
            recent = []
            speed = nil
        }
    }

    /// Whether location is keeping Kesta running with the phone locked.
    var holdsAppAwake: Bool { background != nil && updates != nil && status != .denied }

    private var isRecording = false
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var serviceSession: CLServiceSession?
    @ObservationIgnored private var background: CLBackgroundActivitySession?
    @ObservationIgnored private var last: CLLocation?
    @ObservationIgnored private var recent: [(time: Date, distance: CLLocationDistance)] = []
    private let logger = Logger(subsystem: "app.kesta", category: "Route")

    /// Worse than this, a fix isn't used.
    private static let usableAccuracy: CLLocationAccuracy = 30
    /// Moves smaller than this are GPS drift, not movement.
    private static let minimumMove: CLLocationDistance = 3
    /// Faster than this between two fixes is a jump in the signal (90 km/h).
    private static let maximumSpeed: CLLocationSpeed = 25
    private static let paceWindow: TimeInterval = 30

    /// Asks for location if needed and starts finding a fix.
    func prepare() {
        guard updates == nil else { return }
        serviceSession = CLServiceSession(authorization: .whenInUse)
        status = .searching
        updates = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates(.fitness) {
                    guard let self, !Task.isCancelled else { return }
                    if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
                        self.status = .denied
                    } else if update.accuracyLimited {
                        self.status = .imprecise
                    } else if let location = update.location {
                        self.receive(location)
                    }
                }
            } catch {
                self?.logger.error("Location updates ended: \(String(describing: type(of: error)), privacy: .public)")
                // Nothing is measured any more; the next `prepare()` can start again.
                guard !Task.isCancelled else { return }
                self?.status = .idle
                self?.updates = nil
            }
        }
    }

    /// Starts counting distance. Keeps location running with the phone locked.
    func startRecording() {
        prepare()
        isRecording = true
        last = nil
        background?.invalidate()
        background = CLBackgroundActivitySession()
    }

    /// Carries on from a session saved before Kesta was closed.
    func restore(_ route: [CLLocation], distance: CLLocationDistance) {
        self.route = route
        self.distance = distance
    }

    /// Stops location entirely.
    func stop() {
        isRecording = false
        updates?.cancel()
        updates = nil
        background?.invalidate()
        background = nil
        serviceSession?.invalidate()
        serviceSession = nil
    }

    private func receive(_ location: CLLocation) {
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= Self.usableAccuracy else {
            if status != .ready { status = .searching }
            return
        }
        status = .ready
        guard isRecording, !isPaused else { return }
        if let last {
            let move = location.distance(from: last)
            let seconds = location.timestamp.timeIntervalSince(last.timestamp)
            guard seconds > 0, move / seconds <= Self.maximumSpeed else { return }
            if move >= Self.minimumMove {
                distance += move
                self.last = location
                route.append(location)
            }
        } else {
            last = location
            route.append(location)
        }
        updateSpeed(at: location.timestamp)
    }

    private func updateSpeed(at time: Date) {
        recent.append((time, distance))
        recent.removeAll { time.timeIntervalSince($0.time) > Self.paceWindow }
        guard let first = recent.first, time.timeIntervalSince(first.time) >= 10 else {
            speed = nil
            return
        }
        speed = (distance - first.distance) / time.timeIntervalSince(first.time)
    }
}

/// Distance, pace and speed in the athlete's units.
enum RouteFormat {
    static var usesMetric: Bool { Locale.current.measurementSystem == .metric }
    static var unitMeters: Double { usesMetric ? 1000 : 1609.344 }

    /// "3.42" and "km".
    static func distance(_ meters: Double) -> (value: String, unit: LocalizedStringResource) {
        ((meters / unitMeters).formatted(.number.precision(.fractionLength(2))), usesMetric ? "km" : "mi")
    }

    /// "5:12" and "/km", for running and walking. `nil` when too slow to mean anything.
    static func pace(_ speed: Double) -> (value: String, unit: LocalizedStringResource)? {
        guard speed > 0.5 else { return nil }
        let seconds = Int((unitMeters / speed).rounded())
        guard seconds < 60 * 60 else { return nil }
        return (Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)), usesMetric ? "/km" : "/mi")
    }

    /// "24.3" and "km/h", for riding.
    static func speed(_ speed: Double) -> (value: String, unit: LocalizedStringResource) {
        ((speed * 3600 / unitMeters).formatted(.number.precision(.fractionLength(1))), usesMetric ? "km/h" : "mph")
    }
}
