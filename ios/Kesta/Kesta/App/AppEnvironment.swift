import CoachKit
import FirebaseAILogic
import Foundation
import Observation
import os

/// The app's single dependency container, passed into SwiftUI with `.environment`.
/// Created once, after Firebase is configured. No singletons elsewhere.
@MainActor
@Observable
final class AppEnvironment {
    let account: AccountService
    let store: UserStore
    let remoteConfig: RemoteConfigService
    let appCheck: AppCheckStatus
    let connectivity: ConnectivityMonitor
    let developerSettings: DeveloperSettings
    let activity: AppActivity
    let training: TrainingStore
    let planSync: PlanSync
    let lens: LensSync
    let health = HealthService()
    /// Speech to text for talking to the coach, on this iPhone. One microphone, so one instance.
    let speech = SpeechInput()
    let preferences: Preferences
    let coach: any Coach
    /// A session that was running when Kesta last closed, to pick up or save.
    var interruptedSession = SessionJournal.load()
    /// Set when onboarding ends with "Edit plan": the main app opens the Coach tab to carry on.
    var continuesInCoach = false

    @ObservationIgnored private var started = false

    /// Throws away the interrupted session and the workout it was recording.
    func discardInterruptedSession() {
        SessionJournal.clear()
        interruptedSession = nil
        Task { await health.endAbandonedWorkout() }
    }

    init() {
        let remoteConfig = RemoteConfigService()
        let connectivity = ConnectivityMonitor()
        let developerSettings = DeveloperSettings()
        let preferences = Preferences()
        self.preferences = preferences
        let activity = AppActivity()
        self.activity = activity
        let training = TrainingStore()
        let planSync = PlanSync(training: training)
        let lens = LensSync(training: training, connectivity: connectivity)
        training.onChange = { [planSync, lens] snapshot, origin in
            // A change that came from the account isn't sent back to it.
            if origin == .local { planSync.push(snapshot) }
            lens.planChanged(snapshot)
        }
        self.training = training
        self.planSync = planSync
        self.lens = lens
        self.account = AccountService()
        self.store = UserStore()
        self.remoteConfig = remoteConfig
        self.appCheck = AppCheckStatus()
        self.connectivity = connectivity
        self.developerSettings = developerSettings

        // Limited-use App Check tokens prepare AI Logic calls for replay protection.
        let ai = FirebaseAI.firebaseAI(backend: .googleAI(), useLimitedUseAppCheckTokens: true)
        self.coach = FirebaseCoach(
            ai: ai,
            environment: CoachEnvironment(
                configuration: { await Self.coachConfiguration(remoteConfig: remoteConfig, developerSettings: developerSettings, preferences: preferences) },
                isForeground: { await activity.isForeground },
                isOnline: { await connectivity.isOnline }
            )
        )
    }

    /// Runs the launch sequence once per process: App Check, Remote Config and the account in
    /// parallel, then the account document.
    func start() async {
        guard !started else { return }
        started = true
        connectivity.start()
        await health.refreshAccess()
        // A workout left running belongs to the interrupted session, if there is one.
        if interruptedSession == nil { await health.endAbandonedWorkout() }
        await SessionActivityController.endLeftovers()

        async let appCheckVerified: Void = appCheck.verify()
        async let configFetched: Void = remoteConfig.fetchAndActivate()
        if let uid = await account.signInIfNeeded() {
            await store.ensureAccountDocument(uid: uid)
            if case .ready = store.state {
                await planSync.start(uid: uid)
                lens.start(uid: uid)
            }
        }
        _ = await (appCheckVerified, configFetched)
    }

    enum DeletionError: Error, Equatable {
        /// Deleting needs the server, to be sure nothing is left there.
        case offline
        /// Part of the account may be left; trying again finishes the job.
        case incomplete
    }

