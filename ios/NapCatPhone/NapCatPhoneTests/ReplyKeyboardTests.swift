import Foundation
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// While a reply is typed, and until the system says that the keyboard has
/// gone, no Send of the page is on offer (#415); from then on each Send's time
/// starts anew, through the one gate. The keyboard's row holds Done, which
/// puts the keyboard away and does nothing else. In one line with
/// `ReplyShieldTests`, whose screens take the keyboard too.
extension ReplyShieldTests {
    @MainActor @Suite struct ReplyKeyboardTests {
        typealias Way = AnswerPlacesTests.Way
        /// A page of cards. What the system says of the keyboard is said on a
        /// centre of the page's own, and the touches' clock is the test's.
        @MainActor final class Page {
            struct Shown {
                var cards: [ReplyCard]
                var isActive = true
            }

            let instant: TimeInterval = TouchShieldTests.instant
            let words = NotificationCenter()
            let uptime = TestUptime()
            let cover: KeyboardCover
            let model: OutcomeFeelTests.Model<Shown>
            let live: LiveView
            let way: Way
            private final class Heard { var sent: [[UInt8]] = []; var typed: [String] = [] }
            private let heard: Heard

            init(_ cards: [ReplyCard], _ way: Way, size: CGSize = ReplyShieldTests.page) throws {
                let (heard, uptime, cover, model) = (Heard(), uptime, KeyboardCover(center: words), OutcomeFeelTests.Model(Shown(cards: cards)))
                (self.heard, self.cover, self.model, self.way) = (heard, cover, model, way)
                live = try LiveView(OutcomeFeelTests.Host(model: model) { shown in
                    ReplyScreen(cards: shown.cards, now: ReplyScreenTests.offer.mintedAt.addingTimeInterval(60), biometry: .available(.faceID), waiting: 0,
                                terms: uptime.terms(isActive: shown.isActive), edit: { heard.typed.append($1) }, send: { heard.sent.append($0) }, cover: cover)
                }, size: size)
            }

            var typed: [String] { heard.typed }
            var sent: [[UInt8]] { heard.sent }
            var sends: [NSObject] { Accessible.buttons(live.window, "Send") }

            /// The fields, from the top.
            var fields: [UITextView] {
                func all(_ view: UIView) -> [UITextView] { ((view as? UITextView).map { [$0] } ?? []) + view.subviews.flatMap(all) }
                return all(live.window).sorted { $0.convert($0.bounds, to: nil).minY < $1.convert($1.bounds, to: nil).minY }
            }

            /// Whether the page has let go of every field: none is edited, by its
            /// fact's own reckoning.
            var isEdited: Bool { (Mirror(reflecting: cover).descendant("edited") as? Set<ObjectIdentifier>)?.isEmpty != true }

            // What the system tells.

            func begins(_ field: UITextView) { field.delegate?.textViewDidBeginEditing?(field) }
            func ends(_ field: UITextView) { field.delegate?.textViewDidEndEditing?(field) }
            func saysGone() { words.post(name: UIResponder.keyboardDidHideNotification, object: nil) }
            func saysUp() { words.post(name: UIResponder.keyboardDidShowNotification, object: nil) }

            /// Lets the page draw itself until each Send is read as on or off.
            func drawn(on isOn: Bool) async throws {
                let isSo: Bool = try await Accessible.wait(live) { self.sends.allSatisfy { $0.accessibilityTraits.contains(.notEnabled) != isOn } }
                try #require(isSo, "each Send is read as \(isOn ? "on" : "off")")
            }

            func show(_ change: (inout Shown) -> Void) async throws {
                change(&model.value)
                try await live.run(for: .milliseconds(120))
            }

            /// A turn of the main queue, and what the page draws after it.
            func turns() async throws {
                await ReplyScreenTests.turn()
                try await live.run()
            }

            /// The slots an activation that begins at `moment`, now unless
            /// told otherwise, is taken for: each Send's, from the top.
            func taken(began moment: TimeInterval? = nil) throws -> [[UInt8]] {
                heard.sent = []
                for send in sends {
                    switch way {
                    case .voiceOver: _ = send.accessibilityActivate()
                    case .touch: try Accessible.touch(send, in: live.window, began: moment ?? uptime.now)
                    }
                }
                return heard.sent
            }

