import SwiftUI
import TrainingKit

/// A session in three or four plain lines, in the order it runs: "Warm-up 6 min · Easy",
/// "4 × 3 min · Hard, 3 min easy between", "Cool-down 5 min · Easy".
struct SessionOutline: View {
    let structure: SessionStructure
    var benchmark: BenchmarkTest?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let rows = Self.rows(for: structure, benchmark: benchmark)
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                OutlineRow(row: row)
                if index < rows.count - 1 { DottedRule() }
            }
        }
        .accessibilityElement(children: .combine)
    }

    struct Row {
        var title: Text
        var detail: Text
    }

    static func rows(for structure: SessionStructure, benchmark: BenchmarkTest?) -> [Row] {
        let steps = structure.steps.filter { $0.seconds > 0 || $0.measure != .time(seconds: 0) }
        let warm = steps.prefix { $0.role == .warmUp }
        let cool = Array(steps.reversed().prefix { $0.role == .coolDown }.reversed())
        let middle = steps.dropFirst(warm.count).dropLast(cool.count)
        let work = middle.filter { $0.role == .work }
        let rest = middle.filter { $0.role == .recovery }
        var rows: [Row] = []

        if let first = warm.first {
            let seconds = warm.map(\.seconds).reduce(0, +)
            // Short pickups: a few seconds a little faster, said as what they are.
            let pickups = warm.dropFirst().filter { $0.effort > first.effort }
            let detail: Text = if let pickup = pickups.first {
                Text("\(Text(first.effort.name)), then \(pickups.count) × \(SessionCopy.duration(pickup.seconds)) at \(Text(pickup.effort.name))")
            } else {
                Text(first.effort.name)
            }
            rows.append(Row(title: Text("Warm-up \(SessionCopy.duration(seconds))"), detail: detail))
        }

        if let rep = work.first {
            let sameLength = work.allSatisfy { $0.measure == rep.measure }
            if let benchmark {
                rows.append(Row(title: Text(benchmark.title), detail: Text(rep.effort.name)))
            } else if work.count == 1 {
                rows.append(Row(title: Text("Main set \(length(of: rep))"), detail: Text(rep.effort.name)))
            } else if sameLength {
                let between = rest.first.map { Text("  ·  \(length(of: $0)) \(Text($0.effort.name)) rest") } ?? Text(verbatim: "")
                rows.append(Row(title: Text("\(work.count) × \(length(of: rep))"), detail: Text("\(Text(rep.effort.name))\(between)")))
            } else {
                let seconds = middle.map(\.seconds).reduce(0, +)
                rows.append(Row(title: Text("\(work.count) reps, \(SessionCopy.duration(seconds))"), detail: Text("up to \(Text(structure.peakEffort.name))")))
            }
        }

        if let first = cool.first {
            rows.append(Row(title: Text("Cool-down \(SessionCopy.duration(cool.map(\.seconds).reduce(0, +)))"), detail: Text(first.effort.name)))
        }
        return rows
    }

    private static func length(of step: SessionStep) -> String {
        switch step.measure {
        case .time(let seconds): SessionCopy.duration(seconds)
        case .distance(let meters): SessionCopy.distance(meters)
        case .open: String(localized: "open")
        }
    }
}

#Preview("Outlines") {
    VStack(spacing: Spacing.xxLarge) {
        SessionOutline(structure: SessionBuilder.norwegian4x4(reps: 4))
        SessionOutline(structure: SessionBuilder.easyAerobic(minutes: 30))
    }
    .padding(Spacing.page)
    .background(KestaColor.ground)
}

private struct OutlineRow: View {
    let row: SessionOutline.Row
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        AdaptiveRow(stacked: typeSize.isAccessibilitySize) {
            row.title
                .font(.numeral(.subheadline))
                .foregroundStyle(KestaColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !typeSize.isAccessibilitySize { Spacer(minLength: Spacing.medium) }
            row.detail
                .font(.subheadline)
                .foregroundStyle(KestaColor.ink)
                .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Spacing.medium)
    }
}
