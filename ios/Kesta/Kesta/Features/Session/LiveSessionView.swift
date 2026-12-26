import CoachKit
import ProductKit
import SessionKit
import SwiftUI
import TrainingKit

/// A session from start to debrief, presented full screen.
///
/// The screens behind it re-evaluate this view while a session runs, so its initializer only
/// holds on to what it's given; the model, with its speech and haptics, is made once.
struct SessionFlowView: View {
    private let launch: SessionLaunch
    private let store: TrainingStore
    private let coach: any Coach
    private let makeModel: () -> LiveSessionModel
    @State private var model: LiveSessionModel?

    init(launch: SessionLaunch, profile: AthleteProfile, store: TrainingStore, coach: any Coach, health: HealthService, voice: @escaping () -> CueVoice?, preferences: Preferences, developer: DeveloperSettings) {
        self.launch = launch
        self.store = store
        self.coach = coach
        makeModel = {
            #if DEBUG
            let speed = developer.sessionSpeed
            #else
            let speed = 1.0
            #endif
            return LiveSessionModel(
                session: launch.session,
                profile: profile,
                coach: coach,
                health: health,
                voice: voice(),
                audio: preferences.audio,
                heartAlerts: preferences.heartRateAlerts,
                context: store.scriptContext(for: launch.session),
                simulatedHeartRate: developer.simulatedHeartRate,
                speed: speed,
                heartRunsHigh: developer.demoHeartRunsHigh
            )
        }
    }

    var body: some View {
        if let model {
            SessionFlow(launch: launch, store: store, coach: coach, model: model)
        } else {
            KestaColor.ground.ignoresSafeArea()
                .onAppear { model = makeModel() }
        }
    }
}

private struct SessionFlow: View {
    let launch: SessionLaunch
    let store: TrainingStore
    let coach: any Coach
    let model: LiveSessionModel
    @State private var record: SessionRecord?
    /// Waiting for a session picked up from its journal to be restored.
    @State private var restoring: Bool
    /// The start of this session has been counted.
    @State private var counted = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment

    init(launch: SessionLaunch, store: TrainingStore, coach: any Coach, model: LiveSessionModel) {
        self.launch = launch
        self.store = store
        self.coach = coach
        self.model = model
        _restoring = State(initialValue: launch.journal != nil)
    }

    var body: some View {
        Group {
            if let record {
                DebriefView(
                    record: record,
                    store: store,
                    coach: coach,
                    route: model.route?.route.map(\.coordinate) ?? [],
                    healthWorkout: model.healthWorkout,
                    onKeep: {
                        model.keepRoute(for: record)
                        model.saveWorkout(for: record)
                        model.clearJournal()
                        environment.analytics.track(.finished(record, planned: launch.session, number: number))
                    },
                    onSaveLater: {
                        // The journal stays, so Today offers the session again.
                        model.keepRoute(for: record)
                        model.saveWorkout(for: record)
                        environment.interruptedSession = SessionJournal.load()
                        environment.report(.sessionNotSaved)
                    },
                    onDiscard: {
                        model.discardWorkout()
                        model.clearJournal()
                        environment.analytics.track(.sessionDiscarded)
                    },
                    onDone: { dismiss() }
                )
                    .transition(.opacity)
            } else if restoring {
                KestaColor.ground.ignoresSafeArea()
            } else {
                LiveSessionView(model: model, onClose: { dismiss() })
                    .transition(.opacity)
            }
        }
        .task {
            guard let journal = launch.journal, restoring else { return }
            environment.interruptedSession = nil
            await model.restore(journal, resume: launch.resume)
            restoring = false
        }
        // The session is its own mode: dark, high contrast, through to the debrief.
        .preferredColorScheme(.dark)
        .animation(reduceMotion ? nil : .kestaFade, value: record == nil)
        .onChange(of: model.phase, initial: true) { _, phase in
            if phase == .finished { record = model.makeRecord() }
            measure(phase)
        }
        .onChange(of: model.healthWorkout) { _, workout in
            if workout == .failed { environment.report(.healthRecording) }
        }
        .interactiveDismissDisabled()
        .persistentSystemOverlays(.hidden)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model.close()
        }
    }

    /// Which of the athlete's sessions this is, from 1. The debrief may already have added it.
    private var number: Int {
        (store.snapshot?.sessions.filter { $0.id != record?.id }.count ?? 0) + 1
    }

    /// Counts a session once, when it really starts, or when a stopped one is picked up.
    private func measure(_ phase: LiveSessionModel.Phase) {
        switch phase {
        case .running where !counted:
            counted = true
            environment.crashes.leaveMark("Session running")
            model.track = { [analytics = environment.analytics] in analytics.track($0) }
            environment.analytics.track(launch.journal == nil ? .started(launch.session, number: number) : .sessionResumed)
        case .finished:
            environment.crashes.leaveMark("Session finished")
        default:
            break
        }
    }
}

