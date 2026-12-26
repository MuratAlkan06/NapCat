import Foundation
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The keyboard's row over a reply's field (#415): Done, which only puts the
/// keyboard away, on a ground that nothing of the page is seen or touched
/// through; and the taps that fall at its place as the keyboard leaves. Fields
/// here take the focus, so they run in one line with `ReplyShieldTests`.
/// Software keys, memory and fakes only.
extension ReplyShieldTests {
    @MainActor @Suite struct KeyboardDoneTests {
        /// The board's cards on a page whose keyboard is told by the test.
        struct BoardPage: View {
            let board: ReplyBoard
            let now: Date
            let terms: TouchTerms
            let cover: KeyboardCover

            var body: some View {
                ReplyScreen(cards: board.cards(at: now), now: now, biometry: board.biometry, waiting: 0, terms: terms,
                            edit: { board.edit($0, text: $1) }, send: { slot in Task { await board.send(slot) } }, cover: cover)
            }
        }

        /// A board with one offer on it, on a screen that can take the focus.
        @MainActor final class Stage {
            let world: ReplyWorld
            let gate = ScriptedBiometricGate()
            let writer = ReplyBoardTests.Writer()
            let uptime = TestUptime()
            let words = NotificationCenter()
            let cover: KeyboardCover
            let board: ReplyBoard
            let live: LiveView

            init(size: CGSize = ReplyShieldTests.page) throws {
                // Hears of this page's keyboard too, for the pages after it.
                _ = Keyboard.system
                world = try ReplyWorld()
                cover = KeyboardCover(center: words)
                board = ReplyBoardTests.board(world, gate: gate, writer: writer)
                board.receive(ReplyClaims(offers: [try world.offer()], statuses: []))
                live = try LiveView(BoardPage(board: board, now: world.clock.now, terms: uptime.terms(), cover: cover), size: size)
            }

            var cards: [ReplyCard] { board.cards(at: world.clock.now) }

            func field() throws -> UITextView {
                func first(_ view: UIView) -> UITextView? { (view as? UITextView) ?? view.subviews.lazy.compactMap(first).first }
                return try #require(first(live.view), "the open card's field")
            }

            var sends: [NSObject] { Accessible.buttons(live.window, "Send") }

            func isOn(_ isOn: Bool) async throws {
                let isSo: Bool = try await Accessible.wait(live) { !self.sends.isEmpty && self.sends.allSatisfy { $0.accessibilityTraits.contains(.notEnabled) != isOn } }
                try #require(isSo, "each Send is read as \(isOn ? "on" : "off")")
            }

            /// What was asked and sent so far.
            func asked() async -> [Int] { [gate.requests.count, world.keys.enclave.signed.count, await writer.written.count] }
        }

        static func bar(of field: UITextView) throws -> KeyboardDoneBar { try #require(field.inputAccessoryView as? KeyboardDoneBar) }

        static func tap(_ bar: KeyboardDoneBar) { bar.done.sendActions(for: .primaryActionTriggered) }

        // MARK: Done

        /// Done puts the keyboard away: the focus is gone at once. The draft is
        /// as it was, nothing is sent and no match is asked for, though the reply
        /// is ready to go.
        @Test func donePutsTheKeyboardAwayAndDoesNothingElse() async throws {
            let stage = try Stage()
            defer { stage.live.close() }
            stage.board.edit(ReplyWorld.slot, text: ReplyBoardTests.text)
            stage.live.window.makeKeyAndVisible()
            _ = try await Accessible.wait(stage.live) { (try? stage.field().text) == ReplyBoardTests.text }
            let field: UITextView = try stage.field()
            let bar: KeyboardDoneBar = try Self.bar(of: field)
            var actions = 0
            bar.done.enumerateEventHandlers { _, _, _, _ in actions += 1 }
            #expect(actions == 1, "it does one thing")
            let before: [ReplyCard] = stage.cards
            try #require(before.first?.canSend == true, "vacuity: the reply is ready to go")
            try #require(field.becomeFirstResponder() && field.isFirstResponder)
            #expect(stage.cover.isUp)
            Self.tap(bar)
            #expect(!field.isFirstResponder)
            #expect(stage.cover.isUp, "until the system says that the keyboard has gone")
            try await stage.live.run(for: .milliseconds(200))
            #expect(await stage.asked() == [0, 0, 0])
            #expect(stage.cards == before && field.text == ReplyBoardTests.text)
            stage.words.post(name: UIResponder.keyboardDidHideNotification, object: nil)
            #expect(!stage.cover.isUp, "the end of the editing was told")
        }

        /// The keyboard's Done and the sheet's own are told apart by VoiceOver:
        /// what is read is the row's one element, a button, and begins with the
        /// word that is seen.
        @Test func theTwoDonesHaveTheirOwnNames() async throws {
            try await Accessible.on {
                let stage = try Stage()
                defer { stage.live.close() }
                stage.live.window.makeKeyAndVisible()
                _ = try await Accessible.wait(stage.live) { (try? stage.field()) != nil }
                let field: UITextView = try stage.field()
                let bar: KeyboardDoneBar = try Self.bar(of: field)
                try #require(field.becomeFirstResponder())
                let isRead: Bool = try await Accessible.wait(stage.live) { bar.window != nil && bar.done.isAccessibilityElement }
                let (seen, spoken) = (try #require(bar.done.title(for: .normal)), try #require(bar.done.accessibilityLabel))
                #expect(isRead && bar.done.accessibilityTraits.contains(.button))
                #expect(spoken != ReplySheet.done && spoken.hasPrefix(seen), "\(spoken)")
                field.resignFirstResponder()
            }
        }

        // MARK: Two taps at Done's place

        /// Done, and then taps on the Send that stands there: one that began with
        /// Done's own, one half the time later, one long after while the keyboard
        /// is not said to have gone, and one just before the whole time from that
        /// word. None asks for a match or sends. The first that begins at the
        /// whole time sends, once.
        @Test func aSecondTapAtDonesPlaceSendsNothing() async throws {
            try await Accessible.on {
                let stage = try Stage()
                defer { stage.live.close() }
                stage.board.edit(ReplyWorld.slot, text: ReplyBoardTests.text)
                stage.live.window.makeKeyAndVisible()
                _ = try await Accessible.wait(stage.live) { stage.sends.count == 1 }
                try await Accessible.settle(stage.live)
                stage.uptime.advance(1_000)
                let field: UITextView = try stage.field()
                try #require(field.becomeFirstResponder())
                try await stage.isOn(false)
                @MainActor func tap(_ name: String, sends count: Int) async throws {
                    try Accessible.touch(try #require(stage.sends.first), in: stage.live.window, began: stage.uptime.now)
                    try await stage.live.run()
                    if count > 0 { _ = try await Accessible.wait(stage.live) { stage.cards.first?.write == .sent } }
                    #expect(await stage.asked() == [count, count, count], "\(name)")
                }
                Self.tap(try Self.bar(of: field))
                #expect(!field.isFirstResponder)
                try await tap("with Done's own", sends: 0)
                stage.uptime.advance(TouchShield.time / 2)
                try await tap("half the time later", sends: 0)
                stage.uptime.advance(1_000)
                try await tap("not said to have gone", sends: 0)
                stage.words.post(name: UIResponder.keyboardDidHideNotification, object: nil)
                try await stage.isOn(true)
                try await tap("as it is said to have gone", sends: 0)
                stage.uptime.advance(TouchShield.time - TouchShieldTests.instant)
                try await tap("just before the whole time", sends: 0)
                stage.uptime.advance(TouchShieldTests.instant)
                try await tap("at the whole time", sends: 1)
            }
        }

        // MARK: The row

        /// The row alone over a page of a color that nothing in it has, as wide
        /// as `width`, with `foot` under it as a phone without a home button has.
        static func laidOut(_ width: CGFloat, foot: CGFloat, text: UIContentSizeCategory) throws -> (window: UIWindow, bar: KeyboardDoneBar) {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
            window.frame = CGRect(x: 0, y: 0, width: width, height: 300)
            let holder = UIViewController()
            window.rootViewController = holder
            window.isHidden = false
            holder.view.backgroundColor = .magenta
            holder.traitOverrides.preferredContentSizeCategory = text
            let bar = KeyboardDoneBar(for: UITextView(), theme: ThemeID.fallback.theme)
            holder.view.addSubview(bar)
            holder.additionalSafeAreaInsets.bottom = foot - window.safeAreaInsets.bottom
            window.layoutIfNeeded()
            let height: CGFloat = ThemeID.fallback.theme.minTouchTarget + foot
            bar.frame = CGRect(x: 0, y: holder.view.bounds.height - height, width: width, height: height)
            window.layoutIfNeeded()
            return (window, bar)
        }

        /// Opaque, its ground over its whole frame, down to its lower edge; Done
        /// and nothing else in it; and every point of it the row's or Done's.
        @Test func theRowCoversWhatIsUnderIt() throws {
            for width: CGFloat in [375, 420, 440] {
                for foot: CGFloat in [0, 34] {
                    for text: UIContentSizeCategory in [.large, .accessibilityExtraExtraExtraLarge] {
                        let (window, bar) = try Self.laidOut(width, foot: foot, text: text)
                        defer { window.isHidden = true }
                        let name = "\(width) \(foot) \(text.rawValue)"
                        #expect(bar.subviews.compactMap { $0 as? UIControl } == [bar.done] && bar.subviews.count == 2, "\(name): Done, and a line")
                        let done: CGRect = bar.done.frame
                        #expect(done.width >= 44 && done.height >= 44 && bar.bounds.contains(done), "\(name): \(done)")
                        #expect(done.maxY <= bar.bounds.maxY - foot, "\(name): Done is clear of the foot")
                        var through: [CGPoint] = []
                        for x in stride(from: CGFloat(0.5), to: width, by: 3) {
                            for y in stride(from: CGFloat(0.5), to: bar.bounds.height, by: 3) {
                                let hit: UIView? = window.hitTest(bar.convert(CGPoint(x: x, y: y), to: window), with: nil)
                                if hit?.isDescendant(of: bar) != true { through.append(CGPoint(x: x, y: y)) }
                            }
                        }
                        #expect(through.isEmpty, "\(name): a touch goes through at \(through.prefix(3))")
                        #expect(window.hitTest(CGPoint(x: width / 2, y: bar.frame.minY - 1), with: nil)?.isDescendant(of: bar) == false, "vacuity: over it, the page")
                        let format = UIGraphicsImageRendererFormat()
                        format.scale = 1
                        format.preferredRange = .standard
                        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { window.layer.render(in: $0.cgContext) }
                        let picture = Picture(try #require(image.cgImage))
                        let seen: [Int] = picture.rows(holding: 0xFF00FF, slack: 60)
                        #expect(seen == Array(0..<Int(bar.frame.minY)), "\(name): the page is seen over the row alone")
                        #expect(bar.isOpaque && bar.alpha == 1 && bar.backgroundColor?.cgColor.alpha == 1)
                    }
                }
            }
        }

        /// On the phone it stands as wide as the screen.
        @Test func theRowIsAsWideAsTheScreen() async throws {
            let screen: CGSize = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first).screen.bounds.size
            let stage = try Stage(size: screen)
            defer { stage.live.close() }
            stage.live.window.makeKeyAndVisible()
            _ = try await Accessible.wait(stage.live) { (try? stage.field()) != nil }
            let field: UITextView = try stage.field()
            let bar: KeyboardDoneBar = try Self.bar(of: field)
            try #require(field.becomeFirstResponder())
            let stands: Bool = try await Accessible.wait(stage.live) { bar.window != nil && bar.bounds.width == screen.width }
            #expect(stands, "\(bar.frame), on \(screen)")
            #expect(bar.convert(bar.bounds, to: nil).minX == 0)
            field.resignFirstResponder()
        }
    }
}
