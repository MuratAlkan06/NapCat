import NapCatWire
import SwiftUI

/// The receiver's one screen. Its header stays (`MainHeader`: the name, the
/// connection, the way to Settings) while what is under it scrolls: the
/// notification-permission row (only while notifications are off), the
/// permission prompts waiting here (F4, #194: only while one is pending;
/// each row, its whole card, opens its prompt, and under it stands what its
/// sheet says of your answer, #437), the prompts that have ended with an
/// answer left Unverified, Unsigned, Unsent or Unconfirmed (#437: a flat
/// card each, a warning or an error that is only read), the replies (F4.1,
/// #368: only while the reply board has something to show; one card, which
/// opens them), what there is to say of this iPhone's pairing (#453: a flat
/// card under the prompts and the replies, so neither moves as it comes or
/// goes; it is only read), the no-push card (only while push is not confirmed;
/// the header says so above), and the alerts. The cat sits on the first of
/// these (#409).
/// The alerts stand in one block a day, each under its day's name
/// (`AlertDays`). The hard shadow is only under what can be tapped: the
/// prompts, and the replies' card.
/// When there are no alerts, the empty state is the hero, with the sentence
/// the list state allows; where it says it couldn't get alerts, VoiceOver
/// can "Check again" (`CheckAgainAction`). A full list ends on its cap,
/// said. A row that arrives while the list is on screen comes in on the
/// theme's entrance curve, and nothing else moves with it (`ListMotion`;
/// nothing moves at all under Reduce Motion). Everything visual comes from
/// the environment's `Theme`.
struct ReceiverScreen: View {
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

    /// What VoiceOver reads for a waiting row: the line under its card first
    /// (when there is one, #437), then the tool and the project (when there
    /// is one), as the prompt's own card begins
    /// (`PendingRequestScreen.spoken`), then how long ago it came, without
    /// the input, which the prompt shows in full.
    nonisolated static func spoken(_ request: PendingRequest, line: PhoneLine? = nil, at now: Date) -> String {
        let answer: String = line.map { "\($0.spoken). " } ?? ""
        let age: String = Self.age(of: request, at: now, style: .full)
        guard !request.projectLabel.isEmpty else { return "\(answer)\(request.toolName) permission prompt, \(age)" }
        return "\(answer)\(request.toolName) permission prompt, project \(request.projectLabel), \(age)"
    }

    /// The line under a waiting prompt's card: its own, and only one that was
    /// read while it waits (#437).
    nonisolated static func line(for request: PendingRequest, in answerLines: [AnswerLine]) -> PhoneLine? {
        answerLines.first { $0.id == request.id && !$0.hasEnded }?.line
    }

    /// The prompts that have ended and have a line of their own, in their
    /// order: none that is still among the waiting ones (#437).
    nonisolated static func ended(_ answerLines: [AnswerLine], beside requests: [PendingRequest]) -> [AnswerLine] {
        let waiting: Set<PromptID> = Set(requests.map(\.id))
        return answerLines.filter { $0.hasEnded && !waiting.contains($0.id) }
    }

    /// How long ago the Mac raised the prompt, in the alert rows' words
    /// (`AlertRow.relative`): never in the future, so a Mac clock running
    /// ahead reads as now.
    nonisolated static func age(of request: PendingRequest, at now: Date, style: RelativeDateTimeFormatter.UnitsStyle) -> String {
        AlertRow.relative(min(request.createdAt, now), to: now, style: style)
    }

    /// What can stand on the screen, top to bottom.
    enum Block: Sendable {
        case permission, waiting, ended, replies, pairingLine, noPush, days
    }

    /// Where the cat sits: on the first block there is. An empty list has
    /// him on its floor instead, whatever stands above it.
    var seat: Block? {
        if case .empty = list { return nil }
        if connection.showsPermissionRow { return .permission }
        if !requests.isEmpty { return .waiting }
        if !ended.isEmpty { return .ended }
        if replies > 0 { return .replies }
        if pairingLine != nil { return .pairingLine }
        return connection.showsNoPushRow ? .noPush : .days
    }

    /// Whether all is well: he may groom. In any other state, before the
    /// first check is done, while a prompt waits, while one that has ended has
    /// a line, and while the pairing's line is more than a note (#453), he sits
    /// and looks at you.
    var allIsWell: Bool {
        let checked = list == .rows || list == .empty(.noAlerts)
        let isPairingWell = [nil, .info].contains(pairingLine?.severity)
        return checked && connection == .connected && requests.isEmpty && ended.isEmpty && isPairingWell
    }