private extension AnalyticsEvent {
    static func started(_ session: PlannedSession, number: Int) -> Self {
        .sessionStarted(SessionKind(session), archetype: session.archetype.rawValue, mode: session.mode.rawValue, plannedMinutes: session.displayMinutes, number: number)
    }

    static func finished(_ record: SessionRecord, planned session: PlannedSession, number: Int) -> Self {
        .sessionFinished(FinishedSession(
            kind: SessionKind(session),
            archetype: record.archetype.rawValue,
            mode: record.mode.rawValue,
            plannedMinutes: session.displayMinutes,
            minutes: Int(record.endedAt.timeIntervalSince(record.startedAt) / 60),
            number: number,
            endedEarly: record.endedEarly,
            adapted: !record.adaptations.isEmpty,
            hadSensor: record.heartRateProvenance.map { $0 != .demo } ?? false
        ))
    }
}

private extension AnalyticsEvent.SessionKind {
    init(_ session: PlannedSession) {
        self = session.customName != nil ? .built : session.benchmark != nil ? .fitnessTest : .planned
    }
}

/// The live screen: readable at arm's length, with big controls.
struct LiveSessionView: View {
    let model: LiveSessionModel
    let onClose: () -> Void
    @State private var confirmingEnd = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment
    /// The coach sheet's height follows its content.
    @State private var coachHeight: CGFloat = 420
    /// Just after the coach panel closes, the tiles ignore taps for a moment, so a tap meant
    /// for the panel can't land on Pause as it slides away.
    @State private var tilesResting = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch model.phase {
                case .ready:
                    ReadyView(model: model)
                        .transition(.opacity)
                case .countdown(let count):
                    CountInView(count: count, model: model)
                        .transition(.opacity)
                case .running, .finished:
                    Group {
                        if let unseen = model.unseen {
                            UnseenTimeView(
                                seconds: unseen.seconds,
                                keptGoing: { model.keptGoing() },
                                carryOn: { model.togglePause() },
                                end: { model.end() }
                            )
                        } else {
                            VStack(spacing: 0) {
                                RunningView(model: model)
                                controls
                            }
                        }
                    }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
                }
            }
            .animation(reduceMotion ? nil : .kesta, value: stage)
        }
        .background(KestaColor.ground.ignoresSafeArea())
        // Mid-rep, everything must fit one glance; the countdown is already huge.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .confirmationDialog("End this session?", isPresented: $confirmingEnd, titleVisibility: .visible) {
            Button("End session", role: .destructive) { model.end() }
            Button("Keep going", role: .cancel) {}
        } message: {
            Text("What you've done so far is saved.")
        }
        .sheet(isPresented: coachOpen) {
            // The sheet fits its content; at large text sizes the content scrolls.
            ScrollView {
                SessionCoachPanel(model: model, speech: environment.speech)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { coachHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .presentationDetents([.height(coachHeight)])
            .presentationDragIndicator(.hidden)
            .presentationBackgroundInteraction(.enabled)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .onAppear { model.attach(speech: environment.speech) }
        .onChange(of: model.coachTalk.isOpen) { _, open in
            guard !open else { return }
            tilesResting = true
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                tilesResting = false
            }
        }
    }

    /// The coach sheet is open while there's a conversation; closing it ends listening.
    private var coachOpen: Binding<Bool> {
        Binding(
            get: { model.coachTalk.isOpen },
            set: { if !$0 { model.closeCoach() } }
        )
    }

    /// Ready, count-in or running, for animating between them (the count itself doesn't count).
    private var stage: Int {
        switch model.phase {
        case .ready: 0
        case .countdown: 1
        case .running, .finished: 2
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                switch model.phase {
                case .ready: onClose()
                case .countdown: model.cancelCountdown()
                case .running, .finished: confirmingEnd = true
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.medium))
                    .frame(width: closeSize, height: closeSize)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(model.hasStarted ? Text("End session") : Text("Close"))
            Spacer()
            if model.phase == .running {
                SessionElapsed(model: model)
            }
        }
        .tint(KestaColor.ink)
        .padding(.horizontal, Spacing.large)
        .padding(.top, Spacing.small)
    }

    /// The close button: a standard size before the start, and big while running, mid-rep.
    private var closeSize: CGFloat {
        model.phase == .running ? HitTarget.session : HitTarget.standard - Spacing.medium
    }

    private var controls: some View {
        HStack(spacing: Spacing.medium) {
            ControlButton(title: "Coach", symbol: "waveform", enabled: model.phase == .running) {
                model.openCoach()
            }
            .accessibilityHint(Text("Tell your coach how it's going. The session keeps running."))
            ControlButton(
                title: model.stage.isPaused ? "Resume" : "Pause",
                symbol: model.stage.isPaused ? "play.fill" : "pause.fill",
                prominent: true,
                enabled: model.phase == .running
            ) {
                model.togglePause()
            }
            if model.stage.current?.endsByAthlete == true {
                ControlButton(title: "Done", symbol: "checkmark", prominent: false, enabled: model.phase == .running) {
                    model.skip()
                }
            } else {
                ControlButton(title: "Skip", symbol: "forward.end.fill", enabled: model.phase == .running) {
                    model.skip()
                }
            }
        }
        .padding(.horizontal, Spacing.page)
        .padding(.bottom, Spacing.large)
        .allowsHitTesting(!tilesResting)
    }
}

