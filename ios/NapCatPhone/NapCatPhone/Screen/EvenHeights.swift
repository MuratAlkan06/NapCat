import SwiftUI

/// Views one under the other. The buttons among them (`RequestButtonStyle`)
/// are each as tall as the tallest of them, so two answers look alike also
/// where the words of one take a line more; anything else keeps its own
/// height.
struct EvenHeights<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        EvenStack(spacing: spacing) { content }
            .environment(\.fillsHeight, true)
    }
}

extension EnvironmentValues {
    /// Whether a button is as tall as it is asked to be, not as its words.
    @Entry var fillsHeight = false
}

/// The layout of `EvenHeights`: what grows to the height it is given gets the
/// tallest one's.
private struct EvenStack: Layout {
    let spacing: CGFloat

    private func sizes(_ subviews: Subviews, width: CGFloat?) -> [CGSize] {
        let own: [CGSize] = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
        let grows: [Bool] = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: .infinity)).height == .infinity }
        let tallest: CGFloat = zip(own, grows).filter(\.1).map(\.0.height).max() ?? 0
        return zip(own, grows).map { CGSize(width: $0.width, height: $1 ? tallest : $0.height) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = sizes(subviews, width: proposal.width)
        let between: CGFloat = spacing * CGFloat(max(0, sizes.count - 1))
        return CGSize(width: sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).reduce(between, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var top: CGFloat = bounds.minY
        for (view, size) in zip(subviews, sizes(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX, y: top), proposal: ProposedViewSize(width: bounds.width, height: size.height))
            top += size.height + spacing
        }
    }
}
