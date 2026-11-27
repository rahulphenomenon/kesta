import CoachKit
import SwiftUI

/// The hybrid router's plan, written the way a coach writes it on the board:
/// On device → Cloud → Built-in rules. Before a run it shows the order the router will try.
/// After a run, the route that answered carries the source mark, routes that were skipped or
/// failed are struck through, and routes that weren't needed fade.
struct RouteChain: View {
    let nodes: [RouteNode]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.small))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.small))
        layout {
            ForEach(Array(nodes.enumerated()), id: \.element.id) { index, node in
                if index > 0 {
                    Image(systemName: dynamicTypeSize.isAccessibilitySize ? "arrow.down" : "arrow.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KestaColor.inkMuted)
                        .accessibilityHidden(true)
                }
                RouteNodeView(node: node)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One route in the chain and what happened to it.
struct RouteNode: Identifiable, Equatable {
    enum Route: Hashable {
        case onDevice
        case cloud
        case rules
    }

    enum State: Equatable {
        /// Before a run: the router will try this route, in order.
        case planned
        /// It answered.
        case answered(CoachSource, Duration)
        case skipped(FallbackReason)
        case failed(FallbackReason)
        /// After a run: an earlier route answered, so this one wasn't tried.
        case notNeeded
    }

    let route: Route
    let state: State
    var id: Route { route }

    /// Builds the chain before any run: the planned routes, then rules.
    static func plan(_ routes: [RouteKind]) -> [RouteNode] {
        routes.map { RouteNode(route: Route($0), state: .planned) } + [RouteNode(route: .rules, state: .planned)]
    }

    /// Builds the chain from a finished run: the routes in the order the router tried them, then
    /// any planned route it never reached, then rules.
    static func outcome(of result: CoachResult<some Sendable>, plan: [RouteKind]) -> [RouteNode] {
        var nodes = result.attempts.map { attempt -> RouteNode in
            let state: State = switch attempt.outcome {
            case .succeeded: .answered(result.source, attempt.duration)
            case .skipped(let reason): .skipped(reason)
            case .failed(let reason): .failed(reason)
            }
            return RouteNode(route: Route(attempt.route.kind), state: state)
        }
        let tried = Set(result.attempts.map(\.route.kind))
        nodes += plan.filter { !tried.contains($0) }.map { RouteNode(route: Route($0), state: .notNeeded) }
        nodes.append(RouteNode(route: .rules, state: result.source == .rules ? .answered(.rules, .zero) : .notNeeded))
        return nodes
    }
}

private extension RouteNode.Route {
    init(_ kind: RouteKind) {
        switch kind {
        case .onDevice: self = .onDevice
        case .cloud: self = .cloud
        }
    }
}

private struct RouteNodeView: View {
    let node: RouteNode

    var body: some View {
        Group {
            switch node.state {
            case .answered(let source, _):
                SourceBadge(source: source)
            case .planned:
                Text(title)
                    .foregroundStyle(KestaColor.ink)
            case .skipped, .failed:
                Text(title)
                    .strikethrough(color: KestaColor.inkMuted)
                    .foregroundStyle(KestaColor.inkMuted)
            case .notNeeded:
                Text(title)
                    .fontWeight(.regular)
                    .foregroundStyle(KestaColor.inkMuted)
            }
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spokenState))
    }

    private var title: LocalizedStringResource {
        switch node.route {
        case .onDevice: "On device"
        case .cloud: "Cloud"
        case .rules: "Built-in rules"
        }
    }

    private var spokenState: LocalizedStringResource {
        switch node.state {
        case .planned: "\(title), planned"
        case .answered(let source, let duration) where duration > .zero:
            "\(SourceBadge.spokenDescription(of: source)) in \(duration.spokenSeconds)"
        case .answered(let source, _): SourceBadge.spokenDescription(of: source)
        case .skipped(let reason): "\(title) skipped: \(reason.summary)"
        case .failed(let reason): "\(title) failed: \(reason.summary)"
        case .notNeeded: "\(title) not needed"
        }
    }
}

extension Duration {
    var spokenSeconds: String {
        formatted(.units(allowed: [.seconds], width: .wide, fractionalPart: .show(length: 1)))
    }
}

#Preview("Plans and outcomes") {
    VStack(alignment: .leading, spacing: Spacing.xLarge) {
        RouteChain(nodes: RouteNode.plan([.onDevice, .cloud]))
        RouteChain(nodes: RouteNode.plan([.onDevice]))
        RouteChain(nodes: [
            RouteNode(route: .onDevice, state: .answered(.onDevice, .milliseconds(2900))),
            RouteNode(route: .cloud, state: .notNeeded),
            RouteNode(route: .rules, state: .notNeeded),
        ])
        RouteChain(nodes: [
            RouteNode(route: .onDevice, state: .skipped(.onDeviceUnavailable(.deviceNotEligible))),
            RouteNode(route: .cloud, state: .answered(.cloud(model: "gemini-3.5-flash-lite"), .milliseconds(1180))),
            RouteNode(route: .rules, state: .notNeeded),
        ])
    }
    .padding()
    .background(KestaColor.surface)
}
