import Combine
import Foundation
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// A reply card's Send stands behind the gate of a prompt's answers (#422),
/// for its own card and its own draft; what moves it on the page starts its
/// time anew; and an offer that arrives leaves the card being typed in as it
/// is. Software keys, memory and fakes only; the clock is the test's.
@MainActor @Suite(.serialized) struct ReplyShieldTests {
    /// Low enough that a page of one card has more than it shows.
    static let low = CGSize(width: 375, height: 420)
    /// Long enough that nothing has to scroll into sight.
    static let page = CGSize(width: 375, height: 2_400)

    /// Cards on a page, and the slots whose Send was handed on.
    @MainActor final class Stage {
        struct Shown {
            var cards: [ReplyCard]
            var isActive = true
            var waiting = 0
        }

        let uptime = TestUptime()
        let model: OutcomeFeelTests.Model<Shown>
        let live: LiveView
        private final class Sent { var slots: [[UInt8]] = [] }
        private let sent: Sent

        init(_ cards: [ReplyCard]) throws {
            let (sent, uptime, model) = (Sent(), uptime, OutcomeFeelTests.Model(Shown(cards: cards)))
            (self.sent, self.model) = (sent, model)
            live = try LiveView(OutcomeFeelTests.Host(model: model) { shown in
                ReplyScreen(cards: shown.cards, now: ReplyScreenTests.offer.mintedAt.addingTimeInterval(60), biometry: .available(.faceID), waiting: shown.waiting,
                            terms: uptime.terms(isActive: shown.isActive), edit: { _, _ in }, send: { sent.slots.append($0) })
            }, size: ReplyShieldTests.page)
        }

        func show(_ change: (inout Shown) -> Void) async throws {
            change(&model.value)
            try await live.run(for: .milliseconds(120))
        }

        var sends: [NSObject] { Accessible.buttons(live.window, "Send") }

        /// Where the `number`th Send is laid out, from the top.
        func place(_ number: Int) throws -> CGRect {
            let places: [CGRect] = Accessible.places(live.window).map { $0.convert($0.bounds, to: nil) }.sorted { $0.minY < $1.minY }
            return try #require(places.dropFirst(number).first)
        }

        /// The slots a touch that begins now at `point`, handed to `send`, is
        /// taken for.
        func taken(_ send: NSObject, touchedAt point: CGPoint) throws -> [[UInt8]] {
            sent.slots = []
            try Accessible.touch(send, in: live.window, began: uptime.now, at: point)
            return sent.slots
        }

        /// The slots whose Send is taken at this moment, tried from the top.
        func taken() -> [[UInt8]] {
            sent.slots = []
            for button in sends { _ = button.accessibilityActivate() }
            return sent.slots
        }
    }

    static func slot(_ number: UInt8) -> [UInt8] { [UInt8](repeating: number, count: 16) }

    static func card(_ number: UInt8, _ text: String = "yes") -> ReplyCard {
        var composer = ReplyComposer()
        composer.edit(text)
        return ReplyCard(id: "\(number)", slot: slot(number), kind: .open(ReplyScreenTests.offer), composer: composer, canSend: composer.canSend, write: .none,
                         status: nil)
    }

    static func ended(_ number: UInt8) -> ReplyCard {
        ReplyCard(id: "\(number)", slot: slot(number), kind: .ended(ReplyCard.Ended(ReplyScreenTests.offer)), composer: nil, canSend: false, write: .none,
                  status: .withdrawn)
    }

    static func stage(_ cards: [ReplyCard], _ work: (Stage) async throws -> Void) async throws {
        try await Accessible.on {
            let stage = try Stage(cards)
            defer { stage.live.close() }
            _ = try await Accessible.wait(stage.live) { stage.sends.count == cards.filter { $0.composer != nil }.count }
            try await Accessible.settle(stage.live)
            try await work(stage)
        }
    }

    // MARK: What starts it anew

    /// Each is another reason for the lower card's Send to have moved or
    /// changed; its time starts anew, and that of a Send that stands as it
    /// stood does not.
    @Test func whatMovesOrChangesASendStartsItsTimeAnew() async throws {
        let (upper, lower) = (Self.card(1), Self.card(2))
        let changes: [(name: String, slots: [[UInt8]], change: (inout Stage.Shown) -> Void)] = [
            ("a card that comes in above", [], { $0.cards = [Self.card(3), upper, lower] }),
            ("a card above that ends", [], { $0.cards = [Self.ended(1), lower] }),
            ("a card above that goes", [], { $0.cards = [lower] }),
            ("a character typed in it", [upper.slot], { $0.cards = [upper, Self.card(2, "yes!")] }),
            ("another card in its place", [upper.slot], { $0.cards = [upper, Self.card(4)] }),
            ("one that comes in below", [upper.slot, lower.slot], { $0.cards = [upper, lower, Self.card(5)] }),
            ("prompts that begin to wait", [upper.slot, lower.slot], { $0.waiting = 2 }),
        ]
        for (name, stands, change) in changes {
            try await Self.stage([upper, lower]) { stage in
                #expect(stage.sends.count == 2 && stage.taken().isEmpty, "as they come onto the screen")
                stage.uptime.advance(TouchShield.time)
                #expect(stage.taken() == [upper.slot, lower.slot], "\(name)")
                stage.uptime.advance(100)
                try await stage.show(change)
                #expect(stage.taken() == stands, "\(name)")
                stage.uptime.advance(TouchShield.time - TouchShieldTests.instant)
                #expect(stage.taken() == stands, "\(name): not yet full")
                stage.uptime.advance(TouchShieldTests.instant)
                let open: [[UInt8]] = stage.model.value.cards.filter { $0.composer != nil }.map(\.slot)
                #expect(stage.taken() == open, "\(name): full")
            }
        }
    }