            /// Nothing is taken now, nor however far the clock runs.
            func takesNothing(_ name: String) throws {
                #expect(try taken().isEmpty, "\(name): now")
                for wait: TimeInterval in [TouchShield.time, 1_000] {
                    uptime.advance(wait)
                    #expect(try taken().isEmpty, "\(name): \(wait) later")
                }
            }

            /// Each Send's time runs from this moment: nothing is taken before
            /// it is full, and every Send as it is.
            func startsNow(_ name: String) throws {
                let open: [[UInt8]] = model.value.cards.filter { $0.composer != nil }.map(\.slot)
                try #require(!open.isEmpty && sends.count == open.count, "\(name)")
                #expect(try taken().isEmpty, "\(name): at once")
                uptime.advance(TouchShield.time - instant)
                #expect(try taken().isEmpty, "\(name): not yet full")
                uptime.advance(instant)
                #expect(try taken() == open, "\(name): full")
            }
        }

        static func page(_ cards: [ReplyCard], _ way: Way, _ work: (Page) async throws -> Void) async throws {
            let open: [[UInt8]] = cards.filter { $0.composer != nil }.map(\.slot)
            try await Accessible.on {
                let page = try Page(cards, way)
                defer { page.live.close() }
                _ = try await Accessible.wait(page.live) { page.sends.count == open.count }
                try await Accessible.settle(page.live)
                #expect(try page.taken().isEmpty, "as they come onto the screen")
                page.uptime.advance(TouchShield.time)
                try #require(try page.taken() == open, "vacuity: each Send stood, on offer")
                page.uptime.advance(100)
                try await work(page)
            }
        }

        static let two: [ReplyCard] = [ReplyShieldTests.card(1), ReplyShieldTests.card(2)]

        // MARK: The keyboard leaves

        /// Done, on each card's field: the editing ends, and then the system
        /// says that the keyboard has gone. Until then no Send of the page takes
        /// anything, the other card's no more than this one's.
        @Test(arguments: Way.allCases) func noSendIsOnOfferUntilTheKeyboardHasGone(_ way: Way) async throws {
            try await Self.page(Self.two, way) { page in
                for number in 0..<2 {
                    let field: UITextView = try #require(page.fields.dropFirst(number).first)
                    page.begins(field)
                    try await page.drawn(on: false)
                    try page.takesNothing("\(number): typed in")
                    page.ends(field)
                    #expect(page.cover.isUp, "\(number)")
                    try await page.turns()
                    try page.takesNothing("\(number): the editing ended")
                    page.saysGone()
                    try await page.drawn(on: true)
                    try page.startsNow("\(number): gone")
                }
            }
        }

        enum Told: CaseIterable { case never, before, after }

        /// The card being typed in ends, by time or by a status, or leaves the
        /// page: its field goes, and the end of its editing is told before, after
        /// or never. Told after, by a field that stands in no window, it is an
        /// end and not the word. The other Sends, and one that comes in, wait for
        /// the word.
        @Test(arguments: Way.allCases) func aFieldThatGoesHoldsEverySendUntilTheKeyboardHasGone(_ way: Way) async throws {
            let other: ReplyCard = ReplyShieldTests.card(2)
            let byTime = ReplyCard(id: "1", slot: ReplyShieldTests.slot(1), kind: .ended(ReplyCard.Ended(ReplyScreenTests.offer)), composer: nil, canSend: false,
                                   write: .none, status: nil)
            // #452: and with a draft left unsent, as the board gives it.
            let draftLeft = ReplyCard(id: "1", slot: ReplyShieldTests.slot(1), kind: .ended(ReplyCard.Ended(ReplyScreenTests.offer)), composer: nil,
                                      canSend: false, write: .none, status: nil, draftUnsent: true)
            let changes: [(name: String, cards: [ReplyCard])] = [
                ("by time", [byTime, other]), ("by time, a draft left", [draftLeft, other]), ("by a status", [ReplyShieldTests.ended(1), other]),
                ("off the page", [other]),
                ("another in its place", [ReplyShieldTests.card(3), other]),
            ]
            for (name, cards) in changes {
                for told in Told.allCases {
                    try await Self.page(Self.two, way) { page in
                        let field: UITextView = try #require(page.fields.first)
                        // The page lets go of who hears the field as it removes it:
                        // held here, where the end is told after that.
                        let hears: (any UITextViewDelegate)? = told == .after ? field.delegate : nil
                        page.begins(field)
                        try await page.drawn(on: false)
                        if told == .before { page.ends(field) }
                        try await page.show { $0.cards = cards }
                        let isGone: Bool = try await Accessible.wait(page.live) { field.window == nil && !page.isEdited }
                        #expect(isGone, "\(name): the page has let go of the field")
                        if told == .after {
                            try #require(hears != nil && field.delegate === hears, "vacuity: the end is heard")
                            page.ends(field)
                        }
                        #expect(page.cover.isUp)
                        try page.takesNothing("\(name), told \(told)")
                        page.saysGone()
                        try await page.drawn(on: true)
                        try await Accessible.settle(page.live)
                        try page.startsNow("\(name), told \(told): gone")
                    }
                }
            }
        }

