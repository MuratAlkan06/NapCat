import SwiftUI

/// One quiet line about the list, state word first: the severity's glyph
/// (when it has one) and the text, in the secondary ink. Never color alone;
/// VoiceOver hears the severity first: "Note: Stale — …". A good outcome
/// (#381) is drawn as the request screen's Sent: its glyph in the accent,
/// its words in the ink. A line that says how a request, a pairing or a
/// reply stands or ended (`outcomeLines`) has its words in the ink at the
/// body's size and a larger glyph (`GlyphAndWords`), whatever it says: the
/// glyph, its tint and the words tell a good end from any other.
struct CaptionLine: View {
    let line: PhoneLine
    /// A good outcome's glyph, on a line whose severity has none; nil for
    /// every other line.
    var confirmation: String?

    @Environment(\.theme) private var theme
    @Environment(\.linesAreOutcomes) private var isOutcome

    var body: some View {
        GlyphAndWords(isOutcome: isOutcome) {
            if let glyph = line.severity.symbol ?? confirmation {
                Image(systemName: glyph)
                    .symbolVariant(theme.symbolVariant)
                    .fontWeight(theme.symbolWeight)
                    .foregroundStyle(line.severity.symbol == nil ? theme.accent : theme.tint(for: line.severity))
            }
            Text(verbatim: line.text)
                .foregroundStyle(confirmation == nil && !isOutcome ? theme.inkSecondary : theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(isOutcome ? theme.bodyFont : theme.detailFont)
        .imageScale(isOutcome ? .large : .medium)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.spoken)
    }
}

/// A line's glyph beside its words. An outcome's, at the accessibility text
/// sizes, stands over them: they have the whole width, and none is broken.
struct GlyphAndWords<Content: View>: View {
    var isOutcome = true
    @ViewBuilder let content: Content

    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = isOutcome && typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: theme.innerGap))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: theme.innerGap))
        layout { content }
    }
}

extension EnvironmentValues {
    /// Whether the caption lines here say how things stand or ended.
    @Entry var linesAreOutcomes = false
}

extension View {
    /// Draws the caption lines in it as the state or the outcome they say, or
    /// (`false`) as the quiet notes they are elsewhere.
    func outcomeLines(_ areOutcomes: Bool = true) -> some View {
        environment(\.linesAreOutcomes, areOutcomes)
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
