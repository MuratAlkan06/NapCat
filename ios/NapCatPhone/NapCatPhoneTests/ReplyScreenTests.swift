import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// F4.1 replies on the phone (#362): the reply screen. SwiftUI cannot be
/// driven headlessly, so the field's input traits are asserted on the view
/// as configured, the words as values, and the drawing as the request
/// screen's mark drawing over the same bytes (`ReplyStructureTests` locks
/// the composition). Words are stand-ins until the UI pass.
@MainActor
@Suite struct ReplyScreenTests {
    /// The draft's field runs with every trait that would change what is
    /// typed turned off.
    @Test func theInputTraitsAreOff() {
        let view = UITextView()
        #expect(view.smartQuotesType != .no || view.autocorrectionType != .no, "vacuity: the defaults are not all off")
        ReplyTextInput.configure(view)
        #expect(view.autocorrectionType == .no)
        #expect(view.autocapitalizationType == UITextAutocapitalizationType.none)
        #expect(view.smartQuotesType == .no)
        #expect(view.smartDashesType == .no)
        #expect(view.smartInsertDeleteType == .no)
        #expect(view.spellCheckingType == .no)
    }

    /// The field is one element for VoiceOver, read only too: a frozen
    /// draft's field is still read by its name (`ReplyStructureTests` locks
    /// the name).
    @Test func theReadOnlyFieldIsOneElement() {
        let view = UITextView()
        view.isEditable = false
        #expect(!view.isAccessibilityElement, "vacuity: a read-only text view is not one element by itself")
        ReplyTextInput.configure(view)
        #expect(view.isAccessibilityElement)
    }

    /// The field hands each change on as typed, and holds what it is given.
    @Test func theFieldHandsOnWhatIsTyped() {
        var typed: [String] = []
        let input = ReplyTextInput(text: "", editable: true, ink: ThemeID.fallback.theme.ink, changed: { typed.append($0) })
        let coordinator = input.makeCoordinator()
        let view = UITextView()
        view.text = "  -- \"quoted\"  "
        coordinator.textViewDidChange(view)
        #expect(typed == ["  -- \"quoted\"  "])
    }

    /// The preview is the request screen's drawing of the draft's own
    /// bytes: it stands for exactly them, every space and line break marked.
    @Test func thePreviewDrawsTheDraftsBytes() {
        for text in ["  two  spaces ", "line\nbreak", "tab\there", "caf\u{E9}", "cafe\u{301}"] {
            var composer = ReplyComposer()
            composer.edit(text)
            let segments = VisibleWhitespace.segments(composer.text)
            #expect(VisibleWhitespace.source(of: segments) == text && Array(composer.text.utf8) == composer.bytes, "\(text.debugDescription)")
        }
    }

    /// The seven status words of the design, and one for a status that
    /// names a reply this phone did not send.
    @Test func theStatusWordsAreTheDesigns() {
        let words: [String] = ReplyStatusWord.allCases.map { ReplyScreen.statusLine($0).text }
        #expect(words == ["Delivered", "Sent, not confirmed", "Not delivered", "Answered at the Mac", "Expired", "Refused", "Withdrawn", "Ended"])
        #expect(Set(words).count == words.count)
    }

    /// Every write state but none has a line, each its own; every verdict
    /// its own words; Send names the biometric.
    @Test func everyStateHasItsOwnWords() {
        let writes: [ReplyWrite] = ReplyWrite.allCases.filter { $0 != .none }
        let lines: [String] = writes.compactMap { ReplyScreen.writeLine($0)?.text }
        #expect(lines.count == writes.count && Set(lines).count == lines.count && ReplyScreen.writeLine(.none) == nil)
        let verdicts: [String] = ReplyComposer.Verdict.allCases.map { ReplyScreen.verdictLine($0).text }
        #expect(Set(verdicts).count == ReplyComposer.Verdict.allCases.count)
        #expect(ReplyScreen.sendTitle(.faceID, again: false) == "Send with Face ID")
        #expect(ReplyScreen.sendTitle(.touchID, again: true) == "Send again with Touch ID")
        #expect(ReplyScreen.unavailableLine(nil) != ReplyScreen.unavailableLine(.faceID))
    }

