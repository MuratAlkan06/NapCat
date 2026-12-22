import SwiftUI

/// One quiet line about the list, state word first: the severity's glyph
/// (when it has one) and the text, in the secondary ink. Never color alone;
/// VoiceOver hears the severity first: "Note: Stale — …". A good outcome
/// (#381) is drawn as the request screen's Sent: its glyph in the accent,
/// its words in the ink.
struct CaptionLine: View {
    let line: PhoneLine
    /// A good outcome's glyph, on a line whose severity has none; nil for
    /// every other line.
    var confirmation: String?

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.innerGap) {
            if let glyph = line.severity.symbol ?? confirmation {
                Image(systemName: glyph)
                    .symbolVariant(theme.symbolVariant)
                    .fontWeight(theme.symbolWeight)
                    .foregroundStyle(line.severity.symbol == nil ? theme.accent : theme.tint(for: line.severity))
            }
            Text(verbatim: line.text)
                .foregroundStyle(confirmation == nil ? theme.inkSecondary : theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(theme.detailFont)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.spoken)
    }
}

extension AccessibilityNotification.Announcement {
    /// An outcome's fixed words, spoken over other speech and not cut off by
    /// it (the biometric sheet closing moves VoiceOver's focus).
    init(outcome text: String) {
        var spoken = AttributedString(text)
        spoken.accessibilitySpeechAnnouncementPriority = .high
        self.init(spoken)
    }
}