        /// The focus moves to the other card's field, in either order of the two
        /// tellings: the keyboard never counts as gone between.
        @Test(arguments: Way.allCases) func theFocusMovingLeavesEverySendOff(_ way: Way) async throws {
            for endsFirst in [true, false] {
                try await Self.page(Self.two, way) { page in
                    let (first, second) = (try #require(page.fields.first), try #require(page.fields.last))
                    page.begins(first)
                    try await page.drawn(on: false)
                    if endsFirst {
                        page.ends(first)
                        #expect(page.cover.isUp)
                        page.begins(second)
                    } else {
                        page.begins(second)
                        page.ends(first)
                    }
                    #expect(page.cover.isUp)
                    page.saysGone()
                    #expect(page.cover.isUp, "the second is edited")
                    try await page.turns()
                    try page.takesNothing("moved, ends first: \(endsFirst)")
                    page.ends(second)
                    try await page.turns()
                    try page.takesNothing("the second ended")
                    page.saysGone()
                    try await page.drawn(on: true)
                    try page.startsNow("gone")
                }
            }
        }

        /// He types in the first card and moves on to the second, and then the
        /// first card ends: the end of its field is told twice, by the editing
        /// and by the removal. That lets go of the first field alone, so the
        /// word changes nothing while the second is typed in.
        @Test(arguments: Way.allCases) func aCardThatEndsBehindTheOneTypedInLeavesEverySendOff(_ way: Way) async throws {
            try await Self.page(Self.two, way) { page in
                let (first, second) = (try #require(page.fields.first), try #require(page.fields.last))
                page.begins(first)
                try await page.drawn(on: false)
                page.begins(second)
                page.ends(first)
                try await page.show { $0.cards = [ReplyShieldTests.ended(1), ReplyShieldTests.card(2)] }
                let isGone: Bool = try await Accessible.wait(page.live) { first.window == nil }
                try #require(isGone && second.window != nil, "vacuity: the first field alone was removed")
                page.saysGone()
                #expect(page.cover.isUp, "the second is typed in")
                try await page.turns()
                try page.takesNothing("the word while the second is typed in")
                page.ends(second)
                try await page.turns()
                try page.takesNothing("the second ended")
                page.saysGone()
                try await page.drawn(on: true)
                try await Accessible.settle(page.live)
                try page.startsNow("gone")
            }
        }

        // MARK: A field that has left

        /// The ways the first of two cards ends, or leaves the page: its field
        /// goes in each.
        static let leavings: [(name: String, cards: [ReplyCard])] = {
            let other: ReplyCard = ReplyShieldTests.card(2)
            let byTime = ReplyCard(id: "1", slot: ReplyShieldTests.slot(1), kind: .ended(ReplyCard.Ended(ReplyScreenTests.offer)), composer: nil, canSend: false,
                                   write: .none, status: nil)
            // #452: and with a draft left unsent, as the board gives it.
            let draftLeft = ReplyCard(id: "1", slot: ReplyShieldTests.slot(1), kind: .ended(ReplyCard.Ended(ReplyScreenTests.offer)), composer: nil,
                                      canSend: false, write: .none, status: nil, draftUnsent: true)
            return [("by time", [byTime, other]), ("by time, a draft left", [draftLeft, other]), ("by a status", [ReplyShieldTests.ended(1), other]),
                    ("off the page", [other]), ("another in its place", [ReplyShieldTests.card(3), other])]
        }()

        /// A field that has left without the focus can be neither typed in nor
        /// selected (#449). In a window again the system's own interaction, by
        /// which a touch types and selects, does not stand on it, and no editing
        /// begins on it where it is asked by code to take the focus. A beginning
        /// told of it tells the page nothing: no field counts as edited, each
        /// Send takes after its time, and the word that the keyboard has gone
        /// counts once the other card's field is typed in no more.
        @Test(arguments: Way.allCases) func aFieldThatHasLeftTakesNoTyping(_ way: Way) async throws {
            func isTouched(_ view: UITextView) -> Bool { view.interactions.contains { $0 is UITextInteraction } }
            for (name, cards) in Self.leavings {
                try await Self.page(Self.two, way) { page in
                    let field: UITextView = try #require(page.fields.first)
                    // The page lets go of who hears the field as it removes it.
                    let hears: any UITextViewDelegate = try #require(field.delegate)
                    try #require(field.isEditable && field.isSelectable && !field.isFirstResponder, "vacuity: on the page, without the focus")
                    try await page.show { $0.cards = cards }
                    let isGone: Bool = try await Accessible.wait(page.live) { field.window == nil }
                    try #require(isGone, "\(name): the field has left")
                    try await Accessible.settle(page.live)
                    #expect(!field.isEditable && !field.isSelectable, "\(name)")

                    // Beside it in the window: one whose text can be marked.
                    let marked = UITextView()
                    marked.isEditable = false
                    page.live.window.makeKeyAndVisible()
                    for view in [field, marked] {
                        view.frame = CGRect(x: 0, y: 0, width: 200, height: 88)
                        page.live.window.addSubview(view)
                    }
                    try await page.live.run()
                    #expect(!isTouched(field), "\(name): in a window again")
                    try #require(isTouched(marked), "vacuity: it stands on one whose text can be marked")
                    try #require(marked.becomeFirstResponder(), "vacuity: asked first, the one beside it takes the focus")
                    _ = field.becomeFirstResponder()
                    #expect(!page.cover.isUp && !page.isEdited, "\(name): asked to take the focus")
                    field.resignFirstResponder()
                    for view in [field, marked] { view.removeFromSuperview() }

                    page.begins(field)
                    #expect(!page.cover.isUp && !page.isEdited, "\(name): a beginning told of it")
                    try await page.turns()
                    page.uptime.advance(TouchShield.time)
                    let open: [[UInt8]] = cards.filter { $0.composer != nil }.map(\.slot)
                    #expect(try page.taken() == open, "\(name): each Send after its time")

                    let other: UITextView = try #require(page.fields.last)
                    page.begins(other)
                    page.begins(field)
                    page.ends(other)
                    #expect(page.cover.isUp, "\(name): until the word")
                    page.saysGone()
                    #expect(!page.cover.isUp, "\(name): the word, with no field edited")
                    try #require(field.delegate === hears, "vacuity: each beginning was heard")
                }
            }
        }

        /// The row of a field that has left is hidden (#449), whether the field
        /// had the focus as it left or not, and is hidden still where the row
        /// stands in a window again.
        @Test(arguments: [false, true]) func theRowOfAFieldThatHasLeftIsHidden(_ hasFocus: Bool) {
            let world = ReplyScreenTests.World(tops: [700])
            let field: ReplyScreenTests.Field = world.fields[0]
            let row = KeyboardDoneBar(for: field, theme: ThemeID.fallback.theme)
            field.inputAccessoryView = row
            field.hasFocus = hasFocus
            let holder = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 120))
            holder.addSubview(row)
            #expect(!row.isHidden && row.window === holder, "vacuity: it stands, and is shown")
            ReplyTextInput.dismantleUIView(field, coordinator: world.coordinators[0])
            #expect(row.isHidden && field.inputAccessoryView === row)
            row.removeFromSuperview()
            holder.addSubview(row)
            #expect(row.isHidden && row.window === holder, "in a window again")
        }