    /// Every status line's severity (#381), over every case of each set, in
    /// the order declared: a new case fails here until it has its own. What
    /// is under way or went well is plain; an offer that ended another way
    /// is a note; what the owner can put right, or iCloud left unconfirmed,
    /// is a warning; a reply that failed is an error.
    @Test func everyStatusLineHasItsSeverity() {
        let writes: [PhoneSeverity?] = ReplyWrite.allCases.map { ReplyScreen.writeLine($0)?.severity }
        #expect(writes == [nil, .nominal, .nominal, .nominal, .warning, .error, .error, .warning])
        let statuses: [PhoneSeverity] = ReplyStatusWord.allCases.map { ReplyScreen.statusLine($0).severity }
        #expect(statuses == [.nominal, .warning, .error, .info, .info, .error, .info, .info])
        let verdicts: [PhoneSeverity] = ReplyComposer.Verdict.allCases.map { ReplyScreen.verdictLine($0).severity }
        #expect(verdicts == [.nominal, .nominal, .warning, .warning, .warning, .warning])
        let kinds: [BiometryKind?] = [nil] + BiometryKind.allCases
        #expect(kinds.allSatisfy { ReplyScreen.unavailableLine($0).severity == .warning })
        let fixed: [PhoneLine] = [ReplyScreen.emptyLine, ReplyScreen.cutLine, ReplyScreen.suppressedLine, ReplyScreen.frozenLine]
        #expect(fixed.map(\.severity) == [.nominal, .info, .info, .warning])
    }

    /// A good outcome is drawn as one: Sent and Delivered alone carry the
    /// request screen's glyph for Sent, and none of them a severity's, so
    /// they stay calm and VoiceOver reads their words alone.
    @Test func onlyAGoodOutcomeIsAConfirmation() {
        let writes: [ReplyWrite] = ReplyWrite.allCases.filter { ReplyScreen.confirmationSymbol($0) != nil }
        #expect(writes == [.sent])
        let statuses: [ReplyStatusWord] = ReplyStatusWord.allCases.filter { ReplyScreen.confirmationSymbol($0) != nil }
        #expect(statuses == [.delivered])
        #expect(ReplyScreen.confirmationSymbol(ReplyWrite.sent) == PendingRequestScreen.sentSymbol)
        #expect(ReplyScreen.confirmationSymbol(ReplyStatusWord.delivered) == PendingRequestScreen.sentSymbol)
        let lines: [PhoneLine?] = [ReplyScreen.writeLine(.sent), ReplyScreen.statusLine(.delivered)]
        #expect(lines.map { $0?.severity.symbol } == [nil, nil] && lines.map { $0?.spoken } == ["Sent", "Delivered"])
    }

    /// Each severity's glyph, a good outcome's, and the caption's words in
    /// either ink reach 4.5:1 on a card and on the ground, in every palette,
    /// light and dark.
    @Test(arguments: PaletteID.allCases, PaletteLint.schemes)
    func everySeverityReadsOnTheCard(_ palette: PaletteID, _ scheme: ColorScheme) {
        let theme = ThemeID.fallback.theme(palette: palette)
        for background in [theme.surface, theme.ground] {
            let behind = PaletteLint.SRGB(background, scheme)
            for ink in PhoneSeverity.allCases.map({ theme.tint(for: $0) }) + [theme.inkSecondary, theme.ink, theme.accent] {
                let ratio: Double = PaletteLint.contrast(PaletteLint.SRGB(ink, scheme), behind)
                #expect(ratio >= PaletteLint.textMinimum, "\(palette) \(scheme): \(PaletteLint.ratio(ratio))")
            }
        }
    }

    static func card(_ id: String = "a", write: ReplyWrite = .none, status: ReplyStatusWord? = nil, composer: ReplyComposer? = nil) -> ReplyCard {
        ReplyCard(id: id, slot: ReplyWorld.slot, offer: nil, composer: composer, canSend: false, write: write, status: status)
    }

    /// An unconfirmed send is warned of once: while the draft is frozen its
    /// own warning says so and the lower line is not drawn; VoiceOver still
    /// hears it. Every other state keeps its line, over a frozen draft too:
    /// a second send that fails is still shown.
    @Test func anUnconfirmedSendWarnsOnce() {
        var frozen = ReplyComposer()
        frozen.edit("yes")
        let typed: ReplyComposer = frozen
        frozen.freeze()
        for write in ReplyWrite.allCases {
            let line: PhoneLine? = ReplyScreen.writeLine(write)
            #expect(ReplyScreen.drawnWriteLine(Self.card(write: write)) == line, "\(write)")
            #expect(ReplyScreen.drawnWriteLine(Self.card(write: write, composer: typed)) == line, "\(write)")
            let drawn: PhoneLine? = ReplyScreen.drawnWriteLine(Self.card(write: write, composer: frozen))
            #expect(drawn == (write == .mayHaveLanded ? nil : line), "\(write)")
        }
        #expect(ReplyScreen.frozenLine.severity == .warning)
        let unconfirmed: [ReplyCard] = [Self.card(write: .mayHaveLanded, composer: frozen)]
        #expect(ReplyScreen.announcement(from: [Self.card(write: .sending)], to: unconfirmed) == "Warning: Not confirmed by iCloud")
    }

