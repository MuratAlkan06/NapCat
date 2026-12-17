import SwiftUI
import UIKit

/// The reply screen's root (#362), the whole screen of a `-NapCatReply`
/// launch: the fixture board's offers, redrawn at each minute and as an
/// offer ends. The live board opens in `ReplySheet` instead (#368). Design:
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

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.theme) private var theme
    /// The moment the screen is drawn for, kept current by the clock.
    @State private var now: Date

    init(board: ReplyBoard, clock: SheetClock = .system) {
        self.board = board
        self.clock = clock
        _now = State(initialValue: clock.now())
    }

    var body: some View {
        NavigationStack {
            ReplyScreen(cards: board.cards(at: now), now: now, biometry: board.biometry,
                        edit: { slot, text in board.edit(slot, text: text) },
                        send: { slot in Task { await board.send(slot) } })
                .refreshable { await board.refresh() }
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(verbatim: ReplyScreen.title)
                            .font(theme.metaFont)
                            .foregroundStyle(theme.ink)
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
/// redrawn at each minute and as an offer ends, with Done. The main screen
/// reads the board (`ReceiverRoot`: at launch, on every return to the
/// foreground, on a pull, as the Replies switch changes, as Settings or the
/// launch's pairing sheet closes, and as the pairing changes) and drops what
/// it verified as the app enters the background; a pull here reads it too.
/// It runs no check itself, as `ReplyRoot`.
struct ReplySheet: View {
    nonisolated static let done = "Done"

    let board: ReplyBoard
    let clock: SheetClock

    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    /// The moment the screen is drawn for, kept current by the clock.
    @State private var now: Date

    init(board: ReplyBoard, clock: SheetClock = .system) {
        self.board = board
        self.clock = clock
        _now = State(initialValue: clock.now())
    }

    var body: some View {
        NavigationStack {
            ReplyScreen(cards: board.cards(at: now), now: now, biometry: board.biometry,
                        edit: { slot, text in board.edit(slot, text: text) },
                        send: { slot in Task { await board.send(slot) } })
                .refreshable { await board.refresh() }
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(verbatim: ReplyScreen.title)
                            .font(theme.metaFont)
                            .foregroundStyle(theme.ink)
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
/// its preview (the same bytes, marked), the rule's verdict in fixed words
/// and Send; then where the reply stands, and what became of the offer.
/// Every word reaches the screen as a stored string, through
/// `Text(verbatim:)` or the mark drawing: nothing is read as markup, a link
/// or a data pattern (lint-locked). Words are stand-ins until the UI pass.
struct ReplyScreen: View {
    nonisolated static let title = "Replies"
    nonisolated static let emptyLine = "No reply is open."
    nonisolated static let noLabel = "No project label"
    nonisolated static let contextHeader = "Claude's last message"
    nonisolated static let cutLine = "Cut — only its end is shown"
    nonisolated static let suppressedLine = "Not shown"
    nonisolated static let draftHeader = "Your reply"
    nonisolated static let previewHeader = "Preview — exactly what is sent"
    nonisolated static let frozenLine = "iCloud did not confirm it — only this same reply can be sent again"

    /// How long ago the offer was minted, from its signed `minted`.
    nonisolated static func ageLine(minted: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(minted) / 60)
        return minutes < 1 ? "Idle — offered just now" : "Idle — offered \(minutes) min ago"
    }

    nonisolated static func verdictLine(_ verdict: ReplyComposer.Verdict) -> String {
        switch verdict {
        case .ready: "Ready to send"
        case .empty: "Type a reply"
        case .tooLong: "Too long — at most 2,000 characters and 40 lines"
        case .refusedCharacter: "Holds a character a reply can't carry"
        case .leadingSymbol: "A reply can't start with / ! # or &"
        case .notText: "Not text"
        }
    }

    nonisolated static func sendTitle(_ kind: BiometryKind, again: Bool) -> String {
        again ? "Send again with \(kind.name)" : "Send with \(kind.name)"
    }

    nonisolated static func unavailableLine(_ kind: BiometryKind?) -> String {
        guard let kind else { return "Unavailable — this phone can't confirm a reply with biometrics" }
        return "Unavailable — sending needs \(kind.name) turned on"
    }

    /// Where this phone's reply stands; nil before any send.
    nonisolated static func writeLine(_ write: ReplyWrite) -> String? {
        switch write {
        case .none: nil
        case .confirming: "Confirming…"
        case .sending: "Sending…"
        case .sent: "Sent"
        case .notConfirmed: "Not sent — not confirmed"
        case .unsigned: "Not sent — the paired key signed nothing"
        case .unsent: "Not sent — nothing was saved"
        case .mayHaveLanded: "Not confirmed by iCloud"
        }
    }

    /// What became of the offer: the seven words, and one for a status that
    /// names a reply this phone did not send.
    nonisolated static func statusWord(_ word: ReplyStatusWord) -> String {
        switch word {
        case .delivered: "Delivered"
        case .sentNotConfirmed: "Sent, not confirmed"
        case .notDelivered: "Not delivered"
        case .answeredAtMac: "Answered at the Mac"
        case .expired: "Expired"
        case .refused: "Refused"
        case .withdrawn: "Withdrawn"
        case .ended: "Ended"
        }
    }

    let cards: [ReplyCard]
    let now: Date
    let biometry: BiometricAvailability
    let edit: ([UInt8], String) -> Void
    let send: ([UInt8]) -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.rowGap) {
                if cards.isEmpty {
                    Text(verbatim: Self.emptyLine)
                        .font(theme.detailFont)
                        .foregroundStyle(theme.inkSecondary)
                }
                ForEach(cards) { card in
                    ReplyCardView(card: card, now: now, biometry: biometry, edit: edit, send: send)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, theme.margin)
            .padding(.vertical, theme.rowGap)
        }
        .background(theme.ground.ignoresSafeArea())
    }
}

/// One offer's card.
private struct ReplyCardView: View {
    let card: ReplyCard
    let now: Date
    let biometry: BiometricAvailability
    let edit: ([UInt8], String) -> Void
    let send: ([UInt8]) -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.innerGap * 2) {
            if let offer = card.offer {
                Text(verbatim: offer.label.isEmpty ? ReplyScreen.noLabel : offer.labelText)
                    .font(theme.metaFont)
                    .foregroundStyle(theme.ink)
                Text(verbatim: ReplyScreen.ageLine(minted: offer.mintedAt, now: now))
                    .font(theme.detailFont)
                    .foregroundStyle(theme.inkSecondary)
                header(ReplyScreen.contextHeader)
                switch offer.contextState {
                case .suppressed:
                    line(ReplyScreen.suppressedLine)
                case .cut:
                    line(ReplyScreen.cutLine)
                    InputDrawing(input: offer.contextText, muted: false).equatable()
                case .shown:
                    InputDrawing(input: offer.contextText, muted: false).equatable()
                }
            }
            if let composer = card.composer {
                draft(composer)
            }
            if let write = ReplyScreen.writeLine(card.write) {
                line(write)
            }
            if let status = card.status {
                Text(verbatim: ReplyScreen.statusWord(status))
                    .font(theme.metaFont)
                    .foregroundStyle(theme.ink)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themedCard()
    }

    /// The draft's field, its preview (the same bytes, marked), the rule's
    /// verdict and Send, on only while the board says a reply can go.
    @ViewBuilder private func draft(_ composer: ReplyComposer) -> some View {
        header(ReplyScreen.draftHeader)
        ReplyTextInput(text: composer.text, editable: !composer.isFrozen, ink: theme.ink, changed: { edit(card.slot, $0) })
            .frame(minHeight: theme.minTouchTarget * 2)
            .background { ThemedSurface(fill: theme.surface, cornerRadius: theme.cornerRadius, castsShadow: false) }
        header(ReplyScreen.previewHeader)
        InputDrawing(input: composer.text, muted: false).equatable()
        line(ReplyScreen.verdictLine(composer.verdict))
        if composer.isFrozen {
            line(ReplyScreen.frozenLine)
        }
        if case .available(let kind) = biometry {
            Button(action: { send(card.slot) }) {
                Text(verbatim: ReplyScreen.sendTitle(kind, again: composer.isFrozen))
            }
            .buttonStyle(RequestButtonStyle(emphasis: .accent))
            .disabled(!card.canSend)
        } else {
            line(ReplyScreen.unavailableLine(biometry.kind))
        }
    }

    private func header(_ words: String) -> some View {
        Text(verbatim: words)
            .font(theme.sectionFont)
            .textCase(.uppercase)
            .foregroundStyle(theme.inkSecondary)
    }

    private func line(_ words: String) -> some View {
        Text(verbatim: words)
            .font(theme.detailFont)
            .foregroundStyle(theme.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The draft's field (#362): a plain UIKit text view with every input trait
/// that would change what is typed turned off (`configure`): no
/// autocorrection, no autocapitalisation, no smart quotes, no smart dashes,
/// no smart insert and delete, no spell checking, and (#368) no Writing
/// Tools and no inline prediction. It holds plain text only, and hands every
/// change on as typed.
struct ReplyTextInput: UIViewRepresentable {
    let text: String
    let editable: Bool
    let ink: Color
    let changed: (String) -> Void

    /// The field's input traits, each off.
    static func configure(_ view: UITextView) {
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.spellCheckingType = .no
        view.writingToolsBehavior = .none
        view.inlinePredictionType = .no
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        Self.configure(view)
        view.font = UIFont.preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.backgroundColor = .clear
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.changed = changed
        if view.text != text { view.text = text }
        view.isEditable = editable
        view.textColor = UIColor(ink)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(changed: changed)
    }

    /// Hands each change on, as typed.
    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var changed: (String) -> Void

        init(changed: @escaping (String) -> Void) {
            self.changed = changed
        }

        func textViewDidChange(_ textView: UITextView) {
            changed(textView.text ?? "")
        }
    }
}
