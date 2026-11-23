import CoachKit
import Foundation
import Observation

/// A snapshot of every backend and device dependency the app needs.
struct SystemStatus: Equatable {
    var account: AccountService.State
    var store: UserStore.State
    var remoteConfig: RemoteConfigService.State
    var cloudModel: String
    var appCheck: AppCheckStatus.State
    var onDevice: RoutingConditions.OnDeviceStatus
    /// `nil` until the first network path update.
    var isOnline: Bool?
}

/// One labelled row in the system check.
struct StatusRow: Identifiable, Equatable {
    enum Value: Equatable {
        case copy(LocalizedStringResource)
        /// Data shown as-is, such as a model name. Not translated.
        case verbatim(String)
    }

    let id: String
    let title: LocalizedStringResource
    let value: Value
    /// `nil` for rows that show configuration rather than a check.
    let tone: StatusTone?
}

/// Settings → Developer → System check: confirms Firebase, App Check and both AI paths work,
/// and lets a developer force a path for demos.
@MainActor
@Observable
final class SystemCheckModel {
    enum CoachRun {
        case idle
        case running
        case finished(CoachResult<CoachGreeting>, plan: [RouteKind], run: Int)
    }

    private(set) var coachRun: CoachRun = .idle
    private var runCount = 0
    let developerSettings: DeveloperSettings
    private let coach: any Coach
    private let configuration: @MainActor () -> CoachConfiguration
    private let status: @MainActor () -> SystemStatus

    init(
        coach: any Coach,
        developerSettings: DeveloperSettings,
        configuration: @escaping @MainActor () -> CoachConfiguration,
        status: @escaping @MainActor () -> SystemStatus
    ) {
        self.coach = coach
        self.developerSettings = developerSettings
        self.configuration = configuration
        self.status = status
    }

    convenience init(environment: AppEnvironment) {
        self.init(
            coach: environment.coach,
            developerSettings: environment.developerSettings,
            configuration: { environment.coachConfiguration() }
        ) {
            SystemStatus(
                account: environment.account.state,
                store: environment.store.state,
                remoteConfig: environment.remoteConfig.state,
                cloudModel: environment.remoteConfig.values.fastCloudModel,
                appCheck: environment.appCheck.state,
                onDevice: FirebaseCoach.onDeviceStatus,
                isOnline: environment.connectivity.status
            )
        }
    }

    private func networkSummary(_ isOnline: Bool?) -> LocalizedStringResource {
        switch isOnline {
        case nil: "Checking"
        case true?: "Online"
        case false?: "Offline"
        }
    }

    private func networkTone(_ isOnline: Bool?) -> StatusTone {
        switch isOnline {
        case nil: .inProgress
        case true?: .positive
        case false?: .caution
        }
    }

    /// Loads the on-device model while the screen is open, so the check answers quickly.
    func prewarmCoach() async {
        guard developerSettings.routingOverride != .forceCloud else { return }
        await coach.prewarm()
    }

    var isRunning: Bool {
        if case .running = coachRun { true } else { false }
    }

    /// Sends one greeting request through the router. With "Cloud" selected, this is a real
    /// Gemini request.
    func runCoachCheck() async {
        guard !isRunning else { return }
        let plan = plannedRoutes
        coachRun = .running
        let result = await coach.connectionCheck()
        runCount += 1
        coachRun = .finished(result, plan: plan, run: runCount)
    }

    /// The routes the check will try, in order, under the current route setting.
    var plannedRoutes: [RouteKind] {
        configuration().mode(for: .connectionCheck).routeOrder
    }

    /// The chain to draw: the plan before a run, the outcome after one.
    var routeNodes: [RouteNode] {
        switch coachRun {
        case .idle, .running: RouteNode.plan(plannedRoutes)
        case .finished(let result, let plan, _): RouteNode.outcome(of: result, plan: plan)
        }
    }

    /// Identifies the latest finished run, to drive its haptic and transition once.
    var finishedRun: Int? {
        if case .finished(_, _, let run) = coachRun { run } else { nil }
    }

    /// How many checks pass, for the screen's subtitle.
    var readiness: (ready: Int, total: Int) {
        let tones = (backendRows + deviceRows).compactMap(\.tone)
        return (tones.filter { $0 == .positive }.count, tones.count)
    }

    var backendRows: [StatusRow] {
        let status = status()
        return [
            StatusRow(id: "account", title: "Account", value: .copy(status.account.summary), tone: status.account.tone),
            StatusRow(id: "store", title: "Firestore", value: .copy(status.store.summary), tone: status.store.tone),
            StatusRow(id: "appCheck", title: "App Check", value: .copy(status.appCheck.summary), tone: status.appCheck.tone),
            StatusRow(id: "remoteConfig", title: "Remote Config", value: .copy(status.remoteConfig.summary), tone: status.remoteConfig.tone),
        ]
    }

    var deviceRows: [StatusRow] {
        let status = status()
        return [
            StatusRow(id: "onDevice", title: "On-device model", value: .copy(status.onDevice.summary), tone: status.onDevice.tone),
            StatusRow(id: "network", title: "Network", value: .copy(networkSummary(status.isOnline)), tone: networkTone(status.isOnline)),
            StatusRow(id: "cloudModel", title: "Cloud model", value: .verbatim(status.cloudModel), tone: nil),
        ]
    }
}
