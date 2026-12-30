import Combine
import SwiftUI
import UIKit

/// The reply screen's root (#362), the whole screen of a `-NapCatReply`
/// launch: the fixture board's offers, redrawn at each minute, as an offer's
/// last minute begins (#446), as it ends and as its card leaves. The live
/// board opens in `ReplySheet` instead (#368). Design:
/// design/remote-approvals.md, "Replies on the iPhone".
///
/// The board reads its claims as the screen first appears, on a pull and
/// each time the app becomes active, and checks every one then; it drops
/// every verified value as the app enters the background. The screen runs
/// no check itself: it draws the board's cards, which are built from
/// verified values alone, and hands the owner's typing and Send to the
/// board.
struct ReplyRoot: View {
    let board: ReplyBoard
    let clock: SheetClock
    let touchClock: TouchClock

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.theme) private var theme
    /// The moment the screen is drawn for, kept current by the clock.
    @State private var now: Date

    init(board: ReplyBoard, clock: SheetClock = .system, touchClock: TouchClock = .system) {
        self.board = board
        self.clock = clock
        self.touchClock = touchClock
        _now = State(initialValue: clock.now())
    }

    var body: some View {
        NavigationStack {
            ReplyScreen(cards: board.cards(at: now), now: now, biometry: board.biometry,
                        waiting: 0, terms: TouchTerms(clock: touchClock, isActive: scenePhase == .active),
                        edit: { slot, text in board.edit(slot, text: text) },
                        send: { slot in Task { await board.send(slot) } })
                .refreshable { await board.refresh() }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(verbatim: ReplyScreen.title)
                            .font(theme.sheetTitleFont)
                            .foregroundStyle(theme.ink)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
        }
        .tint(theme.accent)
        .task { await board.refresh() }
        .task(id: board.expiries) {
            await PendingRequestSheet.follow(clock: clock, closes: { board.nextClose(after: $0) }, redraw: { now = $0 })
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: Task { await board.refresh() }
            case .background: board.enteredBackground()
            default: break
            }
        }
    }
}

/// The live board's sheet (#368), over the main screen: the board's offers,
/// redrawn at each minute, as an offer's last minute begins (#446), as it ends
/// and as its card leaves, with Done. The main screen reads the board
/// (`ReceiverRoot`: at launch, on every return to the foreground, on a pull,
/// as the Replies switch changes, as Settings or the launch's pairing sheet
/// closes, and as the pairing changes)
/// and drops what it verified as the app enters the background; a pull here
/// reads it too. It runs no check itself, as `ReplyRoot`. It says how many
/// prompts wait on the main screen (#422), by their number alone.
struct ReplySheet: View {
    nonisolated static let done = "Done"

    let board: ReplyBoard
    /// How many prompts wait on the main screen (#422).
    let waiting: Int
    let clock: SheetClock
    let touchClock: TouchClock

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.theme) private var theme
    /// The moment the screen is drawn for, kept current by the clock.
    @State private var now: Date

    init(board: ReplyBoard, waiting: Int, clock: SheetClock = .system, touchClock: TouchClock = .system) {
        self.board = board
        self.waiting = waiting
        self.clock = clock
        self.touchClock = touchClock
        _now = State(initialValue: clock.now())
    }

    var body: some View {
        NavigationStack {
            ReplyScreen(cards: board.cards(at: now), now: now, biometry: board.biometry,
                        waiting: waiting, terms: TouchTerms(clock: touchClock, isActive: scenePhase == .active),
                        edit: { slot, text in board.edit(slot, text: text) },
                        send: { slot in Task { await board.send(slot) } })
                .refreshable { await board.refresh() }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(verbatim: ReplyScreen.title)
                            .font(theme.sheetTitleFont)
                            .foregroundStyle(theme.ink)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(action: { dismiss() }) { Text(verbatim: Self.done) }
                    }
                }
        }
        .tint(theme.accent)
        .task(id: board.expiries) {
            await PendingRequestSheet.follow(clock: clock, closes: { board.nextClose(after: $0) }, redraw: { now = $0 })
        }
    }
}