    /// The app becoming active starts all of them anew.
    @Test func theAppBecomingActiveStartsThemAll() async throws {
        let cards: [ReplyCard] = [Self.card(1), Self.card(2)]
        try await Self.stage(cards) { stage in
            stage.uptime.advance(100)
            #expect(stage.taken() == cards.map(\.slot))
            try await stage.show { $0.isActive = false }
            stage.uptime.advance(100)
            #expect(stage.taken().isEmpty, "not active")
            try await stage.show { $0.isActive = true }
            #expect(stage.taken().isEmpty)
            stage.uptime.advance(TouchShield.time)
            #expect(stage.taken() == cards.map(\.slot))
        }
    }

    /// A Send that is off takes nothing, and starts as it goes on; an ended
    /// card has none.
    @Test func aSendIsOnOfferWhileItIsOn() async throws {
        try await Self.stage([Self.card(1, ""), Self.ended(2)]) { stage in
            #expect(stage.sends.count == 1, "none on the ended card")
            stage.uptime.advance(100)
            #expect(stage.taken().isEmpty, "off")
            try await stage.show { $0.cards[0] = Self.card(1) }
            #expect(stage.taken().isEmpty)
            stage.uptime.advance(TouchShield.time)
            #expect(stage.taken() == [Self.slot(1)])
        }
    }

    /// Send too takes a touch only where it began on it.
    @Test func aTouchBesideSendIsRefused() async throws {
        let cards: [ReplyCard] = [Self.card(1), Self.card(2)]
        try await Self.stage(cards) { stage in
            stage.uptime.advance(1_000)
            for number in 0..<2 {
                let send: NSObject = try #require(stage.sends.dropFirst(number).first)
                let place: CGRect = try stage.place(number)
                for (inside, outside) in zip(place.atEdges(1), place.atEdges(-1)) {
                    #expect(try stage.taken(send, touchedAt: outside).isEmpty, "\(outside), beside \(place)")
                    #expect(try stage.taken(send, touchedAt: inside) == [cards[number].slot], "\(inside), on \(place)")
                }
            }
        }
    }

    // MARK: On the board's sheet

    static func sheet(_ board: ReplyBoard, _ world: ReplyWorld, _ uptime: TestUptime, waiting: Int = 0) -> some View {
        ReplySheet(board: board, waiting: waiting, clock: SheetClock(now: { [clock = world.clock] in clock.now }, sleep: { _ in throw CancellationError() }),
                   touchClock: uptime.clock)
            .environment(\.scenePhase, .active)
    }

    /// A touch that began too early, or a VoiceOver activation, asks for no
    /// match, signs and writes nothing, and leaves the card as it was; one
    /// that began as the time was full sends the reply once.
    @Test(arguments: AnswerPlacesTests.Way.allCases) func aRefusedSendDoesNothing(_ way: AnswerPlacesTests.Way) async throws {
        try await Accessible.on {
            let world = try ReplyWorld()
            let (gate, writer, uptime) = (ScriptedBiometricGate(), ReplyBoardTests.Writer(), TestUptime())
            let board = ReplyBoardTests.board(world, gate: gate, writer: writer)
            board.receive(ReplyClaims(offers: [try world.offer()], statuses: []))
            board.edit(ReplyWorld.slot, text: ReplyBoardTests.text)
            let live = try LiveView(Self.sheet(board, world, uptime), size: Self.page)
            defer { live.close() }
            _ = try await Accessible.wait(live) { !Accessible.buttons(live.window, "Send").isEmpty }
            try await Accessible.settle(live)
            @MainActor func send() async throws {
                let button = try #require(Accessible.buttons(live.window, "Send").first)
                switch way {
                case .voiceOver: _ = button.accessibilityActivate()
                case .touch: try Accessible.touch(button, in: live.window, began: uptime.now) { uptime.advance(3) }
                }
                try await live.run(for: .milliseconds(200))
            }
            let before: [ReplyCard] = board.cards(at: world.clock.now)
            uptime.advance(way == .touch ? 0 : TouchShield.time - TouchShieldTests.instant)
            try await send()
            var written = await writer.written
            #expect(gate.requests.isEmpty && world.keys.enclave.signed.isEmpty && written.isEmpty)
            #expect(board.cards(at: world.clock.now) == before && before.first?.canSend == true)
            uptime.advance(TouchShield.time)
            try await send()
            let isSent: Bool = try await Accessible.wait(live) { board.cards(at: world.clock.now).first?.write == .sent }
            written = await writer.written
            #expect(isSent && gate.requests.count == 1 && written.count == 1)
        }
    }

