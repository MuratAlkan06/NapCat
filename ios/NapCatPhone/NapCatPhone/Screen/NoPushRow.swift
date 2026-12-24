import SwiftUI

/// Shown only while the account works but push is not confirmed: what that
/// means and what the app does about it, in the permission row's form. It
/// tells to pull, so its card also offers "Check again".
struct NoPushRow: View {
    nonisolated static let line = PhoneLine(
        text: "Your iPhone may not buzz. NapCat tries again whenever you open the app or pull down.", severity: .warning)

    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.innerGap * 2) {
            Image(systemName: Self.line.severity.symbol ?? "")
                .fontWeight(theme.symbolWeight)
                .foregroundStyle(theme.tint(for: Self.line.severity))
            Text(verbatim: Self.line.text)
                .font(theme.detailFont)
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.line.spoken)
    }
}
