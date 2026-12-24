import SwiftUI

/// The theme's one surface: fill, optional border (in the hairline's color
/// unless it is given one), optional hard shadow. Cards and the connection
/// pill both use it, so the screen has a single surface style.
struct ThemedSurface: View {
    let fill: Color
    let cornerRadius: CGFloat
    var castsShadow = true
    var border: Color?

    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            if castsShadow && theme.hardShadow > 0 {
                shape.fill(theme.hairline).offset(x: theme.hardShadow, y: theme.hardShadow)
            }
            shape.fill(fill)
            if theme.borderWidth > 0 {
                shape.strokeBorder(border ?? theme.hairline, lineWidth: theme.borderWidth)
            }
        }
    }
}

/// The thin line between two rows of one block, from border to border, never
/// over it.
struct RowDivider: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Rectangle()
            .fill(theme.divider)
            .frame(height: theme.dividerWidth)
            .padding(.horizontal, theme.borderWidth)
    }
}

/// A row as a card on the theme's ground. Without its shadow it lies flat:
/// a card that is only read, not acted on.
struct ThemedCard: ViewModifier {
    var castsShadow = true
    /// The theme's surface, unless it is given one.
    var fill: Color?

    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .padding(theme.rowPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { ThemedSurface(fill: fill ?? theme.surface, cornerRadius: theme.cornerRadius, castsShadow: castsShadow) }
    }
}

extension View {
    func themedCard(castsShadow: Bool = true, fill: Color? = nil) -> some View {
        modifier(ThemedCard(castsShadow: castsShadow, fill: fill))
    }
}