// The parts that change every second, or oftener, are views of their own that read only what
// they show, so the clock never redraws the whole screen.

/// The time since the start, in the corner.
private struct SessionElapsed: View {
    let model: LiveSessionModel

    var body: some View {
        let elapsed = Duration.seconds(model.clock.elapsed)
        Text(elapsed, format: .time(pattern: .minuteSecond))
            .font(.numeral(.headline))
            .foregroundStyle(KestaColor.inkMuted)
            .accessibilityLabel(Text("Elapsed \(elapsed, format: .units(allowed: [.minutes, .seconds], width: .wide))"))
    }
}

/// Before the start: the session's shape, how it will sound, what will measure it, and one button.
private struct ReadyView: View {
    @Bindable var model: LiveSessionModel
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text(model.session.mode.name)
                        .font(.numeral(.subheadline))
                        .foregroundStyle(KestaColor.inkMuted)
                    Text(SessionCopy.name(for: model.session))
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)

                VStack(alignment: .leading, spacing: Spacing.small) {
                    ReadyShape(session: model.session)
                    SessionOutline(structure: model.session.structure, benchmark: model.session.benchmark)
                }

                VStack(alignment: .leading, spacing: Spacing.medium) {
                    AudioChoice(selection: $model.audio)
                        .onChange(of: model.audio) { _, audio in environment.preferences.audio = audio }
                    Text(model.audio.summary)
                        .font(.footnote)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                        .animation(.kestaFade, value: model.audio)
                }

                ReadyStatusList(model: model)
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.xLarge)
            .padding(.bottom, Spacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .safeAreaBar(edge: .bottom) {
            Button("Start") { model.begin() }
                .buttonStyle(.primary)
                .padding(.horizontal, Spacing.page)
                .padding(.bottom, Spacing.small)
        }
        .task { await model.prepareVoice() }
        .task { await model.prepareLocation() }
        // Also on coming back from Settings, where access may have changed.
        .task(id: scenePhase) {
            if scenePhase == .active { await model.refreshHealth() }
        }
    }
}

/// The hero: the session's shape, with its length and peak effort printed under it.
private struct ReadyShape: View {
    let session: PlannedSession
    @ScaledMetric(relativeTo: .largeTitle) private var height: CGFloat = 120

