import NapCatWire
import SwiftUI

/// The receiver's one screen. Its header stays (`MainHeader`: the name, the
/// connection, the way to Settings) while what is under it scrolls: the
/// notification-permission row (only while notifications are off), the
/// permission prompts waiting here (F4, #194: only while one is pending;
/// each row, its whole card, opens its prompt), the replies (F4.1, #368:
/// only while the reply board has something to show; one card, which opens
/// them), the no-push card (only while push is not confirmed; the header
/// says so above), and the recent alerts. The cat sits on the first of these
/// (#409).
/// When there are no alerts, the empty state is the hero, with the sentence
/// the list state allows; where it says it couldn't get alerts, VoiceOver
/// can "Check again" (`CheckAgainAction`). A full list ends on its cap,
/// said. A row that arrives while the list is on screen comes in on the
/// theme's entrance curve, and nothing else moves with it (`ListMotion`;
/// nothing moves at all under Reduce Motion). Everything visual comes from
/// the environment's `Theme`.
struct ReceiverScreen: View {
    nonisolated static let recentHeader = "Recent"
    /// Over the prompts waiting here (#194).
    nonisolated static let waitingHeader = "Waiting"
    /// What a waiting row's button does, for VoiceOver.
    nonisolated static let openHint = "Opens the prompt."
    /// The waiting row's chevron: the card opens something.
    nonisolated static let openSymbol = "chevron.right"
    /// Over the replies card (#368).
    nonisolated static let repliesHeader = "Replies"
    /// What the replies card's button does, for VoiceOver.
    nonisolated static let repliesHint = "Opens the replies."

    /// The replies card's words: how many replies the board shows.
    nonisolated static func repliesLine(_ count: Int) -> String {
        count == 1 ? "1 reply to see" : "\(count) replies to see"
    }

    /// What VoiceOver reads for a waiting row: the tool and the project (when
    /// there is one), as the prompt's own card begins
    /// (`PendingRequestScreen.spoken`), then how long ago it came, without
    /// the input, which the prompt shows in full.
    nonisolated static func spoken(_ request: PendingRequest, at now: Date) -> String {
        let age: String = Self.age(of: request, at: now, style: .full)
        guard !request.projectLabel.isEmpty else { return "\(request.toolName) permission prompt, \(age)" }
        return "\(request.toolName) permission prompt, project \(request.projectLabel), \(age)"
    }

    /// How long ago the Mac raised the prompt, in the alert rows' words
    /// (`AlertRow.relative`): never in the future, so a Mac clock running
    /// ahead reads as now.
    nonisolated static func age(of request: PendingRequest, at now: Date, style: RelativeDateTimeFormatter.UnitsStyle) -> String {
        AlertRow.relative(min(request.createdAt, now), to: now, style: style)
    }

    /// What can stand on the screen, top to bottom.
    enum Block: Sendable {
        case permission, waiting, replies, noPush, recent
    }

    /// Where the cat sits: on the first block there is. An empty list has
    /// him on its floor instead, whatever stands above it.
    var seat: Block? {
        if case .empty = list { return nil }
        if connection.showsPermissionRow { return .permission }
        if !requests.isEmpty { return .waiting }
        if replies > 0 { return .replies }
        return connection.showsNoPushRow ? .noPush : .recent
    }

    /// Whether all is well: he may groom. In any other state, before the
    /// first check is done, and while a prompt waits, he sits and looks at
    /// you.
    var allIsWell: Bool {
        let checked = list == .rows || list == .empty(.noAlerts)
        return checked && connection == .connected && requests.isEmpty
    }

    let alerts: [PhoneAlert]
    let connection: ConnectionState
    let fetch: FetchStatus
    /// The prompts pending here, newest first (#194).
    var requests: [PendingRequest] = []
    /// Opens one of them.
    var open: (PendingRequest) -> Void = { _ in }
    /// How many replies the reply board shows now (#368).
    var replies: Int = 0
    /// Opens the replies.
    var openReplies: () -> Void = {}
    /// Opens Settings.
    var openSettings: () -> Void = {}

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The pull's action, read here: the scroll view clears it for its own
    /// content, so the hero and the note get it from the screen.
    @Environment(\.refresh) private var refresh
    /// Whether anything has moved under the header.
    @State private var scrolled = false
    /// Whether the cat has groomed: once, wherever he sat.
    @State private var hasGroomed = false

