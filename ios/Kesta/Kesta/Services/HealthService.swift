import CoreLocation
import Foundation
import HealthKit
import Observation
import os
import TrainingKit

/// Apple Health: what Kesta reads to fit the plan, the live heart rate during a session, and
/// the workouts it saves (docs/ARCHITECTURE.md §5).
///
/// iPhone has no heart-rate sensor: live heart rate comes from heart-rate AirPods or a Bluetooth strap, through
/// an `HKWorkoutSession`. The session also keeps Kesta running while the phone is locked.
@MainActor
@Observable
final class HealthService {
    /// What Kesta found in Apple Health for onboarding. Every value keeps its date.
    struct Snapshot: Equatable, Sendable {
        var vo2Max: Measured<Double>?
        var restingHeartRate: Measured<Int>?
        var birthYear: Int?
        var sex: FormulaSex?
        var heightCm: Double?
        var weightKg: Double?

        var isEmpty: Bool {
            vo2Max == nil && restingHeartRate == nil && birthYear == nil && sex == nil && heightCm == nil && weightKg == nil
        }
    }

    enum Access: Equatable {
        /// Health data isn't available on this device.
        case unavailable
        /// Kesta hasn't asked yet.
        case notAsked
        /// Kesta asked. Read permissions are private, so Kesta can't tell which were granted.
        case asked
    }

    private(set) var access: Access
    let store = HKHealthStore()
    private let logger = Logger(subsystem: "app.kesta", category: "Health")

    static let provenanceSource = "Apple Health"

    private static let readTypes: Set<HKObjectType> = [
        HKQuantityType(.heartRate),
        HKQuantityType(.vo2Max),
        HKQuantityType(.restingHeartRate),
        HKQuantityType(.heartRateRecoveryOneMinute),
        HKQuantityType(.distanceWalkingRunning),
        HKQuantityType(.distanceCycling),
        HKQuantityType(.distanceSwimming),
        HKQuantityType(.distanceRowing),
        HKQuantityType(.distanceCrossCountrySkiing),
        HKQuantityType(.height),
        HKQuantityType(.bodyMass),
        HKCharacteristicType(.dateOfBirth),
        HKCharacteristicType(.biologicalSex),
        HKObjectType.workoutType(),
    ]

    private static let shareTypes: Set<HKSampleType> = [
        HKObjectType.workoutType(),
        HKQuantityType(.heartRate),
        HKQuantityType(.activeEnergyBurned),
        HKQuantityType(.distanceWalkingRunning),
        HKQuantityType(.distanceCycling),
        HKSeriesType.workoutRoute(),
    ]

    /// Whether Kesta may save workouts. The one permission Kesta can check directly.
    private(set) var canSaveWorkouts = false
    /// Whether some of what Kesta reads hasn't been asked for yet (records and trends were
    /// added after the first ask), so the system sheet would show.
    private(set) var hasNewReadTypes = false
    /// Whether Kesta asked before it saved routes, so asking again would add them.
    private(set) var needsRouteAccess = false

    init() {
        access = HKHealthStore.isHealthDataAvailable() ? .notAsked : .unavailable
    }

    var isAvailable: Bool { access != .unavailable }
    /// Kesta asked, and may not save workouts. Without that there's no Apple Health workout, so
    /// no live heart rate either.
    var isRefused: Bool { access == .asked && !canSaveWorkouts }

    /// Reads what Kesta has asked for and may save. HealthKit answers these over a synchronous
    /// call that can take seconds at launch, so they're read off the main thread.
    func refreshAccess() async {
        guard isAvailable else { return }
        let store = store
        // Detached so the synchronous HealthKit calls never block the main actor.
        let (workouts, routes) = await Task.detached {
            (store.authorizationStatus(for: HKObjectType.workoutType()), store.authorizationStatus(for: HKSeriesType.workoutRoute()))
        }.value
        if workouts != .notDetermined { access = .asked }
        canSaveWorkouts = workouts == .sharingAuthorized
        needsRouteAccess = access == .asked && routes == .notDetermined
        let request = try? await store.statusForAuthorizationRequest(toShare: Self.shareTypes, read: Self.readTypes)
        hasNewReadTypes = access == .asked && request == .shouldRequest
    }