/// The reply screen (#362): each offer's label, its age (from its signed
/// `minted`) and its context, drawn with its whitespace marked (the request
/// screen's `InputDrawing`); while it can take a reply, the draft's field,
/// its preview (the same bytes, marked) with the preview's header, the rule's
/// verdict in fixed words and Send, with a warning under it in the last minute
/// before the offer's end (#446); then where the reply stands, and what became
/// of the offer. An offer that has ended keeps its label, when it was offered and what became
/// of it: no message, no draft and no Send. A card no reply can go out for
/// any more lies flat in the secondary ink (`mutesCard`). Each status line
/// carries its severity (#381) and is drawn as the app's caption
/// (`CaptionLine`), and VoiceOver hears each outcome as it comes. Every word
/// reaches the screen as a stored string, through `Text(verbatim:)` or the
/// mark drawing: nothing is read as markup, a link or a data pattern
/// (lint-locked). The screen's title, each offer's label and each section's
/// header are headings for VoiceOver (#392). Words are stand-ins until the UI
/// pass.
struct ReplyScreen: View {
    nonisolated static let title = "Replies"
    nonisolated static let emptyLine = PhoneLine(text: "No reply is open.", severity: .nominal)
    nonisolated static let noLabel = "No project label"
    nonisolated static let contextHeader = "Claude's last message"
    nonisolated static let cutLine = PhoneLine(text: "Cut — only its end is shown", severity: .info)
    nonisolated static let suppressedLine = PhoneLine(text: "Not shown", severity: .info)
    nonisolated static let draftHeader = "Your reply"
    nonisolated static let previewHeader = "Preview — exactly what is sent"
    nonisolated static let frozenLine = PhoneLine(text: "iCloud did not confirm it — only this same reply can be sent again",
                                                  severity: .warning)
    /// Under Send in the last minute before its offer's end.
    nonisolated static let lastMinuteLine = PhoneLine(text: "Ending — under a minute left to send", severity: .warning)
    /// On a card whose offer is past its end by this iPhone's clock, while no
    /// status says what became of it (#452).
    nonisolated static let timeOverLine = PhoneLine(text: "Time ran out on this iPhone", severity: .info)
    /// On a card that can take no reply any more, where a draft was left unsent
    /// (`ReplyCard.draftUnsent`, #452).
    nonisolated static let draftUnsentLine = PhoneLine(text: "Your draft was not sent and is not kept", severity: .warning)

