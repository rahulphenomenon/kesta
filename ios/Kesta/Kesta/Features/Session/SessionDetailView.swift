import SwiftUI
import TrainingKit

/// Every step of a session, the way a coach writes it.
struct SessionDetailView: View {
    private let initial: PlannedSession
    let store: TrainingStore

    init(session: PlannedSession, store: TrainingStore) {
        initial = session
        self.store = store
    }

    /// The session as stored now, so a change (such as the test) shows at once.
    private var session: PlannedSession {
        store.snapshot?.block.sessions.first { $0.id == initial.id } ?? initial
    }

    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                // What it is and what it's for.
                VStack(alignment: .leading, spacing: Spacing.small) {
                    SessionKicker(session: session)
                    Text(SessionCopy.name(for: session))
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(KestaColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(SessionCopy.purpose(of: session.archetype))
                        .font(.body)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Its shape, how long, how hard.
                VStack(alignment: .leading, spacing: Spacing.small) {
                    MorphingShape(structure: session.structure, grown: drawn || reduceMotion)
                        .frame(height: 140)
                    HStack {
                        Text(verbatim: "0′")
                        Spacer()
                        Text("\(session.structure.totalMinutes)′")
                    }
                    .font(.unit)
                    .foregroundStyle(KestaColor.inkFaint)
                    .accessibilityHidden(true)
                    MinutesAndPeak(minutes: session.displayMinutes, peak: session.structure.peakEffort)
                        .padding(.top, Spacing.small)
                }

                if session.benchmark != nil {
                    TestChooser(session: session, store: store)
                }

                // What you'll do, part by part.
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    GroupLabel("the session", trailing: "\(session.structure.totalMinutes) min")
                    StepBreakdown(structure: session.structure, details: true)
                }

                EffortGuide(level: session.structure.peakEffort)
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.small)
            .padding(.bottom, Spacing.huge)
        }
        .background(KestaColor.ground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .safeAreaBar(edge: .bottom) {
            if session.status == .planned, canStart {
                StartSessionButton(session: session, store: store)
                    .padding(.horizontal, Spacing.page)
                    .padding(.bottom, Spacing.small)
            }
        }
        .task {
            // The shape grows in once the zoom has settled.
            guard !reduceMotion, !drawn else { return }
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(.kesta) { drawn = true }
        }
    }
}

extension SessionDetailView {
    /// Sessions start on their day or later. Debug builds can start any session, to review the
    /// session screens without waiting for the day.
    private var canStart: Bool {
        #if DEBUG
        true
        #else
        session.date < Calendar.current.startOfDay(for: .now).addingTimeInterval(86_400)
        #endif
    }
}

/// A part of the session as a coach reads it: the warm-up as one line, each main set, the
/// cool-down as one line.
enum SessionSection {
    case warmUp(seconds: Int, pickups: Int)
    case main(SessionBlock)
    case coolDown(seconds: Int)

    static func sections(of structure: SessionStructure) -> [SessionSection] {
        var sections: [SessionSection] = []
        var warmUp: [SessionStep] = []
        var coolDown: [SessionStep] = []
        for block in structure.blocks {
            let steps = block.flattened
            switch steps.first?.role {
            case .warmUp?: warmUp += steps
            case .coolDown?: coolDown += steps
            default: sections.append(.main(block))
            }
        }
        if !warmUp.isEmpty {
            let pickups = warmUp.filter { $0.effort > .easy }.count
            sections.insert(.warmUp(seconds: warmUp.map(\.seconds).reduce(0, +), pickups: pickups), at: 0)
        }
        if !coolDown.isEmpty { sections.append(.coolDown(seconds: coolDown.map(\.seconds).reduce(0, +))) }
        return sections
    }

    /// How long the part takes, rests included. A step the athlete ends counts as its planned time.
    var seconds: Int {
        switch self {
        case .warmUp(let seconds, _), .coolDown(let seconds): seconds
        case .main(let block): block.flattened.map(\.seconds).reduce(0, +)
        }
    }

    /// The hardest effort in this part.
    var effort: EffortLevel {
        switch self {
        case .warmUp: .easy
        case .coolDown: .recovery
        case .main(let block): block.flattened.map(\.effort).max() ?? .easy
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .warmUp:
            "Warm-up"
        case .coolDown:
            "Cool-down"
        case .main(.step(let step)):
            switch step.measure {
            case .time: "Continuous"
            case .distance(let meters): "\(SessionCopy.distance(meters))"
            case .open: "As far as you can"
            }
        case .main(.repeated(let count, let blocks, _)):
            if case .step(let step)? = blocks.first, blocks.count == 1 {
                "\(count) × \(SessionCopy.duration(step.seconds))"
            } else if case .repeated(let innerCount, let innerBlocks, _)? = blocks.first, case .step(let work)? = innerBlocks.first {
                "\(count) sets of \(innerCount) × \(SessionCopy.duration(work.seconds))"
            } else {
                "\(count) sets"
            }
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .warmUp(_, let pickups):
            pickups > 0 ? "Easy, ending with \(pickups) short pickups to steady." : "Easy, building gently."
        case .coolDown:
            "Recovery effort. Let your breathing settle."
        case .main(.step(let step)) where step.endsByAthlete:
            "Tap Done when you finish."
        case .main(.step):
            "Hold it even from start to finish."
        case .main(.repeated(_, let blocks, let rest)):
            if case .repeated(_, _, let innerRest?)? = blocks.first {
                if let rest {
                    "\(SessionCopy.duration(innerRest.seconds)) \(innerRest.effort.word) between reps, \(SessionCopy.duration(rest.seconds)) \(rest.effort.word) between sets."
                } else {
                    "\(SessionCopy.duration(innerRest.seconds)) \(innerRest.effort.word) between reps."
                }
            } else if let rest {
                "\(SessionCopy.duration(rest.seconds)) \(rest.effort.word) between each."
            } else {
                "Back to back."
            }
        }
    }
}

private extension EffortLevel {
    /// The effort's name inside a sentence: "easy", "very hard".
    var word: String { String(localized: name).lowercased() }
}

extension StepRole {
    var name: LocalizedStringResource {
        switch self {
        case .warmUp: "Warm-up"
        case .work: "Main set"
        case .recovery: "Recovery"
        case .coolDown: "Cool-down"
        }
    }
}

/// What the hardest effort should feel like, so the athlete can coach themselves by feel.
private struct EffortGuide: View {
    let level: EffortLevel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            GroupLabel("how \(String(localized: level.name).lowercased()) feels", trailing: level.rpeLabel)
            Text(level.talkTest)
                .font(.title3.weight(.semibold))
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}