    var body: some View {
        let peak = session.structure.peakEffort
        VStack(alignment: .leading, spacing: Spacing.medium) {
            StructureStrip(structure: session.structure)
                .frame(height: min(height, 160))
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    length
                    Spacer(minLength: Spacing.large)
                    effort(peak)
                }
                VStack(alignment: .leading, spacing: Spacing.small) {
                    length
                    effort(peak)
                }
            }
        }
    }

    private var length: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
            Text("\(session.displayMinutes)")
                .font(.figure(.title))
                .foregroundStyle(KestaColor.ink)
            Text("min")
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }

    private func effort(_ peak: EffortLevel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
            Text(peak.isHard ? "up to" : "at")
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
            Text(peak.name)
                .font(.headline)
                .foregroundStyle(KestaColor.ink)
            Text(peak.rpeLabel)
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Off, Minimal or Guided: three words on a raised track; the chosen one is an ink capsule.
private struct AudioChoice: View {
    @Binding var selection: AudioGuidance
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AudioGuidance.allCases) { option in
                let selected = option == selection
                Button {
                    withAnimation(reduceMotion ? nil : .kesta) { selection = option }
                } label: {
                    Text(option.name)
                        .font(.numeral(.subheadline, weight: selected ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(selected ? KestaColor.ground : KestaColor.inkMuted)
                        .frame(maxWidth: .infinity, minHeight: HitTarget.standard + Spacing.xSmall)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(KestaColor.ink)
                                    .matchedGeometryEffect(id: "audio", in: namespace)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(PressScale())
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .padding(Spacing.xSmall)
        .background(KestaColor.surface, in: .capsule)
        .overlay(Capsule().strokeBorder(KestaColor.hairline))
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Audio"))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// What will speak and measure the session, as plain rows: a mono label, then the state.
private struct ReadyStatusList: View {
    let model: LiveSessionModel
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.audio != .off, let voice = model.voice, voice.state != .idle {
                StatusLine(label: "voice") { VoiceStatus(state: voice.state) }
                DottedRule()
            }
            if let route = model.route {
                StatusLine(label: "gps") { GPSStatus(status: route.status) }
                if route.status == .denied || route.status == .imprecise { OpenSettingsButton() }
                DottedRule()
            }
            StatusLine(label: "heart rate") { heartValue }
            if model.heartSource == .none, environment.health.access == .notAsked {
                Button("Connect Apple Health") {
                    Task { await model.connectHealth() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .frame(minHeight: HitTarget.standard)
            } else if model.heartSource == .none, environment.health.isRefused {
                OpenSettingsButton()
            }
        }
    }

    @ViewBuilder private var heartValue: some View {
        switch model.heartSource {
        case .demo:
            StatusValue(title: "simulated · demo", detail: "Never saved to Apple Health. Turn it off in Settings.")
        case .health:
            StatusValue(title: "Apple Health", detail: "From heart-rate AirPods or a Bluetooth strap. Without a reading, go by feel.")
        case .none where environment.health.isRefused:
            StatusValue(title: "Apple Health is off for Kesta", detail: "Go by feel, or let Kesta save workouts in Settings, under Health, to see your heart rate.")
        case .none:
            StatusValue(title: "by feel", detail: "The effort word and RPE guide each step. RPE is how hard it feels, from 1 to 10.")
        }
    }
}

/// Opens Kesta's page in Settings, where the athlete can turn on what's off.
private struct OpenSettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Open Settings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(KestaColor.ink)
        .frame(minHeight: HitTarget.standard)
    }
}

/// One status row: a lowercase mono label on the left, the value beside it.
private struct StatusLine<Value: View>: View {
    let label: LocalizedStringResource
    @ViewBuilder let value: Value
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        AdaptiveRow(stacked: typeSize.isAccessibilitySize) {
            Text(label)
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minWidth: typeSize.isAccessibilitySize ? nil : 84, alignment: .leading)
            value
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Spacing.medium)
        .accessibilityElement(children: .combine)
    }
}

/// A status in mono ink, with an optional line of explanation under it.
private struct StatusValue: View {
    let title: LocalizedStringResource
    var detail: LocalizedStringResource?
    var symbol: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.footnote)
                        .foregroundStyle(KestaColor.inkMuted)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.ink)
                    .contentTransition(.numericText())
            }
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Whether GPS is ready to measure an outdoor session.
private struct GPSStatus: View {
    let status: RouteTracker.Status

    var body: some View {
        switch status {
        case .idle, .searching:
            StatusValue(title: "finding a signal", symbol: "location")
        case .ready:
            StatusValue(title: "ready", symbol: "location.fill")
        case .imprecise:
            StatusValue(title: "approximate only", detail: "Distance can't be measured. Turn on Precise Location for Kesta in Settings.", symbol: "location.slash")
        case .denied:
            StatusValue(title: "off", detail: "Distance isn't measured. Turn Location on for Kesta in Settings.", symbol: "location.slash")
        }
    }
}

/// Which voice will speak the cues: the coach's cloud voice, prepared now, or the iPhone's.
private struct VoiceStatus: View {
    let state: CueVoice.State

    var body: some View {
        switch state {
        case .idle:
            EmptyView()
        case .preparing(let done, let total):
            StatusValue(title: "preparing coach voice \(done)/\(total)", symbol: "cloud")
        case .ready:
            StatusValue(title: "coach voice", symbol: "cloud")
        case .partial(let cloud, let total) where cloud > 0:
            // The coach voice says every line it has; the iPhone's voice reads the rest.
            StatusValue(title: "coach voice \(cloud)/\(total)", detail: "The iPhone's voice reads the rest.", symbol: "cloud")
        case .partial:
            StatusValue(title: "iPhone voice", symbol: "iphone")
        }
    }
}