    /// Deletes everything Kesta holds about the athlete: the account's documents, the linked
    /// glasses, the account itself, and this iPhone's copy. Workouts saved to Apple Health stay
    /// there, where the athlete manages them. Then a fresh, empty account starts, so the app
    /// opens on onboarding.
    func deleteEverything() async throws(DeletionError) {
        guard connectivity.isOnline else { throw .offline }
        if let uid = account.uid {
            // Nothing more is sent while the account is emptied.
            planSync.signOut()
            lens.signOut()
            do {
                try await AccountDeletion.deleteData(uid: uid)
            } catch {
                Logger(subsystem: "app.kesta", category: "Account").error("Deleting the account's data failed: \(String(describing: UserStore.map(error)), privacy: .public)")
                // What's left syncs again, so a second try starts from a whole account.
                await recoverAfterReconnect()
                throw UserStore.map(error) == .unavailable ? .offline : .incomplete
            }
            store.signOut()
            await account.deleteAccount()
        }
        training.eraseAll()
        SessionJournal.clear()
        interruptedSession = nil
        try? FileManager.default.removeItem(at: CueVoice.defaultDirectory)
        if let uid = await account.signInIfNeeded() {
            await store.ensureAccountDocument(uid: uid)
            if case .ready = store.state {
                await planSync.start(uid: uid)
                lens.start(uid: uid)
            }
        }
    }

    /// Retries whatever failed for lack of network each time the device comes back online.
    /// Runs for as long as the calling task (the root view's `.task`) lives.
    func monitorConnectivity() async {
        for await isOnline in Observations({ self.connectivity.isOnline }) where isOnline {
            await recoverAfterReconnect()
        }
    }

    /// Back in the foreground: read a plan file that was locked, and retry whatever stopped
    /// for a reason other than the network (a refused listener, say).
    func resume() async {
        if training.isUnreadable { training.reload() }
        guard started else { return }
        await recoverAfterReconnect()
        lens.refresh()
    }

    private func recoverAfterReconnect() async {
        if case .failed = account.state {
            await account.signInIfNeeded()
        }
        if let uid = account.uid {
            switch store.state {
            case .idle, .failed: await store.ensureAccountDocument(uid: uid)
            case .syncing, .ready: break
            }
            switch planSync.state {
            case .idle, .failed:
                if case .ready = store.state { await planSync.start(uid: uid) }
            case .syncing, .synced, .conflict: break
            }
            if case .ready = store.state { lens.start(uid: uid) }
        }
        if appCheck.state == .failed {
            await appCheck.verify()
        }
        if remoteConfig.state == .fetchFailed {
            await remoteConfig.fetchAndActivate()
        }
    }

    /// A fresh cue voice for one session, keyed to the configured model and voice.
    func cueVoice() -> CueVoice {
        let configuration = coachConfiguration()
        return CueVoice(coach: coach, voiceKey: "\(configuration.speechModel)/\(configuration.speechVoice)")
    }

    /// The coach's routing configuration right now: Remote Config values plus the developer route.
    func coachConfiguration() -> CoachConfiguration {
        Self.coachConfiguration(remoteConfig: remoteConfig, developerSettings: developerSettings, preferences: preferences)
    }

    /// Nothing reaches the cloud unless the athlete allowed it: without that, every task runs
    /// on device (or falls back to the rules' own words) and the iPhone's voice speaks.
    private static func coachConfiguration(remoteConfig: RemoteConfigService, developerSettings: DeveloperSettings, preferences: Preferences) -> CoachConfiguration {
        let values = remoteConfig.values
        let cloudAllowed = preferences.cloudCoaching == true
        return CoachConfiguration(
            cloudModel: values.cloudModel,
            fastCloudModel: values.fastCloudModel,
            routing: values.routing,
            routingOverride: cloudAllowed ? developerSettings.routingOverride : .forceOnDevice,
            adaptBudget: values.adaptBudget,
            speechModel: cloudAllowed ? values.speechModel : "",
            speechVoice: values.speechVoice.isEmpty ? "Kore" : values.speechVoice
        )
    }
}
