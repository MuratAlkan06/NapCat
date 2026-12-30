import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

/// F4.1 replies on the phone (#362): the fixture launch's board, one state
/// at a time: an answerable offer with its context shown, cut and
/// suppressed; an offer not drawn for each reason the check refuses one;
/// each of the seven statuses; and a save iCloud never confirms. Each board
/// is the fixture's own, behind a scripted gate: software keys and memory.
@MainActor
@Suite struct FixtureRepliesTests {
    final class Lines {
        var codes: [ReplyLog.Code] = []
    }

    static func board(_ state: FixtureReplyState, lines: Lines = Lines(), gate: ScriptedBiometricGate = ScriptedBiometricGate())
        -> (ReplyBoard, TestClock) {
        let clock = TestClock(Date(timeIntervalSince1970: 1_800_000_000))
        let board = FixtureReplies.board(state, now: clock.now, biometrics: gate, clock: { clock.now },
                                         log: { code, _ in lines.codes.append(code) })
        return (board, clock)
    }

    /// The three answerable offers: drawn with their context as stated, a
    /// draft on offer.
    @Test(arguments: [(FixtureReplyState.shown, ReplyWire.ContextState.shown), (.cut, .cut), (.suppressed, .suppressed)])
    func anAnswerableOfferIsDrawn(_ state: FixtureReplyState, _ context: ReplyWire.ContextState) async throws {
        let (board, clock) = Self.board(state)
        await board.refresh()
        let card = try #require(board.cards(at: clock.now).first)
        let offer = try #require(card.openOffer)
        #expect(offer.contextState == context && card.composer != nil && card.status == nil)
        #expect(offer.contextBytes.isEmpty == (context == .suppressed))
        #expect(offer.expires - offer.minted == ReplyWire.offerLifetimeCapSeconds)
    }

    /// Each refusal the check makes, one state each: nothing is drawn, and
    /// a closed code is logged. AMENDED (#368): an offer the check refuses
    /// as it arrives is not held, and is counted in one line (`notHeld`).
    /// AMENDED (#452, deliberate): the five the check refuses; an offer whose end
    /// has passed is drawn as its ended card, below (was: held, not drawn).
    @Test(arguments: [(FixtureReplyState.otherVersion, ReplyLog.Code.notHeld), (.longLife, .notHeld), (.badSignature, .notHeld),
                      (.badLabel, .notHeld), (.badContext, .notHeld)])
    func eachRefusalDrawsNothing(_ state: FixtureReplyState, _ code: ReplyLog.Code) async {
        let lines = Lines()
        let (board, clock) = Self.board(state, lines: lines)
        await board.refresh()
        #expect(board.cards(at: clock.now).isEmpty)
        #expect(lines.codes.contains(code), "\(lines.codes)")
        #expect(board.held.isEmpty == (code == .notHeld), "a refused claim is not held")
    }

    /// An offer that verifies and whose end has passed is held, and drawn as its
    /// ended card with no status, which says that its time ran out here; nothing
    /// was typed, so nothing is said of a draft. The code logged is the one for
    /// an offer past its end (#452).
    @Test func anOfferPastItsEndIsDrawnAsItsEndedCard() async throws {
        let lines = Lines()
        let (board, clock) = Self.board(.pastExpiry, lines: lines)
        await board.refresh()
        let cards: [ReplyCard] = board.cards(at: clock.now)
        #expect(cards.count == 1)
        let card = try #require(cards.first)
        #expect(card.endedOffer?.label == FixtureReplyDesk.label && card.status == nil && card.write == .none)
        #expect(card.composer == nil && !card.canSend && !card.draftUnsent)
        #expect(ReplyScreen.endLines(card) == [ReplyScreen.timeOverLine])
        #expect(lines.codes == [.offerExpired, .offersHeld] && board.held.count == 1, "\(lines.codes)")
    }

    /// The four statuses the Mac signs with no reply digest show at once,
    /// with no draft.
    @Test(arguments: [(FixtureReplyState.answeredAtMac, ReplyStatusWord.answeredAtMac), (.expired, .expired), (.refused, .refused),
                      (.withdrawn, .withdrawn)])
    func aStatusEndsTheOffer(_ state: FixtureReplyState, _ word: ReplyStatusWord) async throws {
        let (board, clock) = Self.board(state)
        await board.refresh()
        let card = try #require(board.cards(at: clock.now).first)
        #expect(card.status == word && card.composer == nil)
    }

    /// The three statuses that carry the reply's digest: once a reply is
    /// sent and the claims read again, the status names what was sent.
    @Test(arguments: [(FixtureReplyState.delivered, ReplyStatusWord.delivered), (.unconfirmed, .sentNotConfirmed),
                      (.notDelivered, .notDelivered)])
    func aStatusNamesTheSentReply(_ state: FixtureReplyState, _ word: ReplyStatusWord) async throws {
        let gate = ScriptedBiometricGate()
        let (board, clock) = Self.board(state, gate: gate)
        await board.refresh()
        let slot = try #require(board.cards(at: clock.now).first?.slot)
        #expect(board.cards(at: clock.now).first?.status == nil)
        board.edit(slot, text: "Run the tests again, please.")
        await board.send(slot)
        #expect(board.cards(at: clock.now).first?.write == .sent && gate.requests.count == 1)
        await board.refresh()
        #expect(board.cards(at: clock.now).first?.status == word)
    }

    /// A save iCloud never confirms: the draft is frozen, to send again.
    @Test func anUnconfirmedSaveFreezesTheDraft() async throws {
        let (board, clock) = Self.board(.saveUnconfirmed)
        await board.refresh()
        let slot = try #require(board.cards(at: clock.now).first?.slot)
        board.edit(slot, text: "yes")
        await board.send(slot)
        let card = try #require(board.cards(at: clock.now).first)
        #expect(card.write == .mayHaveLanded && card.composer?.isFrozen == true && card.canSend)
    }

    /// Every state is covered above, once.
    @Test func everyStateIsCovered() {
        let covered: [FixtureReplyState] = [.shown, .cut, .suppressed, .otherVersion, .longLife, .badSignature, .badLabel, .badContext, .pastExpiry,
                                            .answeredAtMac, .expired, .refused, .withdrawn, .delivered, .unconfirmed, .notDelivered,
                                            .saveUnconfirmed]
        #expect(covered.count == FixtureReplyState.allCases.count && Set(covered).count == covered.count)
    }

    /// `-NapCatReply` takes each state's name and nothing else.
    @Test func theLaunchArgumentTakesEachState() {
        for state in FixtureReplyState.allCases {
            #expect(LaunchOptions { $0 == LaunchOptions.replyKey ? state.rawValue : nil }.reply == state)
        }
        #expect(LaunchOptions { $0 == LaunchOptions.replyKey ? "Shown" : nil }.reply == nil)
        #expect(LaunchOptions { $0 == LaunchOptions.replyKey ? "live" : nil } == LaunchOptions())
        #expect(LaunchOptions().reply == nil)
    }
}