    /// An offer that arrives while a reply is being typed: its text, its slot
    /// and the focus stay with it, and the page does not scroll.
    @Test func anOfferThatArrivesLeavesTheOneBeingTyped() async throws {
        let (world, uptime) = (try ReplyWorld(), TestUptime())
        let board = ReplyBoardTests.board(world)
        let first = try world.offer()
        board.receive(ReplyClaims(offers: [first], statuses: []))
        let live = try LiveView(Self.sheet(board, world, uptime), size: Self.low)
        defer { live.close() }
        live.window.makeKeyAndVisible()
        func fields(_ view: UIView) -> [UITextView] { ((view as? UITextView).map { [$0] } ?? []) + view.subviews.flatMap(fields) }
        _ = try await Accessible.wait(live) { !fields(live.window).isEmpty }
        try await live.run()
        let field = try #require(fields(live.window).first)
        let page = try #require(live.scrollView)
        // Once the keyboard is up the page brings the field with the focus into
        // sight, and its preview and verdict with it, with an animation, and a
        // slow machine is long about both. So the reply is typed first, and
        // before the field takes the focus the page is put where the field's
        // top, with the page's own margin over it, stands at the top of what
        // the page shows, or at the page's end where that comes first. All
        // three then stand over the keyboard, which leaves nothing to bring;
        // and the offer waits until the keyboard is up, where one comes, and
        // the turn after it, in which the page would move, is over. The page
        // then stands where it is put here, however long that takes.
        // AMENDED (#415, deliberate): the reply typed first and the field's
        // top at the top of what the page shows (was: the field in the middle,
        // typed with the focus).
        let empty: CGFloat = page.contentSize.height
        field.insertText("yes, do")
        let typed: String? = board.cards(at: world.clock.now).first?.composer?.text
        try #require(typed == "yes, do", "vacuity: the board has the reply")
        _ = try await Accessible.wait(live) { page.contentSize.height > empty }
        try await live.run()
        let margin: CGFloat = try #require(field.delegate as? ReplyTextInput.Coordinator).margin
        let shown: CGRect = page.bounds.inset(by: page.adjustedContentInset)
        let toTop: CGFloat = field.convert(field.bounds, to: page).minY - margin - shown.minY
        page.contentOffset.y += min(toTop, page.contentSize.height - shown.maxY)
        let offset: CGPoint = page.contentOffset
        var isUp = false
        let keyboard = NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification).sink { _ in isUp = true }
        defer { keyboard.cancel() }
        #expect(field.becomeFirstResponder())
        _ = try await Accessible.wait(live) { isUp }
        await ReplyScreenTests.turn()
        try await live.run()
        try #require(page.contentOffset == offset, "vacuity: nothing scrolled for the keyboard")
        try #require(page.contentSize.height > Self.low.height, "vacuity: there is something to scroll")
        let second = try world.offer(slot: ReplyWorld.otherSlot, minted: ReplyWorld.minted + 30)
        board.receive(ReplyClaims(offers: [first, second], statuses: []))
        _ = try await Accessible.wait(live) { fields(live.window).count == 2 }
        try await live.run(for: .seconds(1))
        let cards: [ReplyCard] = board.cards(at: world.clock.now)
        try #require(cards.map(\.slot) == [ReplyWorld.otherSlot, ReplyWorld.slot], "vacuity: it came in above")
        #expect(cards.map { $0.composer?.text } == ["", "yes, do"])
        #expect(fields(live.window).count == 2 && field.window === live.window && field.isFirstResponder && field.text == "yes, do")
        // Not by a pixel: nothing was under way as it came in.
        #expect(page.contentOffset.x == offset.x && AnswerPlacesTests.same(page.contentOffset.y, offset.y), "\(page.contentOffset), not \(offset)")
    }

    /// How many prompts wait stands under the last card, open or ended, and
    /// under the empty box where there is none.
    @Test func theNumberOfPromptsStandsUnderTheLastCard() async throws {
        for cards in [[Self.card(1), Self.card(2)], [Self.card(1), Self.ended(2)], []] {
            try await Self.stage(cards) { stage in
                let without: [String] = Accessible.words(stage.live.window)
                let places: [CGRect] = stage.sends.map(\.accessibilityFrame)
                try await stage.show { $0.waiting = 2 }
                #expect(Accessible.words(stage.live.window) == without + ["Note: 2 prompts are waiting"])
                #expect(stage.sends.map(\.accessibilityFrame) == places, "it moves no Send")
                try await stage.show { $0.waiting = 1 }
                #expect(Accessible.words(stage.live.window).last == "Note: 1 prompt is waiting")
            }
        }
    }
}
