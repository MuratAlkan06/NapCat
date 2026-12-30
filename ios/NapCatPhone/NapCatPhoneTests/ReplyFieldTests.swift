import Combine
import Foundation
import NapCatWire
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

    /// With no row over the keyboard, or one that begins at the page's lower
    /// edge or under it, the page ends where its inset says, however much that
    /// is, and what is brought into sight is asked for as it is.
    @Test func withNoRowOverThePageItEndsWhereItsInsetSays() throws {
        let page = CGRect(x: 0, y: 300, width: 400, height: 800)
        for top: CGFloat in [0, 60] {
            for bottom in stride(from: CGFloat(0), through: 700, by: 20) {
                let shown: CGRect = page.inset(by: UIEdgeInsets(top: top, left: 0, bottom: bottom, right: 0))
                for row: CGFloat? in [nil, page.maxY, page.maxY + 0.5, page.maxY + 44, page.maxY + 400] {
                    let (visible, past) = ReplyTextInput.space(page: page, shown: shown, row: row)
                    let name = "\(top) \(bottom) \(String(describing: row))"
                    #expect(visible == shown && past == 0, "\(name): \(visible), \(past)")
                    let found: CGRect? = ReplyTextInput.target(field: Self.band(1_300, 88), line: Self.band(1_308, 20), part: 200, visible: visible,
                                                               margin: ReplyScreenTests.space, typing: false)
                    let target: CGRect = try #require(found, "vacuity: it is out of sight")
                    #expect(ReplyTextInput.asked(target, past: past) == target, "\(name): \(target)")
                }
            }
        }
    }

    /// Where the row stands over the page, what the page shows ends at the
    /// row's upper edge, whether the inset has the page end over that edge, at
    /// it or under it; `past` is the one less the other. It is never less than
    /// nought high.
    @Test func thePageEndsAtTheRowOverTheKeyboard() {
        let (page, top): (CGRect, CGFloat) = (CGRect(x: 0, y: 300, width: 400, height: 800), 360)
        for row in stride(from: CGFloat(340), to: page.maxY, by: 20) {
            for wanted in stride(from: CGFloat(-120), through: 120, by: 10) where row + wanted >= top && row + wanted <= page.maxY {
                let shown = CGRect(x: 0, y: top, width: 400, height: row + wanted - top)
                let (visible, past) = ReplyTextInput.space(page: page, shown: shown, row: row)
                #expect(past == wanted, "\(row) \(wanted): \(past)")
                #expect(visible == CGRect(x: 0, y: top, width: 400, height: max(0, row - top)), "\(row) \(wanted): \(visible)")
            }
        }
    }

    /// The system's scroll, as its page has it: nothing where the rectangle is
    /// inside what the inset shows, else the least way that puts it there. A
    /// model, the test's own; the tests over a real keyboard have the real one.
    static func way(to asked: CGRect, in shown: CGRect) -> CGFloat {
        if asked.minY >= shown.minY && asked.maxY <= shown.maxY { return 0 }
        return asked.maxY > shown.maxY ? asked.maxY - shown.maxY : asked.minY - shown.minY
    }

    /// Over many heights of the field, of what is under it and of the room over
    /// the row, with the page's inset ending up to 120 points over the row and
    /// under it: what the system is asked for leaves what has to come into
    /// sight in the room over the row. Where the inset ends at the row, that is
    /// asked for as it is.
    @Test func whatTheSystemIsAskedForStandsOverTheRow() {
        let (space, page): (CGFloat, CGRect) = (ReplyScreenTests.space, CGRect(x: 0, y: 40, width: 400, height: 1_000))
        var brought: [CGFloat: Int] = [:]
        for room: CGFloat in [180, 260, 440, 700] {
            let row: CGFloat = 100 + room
            for past: CGFloat in [-120, -78, -44, -34, -1, 0, 1, 34, 44, 78, 120] {
                let shown = CGRect(x: 0, y: 100, width: 400, height: room + past)
                let over = ReplyTextInput.space(page: page, shown: shown, row: row)
                for (top, height): (CGFloat, CGFloat) in [900, 240, -800].flatMap({ top in [88, 180, 409].map { (top, $0) } }) {
                    for part in stride(from: height + 40, through: 1_000, by: 20) {
                        for offset in stride(from: CGFloat(8), through: height - 28, by: 20) {
                            for typing in [false, true] {
                                let found: CGRect? = ReplyTextInput.target(field: Self.band(top, height), line: Self.band(top + offset, 20), part: part,
                                                                           visible: over.visible, margin: space, typing: typing)
                                guard let target = found else { continue }
                                func name() -> String { "\(room) \(past) \(top) \(height) \(part) \(offset) \(typing)" }
                                let asked: CGRect = ReplyTextInput.asked(target, past: over.past)
                                let way: CGFloat = Self.way(to: asked, in: shown)
                                guard target.minY - way >= 100, target.maxY - way <= row else {
                                    Issue.record("\(name()): \(target), asked for as \(asked) and moved by \(way), is not between 100 and \(row)")
                                    return
                                }
                                guard past != 0 || asked == target else { Issue.record("\(name()): \(asked), not \(target)"); return }
                                brought[past, default: 0] += 1
                            }
                        }
                    }
                }
            }
        }
        #expect(brought.count == 11 && brought.values.allSatisfy { $0 > 1_000 }, "vacuity: something was brought at each: \(brought)")
    }

    // MARK: When the page moves

    /// While the field is edited, a verdict that moved with the draft (a
    /// preview with a line more, a longer warning) is followed; a height that
    /// changes while the draft stays, and a draft that leaves the height, move
    /// nothing, in either order. Not before the field has the focus, and not
    /// after.
    /// AMENDED (#415, deliberate): followed where the height changed together
    /// with the draft (was: where the height changed).
    @Test func theVerdictIsFollowedWithTheFocusAlone() async {
        let part = DraftPart()
        func told(_ height: CGFloat, _ draft: String) async {
            part.measure = DraftPart.Measure(height: height, draft: draft)
            await ReplyScreenTests.turn()
        }
        let world = ReplyScreenTests.World(tops: [700], part: part)
        let (field, coordinator) = (world.fields[0], world.coordinators[0])
        coordinator.reduceMotion = true
        await told(180, "a")
        #expect(world.page.asked.isEmpty, "no focus yet")
        field.hasFocus = true
        coordinator.textViewDidBeginEditing(field)
        await world.keyboardSettled()
        #expect(world.page.asked.map(\.target) == [Self.band(684, 212)])
        #expect(world.page.contentOffset.y == 556, "700 + 180 + 16 - 340")
        part.measure = DraftPart.Measure(height: 220, draft: "ab")
        #expect(world.page.asked.count == 1, "nothing before the turn")
        await ReplyScreenTests.turn()
        #expect(world.page.asked.map(\.target) == [Self.band(684, 212), Self.band(684, 252)])
        await told(220, "ab")
        #expect(world.page.asked.count == 2, "the same place again")
        await told(230, "ab")
        #expect(world.page.asked.count == 2, "a new height for the same draft")
        await told(230, "abc")
        #expect(world.page.asked.count == 2, "a new draft at the same height")
        await told(240, "abc")
        #expect(world.page.asked.count == 2, "then a new height for that draft")
        await told(300, "abcd")
        #expect(world.page.asked.map(\.target) == [Self.band(684, 212), Self.band(684, 252), Self.band(684, 332)], "both again")
        coordinator.textViewDidEndEditing(field)
        await told(308, "abcde")
        #expect(world.page.asked.count == 3, "the focus gone")
        field.hasFocus = false
        coordinator.textViewDidBeginEditing(field)
        await told(304, "abcdef")
        #expect(world.page.asked.count == 3)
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
    /// AMENDED (#446, deliberate): drawn at a fixed moment inside its offer (was:
    /// the real clock's).
    @Test func thePartIsAsTallAsWhatIsUnderTheField() async throws {
        var heights: [CGFloat] = []
        let between: CGFloat = ThemeID.fallback.theme.innerGap * 2
        for text in ["", "one", "one\ntwo\nthree"] {
            let live = try LiveView(ReplyScreen(cards: [ReplyShieldTests.card(1, text)], now: ReplyScreenTests.inside, biometry: .available(.faceID), waiting: 0, terms: Accessible.terms,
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

    /// Where a card cannot send, the line that says so stands in Send's place
    /// in no less room than Send has there: in each of its forms the page is no
    /// lower than with Send, with all that is over it as tall.
    /// AMENDED (#446, deliberate): drawn at a fixed moment inside its offer (was:
    /// the real clock's).
    @Test(arguments: [DynamicTypeSize.large, .xLarge]) func theLineInSendsPlaceTakesSendsRoom(_ size: DynamicTypeSize) async throws {
        func laidOut(_ biometry: BiometricAvailability) async throws -> (page: CGFloat, part: CGFloat) {
            let live = try LiveView(ReplyScreen(cards: [ReplyShieldTests.card(1)], now: ReplyScreenTests.inside, biometry: biometry, waiting: 0,
                                                terms: Accessible.terms, edit: { _, _ in }, send: { _ in }), size: CGSize(width: 375, height: 667), text: size)
            defer { live.close() }
            let field: UITextView? = Self.field(in: live.view)
            let coordinator = try #require(field?.delegate as? ReplyTextInput.Coordinator)
            _ = try await Accessible.wait(live) { (coordinator.part?.height ?? 0) > 0 }
            try await live.run()
            return (try #require(live.scrollView).contentSize.height, try #require(coordinator.part).height)
        }
        let send: (page: CGFloat, part: CGFloat) = try await laidOut(.available(.faceID))
        for kind: BiometryKind? in [nil, .faceID, .touchID] {
            let line: (page: CGFloat, part: CGFloat) = try await laidOut(.unavailable(kind))
            let name = "\(ReplyScreen.unavailableLine(kind).text), \(size)"
            #expect(line.part == send.part && send.part > 0, "vacuity: \(name): the field, the preview and the verdict are \(line.part) high, not \(send.part)")
            #expect(line.page >= send.page, "\(name): the page is \(line.page) high, with Send \(send.page)")
        }
    }

    /// The card measures that height with the draft it is drawn from: a reply
    /// that changes both is told once; another as long, which leaves the height,
    /// is not; and then not the height alone, as the page becomes narrower under
    /// the same reply.
    /// AMENDED (#446, deliberate): drawn at a fixed moment inside its offer (was:
    /// the real clock's).
    @Test func aHeightIsToldWhereTheDraftChangedIt() async throws {
        let model = OutcomeFeelTests.Model(ReplyShieldTests.card(1))
        let live = try LiveView(OutcomeFeelTests.Host(model: model) { card in
            ReplyScreen(cards: [card], now: ReplyScreenTests.inside, biometry: .available(.faceID), waiting: 0, terms: Accessible.terms, edit: { _, _ in },
                        send: { _ in })
        }, size: CGSize(width: 375, height: 667))
        defer { live.close() }
        let field: UITextView = try #require(Self.field(in: live.view))
        let part: DraftPart = try #require((field.delegate as? ReplyTextInput.Coordinator)?.part)
        _ = try await Accessible.wait(live) { part.height > 0 }
        try await live.run()
        var (told, height): (Int, CGFloat) = (0, part.height)
        part.grown = { told += 1 }
        let wrapped: String = ReplyShieldTests.ReplyOverKeyboardTests.wrapped
        func shows(_ text: String) async throws {
            model.value = ReplyShieldTests.card(1, text)
            let isThere: Bool = try await Accessible.wait(live) { field.text == text }
            try #require(isThere, "vacuity: the field has the reply")
            try await live.run()
        }
        try await shows(wrapped)
        try #require(part.height > height, "vacuity: a line more: \(part.height), from \(height)")
        #expect(told == 1, "a height that changed with the draft: told \(told) times")
        (told, height) = (0, part.height)
        try await shows(wrapped.dropLast() + "!")
        try #require(part.height == height, "vacuity: as high as before: \(part.height), not \(height)")
        #expect(told == 0, "a draft that left the height: told \(told) times")
        live.window.frame.size.width = 240
        let isHigher: Bool = try await Accessible.wait(live) { part.height > height }
        try #require(isHigher, "vacuity: narrower, it is higher: \(part.height), from \(height)")
        try await live.run()
        #expect(told == 0, "a height that changed under the same draft: told \(told) times")
    }

    /// What the system only estimates of `view`'s text, in words; nil where it
    /// has laid out all of it and the field scrolls over the text's own height,
    /// which is rounded up to a whole point.
    static func estimate(_ view: UITextView) throws -> String? {
        let layout: NSTextLayoutManager = try #require(view.textLayoutManager, "the text engine is the system's own")
        var (paragraphs, laid) = (0, 0)
        layout.enumerateTextLayoutFragments(from: nil, options: []) { paragraph in
            paragraphs += 1
            if [.calculatedUsageBounds, .layoutAvailable].contains(paragraph.state) { laid += 1 }
            return true
        }
        let height: CGFloat = view.contentSize.height
        layout.ensureLayout(for: layout.documentRange)
        let own: CGFloat = layout.usageBoundsForTextContainer.height + view.textContainerInset.top + view.textContainerInset.bottom
        try #require(paragraphs > 1 && own > view.bounds.height, "vacuity: a text longer than its field")
        guard laid < paragraphs || abs(height - own) >= 1 else { return nil }
        let scrolls = "\(height) points to scroll over, the text has \(own)"
        return "iOS \(UIDevice.current.systemVersion) estimates it: \(laid) of \(paragraphs) paragraphs laid out, \(scrolls)"
    }

    /// Paragraphs of 260 characters, up to the limit of a reply.
    static let paragraphs: String = {
        let words = "Run the whole suite again on the smaller phone, and tell me which of the rows fail, and why. "
        let paragraph: String = String(String(repeating: words, count: 3).prefix(259)) + "\n"
        return String(String(repeating: paragraph, count: 8).prefix(ReplyTextPolicy.maxScalarCount))
    }()

    /// The system lays a long text out whole in the field, as it is put in and
    /// after a line more, at the default size and at the largest, so the height
    /// the field scrolls over is no estimate. A system that goes on estimating
    /// is named in what this row says.
    @Test(arguments: [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge]) func aLongTextIsLaidOutWhole(_ size: UIContentSizeCategory) throws {
        let scripts: [String] = ["ok", "\u{1F680}\u{1F680}", "\u{65E5}\u{672C}\u{8A9E}", "\u{645}\u{631}\u{62D}\u{628}\u{627}", "\u{E01}\u{E47}\u{E17}\u{E35}\u{E48}", ""]
        let texts: [(String, String)] = [("short lines", (1...200).map { "line \($0)" }.joined(separator: "\n")), ("long paragraphs", Self.paragraphs),
                                         ("mixed scripts", (0..<40).map { scripts[$0 % scripts.count] }.joined(separator: "\n"))]
        for (name, text) in texts {
            let view = UITextView(frame: CGRect(x: 0, y: 0, width: 343, height: 88))
            ReplyTextInput.configure(view)
            view.font = .preferredFont(forTextStyle: .body, compatibleWith: UITraitCollection(preferredContentSizeCategory: size))
            view.text = text
            view.layoutIfNeeded()
            let put: String? = try Self.estimate(view)
            #expect(put == nil, "\(name), put in: \(put ?? "")")
            view.selectedTextRange = view.textRange(from: view.endOfDocument, to: view.endOfDocument)
            view.insertText("\nyes")
            view.layoutIfNeeded()
            let typed: String? = try Self.estimate(view)
            #expect(typed == nil, "\(name), a line more: \(typed ?? "")")
        }
    }

    /// What has the text laid out whole takes no room from it. It is under any
    /// reply within its limits, were each character a line of twice the largest
    /// size; and each character stands as high as in a field without it, on the
    /// same line, at its place there to within half a point.
    @Test func whatHasTheTextLaidOutWholeTakesNoRoom() throws {
        let frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        let (whole, plain) = (UITextView(frame: frame), UITextView(frame: frame))
        for view in [whole, plain] {
            ReplyTextInput.configure(view)
            view.font = .preferredFont(forTextStyle: .body)
        }
        let largest = UIFont.preferredFont(forTextStyle: .body, compatibleWith: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge))
        let tallest: CGFloat = 2 * largest.lineHeight * CGFloat(ReplyTextPolicy.maxScalarCount)
        let holes: [CGRect] = whole.textContainer.exclusionPaths.map(\.bounds)
        #expect(!holes.isEmpty && holes.allSatisfy { !$0.isEmpty && $0.minY > tallest }, "\(holes), \(tallest)")
        plain.textContainer.exclusionPaths = []
        let texts: [String] = ["", "yes", ReplyShieldTests.ReplyOverKeyboardTests.wrapped, "one\n\n\ttwo\n",
                               "\u{1F680} caf\u{E9} \u{65E5}\u{672C}\u{8A9E}", "\u{645}\u{631}\u{62D}\u{628}\u{627}\nyes"]
        for text in texts {
            var places: [[CGRect]] = []
            for view in [whole, plain] {
                view.text = text
                view.layoutIfNeeded()
                places.append((0...text.utf16.count).compactMap { view.position(from: view.beginningOfDocument, offset: $0) }.map(view.caretRect))
            }
            #expect(places[0].count == text.utf16.count + 1, "vacuity: \(text.debugDescription): each place is read")
            let isSame: Bool = zip(places[0], places[1]).allSatisfy { $0.minY == $1.minY && $0.height == $1.height && abs($0.minX - $1.minX) <= 0.5 }
            #expect(isSame && whole.contentSize == plain.contentSize, "\(text.debugDescription): \(places)")
        }
        whole.text = Self.paragraphs
        whole.layoutIfNeeded()
        let left: String? = try Self.estimate(whole)
        #expect(left == nil, "a long text in the same field: \(left ?? "")")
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
        /// The board's sheet on the whole screen, a field of it typed in, and
        /// what the system says of the keyboard's place.
        @MainActor final class Typing {
            let world: ReplyWorld
            let board: ReplyBoard
            let live: LiveView
            private(set) var keyboard: CGRect = .null
            /// How often the system has said that a keyboard stands.
            private(set) var words = 0
            private var word: AnyCancellable?
            private let cards: Int

            /// With one card on the sheet, or two: a row reads the lower. `gate`
            /// says whether they can send; unless told otherwise, they can.
            init(text: DynamicTypeSize, cards: Int = 1, gate: (any BiometricGate)? = nil) throws {
                self.cards = cards
                world = try ReplyWorld()
                board = ReplyBoardTests.board(world, gate: gate)
                let offers = [try world.offer(), try world.offer(slot: ReplyWorld.otherSlot, minted: ReplyWorld.minted + 30)]
                board.receive(ReplyClaims(offers: Array(offers.prefix(cards)), statuses: []))
                let screen: CGSize = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first).screen.bounds.size
                live = try LiveView(ReplyShieldTests.sheet(board, world, TestUptime()), size: screen, text: text)
                word = NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification).sink { [weak self] said in
                    self?.keyboard = (said.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .null
                    self?.words += 1
                }
                live.window.makeKeyAndVisible()
            }

            func close() {
                fields.forEach { $0.resignFirstResponder() }
                live.close()
            }

            /// The fields, from the top: the board's cards stand in that order.
            var fields: [UITextView] {
                func all(_ view: UIView) -> [UITextView] { ((view as? UITextView).map { [$0] } ?? []) + view.subviews.flatMap(all) }
                return all(live.view).sorted { $0.convert($0.bounds, to: nil).minY < $1.convert($1.bounds, to: nil).minY }
            }
            func composer(of field: UITextView) -> ReplyComposer? {
                zip(fields, board.cards(at: world.clock.now)).first { $0.0 === field }?.1.composer
            }

            /// The lowest card's, which a row reads.
            var field: UITextView? { fields.last }
            var composer: ReplyComposer? { field.flatMap(composer) }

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

            /// Where the keyboard's row is drawn on the screen, over the keyboard.
            var row: CGRect {
                guard let row = field?.inputAccessoryView, row.window != nil else { return .null }
                return row.convert(row.bounds, to: live.window.screen.coordinateSpace)
            }

            /// Where all of these stand, for the line a row prints and for one
            /// that fails. `past` is how far under the row's upper edge the page
            /// ends by its own inset: no row asks for it.
            func places() throws -> String {
                let measure = try self.measure()
                let end: CGFloat = measure.page.convert(measure.visible, to: nil).maxY
                let page = "past \(String(format: "%.1f", end - row.minY)): the page's inset ends at \(end)"
                return "\(page), its keyboard's row is at \(row), the keyboard was said to be at \(keyboard), the page is scrolled to \(measure.page.contentOffset.y)"
            }

            /// The room on the screen, from the top of what the page shows down
            /// to the upper edge of what stands over it: the keyboard's row as it
            /// is drawn, or the keyboard as the system said it, where that is
            /// higher. The row has to stand.
            func room() throws -> (top: CGFloat, over: CGFloat) {
                let (measure, row, places) = (try self.measure(), self.row, try self.places())
                let stands: Bool = !row.isNull && row.width == live.window.bounds.width && row.minY < live.window.screen.bounds.maxY
                try #require(stands, "vacuity: the keyboard's row stands: \(places)")
                return (measure.page.convert(measure.visible, to: nil).minY, min(row.minY, keyboard.minY))
            }

            /// Puts the focus into the lowest field, or the one given, once the
            /// keyboard before has gone.
            func begins(_ given: UITextView? = nil) async throws {
                _ = try await Accessible.wait(live) { self.fields.count == self.cards && Keyboard.system.isAway }
                try #require(Keyboard.system.isAway, "vacuity: the keyboard before has gone")
                let field: UITextView = try #require(given ?? self.field)
                let isSaid: Bool = try await takes(field)
                try hasKeyboard(field, isSaid)
            }

            /// Puts the focus into `field`, wherever it was, and waits for the
            /// keyboard. Whether the system said that one stands.
            func takes(_ field: UITextView) async throws -> Bool {
                let before: Int = words
                try #require(field.becomeFirstResponder())
                return try await settles(after: before)
            }

            /// Until the system says once more that a keyboard stands, for the
            /// turn after it, in which the page moves, and until the page has come
            /// to rest.
            private func settles(after before: Int) async throws -> Bool {
                let isSaid: Bool = try await Accessible.wait(live) { self.words > before }
                await ReplyScreenTests.turn()
                try await rests()
                return isSaid
            }

            /// A software keyboard: taller than the row.
            private func hasKeyboard(_ field: UITextView, _ isSaid: Bool) throws {
                let height: CGFloat = try #require(field.inputAccessoryView).bounds.height
                try #require(isSaid && !keyboard.isNull && keyboard.height > height, "vacuity: a software keyboard stood: \(keyboard), the row \(height) high")
            }

            /// Done over the keyboard.
            func done() throws {
                KeyboardDoneTests.tap(try KeyboardDoneTests.bar(of: try #require(field)))
            }

            /// Done; and in the turn of the main queue after the system says that
            /// the keyboard will go, the same field takes the focus again.
            func doneAndAgain() async throws {
                let (field, before): (UITextView, Int) = (try #require(self.field), words)
                var hadGone: Bool?
                let word = NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification).first().receive(on: DispatchQueue.main).sink { _ in
                    hadGone = Keyboard.system.isAway
                    field.becomeFirstResponder()
                }
                defer { word.cancel() }
                try done()
                _ = try await Accessible.wait(live) { hadGone != nil }
                try #require(hadGone == false, "vacuity: the system says that the keyboard will go, and not yet that it has gone")
                try #require(field.isFirstResponder)
                let isSaid: Bool = try await settles(after: before)
                try hasKeyboard(field, isSaid)
            }

            /// Types `text` in place of what stands, and waits until the page has
            /// it and has come to rest.
            func types(_ text: String, in given: UITextView? = nil) async throws {
                let field: UITextView = try #require(given ?? self.field)
                field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument)
                field.insertText(text)
                try #require(composer(of: field)?.text == text, "vacuity: the board has the reply")
                try await rests()
            }

            /// Types one character more, at the end of what stands.
            func typesOneMore() async throws {
                let field: UITextView = try #require(self.field)
                let text: String = field.text + "s"
                field.insertText("s")
                try #require(composer?.text == text, "vacuity: the board has the reply")
                try await rests()
            }

            /// Until the page has come to rest.
            private func rests() async throws {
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

        /// Reads the page as it stands: the line being typed in the room over the
        /// keyboard; and wherever the three fit there, the field, the whole
        /// preview and the verdict in it, in that order. At the default text size
        /// they fit. Whether they do is the height that stays together, by the
        /// page's own measure, against the room as it is on the screen.
        static func reads(_ typing: Typing, _ size: DynamicTypeSize, _ state: String) throws {
            let (measure, window) = (try typing.measure(), typing.live.window)
            let composer: ReplyComposer = try #require(typing.composer)
            let verdict: PhoneLine = ReplyScreen.verdictLine(composer.verdict)
            let (top, over): (CGFloat, CGFloat) = try typing.room()
            let line: CGRect = measure.page.convert(measure.line, to: nil)
            let isWhole: Bool = measure.part + 2 * measure.margin <= over - top
            let name = "\(state), \(size), \(composer.verdict): \(isWhole ? "the three" : "the line being typed")"
            let places: String = try typing.places()
            print("over the keyboard, \(Int(window.bounds.width)) points wide, \(name); \(places)")
            #expect(size != .large || isWhole, "\(name): the three fit at the default size")
            #expect(line.minY >= top && line.maxY <= over, "\(name): the line at \(line), the page from \(top); \(places)")
            guard isWhole else { return }
            let preview: CGRect = try #require(Accessible.frame(of: composer.text, in: window), "\(name): the preview")
            let below: CGRect = try #require(Accessible.frame(of: verdict.spoken, in: window), "\(name): the verdict")
            let field: CGRect = measure.page.convert(measure.field, to: nil)
            #expect(field.minY >= top && field.maxY <= preview.minY && preview.maxY <= below.minY && below.maxY <= over,
                    "\(name): the field \(field), the preview \(preview), the verdict \(below), the page from \(top); \(places)")
        }

        /// Over a real keyboard: a short, a wrapped and a refused reply keep the
        /// field, the whole preview and the verdict over it, wherever the three
        /// fit; where they do not, the page brings the line being typed there. At
        /// the default text size they fit.
        @Test(arguments: DynamicTypeSize.allCases.filter { $0 >= .large }) func thePreviewAndTheVerdictStayOverTheKeyboard(_ size: DynamicTypeSize) async throws {
            try await Accessible.on {
                let typing = try Typing(text: size)
                defer { typing.close() }
                try await typing.begins()
                for text in [Self.short, Self.wrapped, Self.refused] {
                    try await typing.types(text)
                    try Self.reads(typing, size, "one card's first keyboard")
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
                let (top, over): (CGFloat, CGFloat) = try typing.room()
                try #require(measure.part + 2 * measure.margin > over - top, "vacuity: it is too long for the space")
                let line: CGRect = measure.page.convert(measure.line, to: nil)
                let places: String = try typing.places()
                print("over the keyboard, \(Int(typing.live.window.bounds.width)) points wide, one card's thirty lines, \(size): the line being typed; \(places)")
                #expect(line.minY >= top && line.maxY <= over, "\(size): the line at \(line), the page from \(top); \(places)")
                let preview: CGRect = try #require(Accessible.frame(of: text, in: typing.live.window))
                #expect(preview.height > 29 * one.height, "\(size): thirty lines, \(preview.height) high, and one is \(one.height)")
            }
        }

        // MARK: A reply longer than its field

        /// How much of the line being typed the field does not show, over its
        /// upper edge or under its lower one, by the caret in it.
        static func hidden(_ field: UITextView) throws -> CGFloat {
            let caret: CGRect = field.caretRect(for: try #require(field.selectedTextRange).end)
            return max(0, caret.maxY - field.bounds.maxY, field.bounds.minY - caret.minY)
        }

        /// Types at a typist's pace, a key every 60 thousandths of a second,
        /// and reads the field after each: the line being typed is whole in it.
        /// Where the field is still on its way there, as after a Return, it has
        /// the time it needs to come to rest. False at the first key after which
        /// the line stays cut.
        static func types(_ keys: [Key], _ typing: Typing, _ state: String) async throws -> Bool {
            let field: UITextView = try #require(typing.field)
            for (number, key) in keys.enumerated() {
                key.goes(into: field)
                try await typing.live.run(for: .milliseconds(60))
                var place: CGFloat = number == keys.count - 1 ? .nan : field.contentOffset.y
                let isWhole: Bool = try await Accessible.wait(typing.live) {
                    let isStill: Bool = field.contentOffset.y == place
                    place = field.contentOffset.y
                    return try isStill && hidden(field) == 0
                }
                guard isWhole else {
                    let caret: CGRect = field.caretRect(for: try #require(field.selectedTextRange).end)
                    let text = "the field has its text \(field.contentSize.height) high, and shows it from \(field.contentOffset.y)"
                    let line = "\(try hidden(field)) of the line at \(caret) are not in the field, \(field.bounds.height) high"
                    Issue.record("\(state), key \(number + 1): \(line); \(text)")
                    return false
                }
            }
            return true
        }

        enum Key {
            case character(Character), delete
            static func all(_ text: String) -> [Key] { text.map { .character($0) } }
            @MainActor func goes(into field: UITextView) {
                switch self {
                case .character(let character): field.insertText(String(character))
                case .delete: field.deleteBackward()
                }
            }
        }

        /// As many lines, of one letter each.
        static func letters(_ lines: Int) -> String { Array(repeating: "a", count: lines).joined(separator: "\n") }

        /// A reply longer than its field, which then scrolls its own text, at the
        /// default size and at the largest: typed line by line, the line being
        /// typed is whole in the field after each key; and then with a line typed
        /// in the middle of it.
        @Test(arguments: [DynamicTypeSize.large, .accessibility5]) func theLineBeingTypedIsWholeInItsField(_ size: DynamicTypeSize) async throws {
            try await Accessible.on {
                let typing = try Typing(text: size)
                defer { typing.close() }
                try await typing.begins()
                let field: UITextView = try #require(typing.field)
                guard try await Self.types(Key.all(Self.letters(34)), typing, "\(size), typed line by line") else { return }
                #expect(field.contentSize.height > 3 * field.bounds.height, "vacuity: the reply is longer than its field")
                field.selectedRange = NSRange(location: Self.letters(15).utf16.count, length: 0)
                guard try await Self.types(Key.all("nd\nmore"), typing, "\(size), in the middle") else { return }
                #expect(typing.composer?.text == Self.letters(15) + "nd\nmore\n" + Self.letters(19), "vacuity: typed in the middle")
            }
        }

        /// Thirty lines put in at once, and a word and a line typed after them;
        /// then a reply over the limit of lines, deleted back under it until all
        /// of it fits into the field.
        @Test(arguments: [DynamicTypeSize.large, .accessibility5]) func aLongReplyPutInAtOnceKeepsItsLineWhole(_ size: DynamicTypeSize) async throws {
            try await Accessible.on {
                let typing = try Typing(text: size)
                defer { typing.close() }
                try await typing.begins()
                let field: UITextView = try #require(typing.field)
                try await typing.types((1...30).map { "line \($0)" }.joined(separator: "\n"))
                guard try await Self.types(Key.all(" word\nand on"), typing, "\(size), after thirty lines at once") else { return }
                try await typing.types(Self.letters(44))
                try #require(typing.composer?.verdict != .ready, "vacuity: over the limit of lines")
                guard try await Self.types(Array(repeating: .delete, count: 84), typing, "\(size), deleted") else { return }
                #expect(field.text == Self.letters(2) && typing.composer?.verdict == .ready, "vacuity: back under the limit")
                #expect(field.contentOffset.y == 0, "all of it is in the field, which shows it from \(field.contentOffset.y)")
            }
        }

        /// A reply of long paragraphs, put in at once, has its last line in the
        /// field before any key; and typed on, up to the limit of characters.
        @Test(arguments: [DynamicTypeSize.large, .accessibility5]) func aReplyOfLongParagraphsKeepsItsLineWhole(_ size: DynamicTypeSize) async throws {
            try await Accessible.on {
                let typing = try Typing(text: size)
                defer { typing.close() }
                try await typing.begins()
                let field: UITextView = try #require(typing.field)
                let text: String = ReplyFieldTests.paragraphs
                try await typing.types(String(text.dropLast(60)))
                let isWhole: Bool = try await Accessible.wait(typing.live) { try Self.hidden(field) == 0 }
                let hidden: CGFloat = try Self.hidden(field)
                #expect(isWhole, "\(size), long paragraphs, put in: \(hidden) of the last line and what is over it are not in the field")
                guard try await Self.types(Key.all(String(text.suffix(60))), typing, "\(size), long paragraphs") else { return }
                #expect(typing.composer?.text == text && typing.composer?.verdict == .ready, "vacuity: a reply up to its limit")
            }
        }

        /// What stands apart or one over the other of the lines the field shows,
        /// a paragraph each, in words; nil where each begins at the end of the one
        /// before. Read as the system has them: nothing is laid out for it.
        static func uneven(_ field: UITextView) throws -> String? {
            let layout: NSTextLayoutManager = try #require(field.textLayoutManager, "the text engine is the system's own")
            let shown: CGRect = field.bounds.offsetBy(dx: 0, dy: -field.textContainerInset.top)
            var (lines, number): ([(number: Int, frame: CGRect)], Int) = ([], 0)
            layout.enumerateTextLayoutFragments(from: nil, options: []) { line in
                number += 1
                let frame: CGRect = line.layoutFragmentFrame
                if line.state == .layoutAvailable, frame.maxY > shown.minY, frame.minY < shown.maxY { lines.append((number, frame)) }
                return true
            }
            try #require(lines.count > 2, "vacuity: the field shows lines")
            return zip(lines, lines.dropFirst()).first { abs($1.frame.minY - $0.frame.maxY) > 0.5 }
                .map { "line \($1.number) begins \($1.frame.minY - $0.frame.maxY) from the end of line \($0.number)" }
        }

        /// He scrolls up in a reply of thirty lines, taps one of them, types two
        /// letters and deletes them, at the default size and at the two largest:
        /// after each key that line stands where it stood, and the lines the field
        /// shows stand evenly, each at the end of the one before.
        @Test(arguments: [DynamicTypeSize.large, .accessibility4, .accessibility5]) func theLinesStandStillWhereHeTypes(_ size: DynamicTypeSize) async throws {
            try await Accessible.on {
                let typing = try Typing(text: size)
                defer { typing.close() }
                try await typing.begins()
                let field: UITextView = try #require(typing.field)
                let lines: [String] = (1...30).map { "line \($0)" }
                for line in [4, 8, 13, 19, 25, 28] {
                    let text: String = lines.joined(separator: "\n")
                    try await typing.types(text)
                    let place: UITextPosition = try #require(field.position(from: field.beginningOfDocument, offset: lines.prefix(line).joined(separator: "\n").utf16.count))
                    let (middle, end): (CGFloat, CGFloat) = (field.caretRect(for: place).midY - field.bounds.height / 2, field.contentSize.height - field.bounds.height)
                    field.contentOffset.y = max(0, min(middle, end))
                    try await typing.live.run()
                    field.selectedTextRange = field.textRange(from: place, to: place)
                    try await typing.live.run()
                    let (caret, offset): (CGRect, CGFloat) = (field.caretRect(for: place), field.contentOffset.y)
                    try #require(try Self.hidden(field) == 0, "vacuity: line \(line) is in the field")
                    for (number, key) in [Key.character("n"), .character("d"), .delete, .delete].enumerated() {
                        key.goes(into: field)
                        try await typing.live.run(for: .milliseconds(120))
                        let now: CGRect = field.caretRect(for: try #require(field.selectedTextRange).end)
                        let moved: CGFloat = (now.minY - field.contentOffset.y) - (caret.minY - offset)
                        let name = "\(size), line \(line), key \(number + 1)"
                        #expect(abs(moved) <= 1, "\(name): the line has moved by \(moved): it is at \(now.minY) of the text, which the field shows from \(field.contentOffset.y)")
                        let uneven: String? = try Self.uneven(field)
                        #expect(uneven == nil, "\(name): \(uneven ?? "")")
                    }
                    #expect(field.text == text && typing.composer?.text == text, "vacuity: typed, and deleted again")
                }
            }
        }

        /// The page may give the field a little more or less room with a key, as
        /// the line under it is another: the line being typed, the last of a long
        /// reply, stays in the field all the same.
        @Test(arguments: [DynamicTypeSize.large, .accessibility5]) func theTypedLineStaysWhereAKeyChangesTheFieldsWidth(_ size: DynamicTypeSize) async throws {
            func room(_ text: String) -> CGFloat { text.filter { $0 == "\n" }.count + 1 > ReplyTextPolicy.maxLineCount ? 301 : 300 }
            let model = OutcomeFeelTests.Model(Self.letters(44))
            let live = try LiveView(OutcomeFeelTests.Host(model: model) { text in
                ReplyTextInput(text: text, editable: true, ink: ThemeID.fallback.theme.ink, changed: { model.value = $0 }).frame(width: room(text), height: 248)
            }, size: CGSize(width: 375, height: 667), text: size)
            defer { live.close() }
            let field: UITextView = try #require(ReplyFieldTests.field(in: live.view))
            field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
            field.scrollRangeToVisible(field.selectedRange)
            try await live.run()
            var widths: Set<CGFloat> = []
            for key in 1...12 {
                field.deleteBackward()
                let isPlaced: Bool = try await Accessible.wait(live) { try model.value == field.text && field.frame.width == room(field.text) && Self.hidden(field) < 1 }
                widths.insert(field.frame.width)
                let hidden: CGFloat = try Self.hidden(field)
                #expect(isPlaced, "\(size), key \(key), \(field.frame.width) wide: \(hidden) of the line are not in the field, which shows its text from \(field.contentOffset.y) of \(field.contentSize.height)")
            }
            #expect(widths.count == 2, "vacuity: the field has had both widths: \(widths)")
        }

        // MARK: A keyboard after the first

        /// The same field again after Done, on one page: its second and its third
        /// keyboard, each once the one before has gone, find the reply over the
        /// keyboard as the first did, and with one character more.
        @Test(arguments: [DynamicTypeSize.large, .xLarge, .accessibility5]) func theSameFieldAfterDoneIsBroughtOverTheKeyboardAgain(_ size: DynamicTypeSize) async throws {
            try await Accessible.on {
                let typing = try Typing(text: size, cards: 2)
                defer { typing.close() }
                try await typing.begins()
                try await typing.types(Self.wrapped)
                try Self.reads(typing, size, "the same field after Done, keyboard 1")
                for keyboard in 2...3 {
                    try typing.done()
                    try await typing.begins()
                    try Self.reads(typing, size, "the same field after Done, keyboard \(keyboard)")
                    try await typing.typesOneMore()
                    try Self.reads(typing, size, "the same field after Done, keyboard \(keyboard), a character more")
                }
            }
        }

        /// The same on a card that cannot send, where a line stands in Send's
        /// place: and the page stays within its own end, or at its top where all
        /// of it fits.
        @Test(arguments: [DynamicTypeSize.large, .xLarge]) func aCardThatCannotSendIsBroughtOverTheKeyboardAgain(_ size: DynamicTypeSize) async throws {
            try await Accessible.on {
                let typing = try Typing(text: size, gate: ScriptedBiometricGate(available: .unavailable(.faceID)))
                defer { typing.close() }
                @MainActor func reads(_ state: String) throws {
                    try Self.reads(typing, size, state)
                    let measure = try typing.measure()
                    let (page, inset): (UIScrollView, UIEdgeInsets) = (measure.page, measure.page.adjustedContentInset)
                    let (place, height): (CGFloat, CGFloat) = (page.contentOffset.y, page.contentSize.height)
                    let end: CGFloat = max(-inset.top, height + inset.bottom - page.bounds.height)
                    let under: CGFloat = height - measure.field.minY - measure.part
                    let its = "the page at \(place), its own end at \(end): \(height) high, \(under) of it under the verdict, in \(page.bounds.height) with \(inset)"
                    print("the page's own end, \(state), \(size): \(its)")
                    let places: String = try typing.places()
                    #expect(place <= end || AnswerPlacesTests.same(place, end), "\(state), \(size): \(its); \(places)")
                }
                try await typing.begins()
                let line: String = ReplyScreen.unavailableLine(.faceID).spoken
                try #require(Accessible.frame(of: line, in: typing.live.window) != nil, "vacuity: the card cannot send, and says so")
                try await typing.types(Self.wrapped)
                try reads("a card that cannot send, keyboard 1")
                for keyboard in 2...3 {
                    try typing.done()
                    try await typing.begins()
                    try reads("a card that cannot send, keyboard \(keyboard)")
                    try await typing.typesOneMore()
                    try reads("a card that cannot send, keyboard \(keyboard), a character more")
                }
            }
        }

        /// The focus goes straight from the upper card's field to the lower one's,
        /// which holds a reply, on the page's first keyboard and on the one that
        /// comes up after a Done: the lower one's reply is brought over the
        /// keyboard each time.
        @Test(arguments: [DynamicTypeSize.large, .xLarge]) func anotherCardsFieldIsBroughtOverTheKeyboard(_ size: DynamicTypeSize) async throws {
            try await Accessible.on {
                let typing = try Typing(text: size, cards: 2)
                defer { typing.close() }
                typing.board.edit(ReplyWorld.slot, text: Self.wrapped)
                let isThere: Bool = try await Accessible.wait(typing.live) { typing.fields.count == 2 && typing.field?.text == Self.wrapped }
                try #require(isThere, "vacuity: the lower card holds the reply")
                let (upper, lower) = (typing.fields[0], typing.fields[1])
                try await typing.begins(upper)
                try await typing.types(Self.short, in: upper)
                for time in 1...2 {
                    if time > 1 {
                        try typing.done()
                        try await typing.begins(upper)
                    }
                    let isSaid: Bool = try await typing.takes(lower)
                    let state = "another card's field, time \(time), \(isSaid ? "said" : "not said") to stand again"
                    try Self.reads(typing, size, state)
                    try await typing.typesOneMore()
                    try Self.reads(typing, size, state + ", a character more")
                }
            }
        }

        /// Done, and the same field again while its keyboard leaves: the reply is
        /// brought over the keyboard that comes back.
        @Test(arguments: [DynamicTypeSize.large, .xLarge]) func theFieldAgainAsItsKeyboardLeavesIsBroughtOverIt(_ size: DynamicTypeSize) async throws {
            try await Accessible.on {
                let typing = try Typing(text: size, cards: 2)
                defer { typing.close() }
                try await typing.begins()
                try await typing.types(Self.wrapped)
                try Self.reads(typing, size, "the field as its keyboard leaves, before")
                try await typing.doneAndAgain()
                try Self.reads(typing, size, "the field as its keyboard leaves, again")
                try await typing.typesOneMore()
                try Self.reads(typing, size, "the field as its keyboard leaves, again, a character more")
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
