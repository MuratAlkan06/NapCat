import SwiftUI

/// An answer on the request screen, in Pixel Nap: a full-width card (the
/// theme's surface, border and hard shadow) holding a glyph and a label at
/// the body's size, centered, wrapped too, in the accent or the ink. At the
/// accessibility text sizes the glyph has a line of its own, and the words
/// have the whole width. At least the theme's touch target tall, and as tall
/// as the button beside it where the two are a pair (`EvenHeights`).
/// Pressed, it dims at once; nothing animates, so there is nothing to gate on
/// Reduce Motion. Off, it lies flat, without the shadow, its label in the
/// secondary ink (#392).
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

/// The button as it is drawn. The places of a prompt's answers are measured
/// with it (#422), hidden.
struct RequestButtonFace<Content: View>: View {
    let label: Content
    let isPressed: Bool
    let emphasis: RequestButtonStyle.Emphasis

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.fillsHeight) private var fillsHeight

    var body: some View {
        label
            .labelStyle(ButtonLabelStyle())
            .environment(\.stacksGlyphs, typeSize.isAccessibilitySize)
            .symbolVariant(theme.symbolVariant)
            .font(theme.buttonFont)
            .multilineTextAlignment(.center)
            .foregroundStyle(RequestButtonStyle.ink(emphasis, isEnabled: isEnabled, in: theme))
            .frame(maxWidth: .infinity, minHeight: theme.minTouchTarget)
            .frame(maxHeight: fillsHeight ? .infinity : nil)
            .padding(.horizontal, theme.rowPadding)
            .padding(.vertical, theme.innerGap)
            .background { ThemedSurface(fill: theme.surface, cornerRadius: theme.cornerRadius, castsShadow: isEnabled) }
            .contentShape(Rectangle())
            .opacity(isPressed ? RequestButtonStyle.pressedOpacity : 1)
    }
}

extension EnvironmentValues {
    /// Whether a button's glyph stands over or under its words, not beside
    /// them.
    @Entry var stacksGlyphs = false
}

/// A button's glyph and words, side by side or the glyph over the words.
/// VoiceOver reads the words alone.
private struct ButtonLabelStyle: LabelStyle {
    @Environment(\.theme) private var theme
    @Environment(\.stacksGlyphs) private var isStacked

    func makeBody(configuration: Configuration) -> some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(spacing: theme.innerGap))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: theme.innerGap))
        layout {
            configuration.icon.accessibilityHidden(true)
            configuration.title.fixedSize(horizontal: false, vertical: true)
        }
    }
}