    let alerts: [PhoneAlert]
    let connection: ConnectionState
    let fetch: FetchStatus
    /// The prompts pending here, newest first (#194).
    var requests: [PendingRequest] = []
    /// Opens one of them.
    var open: (PendingRequest) -> Void = { _ in }
    /// What there is to say of this phone's answer to each prompt it holds,
    /// newest first (#437).
    var answerLines: [AnswerLine] = []
    /// How many replies the reply board shows now (#368).
    var replies: Int = 0
    /// Opens the replies.
    var openReplies: () -> Void = {}
    /// What there is to say of this iPhone's pairing (`PairingLine`, #453);
    /// nil while it is paired.
    var pairingLine: PhoneLine?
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

    private var ended: [AnswerLine] { Self.ended(answerLines, beside: requests) }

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
    private func shelf(_ name: String?, holdsCat: Bool) -> some View {
        Shelf(name: name, holdsCat: holdsCat, grooms: grooms, groomed: { hasGroomed = true })
    }

    /// A block's cards under its band.
    private func section(_ block: Block, _ name: String? = nil, @ViewBuilder cards: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: theme.innerGap) {
            shelf(name, holdsCat: block == seat)
            VStack(alignment: .leading, spacing: theme.rowGap, content: cards)
        }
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
                VStack(alignment: .leading, spacing: theme.sectionGap) {
                    if connection.showsPermissionRow {
                        section(.permission) { PermissionRow().themedCard(castsShadow: false) }
                    }
                    if !requests.isEmpty {
                        section(.waiting, Self.waitingHeader) {
                            ForEach(requests) { request in
                                let line: PhoneLine? = Self.line(for: request, in: answerLines)
                                VStack(alignment: .leading, spacing: theme.innerGap) {
                                    // Periodic from now, as the alerts' clock
                                    // (their ages read the same).
                                    TimelineView(.periodic(from: .now, by: 60)) { context in
                                        Button { open(request) } label: { WaitingCard(request: request, now: context.date) }
                                            .buttonStyle(.plain)
                                            .accessibilityElement(children: .ignore)
                                            .accessibilityLabel(Self.spoken(request, line: line, at: context.date))
                                            .accessibilityHint(Self.openHint)
                                            .accessibilityAddTraits(.isButton)
                                    }
                                    // On the page, not on the card, and not
                                    // the button's. The row's own label says it.
                                    if let line {
                                        CaptionLine(line: line)
                                            .outcomeLines()
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                        }
                    }
                    if !ended.isEmpty {
                        section(.ended) {
                            ForEach(ended) { answer in
                                TimelineView(.periodic(from: .now, by: 60)) { context in
                                    EndedPromptRow(answer: answer, now: context.date).themedCard(castsShadow: false)
                                }
                            }
                        }
                    }
                    if replies > 0 {
                        section(.replies, Self.repliesHeader) {
                            Button { openReplies() } label: {
                                HStack(alignment: .center, spacing: theme.innerGap * 2) {
                                    Text(Self.repliesLine(replies))
                                        .font(theme.cardFont)
                                        .foregroundStyle(theme.ink)
                                    Spacer(minLength: theme.innerGap)
                                    Image(systemName: Self.openSymbol)
                                        .font(theme.cardFont)
                                        .foregroundStyle(theme.accent)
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
                    }
                    if let pairingLine {
                        section(.pairingLine) {
                            CaptionLine(line: pairingLine).outcomeLines().themedCard(castsShadow: false)
                        }
                    }
                    if connection.showsNoPushRow {
                        section(.noPush) {
                            NoPushRow().themedCard(castsShadow: false)
                                .checkAgainAction(offered: true, refresh: refresh)
                        }
                    }
                    switch list {
                    case .empty(let hero):
                        EmptyStateView(hero: hero, grooms: grooms, groomed: { hasGroomed = true })
                            .checkAgainAction(offered: list.offersCheckAgain, refresh: refresh)
                            .frame(maxWidth: .infinity)
                            .modifier(HeroBox())
                    case .rows, .staleRows:
                        AlertDays(alerts: alerts) { day, isFirst in
                            shelf(day, holdsCat: isFirst && seat == .days)
                        }
                    }
                }
                if let cap = Self.capLine(rowCount: alerts.count) {
                    CaptionLine(line: cap)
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

/// One prompt waiting here (#194), as a whole card and the loudest thing on
/// the screen: filled with the accent, its text at the body's size or larger.
/// The tool's glyph and name, the project label under it, how long ago it
/// came, on the name's line where the two fit, and a chevron, centred on the
/// card, since the card opens the prompt. At the accessibility text sizes they
/// stand under each other. It is its button's whole label, so all of it is the tap
/// target (at least the theme's touch target tall) and all of it dims as it is
/// pressed. Nothing of the input: the prompt shows it in full, never cut
/// short.
struct WaitingCard: View {
    let request: PendingRequest
    let now: Date

    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .center, spacing: theme.innerGap) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: theme.innerGap) {
                        tile
                        whole(tool, theme.toolFont)
                        project
                        whole(age, theme.bodyFont)
                    }
                } else {
                    HStack(alignment: .center, spacing: theme.innerGap * 2) {
                        tile
                        ViewThatFits(in: .horizontal) {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack(alignment: .firstTextBaseline, spacing: 0) {
                                    Text(verbatim: tool).font(theme.toolFont)
                                    Spacer(minLength: theme.innerGap)
                                    Text(verbatim: age).font(theme.bodyFont)
                                }
                                project.frame(idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                            }
                            VStack(alignment: .leading, spacing: 0) {
                                whole(tool, theme.toolFont)
                                project
                                whole(age, theme.bodyFont)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: ReceiverScreen.openSymbol)
                .font(theme.cardFont)
        }
        .foregroundStyle(theme.onAccent)
        .themedCard(fill: theme.accent)
        .frame(minHeight: theme.minTouchTarget)
        .contentShape(Rectangle())
    }

    /// It grows with the text, up to the first accessibility size: beyond
    /// that the name says more than the glyph.
    private var tile: some View {
        ToolTile(symbol: PendingRequestScreen.toolSymbol(request.toolName))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var tool: String { request.toolName }

    private var age: String { ReceiverScreen.age(of: request, at: now, style: .short) }

    /// The project's name with the places a line may break it. Only the
    /// drawing has it.
    private var drawnProject: String { AlertSentence.breakable(request.projectLabel) }

    @ViewBuilder private var project: some View {
        if !request.projectLabel.isEmpty {
            WholeWords(text: drawnProject, font: theme.projectFont, smallest: .smallestWithAName) {
                Text(verbatim: drawnProject)
                    .unhyphenated()
                    .font(theme.projectFont)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func whole(_ text: String, _ font: Font) -> some View {
        WholeWords(text: text, font: font) {
            Text(verbatim: text)
                .font(font)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A tool's glyph in a square tile, on the accent.
private struct ToolTile: View {
    let symbol: String

    @Environment(\.theme) private var theme
    /// The tile's growth with the text around it.
    @ScaledMetric(relativeTo: .title3) private var growth: CGFloat = 1

    var body: some View {
        let side: CGFloat = theme.tileSide * growth
        Image(systemName: symbol)
            .symbolVariant(theme.symbolVariant)
            .fontWeight(theme.symbolWeight)
            .font(theme.toolFont)
            .foregroundStyle(theme.accent)
            .frame(width: side, height: side)
            .background(theme.onAccent)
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

/// Lines for the previews: the fixture prompt, `minutes` old, and what is
/// said of an answer to it.
private func previewLines(_ phase: RequestPhase, _ answer: RequestAnswer, minutes: Double) -> [AnswerLine] {
    let request = FixtureRequests.request(createdAt: .now.addingTimeInterval(-minutes * 60))
    let line = AnswerLine.line(phase: phase, answer: answer, mayHaveLanded: nil, at: .now, biometric: .faceID, key: .paired)
    return line.map { [AnswerLine(request: request, line: $0, hasEnded: !phase.isPending)] } ?? []
}

/// A prompt waiting whose answer was not saved (#437).
#Preview("A prompt waiting, its answer unsent") {
    let lines = previewLines(.pending(until: .now.addingTimeInterval(180)), .unsent(.allow), minutes: 2)
    ReceiverScreen(alerts: FixtureSet.populated.alerts(now: .now), connection: .connected, fetch: .fetched,
                   requests: lines.map(\.request), answerLines: lines)
}

/// A prompt that has ended, its answer left unconfirmed (#437).
#Preview("A prompt ended, its answer unconfirmed") {
    ReceiverScreen(alerts: FixtureSet.populated.alerts(now: .now), connection: .connected, fetch: .fetched,
                   answerLines: previewLines(.expired, .unconfirmed(.allow), minutes: 12))
}

/// An iPhone that was never paired (#453): a note, over the alerts.
#Preview("Not paired") {
    ReceiverScreen(alerts: FixtureSet.populated.alerts(now: .now), connection: .connected, fetch: .fetched,
                   pairingLine: PairingLine.line(for: .unpaired(.neverPaired), .faceID))
}

/// Biometrics that changed since the pairing (#453): a warning, under the
/// prompt that waits.
#Preview("A prompt waiting, the pairing changed") {
    ReceiverScreen(alerts: FixtureSet.populated.alerts(now: .now), connection: .connected, fetch: .fetched,
                   requests: [FixtureRequests.request(createdAt: .now.addingTimeInterval(-120))],
                   pairingLine: PairingLine.line(for: .enrollmentChanged, .faceID))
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
