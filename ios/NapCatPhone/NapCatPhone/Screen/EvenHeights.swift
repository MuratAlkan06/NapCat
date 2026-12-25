import SwiftUI

/// Views one under the other. The buttons among them (`RequestButtonStyle`)
/// are each as tall as the tallest of them, so two answers look alike also
/// where the words of one take a line more; anything else keeps its own
/// height.
///
/// A view laid over one of them (`over(place:)`, #422) has that one's frame,
/// and moves none of them.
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

extension View {
    /// Lays the view over the `place`th view of an `EvenHeights`, counted from
    /// nought, instead of under the others.
    func over(place: Int) -> some View {
        layoutValue(key: PlaceUnder.self, value: place)
    }
}

/// Which of the views under each other a view is laid over; nil for one of
/// them.
private struct PlaceUnder: LayoutValueKey {
    static let defaultValue: Int? = nil
}

/// The layout of `EvenHeights`: what grows to the height it is given gets the
/// tallest one's.
private struct EvenStack: Layout {
    let spacing: CGFloat

    /// Where each view stands, in the order they come in.
    private func frames(_ subviews: Subviews, width: CGFloat?) -> [CGRect] {
        let stacked: [LayoutSubview] = subviews.filter { $0[PlaceUnder.self] == nil }
        var top: CGFloat = 0
        let places: [CGRect] = sizes(stacked, width: width).map { size in
            defer { top += size.height + spacing }
            return CGRect(origin: CGPoint(x: 0, y: top), size: size)
        }
        var next = places.makeIterator()
        return subviews.map { view in
            guard let place = view[PlaceUnder.self] else { return next.next() ?? .zero }
            return places.indices.contains(place) ? places[place] : .zero
        }
    }

    private func sizes(_ subviews: [LayoutSubview], width: CGFloat?) -> [CGSize] {
        let own: [CGSize] = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
        let grows: [Bool] = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: .infinity)).height == .infinity }
        let tallest: CGFloat = zip(own, grows).filter(\.1).map(\.0.height).max() ?? 0
        return zip(own, grows).map { CGSize(width: $0.width, height: $1 ? tallest : $0.height) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(subviews, width: proposal.width)
        return CGSize(width: frames.map(\.width).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(width: bounds.width, height: frame.height))
        }
    }
}
