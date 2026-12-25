import SwiftUI

/// One received alert: its glyph, the Mac's sentence, and under it, quieter,
/// what kind of alert it is and when it came. At the accessibility text sizes
/// everything stands under everything else, across the whole row. The lane's
/// severity tints the glyph only; the glyph's shape and the label carry the
/// meaning (never color alone), and VoiceOver hears the severity first:
/// "Warning: Lid alert, 41 minutes ago. This Mac …".
struct AlertRow: View {
    let alert: PhoneAlert
    let time: AlertTime

    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var glyphColumn: CGFloat = 24

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                WholeWords(text: drawnBody, font: theme.bodyFont, smallest: .smallestWithAName) {
                    VStack(alignment: .leading, spacing: theme.innerGap) {
                        HStack(alignment: .firstTextBaseline, spacing: theme.innerGap) {
                            glyph
                            kind
                        }
                        sentence
                        when
                    }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: theme.innerGap) {
                    glyph.frame(width: glyphColumn)
                    VStack(alignment: .leading, spacing: theme.innerGap) {
                        sentence
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 0) {
                                kind
                                Spacer(minLength: theme.innerGap * 2)
                                when
                            }
                            VStack(alignment: .leading, spacing: 0) {
                                kind
                                when
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(theme.rowPadding)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var glyph: some View {
        Image(systemName: alert.symbol)
            .symbolVariant(theme.symbolVariant)
            .fontWeight(theme.symbolWeight)
            .font(theme.bodyFont)
            .foregroundStyle(alert.lane.severity == .nominal ? theme.accent : theme.tint(for: alert.lane.severity))
    }

    /// The Mac's words with the places a line may and may not break. Only
    /// the drawing has it.
    private var drawnBody: String { AlertSentence.breakable(AlertSentence.drawn(alert.body)) }

    private var sentence: some View {
        Text(verbatim: drawnBody)
            .unhyphenated()
            .font(theme.bodyFont)
            .foregroundStyle(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var kind: some View { note(alert.lane.title) }

    private var when: some View { note(time.drawn) }

    private func note(_ words: String) -> some View {
        Text(verbatim: words)
            .font(theme.noteFont)
            .foregroundStyle(theme.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The Mac's words exactly as they came, after the kind and the time.
    var spoken: String {
        PhoneLine(text: "\(alert.lane.title), \(time.spoken). \(alert.body)", severity: alert.lane.severity).spoken
    }

    /// "2 min. ago", "yesterday" (named where natural). Pure, so a waiting
    /// prompt's row says its age in the same words (#194).
    nonisolated static func relative(_ date: Date, to now: Date, style: RelativeDateTimeFormatter.UnitsStyle) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = style
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