        /// The same as the page removes the field, in each way: its own row alone
        /// is hidden, the other card's is shown.
        @Test func thePageHidesTheRowOfTheFieldItRemoves() async throws {
            for (name, cards) in Self.leavings {
                try await Self.page(Self.two, .touch) { page in
                    let (field, other) = (try #require(page.fields.first), try #require(page.fields.last))
                    let (row, others) = (try #require(field.inputAccessoryView), try #require(other.inputAccessoryView))
                    try #require(!row.isHidden && !others.isHidden, "vacuity: both are shown")
                    try await page.show { $0.cards = cards }
                    let isGone: Bool = try await Accessible.wait(page.live) { field.window == nil }
                    try #require(isGone && other.window != nil, "\(name): the first field alone has left")
                    try await Accessible.settle(page.live)
                    #expect(row.isHidden && !others.isHidden, "\(name)")
                    page.live.window.addSubview(row)
                    try await page.live.run()
                    #expect(row.isHidden, "\(name): in a window again")
                    row.removeFromSuperview()
                }
            }
        }

        /// A frozen draft's field has no row to hide: it leaves, the page is told
        /// of no editing, and the other Send takes after its time.
        @Test(arguments: Way.allCases) func aFrozenDraftsFieldLeavesWithNoRow(_ way: Way) async throws {
            var draft = ReplyComposer()
            draft.edit("yes")
            draft.freeze()
            let frozen = ReplyCard(id: "1", slot: ReplyShieldTests.slot(1), kind: .open(ReplyScreenTests.offer), composer: draft, canSend: draft.canSend,
                                   write: .mayHaveLanded, status: nil)
            try await Self.page([frozen, ReplyShieldTests.card(2)], way) { page in
                let field: UITextView = try #require(page.fields.first)
                try #require(!field.isEditable && field.inputAccessoryView == nil, "vacuity: frozen, with no row")
                try await page.show { $0.cards = [ReplyShieldTests.ended(1), ReplyShieldTests.card(2)] }
                let isGone: Bool = try await Accessible.wait(page.live) { field.window == nil }
                try #require(isGone, "the field has left")
                try await Accessible.settle(page.live)
                #expect(field.inputAccessoryView == nil && !field.isEditable && !field.isSelectable)
                #expect(!page.cover.isUp && !page.isEdited)
                page.uptime.advance(TouchShield.time)
                #expect(try page.taken() == [ReplyShieldTests.slot(2)])
            }
        }

        /// A field that leaves with the focus keeps both switches as they were
        /// (#449): its editing is the system's to end. Its row is hidden as any
        /// field's. The page waits for the word that the keyboard has gone, and
        /// from the word each Send's time starts anew. The focus is a real one.
        @Test(arguments: Way.allCases) func aFieldThatLeavesWithTheFocusKeepsItsSwitches(_ way: Way) async throws {
            // Hears of this page's keyboard too, for the pages after it.
            _ = Keyboard.system
            try await Self.page(Self.two, way) { page in
                let field: UITextView = try #require(page.fields.first)
                let row: UIView = try #require(field.inputAccessoryView)
                page.live.window.makeKeyAndVisible()
                try #require(field.becomeFirstResponder() && field.isFirstResponder)
                #expect(page.cover.isUp && page.isEdited, "its beginning was told")
                try await page.drawn(on: false)
                try #require(field.isFirstResponder, "vacuity: it has the focus as its card ends")
                try await page.show { $0.cards = [ReplyShieldTests.ended(1), ReplyShieldTests.card(2)] }
                let isGone: Bool = try await Accessible.wait(page.live) { field.window == nil && !page.isEdited }
                try #require(isGone, "the page has let go of the field")
                #expect(field.isEditable && field.isSelectable)
                #expect(row.isHidden)
                #expect(page.cover.isUp)
                try page.takesNothing("before the word")
                page.saysGone()
                try await page.drawn(on: true)
                try await Accessible.settle(page.live)
                try page.startsNow("the word")
            }
        }

        // MARK: The order of what is told

        enum Telling: CaseIterable { case firstBegins, firstEnds, secondBegins, secondEnds, gone, comeUp }

        /// Every order of six tellings about two fields, each beside the rule
        /// worked out anew: up from a beginning until the word that the keyboard
        /// has gone comes with neither field edited. An end told twice, or of a
        /// field that was not edited, lets go of no other.
        @Test func everyOrderOfTellingsKeepsTheRule() {
            let (first, second, all) = (UITextView(), UITextView(), Telling.allCases)
            let orders: Int = (0..<6).reduce(1) { count, _ in count * all.count }
            var (wentUp, wentAway) = (0, 0)
            for number in 0..<orders {
                let center = NotificationCenter()
                let cover = KeyboardCover(center: center)
                var (isFirst, isSecond, isUp, rest) = (false, false, false, number)
                var told: [Telling] = []
                for _ in 0..<6 {
                    let (telling, was) = (all[rest % all.count], isUp)
                    rest /= all.count
                    told.append(telling)
                    switch telling {
                    case .firstBegins: cover.begins(first); (isFirst, isUp) = (true, true)
                    case .firstEnds: cover.ends(first); isFirst = false
                    case .secondBegins: cover.begins(second); (isSecond, isUp) = (true, true)
                    case .secondEnds: cover.ends(second); isSecond = false
                    case .gone:
                        center.post(name: UIResponder.keyboardDidHideNotification, object: nil)
                        if !isFirst && !isSecond { isUp = false }
                    case .comeUp: center.post(name: UIResponder.keyboardDidShowNotification, object: nil)
                    }
                    guard cover.isUp == isUp else {
                        Issue.record("\(told): up is \(cover.isUp), not \(isUp)")
                        return
                    }
                    wentUp += !was && isUp ? 1 : 0
                    wentAway += was && !isUp ? 1 : 0
                }
            }
            #expect(wentUp > 1_000 && wentAway > 1_000, "vacuity: up \(wentUp) times, away \(wentAway) times")
        }

        /// The system says that the keyboard has gone while a reply is typed
        /// (a hardware keyboard that connects then), once or twice, with or
        /// without a word that it is up again: nothing changes. After the end of
        /// the editing it has to say so once more.
        @Test(arguments: Way.allCases) func aWordWhileAFieldIsEditedChangesNothing(_ way: Way) async throws {
            for (times, isUpAgain) in [(1, false), (2, false), (1, true), (2, true)] {
                try await Self.page(Self.two, way) { page in
                    let field: UITextView = try #require(page.fields.first)
                    page.begins(field)
                    try await page.drawn(on: false)
                    for _ in 0..<times {
                        page.saysGone()
                        if isUpAgain { page.saysUp() }
                        #expect(page.cover.isUp)
                    }
                    try await page.turns()
                    try page.takesNothing("\(times), up again: \(isUpAgain): typed in")
                    page.ends(field)
                    try await page.turns()
                    try page.takesNothing("\(times), up again: \(isUpAgain): ended")
                    page.saysGone()
                    try await page.drawn(on: true)
                    try page.startsNow("\(times), up again: \(isUpAgain): said once more")
                }
            }
        }

        /// A system that says it while a field is edited and never after leaves
        /// every Send off, until a field is edited once more, that editing ends
        /// and the word comes.
        @Test(arguments: Way.allCases) func aWordThatNeverComesLeavesEverySendOff(_ way: Way) async throws {
            try await Self.page(Self.two, way) { page in
                let field: UITextView = try #require(page.fields.first)
                page.begins(field)
                try await page.drawn(on: false)
                page.saysGone()
                page.ends(field)
                #expect(page.cover.isUp)
                try await page.turns()
                try page.takesNothing("no word after the end")
                page.begins(field)
                page.ends(field)
                try await page.turns()
                try page.takesNothing("edited once more")
                page.saysGone()
                try await page.drawn(on: true)
                try page.startsNow("the word")
            }
        }

        /// The word and the end of the editing in one turn of the main queue
        /// count in the order they are told.
        @Test(arguments: Way.allCases) func theWordCountsInTheTurnItIsSaid(_ way: Way) async throws {
            try await Self.page(Self.two, way) { page in
                let field: UITextView = try #require(page.fields.first)
                page.begins(field)
                try await page.drawn(on: false)
                page.saysGone()
                page.ends(field)
                #expect(page.cover.isUp)
                try await page.turns()
                #expect(page.cover.isUp, "the word first: not a turn later either")
                try page.takesNothing("the word first")
                page.begins(field)
                page.ends(field)
                page.saysGone()
                #expect(!page.cover.isUp, "the end first: from the word on")
                try await page.drawn(on: true)
                try page.startsNow("the end first")
            }
        }

        /// The word that the keyboard has come up changes nothing, with a field
        /// edited and with none.
        @Test(arguments: Way.allCases) func theKeyboardComingUpTellsNothing(_ way: Way) async throws {
            try await Self.page(Self.two, way) { page in
                page.saysUp()
                #expect(!page.cover.isUp)
                try await page.turns()
                #expect(try page.taken() == Self.two.map(\.slot), "none edited: each Send keeps its time")
                let field: UITextView = try #require(page.fields.first)
                page.begins(field)
                try await page.drawn(on: false)
                page.saysUp()
                try await page.turns()
                try page.takesNothing("typed in")
                page.ends(field)
                page.saysUp()
                try await page.turns()
                try page.takesNothing("ended")
            }
        }

        // MARK: The app away

        /// The app not active and active again while a reply is typed: still off.
        /// In the background the card goes with its field, and the word comes
        /// there: back again, with the cards drawn anew, no Send takes a touch
        /// that began before the app was active and the whole time after it.
        @Test(arguments: Way.allCases) func theAppComingBackStartsEverySendAnew(_ way: Way) async throws {
            try await Self.page(Self.two, way) { page in
                let field: UITextView = try #require(page.fields.first)
                page.begins(field)
                try await page.drawn(on: false)
                try await page.show { $0.isActive = false }
                try page.takesNothing("not active")
                try await page.show { $0.isActive = true }
                try page.takesNothing("active, typed in")
                try await page.show { $0.isActive = false }
                try await page.show { $0.cards = [] }
                let isGone: Bool = try await Accessible.wait(page.live) { field.window == nil && !page.isEdited }
                #expect(isGone)
                page.saysGone()
                #expect(!page.cover.isUp)
                page.uptime.advance(1_000)
                try await page.show { $0.cards = Self.two }
                try await Accessible.settle(page.live)
                try page.takesNothing("back, not yet active")
                let before: TimeInterval = page.uptime.now
                page.uptime.advance(TouchShield.time)
                try await page.show { $0.isActive = true }
                try await page.drawn(on: true)
                if way == .touch { #expect(try page.taken(began: before).isEmpty, "a touch that began before") }
                try page.startsNow("active")
            }
        }

        // MARK: A touch under way

        /// A touch that began while Send was off is not taken once Send is on
        /// and the time has run.
        @Test func aTouchThatBeganWhileSendWasOffIsNotTaken() async throws {
            try await Self.page(Self.two, .touch) { page in
                let field: UITextView = try #require(page.fields.first)
                page.begins(field)
                try await page.drawn(on: false)
                page.ends(field)
                let began: TimeInterval = page.uptime.now
                page.uptime.advance(1)
                page.saysGone()
                try await page.drawn(on: true)
                #expect(try page.taken().isEmpty, "at once")
                page.uptime.advance(1_000)
                #expect(try page.taken(began: began).isEmpty)
                #expect(try page.taken() == Self.two.map(\.slot), "vacuity: one that begins now is")
            }
        }

        /// A touch that began on a Send that had stood on offer, before he began
        /// to type: refused once Send is off.
        @Test func aTouchFromBeforeTheEditingIsRefusedOnceSendIsOff() async throws {
            try await Self.page(Self.two, .touch) { page in
                let field: UITextView = try #require(page.fields.first)
                let began: TimeInterval = page.uptime.now
                #expect(try page.taken(began: began) == Self.two.map(\.slot), "vacuity: before it, Send was live and under the touch")
                page.uptime.advance(TouchShield.time / 10)
                page.begins(field)
                try await page.drawn(on: false)
                #expect(try page.taken(began: began).isEmpty)
            }
        }

        /// A field typed in again before the whole time has run, in the turn of
        /// the word and a turn later: nothing is taken between, and nothing after
        /// until the word has come once more.
        @Test(arguments: Way.allCases) func typingAgainHoldsEverySendAgain(_ way: Way) async throws {
            for isLater in [false, true] {
                try await Self.page(Self.two, way) { page in
                    let field: UITextView = try #require(page.fields.first)
                    page.begins(field)
                    try await page.drawn(on: false)
                    page.ends(field)
                    page.saysGone()
                    #expect(!page.cover.isUp)
                    if isLater {
                        try await page.drawn(on: true)
                        page.uptime.advance(TouchShield.time - page.instant)
                        #expect(try page.taken().isEmpty, "between")
                    }
                    page.begins(field)
                    #expect(page.cover.isUp)
                    try await page.drawn(on: false)
                    try page.takesNothing("typed in again, a turn later: \(isLater)")
                    page.ends(field)
                    try await page.turns()
                    try page.takesNothing("ended again, a turn later: \(isLater)")
                    page.saysGone()
                    try await page.drawn(on: true)
                    try page.startsNow("gone again, a turn later: \(isLater)")
                }
            }
        }

        // MARK: Send while the keyboard is up

        /// A Send that waits for the keyboard is drawn as the Send of a draft
        /// that cannot go, and read as that one.
        @Test func sendIsDrawnAndReadAsOff() async throws {
            let size = CGSize(width: 375, height: 900)
            let ready: ReplyCard = ReplyShieldTests.card(1)
            let held = ReplyCard(id: ready.id, slot: ready.slot, kind: ready.kind, composer: ready.composer, canSend: false, write: .none, status: nil)
            struct Seen { let picture: Picture; let traits: UIAccessibilityTraits; let words: [String]; let rows: Range<Int> }
            func seen(_ card: ReplyCard, isTyped: Bool) async throws -> Seen {
                let page = try Page([card], .touch, size: size)
                defer { page.live.close() }
                _ = try await Accessible.wait(page.live) { page.sends.count == 1 }
                try await Accessible.settle(page.live)
                if isTyped { page.begins(try #require(page.fields.first)) }
                try await page.drawn(on: !isTyped && card.canSend)
                let send: NSObject = try #require(page.sends.first)
                let place: CGRect = send.accessibilityFrame.insetBy(dx: 0, dy: -8)
                let rows: Range<Int> = Int(place.minY * page.live.scale)..<Int(place.maxY * page.live.scale)
                return Seen(picture: try await page.live.picture(), traits: send.accessibilityTraits, words: Accessible.words(page.live.window), rows: rows)
            }
            try await Accessible.on {
                let on: Seen = try await seen(ready, isTyped: false)
                let off: Seen = try await seen(ready, isTyped: true)
                let cannot: Seen = try await seen(held, isTyped: false)
                #expect(off.rows == cannot.rows && on.rows == off.rows)
                #expect(off.picture.looksLike(cannot.picture, in: off.rows))
                #expect(!on.picture.looksLike(off.picture, in: off.rows), "vacuity: one on offer looks otherwise")
                #expect(off.traits == cannot.traits && off.traits.contains(.notEnabled) && !on.traits.contains(.notEnabled))
                #expect(off.words == cannot.words && off.words == on.words, "no word changes")
            }
        }

        /// A frozen draft's field has no row. What is told of it, and its taking
        /// the focus, leave each Send as it was, its time included; and beside a
        /// field that is typed in it changes nothing either.
        @Test(arguments: Way.allCases) func aFrozenDraftsFieldTellsNothing(_ way: Way) async throws {
            var draft = ReplyComposer()
            draft.edit("yes")
            draft.freeze()
            let frozen = ReplyCard(id: "1", slot: ReplyShieldTests.slot(1), kind: .open(ReplyScreenTests.offer), composer: draft, canSend: draft.canSend,
                                   write: .mayHaveLanded, status: nil)
            let cards: [ReplyCard] = [frozen, ReplyShieldTests.card(2)]
            try await Self.page(cards, way) { page in
                let (field, other) = (try #require(page.fields.first), try #require(page.fields.last))
                #expect(!field.isEditable && field.inputAccessoryView == nil)
                #expect(other.isEditable && other.inputAccessoryView is KeyboardDoneBar, "vacuity: the other has one")
                page.begins(field)
                #expect(!page.cover.isUp)
                try await page.turns()
                #expect(try page.taken() == cards.map(\.slot), "told of an editing: each Send keeps its time")
                page.ends(field)
                page.live.window.makeKeyAndVisible()
                try #require(field.becomeFirstResponder(), "vacuity: its text can be marked, so it can have the focus")
                #expect(!page.cover.isUp)
                try await page.turns()
                #expect(try page.taken() == cards.map(\.slot), "with the focus: each Send keeps its time")
                field.resignFirstResponder()
                page.begins(other)
                try await page.drawn(on: false)
                page.begins(field)
                page.ends(field)
                #expect(page.cover.isUp, "the other is typed in")
                try await page.turns()
                try page.takesNothing("beside one that is typed in")
                page.ends(other)
                page.saysGone()
                try await page.drawn(on: true)
                try page.startsNow("gone")
            }
        }

        // MARK: What is read

        /// VoiceOver's order on an open card, whole.
        @Test func theCardIsReadFromItsLabelToSend() async throws {
            try await Accessible.on {
                let live = try LiveView(ReplyScreen(cards: [ReplyShieldTests.card(1)], now: ReplyScreenTests.offer.mintedAt.addingTimeInterval(60), biometry: .available(.faceID),
                                                    waiting: 0, terms: Accessible.terms, edit: { _, _ in }, send: { _ in }), size: CGSize(width: 375, height: 900))
                defer { live.close() }
                _ = try await Accessible.wait(live) { !Accessible.buttons(live.window, "Send").isEmpty }
                let order: [String] = ["notes", "Idle — offered 1 min ago", "Claude's last message", "All 12 tests pass.", "Your reply", "Your reply",
                                       "Preview — exactly what is sent", "yes", "Ready to send", "Send with Face ID"]
                #expect(Accessible.words(live.window) == order)
            }
        }
    }
}
