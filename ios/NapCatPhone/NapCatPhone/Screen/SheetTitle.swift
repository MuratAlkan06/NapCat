import SwiftUI

/// A sheet's title in the middle of its bar, one style for them all, and for
/// VoiceOver the heading the system's own title is. The replies' sheet draws
/// its own in the same font.
struct SheetTitle: View {
    let title: String

    @Environment(\.theme) private var theme

    var body: some View {
        Text(verbatim: title)
            .font(theme.sheetTitleFont)
            .foregroundStyle(theme.ink)
            .accessibilityAddTraits(.isHeader)
            .accessibilityRemoveTraits(.isStaticText)
    }
}
