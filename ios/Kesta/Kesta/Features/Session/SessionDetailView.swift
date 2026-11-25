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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxLarge) {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    Text("\(DayLabel.text(for: session.date)) · \(Text(session.mode.name))")
                        .font(.numeral(.subheadline))
                        .foregroundStyle(KestaColor.inkMuted)
                    Text(SessionCopy.name(for: session))
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(KestaColor.ink)
                    Text(SessionCopy.purpose(of: session.archetype))
                        .font(.body)
                        .foregroundStyle(KestaColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                StructureStrip(structure: session.structure)
                    .frame(height: 88)

                if session.benchmark != nil {
                    TestChooser(session: session, store: store)
                }

                VStack(spacing: 0) {
                    ForEach(Array(SessionSection.sections(of: session.structure).enumerated()), id: \.offset) { index, section in
                        if index > 0 { DottedRule() }
                        SectionRow(section: section)
                    }
                    DottedRule()
                    HStack {
                        Text("Total")
                            .font(.headline)
                        Spacer()
                        Text("\(session.displayMinutes) min")
                            .font(.numeral(.headline))
                    }
                    .foregroundStyle(KestaColor.ink)
                    .padding(.vertical, Spacing.medium)
                    .accessibilityElement(children: .combine)
                }

                EffortGuide(level: session.structure.peakEffort)
            }
            .padding(.horizontal, Spacing.page)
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
}

private struct SectionRow: View {
    let section: SessionSection

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(KestaColor.ink)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(KestaColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Spacing.small)
            EffortMeter(level: marker)
        }
        .padding(.vertical, Spacing.medium)
        .accessibilityElement(children: .combine)
    }

    private var marker: EffortLevel {
        switch section {
        case .warmUp: .easy
        case .coolDown: .recovery
        case .main(let block): block.flattened.map(\.effort).max() ?? .easy
        }
    }

    private var title: LocalizedStringResource {
        switch section {
        case .warmUp(let seconds, _):
            "Warm-up, \(SessionCopy.duration(seconds))"
        case .coolDown(let seconds):
            "Cool-down, \(SessionCopy.duration(seconds))"
        case .main(.step(let step)):
            switch step.measure {
            case .time(let seconds): "\(SessionCopy.duration(seconds)) \(step.effort.name)"
            case .distance(let meters): "\(SessionCopy.distance(meters)) \(step.effort.name)"
            case .open: "\(step.effort.name), to the end"
            }
        case .main(.repeated(let count, let blocks, _)):
            if case .step(let step)? = blocks.first, blocks.count == 1 {
                "\(count) × \(SessionCopy.duration(step.seconds)) \(step.effort.name)"
            } else if case .repeated(let innerCount, let innerBlocks, _)? = blocks.first, case .step(let work)? = innerBlocks.first {
                "\(count) sets of \(innerCount) × \(SessionCopy.duration(work.seconds)) \(work.effort.name)"
            } else {
                "\(count) sets"
            }
        }
    }

    private var detail: LocalizedStringResource {
        switch section {
        case .warmUp(_, let pickups):
            pickups > 0 ? "Easy, ending with \(pickups) short pickups to Steady." : "Easy."
        case .coolDown:
            "Recovery effort. Let your breathing settle."
        case .main(.step(let step)) where step.endsByAthlete:
            "Tap Done when you finish."
        case .main(.step):
            "Hold it steady from start to finish."
        case .main(.repeated(_, let blocks, let rest)):
            if case .repeated(_, _, let innerRest?)? = blocks.first {
                if let rest {
                    "\(SessionCopy.duration(innerRest.seconds)) \(innerRest.effort.name) between reps, \(SessionCopy.duration(rest.seconds)) \(rest.effort.name) between sets."
                } else {
                    "\(SessionCopy.duration(innerRest.seconds)) \(innerRest.effort.name) between reps."
                }
            } else if let rest {
                "\(SessionCopy.duration(rest.seconds)) \(rest.effort.name) between each."
            } else {
                "Back to back."
            }
        }
    }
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
        VStack(alignment: .leading, spacing: Spacing.small) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                Text("How \(level.name) feels")
                    .font(.headline)
                    .foregroundStyle(KestaColor.ink)
                Spacer()
                EffortMeter(level: level)
            }
            Text(level.feel)
                .font(.body)
                .foregroundStyle(KestaColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

extension EffortLevel {
    /// The talk test and RPE for this level (docs/TRAINING.md §1).
    var feel: LocalizedStringResource {
        switch self {
        case .recovery: "You could hold a full conversation. RPE 1–2."
        case .easy: "Comfortable sentences. RPE 3–4."
        case .steady: "Short sentences only. RPE 5–6."
        case .hard: "Just a few words at a time. RPE 7–8."
        case .veryHard: "No talking. RPE 9–10."
        }
    }
}
