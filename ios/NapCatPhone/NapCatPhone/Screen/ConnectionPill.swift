import SwiftUI

/// Whether alerts can reach this iPhone: a glyph and the state's text (never
/// color alone). A nominal state is a quiet line; any other stands in a box
/// framed in its severity's color. VoiceOver hears the severity first:
/// "Warning: Notifications off".
struct ConnectionPill: View {
    let state: ConnectionState

    @Environment(\.theme) private var theme

    var body: some View {
        let line = state.line
        let quiet = line.severity == .nominal
        HStack(spacing: theme.innerGap) {
            Image(systemName: state.symbol)
                .symbolVariant(theme.symbolVariant)
                .fontWeight(theme.symbolWeight)
                .foregroundStyle(quiet ? theme.accent : theme.tint(for: line.severity))
            Text(line.text)
                .foregroundStyle(quiet ? theme.inkSecondary : theme.ink)
        }
        .font(theme.pillFont)
        .padding(quiet ? EdgeInsets(top: theme.pillInsets.top, leading: 0, bottom: theme.pillInsets.bottom, trailing: 0)
            : theme.pillInsets)
        .background {
            if !quiet {
                ThemedSurface(fill: theme.pillFill, cornerRadius: theme.pillCornerRadius, castsShadow: false,
                              border: theme.tint(for: line.severity))
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.spoken)
    }
}
