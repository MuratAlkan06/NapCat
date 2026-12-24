import SwiftUI

/// A section of the system's form drawn as one of the main screen's blocks:
/// flat, a frame all the way round, a thin line between two rows. It is what
/// the rows stand on and the space around them, and nothing else: the form,
/// its rows, its controls and what a touch does are the system's.
private struct BlockGround: View {
    let isFirst: Bool
    let isLast: Bool

    @Environment(\.theme) private var theme

    /// The theme's surface with its border, open towards the rows beside it.
    var body: some View {
        ThemedSurface(fill: theme.surface, cornerRadius: theme.cornerRadius, castsShadow: false)
            .padding(.top, isFirst ? 0 : -theme.borderWidth)
            .padding(.bottom, isLast ? 0 : -theme.borderWidth)
            .clipped()
            .overlay(alignment: .top) {
                if !isFirst { RowDivider() }
            }
    }
}

/// The first and the last row of a block's section: empty, without height, no
/// element for VoiceOver. The system rounds a section's outer corners off its
/// first and its last row; these two take that, and the rows between them
/// keep the block's square ones.
struct BlockEdge: View {
    var body: some View {
        Color.clear
            .frame(height: 0)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .accessibilityHidden(true)
    }
}

extension View {
    /// A form that holds blocks: as far from the screen's edges, and one from
    /// the other, as the main screen's; its rows as tall as `blockRow` says.
    func holdsBlocks(in theme: Theme) -> some View {
        contentMargins(.horizontal, theme.margin, for: .scrollContent)
            .listSectionSpacing(theme.sectionGap)
            .environment(\.defaultMinListRowHeight, 0)
    }

    /// A row's part of its section's block.
    func blockRow(isFirst: Bool = true, isLast: Bool = true, in theme: Theme) -> some View {
        listRowBackground(BlockGround(isFirst: isFirst, isLast: isLast))
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: theme.rowGap, leading: theme.rowPadding, bottom: theme.rowGap, trailing: theme.rowPadding))
    }

    /// The name over a block, or the words under it: from the block's own
    /// edge, with the space a name has over a block.
    func besideBlock(_ edge: VerticalEdge, in theme: Theme) -> some View {
        listRowInsets(EdgeInsets(top: edge == .bottom ? theme.innerGap : 0, leading: 0, bottom: edge == .top ? theme.innerGap : 0, trailing: 0))
    }
}