/// The step under way: what it is, how long is left, how hard, and heart rate.
private struct RunningView: View {
    let model: LiveSessionModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let stage = model.stage
        VStack(alignment: .leading, spacing: 0) {
            if let step = stage.current ?? stage.steps.last {
                // The strip carries the signal colour for the live step; the title stays ink.
                let isWork = step.role == .work && step.effort.isHard
                ZStack(alignment: .topLeading) {
                    StepHeading(session: model.session, step: step, rep: stage.rep(at: stage.index), isWork: isWork)
                        .id(stage.index)
                        .transition(reduceMotion ? .opacity : .asymmetric(
                            insertion: .offset(y: Spacing.xLarge).combined(with: .opacity),
                            removal: .offset(y: -Spacing.large).combined(with: .opacity)
                        ))
                }
                .animation(reduceMotion ? .kestaFade : .kesta, value: stage.index)
                .padding(.top, Spacing.large)

                // Steps the athlete ends count up; timed steps count down. The top block keeps
                // its place: messages below grow into the space, never push the countdown.
                StepCountdown(model: model)
                    .padding(.top, Spacing.large)

                if step.endsByAthlete, let test = model.session.benchmark {
                    Text(test.instructions)
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Spacing.small)
                } else {
                    StepProgressLine(model: model)
                        .padding(.top, Spacing.small)
                }

                HStack(alignment: .firstTextBaseline) {
                    if stage.isPaused {
                        Text("Paused")
                            .foregroundStyle(KestaColor.ink)
                    } else if let next = stage.next {
                        Text(next.endsByAthlete
                            ? "Next  \(Text(SessionCues.title(step: next, rep: stage.rep(at: stage.index + 1))).foregroundStyle(KestaColor.ink))"
                            : "Next  \(Text(SessionCues.title(step: next, rep: stage.rep(at: stage.index + 1))).foregroundStyle(KestaColor.ink))  \(Text(Duration.seconds(next.seconds), format: .time(pattern: .minuteSecond)))")
                            .foregroundStyle(KestaColor.inkMuted)
                    } else {
                        Text("Last step")
                            .foregroundStyle(KestaColor.inkMuted)
                    }
                    Spacer()
                }
                .font(.numeral(.subheadline))
                .padding(.top, Spacing.medium)

                // One message at a time, under the countdown: the coach's change, then a
                // heart-rate nudge, then the guided transcript.
                Group {
                    // While the coach panel shows a reply, the card waits for it to close.
                    if let announcement = model.announcement, !model.coachTalk.isOpen {
                        AnnouncementView(announcement: announcement)
                            .id(announcement.id)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    } else if let alert = model.heartAlert {
                        HeartAlertCard(line: alert.line) { model.muteHeartAlerts(); environment.preferences.heartRateAlerts = false }
                            .id(alert.id)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    } else if let line = model.transcript {
                        TranscriptLine(line: line.line)
                            .id(line.id)
                            .transition(.opacity)
                    }
                }
                .padding(.top, Spacing.xLarge)

                Spacer(minLength: Spacing.large)

                VStack(alignment: .leading, spacing: Spacing.large) {
                    if let route = model.route {
                        RouteReadout(model: model, route: route, step: step)
                    }
                    LiveHeartRate(model: model, step: step, isWork: isWork)
                    LiveShape(model: model)
                        .frame(height: 40)
                }
                .padding(.bottom, Spacing.xLarge)
            }
        }
        .padding(.horizontal, Spacing.page)
        .animation(reduceMotion ? nil : .kesta, value: model.announcement)
        .animation(reduceMotion ? nil : .kesta, value: model.coachTalk.isOpen)
        .animation(reduceMotion ? nil : .kestaFade, value: model.transcript)
        .animation(reduceMotion ? nil : .kesta, value: model.heartAlert)
    }
}

