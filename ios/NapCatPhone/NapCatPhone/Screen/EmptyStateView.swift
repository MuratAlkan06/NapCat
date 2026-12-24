import SwiftUI

/// The peak-end hero: the empty list ends on the cat, large, on his floor
/// line, and the message under it, never over him. No alerts is the good
/// outcome, but the message claims it only when the list state allows
/// (`EmptyHero`, `ListState`); otherwise it says what is known: checking, no
/// iCloud, or couldn't check. While checking there is the sentence alone,
/// where the good outcome's will stand: the cat comes with the answer, on an
/// empty screen or on the list, and nothing that was there moves for him.
struct EmptyStateView: View {
    let hero: EmptyHero
    var grooms = false
    var groomed: () -> Void = {}

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: theme.innerGap * 3) {
            CatOnTheFloor(grooms: grooms, groomed: groomed)
                .opacity(hero == .checking ? 0 : 1)
            ZStack(alignment: .top) {
                if hero == .checking { message(.noAlerts).hidden() }
                message(hero)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hero.message)
    }

    /// The message at the owner's text size, or, where a word of its opening
    /// would be broken there, at the largest of these that keeps it whole.
    private func message(_ hero: EmptyHero) -> some View {
        WholeWords(text: hero.opening, font: theme.headlineFont, alignment: .top) {
            VStack(spacing: theme.innerGap) {
                Text(verbatim: hero.opening)
                    .font(theme.headlineFont)
                    .foregroundStyle(theme.ink)
                if let rest = hero.rest {
                    Text(verbatim: rest)
                        .font(theme.emptyFont)
                        .foregroundStyle(theme.inkSecondary)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The box of a screen that is empty: most of the screen's height, the cat
/// and his sentence in its middle, and taller where they need more, so the
/// text grows downwards and never over what stands above it (#392).
struct HeroBox: ViewModifier {
    nonisolated static let share: CGFloat = 0.8

    func body(content: Content) -> some View {
        ZStack {
            Color.clear.containerRelativeFrame(.vertical) { length, _ in length * Self.share }
            content
        }
    }
}
