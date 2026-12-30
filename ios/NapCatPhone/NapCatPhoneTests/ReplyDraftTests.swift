import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The draft's part of a reply card (#446), on a screen that is up: the
/// preview's header stands with the preview, and its place is kept while there
/// is none; Send carries the biometric's glyph; and the last minute in which a
/// reply can be sent is said under Send, at its moment for every offer held.
/// Software keys, memory and fakes only; the clocks are the test's.
@MainActor @Suite(.serialized) struct ReplyDraftTests {
    static let theme: Theme = SheetLookTests.theme
    /// The space between two things of a card.
    static let space: CGFloat = theme.innerGap * 2
    nonisolated static let sizes: [DynamicTypeSize] = [.large, .accessibility5]
    static let last: String = ReplyScreen.lastMinuteLine.spoken

    /// A page of cards, long enough that nothing has to scroll into sight unless
    /// told otherwise.
    @MainActor final class Page {
        @MainActor struct Shown {
            var cards: [ReplyCard]
            var now: Date = ReplyScreenTests.inside
            var biometry: BiometricAvailability = .available(.faceID)
        }

        let uptime = TestUptime()
        let model: OutcomeFeelTests.Model<Shown>
        let live: LiveView
        private final class Sent { var slots: [[UInt8]] = [] }
        private let sent: Sent

        init(_ shown: Shown, _ size: DynamicTypeSize, _ screen: CGSize) throws {
            let (sent, uptime, model) = (Sent(), uptime, OutcomeFeelTests.Model(shown))
            (self.sent, self.model) = (sent, model)
            live = try LiveView(OutcomeFeelTests.Host(model: model) { shown in
                ReplyScreen(cards: shown.cards, now: shown.now, biometry: shown.biometry, waiting: 0, terms: uptime.terms(), edit: { _, _ in },
                            send: { sent.slots.append($0) })
            }, size: screen, text: size)
        }

        var window: UIWindow { live.window }
        var words: [String] { Accessible.words(window) }
        var headings: [String] { Accessible.headings(window).compactMap(\.accessibilityLabel) }

        func show(_ change: (inout Shown) -> Void) async throws {
            change(&model.value)
            try await live.run(for: .milliseconds(120))
        }

        /// The fields, from the top.
        var fields: [UITextView] {
            func all(_ view: UIView) -> [UITextView] { ((view as? UITextView).map { [$0] } ?? []) + view.subviews.flatMap(all) }
            return all(window).sorted { $0.convert($0.bounds, to: nil).minY < $1.convert($1.bounds, to: nil).minY }
        }

