import SwiftUI

/// The main screen's way to Settings: a gear at the end of the header (the
/// Mac panel's settings glyph), its touch target the theme's. Icon only on
/// screen; VoiceOver reads "Settings". Its glyph grows with the text up to
/// what its box holds; past that, a long press shows it large, as the
/// system's own bar buttons do.
struct SettingsGearButton: View {
    nonisolated static let symbol = "gearshape"

    let action: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Image(systemName: Self.symbol)
                .symbolVariant(theme.symbolVariant)
                .font(theme.barGlyphFont)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .foregroundStyle(theme.ink)
                .frame(width: theme.minTouchTarget, height: theme.minTouchTarget, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SettingsScreen.title)
        .accessibilityShowsLargeContentViewer {
            Label(SettingsScreen.title, systemImage: Self.symbol)
        }
    }
}