/// What the step is and how hard it should feel.
private struct StepHeading: View {
    let session: PlannedSession
    let step: SessionStep
    let rep: (number: Int, total: Int)?
    let isWork: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            Group {
                if step.role == .work, rep == nil {
                    Text(SessionCopy.name(for: session))
                } else {
                    Text(SessionCues.title(step: step, rep: rep))
                }
            }
            .font(.numeral(.title3, weight: .medium))
            .foregroundStyle(isWork ? KestaColor.ink : KestaColor.inkMuted)
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                Text(step.effort.name)
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                Text(step.effort.rpeLabel)
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
            }
            Text(step.effort.talkTest)
                .font(.subheadline)
                .foregroundStyle(KestaColor.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The big number: the time left, or the time so far in a step the athlete ends.
private struct StepCountdown: View {
    let model: LiveSessionModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let clock = model.clock
        let isPaused = model.stage.isPaused
        let shown = Duration.seconds(clock.shown)
        Text(shown, format: .time(pattern: .minuteSecond))
            .displayFont(size: 120)
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .foregroundStyle(isPaused ? KestaColor.inkMuted : KestaColor.ink)
            .modifier(PausedPulse(active: isPaused && !reduceMotion))
            .contentTransition(.numericText(countsDown: true))
            .animation(reduceMotion ? nil : .kestaFade, value: clock.shown)
            .accessibilityLabel(clock.remaining == nil
                ? Text("\(shown, format: .units(allowed: [.minutes, .seconds], width: .wide)) so far")
                : Text("\(shown, format: .units(allowed: [.minutes, .seconds], width: .wide)) left"))
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// How far through the step.
private struct StepProgressLine: View {
    let model: LiveSessionModel

    var body: some View {
        ProgressLine(progress: model.stepProgress, tint: KestaColor.ink)
    }
}

/// The session's shape, with the live step and the marker in it.
private struct LiveShape: View {
    let model: LiveSessionModel

    var body: some View {
        let stage = model.stage
        StructureStrip(steps: stage.steps, current: stage.isFinished ? nil : stage.index, currentProgress: model.stepProgress)
    }
}

/// Heart rate against the step's zone, while there's a reading or one is on its way.
private struct LiveHeartRate: View {
    let model: LiveSessionModel
    let step: SessionStep
    let isWork: Bool

    var body: some View {
        if model.heartSource == .demo || (model.heartSource == .health && (model.heartRate != nil || model.awaitsReading)) {
            HeartRateReadout(bpm: model.heartRate, isDemo: model.heartSource == .demo, zone: step.effort.heartRateRange(hrMax: model.hrMax), zoneIsEstimated: !model.hrMaxIsMeasured, isWork: isWork)
        }
    }
}

/// Asks what the athlete did while iOS had Kesta stopped. Kesta didn't see that time, so it
/// counts only on their word.
private struct UnseenTimeView: View {
    let seconds: TimeInterval
    let keptGoing: () -> Void
    let carryOn: () -> Void
    let end: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                Text("Did you keep going?")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Kesta was stopped for \(away), so it didn't see that part of your session. Your time up to then is safe.")
                    .font(.body)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.xxLarge)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: Spacing.medium) {
                Button(action: keptGoing) {
                    Text("I kept going")
                        .frame(minHeight: HitTarget.session - Spacing.large)
                }
                .buttonStyle(.primary)
                .accessibilityHint(Text("Counts the time you were away and carries on from now"))
                Button(action: carryOn) {
                    Text("Carry on from where it stopped")
                        .frame(minHeight: HitTarget.session - Spacing.large)
                }
                .buttonStyle(.secondary)
                Button(action: end) {
                    Text("End it there")
                        .font(.headline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .frame(maxWidth: .infinity, minHeight: HitTarget.session)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Ends the session at the point Kesta last saw"))
            }
            .padding(.horizontal, Spacing.page)
            .padding(.bottom, Spacing.small)
        }
        .onAppear { AccessibilityNotification.ScreenChanged().post() }
    }

    /// "12 minutes", or "1 hour, 5 minutes".
    private var away: String {
        Duration.seconds(seconds).formatted(.units(allowed: seconds < 60 ? [.seconds] : [.hours, .minutes], width: .wide))
    }
}

#Preview("Unseen time") {
    UnseenTimeView(seconds: 740, keptGoing: {}, carryOn: {}, end: {})
        .background(KestaColor.ground)
        .preferredColorScheme(.dark)
}

#Preview("Unseen time, large text") {
    UnseenTimeView(seconds: 740, keptGoing: {}, carryOn: {}, end: {})
        .background(KestaColor.ground)
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility2)
}

/// Distance and pace on an outdoor session. A distance step shows what's left to go. Nothing
/// without Location.
private struct RouteReadout: View {
    let model: LiveSessionModel
    let route: RouteTracker
    let step: SessionStep

    var body: some View {
        if route.status != .denied { readout }
    }

