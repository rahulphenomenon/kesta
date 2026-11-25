import CoachKit
import SessionKit
import SwiftUI
import TrainingKit

/// A session from start to debrief, presented full screen.
struct SessionFlowView: View {
    let store: TrainingStore
    let coach: any Coach
    @State private var model: LiveSessionModel
    @State private var record: SessionRecord?
    /// Waiting for a session picked up from its journal to be restored.
    @State private var restoring: Bool
    private let launch: SessionLaunch
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment

    init(launch: SessionLaunch, profile: AthleteProfile, store: TrainingStore, coach: any Coach, health: HealthService, voice: CueVoice?, preferences: Preferences, developer: DeveloperSettings) {
        let session = launch.session
        self.launch = launch
        _restoring = State(initialValue: launch.journal != nil)
        self.store = store
        self.coach = coach
        #if DEBUG
        let speed = developer.sessionSpeed
        #else
        let speed = 1.0
        #endif
        _model = State(initialValue: LiveSessionModel(
            session: session,
            profile: profile,
            coach: coach,
            health: health,
            voice: voice,
            audio: preferences.audio,
            heartAlerts: preferences.heartRateAlerts,
            context: store.scriptContext(for: session),
            simulatedHeartRate: developer.simulatedHeartRate,
            speed: speed,
            heartRunsHigh: developer.demoHeartRunsHigh
        ))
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
                        model.saveWorkout()
                        model.clearJournal()
                    },
                    onDiscard: {
                        model.discardWorkout()
                        model.clearJournal()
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
        }
        .interactiveDismissDisabled()
        .persistentSystemOverlays(.hidden)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model.route?.stop()
        }
    }
}

/// The live screen: readable at arm's length, with big controls.
struct LiveSessionView: View {
    let model: LiveSessionModel
    let onClose: () -> Void
    @State private var confirmingEnd = false
    @State private var choosingEasier = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            topBar
            switch model.phase {
            case .ready:
                ReadyView(model: model)
            case .countdown(let count):
                Spacer()
                Text("\(count)")
                    .font(.system(size: 160, weight: .ultraLight, design: .monospaced))
                    .foregroundStyle(KestaColor.ink)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(reduceMotion ? nil : .kesta, value: count)
                    .accessibilityLabel(Text("Starting in \(count)"))
                Spacer()
            case .running, .finished:
                RunningView(model: model)
                controls
            }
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
        .confirmationDialog("Make it easier", isPresented: $choosingEasier, titleVisibility: .visible) {
            ForEach(model.tooHardOptions, id: \.self) { change in
                Button(change.choiceTitle) { model.tooHard(change) }
            }
            Button("Skip this step") { model.skip() }
            Button("Keep going", role: .cancel) {}
        } message: {
            Text("Effort stays the same. Only the rest of the session changes.")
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
                    .frame(width: HitTarget.standard, height: HitTarget.standard)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(model.hasStarted ? Text("End session") : Text("Close"))
            Spacer()
            if model.phase == .running {
                Text(Duration.seconds(model.engine.elapsed), format: .time(pattern: .minuteSecond))
                    .font(.numeral(.headline))
                    .foregroundStyle(KestaColor.inkMuted)
                    .accessibilityLabel(Text("Elapsed \(Duration.seconds(model.engine.elapsed), format: .units(allowed: [.minutes, .seconds], width: .wide))"))
            }
        }
        .tint(KestaColor.ink)
        .padding(.horizontal, Spacing.large)
        .padding(.top, Spacing.small)
    }

    private var controls: some View {
        HStack(spacing: Spacing.medium) {
            ControlButton(title: "Easier", symbol: "arrow.down.right", enabled: model.phase == .running && !model.tooHardOptions.isEmpty) {
                choosingEasier = true
            }
            ControlButton(
                title: model.engine.isPaused ? "Resume" : "Pause",
                symbol: model.engine.isPaused ? "play.fill" : "pause.fill",
                prominent: true,
                enabled: model.phase == .running
            ) {
                model.togglePause()
            }
            if model.engine.current?.endsByAthlete == true {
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
    }
}

/// Before the start: what's coming, and one button.
private struct ReadyView: View {
    @Bindable var model: LiveSessionModel
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            Spacer()
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text(model.session.mode.name)
                    .font(.numeral(.subheadline))
                    .foregroundStyle(KestaColor.inkMuted)
                Text(SessionCopy.name(for: model.session))
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                Text(model.session.structure.peakEffort.isHard
                    ? "\(model.session.displayMinutes) min, up to \(Text(model.session.structure.peakEffort.name).foregroundStyle(KestaColor.ink))"
                    : "\(model.session.displayMinutes) min at \(Text(model.session.structure.peakEffort.name).foregroundStyle(KestaColor.ink))")
                    .font(.body)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            StructureStrip(structure: model.session.structure)
                .frame(height: 64)
            VStack(alignment: .leading, spacing: Spacing.small) {
                Picker("Audio", selection: $model.audio) {
                    ForEach(AudioGuidance.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: model.audio) { _, audio in environment.preferences.audio = audio }
                Text(model.audio.summary)
                    .font(.footnote)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if model.audio != .off, let voice = model.voice {
                    VoiceStatus(state: voice.state)
                }
            }
            if let route = model.route {
                GPSStatus(status: route.status)
            }
            HeartSourceNote(model: model)
            Spacer()
            Button("Start") { model.begin() }
                .buttonStyle(.primary)
        }
        .padding(.horizontal, Spacing.page)
        .padding(.bottom, Spacing.large)
        .task { await model.prepareVoice() }
        .task { await model.prepareLocation() }
    }
}