    /// How long ago an open offer was minted, from its signed `minted`.
    nonisolated static func ageLine(minted: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(minted) / 60)
        return minutes < 1 ? "Idle — offered just now" : "Idle — offered \(minutes) min ago"
    }

    /// The same for an offer that has ended: when it was offered, and
    /// nothing of how the session stands now.
    nonisolated static func endedAgeLine(minted: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(minted) / 60)
        return minutes < 1 ? "Offered just now" : "Offered \(minutes) min ago"
    }

    /// How many prompts wait on the main screen (#422), by their number
    /// alone; nil when none does.
    nonisolated static func promptsWaiting(_ count: Int) -> PhoneLine? {
        guard count > 0 else { return nil }
        return PhoneLine(text: count == 1 ? "1 prompt is waiting" : "\(count) prompts are waiting", severity: .info)
    }

    /// What the rule says of the draft: a draft it refuses is a warning, since
    /// Send stays off until it changes; an empty one is not.
    nonisolated static func verdictLine(_ verdict: ReplyComposer.Verdict) -> PhoneLine {
        switch verdict {
        case .ready: PhoneLine(text: "Ready to send", severity: .nominal)
        case .empty: PhoneLine(text: "Type a reply", severity: .nominal)
        case .tooLong: PhoneLine(text: "Too long — at most 2,000 characters and 40 lines", severity: .warning)
        case .refusedCharacter: PhoneLine(text: "Holds a character a reply can't carry", severity: .warning)
        case .leadingSymbol: PhoneLine(text: "A reply can't start with / ! # or &", severity: .warning)
        case .notText: PhoneLine(text: "Not text", severity: .warning)
        }
    }

    nonisolated static func sendTitle(_ kind: BiometryKind, again: Bool) -> String {
        again ? "Send again with \(kind.name)" : "Send with \(kind.name)"
    }

    nonisolated static func unavailableLine(_ kind: BiometryKind?) -> PhoneLine {
        guard let kind else {
            return PhoneLine(text: "Unavailable — this iPhone can't confirm a reply with biometrics", severity: .warning)
        }
        return PhoneLine(text: "Unavailable — sending needs \(kind.name)", severity: .warning)
    }

    /// Where this phone's reply stands; nil before any send. A reply that
    /// failed to go out is an error; one the owner did not confirm, or
    /// iCloud did not, a warning.
    nonisolated static func writeLine(_ write: ReplyWrite) -> PhoneLine? {
        switch write {
        case .none: nil
        case .confirming: PhoneLine(text: "Confirming…", severity: .nominal)
        case .sending: PhoneLine(text: "Sending…", severity: .nominal)
        case .sent: PhoneLine(text: "Sent", severity: .nominal)
        case .notConfirmed: PhoneLine(text: "Not sent — not confirmed", severity: .warning)
        case .unsigned: PhoneLine(text: "Not sent — the paired key signed nothing", severity: .error)
        case .unsent: PhoneLine(text: "Not sent — nothing was saved", severity: .error)
        case .mayHaveLanded: PhoneLine(text: "Not confirmed by iCloud", severity: .warning)
        }
    }

    /// Where a card's reply stands, as the card draws it: nil too while the
    /// frozen draft's own warning (`frozenLine`) already says that iCloud
    /// did not confirm it, so the card warns of it once. VoiceOver still
    /// hears it (`outcome`).
    nonisolated static func drawnWriteLine(_ card: ReplyCard) -> PhoneLine? {
        if card.write == .mayHaveLanded, card.composer?.isFrozen == true { return nil }
        return writeLine(card.write)
    }

    /// What became of the offer: the seven words, and one for a status that
    /// names a reply this phone did not send. A reply that did not arrive,
    /// or was refused, is an error, and names the one step that is always
    /// true: reply at the Mac. One not confirmed is a warning; an offer that
    /// ended another way a note.
    nonisolated static func statusLine(_ word: ReplyStatusWord) -> PhoneLine {
        switch word {
        case .delivered: PhoneLine(text: "Delivered", severity: .nominal)
        case .sentNotConfirmed: PhoneLine(text: "Sent, not confirmed", severity: .warning)
        case .notDelivered: PhoneLine(text: "Not delivered — reply at your Mac", severity: .error)
        case .answeredAtMac: PhoneLine(text: "Answered at the Mac", severity: .info)
        case .expired: PhoneLine(text: "Expired", severity: .info)
        case .refused: PhoneLine(text: "Refused — reply at your Mac", severity: .error)
        case .withdrawn: PhoneLine(text: "Withdrawn", severity: .info)
        case .ended: PhoneLine(text: "Ended", severity: .info)
        }
    }

    /// Whether a card is drawn as finished: flat, its label and its message
    /// in the secondary ink. True once no reply from here can go out for it:
    /// a verified status says what became of its offer, its reply is saved,
    /// or its offer is past its end. A card that can no longer be answered
    /// never looks like one that can (`PendingRequestScreen.mutesCard`).
    nonisolated static func mutesCard(_ card: ReplyCard) -> Bool {
        if case .ended = card.kind { return true }
        return card.status != nil || card.write == .sent
    }

    /// The glyph of a good outcome's line, the request screen's for Sent: a
    /// reply that went out; nil for every other state.
    nonisolated static func confirmationSymbol(_ write: ReplyWrite) -> String? {
        switch write {
        case .sent: PendingRequestScreen.sentSymbol
        case .none, .confirming, .sending, .notConfirmed, .unsigned, .unsent, .mayHaveLanded: nil
        }
    }

    /// The same for what became of the offer: a reply that was delivered.
    nonisolated static func confirmationSymbol(_ word: ReplyStatusWord) -> String? {
        switch word {
        case .delivered: PendingRequestScreen.sentSymbol
        case .sentNotConfirmed, .notDelivered, .answeredAtMac, .expired, .refused, .withdrawn, .ended: nil
        }
    }

    /// A card's outcome: what became of its offer, else how its last send
    /// ended; nil before any send and while one is under way.
    nonisolated static func outcome(_ card: ReplyCard) -> PhoneLine? {
        if let status = card.status { return statusLine(status) }
        switch card.write {
        case .sent, .notConfirmed, .unsigned, .unsent, .mayHaveLanded: return writeLine(card.write)
        case .none, .confirming, .sending: return nil
        }
    }

    /// Whether a card says that its offer's time ran out here (#452): an ended
    /// one with no status, whose word would say more.
    nonisolated static func isOutOfTime(_ card: ReplyCard) -> Bool {
        guard case .ended = card.kind else { return false }
        return card.status == nil
    }

    /// What a card says of its end, in the order drawn: its outcome, that its
    /// time ran out here, and that its draft was not sent (#452).
    nonisolated static func endLines(_ card: ReplyCard) -> [PhoneLine] {
        let time: PhoneLine? = isOutOfTime(card) ? timeOverLine : nil
        let draft: PhoneLine? = card.draftUnsent ? draftUnsentLine : nil
        return [outcome(card), time, draft].compactMap { $0 }
    }

    /// Those of a card's lines that it did not have among the `old` cards.
    nonisolated static func newLines(_ card: ReplyCard, since old: [ReplyCard]) -> [PhoneLine] {
        let before: [PhoneLine] = old.first { $0.id == card.id }.map(endLines) ?? []
        return endLines(card).filter { !before.contains($0) }
    }

    /// What VoiceOver hears as the cards change: each line of a card's end that
    /// is new to its card, or that a card comes onto the screen with (the board
    /// drops its cards while the app is away), its severity first ("Error: Not
    /// delivered"); nil when there is none. The lines' fixed words alone:
    /// nothing of an offer or a draft.
    nonisolated static func announcement(from old: [ReplyCard], to new: [ReplyCard]) -> String? {
        let lines: [String] = new.flatMap { newLines($0, since: old) }.map(\.spoken)
        return lines.isEmpty ? nil : lines.joined(separator: ". ")
    }

    /// The one haptic of what is announced (`announcement`), the loudest where
    /// several lines come together: a success for Sent and Delivered alone,
    /// the line's own severity for every other, and none for a note.
    nonisolated static func feel(from old: [ReplyCard], to new: [ReplyCard]) -> OutcomeFeel? {
        new.flatMap { card -> [OutcomeFeel] in
            let isGood: Bool = if let status = card.status { confirmationSymbol(status) != nil } else { confirmationSymbol(card.write) != nil }
            return newLines(card, since: old).compactMap { OutcomeFeel($0, isConfirmation: isGood) }
        }.max()
    }

    let cards: [ReplyCard]
    let now: Date
    let biometry: BiometricAvailability
    /// How many prompts wait on the main screen (#422).
    let waiting: Int
    /// What each Send takes a touch on (#422).
    let terms: TouchTerms
    let edit: ([UInt8], String) -> Void
    let send: ([UInt8]) -> Void
    /// Whether a keyboard may stand over the page (#415): made with it, and
    /// kept for as long as it is up.
    @State var cover = KeyboardCover()

    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.rowGap) {
                if cards.isEmpty {
                    VStack(spacing: theme.innerGap * 3) {
                        CatOnTheFloor()
                        CaptionLine(line: Self.emptyLine)
                    }
                    .frame(maxWidth: .infinity)
                    .modifier(HeroBox())
                }
                ForEach(cards) { card in
                    ReplyCardView(card: card, now: now, biometry: biometry, terms: terms, edit: edit, send: send)
                }
                if let line = Self.promptsWaiting(waiting) {
                    CaptionLine(line: line)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, theme.margin)
            .padding(.vertical, theme.rowGap)
        }
        .background(theme.ground.ignoresSafeArea())
        .onChange(of: cards) { old, new in
            guard let text = Self.announcement(from: old, to: new) else { return }
            AccessibilityNotification.Announcement(outcome: text).post()
        }
        .outcomeFeel(of: cards) { Self.feel(from: $0, to: $1) }
        .environment(\.keyboardCover, cover)
    }
}