    private var readout: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.large) {
            if route.status != .ready, route.route.isEmpty {
                Label(route.status == .imprecise ? "Precise Location is off" : "Finding GPS", systemImage: route.status == .imprecise ? "location.slash" : "location")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
            } else {
                if case .distance(let meters) = step.measure, let covered = model.stepDistance {
                    let left = RouteFormat.distance(max(Double(meters) - covered, 0))
                    figure(left.value, unit: Text("\(Text(left.unit)) to go"))
                } else {
                    let total = RouteFormat.distance(route.distance)
                    figure(total.value, unit: Text(total.unit))
                }
                if model.session.mode == .outdoorRide {
                    let speed = route.speed.map(RouteFormat.speed)
                    figure(speed?.value ?? "--", unit: Text(speed?.unit ?? (RouteFormat.usesMetric ? "km/h" : "mph")))
                } else {
                    let pace = route.speed.flatMap(RouteFormat.pace)
                    figure(pace?.value ?? "--:--", unit: Text(pace?.unit ?? (RouteFormat.usesMetric ? "/km" : "/mi")))
                }
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    private func figure(_ value: String, unit: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xSmall) {
            Text(value)
                .font(.figure(.title, weight: .regular))
                .foregroundStyle(KestaColor.ink)
                .contentTransition(.numericText())
            unit
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
        }
    }
}

/// A heart-rate nudge, with a way to stop them for good. At accessibility sizes, Mute sits
/// under the line so the line keeps the width.
private struct HeartAlertCard: View {
    let line: String
    let mute: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    message
                    muteButton
                }
            } else {
                HStack(alignment: .top, spacing: Spacing.medium) {
                    message
                    Spacer(minLength: 0)
                    muteButton
                }
            }
        }
        .card()
    }

    private var message: some View {
        HStack(alignment: .top, spacing: Spacing.medium) {
            Image(systemName: "heart.fill")
                .foregroundStyle(KestaColor.inkMuted)
                .accessibilityHidden(true)
            Text(line)
                .font(.headline)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var muteButton: some View {
        Button(action: mute) {
            Text("Mute")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minWidth: HitTarget.session, minHeight: HitTarget.session)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Mute heart rate alerts"))
    }
}

/// What Kai just said about the session: a small message with Kai's picture, and what wrote it.
private struct AnnouncementView: View {
    let announcement: LiveSessionModel.Announcement

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            KaiRow { ChatBubble(announcement.line, side: .coach) }
            if let source = announcement.source {
                SourceBadge(source: source)
                    .padding(.leading, KaiRowMetrics.indent)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// What the coach just said, in guided audio: a quiet line with a hairline rule to its left.
private struct TranscriptLine: View {
    let line: String

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.medium) {
            Capsule()
                .fill(KestaColor.hairline)
                .frame(width: 2)
            Text(line)
                .font(.callout)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Coach said: \(line)"))
    }
}

/// Heart rate, always labelled demo when simulated, with where it sits against the zone.
private struct HeartRateReadout: View {
    let bpm: Int?
    let isDemo: Bool
    let zone: ClosedRange<Int>
    let zoneIsEstimated: Bool
    let isWork: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                    reading
                    Spacer()
                    target
                }
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    reading
                    target
                }
            }
            ZoneTrack(bpm: bpm, zone: zone)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var reading: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Image(systemName: "heart.fill")
                .font(.subheadline)
                .foregroundStyle(KestaColor.inkMuted)
                .accessibilityHidden(true)
            Text(bpm.map { "\($0)" } ?? "--")
                .font(.figure(.title, weight: .regular))
                .foregroundStyle(KestaColor.ink)
                .contentTransition(.numericText())
            Text("bpm")
                .font(.unit)
                .foregroundStyle(KestaColor.inkMuted)
            if isDemo {
                Text("demo")
                    .font(.unit)
                    .foregroundStyle(KestaColor.ground)
                    .padding(.horizontal, Spacing.xSmall + 2)
                    .padding(.vertical, 1)
                    .background(KestaColor.inkMuted, in: .rect(cornerRadius: Radius.small / 2))
            } else if bpm == nil {
                Text("waiting for a reading")
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkMuted)
            }
        }
    }

    private var target: some View {
        Text(zoneIsEstimated ? "target \(zone.lowerBound)–\(zone.upperBound) est." : "target \(zone.lowerBound)–\(zone.upperBound)")
            .font(.numeral(.footnote))
            .foregroundStyle(KestaColor.inkMuted)
    }

    private var accessibilityText: Text {
        let reading = bpm.map { isDemo ? Text("Heart rate \($0) beats per minute, simulated.") : Text("Heart rate \($0) beats per minute.") } ?? Text("No heart rate reading yet.")
        let target = zoneIsEstimated
            ? Text("Target \(zone.lowerBound) to \(zone.upperBound), estimated from your age.")
            : Text("Target \(zone.lowerBound) to \(zone.upperBound).")
        return Text("\(reading) \(target)")
    }
}