    /// What the screen says about its list (`ListState`).
    var list: ListState {
        ListState(connection: connection, fetch: fetch, hasAlerts: !alerts.isEmpty)
    }

    /// The full list's last line: the cap, said in the caption register.
    /// Only once the list holds `AlertFeed.listLimit` rows, the most it
    /// keeps. It states the rule, not that older alerts exist: the query
    /// asks for at most that many, so a list of exactly that many may have
    /// none older. VoiceOver reads it like any other line.
    nonisolated static func capLine(rowCount: Int) -> PhoneLine? {
        guard rowCount >= AlertFeed.listLimit else { return nil }
        return PhoneLine(text: "Capped — the list keeps the latest \(AlertFeed.listLimit) alerts", severity: .nominal)
    }

    /// The band over a block, with the cat on the first one's.
    private func shelf(_ block: Block, _ name: String? = nil) -> some View {
        Shelf(name: name, holdsCat: block == seat, grooms: grooms, groomed: { hasGroomed = true })
    }

    private var grooms: Bool { allIsWell && !hasGroomed }

    /// The header, and under it what scrolls, on the theme's own ground. The
    /// two stand one below the other, never one over the other, so a row
    /// that has scrolled away takes no touch and no VoiceOver focus from the
    /// header.
    var body: some View {
        VStack(spacing: 0) {
            MainHeader(connection: connection, scrolled: scrolled, openSettings: openSettings)
            blocks
        }
        .background(theme.ground.ignoresSafeArea())
        .tint(theme.accent)
    }

    /// Themed cards in a plain vertical scroll (system scroll physics). Its
    /// upper edge is the header's lower one: past zero, something is cut
    /// there, and the header draws its line; a pull goes the other way.
    private var blocks: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.rowGap) {
                if let note = list.note {
                    CaptionLine(line: note)
                        .checkAgainAction(offered: list.offersCheckAgain, refresh: refresh)
                }
                if connection.showsPermissionRow {
                    shelf(.permission)
                    PermissionRow().themedCard()
                }
                if !requests.isEmpty {
                    shelf(.waiting, Self.waitingHeader)
                    ForEach(requests) { request in
                        // Periodic from now, as the alert rows' (their ages
                        // read the same).
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            Button { open(request) } label: { WaitingCard(request: request, now: context.date) }
                                .buttonStyle(.plain)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Self.spoken(request, at: context.date))
                                .accessibilityHint(Self.openHint)
                                .accessibilityAddTraits(.isButton)
                        }
                    }
                }
                if replies > 0 {
                    shelf(.replies, Self.repliesHeader)
                    Button { openReplies() } label: {
                        HStack(alignment: .center, spacing: theme.innerGap * 2) {
                            Text(Self.repliesLine(replies))
                                .font(theme.metaFont)
                                .foregroundStyle(theme.ink)
                            Spacer(minLength: theme.innerGap)
                            Image(systemName: Self.openSymbol)
                                .font(theme.detailFont)
                                .foregroundStyle(theme.inkSecondary)
                        }
                        .themedCard()
                        .frame(minHeight: theme.minTouchTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Self.repliesLine(replies))
                    .accessibilityHint(Self.repliesHint)
                    .accessibilityAddTraits(.isButton)
                }
                if connection.showsNoPushRow {
                    shelf(.noPush)
                    NoPushRow().themedCard()
                        .checkAgainAction(offered: true, refresh: refresh)
                }
                switch list {
                case .empty(let hero):
                    EmptyStateView(hero: hero, grooms: grooms, groomed: { hasGroomed = true })
                        .checkAgainAction(offered: list.offersCheckAgain, refresh: refresh)
                        .frame(maxWidth: .infinity)
                        .modifier(HeroBox())
                case .rows, .staleRows:
                    shelf(.recent, Self.recentHeader)
                    LazyVStack(spacing: theme.rowGap) {
                        ForEach(Array(alerts.enumerated()), id: \.element.id) { index, alert in
                            // One flattened card, so a fade never shows the
                            // shadow through the fill.
                            AlertRow(alert: alert)
                                .themedCard()
                                .compositingGroup()
                                .zIndex(ListMotion.stacking(index: index))
                                .transition(ListMotion.transition(theme, reduceMotion: reduceMotion))
                        }
                    }
                    if let cap = Self.capLine(rowCount: alerts.count) {
                        CaptionLine(line: cap)
                    }
                }
            }
            .padding(.horizontal, theme.margin)
            .padding(.top, theme.innerGap)
            .padding(.bottom, theme.rowGap * 2)
        }
        .onScrollGeometryChange(for: Bool.self) { $0.visibleRect.minY > 1 } action: { _, moved in
            scrolled = moved
        }
    }
}

