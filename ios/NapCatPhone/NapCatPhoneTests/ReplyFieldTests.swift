import Combine
import Foundation
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// What the page brings over the keyboard while a reply is typed (#415): the
/// field, the preview of exactly what is sent and the line that says whether
/// it can be, together where they fit; where they do not, the line being
/// typed.
@MainActor @Suite struct ReplyFieldTests {
    static let visible = ReplyScreenTests.visible
    static func band(_ top: CGFloat, _ height: CGFloat) -> CGRect { ReplyScreenTests.band(top, height) }
    static func target(_ field: CGRect, line: CGRect, part: CGFloat, typing: Bool = false) -> CGRect? {
        ReplyScreenTests.target(field, line: line, part: part, typing: typing)
    }

    // MARK: Where the page goes

    /// The keyboard brings the field and all that is under it down to the
    /// verdict, with the same space; as the reply is typed nothing moves
    /// while the line being typed and the verdict are in sight, and both come
    /// back once one of them is not.
    @Test func theVerdictComesWithTheField() {
        for top: CGFloat in [700, 400, 60] {
            #expect(Self.target(Self.band(top, 88), line: Self.band(top + 8, 20), part: 200) == Self.band(top - 16, 232), "\(top)")
        }
        #expect(Self.target(Self.band(200, 88), line: Self.band(208, 20), part: 200) == nil)
        #expect(Self.target(Self.band(200, 88), line: Self.band(208, 20), part: 200, typing: true) == nil)
        let low = Self.band(400, 88)
        #expect(ReplyScreenTests.target(low, line: Self.band(408, 20), typing: true) == nil, "vacuity: the line alone is in sight")
        #expect(Self.target(low, line: Self.band(408, 20), part: 200, typing: true) == Self.band(384, 232), "the verdict under the keyboard")
        let cut = Self.band(60, 88)
        #expect(Self.target(cut, line: Self.band(120, 20), part: 200, typing: true) == nil, "the last line and the verdict in sight")
    }

    /// Where the whole does not fit over the keyboard, the line being typed
    /// comes with all that is under it; where that does not either, the whole
    /// field; and where the field does not, that line.
    @Test func whatDoesNotFitGivesWayFromTheTop() {
        let field = Self.band(500, 88)
        #expect(Self.target(field, line: Self.band(560, 20), part: 440) == Self.band(544, 412), "from the typed line down")
        #expect(Self.target(field, line: Self.band(560, 20), part: 600) == Self.band(484, 120), "the field alone")
        #expect(Self.target(field, line: Self.band(560, 20), part: 600) == ReplyScreenTests.target(field, line: Self.band(560, 20)))
        let tall = Self.band(200, 409)
        #expect(Self.target(tall, line: Self.band(540, 60), part: 900) == Self.band(524, 92), "the typed line")
        #expect(Self.target(tall, line: Self.band(540, 60), part: 900) == ReplyScreenTests.target(tall, line: Self.band(540, 60)))
    }

    /// Over many heights of the field, of what is under it and of what the page
    /// shows: the line being typed is brought in every case, with its space;
    /// what is brought is the first that fits; and wherever the verdict is
    /// brought, the whole preview over it is, up to the line being typed.
    @Test func theTypedLineIsBroughtAndTheVerdictNeverWithoutThePreview() {
        let (space, top): (CGFloat, CGFloat) = (ReplyScreenTests.space, 900)
        for room: CGFloat in [180, 260, 440, 700] {
            let visible = CGRect(x: 0, y: 100, width: 400, height: room)
            for height: CGFloat in [88, 180, 409] {
                for part in stride(from: height + 40, through: 1_000, by: 20) {
                    for offset in stride(from: CGFloat(8), through: height - 28, by: 20) {
                        for typing in [false, true] {
                            let line: CGRect = Self.band(top + offset, 20)
                            let found: CGRect? = ReplyTextInput.target(field: Self.band(top, height), line: line, part: part, visible: visible, margin: space,
                                                                       typing: typing)
                            let name = "\(room) \(height) \(part) \(offset) \(typing)"
                            guard let target = found else { Issue.record("\(name): under the keyboard, and left there"); return }
                            guard target.minY <= line.minY - space, target.maxY >= line.maxY + space, target.height <= max(visible.height, 52) else {
                                Issue.record("\(name): the line being typed is not brought: \(target)")
                                return
                            }
                            let fits: [Bool] = [part + 2 * space <= room, part - offset + 2 * space <= room, height + 2 * space <= room]
                            let wanted: [CGRect] = [Self.band(top - space, part + 2 * space), Self.band(top + offset - space, part - offset + 2 * space),
                                                    Self.band(top - space, height + 2 * space)]
                            let first: CGRect = zip(fits, wanted).first { $0.0 }?.1 ?? Self.band(top + offset - space, 20 + 2 * space)
                            guard target == first else { Issue.record("\(name): \(target), not \(first)"); return }
                        }
                    }
                }
            }
        }
    }