/// One offer's card.
private struct ReplyCardView: View {
    let card: ReplyCard
    let now: Date
    let biometry: BiometricAvailability
    let terms: TouchTerms
    let edit: ([UInt8], String) -> Void
    let send: ([UInt8]) -> Void

    @Environment(\.theme) private var theme
    @Environment(\.keyboardCover) private var keyboardCover
    /// The reply field's least height at the default text size, two touch
    /// targets; it grows with the text size (#392), and is never lower.
    @ScaledMetric(relativeTo: .body) private var fieldHeight: CGFloat = 88
    /// What stays together over the keyboard, as tall as it is laid out.
    @State private var part = DraftPart()

    var body: some View {
        VStack(alignment: .leading, spacing: theme.innerGap * 2) {
            switch card.kind {
            case .open(let offer):
                heading(offer.labelText, ReplyScreen.ageLine(minted: offer.mintedAt, now: now))
                header(ReplyScreen.contextHeader)
                switch offer.contextState {
                case .suppressed:
                    CaptionLine(line: ReplyScreen.suppressedLine)
                case .cut:
                    CaptionLine(line: ReplyScreen.cutLine)
                    marked(offer.contextText, muted: muted)
                case .shown:
                    marked(offer.contextText, muted: muted)
                }
                if let composer = card.composer {
                    draft(composer)
                }
            case .ended(let ended):
                heading(ended.labelText, ReplyScreen.endedAgeLine(minted: ended.mintedAt, now: now))
            }
            Group {
                if let write = ReplyScreen.drawnWriteLine(card) {
                    CaptionLine(line: write, confirmation: ReplyScreen.confirmationSymbol(card.write))
                }
                if let status = card.status {
                    CaptionLine(line: ReplyScreen.statusLine(status), confirmation: ReplyScreen.confirmationSymbol(status))
                }
                if ReplyScreen.isOutOfTime(card) {
                    CaptionLine(line: ReplyScreen.timeOverLine)
                }
                if card.draftUnsent {
                    CaptionLine(line: ReplyScreen.draftUnsentLine)
                }
            }
            .outcomeLines()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themedCard(castsShadow: !muted)
    }

    private var muted: Bool { ReplyScreen.mutesCard(card) }

    /// Which session the offer is of, a heading, and when it was offered.
    @ViewBuilder private func heading(_ label: String, _ age: String) -> some View {
        Text(verbatim: label.isEmpty ? ReplyScreen.noLabel : label)
            .font(theme.metaFont)
            .foregroundStyle(muted ? theme.inkSecondary : theme.ink)
            .accessibilityAddTraits(.isHeader)
        Text(verbatim: age)
            .font(theme.detailFont)
            .foregroundStyle(theme.inkSecondary)
    }

    /// The draft's field, its preview (the same bytes, marked) and the rule's
    /// verdict, their height measured with the draft they are drawn from; and
    /// Send, on only while the board says a reply can go and no keyboard may
    /// stand over the page (#415), and behind the gate for this card and this
    /// draft (#422). Where this phone cannot send, the line that says so stands
    /// in Send's place in no less than Send's least height: the touch target
    /// and the space over and under it of `RequestButtonFace`.
    ///
    /// Send carries the biometric's glyph beside its words (#446), laid out by
    /// the button's face; VoiceOver reads the words alone. Under Send, and only
    /// where Send is drawn, a warning in the last minute before the offer's end,
    /// by the open prompt's own rounding: this card is open only until that end,
    /// which ends the line too. Nothing counts down.
    @ViewBuilder private func draft(_ composer: ReplyComposer) -> some View {
        header(ReplyScreen.draftHeader)
        VStack(alignment: .leading, spacing: theme.innerGap * 2) { written(composer) }
            .environment(\.draftPart, part)
            .onGeometryChange(for: DraftPart.Measure.self) { [text = composer.text] three in
                DraftPart.Measure(height: three.size.height, draft: text)
            } action: { part.measure = $0 }
        if composer.isFrozen {
            CaptionLine(line: ReplyScreen.frozenLine)
                .outcomeLines()
        }
        if case .available(let kind) = biometry {
            GatedButton(target: card.slot, bytes: composer.bytes, terms: terms, action: { send(card.slot) }) {
                Label {
                    Text(verbatim: ReplyScreen.sendTitle(kind, again: composer.isFrozen))
                } icon: {
                    Image(systemName: kind.symbol)
                }
            }
            .buttonStyle(RequestButtonStyle(emphasis: .accent))
            .disabled(!card.canSend)
            .disabled(keyboardCover?.isUp != false)
            if case .open(let offer) = card.kind, RequestStatus.minutesLeft(until: offer.expiresAt, now: now) < 1 {
                CaptionLine(line: ReplyScreen.lastMinuteLine)
                    .outcomeLines()
            }
        } else {
            CaptionLine(line: ReplyScreen.unavailableLine(biometry.kind))
                .frame(minHeight: theme.minTouchTarget)
                .padding(.vertical, theme.innerGap)
        }
    }

    /// The field, the preview and the verdict: what stays together over the
    /// keyboard (`DraftPart`). The preview's header is drawn and read with the
    /// preview (#446). For an empty draft neither is, and the header's place is
    /// kept, so the first character moves nothing by it.
    @ViewBuilder private func written(_ composer: ReplyComposer) -> some View {
        ReplyTextInput(text: composer.text, editable: !composer.isFrozen, ink: theme.ink, changed: { edit(card.slot, $0) })
            .accessibilityLabel(Text(verbatim: ReplyScreen.draftHeader))
            .frame(minHeight: max(theme.minTouchTarget * 2, fieldHeight))
            .background { ThemedSurface(fill: theme.surface, cornerRadius: theme.cornerRadius, castsShadow: false) }
        header(ReplyScreen.previewHeader)
            .opacity(composer.text.isEmpty ? 0 : 1)
            .accessibilityHidden(composer.text.isEmpty)
        if !composer.text.isEmpty {
            marked(composer.text)
        }
        CaptionLine(line: ReplyScreen.verdictLine(composer.verdict))
    }

    /// `text` with its whitespace marked, in the ink unless `muted` (a
    /// finished card's message); VoiceOver reads it plain, without the marks,
    /// and an empty one is no element.
    private func marked(_ text: String, muted: Bool = false) -> some View {
        InputDrawing(input: text, muted: muted).equatable()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: text))
            .accessibilityHidden(text.isEmpty)
    }

    private func header(_ words: String) -> some View {
        Text(verbatim: words)
            .font(theme.shelfFont)
            .foregroundStyle(theme.inkSecondary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The draft's field (#362): a plain UIKit text view with every input trait
/// that would change what is typed turned off (`configure`): no
/// autocorrection, no autocapitalisation, no smart quotes, no smart dashes,
/// no smart insert and delete, no spell checking, and (#368) no Writing
/// Tools and no inline prediction. It holds plain text only, and hands every
/// change on as typed.
///
/// Its height is its row's: a longer reply scrolls inside it, so the line
/// being typed stays in the field. The field itself is brought above the
/// keyboard (#392, `target`), with the preview and the verdict under it where
/// the three fit (#415): as the keyboard comes up, and as the reply is typed
/// and what is under the field grows with it, if the line being typed or the
/// verdict has left the screen; only while it has the focus, and without
/// animation under Reduce Motion or over more than one page. Over the page, the
/// keyboard's own row is where the page ends: what fits and what is in sight
/// are judged above that row's upper edge.
///
/// While it can be typed in, the keyboard's own row with Done stands over the
/// keyboard, and the page is told as its editing begins and ends (#415). A
/// frozen draft's field has no row and tells nothing. Once a field has left
/// the page its row is hidden, and one that left without the focus can be
/// neither typed in nor selected (#449).
struct ReplyTextInput: UIViewRepresentable {
    let text: String
    let editable: Bool
    let ink: Color
    let changed: (String) -> Void

    /// The field's input traits, each off; one element for VoiceOver, read
    /// only too (a frozen draft), so its name is read with its text; as much
    /// room beside the text as a card has; and the text laid out whole, so
    /// that the height the field scrolls over is the text's own, down to the
    /// line being typed, and no estimate (#439). The system documents that it
    /// fills a container from the top where that is no plain rectangle, so this
    /// one has a hole: a point wide and high, far under any reply within its
    /// limits. An empty path is not enough: iOS 27.3 takes it for none.
    static func configure(_ view: UITextView) {
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.spellCheckingType = .no
        view.writingToolsBehavior = .none
        view.inlinePredictionType = .no
        view.isAccessibilityElement = true
        let theme = ThemeID.fallback.theme
        view.textContainer.lineFragmentPadding = 0
        view.textContainer.exclusionPaths = [UIBezierPath(rect: CGRect(x: 0, y: 1_000_000, width: 1, height: 1))]
        view.textContainerInset = UIEdgeInsets(top: theme.innerGap, left: theme.rowPadding, bottom: theme.innerGap, right: theme.rowPadding)
    }

    /// What the page scrolls into its `visible` part, all in the page's
    /// coordinates; nil when nothing has to move. The `field` and all that is
    /// under it down to the verdict, `part` high from the field's top (none
    /// where it is not known), with `margin` above and below. Where that is
    /// taller than the visible part, the first of these that fits: from the
    /// `line` being typed down to the verdict, which takes the whole preview
    /// with it; the whole field; that line alone. While the reply is being
    /// typed (`typing`), nothing moves as long as that line is visible, and
    /// the verdict with it where both fit. The line is read as within the
    /// field, which scrolls its own text to it.
    nonisolated static func target(field: CGRect, line: CGRect, part: CGFloat = 0, visible: CGRect, margin: CGFloat, typing: Bool) -> CGRect? {
        func shown(_ rect: CGRect) -> Bool { rect.minY >= visible.minY && rect.maxY <= visible.maxY }
        func fits(_ rect: CGRect) -> Bool { rect.height <= visible.height }
        var typed = line.isNull || line.isInfinite ? field : line
        typed.origin.y = max(field.minY, min(typed.minY, field.maxY - typed.height))
        typed = typed.insetBy(dx: 0, dy: -margin)
        let whole = field.insetBy(dx: 0, dy: -margin)
        var toVerdict = whole
        toVerdict.size.height = max(whole.height, part + margin * 2)
        var typedToVerdict = typed
        typedToVerdict.size.height = toVerdict.maxY - typed.minY
        if typing && shown(part > 0 && fits(typedToVerdict) ? typedToVerdict : typed) { return nil }
        let wanted = part > 0 ? [toVerdict, typedToVerdict, whole] : [whole]
        let target = wanted.first(where: fits) ?? typed
        return shown(target) ? nil : target
    }

    /// What the page shows over the keyboard, and `past`: how far under the
    /// upper edge of the keyboard's own row (`row`, in the page's coordinates)
    /// the page's inset has the page end, less than nought where it ends
    /// above. Where a row stands over the page, what the page shows ends at
    /// that edge. With no row, or one whose upper edge is at or under the
    /// page's lower edge, it ends where the inset says and `past` is nought.
    nonisolated static func space(page: CGRect, shown: CGRect, row: CGFloat?) -> (visible: CGRect, past: CGFloat) {
        guard let row else { return (shown, 0) }
        let past = row < page.maxY ? shown.maxY - row : 0
        var visible = shown
        visible.size.height = max(0, shown.height - past)
        return (visible, past)
    }

    /// What the system's scroll is asked for so that `target` comes to stand
    /// in what the page shows: as much more below as the inset ends `past` the
    /// row, never less than one point high.
    nonisolated static func asked(_ target: CGRect, past: CGFloat) -> CGRect {
        var asked = target
        asked.size.height = max(1, target.height + past)
        return asked
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        Self.configure(view)
        view.font = UIFont.preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.backgroundColor = .clear
        view.delegate = context.coordinator
        if editable { view.inputAccessoryView = KeyboardDoneBar(for: view, theme: context.environment.theme) }
        context.coordinator.followKeyboard(for: view)
        return view
    }

    /// The ink is written on the whole text, so the system drops the layout of
    /// all of it, at every update and so after every key. Left to itself it
    /// then places the lines shown by an estimate of the height of those above
    /// them; so the whole text is laid out here, before it is drawn (#439).
    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.changed = changed
        context.coordinator.margin = context.environment.theme.rowGap
        context.coordinator.reduceMotion = context.environment.accessibilityReduceMotion
        context.coordinator.cover = context.environment.keyboardCover
        context.coordinator.part = context.environment.draftPart
        if view.text != text { view.text = text }
        view.isEditable = editable
        view.textColor = UIColor(ink)
        if let layout = view.textLayoutManager { layout.ensureLayout(for: layout.documentRange) }
    }

    static func dismantleUIView(_ view: UITextView, coordinator: Coordinator) {
        coordinator.stopFollowingKeyboard()
        coordinator.cover?.ends(view)
        view.inputAccessoryView?.isHidden = true
        if !view.isFirstResponder {
            view.isEditable = false
            view.isSelectable = false
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(changed: changed)
    }

    /// Hands each change on, as typed, keeps the field above the keyboard,
    /// and tells the page as its editing begins and ends.
    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var changed: (String) -> Void
        /// The space kept around the field: the theme's, between cards.
        var margin: CGFloat = 0
        var reduceMotion = false
        /// The page's own (#415); this field's removal is told to it too.
        var cover: KeyboardCover?
        /// What stays together over the keyboard with the field.
        var part: DraftPart?
        /// Held from the field's making to its removal, never longer.
        private var keyboard: AnyCancellable?

        init(changed: @escaping (String) -> Void) {
            self.changed = changed
        }

        func textViewDidChange(_ textView: UITextView) {
            changed(textView.text ?? "")
            reveal(textView, typing: true)
        }

        /// While the field is edited, what is under it is followed as it grows
        /// (a preview with a line more, a verdict that wraps): a turn of the
        /// main queue later, once the page has it.
        func textViewDidBeginEditing(_ textView: UITextView) {
            if textView.isEditable { cover?.begins(textView) }
            part?.grown = { [weak self, weak textView] in
                DispatchQueue.main.async {
                    guard let self, let textView else { return }
                    self.reveal(textView, typing: true)
                }
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            cover?.ends(textView)
            part?.grown = nil
        }

        /// The system says so each time the keyboard has come up, and again
        /// as the focus moves to another field under it or as a taller
        /// keyboard takes its place. The page learns the new height only
        /// after that, so it is moved one turn of the main queue later; a
        /// field removed by then moves nothing.
        func followKeyboard(for view: UITextView, center: NotificationCenter = .default) {
            keyboard = center.publisher(for: UIResponder.keyboardDidShowNotification).receive(on: DispatchQueue.main)
                .sink { [weak self, weak view] _ in
                    guard let self, let view else { return }
                    self.reveal(view, typing: false)
                }
        }

        func stopFollowingKeyboard() {
            keyboard?.cancel()
            keyboard = nil
        }

        /// Scrolls the page to `target`, while the field has the focus: in one
        /// step under Reduce Motion, and where the page has further to go than
        /// it shows. The system's scroll goes by the page's inset, so it is
        /// asked for as much more than the target as that inset ends under the
        /// row.
        private func reveal(_ view: UITextView, typing: Bool) {
            guard view.isFirstResponder else { return }
            var parent = view.superview
            while let next = parent, !(next is UIScrollView) { parent = next.superview }
            guard let page = parent as? UIScrollView else { return }
            let caret = view.selectedTextRange.map { view.caretRect(for: $0.end) } ?? view.bounds
            let shown = page.bounds.inset(by: page.adjustedContentInset)
            var edge: CGFloat?
            if let row = view.inputAccessoryView, let screen = row.window?.screen {
                edge = page.convert(row.convert(row.bounds, to: screen.coordinateSpace), from: screen.coordinateSpace).minY
            }
            let (visible, past) = ReplyTextInput.space(page: page.bounds, shown: shown, row: edge)
            guard var target = ReplyTextInput.target(field: view.convert(view.bounds, to: page), line: view.convert(caret, to: page),
                                                     part: part?.height ?? 0, visible: visible, margin: margin, typing: typing) else { return }
            let isFar = max(visible.minY - target.minY, target.maxY - visible.maxY) > page.bounds.height
            target = ReplyTextInput.asked(target, past: past)
            page.scrollRectToVisible(target, animated: !reduceMotion && !isFar)
        }
    }
}