/// One prompt waiting here (#194), as a whole card: the tool's glyph and
/// name, with how long ago it came on the name's line (as an alert row's
/// time), the project label, and a chevron, centred on the card, since the
/// card opens the prompt. It is its button's whole label, so all of it is
/// the tap target (at least the theme's touch target tall) and all of it
/// dims as it is pressed. Nothing of the input: the prompt shows it in
/// full, never cut short.
struct WaitingCard: View {
    let request: PendingRequest
    let now: Date

    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .subheadline) private var glyphColumn: CGFloat = 24

    var body: some View {
        HStack(alignment: .center, spacing: theme.innerGap * 2) {
            HStack(alignment: .firstTextBaseline, spacing: theme.innerGap * 2) {
                Image(systemName: PendingRequestScreen.toolSymbol(request.toolName))
                    .symbolVariant(theme.symbolVariant)
                    .fontWeight(theme.symbolWeight)
                    .font(theme.metaFont)
                    .foregroundStyle(theme.accent)
                    .frame(width: glyphColumn)
                VStack(alignment: .leading, spacing: theme.innerGap) {
                    HStack(alignment: .firstTextBaseline, spacing: theme.innerGap) {
                        Text(verbatim: request.toolName)
                            .font(theme.metaFont)
                            .foregroundStyle(theme.ink)
                        Spacer(minLength: theme.innerGap)
                        Text(ReceiverScreen.age(of: request, at: now, style: .short))
                            .font(theme.timestampFont)
                            .foregroundStyle(theme.inkSecondary)
                    }
                    if !request.projectLabel.isEmpty {
                        Text(verbatim: request.projectLabel)
                            .font(theme.detailFont)
                            .foregroundStyle(theme.inkSecondary)
                    }
                }
            }
            Image(systemName: ReceiverScreen.openSymbol)
                .font(theme.detailFont)
                .foregroundStyle(theme.inkSecondary)
        }
        .themedCard()
        .frame(minHeight: theme.minTouchTarget)
        .contentShape(Rectangle())
    }
}

#Preview("Populated, notifications off") {
    ReceiverScreen(alerts: FixtureSet.populated.alerts(now: .now), connection: .notificationsOff, fetch: .fetched)
}

#Preview("Empty") {
    ReceiverScreen(alerts: [], connection: .connected, fetch: .fetched)
}

/// A prompt waiting over the alerts (#194).
#Preview("A prompt waiting") {
    ReceiverScreen(alerts: FixtureSet.populated.alerts(now: .now), connection: .connected, fetch: .fetched,
                   requests: [FixtureRequests.request(createdAt: .now.addingTimeInterval(-120))])
}

/// A live launch's first frame (no fixture launch can show it).
#Preview("Checking") {
    ReceiverScreen(alerts: [], connection: .checking, fetch: .pending)
}

/// The query failed with earlier rows on screen: the list stays, and says why.
#Preview("Couldn't check, earlier alerts") {
    ReceiverScreen(alerts: FixtureSet.populated.alerts(now: .now), connection: .pushNotSetUp, fetch: .failed)
}

/// No iCloud with earlier rows on screen: the note gives that cause.
#Preview("No iCloud, earlier alerts") {
    ReceiverScreen(alerts: FixtureSet.populated.alerts(now: .now), connection: .iCloudUnavailable, fetch: .failed)
}

/// The query failed before anything was listed (no launch value shows it).
#Preview("Couldn't check, nothing listed") {
    ReceiverScreen(alerts: [], connection: .pushNotSetUp, fetch: .failed)
}

/// A full list: it ends on the cap line (scroll to the bottom).
#Preview("Full list") {
    let alerts = (0..<AlertFeed.listLimit).map { step in
        PhoneAlert(body: "A Claude session finished after 8 min — none still working", lane: .session,
                   firedAt: Date.now.addingTimeInterval(Double(-step) * 600))
    }
    ReceiverScreen(alerts: alerts, connection: .connected, fetch: .fetched)
}
