import SwiftUI

/// A row that stacks vertically at accessibility text sizes, so nothing wraps mid-word.
struct AdaptiveRow<Content: View>: View {
    let stacked: Bool
    @ViewBuilder let content: Content

    var body: some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xSmall))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.medium))
        layout { content }
    }
}