    /// Shows the system permission sheet the first time; later calls return at once.
    func requestAccess() async {
        guard isAvailable else { return }
        do {
            try await store.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
            // Sets `access` with what was allowed, so the screen never shows one without the other.
            await refreshAccess()
        } catch {
            logger.error("Health authorization failed: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// Reads what Apple Health knows that onboarding asks for. Missing values stay `nil`.
    func snapshot() async -> Snapshot {
        guard isAvailable else { return Snapshot() }
        async let vo2 = latest(.vo2Max, unit: HKUnit(from: "ml/kg*min"))
        async let resting = latest(.restingHeartRate, unit: .count().unitDivided(by: .minute()))
        async let height = latest(.height, unit: .meterUnit(with: .centi))
        async let weight = latest(.bodyMass, unit: .gramUnit(with: .kilo))
        var result = Snapshot()
        if let (value, date) = await vo2 {
            result.vo2Max = Measured(value, provenance: .measured(source: Self.provenanceSource), recordedAt: date)
        }
        if let (value, date) = await resting {
            result.restingHeartRate = Measured(Int(value.rounded()), provenance: .measured(source: Self.provenanceSource), recordedAt: date)
        }
        result.heightCm = await height?.0
        result.weightKg = await weight?.0
        let store = store
        // Detached: these characteristics are synchronous HealthKit calls.
        let (birth, sex) = await Task.detached {
            ((try? store.dateOfBirthComponents())?.year, (try? store.biologicalSex())?.biologicalSex)
        }.value
        result.birthYear = birth
        switch sex {
        case .female?: result.sex = .female
        case .male?: result.sex = .male
        default: break
        }
        return result
    }

    // MARK: - Progress

    /// What Apple Health knows that shows progress. Every value is measured, with its date.
    struct Progress: Equatable, Sendable {
        /// VO2 max estimates (on Apple Watch, "Cardio Fitness"), oldest first.
        var vo2Max: [FitnessEstimate] = []
        var restingHeartRate: [MeasuredTrend.Sample] = []
        /// How far heart rate drops in the minute after a workout, in beats per minute.
        var heartRateRecovery: [MeasuredTrend.Sample] = []
        /// Workouts recorded by other apps and devices, mapped to Kesta's machines.
        var workouts: [Activity] = []

        var isEmpty: Bool { vo2Max.isEmpty && restingHeartRate.isEmpty && heartRateRecovery.isEmpty && workouts.isEmpty }
    }

    /// The last year of VO2 max, resting heart rate, heart-rate recovery and workouts. Kesta's
    /// own workouts are left out: they're already in Kesta's history. Empty without access.
    func progress(since start: Date) async -> Progress {
        guard isAvailable, access == .asked else { return Progress() }
        async let vo2 = samples(.vo2Max, unit: HKUnit(from: "ml/kg*min"), since: start)
        async let resting = samples(.restingHeartRate, unit: .count().unitDivided(by: .minute()), since: start)
        async let recovery = samples(.heartRateRecoveryOneMinute, unit: .count().unitDivided(by: .minute()), since: start)
        async let others = workouts(since: start)
        var result = Progress()
        result.vo2Max = await vo2
            .filter { (15...90).contains($0.value) }
            .map { FitnessEstimate(vo2Max: $0.value, source: .appleHealth, measuredAt: $0.date) }
        result.restingHeartRate = await resting.filter { (30...120).contains($0.value) }
        result.heartRateRecovery = await recovery.filter { (1...100).contains($0.value) }
        result.workouts = await others
        return result
    }

    private func samples(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, since start: Date) async -> [MeasuredTrend.Sample] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(identifier), predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.endDate)],
            limit: nil
        )
        guard let samples = try? await descriptor.result(for: store) else { return [] }
        return samples.map { MeasuredTrend.Sample(date: $0.endDate, value: $0.quantity.doubleValue(for: unit)) }
    }

    private func workouts(since start: Date) async -> [Activity] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1_000
        )
        guard let workouts = try? await descriptor.result(for: store) else { return [] }
        let own = HKSource.default()
        return workouts.compactMap { workout -> Activity? in
            // Kesta's own sessions are in its history already. One without a session ID was saved by
            // an earlier version, which left nothing but this.
            if workout.sourceRevision.source == own, workout.metadata?[HKMetadataKeyExternalUUID] != nil { return nil }
            guard let mode = CardioMode(workout) else { return nil }
            let meters = mode.healthDistanceType
                .flatMap { workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meter()) }
                .flatMap { $0 > 0 ? $0 : nil }
            return Activity(
                id: workout.uuid.uuidString,
                mode: mode,
                start: workout.startDate,
                seconds: workout.duration,
                meters: meters,
                origin: .appleHealth(source: workout.sourceRevision.source.name)
            )
        }
    }

    /// The workout left running when Kesta was closed mid-session, to carry on recording it.
    func recoverWorkout() async -> HKWorkoutSession? {
        guard isAvailable, access == .asked else { return nil }
        return try? await store.recoverActiveWorkoutSession()
    }

    /// Ends a workout left running when Kesta was closed mid-session, without saving it, when
    /// there's no session to pick up.
    func endAbandonedWorkout() async {
        await refreshAccess()
        guard isAvailable, access == .asked,
              let session = try? await store.recoverActiveWorkoutSession()
        else { return }
        abandon(session)
    }

    /// Ends a recovered workout without saving it, when nothing will carry it on.
    func abandon(_ session: HKWorkoutSession) {
        session.end()
        session.associatedWorkoutBuilder().discardWorkout()
        logger.notice("Ended a workout left running")
    }

    private func latest(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit) async -> (Double, Date)? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(identifier))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        guard let sample = try? await descriptor.result(for: store).first else { return nil }
        return (sample.quantity.doubleValue(for: unit), sample.endDate)
    }
}

