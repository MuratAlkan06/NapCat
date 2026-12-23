import SwiftUI

/// An answer on the request screen, in Pixel Nap: a full-width card (the
/// theme's surface, border and hard shadow) holding a glyph and a label, in
/// the accent or the ink. At least the theme's touch target tall. Pressed,
/// it dims at once; nothing animates, so there is nothing to gate on Reduce
/// Motion. Off, it lies flat, without the shadow, its label in the secondary
/// ink (#392).
struct RequestButtonStyle: ButtonStyle {
    enum Emphasis: Sendable {
        case accent
        case ink
    }

    /// How far a pressed answer dims (a press, not a state: no contrast rule
    /// applies to it).
    static let pressedOpacity = 0.7

    /// The label's ink: the emphasis's own, and the secondary ink while the
    /// button is off.
    nonisolated static func ink(_ emphasis: Emphasis, isEnabled: Bool, in theme: Theme) -> Color {
        guard isEnabled else { return theme.inkSecondary }
        switch emphasis {
        case .accent: return theme.accent
        case .ink: return theme.ink
        }
    }

    let emphasis: Emphasis

    func makeBody(configuration: Configuration) -> some View {
        RequestButtonFace(label: configuration.label, isPressed: configuration.isPressed, emphasis: emphasis)
    }
}

private struct RequestButtonFace<Content: View>: View {
    let label: Content
    let isPressed: Bool
    let emphasis: RequestButtonStyle.Emphasis

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        label
            .labelStyle(.titleAndIcon)
            .symbolVariant(theme.symbolVariant)
            .font(theme.metaFont)
            .foregroundStyle(RequestButtonStyle.ink(emphasis, isEnabled: isEnabled, in: theme))
            .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
            .padding(.horizontal, theme.rowPadding)
            .padding(.vertical, theme.innerGap)
            .background { ThemedSurface(fill: theme.surface, cornerRadius: theme.cornerRadius, castsShadow: isEnabled) }
            .contentShape(Rectangle())
            .opacity(isPressed ? RequestButtonStyle.pressedOpacity : 1)
    }
}
