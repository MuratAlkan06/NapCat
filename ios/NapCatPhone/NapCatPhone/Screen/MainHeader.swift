import SwiftUI

/// The main screen's one row, which stays while what is under it scrolls:
/// the app's name, whether alerts can reach this iPhone, and the way to
/// Settings. Where the three do not fit side by side, the connection stands
/// under the name, whole; the name is never broken. It lies on the screen's
/// ground, and a line parts it from what has moved under it. It knows
/// nothing about what that is.
struct MainHeader: View {
    nonisolated static let title = "NapCat"

    let connection: ConnectionState
    /// Whether anything has moved under it.
    let scrolled: Bool
    let openSettings: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                name
                Spacer(minLength: theme.innerGap * 2)
                ConnectionPill(state: connection).accessibilitySortPriority(1)
                settings
            }
            VStack(alignment: .leading, spacing: theme.innerGap / 2) {
                HStack(spacing: 0) {
                    name
                    Spacer(minLength: theme.innerGap)
                    settings
                }
                fittedPill.accessibilitySortPriority(1)
            }
        }
        .accessibilityElement(children: .contain)
        .padding(.horizontal, theme.margin)
        .padding(.bottom, theme.innerGap)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.hairline)
                .frame(height: theme.borderWidth)
                .opacity(scrolled ? 1 : 0)
        }
    }

    /// The app's name, on one line at every text size. VoiceOver reads it,
    /// then the connection, then Settings, wherever the connection stands.
    private var name: some View {
        Text(Self.title)
            .font(theme.titleFont)
            .foregroundStyle(theme.ink)
            .lineLimit(1)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
            .accessibilitySortPriority(2)
    }

    private var settings: some View {
        SettingsGearButton(action: openSettings)
    }

    /// The pill under the name: at the owner's text size, or, for words
    /// that would run past the screen's edge there, at the largest of these
    /// at which they fit, so no state is cut short (#392).
    private var fittedPill: some View {
        ViewThatFits(in: .horizontal) {
            ConnectionPill(state: connection)
            ConnectionPill(state: connection).dynamicTypeSize(...DynamicTypeSize.accessibility4)
            ConnectionPill(state: connection).dynamicTypeSize(...DynamicTypeSize.accessibility3)
            ConnectionPill(state: connection).dynamicTypeSize(...DynamicTypeSize.accessibility2)
            ConnectionPill(state: connection).dynamicTypeSize(...DynamicTypeSize.accessibility1)
            ConnectionPill(state: connection).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
    }
}
