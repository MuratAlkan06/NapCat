import Foundation
import NapCatWire
@testable import NapCatPhone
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
        let words: [String] = ReplyStatusWord.allCases.map(ReplyScreen.statusWord)
        #expect(words == ["Delivered", "Sent, not confirmed", "Not delivered", "Answered at the Mac", "Expired", "Refused", "Withdrawn", "Ended"])
        #expect(Set(words).count == words.count)
    }

    /// Every write state but none has a line, each its own; every verdict
    /// its own words; Send names the biometric.
    @Test func everyStateHasItsOwnWords() {
        let writes: [ReplyWrite] = [.confirming, .sending, .sent, .notConfirmed, .unsigned, .unsent, .mayHaveLanded]
        let lines: [String] = writes.compactMap(ReplyScreen.writeLine)
        #expect(lines.count == writes.count && Set(lines).count == lines.count && ReplyScreen.writeLine(.none) == nil)
        let verdicts: [String] = ReplyComposer.Verdict.allCases.map(ReplyScreen.verdictLine)
        #expect(Set(verdicts).count == ReplyComposer.Verdict.allCases.count)
        #expect(ReplyScreen.sendTitle(.faceID, again: false) == "Send with Face ID")
        #expect(ReplyScreen.sendTitle(.touchID, again: true) == "Send again with Touch ID")
        #expect(ReplyScreen.unavailableLine(nil) != ReplyScreen.unavailableLine(.faceID))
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
