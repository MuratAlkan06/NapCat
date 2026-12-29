import SwiftUI

/// A prompt that has ended with its answer left Unverified, Unsigned, Unsent
/// or Unconfirmed (#437): the warning, and under it, quieter, when the prompt
/// came. It is only read. VoiceOver has it as one element and hears the
/// warning first.
struct EndedPromptRow: View {
    let answer: AnswerLine
    let now: Date

    @Environment(\.theme) private var theme

    /// When the prompt came, its age in the waiting rows' words.
    nonisolated static func came(_ request: PendingRequest, at now: Date, style: RelativeDateTimeFormatter.UnitsStyle) -> String {
        "The prompt came \(ReceiverScreen.age(of: request, at: now, style: style))"
    }

    nonisolated static func spoken(_ answer: AnswerLine, at now: Date) -> String {
        "\(answer.line.spoken). \(came(answer.request, at: now, style: .full))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.innerGap) {
            CaptionLine(line: answer.line)
                .outcomeLines()
            Text(verbatim: Self.came(answer.request, at: now, style: .short))
                .font(theme.detailFont)
                .foregroundStyle(theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(answer, at: now))
    }
}