/// Whether GPS is ready to measure an outdoor session.
private struct GPSStatus: View {
    let status: RouteTracker.Status

    var body: some View {
        Group {
            switch status {
            case .idle, .searching:
                Label("Finding GPS", systemImage: "location")
            case .ready:
                Label("GPS ready", systemImage: "location.fill")
            case .denied:
                Label("Location is off for Kesta, so distance isn't measured. Turn it on in Settings.", systemImage: "location.slash")
            }
        }
        .font(.numeral(.caption))
        .foregroundStyle(status == .ready ? KestaColor.ink : KestaColor.inkMuted)
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
    }
}

/// Which voice will speak the cues: the coach's cloud voice, prepared now, or the iPhone's.
private struct VoiceStatus: View {
    let state: CueVoice.State

    var body: some View {
        Group {
            switch state {
            case .idle:
                EmptyView()
            case .preparing(let done, let total):
                Label("preparing coach voice \(done)/\(total)", systemImage: "cloud")
            case .ready:
                Label("coach voice ready · cloud", systemImage: "cloud")
            case .partial(let cloud, _) where cloud == 0:
                Label("iPhone voice", systemImage: "iphone")
            case .partial:
                Label("coach voice, iPhone voice where not ready", systemImage: "cloud")
            }
        }
        .font(.numeral(.caption))
        .foregroundStyle(KestaColor.inkMuted)
        .contentTransition(.numericText())
    }
}

/// Where heart rate comes from, said before the start, with a way to connect Apple Health.
private struct HeartSourceNote: View {
    let model: LiveSessionModel
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            switch model.heartSource {
            case .demo:
                note("Heart rate is simulated for this demo and marked demo wherever it shows. Turn it off in Settings to use Apple Health.")
            case .health:
                note("Heart rate comes from your Apple Watch or AirPods when they're connected. Without a reading, go by feel.")
            case .none:
                note("No heart rate source, so go by feel: the effort word and RPE guide each step.")
                if environment.health.access == .notAsked {
                    Button("Connect Apple Health") {
                        Task { await model.connectHealth() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KestaColor.ink)
                }
            }
        }
    }

    private func note(_ text: LocalizedStringResource) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(KestaColor.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The step under way: what it is, how long is left, how hard, and heart rate.
private struct RunningView: View {
    let model: LiveSessionModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let engine = model.engine
        let step = engine.current ?? engine.steps.last
        VStack(alignment: .leading, spacing: 0) {
            if let step {
                // The signal colour marks hard work only.
                let isWork = step.role == .work && step.effort.isHard
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    Group {
                        if step.role == .work, engine.rep(at: engine.index) == nil {
                            Text(SessionCopy.name(for: model.session))
                        } else {
                            Text(SessionCues.title(step: step, rep: engine.rep(at: engine.index)))
                        }
                    }
                    .font(.numeral(.title3, weight: .medium))
                    .foregroundStyle(isWork ? KestaColor.signal : KestaColor.inkMuted)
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
                .accessibilityElement(children: .combine)
                .padding(.top, Spacing.xLarge)

                Spacer(minLength: Spacing.large)

                // Steps the athlete ends count up; timed steps count down.
                Text(Duration.seconds((engine.remaining ?? engine.stepElapsed).rounded(engine.remaining == nil ? .down : .up)), format: .time(pattern: .minuteSecond))
                    .font(.system(size: 112, weight: .light, design: .monospaced))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(engine.isPaused ? KestaColor.inkMuted : KestaColor.ink)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(reduceMotion ? nil : .kestaFade, value: Int(engine.remaining ?? engine.stepElapsed))
                    .accessibilityLabel(engine.remaining == nil
                        ? Text("\(Duration.seconds(engine.stepElapsed.rounded(.down)), format: .units(allowed: [.minutes, .seconds], width: .wide)) so far")
                        : Text("\(Duration.seconds((engine.remaining ?? 0).rounded(.up)), format: .units(allowed: [.minutes, .seconds], width: .wide)) left"))
                    .accessibilityAddTraits(.updatesFrequently)

                if step.endsByAthlete, let test = model.session.benchmark {
                    Text(test.instructions)
                        .font(.subheadline)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Spacing.small)
                } else {
                    ProgressLine(progress: engine.stepProgress, tint: isWork ? KestaColor.signal : KestaColor.ink)
                        .padding(.top, Spacing.small)
                }

                HStack(alignment: .firstTextBaseline) {
                    if engine.isPaused {
                        Text("Paused")
                            .foregroundStyle(KestaColor.ink)
                    } else if let next = engine.next {
                        Text(next.endsByAthlete
                            ? "Next  \(Text(SessionCues.title(step: next, rep: engine.rep(at: engine.index + 1))).foregroundStyle(KestaColor.ink))"
                            : "Next  \(Text(SessionCues.title(step: next, rep: engine.rep(at: engine.index + 1))).foregroundStyle(KestaColor.ink))  \(Text(Duration.seconds(next.seconds), format: .time(pattern: .minuteSecond)))")
                            .foregroundStyle(KestaColor.inkMuted)
                    } else {
                        Text("Last step")
                            .foregroundStyle(KestaColor.inkMuted)
                    }
                    Spacer()
                }
                .font(.numeral(.subheadline))
                .padding(.top, Spacing.medium)

                Spacer(minLength: Spacing.large)

                if let announcement = model.announcement {
                    AnnouncementView(announcement: announcement)
                        .id(announcement.id)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                        .padding(.bottom, Spacing.large)
                } else if let alert = model.heartAlert {
                    HeartAlertCard(line: alert.line) { model.muteHeartAlerts(); environment.preferences.heartRateAlerts = false }
                        .id(alert.id)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                        .padding(.bottom, Spacing.large)
                } else if let line = model.transcript {
                    Text(line.line)
                        .font(.callout)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(line.id)
                        .transition(.opacity)
                        .padding(.bottom, Spacing.large)
                        .accessibilityLabel(Text("Coach said: \(line.line)"))
                }

                if let route = model.route, route.status != .denied {
                    RouteReadout(model: model, route: route, step: step)
                        .padding(.bottom, Spacing.medium)
                }

                if model.heartSource == .demo || (model.heartSource == .health && (model.heartRate != nil || model.secondsWithoutReading < 60)) {
                    HeartRateReadout(bpm: model.heartRate, isDemo: model.heartSource == .demo, zone: step.effort.heartRateRange(hrMax: model.hrMax), zoneIsEstimated: !model.hrMaxIsMeasured, isWork: isWork)
                        .padding(.bottom, Spacing.large)
                }

                StructureStrip(steps: engine.steps, current: engine.isFinished ? nil : engine.index, currentProgress: engine.stepProgress)
                    .frame(height: 36)
                    .padding(.bottom, Spacing.xLarge)
            }
        }
        .padding(.horizontal, Spacing.page)
        .animation(reduceMotion ? nil : .kesta, value: model.announcement)
        .animation(reduceMotion ? nil : .kestaFade, value: model.transcript)
        .animation(reduceMotion ? nil : .kesta, value: model.heartAlert)
    }
}