    /// Through the board: a send iCloud does not confirm freezes the draft,
    /// so its card draws the draft's warning and no lower line.
    @Test func aSendLeftUnconfirmedDrawsOneWarning() async throws {
        let (board, clock) = FixtureRepliesTests.board(.saveUnconfirmed)
        await board.refresh()
        let slot = try #require(board.cards(at: clock.now).first?.slot)
        board.edit(slot, text: "Run the tests again, please.")
        await board.send(slot)
        let card = try #require(board.cards(at: clock.now).first)
        #expect(card.write == .mayHaveLanded && card.composer?.isFrozen == true)
        #expect(ReplyScreen.drawnWriteLine(card) == nil && ReplyScreen.outcome(card) == ReplyScreen.writeLine(.mayHaveLanded))
    }

    /// VoiceOver hears each outcome as it comes, its severity first: every
    /// end of a send and every status, and nothing before a send or while
    /// one is under way.
    @Test func eachOutcomeIsAnnouncedWithItsSeverity() {
        let writes: [String?] = ReplyWrite.allCases.map { ReplyScreen.announcement(from: [Self.card()], to: [Self.card(write: $0)]) }
        #expect(writes == [nil, nil, nil, "Sent", "Warning: Not sent — not confirmed", "Error: Not sent — the paired key signed nothing",
                           "Error: Not sent — nothing was saved", "Warning: Not confirmed by iCloud"])
        let statuses: [String?] = ReplyStatusWord.allCases.map { ReplyScreen.announcement(from: [Self.card(write: .sent)], to: [Self.card(status: $0)]) }
        #expect(statuses == ["Delivered", "Warning: Sent, not confirmed", "Error: Not delivered", "Note: Answered at the Mac", "Note: Expired",
                             "Error: Refused", "Note: Withdrawn", "Note: Ended"])
    }

    /// An outcome already heard is not said again while its card stays; a
    /// second send that ends the same way is; cards that change together are
    /// said together; and a card that leaves says nothing.
    @Test func anOutcomeIsAnnouncedOnceForEachChange() {
        let failed: [ReplyCard] = [Self.card(write: .unsent)]
        #expect(ReplyScreen.announcement(from: failed, to: failed) == nil)
        #expect(ReplyScreen.announcement(from: failed, to: [Self.card(write: .confirming)]) == nil)
        #expect(ReplyScreen.announcement(from: [Self.card(write: .sending)], to: failed) == "Error: Not sent — nothing was saved")
        let sent: [ReplyCard] = [Self.card("a", write: .sent), Self.card("b", write: .sent), Self.card("c", write: .sent)]
        let ended: [ReplyCard] = [Self.card("b", status: .notDelivered), Self.card("a", write: .sent), Self.card("c", status: .delivered)]
        #expect(ReplyScreen.announcement(from: sent, to: ended) == "Error: Not delivered. Delivered")
        #expect(ReplyScreen.announcement(from: ended, to: []) == nil)
    }

    /// Through the board: a sent reply, then, with the app away in between
    /// (the board drops its cards), a status that it was not delivered.
    @Test func aStatusFoundOnReturningIsAnnounced() async throws {
        let (board, clock) = FixtureRepliesTests.board(.notDelivered)
        await board.refresh()
        let offered = board.cards(at: clock.now)
        #expect(ReplyScreen.announcement(from: [], to: offered) == nil, "an open offer is no outcome")
        let slot = try #require(offered.first?.slot)
        board.edit(slot, text: "Run the tests again, please.")
        await board.send(slot)
        let sent = board.cards(at: clock.now)
        #expect(ReplyScreen.announcement(from: offered, to: sent) == "Sent")
        board.enteredBackground()
        let away = board.cards(at: clock.now)
        #expect(away.isEmpty && ReplyScreen.announcement(from: sent, to: away) == nil)
        await board.refresh()
        #expect(ReplyScreen.announcement(from: away, to: board.cards(at: clock.now)) == "Error: Not delivered")
    }

    /// A card draws only what the board's verified values hold.
    @Test func aCardComesFromVerifiedValuesAlone() async throws {
        let world = try ReplyWorld()
        let board = ReplyBoardTests.board(world, source: ReplyBoardTests.Source(ReplyClaims(offers: [try world.offer()], statuses: [])))
        await board.refresh()
        let card = try #require(board.cards(at: world.clock.now).first)
        #expect(card.offer == (try world.verified(try world.offer())) && card.id == ReplyWire.name(of: .offer(slot: ReplyWorld.slot)))
        #expect(card.composer != nil && card.canSend == false && card.write == .none && card.status == nil, "an empty draft")
    }
}