        /// Where the first card's field is, and the height of what stays together
        /// with it, as its coordinator is told.
        func field() throws -> (frame: CGRect, part: CGFloat) {
            let field: UITextView = try #require(fields.first)
            let coordinator = try #require(field.delegate as? ReplyTextInput.Coordinator)
            return (field.convert(field.bounds, to: nil), try #require(coordinator.part).height)
        }

        /// Where what VoiceOver reads as `words` is.
        func frame(_ words: String) throws -> CGRect { try #require(Accessible.frame(of: words, in: window), "\(words): \(self.words)") }

        /// Every Send, from the top.
        var sends: [NSObject] { Accessible.buttons(window, "Send") }

        /// The slots whose Send is taken at this moment, tried from the top.
        func taken() -> [[UInt8]] {
            sent.slots = []
            for send in sends { _ = send.accessibilityActivate() }
            return sent.slots
        }
    }

    static func page(_ shown: Page.Shown, _ size: DynamicTypeSize = .large, screen: CGSize = CGSize(width: 375, height: 2_400),
                     _ work: (Page) async throws -> Void) async throws {
        try await Accessible.on {
            let page = try Page(shown, size, screen)
            defer { page.live.close() }
            let open: Int = shown.cards.filter { $0.composer != nil }.count
            let isUp: Bool = try await Accessible.wait(page.live) { page.fields.count == open && !page.words.isEmpty }
            try #require(isUp, "\(page.words)")
            try await Accessible.settle(page.live)
            try await work(page)
        }
    }

    // MARK: The preview's header

    /// Through the board, over every text of the twin tables: a card that says it
    /// can send has a draft that is not empty; and a draft's text is empty exactly
    /// when its bytes are.
    @Test func aCardThatCanSendHasADraftToPreview() throws {
        let world = try ReplyWorld()
        let board = ReplyBoardTests.board(world)
        board.receive(ReplyClaims(offers: [try world.offer()], statuses: []))
        var (can, cannot) = (0, 0)
        for text in ReplyComposerTests.tableTexts() {
            board.edit(ReplyWorld.slot, text: text)
            let card: ReplyCard = try #require(board.cards(at: world.clock.now).first)
            let composer: ReplyComposer = try #require(card.composer)
            #expect(composer.text.isEmpty == composer.bytes.isEmpty, "\(text.debugDescription)")
            #expect(!card.canSend || !composer.text.isEmpty, "\(text.debugDescription)")
            if card.canSend { can += 1 } else { cannot += 1 }
        }
        #expect(can > 60 && cannot > 60, "vacuity: \(can) can be sent, \(cannot) cannot")
    }

    /// On the screen: with a draft the preview's header is read, a heading, and
    /// the preview after it, whatever the rule says of the draft; with none
    /// neither is, and Send is read as off. So a Send that is on has both.
    @Test func theHeaderIsReadWithThePreviewAlone() async throws {
        let header: String = ReplyScreen.previewHeader
        let above: [String] = ["notes", "Idle — offered 1 min ago", "Claude's last message", "All 12 tests pass.", "Your reply", "Your reply"]
        try await Self.page(.init(cards: [ReplyShieldTests.card(1, "")])) { page in
            for text in ["", "y", "/yes", "", "two\nlines", " "] {
                let card: ReplyCard = ReplyShieldTests.card(1, text)
                try await page.show { $0.cards = [card] }
                let verdict: String = ReplyScreen.verdictLine(try #require(card.composer).verdict).spoken
                let expected: [String] = above + (text.isEmpty ? [] : [header, text]) + [verdict, "Send with Face ID"]
                #expect(page.words == expected, "\(text.debugDescription): \(page.words)")
                let headings: [String] = ["notes", "Claude's last message", "Your reply"] + (text.isEmpty ? [] : [header])
                #expect(page.headings == headings, "\(text.debugDescription): \(page.headings)")
                let isOn: Bool = try !#require(page.sends.first).accessibilityTraits.contains(.notEnabled)
                #expect(isOn == card.canSend && (!isOn || page.words.contains(header)), "\(text.debugDescription)")
            }
        }
    }

    /// With an empty draft the header's place holds no ink, and the verdict
    /// begins where the preview does once there is a draft. The first character
    /// moves nothing by the header: the header comes into that very place, the
    /// field stays, and all that is under it goes down by the preview and the space
    /// over it. What stays together over the keyboard reaches from the field to the
    /// verdict, with the header's place in it, for every draft. A draft emptied
    /// again is as it was at first.
    @Test(arguments: sizes, AnswerPlacesTests.phones) func theFirstCharacterMovesNothingByTheHeader(_ size: DynamicTypeSize, _ width: CGFloat) async throws {
        // Low enough to be drawn in one picture.
        let screen = CGSize(width: width, height: size == .large ? 700 : 2_000)
        try await Self.page(.init(cards: [ReplyShieldTests.card(1, "")]), size, screen: screen) { page in
            let send = "Send with Face ID"
            let (field, part) = try page.field()
            let verdict: CGRect = try page.frame("Type a reply")
            let below: CGRect = try page.frame(send)
            let without: Picture = try await page.live.picture()

            try await page.show { $0.cards = [ReplyShieldTests.card(1, "y")] }
            let header: CGRect = try page.frame(ReplyScreen.previewHeader)
            let preview: CGRect = try page.frame("y")
            let with: Picture = try await page.live.picture()
            let now: (frame: CGRect, part: CGFloat) = try page.field()
            #expect(now.frame == field, "\(now.frame), not \(field)")
            #expect(abs(verdict.minY - preview.minY) < 1, "the verdict began at \(verdict.minY), the preview at \(preview.minY)")
            #expect(abs(header.minY - field.maxY - Self.space) < 1 && abs(verdict.minY - header.maxY - Self.space) < 1, "\(field) \(header) \(verdict)")
            let (down, wanted): (CGFloat, CGFloat) = (try page.frame(send).minY - below.minY, preview.height + Self.space)
            #expect(abs(down - wanted) < 1.5, "Send went down by \(down), and the preview and its space are \(wanted)")

            // What is not the card's surface at a place, from edge to edge of what
            // the card holds.
            let surface: UInt32 = PaletteLint.SRGB(Self.theme.surface, .light).hex
            let inside: CGFloat = Self.theme.margin + Self.theme.rowPadding
            @MainActor func inked(_ picture: Picture, _ place: CGRect) -> Int {
                let across: Range<Int> = Int(inside * page.live.scale)..<Int((width - inside) * page.live.scale)
                let down: Range<Int> = Int(place.minY * page.live.scale)..<Int(place.maxY * page.live.scale)
                return down.reduce(0) { $0 + across.count - picture.count(surface, x: across, y: $1, slack: 6) }
            }
            try #require(preview.maxY < screen.height, "vacuity: in the picture")
            #expect(inked(without, header) == 0, "\(inked(without, header)) pixels in the header's place")
            #expect(inked(with, header) > 200 && inked(with, preview) > 20, "both are drawn: \(inked(with, header)), \(inked(with, preview))")

            let under: CGRect = try page.frame("Ready to send")
            #expect(abs(part - (verdict.maxY - field.minY)) < 1.5, "\(part), from \(field) to \(verdict)")
            #expect(abs(now.part - (under.maxY - field.minY)) < 1.5, "\(now.part), from \(field) to \(under)")
            #expect(abs(now.part - part - wanted) < 1.5, "\(part), then \(now.part)")

            // The draft emptied again: as at first, and a touch at that place
            // comes to no field and no control.
            try await page.show { $0.cards = [ReplyShieldTests.card(1, "")] }
            let again: Picture = try await page.live.picture()
            let (last, line): ((frame: CGRect, part: CGFloat), CGRect) = (try page.field(), try page.frame("Type a reply"))
            #expect(inked(again, header) == 0, "\(inked(again, header)) pixels")
            #expect(last.frame == field && last.part == part && line == verdict, "\(last), \(line)")
            var touched: UIView? = page.window.hitTest(CGPoint(x: header.midX, y: header.midY), with: nil)
            try #require(touched != nil, "vacuity: on the page")
            while let view = touched {
                #expect(!(view is UITextView) && !(view is UIControl), "\(view)")
                touched = view.superview
            }
        }
    }

    // MARK: Send's glyph

    /// Send and Send again carry the glyph of the biometric this iPhone has, as
    /// the button's face draws it, and VoiceOver reads the words alone.
    @Test(arguments: [BiometryKind.faceID, .touchID], sizes) func sendCarriesItsBiometricsGlyph(_ kind: BiometryKind, _ size: DynamicTypeSize) async throws {
        let other: BiometryKind = kind == .faceID ? .touchID : .faceID
        for again in [false, true] {
            var composer = ReplyComposer()
            composer.edit("yes")
            if again { composer.freeze() }
            let card = ReplyCard(id: "1", slot: ReplyShieldTests.slot(1), kind: .open(ReplyScreenTests.offer), composer: composer, canSend: true,
                                 write: again ? .mayHaveLanded : .none, status: nil)
            let words: String = ReplyScreen.sendTitle(kind, again: again)
            try await Self.page(.init(cards: [card], biometry: .available(kind)), size, screen: CGSize(width: 375, height: 2_600)) { page in
                #expect(page.sends.map(\.accessibilityLabel) == [words], "\(page.words)")
                #expect(page.words.filter { $0.contains(kind.name) } == [words] && !page.words.contains { $0.contains(other.name) }, "\(page.words)")
                let button: CGRect = try #require(Accessible.frames(page.window)[words])
                try #require(button.maxY < 2_600, "vacuity: in the picture")
                let scale: CGFloat = page.live.scale
                /// How much of each column of a button's face, inside its border, is
                /// in the accent.
                @MainActor func columns(_ picture: Picture, _ face: CGRect) -> [Int] {
                    let inside: CGRect = face.insetBy(dx: 12, dy: 12)
                    let accent: UInt32 = PaletteLint.SRGB(Self.theme.accent, .light).hex
                    let down: Range<Int> = Int((inside.minY * scale).rounded())..<Int((inside.maxY * scale).rounded())
                    return (Int((inside.minX * scale).rounded())..<Int((inside.maxX * scale).rounded())).map { x in
                        down.reduce(0) { $0 + picture.count(accent, x: x..<(x + 1), y: $1, slack: 60) }
                    }
                }
                @MainActor func alone(_ symbol: String?) throws -> [Int] {
                    let face = Button(action: {}) {
                        if let symbol { Label { Text(verbatim: words) } icon: { Image(systemName: symbol) } } else { Text(verbatim: words) }
                    }.buttonStyle(RequestButtonStyle(emphasis: .accent))
                    let picture: Picture = try #require(TextProbe.picture(face, width: button.width, size: size, scale: scale))
                    return columns(picture, CGRect(x: 0, y: 0, width: button.width, height: CGFloat(picture.height) / scale))
                }
                /// How far two are apart, laid on each other to a pixel.
                @MainActor func apart(_ one: [Int], _ two: [Int]) -> Int {
                    (-2...2).map { by in one.indices.reduce(0) { $0 + abs(one[$1] - (two.indices.contains($1 + by) ? two[$1 + by] : 0)) } }.min() ?? .max
                }
                let shown: [Int] = columns(try await page.live.picture(), button)
                let (own, others, none) = (try alone(kind.symbol), try alone(other.symbol), try alone(nil))
                try #require(abs(shown.count - own.count) <= 1 && own.reduce(0, +) > 500, "vacuity: \(shown.count) \(own.count)")
                let (near, far, bare): (Int, Int, Int) = (apart(shown, own), apart(shown, others), apart(shown, none))
                #expect(near * 3 < far && near * 3 < bare, "\(words), \(size): \(near) from its own glyph's, \(far) from the other's, \(bare) from none")
            }
        }
    }

    // MARK: The last minute

    static let end: Date = ReplyScreenTests.offer.expiresAt

    /// The line is drawn from under one whole minute before the offer's end on,
    /// and not at a whole minute; with Send on, with Send off, and over a draft
    /// that can only be sent again; under Send and read right after it, once.
    @Test func theLastMinuteIsSaidUnderSend() async throws {
        var frozen = ReplyComposer()
        frozen.edit("yes")
        frozen.freeze()
        let again = ReplyCard(id: "1", slot: ReplyShieldTests.slot(1), kind: .open(ReplyScreenTests.offer), composer: frozen, canSend: true, write: .mayHaveLanded,
                              status: nil)
        let failed = ReplyCard(id: "1", slot: ReplyShieldTests.slot(1), kind: .open(ReplyScreenTests.offer), composer: ReplyShieldTests.card(1).composer,
                               canSend: true, write: .unsent, status: nil)
        for card in [ReplyShieldTests.card(1), ReplyShieldTests.card(1, ""), again, failed] {
            try await Self.page(.init(cards: [card])) { page in
                let send: String = try #require(page.sends.first?.accessibilityLabel)
                for (left, isLast) in [(540, false), (61, false), (60, false), (59.999, true), (30, true), (1, true), (60.5, false)] as [(TimeInterval, Bool)] {
                    try await page.show { $0.now = Self.end.addingTimeInterval(-left) }
                    let words: [String] = page.words
                    #expect(words.filter { $0 == Self.last }.count == (isLast ? 1 : 0), "\(left): \(words)")
                    guard isLast else { continue }
                    let at: Int = try #require(words.firstIndex(of: send))
                    #expect(words[at + 1] == Self.last, "\(left): right after Send: \(words)")
                    let (button, line): (CGRect, CGRect) = (try page.frame(send), try page.frame(Self.last))
                    #expect(line.minY >= button.maxY, "\(left): \(line), under \(button)")
                }
            }
        }
    }

    /// Where Send is not drawn the line is not either: with no match possible,
    /// where a line stands in Send's place; on an open card with no composer; and
    /// on an ended one.
    @Test func theLastMinuteIsSaidOnlyWhereSendIs() async throws {
        let now: Date = Self.end.addingTimeInterval(-30)
        try await Self.page(.init(cards: [ReplyShieldTests.card(1)], now: now)) { page in
            #expect(page.sends.count == 1 && page.words.contains(Self.last), "vacuity: \(page.words)")
            for kind: BiometryKind? in [nil, .faceID, .touchID] {
                try await page.show { $0.biometry = .unavailable(kind) }
                #expect(page.sends.isEmpty && page.words.contains(ReplyScreen.unavailableLine(kind).spoken), "vacuity: \(page.words)")
                #expect(!page.words.contains(Self.last), "\(page.words)")
            }
            try await page.show { $0.biometry = .available(.faceID) }
            let without: [ReplyCard] = [.confirming, .sending, .sent].map { ReplyScreenTests.card(write: $0) }
                + [ReplyScreenTests.card(status: .withdrawn), ReplyScreenTests.endedCard(.expired)]
            for card in without {
                try await page.show { $0.cards = [card] }
                #expect(page.sends.isEmpty && !page.words.contains(Self.last), "\(card.write), \(String(describing: card.status)): \(page.words)")
            }
        }
    }

    /// The line comes under what stands and moves none of it, at either text
    /// size, with the page at its top and at its end: the field, the preview, the
    /// verdict and Send stay, the page keeps its place, and what stays together
    /// over the keyboard is as tall; nothing is asked of the page.
    @Test(arguments: sizes) func theLastMinuteMovesNothingAboveIt(_ size: DynamicTypeSize) async throws {
        let read: [String] = ["Your reply", ReplyScreen.previewHeader, "yes", "Ready to send", "Send with Face ID"]
        for isAtEnd in [false, true] {
            try await Self.page(.init(cards: [ReplyShieldTests.card(1)], now: Self.end.addingTimeInterval(-61)), size, screen: CGSize(width: 375, height: 667)) { page in
                let scroll: UIScrollView = try #require(page.live.scrollView)
                if isAtEnd {
                    scroll.contentOffset.y = max(-scroll.adjustedContentInset.top, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
                    try await page.live.run()
                }
                @MainActor func places() throws -> [CGRect] { [try page.field().frame] + (try read.map(page.frame)) }
                let (before, offset, part, tall) = (try places(), scroll.contentOffset, try page.field().part, scroll.contentSize.height)
                var told = 0
                try #require((page.fields.first?.delegate as? ReplyTextInput.Coordinator)?.part).grown = { told += 1 }
                let name = "\(size), at its end: \(isAtEnd)"
                page.model.value.now = Self.end.addingTimeInterval(-59)
                // From the redraw on, not only once all has come to rest.
                for step in 0..<20 {
                    try await page.live.run(for: .milliseconds(20))
                    let now: [CGRect] = try places()
                    #expect(now == before && scroll.contentOffset == offset, "\(name), step \(step): \(now), not \(before); \(scroll.contentOffset), not \(offset)")
                }
                #expect(page.words.contains(Self.last) && scroll.contentSize.height > tall, "vacuity: \(name): the line is there")
                let still: CGFloat = try page.field().part
                #expect(still == part && told == 0, "\(name): \(still), not \(part), told \(told) times")
            }
        }
    }

    /// The redraw it comes with moves no Send but those of the cards below: a
    /// card's own Send, and one above, keep the time they have stood; one below
    /// goes down by the line and the space over it, and its time starts anew.
    @Test func theLastMinuteStartsOnlyTheSendsBelowAnew() async throws {
        let world = try ReplyWorld()
        func card(_ slot: [UInt8], _ minted: Int) throws -> ReplyCard {
            let offer: VerifiedOffer = try world.verified(try world.offer(slot: slot, minted: minted, expires: minted + 600))
            return ReplyCard(id: "\(minted)", slot: slot, kind: .open(offer), composer: ReplyShieldTests.card(1).composer, canSend: true, write: .none, status: nil)
        }
        let (early, late): (ReplyCard, ReplyCard) = (try card(ReplyWorld.slot, ReplyWorld.minted), try card(ReplyWorld.otherSlot, ReplyWorld.minted + 30))
        // Both a whole minute and more from their ends; then the earlier one in
        // its last.
        let (before, after): (Date, Date) = (Self.end.addingTimeInterval(-61), Self.end.addingTimeInterval(-59))
        for (cards, stands) in [([late, early], [late.slot, early.slot]), ([early, late], [early.slot])] {
            try await Self.page(.init(cards: cards, now: before)) { page in
                page.uptime.advance(TouchShield.time)
                #expect(page.taken() == cards.map(\.slot), "vacuity: both stood")
                page.uptime.advance(100)
                let places: [CGFloat] = page.sends.map(\.accessibilityFrame.minY)
                let tall: CGFloat = try #require(page.live.scrollView).contentSize.height
                try await page.show { $0.now = after }
                #expect(page.words.filter { $0 == Self.last }.count == 1, "\(page.words)")
                #expect(page.taken() == stands, "\(page.taken())")
                let down: [CGFloat] = zip(page.sends.map(\.accessibilityFrame.minY), places).map { $0 - $1 }
                // The line and its space, which the page is longer by.
                let by: CGFloat = try #require(page.live.scrollView).contentSize.height - tall
                let line: CGFloat = try page.frame(Self.last).height
                #expect(by >= line + Self.space - 1 && by < line + Self.space * 2, "\(by), and the line is \(line)")
                #expect(down[0] == 0 && abs(down[1] - (stands.count == 2 ? 0 : by)) < 1, "\(down), and the page is longer by \(by)")
                page.uptime.advance(TouchShield.time)
                #expect(page.taken() == cards.map(\.slot), "full")
            }
        }
    }

    /// The board's cards for the moment `now`, on the screen: whose card says that
    /// it is the last minute, from the top.
    static func saysLast(_ board: ReplyBoard, at now: Date) async throws -> [Bool] {
        let cards: [ReplyCard] = board.cards(at: now)
        var says: [Bool] = []
        try await page(.init(cards: cards, now: now)) { page in
            // Each open card's words begin at its label, and an ended one's too.
            says = page.words.split(separator: "notes", omittingEmptySubsequences: false).dropFirst().map { $0.contains(last) }
        }
        try #require(says.count == cards.count, "\(says), \(cards.count) cards")
        return says
    }

    /// The board's own clock over two offers: it redraws just after each offer's
    /// end less a minute, and the line is drawn at that redraw and not at the one
    /// before. Two offers that end 30 s apart; and an offer whose card leaves 1 s
    /// before the other's end.
    @Test(arguments: [30, 601]) func theLastMinuteIsSaidAtItsMomentForEveryOffer(_ apart: Int) async throws {
        let world = try ReplyWorld()
        let board = ReplyBoardTests.board(world)
        let first: ReplyOfferClaim = try world.offer()
        let second: ReplyOfferClaim = try world.offer(slot: ReplyWorld.otherSlot, minted: ReplyWorld.minted + apart, expires: ReplyWorld.expires + apart)
        board.receive(ReplyClaims(offers: [first, second], statuses: []))
        let waits = Notes<Date>()
        var drawn: [Date] = []
        world.clock.set(Self.end.addingTimeInterval(-200))
        await PendingRequestSheet.follow(clock: PendingRequestScreenTests.sheetClock(world.clock, waits: waits, stuck: 64),
                                         closes: { board.nextClose(after: $0) }, redraw: { drawn.append($0) })
        for (slot, claim) in [(ReplyWorld.slot, first), (ReplyWorld.otherSlot, second)] {
            let end = Date(timeIntervalSince1970: TimeInterval(claim.expires))
            let moment: Date = PendingRequestSheet.justAfter(end.addingTimeInterval(-60))
            let at: Int = try #require(drawn.firstIndex(of: moment), "\(apart): a redraw just after \(claim.expires) less a minute: \(drawn.map(\.timeIntervalSince1970))")
            try #require(at > 0)
            for (now, isLast) in [(drawn[at - 1], false), (moment, true)] {
                let row: Int = try #require(board.cards(at: now).firstIndex { $0.slot == slot && $0.openOffer != nil })
                let says: [Bool] = try await Self.saysLast(board, at: now)
                #expect(says[row] == isLast, "\(apart), \(claim.expires), at \(now.timeIntervalSince1970): \(says)")
            }
        }
        #expect(drawn.last.map { board.nextClose(after: $0) } == .some(nil), "it runs to its end")
    }

    /// On the board's own sheet: a second before the offer's end the line is
    /// drawn; at the end it is not, because no card is open then, with a status
    /// and without one.
    /// AMENDED (#452, deliberate): one card at the end, not open, without a status
    /// too (was: no card without one).
    @Test(arguments: [false, true]) func theOffersEndEndsTheLine(_ hasStatus: Bool) async throws {
        try await Accessible.on {
            let world = try ReplyWorld()
            let board = ReplyBoardTests.board(world)
            board.receive(ReplyClaims(offers: [try world.offer()], statuses: []))
            let date: TestClock = world.clock
            date.set(Self.end.addingTimeInterval(-61))
            // A wait that ends as the test's date comes to its moment.
            let clock = SheetClock(now: { date.now }) { moment in while date.now < moment { try await Task.sleep(for: .milliseconds(5)) } }
            let live = try LiveView(ReplySheet(board: board, waiting: 0, clock: clock, touchClock: TestUptime().clock).environment(\.scenePhase, .active),
                                    size: ReplyShieldTests.page)
            defer { live.close() }
            @MainActor func says(_ isSaid: Bool) async throws -> Bool { try await Accessible.wait(live) { Accessible.words(live.window).contains(Self.last) == isSaid } }
            let isUp: Bool = try await Accessible.wait(live) { !Accessible.buttons(live.window, "Send").isEmpty }
            #expect(isUp && !Accessible.words(live.window).contains(Self.last), "61 s before: \(Accessible.words(live.window))")
            date.set(Self.end.addingTimeInterval(-59))
            #expect(try await says(true), "59 s before: \(Accessible.words(live.window))")
            date.set(Self.end.addingTimeInterval(-1))
            try await live.run(for: .milliseconds(200))
            #expect(try await says(true) && board.cards(at: date.now).first?.openOffer != nil, "1 s before: \(Accessible.words(live.window))")
            date.set(Self.end)
            if hasStatus { board.receive(ReplyClaims(offers: [], statuses: [try world.status(.expired)])) }
            let cards: [ReplyCard] = board.cards(at: date.now)
            #expect(cards.count == 1 && cards.allSatisfy { $0.openOffer == nil }, "no card is open at the end")
            #expect(try await says(false), "at the end: \(Accessible.words(live.window))")
        }
    }

    /// On the board's own sheet, a draft typed through the board: as the clock
    /// passes the offer's end its card stays, and reads its label, when it was
    /// offered, that its time ran out on this iPhone and that the draft was not
    /// sent. Its field has left the page, and with it Send and the last minute's
    /// line (#452).
    @Test func theOffersEndIsSaidWhereItsDraftWas() async throws {
        try await Accessible.on {
            let world = try ReplyWorld()
            let board = ReplyBoardTests.board(world)
            board.receive(ReplyClaims(offers: [try world.offer()], statuses: []))
            board.edit(ReplyWorld.slot, text: ReplyBoardTests.text)
            let date: TestClock = world.clock
            date.set(Self.end.addingTimeInterval(-30))
            let clock = SheetClock(now: { date.now }) { moment in while date.now < moment { try await Task.sleep(for: .milliseconds(5)) } }
            let live = try LiveView(ReplySheet(board: board, waiting: 0, clock: clock, touchClock: TestUptime().clock).environment(\.scenePhase, .active),
                                    size: ReplyShieldTests.page)
            defer { live.close() }
            /// What is read of the page, without the bar's title and Done.
            @MainActor func words() -> [String] { Accessible.words(live.window).filter { ![ReplyScreen.title, ReplySheet.done].contains($0) } }
            @MainActor func field() -> UITextView? { ReplyFieldTests.field(in: live.window) }
            let isUp: Bool = try await Accessible.wait(live) { !Accessible.buttons(live.window, "Send").isEmpty && field() != nil }
            try #require(isUp && words().contains(ReplyBoardTests.text) && words().contains(Self.last), "vacuity: \(words())")
            let typedIn: UITextView = try #require(field())
            date.set(Self.end)
            let expected: [String] = ["notes", "Offered 10 min ago", ReplyScreenTests.time, ReplyScreenTests.draft]
            let isSaid: Bool = try await Accessible.wait(live) { words() == expected }
            #expect(isSaid, "\(words())")
            #expect(Accessible.buttons(live.window, "Send").isEmpty && field() == nil && typedIn.window == nil)
        }
    }
}