/// The step's heart-rate zone as a band on a hairline track, with a tick where the reading is.
private struct ZoneTrack: View {
    let bpm: Int?
    let zone: ClosedRange<Int>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The track spans the zone with room either side, so the tick can sit outside it.
        let margin = max(Double(zone.upperBound - zone.lowerBound), 20)
        let low = Double(zone.lowerBound) - margin
        let high = Double(zone.upperBound) + margin
        GeometryReader { proxy in
            let width = proxy.size.width
            let x = { (value: Double) in width * min(max((value - low) / (high - low), 0), 1) }
            ZStack(alignment: .leading) {
                Capsule().fill(KestaColor.hairline).frame(height: 2)
                Capsule()
                    .fill(KestaColor.inkFaint)
                    .frame(width: x(Double(zone.upperBound)) - x(Double(zone.lowerBound)), height: 6)
                    .offset(x: x(Double(zone.lowerBound)))
                if let bpm {
                    Capsule()
                        .fill(KestaColor.ink)
                        .frame(width: 3, height: 14)
                        .offset(x: x(Double(bpm)) - 1.5)
                        .animation(reduceMotion ? nil : .kesta, value: bpm)
                }
            }
            .frame(height: 14)
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

/// The count-in: three seconds, and what the first step is.
private struct CountInView: View {
    let count: Int
    let model: LiveSessionModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                Text("\(count)")
                    .displayFont(size: 160)
                    .foregroundStyle(KestaColor.ink)
                    .id(count)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .scale(scale: 1.25).combined(with: .opacity),
                        removal: .scale(scale: 0.8).combined(with: .opacity)
                    ))
            }
            .animation(reduceMotion ? .kestaFade : .spring(duration: 0.35, bounce: 0.25), value: count)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Starting in \(count)"))
            if let first = model.stage.steps.first {
                Text(first.endsByAthlete
                    ? "First  \(Text(SessionCues.title(step: first, rep: model.stage.rep(at: 0))).foregroundStyle(KestaColor.ink))  \(Text(first.effort.name))"
                    : "First  \(Text(SessionCues.title(step: first, rep: model.stage.rep(at: 0))).foregroundStyle(KestaColor.ink))  \(Text(Duration.seconds(first.seconds), format: .time(pattern: .minuteSecond)))  \(Text(first.effort.name))")
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
                    .multilineTextAlignment(.center)
            }
            Spacer()
            StructureStrip(steps: model.stage.steps, current: 0, currentProgress: 0)
                .frame(height: 40)
                .padding(.horizontal, Spacing.page)
                .padding(.bottom, Spacing.xLarge)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A hairline track with the step's progress drawn over it.
struct ProgressLine: View {
    let progress: Double
    var tint: Color = KestaColor.ink

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(KestaColor.hairline)
                Capsule().fill(tint).frame(width: proxy.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// While paused, the countdown fades slowly in and out, so a glance says it's stopped.
private struct PausedPulse: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.phaseAnimator([1, 0.35]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in .easeInOut(duration: 0.9) }
        } else {
            content
        }
    }
}

/// A big in-session control: one of the three live tiles.
private struct ControlButton: View {
    let title: LocalizedStringResource
    let symbol: String
    var prominent = false
    var enabled = true
    /// Why the control is off, for VoiceOver.
    var disabledHint: LocalizedStringResource?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: Spacing.xSmall) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .contentTransition(.symbolEffect(.replace))
                Text(title)
                    .font(.numeral(.caption, weight: .medium))
                    .contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity, minHeight: HitTarget.sessionTile)
            .foregroundStyle(prominent ? KestaColor.ground : KestaColor.ink)
            .background(prominent ? KestaColor.ink : KestaColor.surface, in: .rect(cornerRadius: Radius.card))
            .contentShape(.rect(cornerRadius: Radius.card))
        }
        .buttonStyle(PressScale())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(Text(title))
        .accessibilityHint(enabled ? Text(verbatim: "") : Text(disabledHint ?? "Available while the session is running."))
    }
}

/// A light press: a 0.97 scale, nothing else.
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension EffortLevel {
    /// The talk test (docs/TRAINING.md §1).
    var talkTest: LocalizedStringResource {
        switch self {
        case .recovery: "Full conversation"
        case .easy: "Comfortable sentences"
        case .steady: "Short sentences"
        case .hard: "A few words at a time"
        case .veryHard: "No talking"
        }
    }
}