    // MARK: When the page moves

    /// While the field is edited, a verdict that moved (a preview with a line
    /// more, a longer warning) is followed; not before the field has the
    /// focus, and not after.
    @Test func theVerdictIsFollowedWithTheFocusAlone() async {
        let part = DraftPart()
        let world = ReplyScreenTests.World(tops: [700], part: part)
        let (field, coordinator) = (world.fields[0], world.coordinators[0])
        coordinator.reduceMotion = true
        part.height = 180
        await ReplyScreenTests.turn()
        #expect(world.page.asked.isEmpty, "no focus yet")
        field.hasFocus = true
        coordinator.textViewDidBeginEditing(field)
        await world.keyboardSettled()
        #expect(world.page.asked.map(\.target) == [Self.band(684, 212)])
        #expect(world.page.contentOffset.y == 556, "700 + 180 + 16 - 340")
        part.height = 220
        #expect(world.page.asked.count == 1, "nothing before the turn")
        await ReplyScreenTests.turn()
        #expect(world.page.asked.map(\.target) == [Self.band(684, 212), Self.band(684, 252)])
        part.height = 220
        await ReplyScreenTests.turn()
        #expect(world.page.asked.count == 2, "the same place again")
        coordinator.textViewDidEndEditing(field)
        part.height = 260
        await ReplyScreenTests.turn()
        #expect(world.page.asked.count == 2, "the focus gone")
        field.hasFocus = false
        coordinator.textViewDidBeginEditing(field)
        part.height = 300
        await ReplyScreenTests.turn()
        #expect(world.page.asked.count == 2)
    }

    /// The page goes a long way in one step, and a short one with the
    /// system's animation; under Reduce Motion each in one step.
    @Test func aLongWayIsOneStep() async {
        for (top, isFar): (CGFloat, Bool) in [(400, false), (700, false), (1_600, true)] {
            for reduceMotion in [false, true] {
                let world = ReplyScreenTests.World(tops: [top])
                world.coordinators[0].reduceMotion = reduceMotion
                world.fields[0].hasFocus = true
                await world.keyboardSettled()
                #expect(world.page.asked.map(\.target) == [Self.band(top - 16, 120)], "\(top)")
                #expect(world.page.asked.map(\.animated) == [!isFar && !reduceMotion], "\(top), Reduce Motion \(reduceMotion)")
            }
        }
        // Up the page as well.
        let world = ReplyScreenTests.World(tops: [60])
        world.page.contentOffset.y = 1_500
        world.fields[0].hasFocus = true
        await world.keyboardSettled()
        #expect(world.page.asked.map(\.animated) == [false])
    }

    // MARK: On screen

    /// What the coordinator is told of reaches from the field over the preview
    /// to the verdict, and grows with the preview.
    @Test func thePartIsAsTallAsWhatIsUnderTheField() async throws {
        var heights: [CGFloat] = []
        let between: CGFloat = ThemeID.fallback.theme.innerGap * 2
        for text in ["", "one", "one\ntwo\nthree"] {
            let live = try LiveView(ReplyScreen(cards: [ReplyShieldTests.card(1, text)], now: .now, biometry: .available(.faceID), waiting: 0, terms: Accessible.terms,
                                                edit: { _, _ in }, send: { _ in }), size: CGSize(width: 375, height: 667))
            defer { live.close() }
            let field: UITextView? = { @MainActor (view: UIView) in Self.field(in: view) }(live.view)
            let coordinator = try #require(field?.delegate as? ReplyTextInput.Coordinator)
            _ = try await Accessible.wait(live) { (coordinator.part?.height ?? 0) > 0 }
            try await live.run()
            let part: CGFloat = try #require(coordinator.part).height
            #expect(part > (field?.bounds.height ?? .infinity) + 2 * between, "\(text.debugDescription): \(part)")
            heights.append(part)
        }
        #expect(heights == heights.sorted() && Set(heights).count == 3, "\(heights)")
    }

    static func field(in view: UIView) -> UITextView? { (view as? UITextView) ?? view.subviews.lazy.compactMap(field).first }
}