/// Distance and pace on an outdoor session. A distance step shows what's left to go.
private struct RouteReadout: View {
    let model: LiveSessionModel
    let route: RouteTracker
    let step: SessionStep

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.large) {
            if route.status != .ready, route.route.isEmpty {
                Label("Finding GPS", systemImage: "location")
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

/// A heart-rate nudge, with a way to stop them for good.
private struct HeartAlertCard: View {
    let line: String
    let mute: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.medium) {
            Image(systemName: "heart.fill")
                .foregroundStyle(KestaColor.signal)
                .accessibilityHidden(true)
            Text(line)
                .font(.headline)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Mute", action: mute)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KestaColor.inkMuted)
                .frame(minHeight: HitTarget.standard)
                .accessibilityLabel(Text("Mute heart rate alerts"))
        }
        .card()
    }
}

private struct AnnouncementView: View {
    let announcement: LiveSessionModel.Announcement

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            Text(announcement.line)
                .font(.headline)
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let source = announcement.source {
                SourceBadge(source: source)
            }
        }
        .card()
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(KestaColor.signal.opacity(0.6)))
        .accessibilityElement(children: .combine)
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var reading: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Image(systemName: "heart.fill")
                .font(.subheadline)
                .foregroundStyle(isWork ? KestaColor.signal : KestaColor.inkMuted)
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
                    .background(KestaColor.inkMuted, in: .rect(cornerRadius: 4))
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

/// A big in-session control.
private struct ControlButton: View {
    let title: LocalizedStringResource
    let symbol: String
    var prominent = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: Spacing.xSmall) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                Text(title)
                    .font(.numeral(.caption, weight: .medium))
            }
            .frame(maxWidth: .infinity, minHeight: HitTarget.session + Spacing.medium)
            .foregroundStyle(prominent ? KestaColor.ground : KestaColor.ink)
            .background(prominent ? KestaColor.ink : KestaColor.surface, in: .rect(cornerRadius: Radius.card))
            .contentShape(.rect(cornerRadius: Radius.card))
        }
        .buttonStyle(PressScale())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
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

extension AdaptationChange {
    var choiceTitle: LocalizedStringResource {
        switch self {
        case .shortenReps: "Shorter reps"
        case .extendRecovery: "More rest between reps"
        }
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
