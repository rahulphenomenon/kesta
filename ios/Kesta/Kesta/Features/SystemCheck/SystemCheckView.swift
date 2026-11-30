import CoachKit
import SwiftUI

struct SystemCheckView: View {
    let model: SystemCheckModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        List {
            Section {
                CoachPanel(model: model)
                    .listRowBackground(KestaColor.surface)
            } header: {
                // At accessibility sizes the readiness count moves out of the navigation bar,
                // whose subtitle doesn't cap with the title.
                if dynamicTypeSize.isAccessibilitySize {
                    SectionLabel(subtitle)
                }
            }

            Section {
                // Segmented controls don't grow with accessibility text sizes, so large sizes get
                // a list of choices instead of truncated segments.
                if dynamicTypeSize.isAccessibilitySize {
                    routePicker.pickerStyle(.inline).labelsHidden()
                } else {
                    routePicker.pickerStyle(.segmented)
                }
            } header: {
                SectionLabel("Route")
            } footer: {
                SectionLabel(routeFooter)
            }

            Section {
                ForEach(model.backendRows) { StatusRowView(row: $0) }
            } header: {
                SectionLabel("Firebase")
            }

            Section {
                ForEach(model.deviceRows) { StatusRowView(row: $0) }
            } header: {
                SectionLabel("This iPhone")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(KestaColor.ground)
        .navigationTitle("System check")
        .navigationSubtitle(dynamicTypeSize.isAccessibilitySize ? Text(verbatim: "") : Text(subtitle))
        .safeAreaBar(edge: .bottom) {
            RunCheckButton(model: model)
                .padding(.horizontal, Spacing.large)
                .padding(.bottom, Spacing.small)
                // Bar chrome caps its text size like system bars do, so the action never covers
                // the content; the content above still scales to AX5.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: model.finishedRun)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: model.isRunning)
        .sensoryFeedback(.success, trigger: model.finishedRun)
        .task { await model.prewarmCoach() }
    }

    private var routePicker: some View {
        Picker("Route", selection: Bindable(model.developerSettings).routingOverride) {
            Text("Automatic").tag(RoutingOverride.automatic)
            Text("On device").tag(RoutingOverride.forceOnDevice)
            Text("Cloud").tag(RoutingOverride.forceCloud)
        }
        .disabled(model.isRunning)
        .listRowBackground(KestaColor.surface)
    }

    private var routeFooter: LocalizedStringResource {
        switch model.developerSettings.routingOverride {
        case .automatic: "Each request goes to the model that suits it, and falls back if that model can't answer."
        case .forceOnDevice: "Every request runs on this iPhone. Nothing is sent to the cloud."
        case .forceCloud: "Every request goes to Gemini through Firebase AI Logic, which uses cloud quota."
        }
    }

    private var subtitle: LocalizedStringResource {
        let readiness = model.readiness
        if readiness.ready == readiness.total {
            return "All \(readiness.total) checks ready"
        }
        return "\(readiness.ready) of \(readiness.total) checks ready"
    }
}

// MARK: - Coach panel

/// The coach's line, or the state of asking for one, above the route it took. The line is
/// written in coach blue; where it came from is shown once, in the route chain.
private struct CoachPanel: View {
    let model: SystemCheckModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            // The text block reserves the height of a two-line coach answer plus its summary, so
            // the panel, and the list below it, don't move between idle, running and finished.
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text(verbatim: "\n").font(.title2.weight(.semibold))
                    Text(verbatim: " ").font(.subheadline)
                }
                .hidden()
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: Spacing.small) {
                    headline
                    status
                }
            }

            RouteChain(nodes: model.routeNodes)

            if case .finished(let result, _, _) = model.coachRun {
                let reasons = result.attempts.filter { $0.outcome != .succeeded }
                if !reasons.isEmpty {
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        ForEach(Array(reasons.enumerated()), id: \.offset) { _, attempt in
                            Text(attempt.traceLine)
                                .font(.footnote)
                                .foregroundStyle(KestaColor.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.small)
    }

    /// The coach's line once there is one. Before that, a quiet placeholder in the same place.
    @ViewBuilder
    private var headline: some View {
        switch model.coachRun {
        case .idle:
            Text("No check run yet")
                .font(.title2)
                .foregroundStyle(KestaColor.inkMuted)
        case .running:
            HStack(spacing: Spacing.small) {
                Text("Asking the coach")
                    .font(.title2)
                    .foregroundStyle(KestaColor.inkMuted)
                ProgressView()
            }
            .accessibilityElement(children: .combine)
        case .finished(let result, _, _):
            Text(result.value.line)
                .font(.title2.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .transition(.opacity.combined(with: .offset(y: Spacing.small)))
        }
    }

    /// What will happen, or what did: which model answered and how long it took.
    private var status: some View {
        Group {
            switch model.coachRun {
            case .idle, .running:
                Text("Sends one short request through the hybrid router, in this order:")
            case .finished(let result, _, _):
                Text(result.answerSummary)
            }
        }
        .font(.subheadline)
        .foregroundStyle(KestaColor.inkMuted)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A section header or footer in faded ink, which keeps 4.5:1 on the board ground.
private struct SectionLabel: View {
    let text: LocalizedStringResource

    init(_ text: LocalizedStringResource) {
        self.text = text
    }

    var body: some View {
        Text(text).foregroundStyle(KestaColor.inkMuted)
    }
}

// MARK: - Primary action

/// The screen's one primary action, on glass in the bottom bar.
private struct RunCheckButton: View {
    let model: SystemCheckModel

    var body: some View {
        Button {
            Task {
                await model.runCoachCheck()
                announceResult()
            }
        } label: {
            HStack(spacing: Spacing.small) {
                if model.isRunning {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
                Text(title)
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
        }
        // The app's primary style: dark label on the accent, which white on the accent can't match for contrast.
        .buttonStyle(.primary)
        // Stays tinted while checking; the model ignores taps until the run finishes.
        .accessibilityValue(model.isRunning ? Text("In progress") : Text(verbatim: ""))
    }

    private var title: LocalizedStringResource {
        switch model.coachRun {
        case .idle: "Run coach check"
        case .running: "Checking"
        case .finished: "Run again"
        }
    }

    /// Tells VoiceOver users the result, since it appears away from the button they pressed.
    private func announceResult() {
        guard case .finished(let result, _, _) = model.coachRun else { return }
        let source = String(localized: SourceBadge.spokenDescription(of: result.source))
        AccessibilityNotification.Announcement("\(result.value.line) \(source)").post()
    }
}

// MARK: - Status rows

private struct StatusRowView: View {
    let row: StatusRow

    var body: some View {
        LabeledContent {
            HStack(spacing: Spacing.small) {
                Group {
                    switch row.value {
                    case .copy(let copy): Text(copy)
                    case .verbatim(let text): Text(verbatim: text)
                    }
                }
                .foregroundStyle(KestaColor.inkMuted)
                .multilineTextAlignment(.trailing)
                // Every row keeps the glyph column, so values end on the same line.
                Image(systemName: row.tone?.symbol ?? StatusTone.positive.symbol)
                    .foregroundStyle(row.tone?.color ?? .clear)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
            }
        } label: {
            Text(row.title)
                .foregroundStyle(KestaColor.ink)
        }
        .listRowBackground(KestaColor.surface)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Previews

extension SystemStatus {
    static let healthy = SystemStatus(
        account: .signedIn(uid: "preview", isAnonymous: true),
        store: .ready(pendingSync: false),
        remoteConfig: .active(fetchedAt: .now),
        cloudModel: "gemini-3.5-flash-lite",
        appCheck: .verified(expires: .now.addingTimeInterval(3600)),
        onDevice: .available,
        isOnline: true
    )

    static let offlineNoAppleIntelligence = SystemStatus(
        account: .failed(.offline),
        store: .failed(.unavailable),
        remoteConfig: .fetchFailed,
        cloudModel: "gemini-3.5-flash-lite",
        appCheck: .failed,
        onDevice: .unavailable(.appleIntelligenceNotEnabled),
        isOnline: false
    )
}

@MainActor
private func previewModel(source: CoachSource, status: SystemStatus, run: Bool, latency: Duration = .zero) -> SystemCheckModel {
    let settings = DeveloperSettings(defaults: UserDefaults(suiteName: "preview") ?? .standard)
    let configuration = CoachConfiguration(cloudModel: "gemini-4-hydrogen", fastCloudModel: "gemini-3.5-flash-lite", routingOverride: .automatic)
    let model = SystemCheckModel(
        coach: FakeCoach(source: source, latency: latency),
        developerSettings: settings,
        configuration: { configuration }
    ) { status }
    if run { Task { await model.runCoachCheck() } }
    return model
}

#Preview("Not run") {
    NavigationStack { SystemCheckView(model: previewModel(source: .onDevice, status: .healthy, run: false)) }
}

#Preview("Running") {
    NavigationStack { SystemCheckView(model: previewModel(source: .onDevice, status: .healthy, run: true, latency: .seconds(600))) }
}

#Preview("On device") {
    NavigationStack { SystemCheckView(model: previewModel(source: .onDevice, status: .healthy, run: true)) }
}

#Preview("Cloud fallback") {
    NavigationStack { SystemCheckView(model: previewModel(source: .cloud(model: "gemini-3.5-flash-lite"), status: .healthy, run: true)) }
}

#Preview("Offline, rules, dark") {
    NavigationStack { SystemCheckView(model: previewModel(source: .rules, status: .offlineNoAppleIntelligence, run: true)) }
        .preferredColorScheme(.dark)
}

#Preview("AX5") {
    NavigationStack { SystemCheckView(model: previewModel(source: .onDevice, status: .healthy, run: true)) }
        .environment(\.dynamicTypeSize, .accessibility5)
}
