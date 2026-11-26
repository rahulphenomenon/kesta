import SwiftUI
import TrainingKit

/// Settings → glasses: link SPECS, see what each machine runs on them, or unlink.
struct GlassesSettingsSection: View {
    let lens: LensSync
    @State private var unlinking: LensSync.LinkedLens?

    var body: some View {
        if lens.lenses.isEmpty {
            SettingsGroup("glasses", footer: "Run your bike, elliptical and treadmill sessions on SPECS. Workouts you finish there come back here.") {
                NavigationLink {
                    LinkGlassesView(lens: lens)
                } label: {
                    ChevronRow(title: "Link glasses")
                }
                .buttonStyle(.plain)
            }
        } else {
            SettingsGroup("glasses", footer: "Each machine on the glasses runs its next session from your plan. When a session doesn't fit the glasses, such as a fitness test, reps measured by distance or a session with a lot of short steps, the glasses show a demo workout instead.") {
                ForEach(lens.lenses) { linked in
                    ValueRow(title: "SPECS", value: linkedValue(linked))
                    Hairline()
                }
                ForEach(LensMachine.allCases, id: \.self) { machine in
                    StationRow(machine: machine, station: lens.stations[machine] ?? .demo(nil))
                    Hairline()
                }
                ForEach(lens.lenses) { linked in
                    ActionRow(title: "Unlink glasses", destructive: true) { unlinking = linked }
                }
            }
            .confirmationDialog("Unlink these glasses?", isPresented: Binding { unlinking != nil } set: { if !$0 { unlinking = nil } }, titleVisibility: .visible, presenting: unlinking) { linked in
                Button("Unlink", role: .destructive) { lens.unlink(linked.id) }
                Button("Keep linked", role: .cancel) {}
            } message: { _ in
                Text("The glasses go back to their demo workouts. Workouts already saved stay in Kesta.")
            }
        }
    }

    private func linkedValue(_ linked: LensSync.LinkedLens) -> LocalizedStringResource {
        guard let date = linked.linkedAt else { return "linked" }
        return "linked \(date.formatted(.dateTime.day().month(.abbreviated)))"
    }
}

/// One machine and what it runs on the glasses.
private struct StationRow: View {
    let machine: LensMachine
    let station: LensSync.Station
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        AdaptiveRow(stacked: dynamicTypeSize.isAccessibilitySize) {
            Label {
                Text(machine.name)
            } icon: {
                Image(systemName: machine.symbol)
                    .foregroundStyle(KestaColor.inkMuted)
            }
            .font(.body)
            .foregroundStyle(KestaColor.ink)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: Spacing.small) }
            value
                .font(.numeral(.body))
                .foregroundStyle(KestaColor.inkMuted)
                .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
        }
        .padding(.vertical, Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: HitTarget.standard, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var value: Text {
        switch station {
        case .workout(let title, let date):
            Text("\(title) · \(DayLabel.text(for: date, short: true))")
        case .demo:
            Text("demo workout")
        }
    }
}