/// One workout in Apple Health: the session that keeps Kesta running, and the builder that
/// collects heart rate and saves the workout when it ends.
///
/// HealthKit calls the delegates on its own queues, so this type isn't tied to an actor; it
/// hands what happens to the caller as an async stream.
nonisolated final class WorkoutRecorder: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate, @unchecked Sendable {
    private let session: HKWorkoutSession
    private let builder: HKLiveWorkoutBuilder
    private let logger = Logger(subsystem: "app.kesta", category: "Workout")
    private let continuation: AsyncStream<Event>.Continuation
    private let store: HKHealthStore
    private let mode: CardioMode
    /// What the workout reports while it runs. Only the latest few are kept if the caller falls
    /// behind; nothing follows `stopped`.
    let events: AsyncStream<Event>

    nonisolated enum Event: Sendable {
        /// A new heart-rate reading, in beats per minute.
        case heartRate(Int)
        /// Apple Health ended the workout before Kesta did.
        case stopped
    }

    /// Carries on with a workout recovered after Kesta was closed mid-session.
    init(recovering session: HKWorkoutSession, store: HKHealthStore, mode: CardioMode) {
        self.store = store
        self.mode = mode
        self.session = session
        builder = session.associatedWorkoutBuilder()
        (events, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(8))
        super.init()
        session.delegate = self
        builder.delegate = self
        // A recovered workout comes back without its data source, and records nothing without it.
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: session.workoutConfiguration)
    }

    init(store: HKHealthStore, mode: CardioMode) throws {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = mode.workoutActivityType
        configuration.locationType = mode.isOutdoor ? .outdoor : .indoor
        if mode == .swim {
            configuration.swimmingLocationType = .pool
            configuration.lapLength = HKQuantity(unit: .meter(), doubleValue: 25)
        }
        self.store = store
        self.mode = mode
        session = try HKWorkoutSession(healthStore: store, configuration: configuration)
        builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
        (events, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(8))
        super.init()
        session.delegate = self
        builder.delegate = self
    }

    func start() async throws {
        let date = Date.now
        session.startActivity(with: date)
        try await builder.beginCollection(at: date)
    }

    func pause() { session.pause() }
    /// Holds a recovered workout until the athlete carries on. It may have been closed while
    /// paused, and pausing twice is an error.
    func pauseIfRunning() { if session.state == .running { session.pause() } }
    func resume() { session.resume() }

    /// Stops collecting at the end of the session, so time spent on the debrief isn't recorded.
    /// GPS distance is added when Apple Health didn't measure any itself.
    func stop(at date: Date, distanceMeters: Double?) async {
        continuation.finish()
        session.stopActivity(with: date)
        if let distanceMeters, distanceMeters > 0, let type = mode.distanceType, let start = builder.startDate,
           builder.statistics(for: type)?.sumQuantity() == nil {
            let sample = HKQuantitySample(type: type, quantity: HKQuantity(unit: .meter(), doubleValue: distanceMeters), start: start, end: date)
            try? await builder.addSamples([sample])
        }
        try? await builder.endCollection(at: date)
    }

    /// Saves the stopped workout to Apple Health under its session's ID, with its route for an
    /// outdoor session, and ends the session.
    func save(route: [CLLocation], sessionID: UUID) async throws {
        defer { session.end() }
        do {
            try await builder.addMetadata([HKMetadataKeyExternalUUID: sessionID.uuidString])
        } catch {
            // Without it the workout is still worth saving; Progress may count it twice.
            logger.error("Couldn't mark the workout: \(String(describing: type(of: error)), privacy: .public)")
        }
        guard let workout = try await builder.finishWorkout() else { return }
        guard route.count > 1 else { return }
        let routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: nil)
        do {
            try await routeBuilder.insertRouteData(route)
            _ = try await routeBuilder.finishRoute(with: workout, metadata: nil)
        } catch {
            // The workout is saved; only its map is missing.
            logger.error("Couldn't save the route: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// Ends the workout without saving it, for a false start.
    func discard() {
        continuation.finish()
        session.end()
        builder.discardWorkout()
    }

    // MARK: Delegates

    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let heartRate = HKQuantityType(.heartRate)
        guard collectedTypes.contains(heartRate),
              let quantity = workoutBuilder.statistics(for: heartRate)?.mostRecentQuantity()
        else { return }
        continuation.yield(.heartRate(Int(quantity.doubleValue(for: .count().unitDivided(by: .minute())).rounded())))
    }

    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        // When Kesta ends the workout it closes the stream first, so this reaches the caller
        // only when something else did.
        if toState == .ended || toState == .stopped { continuation.yield(.stopped) }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        logger.error("Workout session failed: \(String(describing: type(of: error)), privacy: .public)")
        // Some errors, such as a second pause, leave the workout running.
        if workoutSession.state != .running, workoutSession.state != .paused { continuation.yield(.stopped) }
    }
}

