import FirebaseFirestore
import Foundation
import Observation
import os
import TrainingKit

/// The link to the athlete's SPECS glasses (docs/ARCHITECTURE.md §6, SPECS Lens link).
///
/// - **Link:** the Lens shows a code; `link(code:)` claims `lensLinks/{code}` and creates
///   `lenses/{lensUid}` in one batch.
/// - **Workouts, iPhone → glasses:** the next planned session for each machine goes to
///   `lenses/{lensUid}/workouts/{machine}` once `TrainingRules.lensWorkout` has checked it. A
///   machine with nothing to send gets no document, so the Lens shows its demo workout. Sent
///   again whenever the plan changes.
/// - **Results, glasses → iPhone:** each `lenses/{lensUid}/results/{id}` is copied, every field
///   kept, into `users/{uid}/sessions/{id}` and deleted from the Lens in the same batch.
@MainActor
@Observable
final class LensSync {
    struct LinkedLens: Identifiable, Equatable {
        /// The Lens's own anonymous Firebase user.
        let id: String
        let linkedAt: Date?
    }

    /// What one Lens station runs now.
    enum Station: Equatable {
        /// A session from the plan.
        case workout(title: String, date: Date)
        /// Nothing to send, so the station shows its demo workout.
        case demo(LensWorkoutError?)
    }

    enum LinkError: Error, Equatable {
        /// Not six characters from the code alphabet.
        case invalidCode
        /// No such code, or older than 10 minutes.
        case expired
        /// Claimed by another account.
        case alreadyLinked
        case offline
        case notSignedIn
        case unexpected(code: Int)
    }

