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
    /// AMENDED (#442, deliberate): the two that failed name the step that is
    /// always true (was: "Not delivered" and "Refused" alone).
    @Test func theStatusWordsAreTheDesigns() {
        let words: [String] = ReplyStatusWord.allCases.map { ReplyScreen.statusLine($0).text }
        let expected: [String] = ["Delivered", "Sent, not confirmed", "Not delivered — reply at your Mac", "Answered at the Mac", "Expired",
                                  "Refused — reply at your Mac", "Withdrawn", "Ended"]
        #expect(words == expected)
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
        // #442: words true for every cause, a lockout too.
        #expect(ReplyScreen.unavailableLine(.faceID).text == "Unavailable — sending needs Face ID")
        #expect(ReplyScreen.unavailableLine(.touchID).text == "Unavailable — sending needs Touch ID")
        #expect(ReplyScreen.unavailableLine(nil).text == "Unavailable — this iPhone can't confirm a reply with biometrics")
        // #446: words no other line of the screen has.
        #expect(ReplyScreen.lastMinuteLine.text == "Ending — under a minute left to send")
        #expect(!(lines + verdicts).contains(ReplyScreen.lastMinuteLine.text))
        // #452: so have the two of a card's end; the time's is no status's word.
        #expect(ReplyScreen.timeOverLine.text == "Time ran out on this iPhone")
        #expect(ReplyScreen.draftUnsentLine.text == "Your draft was not sent and is not kept")
        let statuses: [String] = ReplyStatusWord.allCases.map { ReplyScreen.statusLine($0).text }
        let others: [String] = lines + verdicts + statuses + [ReplyScreen.lastMinuteLine.text, ReplyScreen.frozenLine.text]
        #expect(!others.contains(ReplyScreen.timeOverLine.text) && !others.contains(ReplyScreen.draftUnsentLine.text))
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
        // #446: and the last minute's, a warning. #452: the time that ran out here
        // is a note, and the draft that was not sent a warning.
        let fixed: [PhoneLine] = [ReplyScreen.emptyLine, ReplyScreen.cutLine, ReplyScreen.suppressedLine, ReplyScreen.frozenLine, ReplyScreen.lastMinuteLine,
                                  ReplyScreen.timeOverLine, ReplyScreen.draftUnsentLine]
        let severities: [PhoneSeverity] = [.nominal, .info, .info, .warning, .warning, .info, .warning]
        #expect(fixed.map(\.severity) == severities)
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

    /// A verified offer for the cards built here.
    static let offer: VerifiedOffer = {
        guard let world = try? ReplyWorld(), let claim = try? world.offer(), let offer = try? world.verified(claim) else {
            preconditionFailure("the test Mac's own offer verifies")
        }
        return offer
    }()

    /// A moment inside that offer, minutes before its end.
    static let inside: Date = offer.mintedAt.addingTimeInterval(60)

    /// An open card.
    static func card(_ id: String = "a", write: ReplyWrite = .none, status: ReplyStatusWord? = nil, composer: ReplyComposer? = nil) -> ReplyCard {
        ReplyCard(id: id, slot: ReplyWorld.slot, kind: .open(offer), composer: composer, canSend: false, write: write, status: status)
    }

    /// The same offer's card once it has ended.
    static func endedCard(_ status: ReplyStatusWord) -> ReplyCard {
        ReplyCard(id: "a", slot: ReplyWorld.slot, kind: .ended(ReplyCard.Ended(offer)), composer: nil, canSend: false, write: .none, status: status)
    }

    /// The same offer's card as the board gives it past its end, or open with a
    /// status: with or without a draft left unsent (#452).
    static func finished(_ id: String = "a", isOpen: Bool = false, write: ReplyWrite = .none, status: ReplyStatusWord? = nil, draftUnsent: Bool = false)
        -> ReplyCard {
        ReplyCard(id: id, slot: ReplyWorld.slot, kind: isOpen ? .open(offer) : .ended(ReplyCard.Ended(offer)), composer: nil, canSend: false, write: write,
                  status: status, draftUnsent: draftUnsent)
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
        // AMENDED (#442, deliberate): the two failures' new words, as below (was:
        // "Error: Not delivered" and "Error: Refused").
        let expected: [String?] = ["Delivered", "Warning: Sent, not confirmed", "Error: Not delivered — reply at your Mac",
                                   "Note: Answered at the Mac", "Note: Expired", "Error: Refused — reply at your Mac", "Note: Withdrawn", "Note: Ended"]
        #expect(statuses == expected)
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
        #expect(ReplyScreen.announcement(from: sent, to: ended) == "Error: Not delivered — reply at your Mac. Delivered")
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
        #expect(ReplyScreen.announcement(from: away, to: board.cards(at: clock.now)) == "Error: Not delivered — reply at your Mac")
    }

    // MARK: A finished card looks finished (#442)

    /// A card is drawn as finished once no reply from here can go out for it:
    /// by a status, by a reply that is saved, or by its offer's end, each
    /// alone; and an open card with none of them is not, whatever else its
    /// reply came to.
    @Test func aCardNoReplyCanGoOutForIsFinished() {
        for word in ReplyStatusWord.allCases {
            #expect(ReplyScreen.mutesCard(Self.card(status: word)), "\(word)")
            #expect(ReplyScreen.mutesCard(Self.endedCard(word)), "\(word), past its end")
        }
        for write in ReplyWrite.allCases {
            #expect(ReplyScreen.mutesCard(Self.card(write: write)) == (write == .sent), "\(write)")
        }
        // Past its end with no status (#452): by its end alone.
        let over = ReplyCard(id: "a", slot: ReplyWorld.slot, kind: .ended(ReplyCard.Ended(Self.offer)), composer: nil, canSend: false, write: .none, status: nil)
        #expect(ReplyScreen.mutesCard(over))
    }

    /// Through the board: a card that holds a draft is never a finished one, so
    /// what is sent is never previewed in the quiet ink.
    @Test func aFinishedCardHoldsNoDraft() async throws {
        var finished = 0
        for state in FixtureReplyState.allCases {
            let (board, clock) = FixtureRepliesTests.board(state)
            @MainActor func look() {
                for card in board.cards(at: clock.now) where ReplyScreen.mutesCard(card) {
                    finished += 1
                    #expect(card.composer == nil && !card.canSend, "\(state)")
                }
            }
            await board.refresh()
            look()
            if let slot = board.cards(at: clock.now).first?.slot {
                board.edit(slot, text: "Run the tests again, please.")
                look()
                await board.send(slot)
                look()
                await board.refresh()
                look()
            }
        }
        #expect(finished > 0, "vacuity: a finished card")
    }

    /// On screen a finished card has no shadow, and its label and its message
    /// are in the secondary ink; an open one is raised, and both are in the ink.
    @Test func aFinishedCardIsDrawnFlatAndQuiet() async throws {
        func look(_ card: ReplyCard) async throws -> CardLook {
            try await CardLook.read(ReplyScreen(cards: [card], now: Self.offer.mintedAt.addingTimeInterval(60), biometry: .available(.faceID),
                                                waiting: 0, terms: Accessible.terms, edit: { _, _ in }, send: { _ in }))
        }
        let open = try await look(Self.card())
        #expect(open.shadow > 50 && open.ink > 50, "vacuity: \(open)")
        let (status, sent) = (try await look(Self.card(status: .expired)), try await look(Self.card(write: .sent)))
        #expect(status.shadow == 0 && sent.shadow == 0, "\(status) \(sent)")
        // What is left in the ink is the one line of what became of it.
        #expect(status.ink < open.ink && sent.ink < open.ink, "\(open) \(status) \(sent)")
    }

    /// A card draws only what the board's verified values hold.
    @Test func aCardComesFromVerifiedValuesAlone() async throws {
        let world = try ReplyWorld()
        let board = ReplyBoardTests.board(world, source: ReplyBoardTests.Source(ReplyClaims(offers: [try world.offer()], statuses: [])))
        await board.refresh()
        let card = try #require(board.cards(at: world.clock.now).first)
        let open: ReplyCard.Kind = .open(try world.verified(try world.offer()))
        #expect(card.kind == open && card.id == ReplyWire.name(of: .offer(slot: ReplyWorld.slot)))
        #expect(card.composer != nil && card.canSend == false && card.write == .none && card.status == nil, "an empty draft")
    }

    // MARK: An ended offer's card (#416)

    /// An ended offer's time line says when it was offered, and nothing of
    /// how the session stands now: the open card's words are not on it.
    @Test func anEndedOffersTimeLineSaysWhenItWasOffered() {
        let minted = Date(timeIntervalSince1970: 1_000)
        let ages: [TimeInterval] = [0, 59, 60, 180, 1_199]
        let lines: [String] = ages.map { ReplyScreen.endedAgeLine(minted: minted, now: minted.addingTimeInterval($0)) }
        #expect(lines == ["Offered just now", "Offered just now", "Offered 1 min ago", "Offered 3 min ago", "Offered 19 min ago"])
        #expect(ReplyScreen.ageLine(minted: minted, now: minted).hasPrefix("Idle"), "vacuity: the open card's words")
        #expect(lines.allSatisfy { !$0.contains("Idle") })
    }

    /// The length of each text on the reply screen with one card, drawn one
    /// second past the offer's end, from the top.
    static func drawnLengths(_ card: ReplyCard) async throws -> [Int] {
        let screen = ReplyScreen(cards: [card], now: offer.expiresAt.addingTimeInterval(1), biometry: .available(.faceID),
                                 waiting: 0, terms: Accessible.terms, edit: { _, _ in }, send: { _ in })
        let texts = try await TextProbe.live(screen, size: CGSize(width: 402, height: 874))
        return texts.map { ($0.lines.joined().max() ?? -1) + 1 }
    }

    /// On screen an ended card is its label, when it was offered and the word
    /// for what became of it: three texts whatever the word, and no more.
    @Test func anEndedCardDrawsItsLabelItsTimeAndItsWordAlone() async throws {
        for word in ReplyStatusWord.allCases {
            let texts: [String] = ["notes", "Offered 10 min ago", ReplyScreen.statusLine(word).text]
            let expected: [Int] = texts.map(\.utf16.count)
            let drawn: [Int] = try await Self.drawnLengths(Self.endedCard(word))
            #expect(drawn == expected, "\(word)")
        }
        let open: [Int] = try await Self.drawnLengths(Self.card(status: .expired))
        #expect(open.count == 5, "vacuity: the open card draws its message and that message's header too: \(open)")
    }

    /// An open card with its word becomes an ended one with the same word,
    /// and an ended card leaves: neither is announced nor felt.
    @Test func anEndAndALeavingAreSilent() {
        for word in ReplyStatusWord.allCases {
            let steps: [[ReplyCard]] = [[Self.card(status: word)], [Self.endedCard(word)], []]
            for (old, new) in zip(steps, steps.dropFirst()) {
                #expect(ReplyScreen.announcement(from: old, to: new) == nil && ReplyScreen.feel(from: old, to: new) == nil, "\(word)")
            }
            #expect(ReplyScreen.announcement(from: [], to: [Self.endedCard(word)]) == ReplyScreen.statusLine(word).spoken, "\(word)")
        }
    }

    // MARK: What a card says of its end (#452)

    static let time: String = "Note: Time ran out on this iPhone"
    static let draft: String = "Warning: Your draft was not sent and is not kept"

    /// On screen a card ended by its time is its label, when it was offered, how
    /// this phone's own reply stands where one was asked for, and that its time ran
    /// out on this iPhone; and where a draft was left unsent, that it was not sent.
    /// With a status, that word stands in the time's place, on an ended card and on
    /// an open one, which draws what it draws without a draft left, and then that
    /// line. No open card and none with a status says that its time ran out.
    @Test func aCardSaysWhatBecameOfItsOfferAndOfItsDraft() async throws {
        let (label, offered): (String, String) = ("notes", "Offered 10 min ago")
        for draftUnsent in [false, true] {
            let note: [String] = draftUnsent ? [ReplyScreen.draftUnsentLine.text] : []
            for write in ReplyWrite.allCases {
                let own: [String] = ReplyScreen.writeLine(write).map { [$0.text] } ?? []
                let texts: [String] = [label, offered] + own + [ReplyScreen.timeOverLine.text] + note
                let expected: [Int] = texts.map(\.utf16.count)
                let drawn: [Int] = try await Self.drawnLengths(Self.finished(write: write, draftUnsent: draftUnsent))
                #expect(drawn == expected, "\(write), a draft left: \(draftUnsent)")
            }
            for word in ReplyStatusWord.allCases {
                let texts: [String] = [label, offered, ReplyScreen.statusLine(word).text] + note
                let expected: [Int] = texts.map(\.utf16.count)
                let drawn: [Int] = try await Self.drawnLengths(Self.finished(status: word, draftUnsent: draftUnsent))
                #expect(drawn == expected, "\(word), a draft left: \(draftUnsent)")
                let today: [Int] = try await Self.drawnLengths(Self.card(status: word))
                let open: [Int] = try await Self.drawnLengths(Self.finished(isOpen: true, status: word, draftUnsent: draftUnsent))
                #expect(today.count == 5 && open == today + note.map(\.utf16.count), "\(word), open, a draft left: \(draftUnsent)")
            }
        }
        for write in ReplyWrite.allCases {
            let open: [Int] = try await Self.drawnLengths(Self.card(write: write))
            #expect(open.count == (write == .none ? 4 : 5) && !open.contains(ReplyScreen.timeOverLine.text.utf16.count), "\(write), open: \(open)")
        }
    }

    /// Through the board: a card whose status names a reply this phone did not
    /// send says Ended and nothing of a draft, open and past its end, for a draft
    /// that was never sent and for one whose save failed.
    @Test func aCardThatSaysEndedSaysNothingOfADraft() async throws {
        for step in [ReplyBoardTests.Step.typed, .failed] {
            var cards: [ReplyCard] = []
            try await ReplyBoardTests.board(at: step) { world, board in
                #expect(board.cards(at: ReplyBoardTests.end).first?.draftUnsent == true, "vacuity: \(step)")
                board.receive(ReplyClaims(offers: [], statuses: [try world.status(.delivered, reply: ReplyBoardTests.strange)]))
                cards = board.cards(at: ReplyBoardTests.end.addingTimeInterval(-1)) + board.cards(at: ReplyBoardTests.end)
            }
            #expect(cards.map(\.status) == [.ended, .ended] && cards.map { $0.endedOffer != nil } == [false, true], "\(step)")
            for card in cards {
                let drawn: [Int] = try await Self.drawnLengths(card)
                #expect(drawn.last == ReplyScreen.statusLine(.ended).text.utf16.count, "\(step): \(drawn)")
                #expect(ReplyScreen.announcement(from: [], to: [card]) == "Note: Ended", "\(step)")
            }
        }
    }

    /// VoiceOver hears each line of a card's end that is new to its card, in the
    /// order drawn, and the one haptic is the loudest of them: a note's none, the
    /// draft's a warning. A line that stands is not said again; a card that comes
    /// onto the page with its lines says them; one that leaves says nothing.
    @Test func eachLineOfACardsEndIsAnnouncedOnce() {
        func expect(_ old: ReplyCard?, _ new: ReplyCard?, _ said: String?, _ felt: OutcomeFeel?, _ name: String) {
            let (from, to): ([ReplyCard], [ReplyCard]) = (old.map { [$0] } ?? [], new.map { [$0] } ?? [])
            #expect(ReplyScreen.announcement(from: from, to: to) == said, "\(name)")
            #expect(ReplyScreen.feel(from: from, to: to) == felt, "\(name)")
        }
        let (over, left) = (Self.finished(), Self.finished(draftUnsent: true))
        expect(Self.card(), over, Self.time, nil, "its time, nothing left")
        expect(Self.card(), left, "\(Self.time). \(Self.draft)", .warning, "its time, a draft left")
        // A reply that went out, or that failed, was heard before the time was.
        expect(Self.card(write: .sent), Self.finished(write: .sent), Self.time, nil, "sent before")
        expect(Self.card(write: .unsent), Self.finished(write: .unsent, draftUnsent: true), "\(Self.time). \(Self.draft)", .warning, "failed before")
        // A send whose wait ends on a card that has ended by its time.
        for under in [ReplyWrite.confirming, .sending] {
            expect(Self.card(write: under), Self.finished(write: under), Self.time, nil, "\(under)")
            expect(Self.finished(write: under), left, Self.draft, .warning, "\(under), then none")
        }
        expect(Self.finished(write: .sending), Self.finished(write: .sent), "Sent", .success, "sent after it")
        expect(Self.finished(write: .sending), Self.finished(write: .unsent, draftUnsent: true), "Error: Not sent — nothing was saved. \(Self.draft)", .error,
               "failed after it")
        // A status: its word, and later the draft's line as a send's wait ends.
        for isOpen in [true, false] {
            let waits = Self.finished(isOpen: isOpen, status: .withdrawn)
            expect(waits, Self.finished(isOpen: isOpen, status: .withdrawn, draftUnsent: true), Self.draft, .warning, "a wait ends under a status")
        }
        expect(Self.card(), Self.finished(isOpen: true, status: .withdrawn, draftUnsent: true), "Note: Withdrawn. \(Self.draft)", .warning, "a status, a draft left")
        for draftUnsent in [false, true] {
            let ended = Self.finished(draftUnsent: draftUnsent)
            for word in ReplyStatusWord.allCases {
                let named = Self.finished(status: word, draftUnsent: draftUnsent)
                let own: OutcomeFeel? = OutcomeFeel(ReplyScreen.statusLine(word), isConfirmation: word == .delivered)
                expect(ended, named, ReplyScreen.statusLine(word).spoken, own, "\(word) after its time")
                expect(named, named, nil, nil, "\(word) stands")
                expect(named, nil, nil, nil, "\(word) leaves")
            }
            expect(ended, ended, nil, nil, "it stands")
            expect(ended, nil, nil, nil, "it leaves")
        }
        expect(nil, over, Self.time, nil, "onto the page")
        expect(nil, left, "\(Self.time). \(Self.draft)", .warning, "onto the page, a draft left")
        expect(nil, Self.finished(write: .sent), "Sent. \(Self.time)", .success, "onto the page, sent")
        // Two cards that end at once are said together, from the top.
        let both: [ReplyCard] = [Self.finished("b", draftUnsent: true), Self.finished("a")]
        #expect(ReplyScreen.announcement(from: [Self.card("b"), Self.card("a")], to: both) == "\(Self.time). \(Self.draft). \(Self.time)")
        #expect(ReplyScreen.feel(from: [Self.card("b"), Self.card("a")], to: both) == .warning)
    }

    /// Through the board: a send still under way as its offer's time runs out. The
    /// time is said as it does; and as the wait ends with nothing out, that alone:
    /// a match that came too late leaves the draft's line, a save that failed its
    /// own and the draft's, and one that iCloud has saved its own.
    @Test func aSendThatOutlastsItsOfferIsSaidAsItEnds() async throws {
        let ends: [(outcome: ReplyWriteOutcome?, said: String)] = [(nil, Self.draft), (.failed, "Error: Not sent — nothing was saved. \(Self.draft)"),
                                                                   (.saved, "Sent"), (.unconfirmed, "Warning: Not confirmed by iCloud")]
        for (outcome, said) in ends {
            let (world, gate) = (try ReplyWorld(), HeldBiometricGate())
            let saves = HeldCalls<SignedReply, ReplyWriteOutcome>(usually: .saved, isHolding: true)
            let board = ReplyBoardTests.board(world, gate: gate, writer: saves)
            board.receive(ReplyClaims(offers: [try world.offer()], statuses: []))
            board.edit(ReplyWorld.slot, text: ReplyBoardTests.text)
            let sending = Task { await board.send(ReplyWorld.slot) }
            try #require(await gate.reach(1))
            if outcome != nil {
                gate.confirmFirst()
                try #require(await saves.reach(1))
            }
            let before: [ReplyCard] = board.cards(at: world.clock.now)
            world.clock.set(ReplyBoardTests.end)
            let atTheEnd: [ReplyCard] = board.cards(at: world.clock.now)
            #expect(ReplyScreen.announcement(from: before, to: atTheEnd) == Self.time, "\(String(describing: outcome))")
            if let outcome { saves.endFirst(with: outcome) } else { gate.confirmFirst() }
            await sending.value
            let after: [ReplyCard] = board.cards(at: world.clock.now)
            #expect(ReplyScreen.announcement(from: atTheEnd, to: after) == said, "\(String(describing: outcome))")
        }
    }

    // MARK: The field above the keyboard (#392)

    /// The page's visible part over the keyboard, and the space the field
    /// keeps around it.
    static let visible = CGRect(x: 0, y: 100, width: 400, height: 440)
    static let space: CGFloat = 16

    static func band(_ top: CGFloat, _ height: CGFloat) -> CGRect { CGRect(x: 32, y: top, width: 336, height: height) }

    /// AMENDED (#415, deliberate): with the height of what stays with the
    /// field, none unless told (was: the field alone, as it is with none).
    static func target(_ field: CGRect, line: CGRect, part: CGFloat = 0, typing: Bool = false) -> CGRect? {
        ReplyTextInput.target(field: field, line: line, part: part, visible: visible, margin: space, typing: typing)
    }

    /// As the keyboard comes up, the whole field and its space are brought
    /// into view, from under the keyboard and from above the screen's top;
    /// nothing moves once both are in view, to the point.
    @Test func theWholeFieldAndItsSpaceAreBroughtIntoView() {
        for top: CGFloat in [700, 500, 437, 115, 0] {
            let field = Self.band(top, 88)
            let whole: CGRect = Self.band(top - 16, 120)
            #expect(Self.target(field, line: Self.band(top + 7, 24)) == whole, "\(top)")
        }
        for top: CGFloat in [436, 300, 116] {
            #expect(Self.target(Self.band(top, 88), line: Self.band(top + 7, 24)) == nil, "\(top)")
        }
    }

    /// As the reply is typed, nothing moves while the line being typed and
    /// its space are in view, wherever the rest of the field is; once they are
    /// not, the field comes back.
    @Test func typingBringsTheLineBackOnlyOnceItHasLeft() {
        let cut = Self.band(60, 88)
        #expect(Self.target(cut, line: Self.band(120, 24), typing: true) == nil, "the last line in view, the first above the top")
        #expect(Self.target(cut, line: Self.band(120, 24)) == Self.band(44, 120), "the keyboard still brings the whole field")
        #expect(Self.target(cut, line: Self.band(67, 24), typing: true) == Self.band(44, 120), "the first line, above the top")
        #expect(Self.target(Self.band(520, 88), line: Self.band(527, 24), typing: true) == Self.band(504, 120), "under the keyboard")
    }

    /// The field scrolls its own text to the line being typed, a moment
    /// after the change: a line read outside the field counts as at its
    /// nearer end, and one that is no place as the whole field.
    @Test func theLineIsReadWithinTheField() {
        let shown = Self.band(436, 88)
        #expect(Self.target(shown, line: Self.band(522, 24), typing: true) == nil)
        #expect(Self.target(shown, line: Self.band(4000, 24), typing: true) == nil)
        let under = Self.band(520, 88)
        let whole: CGRect = Self.band(504, 120)
        #expect(Self.target(under, line: Self.band(-900, 24), typing: true) == whole)
        #expect(Self.target(Self.band(500, 88), line: Self.band(-900, 24), typing: true) == nil, "its first line and the space around it in view")
        for nowhere in [CGRect.null, CGRect.infinite] {
            #expect(Self.target(shown, line: nowhere, typing: true) == nil)
            #expect(Self.target(under, line: nowhere, typing: true) == whole)
        }
    }

    /// A field that does not fit over the keyboard with its space: the line
    /// being typed is brought into view, or the field while that line is
    /// nowhere yet.
    @Test func aFieldTooTallShowsTheLineBeingTyped() {
        let tall = Self.band(200, 409)
        #expect(Self.target(tall, line: Self.band(540, 60)) == Self.band(524, 92))
        #expect(Self.target(tall, line: Self.band(207, 60)) == nil)
        #expect(Self.target(Self.band(200, 408), line: Self.band(207, 60)) == Self.band(184, 440), "one that just fits is brought whole")
        let whole: CGRect = Self.band(184, 441)
        for nowhere in [CGRect.null, CGRect.infinite] {
            #expect(Self.target(tall, line: nowhere) == whole, "a line that is nowhere is read as the field")
        }
    }

    /// A page that keeps what it is asked to scroll to.
    final class Page: UIScrollView {
        var asked: [(target: CGRect, animated: Bool)] = []
        override func scrollRectToVisible(_ rect: CGRect, animated: Bool) {
            asked.append((rect, animated))
            super.scrollRectToVisible(rect, animated: animated)
        }
    }

    /// A field whose focus the test sets.
    final class Field: UITextView {
        var hasFocus = false
        override var isFirstResponder: Bool { hasFocus }
    }

    /// Fields on a page 600 points tall, its last 260 under the keyboard,
    /// each as the screen makes it, over a notification centre of its own.
    /// AMENDED (#415, deliberate): with what stays with the first of them,
    /// where a test gives one (was: the fields alone).
    @MainActor struct World {
        let page = Page(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        let center = NotificationCenter()
        let fields: [Field]
        let coordinators: [ReplyTextInput.Coordinator]

        init(tops: [CGFloat], part: DraftPart? = nil) {
            page.contentInsetAdjustmentBehavior = .never
            page.contentSize = CGSize(width: 400, height: 2000)
            page.contentInset.bottom = 260
            fields = tops.map { top in
                let field = Field(frame: ReplyScreenTests.band(top, 88))
                ReplyTextInput.configure(field)
                return field
            }
            coordinators = tops.map { _ in ReplyTextInput.Coordinator(changed: { _ in }) }
            for (field, coordinator) in zip(fields, coordinators) {
                // The page holds the field in a view of its own.
                let host = UIView(frame: field.frame)
                field.frame.origin = .zero
                host.addSubview(field)
                page.addSubview(host)
                field.delegate = coordinator
                coordinator.margin = ReplyScreenTests.space
                coordinator.followKeyboard(for: field, center: center)
            }
            coordinators.first?.part = part
        }

        func keyboardShown() { center.post(name: UIResponder.keyboardDidShowNotification, object: nil) }

        /// The keyboard said to be up, and the turn of the main queue the
        /// page moves in.
        func keyboardSettled() async {
            keyboardShown()
            await ReplyScreenTests.turn()
        }
    }

    /// One turn of the main queue: what was put on it before has run.
    static func turn() async {
        await withCheckedContinuation { turned in DispatchQueue.main.async { turned.resume() } }
    }

    /// How far a page of `World` is scrolled once a field at 700 and its
    /// space end where the keyboard starts: 700 + 88 + 16 - 340.
    static let raised: CGFloat = 464

    /// The keyboard up, the field with the focus is scrolled above it, its
    /// space with it.
    @Test func theFieldWithTheFocusIsScrolledAboveTheKeyboard() async {
        let world = World(tops: [700])
        world.coordinators[0].reduceMotion = true
        world.fields[0].hasFocus = true
        await world.keyboardSettled()
        #expect(world.page.asked.map(\.target) == [Self.band(684, 120)])
        #expect(world.page.contentOffset.y == Self.raised)
        await world.keyboardSettled()
        #expect(world.page.asked.count == 1, "nothing more to move")
    }

    /// The page's visible part ends where the keyboard starts: a field on
    /// the page's lower half, under the keyboard, is scrolled above it.
    @Test func theFieldUnderTheKeyboardIsScrolledAboveIt() async {
        let world = World(tops: [400])
        world.coordinators[0].reduceMotion = true
        world.fields[0].hasFocus = true
        await world.keyboardSettled()
        #expect(world.page.asked.map(\.target) == [Self.band(384, 120)])
        #expect(world.page.contentOffset.y == 164, "400 + 88 + 16 - 340")
    }

    /// A taller keyboard is said to be up before the page knows its height:
    /// the page moves a turn later, and to that height.
    @Test func aTallerKeyboardIsFollowedOnceThePageKnowsItsHeight() async {
        let world = World(tops: [400])
        world.coordinators[0].reduceMotion = true
        world.fields[0].hasFocus = true
        world.keyboardShown()
        #expect(world.page.asked.isEmpty, "nothing before the turn")
        await Self.turn()
        #expect(world.page.contentOffset.y == 164, "400 + 88 + 16 - 340")
        world.keyboardShown()
        world.page.contentInset.bottom = 330
        await Self.turn()
        #expect(world.page.contentOffset.y == 234, "400 + 88 + 16 - 270")
    }

    /// Without the focus nothing moves, as the keyboard comes up or as the
    /// text changes; with two fields, the one with the focus moves alone.
    @Test func onlyTheFieldWithTheFocusMovesThePage() async {
        let world = World(tops: [700, 1200])
        await world.keyboardSettled()
        world.coordinators[0].textViewDidChange(world.fields[0])
        #expect(world.page.asked.isEmpty)
        world.fields[1].hasFocus = true
        await world.keyboardSettled()
        world.coordinators[0].textViewDidChange(world.fields[0])
        #expect(world.page.asked.map(\.target) == [Self.band(1184, 120)])
    }

    /// A page scrolled away from the line being typed comes back as more is
    /// typed, and not before; a page that shows it stays.
    @Test func thePageFollowsTheLineBeingTyped() async {
        let world = World(tops: [700])
        world.coordinators[0].reduceMotion = true
        world.fields[0].hasFocus = true
        await world.keyboardSettled()
        world.fields[0].text = (1...14).map { "line \($0)" }.joined(separator: "\n")
        world.coordinators[0].textViewDidChange(world.fields[0])
        #expect(world.page.asked.count == 1, "the field scrolls its own text")
        world.page.contentOffset.y = 0
        #expect(world.page.asked.count == 1)
        world.coordinators[0].textViewDidChange(world.fields[0])
        #expect(world.page.asked.count == 2)
        #expect(world.page.contentOffset.y == Self.raised)
    }

    /// The system's own scroll animation, and none under Reduce Motion.
    @Test(arguments: [false, true]) func thePageMovesWithoutAnimationUnderReduceMotion(_ reduceMotion: Bool) async {
        let world = World(tops: [700])
        world.coordinators[0].reduceMotion = reduceMotion
        world.fields[0].hasFocus = true
        await world.keyboardSettled()
        #expect(world.page.asked.map(\.animated) == [!reduceMotion])
    }

    /// The keyboard is followed from the field's making to its removal: a
    /// removed field moves nothing, not even in the turn after a keyboard
    /// that came up before, and nothing holds it or its coordinator.
    @Test func theKeyboardIsFollowedNoLongerThanTheField() async {
        let removed = World(tops: [700])
        removed.fields[0].hasFocus = true
        removed.keyboardShown()
        ReplyTextInput.dismantleUIView(removed.fields[0], coordinator: removed.coordinators[0])
        await Self.turn()
        #expect(removed.page.asked.isEmpty, "its turn came after the removal")
        await removed.keyboardSettled()
        #expect(removed.page.asked.isEmpty)

        let center = NotificationCenter()
        weak var field: UITextView?
        weak var coordinator: ReplyTextInput.Coordinator?
        autoreleasepool {
            let owner = ReplyTextInput.Coordinator(changed: { _ in })
            autoreleasepool {
                let view = UITextView()
                owner.followKeyboard(for: view, center: center)
                (field, coordinator) = (view, owner)
                center.post(name: UIResponder.keyboardDidShowNotification, object: nil)
            }
            withExtendedLifetime(owner) { #expect(field == nil, "its coordinator does not hold it") }
        }
        #expect(field == nil && coordinator == nil, "not held by a turn to come")
        await Self.turn()
        center.post(name: UIResponder.keyboardDidShowNotification, object: nil)
        await Self.turn()
        #expect(field == nil && coordinator == nil)
    }

    /// The field as the screen lays it out at `size`: its height, and the
    /// space it keeps.
    /// AMENDED (#446, deliberate): drawn at a fixed moment inside its offer (was:
    /// the real clock's).
    static func laidOut(at size: DynamicTypeSize) throws -> (height: CGFloat, margin: CGFloat) {
        let screen = ReplyScreen(cards: [card(composer: ReplyComposer())], now: inside, biometry: .available(.faceID), waiting: 0,
                                 terms: Accessible.terms, edit: { _, _ in }, send: { _ in })
        let host = UIHostingController(rootView: screen.environment(\.dynamicTypeSize, size))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        func field(in view: UIView) -> UITextView? {
            (view as? UITextView) ?? view.subviews.lazy.compactMap(field).first
        }
        let found = try #require(field(in: host.view))
        let coordinator = try #require(found.delegate as? ReplyTextInput.Coordinator)
        return (found.bounds.height, coordinator.margin)
    }

    /// The field is two touch targets tall, taller as the text size grows
    /// and never less; its space is the theme's, 16 points.
    @Test func theFieldGrowsWithTheTextSize() throws {
        let theme = ThemeID.fallback.theme
        #expect(theme.minTouchTarget * 2 == 88 && theme.rowGap == Self.space)
        for size: DynamicTypeSize in [.xSmall, .large] {
            let field = try Self.laidOut(at: size)
            #expect(field.height == 88 && field.margin == Self.space, "\(size)")
        }
        let grown: [CGFloat] = try [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility3, .accessibility5].map { try Self.laidOut(at: $0).height }
        #expect(grown == grown.sorted() && Set(grown).count == grown.count, "\(grown)")
    }

    // MARK: A button that is off (#392)

    /// Off, a button's label is in the secondary ink, whichever answer it
    /// is, and reads at 4.5:1 on its surface; on, it is in its own ink.
    @Test(arguments: PaletteID.allCases, PaletteLint.schemes)
    func aButtonThatIsOffIsInTheSecondaryInk(_ palette: PaletteID, _ scheme: ColorScheme) {
        let theme = ThemeID.fallback.theme(palette: palette)
        func drawn(_ emphasis: RequestButtonStyle.Emphasis, _ isEnabled: Bool) -> PaletteLint.SRGB {
            PaletteLint.SRGB(RequestButtonStyle.ink(emphasis, isEnabled: isEnabled, in: theme), scheme)
        }
        let quiet = PaletteLint.SRGB(theme.inkSecondary, scheme)
        #expect(drawn(.accent, false) == quiet)
        #expect(drawn(.ink, false) == quiet)
        #expect(drawn(.accent, true) == PaletteLint.SRGB(theme.accent, scheme))
        #expect(drawn(.ink, true) == PaletteLint.SRGB(theme.ink, scheme))
        #expect(drawn(.accent, true) != quiet && drawn(.ink, true) != quiet)
        let ratio: Double = PaletteLint.contrast(quiet, PaletteLint.SRGB(theme.surface, scheme))
        #expect(ratio >= PaletteLint.textMinimum, "\(palette) \(scheme): \(PaletteLint.ratio(ratio))")
    }
}