extension CardioMode {
    /// The machine an Apple Health workout was done on, or `nil` for kinds Kesta doesn't plan
    /// (strength, yoga, outdoor skiing and so on).
    nonisolated init?(_ workout: HKWorkout) {
        let indoor = workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool ?? false
        switch workout.workoutActivityType {
        case .running: self = indoor ? .treadmill : .outdoorRun
        case .cycling: self = indoor ? .indoorBike : .outdoorRide
        case .rowing: self = .rower
        case .crossCountrySkiing:
            guard indoor else { return nil }
            self = .skiErg
        case .elliptical: self = .elliptical
        case .walking, .hiking: self = .walkHike
        case .swimming: self = .swim
        default: return nil
        }
    }

    /// Where Apple Health keeps distance for workouts on this machine.
    nonisolated var healthDistanceType: HKQuantityType? {
        switch self {
        case .outdoorRun, .treadmill, .walkHike: HKQuantityType(.distanceWalkingRunning)
        case .outdoorRide, .indoorBike: HKQuantityType(.distanceCycling)
        case .swim: HKQuantityType(.distanceSwimming)
        case .rower: HKQuantityType(.distanceRowing)
        case .skiErg: HKQuantityType(.distanceCrossCountrySkiing)
        case .elliptical, .airBike: nil
        }
    }

    /// Where Apple Health keeps this mode's distance, for modes GPS measures.
    nonisolated var distanceType: HKQuantityType? {
        switch self {
        case .outdoorRun, .walkHike: HKQuantityType(.distanceWalkingRunning)
        case .outdoorRide: HKQuantityType(.distanceCycling)
        default: nil
        }
    }

    /// The matching Apple Health workout type.
    nonisolated var workoutActivityType: HKWorkoutActivityType {
        switch self {
        case .outdoorRun, .treadmill: .running
        case .outdoorRide, .indoorBike, .airBike: .cycling
        case .rower: .rowing
        case .skiErg: .crossCountrySkiing
        case .elliptical: .elliptical
        case .walkHike: .hiking
        case .swim: .swimming
        }
    }
}