/// With a real keyboard over the page, one after the other with every screen
/// that takes the focus.
extension ReplyShieldTests {
    /// Whether the screen is free of any keyboard, by the system's own words,
    /// from the first page that asks on. A row that measures the page takes
    /// the focus only then, so that the one keyboard over it is its own.
    @MainActor final class Keyboard {
        static let system = Keyboard()

        private(set) var isAway = true
        private var words: [AnyCancellable] = []

        init() {
            words = [NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification).sink { [weak self] _ in self?.isAway = false },
                     NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification).sink { [weak self] _ in self?.isAway = true }]
        }
    }

    @MainActor @Suite struct ReplyOverKeyboardTests {
        /// The board's sheet on the whole screen, its field typed in, and what
        /// the system says of the keyboard's place.
        @MainActor final class Typing {
            let world: ReplyWorld
            let board: ReplyBoard
            let live: LiveView
            private(set) var keyboard: CGRect = .null
            /// How long the page was waited for once the keyboard stood, until
            /// it ended at the row: no turn where it did at the first look.
            private(set) var turns = 0
            private var word: AnyCancellable?

            init(text: DynamicTypeSize) throws {
                world = try ReplyWorld()
                board = ReplyBoardTests.board(world)
                board.receive(ReplyClaims(offers: [try world.offer()], statuses: []))
                let screen: CGSize = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first).screen.bounds.size
                live = try LiveView(ReplyShieldTests.sheet(board, world, TestUptime()), size: screen, text: text)
                word = NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification).sink { [weak self] said in
                    self?.keyboard = (said.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .null
                }
                live.window.makeKeyAndVisible()
            }

            func close() {
                field?.resignFirstResponder()
                live.close()
            }

            var field: UITextView? { ReplyFieldTests.field(in: live.view) }
            var composer: ReplyComposer? { board.cards(at: world.clock.now).first?.composer }

            /// The place the page shows, and what its field is told of the part
            /// that stays together: the page's own measure.
            struct Measure { let page: UIScrollView; let visible: CGRect; let field: CGRect; let line: CGRect; let part: CGFloat; let margin: CGFloat }
            func measure() throws -> Measure {
                let (page, field) = (try #require(live.scrollView), try #require(self.field))
                let coordinator = try #require(field.delegate as? ReplyTextInput.Coordinator)
                let caret: CGRect = field.caretRect(for: try #require(field.selectedTextRange).end)
                return Measure(page: page, visible: page.bounds.inset(by: page.adjustedContentInset), field: field.convert(field.bounds, to: page),
                               line: field.convert(caret, to: page), part: coordinator.part?.height ?? 0, margin: coordinator.margin)
            }

            /// Where the keyboard's row is drawn on the screen: the upper edge of
            /// all that stands over the page.
            var row: CGRect { field?.inputAccessoryView.map { $0.convert($0.bounds, to: live.window.screen.coordinateSpace) } ?? .null }

            /// Where the page ends over the keyboard, by its own measure.
            func end() throws -> CGFloat {
                let measure = try self.measure()
                return measure.page.convert(measure.visible, to: nil).maxY
            }

            /// Where all of these stand, for a row that fails.
            func places() throws -> String {
                let (end, offset): (CGFloat, CGFloat) = (try self.end(), try self.measure().page.contentOffset.y)
                let page = "the page ends at \(end) (waited for: \(turns) turns)"
                return "\(page), its keyboard's row is at \(row), the keyboard was said to be at \(keyboard), the page is scrolled to \(offset)"
            }

            /// Puts the focus into the field once the keyboard before has gone,
            /// and waits until the system says that a keyboard stands and the
            /// page ends where its row begins. A software keyboard: taller than
            /// the row.
            func begins() async throws {
                _ = try await Accessible.wait(live) { self.field != nil && Keyboard.system.isAway }
                try #require(Keyboard.system.isAway, "vacuity: the keyboard before has gone")
                let field: UITextView = try #require(self.field)
                try #require(field.becomeFirstResponder())
                _ = try await Accessible.wait(live) { !self.keyboard.isNull }
                let height: CGFloat = try #require(field.inputAccessoryView).bounds.height
                try #require(!keyboard.isNull && keyboard.height > height, "vacuity: a software keyboard stood: \(keyboard), the row \(height) high")
                var looks = 0
                let isKnown: Bool = try await Accessible.wait(live) {
                    looks += 1
                    return AnswerPlacesTests.same(try self.end(), self.row.minY)
                }
                turns = looks - 1
                let places: String = try self.places()
                try #require(isKnown, "vacuity: the page ends where the keyboard's row begins: \(places)")
            }

            /// Types `text` in place of what stands, and waits until the page has
            /// it and has come to rest.
            func types(_ text: String) async throws {
                let field: UITextView = try #require(self.field)
                field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument)
                field.insertText(text)
                try #require(composer?.text == text, "vacuity: the board has the reply")
                var (place, still) = (CGFloat.nan, 0)
                let isAtRest: Bool = try await Accessible.wait(live) {
                    let now: CGFloat = try self.measure().page.contentOffset.y
                    still = now == place ? still + 1 : 0
                    place = now
                    return still >= 4
                }
                let places: String = try self.places()
                try #require(isAtRest, "vacuity: the page has come to rest: \(places)")
            }
        }

        static let short = "yes"
        static let wrapped = "Run the tests again, and tell me which of them fail and why."
        static let refused = "/yes"

        /// Over a real keyboard: a short, a wrapped and a refused reply keep the
        /// field, the whole preview and the verdict over it, wherever the three
        /// fit by the page's own measure; where they do not, the page brings the
        /// line being typed there. At the default text size they fit.
        @Test(arguments: DynamicTypeSize.allCases.filter { $0 >= .large }) func thePreviewAndTheVerdictStayOverTheKeyboard(_ size: DynamicTypeSize) async throws {
            try await Accessible.on {
                let typing = try Typing(text: size)
                defer { typing.close() }
                try await typing.begins()
                for text in [Self.short, Self.wrapped, Self.refused] {
                    try await typing.types(text)
                    let (measure, window) = (try typing.measure(), typing.live.window)
                    let composer: ReplyComposer = try #require(typing.composer)
                    let verdict: PhoneLine = ReplyScreen.verdictLine(composer.verdict)
                    let over: CGFloat = typing.keyboard.minY
                    let top: CGFloat = measure.page.convert(measure.visible, to: nil).minY
                    let line: CGRect = measure.page.convert(measure.line, to: nil)
                    let isWhole: Bool = measure.part + 2 * measure.margin <= measure.visible.height
                    let name = "\(size), \(composer.verdict): \(isWhole ? "the three" : "the line being typed")"
                    let places: String = try typing.places()
                    print("over the keyboard, \(Int(window.bounds.width)) points wide, \(name); \(places)")
                    #expect(size != .large || isWhole, "\(name): the three fit at the default size")
                    #expect(line.minY >= top && line.maxY <= over, "\(name): the line at \(line), the page from \(top); \(places)")
                    guard isWhole else { continue }
                    let preview: CGRect = try #require(Accessible.frame(of: text, in: window), "\(name): the preview")
                    let below: CGRect = try #require(Accessible.frame(of: verdict.spoken, in: window), "\(name): the verdict")
                    let field: CGRect = measure.page.convert(measure.field, to: nil)
                    #expect(field.minY >= top && field.maxY <= preview.minY && preview.maxY <= below.minY && below.maxY <= over,
                            "\(name): the field \(field), the preview \(preview), the verdict \(below), the page from \(top); \(places)")
                }
            }
        }

        /// A reply too long for the space, at the default size and at the
        /// largest: the page brings the line being typed over the keyboard, and
        /// the preview is there whole under it.
        @Test(arguments: [DynamicTypeSize.large, .accessibility5]) func aReplyTooLongHasItsLineBroughtOverTheKeyboard(_ size: DynamicTypeSize) async throws {
            try await Accessible.on {
                let typing = try Typing(text: size)
                defer { typing.close() }
                try await typing.begins()
                try await typing.types("line 1")
                let one: CGRect = try #require(Accessible.frame(of: "line 1", in: typing.live.window))
                let text: String = (1...30).map { "line \($0)" }.joined(separator: "\n")
                try await typing.types(text)
                let measure = try typing.measure()
                try #require(measure.part + 2 * measure.margin > measure.visible.height, "vacuity: it is too long for the space")
                let (top, over) = (measure.page.convert(measure.visible, to: nil).minY, typing.keyboard.minY)
                let line: CGRect = measure.page.convert(measure.line, to: nil)
                let places: String = try typing.places()
                #expect(line.minY >= top && line.maxY <= over, "\(size): the line at \(line), the page from \(top); \(places)")
                let preview: CGRect = try #require(Accessible.frame(of: text, in: typing.live.window))
                #expect(preview.height > 29 * one.height, "\(size): thirty lines, \(preview.height) high, and one is \(one.height)")
            }
        }

        // MARK: An offer that comes in before the keyboard is up

        /// He taps the field, and before the system says that the keyboard has
        /// come up an offer comes in above: the page keeps its place, and the
        /// draft, its slot and the focus stay. As the system says it, and a turn
        /// later, the page brings back what was pushed out of sight. No Send is
        /// on offer from the beginning on.
        @Test func anOfferBeforeTheKeyboardIsUpIsScrolledPastOnce() async throws {
            try await Accessible.on {
                let (world, uptime, words) = (try ReplyWorld(), TestUptime(), NotificationCenter())
                let gate = ScriptedBiometricGate()
                let board = ReplyBoardTests.board(world, gate: gate)
                let first = try world.offer()
                board.receive(ReplyClaims(offers: [first], statuses: []))
                board.edit(ReplyWorld.slot, text: "yes, do")
                let live = try LiveView(ReplyShieldTests.sheet(board, world, uptime), size: ReplyShieldTests.low)
                defer { live.close() }
                live.window.makeKeyAndVisible()
                @MainActor func fields(_ view: UIView) -> [UITextView] { ((view as? UITextView).map { [$0] } ?? []) + view.subviews.flatMap(fields) }
                _ = try await Accessible.wait(live) { fields(live.window).first?.text == "yes, do" }
                try await live.run()
                let (field, page) = (try #require(fields(live.window).first), try #require(live.scrollView))
                let coordinator = try #require(field.delegate as? ReplyTextInput.Coordinator)
                // The word is the test's, and the row stands alone: no keyboard
                // comes up under it in the system's own time.
                coordinator.followKeyboard(for: field, center: words)
                field.inputView = UIView(frame: .zero)
                @MainActor func shown() -> CGRect { page.bounds.inset(by: page.adjustedContentInset) }
                @MainActor func wanted() -> CGRect? {
                    ReplyTextInput.target(field: field.convert(field.bounds, to: page), line: .null, part: coordinator.part?.height ?? 0, visible: shown(),
                                          margin: coordinator.margin, typing: false)
                }
                let top: CGFloat = field.convert(field.bounds, to: page).minY - coordinator.margin
                page.contentOffset.y += min(top - shown().minY, page.contentSize.height - shown().maxY)
                try #require(field.becomeFirstResponder())
                // With every Send off, none takes anything, however far the clock
                // runs.
                @MainActor func takesNothing(_ name: String) async throws {
                    let isOff: Bool = try await Accessible.wait(live) {
                        Accessible.buttons(live.window, "Send").allSatisfy { $0.accessibilityTraits.contains(.notEnabled) }
                    }
                    try #require(isOff, "\(name): each Send is read as off")
                    try await Accessible.settle(live)
                    uptime.advance(1_000)
                    for send in Accessible.buttons(live.window, "Send") {
                        try Accessible.touch(send, in: live.window, began: uptime.now)
                        _ = send.accessibilityActivate()
                    }
                    try await live.run()
                    #expect(gate.requests.isEmpty, "\(name)")
                }
                try await takesNothing("the editing begun")
                let offset: CGPoint = page.contentOffset
                board.receive(ReplyClaims(offers: [first, try world.offer(slot: ReplyWorld.otherSlot, minted: ReplyWorld.minted + 30)], statuses: []))
                _ = try await Accessible.wait(live) { fields(live.window).count == 2 }
                try await live.run(for: .milliseconds(300))
                #expect(page.contentOffset.x == offset.x && AnswerPlacesTests.same(page.contentOffset.y, offset.y), "\(page.contentOffset), not \(offset)")
                try #require(wanted() != nil, "vacuity: it pushed the field and what is under it out of sight")
                try await takesNothing("the offer in")
                // In one step, so that where the page goes is read as it is asked;
                // the drawing before handed the coordinator the system's setting.
                coordinator.reduceMotion = true
                words.post(name: UIResponder.keyboardDidShowNotification, object: nil)
                await ReplyScreenTests.turn()
                try await live.run()
                #expect(wanted() == nil && page.contentOffset.y > offset.y,
                        "brought back: \(page.contentOffset), from \(offset); \(shown()) of \(page.contentSize.height) shows, \(String(describing: wanted())) is wanted")
                let cards: [ReplyCard] = board.cards(at: world.clock.now)
                #expect(cards.map(\.slot) == [ReplyWorld.otherSlot, ReplyWorld.slot] && cards.map { $0.composer?.text } == ["", "yes, do"])
                #expect(field.window === live.window && field.isFirstResponder && field.text == "yes, do")
                try await takesNothing("the keyboard up")
                field.resignFirstResponder()
            }
        }
    }
}
