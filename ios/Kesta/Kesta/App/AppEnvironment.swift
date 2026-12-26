import CoachKit
import FirebaseAILogic
import Foundation
import Observation
import ProductKit
import TelemetryKit
import TrainingKit
import UserNotifications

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
    let purchases: PurchaseService
    let reminders: ReminderService
    let analytics: any AnalyticsSink
    let crashes = CrashReporter()
    /// The conversation with Kai. It lives as long as the app, so switching tabs never loses it.
    private(set) var conversation: CoachModel
    /// A session that was running when Kesta last closed, to pick up or save.
    var interruptedSession = SessionJournal.load()
    /// Set when onboarding ends with "Edit plan": the main app opens the Coach tab to carry on.
    var continuesInCoach = false
    /// Set when onboarding ends, to introduce Kesta Pro once over the new plan.
    var introducesPro = false

    @ObservationIgnored private var started = false
    /// The onboarding steps already counted, so going back doesn't count one twice.
    @ObservationIgnored var countedSteps: Set<AnalyticsEvent.OnboardingStep> = []
    /// Problems already reported since launch: a failure that repeats is still one problem.
    @ObservationIgnored private var reported: Set<AnalyticsEvent.Problem> = []
    /// iOS keeps only a weak reference to it.
    @ObservationIgnored private let reminderTaps: ReminderTaps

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
        let keys = AppKeys.load()
        let sharesUsage = Self.sharesUsage(preferences)
        let analytics: any AnalyticsSink = keys.postHog.map { PostHogAnalytics(projectToken: $0, host: keys.postHogHost, sharing: sharesUsage) } ?? NoAnalytics()
        self.analytics = analytics
        purchases = PurchaseService(apiKey: keys.revenueCat, analytics: analytics, sharesUsage: sharesUsage)
        reminderTaps = ReminderTaps(analytics: analytics)
        let reminders = ReminderService(preferences: preferences)
        self.reminders = reminders
        let training = TrainingStore()
        let planSync = PlanSync(training: training)
        let lens = LensSync(training: training, connectivity: connectivity)
        training.onChange = { [planSync, lens, reminders] snapshot, origin in
            // A change that came from the account isn't sent back to it.
            if origin == .local { planSync.push(snapshot) }
            lens.planChanged(snapshot)
            if let snapshot { reminders.reschedule(for: snapshot.block.sessions) } else { reminders.removeAll() }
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
        let coach = FirebaseCoach(
            ai: ai,
            environment: CoachEnvironment(
                configuration: { await Self.coachConfiguration(remoteConfig: remoteConfig, developerSettings: developerSettings, preferences: preferences) },
                isForeground: { await activity.isForeground },
                isOnline: { await connectivity.isOnline }
            )
        )
        self.coach = coach
        conversation = CoachModel(coach: coach, store: training)
        crashes.setSharing(sharesUsage)
        training.track = { [analytics] in analytics.track($0) }
        connect(conversation)
        // Set before launch ends, or iOS drops the tap that opened Kesta.
        UNUserNotificationCenter.current().delegate = reminderTaps
        purchases.onChange = { [weak self] in self?.describeContext() }
        purchases.onClaimFailed = { [weak self] in self?.report(.purchaseNotMoved, code: $0) }
        planSync.onRefused = { [weak self] in self?.report(.sync, code: $0) }
        describeContext()
    }

    // MARK: - Kesta Pro

    /// What's open to this athlete right now.
    var access: AccessPolicy {
        AccessPolicy(
            status: purchases.status,
            isPaywallEnabled: remoteConfig.values.paywallEnabled,
            freeSessions: remoteConfig.values.freeSessions,
            finishedSessions: training.snapshot?.sessions.count ?? 0
        )
    }

    /// Starts Kai's conversation again from nothing, once its thread has been deleted.
    func renewConversation() {
        conversation = CoachModel(coach: coach, store: training)
        connect(conversation)
    }

    private func connect(_ conversation: CoachModel) {
        conversation.allowsMessages = { [weak self] in self?.access.allows(.coach) ?? true }
        conversation.track = { [analytics] in analytics.track($0) }
    }

    /// The athlete's answer to whether coaching may use a cloud model.
    func answerCloudCoaching(_ allowed: Bool, from place: AnalyticsEvent.Place) {
        preferences.cloudCoaching = allowed
        describeContext()
        analytics.track(.cloudCoachingAnswered(allowed: allowed, place: place))
    }

    // MARK: - Usage sharing

    /// Whether usage and crash reports are shared: the athlete's choice, or what their region
    /// allows before they've made one.
    var sharesUsage: Bool { Self.sharesUsage(preferences) }

    private static func sharesUsage(_ preferences: Preferences) -> Bool {
        AnalyticsConsent.sharing(choice: preferences.sharesUsage, region: Locale.current.region?.identifier)
    }

    func shareUsage(_ on: Bool) {
        preferences.sharesUsage = on
        analytics.setSharing(on)
        crashes.setSharing(on)
        purchases.setSharing(on)
        if on, let uid = account.uid { analytics.identify(uid) }
        describeContext()
    }

    // MARK: - Measuring

    /// Refreshes what every event and crash report carries. Call after anything in it changes.
    func describeContext() {
        let access: AnalyticsContext.Access = switch purchases.status {
        case .unknown: .unknown
        case .free: .free
        case .pro: purchases.membership?.isTrial == true ? .trial : .pro
        }
        let context = AnalyticsContext(
            access: access,
            cloudCoaching: preferences.cloudCoaching.map { $0 ? .allowed : .declined } ?? .notAsked,
            region: Locale.current.region?.identifier,
            remindersOn: preferences.remindsOnTrainingDays,
            isUpdate: EarlierVersion().isUpdate
        )
        analytics.describe(context)
        crashes.describe(context)
    }

    /// Counts a failure once a launch, and sends it with the crash reports.
    func report(_ problem: AnalyticsEvent.Problem, code: Int = 0) {
        guard reported.insert(problem).inserted else { return }
        analytics.track(.problemHit(problem))
        crashes.record(problem, code: code)
    }

    /// The account and everything measured with it are gone; the next onboarding counts afresh.
    func forgetMeasuring() {
        countedSteps = []
        reported = []
        purchases.setSharing(sharesUsage)
        describeContext()
    }

    // MARK: - Identity

    /// The account is known, or changed: purchases, analytics and crash reports follow it. Never
    /// waits on the network for longer than the caller can.
    func identityChanged(to uid: String) async {
        analytics.identify(uid)
        // A new person starts without it.
        describeContext()
        crashes.identify(uid)
        await purchases.follow(accountID: uid)
        await updateTrialReminder()
    }

    /// The account is about to go. What follows belongs to someone new.
    func identityWillReset() {
        analytics.track(.dataDeleted)
        analytics.reset()
        crashes.identify(nil)
        reminders.removeAll()
    }

    /// Keeps the reminder before a trial ends in step with the subscription: gone once it's
    /// cancelled or paid.
    private func updateTrialReminder() async {
        let membership = purchases.membership
        await reminders.remindBeforeTrialEnds(membership?.isTrial == true && membership?.willRenew == true ? membership?.until : nil)
    }

    /// Runs the launch sequence once per process: App Check, Remote Config and the account in
    /// parallel, then the account document.
    func start() async {
        guard !started else { return }
        started = true
        connectivity.start()
        account.onLost = { [weak self] in
            Task { await self?.replaceLostAccount() }
        }
        // Taken now: picking the session up clears it, while the checks below are still waiting.
        let hadInterruptedSession = interruptedSession != nil
        EarlierVersion().stopPushes()
        await reminders.removeUnknown()
        await SessionActivityController.endLeftovers()
        await health.refreshAccess()
        // A workout left running belongs to the interrupted session, if there is one.
        if !hadInterruptedSession { await health.endAbandonedWorkout() }
        if let snapshot = training.snapshot { reminders.reschedule(for: snapshot.block.sessions) }

        async let appCheckVerified: Void = appCheck.verify()
        async let configFetched: Void = remoteConfig.fetchAndActivate()
        if let uid = await account.signInIfNeeded() {
            async let identified: Void = identityChanged(to: uid)
            await store.ensureAccountDocument(uid: uid)
            if case .ready = store.state {
                await planSync.start(uid: uid)
                lens.start(uid: uid)
            }
            await identified
        } else if case .failed(let error) = account.state, error != .offline {
            report(.signIn, code: error.code)
        }
        _ = await (appCheckVerified, configFetched)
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
        training.followTimeZone()
        guard started else { return }
        await recoverAfterReconnect()
        lens.refresh()
        // Reminders look two weeks ahead, so opening Kesta moves them on.
        if let snapshot = training.snapshot { reminders.reschedule(for: snapshot.block.sessions) }
    }

    private func recoverAfterReconnect() async {
        // An account being deleted or joined with another starts syncing by itself.
        guard !account.isChanging else { return }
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
            await identityChanged(to: uid)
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