    /// Codes the Lens shows: letters and digits without look-alikes (no I, O, 0 or 1).
    static let codeAlphabet = Set("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    static let codeLength = 6
    static let schemaVersion = 1

    static func isLinkCode(_ code: String) -> Bool {
        code.count == codeLength && code.allSatisfy(codeAlphabet.contains)
    }

    private(set) var lenses: [LinkedLens] = []
    private(set) var stations: [LensMachine: Station] = [:]
    /// Workouts finished on the glasses and imported, newest first.
    private(set) var sessions: [GlassesSession] = []
    /// Whether the list of linked lenses has loaded once.
    private(set) var hasLoaded = false

    private let database: Firestore
    private let training: TrainingStore
    private let connectivity: ConnectivityMonitor
    private let logger = Logger(subsystem: "app.kesta", category: "LensSync")
    @ObservationIgnored private var uid: String?
    @ObservationIgnored private var listeners: [Task<Void, Never>] = []
    @ObservationIgnored private var resultListeners: [String: Task<Void, Never>] = [:]
    /// What each lens's station was last sent: a workout, or `nil` for a deleted document.
    @ObservationIgnored private var sent: [String: LensWorkout?] = [:]
    /// Results being imported, so a snapshot that arrives mid-batch doesn't import twice.
    @ObservationIgnored private var importing: Set<String> = []
    /// A listener stopped (offline too long, or refused), so the next `start` begins again.
    @ObservationIgnored private var listenerFailed = false
    /// When each Lens was linked, exactly as the server has it: the results query must name the
    /// same moment the rules check, and a `Date` would round it.
    @ObservationIgnored private var linkTimes: [String: Timestamp] = [:]
    /// Counts sign-outs, so work that waited on the network never lands in the next account.
    @ObservationIgnored private var epoch = 0

    init(training: TrainingStore, connectivity: ConnectivityMonitor, database: Firestore = Firestore.firestore()) {
        self.training = training
        self.connectivity = connectivity
        self.database = database
        stations = Self.stations(for: training.snapshot)
    }

    // MARK: Start

    /// Listens to this account's lenses, their results and the imported sessions. Call once
    /// the account document exists.
    /// Safe to call again: it restarts only after a listener stopped, or for another account.
    func start(uid: String) {
        guard self.uid != uid || listenerFailed else { return }
        listenerFailed = false
        stop()
        self.uid = uid
        sendSavedSessions(to: uid)
        let lensQuery = database.collection("lenses").whereField("ownerUid", isEqualTo: uid)
        listeners.append(Task { [weak self] in
            do {
                for try await snapshot in lensQuery.snapshots(includeMetadataChanges: true) {
                    guard !Task.isCancelled else { return }
                    self?.lensesChanged(snapshot)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.listenerFailed = true
                self?.log(error, "Lens listener stopped")
            }
        })
        let sessionsQuery = database.collection("users").document(uid).collection("sessions")
            .order(by: "createdAt", descending: true)
            .limit(to: 100)
        listeners.append(Task { [weak self] in
            do {
                for try await snapshot in sessionsQuery.snapshots {
                    guard !Task.isCancelled else { return }
                    self?.sessionsChanged(snapshot)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.listenerFailed = true
                self?.log(error, "Glasses sessions listener stopped")
            }
        })
    }

    private func sessionsChanged(_ snapshot: QuerySnapshot) {
        sessions = snapshot.documents.compactMap { GlassesSession(id: $0.documentID, data: $0.data()) }
        markPlannedDone(in: training.snapshot)
    }

    /// Marks the planned sessions the glasses finished as done, also when another iPhone imported
    /// them, or when a plan from the account arrived after them.
    private func markPlannedDone(in snapshot: TrainingStore.Snapshot?) {
        guard let block = snapshot?.block else { return }
        let done = Set(sessions.compactMap(\.plannedSessionID))
        guard block.sessions.contains(where: { $0.status == .planned && done.contains($0.id) }) else { return }
        // In a moment: this can run while the plan is being saved.
        Task { training.markDone(done) }
    }

    /// Forgets the account: listeners stop and the glasses list empties. Used when the athlete
    /// deletes their data or joins another account; `start(uid:)` begins again with the next one.
    func signOut() {
        epoch += 1
        stop()
        uid = nil
        lenses = []
        sessions = []
        hasLoaded = false
        listenerFailed = false
        importing = []
        stations = Self.stations(for: nil)
    }

    private func stop() {
        listeners.forEach { $0.cancel() }
        listeners = []
        resultListeners.values.forEach { $0.cancel() }
        resultListeners = [:]
        linkTimes = [:]
        sent = [:]
    }

    private func lensesChanged(_ snapshot: QuerySnapshot) {
        let linked = snapshot.documents.map { document in
            LinkedLens(id: document.documentID, linkedAt: (document.data()["linkedAt"] as? Timestamp)?.dateValue())
        }
        .sorted { ($0.linkedAt ?? .distantFuture) < ($1.linkedAt ?? .distantFuture) }
        let ids = Set(linked.map(\.id))
        linkTimes = Dictionary(snapshot.documents.compactMap { document in
            (document.data()["linkedAt"] as? Timestamp).map { (document.documentID, $0) }
        }, uniquingKeysWith: { first, _ in first })
        for (lensUid, task) in resultListeners where !ids.contains(lensUid) {
            task.cancel()
            resultListeners[lensUid] = nil
            for machine in LensMachine.allCases { sent[Self.key(lensUid, machine)] = nil }
        }
        // A link this iPhone just wrote shows here before the server has it, and the server
        // refuses to share that Lens's results until it does, so listening waits for the
        // confirmed copy.
        let confirmed = Set(snapshot.documents.filter { !$0.metadata.hasPendingWrites }.map(\.documentID))
        for lens in linked where resultListeners[lens.id] == nil && confirmed.contains(lens.id) {
            guard let since = linkTimes[lens.id] else { continue }
            listenForResults(lensUid: lens.id, since: since)
        }
        lenses = linked
        hasLoaded = true
        sendWorkouts()
    }

    // MARK: Link

    /// Claims the code a Lens shows and links that Lens to this account.
    func link(code raw: String) async throws(LinkError) {
        let code = raw.uppercased()
        guard Self.isLinkCode(code) else { throw .invalidCode }
        guard let uid else { throw .notSignedIn }
        guard connectivity.isOnline else { throw .offline }

        let request = database.collection("lensLinks").document(code)
        let data: [String: Any]
        do {
            // Only the server's copy will do: a code is good for 10 minutes and claimed once.
            guard let fetched = try await request.getDocument(source: .server).data() else { throw LinkError.expired }
            data = fetched
        } catch let error as LinkError {
            throw error
        } catch {
            throw Self.linkError(error)
        }
        guard let lensUid = data["lensUid"] as? String, lensUid != uid else { throw .expired }
        if let linkedUid = data["linkedUid"] as? String {
            // Claimed already: by this account, the glasses are linked; otherwise, not ours.
            if linkedUid == uid, lenses.contains(where: { $0.id == lensUid }) { return }
            throw .alreadyLinked
        }

        let batch = database.batch()
        batch.updateData(["linkedUid": uid, "linkedAt": FieldValue.serverTimestamp()], forDocument: request)
        batch.setData([
            "ownerUid": uid,
            "linkCode": code,
            "linkedAt": FieldValue.serverTimestamp(),
        ], forDocument: database.collection("lenses").document(lensUid))
        // The server confirms in a second or two. If the network drops mid-link, Firestore
        // keeps the write and sends it when it can, and the link shows from the local copy, so
        // the screen stops waiting after 15 s instead of spinning until the network is back. The
        // two race through a stream: a task group would wait for the write whatever happened.
        let (outcomes, continuation) = AsyncStream.makeStream(of: Result<Bool, any Error>.self)
        Task {
            do {
                try await batch.commit()
                continuation.yield(.success(true))
            } catch {
                log(error, "Link failed")
                continuation.yield(.failure(error))
            }
        }
        let timeout = Task {
            try? await Task.sleep(for: .seconds(15))
            continuation.yield(.success(false))
        }
        var iterator = outcomes.makeAsyncIterator()
        let outcome = await iterator.next() ?? .success(false)
        timeout.cancel()
        continuation.finish()
        switch outcome {
        case .success(true):
            logger.info("Linked glasses")
        case .success(false):
            logger.notice("Link waiting for the network")
        case .failure(let error):
            throw Self.linkError(error)
        }
    }

    /// Unlinks a Lens: its workouts, any finished ones not imported yet, and the link go, so
    /// whoever links it next finds nothing. The Lens notices and asks to link again.
    func unlink(_ lensUid: String) {
        let lens = database.collection("lenses").document(lensUid)
        let batch = database.batch()
        // Rules check ownership against the link as it was before the batch, so the workouts
        // can go in the same batch as the link itself.
        for machine in LensMachine.allCases {
            batch.deleteDocument(lens.collection("workouts").document(machine.rawValue))
        }
        let since = linkTimes[lensUid]
        Task {
            if let since {
                do {
                    let results = try await Self.results(of: lens, since: since).getDocuments(source: .cache)
                    for result in results.documents { batch.deleteDocument(result.reference) }
                } catch {
                    // The rules keep them from the next owner either way.
                    log(error, "Couldn't list the results to clear")
                }
            }
            batch.deleteDocument(lens)
            do {
                try await batch.commit()
                logger.info("Unlinked glasses")
            } catch {
                log(error, "Unlink failed")
            }
        }
    }

    /// Unlinks every Lens and waits for the server, before this iPhone leaves the account.
    func unlinkAll() async throws {
        for linked in lenses {
            let lens = try await database.collection("lenses").document(linked.id).getDocument(source: .server)
            guard lens.exists else { continue }
            let batch = database.batch()
            for document in try await AccountDeletion.contents(of: lens, source: .server) { batch.deleteDocument(document) }
            batch.deleteDocument(lens.reference)
            try await batch.commit()
        }
    }

    private static func linkError(_ error: any Error) -> LinkError {
        let nsError = error as NSError
        guard nsError.domain == FirestoreErrorDomain else { return .unexpected(code: nsError.code) }
        switch FirestoreErrorCode.Code(rawValue: nsError.code) {
        // The rules refuse a code that doesn't exist, is over 10 minutes old, or was just claimed.
        case .permissionDenied, .notFound: return .expired
        case .unavailable, .deadlineExceeded: return .offline
        default: return .unexpected(code: nsError.code)
        }
    }

    // MARK: Workouts, iPhone → glasses

    /// Called after every plan change. Sends what changed to every linked Lens.
    func planChanged(_ snapshot: TrainingStore.Snapshot?) {
        markPlannedDone(in: snapshot)
        stations = Self.stations(for: snapshot)
        sendWorkouts(snapshot)
    }

    /// Picks each station's workout again for today, so a day that passed with its session
    /// undone doesn't leave the glasses on it. Only what changed is sent.
    func refresh() {
        planChanged(training.snapshot)
    }

    /// The workout each station runs for `snapshot`, checked by the rules.
    static func workouts(for snapshot: TrainingStore.Snapshot?, on date: Date = .now) -> [LensMachine: Result<LensWorkout, LensWorkoutError>] {
        guard let snapshot else { return [:] }
        var workouts: [LensMachine: Result<LensWorkout, LensWorkoutError>] = [:]
        for machine in LensMachine.allCases {
            guard let session = TrainingRules.nextLensSession(for: machine, in: snapshot.block, from: date) else { continue }
            workouts[machine] = TrainingRules.lensWorkout(for: session, profile: snapshot.profile, title: String(localized: SessionCopy.name(for: session)), on: date)
        }
        return workouts
    }

    private static func stations(for snapshot: TrainingStore.Snapshot?) -> [LensMachine: Station] {
        let workouts = workouts(for: snapshot)
        var stations: [LensMachine: Station] = [:]
        for machine in LensMachine.allCases {
            switch workouts[machine] {
            case .success(let workout):
                let date = snapshot?.block.sessions.first { $0.id == workout.plannedSessionID }?.date ?? .now
                stations[machine] = .workout(title: workout.title, date: date)
            case .failure(let error):
                stations[machine] = .demo(error)
            case nil:
                stations[machine] = .demo(nil)
            }
        }
        return stations
    }

    private func sendWorkouts(_ snapshot: TrainingStore.Snapshot?? = nil) {
        guard uid != nil, !lenses.isEmpty else { return }
        let workouts = Self.workouts(for: snapshot ?? training.snapshot)
        for lens in lenses {
            let workoutsRef = database.collection("lenses").document(lens.id).collection("workouts")
            for machine in LensMachine.allCases {
                let workout = try? workouts[machine]?.get()
                let key = Self.key(lens.id, machine)
                // Unchanged since the last send: nothing to write.
                if let previous = sent[key], previous == workout { continue }
                sent[key] = .some(workout)
                let document = workoutsRef.document(machine.rawValue)
                Task {
                    do {
                        if let workout {
                            try await document.setData(Self.data(for: workout))
                        } else {
                            try await document.delete()
                        }
                    } catch {
                        sent[key] = nil
                        log(error, "Workout send failed")
                    }
                }
            }
        }
    }

    /// The workout document (docs/ARCHITECTURE.md §6, step 4).
    static func data(for workout: LensWorkout) -> [String: Any] {
        [
            "schemaVersion": LensWorkout.schemaVersion,
            "machine": workout.machine.rawValue,
            "title": workout.title,
            "archetype": workout.archetype,
            "hrMaxBpm": workout.hrMaxBpm,
            "hrMaxSource": workout.hrMaxSource.rawValue,
            "intervals": workout.intervals.map { interval in
                [
                    "name": interval.name,
                    "kind": interval.kind.rawValue,
                    "durationSec": interval.durationSec,
                    "lowLevel": interval.lowLevel,
                    "highLevel": interval.highLevel,
                ] as [String: Any]
            },
            "updatedAt": FieldValue.serverTimestamp(),
        ]
    }

    private static func key(_ lensUid: String, _ machine: LensMachine) -> String {
        "\(lensUid)/\(machine.rawValue)"
    }

    // MARK: Results, glasses → iPhone

    /// What a Lens finished since this account linked it. The rules show nothing from before, so
    /// a query without the date is refused.
    private static func results(of lens: DocumentReference, since linkedAt: Timestamp) -> Query {
        lens.collection("results").whereField("createdAt", isGreaterThanOrEqualTo: linkedAt)
    }

    private func listenForResults(lensUid: String, since linkedAt: Timestamp) {
        let results = Self.results(of: database.collection("lenses").document(lensUid), since: linkedAt)
        resultListeners[lensUid] = Task { [weak self] in
            // A refusal right after linking clears once the link reaches the server, so the
            // listener tries again a few times before giving up until the next start.
            for attempt in 1...5 {
                do {
                    for try await snapshot in results.snapshots {
                        guard !Task.isCancelled else { return }
                        for document in snapshot.documents {
                            self?.importResult(document, lensUid: lensUid)
                        }
                    }
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    if attempt < 5, UserStore.map(error) == .permissionDenied {
                        try? await Task.sleep(for: .seconds(2 * attempt))
                        continue
                    }
                    self?.listenerFailed = true
                    self?.log(error, "Results listener stopped")
                    return
                }
            }
        }
    }

    /// Copies a finished workout into the account, every field as the Lens wrote it, and
    /// removes it from the Lens. A Kesta workout finished in full also marks its planned session
    /// done, so the next one goes to the glasses.
    private func importResult(_ document: QueryDocumentSnapshot, lensUid: String) {
        guard let uid, !importing.contains(document.documentID) else { return }
        var data = document.data()
        importing.insert(document.documentID)
        let planned = plannedSession(for: data)
        data["origin"] = "lens"
        data["lensUid"] = lensUid
        data["importedAt"] = FieldValue.serverTimestamp()
        if let planned { data["plannedSessionId"] = planned.uuidString }

        let imported = database.collection("users").document(uid).collection("sessions").document(document.documentID)
        let batch = database.batch()
        batch.setData(data, forDocument: imported)
        batch.deleteDocument(document.reference)
        let epoch = epoch
        Task {
            defer { importing.remove(document.documentID) }
            do {
                try await batch.commit()
                logger.info("Imported a workout from the glasses")
            } catch {
                // Imported already (an earlier try reached the server): only the copy on the
                // glasses is left to remove. Anything else retries with the next snapshot.
                guard UserStore.map(error) == .permissionDenied,
                      (try? await imported.getDocument(source: .server).exists) == true
                else {
                    log(error, "Result import failed")
                    return
                }
                try? await document.reference.delete()
            }
            // The plan changes only once the workout is safely in the account. Every device works
            // it out from the same imported workout, so it isn't a change to send.
            guard let planned, epoch == self.epoch else { return }
            training.markDone([planned])
        }
    }

    /// The planned session a result finished: a Kesta workout done in full, matching what this
    /// iPhone sends to that machine. Demo workouts and workouts ended early never touch the plan.
    private func plannedSession(for data: [String: Any]) -> UUID? {
        guard let session = data["session"] as? [String: Any],
              session["workoutSource"] as? String == "kesta",
              session["completed"] as? Bool == true,
              let done = (session["intervalsCompleted"] as? NSNumber)?.intValue,
              let intervals = (session["intervalsPlanned"] as? NSNumber)?.intValue,
              intervals > 0, done == intervals,
              let machine = (session["machine"] as? String).flatMap(LensMachine.init(rawValue:)),
              let title = session["workout"] as? String,
              let finished = (data["createdAt"] as? Timestamp)?.dateValue(),
              case .success(let workout)? = Self.workouts(for: training.snapshot, on: finished)[machine],
              workout.title == title,
              let block = training.snapshot?.block,
              let planned = block.sessions.first(where: { $0.id == workout.plannedSessionID })
        else { return nil }
        // When that day's session on this machine was already done on the iPhone, the glasses
        // ran it too: the next session with the same name stays planned.
        let calendar = Calendar.current
        let doneHereThatDay = block.sessions.contains { other in
            other.status == .completed && LensMachine(mode: other.mode) == machine && calendar.isDate(other.date, inSameDayAs: finished)
        }
        if doneHereThatDay, !calendar.isDate(planned.date, inSameDayAs: finished) { return nil }
        return workout.plannedSessionID
    }

    /// The imported session that finished a planned session, if any.
    func session(finishing plannedID: UUID) -> GlassesSession? {
        sessions.first { $0.plannedSessionID == plannedID }
    }

    // MARK: Moving to another account

    /// Copies every glasses workout of the signed-in account to this iPhone, read from the
    /// server, before this iPhone joins another account. `start(uid:)` puts them in whichever
    /// account it starts with next, so they survive Kesta closing in between.
    func saveSessionsForNextAccount() async throws {
        guard let uid else { return }
        let documents = try await database.collection("users").document(uid).collection("sessions").getDocuments(source: .server).documents
        let decoder = Firestore.Decoder()
        let sessions = documents.compactMap { document -> SavedSession? in
            do {
                return try decoder.decode(SavedSession.self, from: document.data().merging(["id": document.documentID]) { $1 })
            } catch {
                log(error, "Couldn't read a glasses workout to move")
                return nil
            }
        }
        guard !sessions.isEmpty else { return }
        try FileManager.default.createDirectory(at: Self.savedSessionsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(sessions).write(to: Self.savedSessionsURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Puts saved glasses workouts in this account, each as it was finished, under the same ID.
    private func sendSavedSessions(to uid: String) {
        guard let data = try? Data(contentsOf: Self.savedSessionsURL) else { return }
        guard let saved = try? JSONDecoder().decode([SavedSession].self, from: data) else {
            return Self.eraseSavedSessions()
        }
        let collection = database.collection("users").document(uid).collection("sessions")
        let epoch = epoch
        Task {
            for session in saved {
                // One at a time: the account refuses one it already has, and that must not hold
                // back the others.
                let batch = database.batch()
                batch.setData(session.data, forDocument: collection.document(session.id))
                do {
                    try await batch.commit()
                } catch {
                    log(error, "A glasses workout wasn't moved")
                }
                guard epoch == self.epoch else { return }
            }
            Self.eraseSavedSessions()
        }
    }

    static func eraseSavedSessions() {
        guard FileManager.default.fileExists(atPath: savedSessionsURL.path(percentEncoded: false)) else { return }
        try? FileManager.default.removeItem(at: savedSessionsURL)
    }

    private static var savedSessionsURL: URL {
        URL.applicationSupportDirectory.appending(path: "Kesta/glasses-sessions.json")
    }

    private func log(_ error: any Error, _ message: StaticString) {
        let mapped = UserStore.map(error)
        logger.error("\(message): \(String(describing: mapped), privacy: .public)")
    }
}

/// A workout finished on the glasses, as imported into `users/{uid}/sessions`.
struct GlassesSession: Identifiable, Equatable, Sendable {
    /// Where a measured value came from on the glasses. Demo values stay demo.
    enum Source: String, Sendable {
        case demo
        case watch
        case camera
    }

    struct TreadmillReading: Equatable, Sendable {
        var source: Source
        var speedKmh: Double
        var paceSecPerKm: Int
        var distanceM: Int
        var timeSec: Int
    }

    let id: String
    let machine: LensMachine
    let workout: String
    /// The Lens's built-in demo workout rather than one from the plan.
    let isDemoWorkout: Bool
    let activeSeconds: Int
    let intervalsCompleted: Int
    let intervalsPlanned: Int
    let completed: Bool
    let heartRateSource: Source
    let finishedAt: Date
    let plannedSessionID: UUID?
    let treadmill: TreadmillReading?

    init(id: String, machine: LensMachine, workout: String, isDemoWorkout: Bool, activeSeconds: Int, intervalsCompleted: Int, intervalsPlanned: Int, completed: Bool, heartRateSource: Source, finishedAt: Date, plannedSessionID: UUID? = nil, treadmill: TreadmillReading? = nil) {
        self.id = id
        self.machine = machine
        self.workout = workout
        self.isDemoWorkout = isDemoWorkout
        self.activeSeconds = activeSeconds
        self.intervalsCompleted = intervalsCompleted
        self.intervalsPlanned = intervalsPlanned
        self.completed = completed
        self.heartRateSource = heartRateSource
        self.finishedAt = finishedAt
        self.plannedSessionID = plannedSessionID
        self.treadmill = treadmill
    }

    /// Reads an imported document; `nil` if it isn't one.
    init?(id: String, data: [String: Any]) {
        guard let session = data["session"] as? [String: Any],
              let machine = (session["machine"] as? String).flatMap(LensMachine.init(rawValue:)),
              let workout = session["workout"] as? String,
              let workoutSource = session["workoutSource"] as? String,
              let activeSeconds = (session["activeSeconds"] as? NSNumber)?.intValue,
              let intervalsCompleted = (session["intervalsCompleted"] as? NSNumber)?.intValue,
              let intervalsPlanned = (session["intervalsPlanned"] as? NSNumber)?.intValue,
              let completed = session["completed"] as? Bool,
              let heartRateSource = (session["heartRateSource"] as? String).flatMap(Source.init(rawValue:)),
              let finishedAt = (data["createdAt"] as? Timestamp)?.dateValue()
        else { return nil }
        var treadmill: TreadmillReading?
        if let reading = data["treadmill"] as? [String: Any],
           let source = (reading["source"] as? String).flatMap(Source.init(rawValue:)),
           let speed = (reading["speedKmh"] as? NSNumber)?.doubleValue,
           let pace = (reading["paceSecPerKm"] as? NSNumber)?.intValue,
           let distance = (reading["distanceM"] as? NSNumber)?.intValue,
           let time = (reading["timeSec"] as? NSNumber)?.intValue {
            treadmill = TreadmillReading(source: source, speedKmh: speed, paceSecPerKm: pace, distanceM: distance, timeSec: time)
        }
        self.init(
            id: id,
            machine: machine,
            workout: workout,
            isDemoWorkout: workoutSource == "demo",
            activeSeconds: activeSeconds,
            intervalsCompleted: intervalsCompleted,
            intervalsPlanned: intervalsPlanned,
            completed: completed,
            heartRateSource: heartRateSource,
            finishedAt: finishedAt,
            plannedSessionID: (data["plannedSessionId"] as? String).flatMap(UUID.init(uuidString:)),
            treadmill: treadmill
        )
    }
}

/// An imported glasses workout, whole, on its way from one account to another. The same fields as
/// `users/{uid}/sessions/{id}` (docs/ARCHITECTURE.md §6).
private struct SavedSession: Codable {
    struct Session: Codable {
        var machine: String
        var workout: String
        var workoutSource: String
        var activeSeconds: Int
        var intervalsCompleted: Int
        var intervalsPlanned: Int
        var completed: Bool
        var heartRateSource: String
    }

    struct Treadmill: Codable {
        var source: String
        var speedKmh: Double
        var paceSecPerKm: Int
        var distanceM: Int
        var timeSec: Int
    }

    var id: String
    var schemaVersion: Int
    var createdAt: Date
    var session: Session
    var treadmill: Treadmill?
    var lensUid: String
    var plannedSessionId: String?

    var data: [String: Any] {
        var data: [String: Any] = [
            "schemaVersion": schemaVersion,
            "createdAt": Timestamp(date: createdAt),
            "session": [
                "machine": session.machine,
                "workout": session.workout,
                "workoutSource": session.workoutSource,
                "activeSeconds": session.activeSeconds,
                "intervalsCompleted": session.intervalsCompleted,
                "intervalsPlanned": session.intervalsPlanned,
                "completed": session.completed,
                "heartRateSource": session.heartRateSource,
            ] as [String: Any],
            "origin": "lens",
            "lensUid": lensUid,
            "importedAt": FieldValue.serverTimestamp(),
        ]
        if let treadmill {
            data["treadmill"] = [
                "source": treadmill.source,
                "speedKmh": treadmill.speedKmh,
                "paceSecPerKm": treadmill.paceSecPerKm,
                "distanceM": treadmill.distanceM,
                "timeSec": treadmill.timeSec,
            ] as [String: Any]
        }
        if let plannedSessionId { data["plannedSessionId"] = plannedSessionId }
        return data
    }
}
