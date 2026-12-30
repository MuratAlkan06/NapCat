import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// A prompt's page belongs to its prompt (#451). A sheet that comes to stand
/// for another prompt begins a new page: its own moment, its own clock, its
/// own gates, its own scroll and measures. While one prompt is open nothing of
/// its page begins again. The clocks are the test's; fakes only.
@MainActor @Suite(.serialized) struct PromptPageIdentityTests {
    typealias F = RequestFixtures
    typealias Page = PromptPageTests.Page

    static let allow: String = AnswerPlacesTests.allowTitle
    static let deny: String = AnswerPlacesTests.denyTitle

    /// What the sheet is asked to stand for, and the scene it stands in.
    struct Shown {
        var id: PromptID
        var phase = ScenePhase.active
    }

    /// Two prompts and one sheet, on a screen that a test turns from one to the
    /// other. The match and the save of an answer wait until the test says how
    /// each ends.
    @MainActor final class Stage {
        let date = TestClock()
        let uptime = TestUptime()
        let answers = RootSheetTests.Answers()
        /// Each moment the sheet's clock has waited for, and each whose wait
        /// was cancelled.
        let waits = Notes<Date>(), cancelled = Notes<Date>()
        let inbox: RequestInbox
        let first: PendingRequest, second: PendingRequest
        let shown: OutcomeFeelTests.Model<Shown>
        let live: LiveView

        /// `windows` are the two prompts' own, from the test's first moment on.
        /// Commands that are `long` scroll in their box. Without `both` the
        /// second has not been read yet. With `slides` nothing is up, and the
        /// sheet is the test's to present.
        init(_ size: DynamicTypeSize = .large, windows: (TimeInterval, TimeInterval) = (F.ttl, F.ttl), long: Bool = false, both: Bool = true,
             slides: Bool = false) throws {
            let (date, waits, cancelled) = (self.date, self.waits, self.cancelled)
            func request(_ number: UInt64, _ window: TimeInterval) -> PendingRequest {
                let command: String = "make \(number)" + (long ? " && \(AnswerPlacesTests.long)" : "")
                return F.request(number, createdAt: date.now, window: window, preview: PromptTitleTests.Stage.preview(command))
            }
            (first, second) = (request(1, windows.0), request(2, windows.1))
            let inbox = RequestInbox(writer: answers, biometrics: answers, keyring: F.pairedKeyring(), clock: { date.now })
            inbox.receive(both ? [first, second] : [first])
            self.inbox = inbox
            shown = OutcomeFeelTests.Model(Shown(id: first.id))
            // Each is told from the one before it by a mark of its own. A wait
            // ends as the test's date comes to its moment.
            clock = {
                let mark = UUID()
                return SheetClock(now: { _ = mark; return date.now }) { moment in
                    waits.note(moment)
                    do {
                        while date.now < moment { try await Task.sleep(for: .milliseconds(5)) }
                    } catch {
                        cancelled.note(moment)
                        throw error
                    }
                }
            }
            let phone = CGSize(width: 375, height: 667)
            live = try slides ? LiveView(Color.white, size: phone) : LiveView(Self.sheet(shown, inbox, clock, uptime), size: phone, text: size)
        }

        /// Makes a clock for the sheet, another one each time.
        private let clock: () -> SheetClock

        /// The sheet, as its presenter draws it. A redraw of the presenter hands
        /// it another clock, so the sheet is drawn again too.
        var sheet: some View { Self.sheet(shown, inbox, clock, uptime) }

        private static func sheet(_ shown: OutcomeFeelTests.Model<Shown>, _ inbox: RequestInbox, _ clock: @escaping () -> SheetClock,
                                  _ uptime: TestUptime) -> some View {
            OutcomeFeelTests.Host(model: shown) { shown in
                PendingRequestSheet(inbox: inbox, id: shown.id, clock: clock(), touchClock: uptime.clock).environment(\.scenePhase, shown.phase)
            }
        }

        /// The sheet has come up for the first prompt, with both answers on
        /// offer.
        func opens() async throws {
            try #require(try await offers(first), "it opens: \(words)")
            try await Accessible.settle(live)
        }

        func close() {
            answers.desk.close()
            live.close()
        }

        var words: [String] { Accessible.words(live.window) }

        /// Whether the card on the screen is `request`'s.
        func draws(_ request: PendingRequest) -> Bool {
            let command: String = request.id == first.id ? "make 1" : "make 2"
            return words.contains { $0.contains("\(PendingRequestScreen.inputHeader): \(command)") }
        }

        /// Whether `request`'s page comes up with both answers on offer.
        func offers(_ request: PendingRequest) async throws -> Bool {
            try await Accessible.wait(live) { draws(request) && Set(Accessible.frames(live.window).keys) == [allow, deny] }
        }

        /// Whether the line comes to be on the screen.
        func says(_ line: String) async throws -> Bool { try await Accessible.wait(live) { words.contains(line) } }

        /// The page's scroll view and its command's box.
        func scrolls() throws -> [UIScrollView] {
            let all: [UIScrollView] = PromptPageTests.scrolls(live.view)
            try #require(all.count == 2, "\(all.count) scroll views")
            return all
        }

        func page() throws -> Page { try PromptPageTests.page(live.view) }

        /// The gates of the answers on the screen, Allow's first.
        var gates: [TouchGate] { PromptPageIdentityTests.gates(live.window) }

        func answer(_ request: PendingRequest) -> RequestAnswer? { inbox.entries[request.id]?.answer }

        /// Allow is activated at this moment.
        private func activate(_ way: AnswerPlacesTests.Way) throws {
            let button: NSObject = try #require(Accessible.buttons(live.window, allow).first, "\(words)")
            switch way {
            case .voiceOver: _ = button.accessibilityActivate()
            case .touch: try Accessible.touch(button, in: live.window, began: uptime.now)
            }
        }

        /// Whether an activation of Allow at this moment asks for no match.
        func refuses(_ way: AnswerPlacesTests.Way = .voiceOver) async throws -> Bool {
            let before: Int = answers.asked
            try activate(way)
            try await live.run(for: .milliseconds(150))
            return answers.asked == before
        }

        /// Whether one asks for one match.
        func takes(_ way: AnswerPlacesTests.Way = .voiceOver) async throws -> Bool {
            let before: Int = answers.asked
            try activate(way)
            _ = try await Accessible.wait(live) { answers.asked > before }
            try await live.run()
            return answers.asked == before + 1
        }

        /// Allow, once it has stood for the whole time: its match is asked for.
        func allows() async throws {
            try await Accessible.settle(live)
            uptime.advance(TouchShield.time)
            let isAsked: Bool = try await takes()
            try #require(isAsked, "the match is asked for")
        }

        /// The first prompt's answer comes to be `answer`.
        func comes(to answer: RequestAnswer) async throws {
            let isThere: Bool = try await Accessible.wait(live) { self.answer(first) == answer }
            try #require(isThere, "\(answer), not \(String(describing: self.answer(first)))")
        }

        /// The first prompt comes to carry a note: an Allow whose match was not
        /// given. Both answers are on offer again.
        func leavesANote() async throws {
            try await allows()
            answers.desk.matches(false)
            try await comes(to: .notConfirmed)
            try #require(try await offers(first))
            try await Accessible.settle(live)
        }
    }

    static func gates(_ window: UIWindow) -> [TouchGate] {
        Accessible.places(window).compactMap { ($0.next as? PlaceReader.Controller)?.gate }
    }

    /// Whether none of `these` is one of `those`. Both are held, so no two are
    /// told alike by a place in memory used again.
    static func areNew<Thing: AnyObject>(_ these: [Thing], _ those: [Thing]) -> Bool {
        !these.isEmpty && !those.isEmpty && !these.contains { this in those.contains { $0 === this } }
    }

    static func areTheSame<Thing: AnyObject>(_ these: [Thing], _ those: [Thing]) -> Bool {
        these.count == those.count && zip(these, those).allSatisfy { $0 === $1 }
    }

    // MARK: Another prompt

    /// The first prompt's page carries a note and is scrolled to its end, its
    /// command too. Another prompt's page has its own gates and its own scroll
    /// views, both at their tops, ends under its own last line, and nothing of
    /// the first page is on the screen.
    @Test func anotherPromptsPageIsANewPage() async throws {
        try await Accessible.on {
            let stage = try Stage(.accessibility5, long: true)
            defer { stage.close() }
            try await stage.opens()
            try await stage.leavesANote()
            let before: [UIScrollView] = try stage.scrolls()
            try #require(PromptPageTests.scrollToTheEnd(before[0]))
            before[1].contentOffset.y = 100
            try await stage.live.run()
            let moved: [CGFloat] = before.map(\.contentOffset.y)
            try #require(moved[0] > 100 && moved[1] == 100, "vacuity: both were scrolled: \(moved)")
            let (gates, spots, first): ([TouchGate], [UIView], Page) = (stage.gates, Accessible.places(stage.live.window), try stage.page())
            try #require(gates.count == 2 && spots.count == 2)

            stage.shown.value.id = stage.second.id
            try #require(try await stage.offers(stage.second))
            try await Accessible.settle(stage.live)
            #expect(Self.areNew(stage.gates, gates), "its own gates")
            #expect(spots.allSatisfy { $0.window == nil }, "the first page's answers have left the screen")
            let after: [UIScrollView] = try stage.scrolls()
            #expect(!before.contains { $0 === after[0] }, "its own scroll view")
            #expect(!before.contains { $0 === after[1] }, "its own command's scroll view")
            let tops: [CGFloat] = after.map { -$0.adjustedContentInset.top }
            #expect(AnswerPlacesTests.same(after[0].contentOffset.y, tops[0]), "the page at its top: \(after[0].contentOffset.y), not \(tops[0])")
            #expect(AnswerPlacesTests.same(after[1].contentOffset.y, tops[1]), "the command at its top: \(after[1].contentOffset.y), not \(tops[1])")
            let second: Page = try stage.page()
            #expect(second.endsUnderItsLastLine, "\(second)")
            #expect(first.content > second.line + PromptPageTests.space + 10, "vacuity: the first page had kept more room: \(first), then \(second)")
        }
    }

    /// The first prompt's window closes on the open page, and minutes later the
    /// sheet stands for another prompt: its line says that prompt's own
    /// minutes, its clock waits for that prompt's marks, and as its window
    /// closes the answers leave and it says Expired. Nothing is read and
    /// nothing is pressed.
    @Test func anotherPromptsPageHasItsOwnMomentAndClock() async throws {
        try await Accessible.on {
            let stage = try Stage(windows: (70, 600))
            defer { stage.close() }
            let start: Date = stage.date.now
            func marks(_ seconds: TimeInterval...) -> [Date] { seconds.map { start.addingTimeInterval($0) } }
            try await stage.opens()
            #expect(try await stage.says("Pending — expires in 1 min"))
            stage.date.set(start.addingTimeInterval(10))
            #expect(try await stage.says("Warning: Pending — expires in under a minute"))
            stage.date.set(start.addingTimeInterval(70))
            #expect(try await stage.says("Note: Expired — only your Mac can answer it now"))
            stage.date.set(start.addingTimeInterval(250))
            try await stage.live.run(for: .milliseconds(200))
            try #require(stage.waits.all == marks(10, 70), "its clock waits for nothing more: \(stage.waits.all)")

            stage.shown.value.id = stage.second.id
            #expect(try await stage.offers(stage.second))
            #expect(try await stage.says("Pending — expires in 5 min"), "\(stage.words)")
            #expect(stage.waits.all == marks(10, 70, 300), "\(stage.waits.all.map { $0.timeIntervalSince(start) })")
            stage.date.set(start.addingTimeInterval(541))
            #expect(try await stage.says("Warning: Pending — expires in under a minute"), "\(stage.words)")
            #expect(stage.waits.all == marks(10, 70, 300, 600), "\(stage.waits.all.map { $0.timeIntervalSince(start) })")
            stage.date.set(start.addingTimeInterval(600))
            #expect(try await stage.says("Note: Expired — only your Mac can answer it now"), "\(stage.words)")
            #expect(Accessible.places(stage.live.window).isEmpty && Accessible.frames(stage.live.window).isEmpty, "its answers have left")
            #expect(stage.answers.asked == 0)
        }
    }

    /// The same with the first prompt still open: its wait is cancelled, and
    /// from then on the other prompt's marks alone are waited for.
    @Test func anotherPromptsPageEndsTheFirstOnesWait() async throws {
        try await Accessible.on {
            let stage = try Stage(windows: (590, 605))
            defer { stage.close() }
            let start: Date = stage.date.now
            func marks(_ seconds: TimeInterval...) -> [Date] { seconds.map { start.addingTimeInterval($0) } }
            try await stage.opens()
            try #require(stage.waits.all == marks(50) && stage.cancelled.all.isEmpty)
            stage.date.set(start.addingTimeInterval(20))
            stage.shown.value.id = stage.second.id
            #expect(try await stage.offers(stage.second))
            #expect(try await Accessible.wait(stage.live) { stage.cancelled.all == marks(50) }, "the first one's wait is cancelled")
            #expect(try await Accessible.wait(stage.live) { stage.waits.all == marks(50, 65) }, "\(stage.waits.all.map { $0.timeIntervalSince(start) })")
            stage.date.set(start.addingTimeInterval(66))
            #expect(try await Accessible.wait(stage.live) { stage.waits.all == marks(50, 65, 125) }, "\(stage.waits.all.map { $0.timeIntervalSince(start) })")
            #expect(stage.cancelled.all == marks(50))
        }
    }

    /// The other prompt's first drawing, read in the turn it is asked for, as
    /// soon as it is laid out: its line is of the moment it is, and one whose
    /// window has closed by then has no answer.
    @Test(arguments: [600.0, 200]) func anotherPromptsFirstDrawingIsOfItsOwnMoment(_ window: TimeInterval) async throws {
        try await Accessible.on {
            let stage = try Stage(windows: (70, window))
            defer { stage.close() }
            let start: Date = stage.date.now
            try await stage.opens()
            stage.date.set(start.addingTimeInterval(70))
            #expect(try await stage.says("Note: Expired — only your Mac can answer it now"))
            stage.date.set(start.addingTimeInterval(250))
            stage.shown.value.id = stage.second.id
            // No suspension from here to the reading.
            stage.live.view.setNeedsLayout()
            stage.live.window.layoutIfNeeded()
            let words: [String] = stage.words
            let places: Int = Accessible.places(stage.live.window).count
            try #require(stage.draws(stage.second), "vacuity: the other prompt is drawn: \(words)")
            let line: String = window == 600 ? "Pending — expires in 5 min" : "Note: Expired — only your Mac can answer it now"
            #expect(words.contains(line), "\(words)")
            #expect(words.filter { $0.contains("Pending") }.count == (window == 600 ? 1 : 0), "\(words)")
            if window == 200 { #expect(places == 0 && Accessible.buttons(stage.live.window, Self.allow).isEmpty, "\(words)") }
        }
    }

    /// The other prompt's answers take nothing at once nor an instant before
    /// the whole time, however long the first prompt's had stood, and then one:
    /// one match, for the other prompt, whose answer alone is written.
    @Test(arguments: AnswerPlacesTests.Way.allCases) func anotherPromptsAnswersWaitTheWholeTime(_ way: AnswerPlacesTests.Way) async throws {
        try await Accessible.on {
            let stage = try Stage()
            defer { stage.close() }
            try await stage.opens()
            stage.uptime.advance(100)
            stage.shown.value.id = stage.second.id
            try #require(try await stage.offers(stage.second))
            #expect(try await stage.refuses(way), "at once")
            try await Accessible.settle(stage.live)
            #expect(try await stage.refuses(way), "as it has come to stand")
            stage.uptime.advance(TouchShield.time - TouchShieldTests.instant)
            #expect(try await stage.refuses(way), "an instant before the whole time")
            #expect(stage.answers.asked == 0 && stage.answers.written.isEmpty)
            #expect(stage.answer(stage.first) == RequestAnswer.none && stage.answer(stage.second) == RequestAnswer.none)
            stage.uptime.advance(TouchShieldTests.instant)
            #expect(try await stage.takes(way), "the whole time")
            #expect(stage.answer(stage.first) == RequestAnswer.none && stage.answer(stage.second) == .confirming(.allow))
            stage.answers.desk.matches(true)
            #expect(try await Accessible.wait(stage.live) { stage.answers.written.count == 1 })
            #expect(stage.answers.asked == 1 && stage.answers.written.map(\.promptID) == [stage.second.id])
        }
    }

    // MARK: One prompt

    /// While one prompt is open its page stays through a read that brings
    /// another prompt, a passing minute, the app inactive and active again, and
    /// two answers under way to their ends: the same scroll views where they
    /// were, the room its lines had, no mark waited for twice, one match for
    /// each answer, and the same two gates for as long as both are on offer.
    @Test func onePromptsPageStays() async throws {
        try await Accessible.on {
            let stage = try Stage(.accessibility5, windows: (590, 600), long: true, both: false)
            defer { stage.close() }
            let start: Date = stage.date.now
            try await stage.opens()
            try await stage.leavesANote()
            let (scrolls, gates): ([UIScrollView], [TouchGate]) = (try stage.scrolls(), stage.gates)
            try #require(PromptPageTests.scrollToTheEnd(scrolls[0]) && gates.count == 2)
            scrolls[1].contentOffset.y = 100
            try await stage.live.run()
            let offsets: [CGFloat] = scrolls.map(\.contentOffset.y)
            try #require(offsets[0] > 100 && offsets[1] == 100, "vacuity: both are scrolled: \(offsets)")
            var furthest: CGFloat = try stage.page().line
            var rooms = 0

            @MainActor func check(_ step: String, sameGates: Bool = false) async throws {
                try await stage.live.run(for: .milliseconds(200))
                let now: [UIScrollView] = try stage.scrolls()
                #expect(Self.areTheSame(now, scrolls), "\(step): the same page and command")
                #expect(zip(now, offsets).allSatisfy { AnswerPlacesTests.same($0.contentOffset.y, $1) }, "\(step): at \(now.map(\.contentOffset.y)), not \(offsets)")
                let page: Page = try stage.page()
                furthest = max(furthest, page.line)
                #expect(abs(page.content - furthest - PromptPageTests.space) <= 1, "\(step): \(page), and the furthest line ended at \(furthest)")
                if page.room > 10 { rooms += 1 }
                let waits: [Date] = stage.waits.all
                #expect(Set(waits).count == waits.count && stage.cancelled.all.isEmpty, "\(step): \(waits.map { $0.timeIntervalSince(start) })")
                if sameGates { #expect(Self.areTheSame(stage.gates, gates), "\(step): the same gates") }
            }

            try await check("open", sameGates: true)
            stage.inbox.receive([stage.first, stage.second])
            #expect(try await stage.says("Note: 1 more prompt is waiting"))
            try await check("another prompt is read", sameGates: true)
            #expect(try await stage.says("Pending — expires in 9 min"))
            stage.date.set(start.addingTimeInterval(51))
            #expect(try await stage.says("Pending — expires in 8 min"))
            try await check("a minute has passed", sameGates: true)
            for phase in [ScenePhase.inactive, .active] {
                stage.shown.value.phase = phase
                try await check("\(phase)", sameGates: true)
            }

            let asked: Int = stage.answers.asked
            try await stage.allows()
            #expect(stage.answer(stage.first) == .confirming(.allow))
            try await check("the match is asked for")
            stage.answers.desk.matches(false)
            try await stage.comes(to: .notConfirmed)
            try await check("the match was not given")
            try await stage.allows()
            #expect(stage.answers.asked == asked + 2, "one match for each answer")
            try await check("another match is asked for")
            stage.answers.desk.matches(true)
            try await stage.comes(to: .sending(.allow))
            try await check("the answer is being saved")
            stage.answers.desk.saves(.failed)
            try await stage.comes(to: .unsent(.allow))
            try await check("the answer was not saved")
            #expect(stage.answers.asked == asked + 2 && stage.answers.written.count == 1)
            #expect(rooms > 0, "vacuity: a line that went and left its room")
            #expect(stage.waits.all.count == 2, "vacuity: a mark was passed")
        }
    }

    // MARK: An answer under way

    /// The first prompt's match is asked for as the sheet comes to stand for
    /// another prompt. Its answer goes on to its end, and the other prompt's
    /// page says nothing of it: pending, its own, asked for nothing.
    @Test func anAnswerUnderWayGoesOnAsAnotherPromptsPageOpens() async throws {
        try await Accessible.on {
            let stage = try Stage()
            defer { stage.close() }
            try await stage.opens()
            try await stage.allows()
            #expect(stage.answer(stage.first) == .confirming(.allow))
            stage.shown.value.id = stage.second.id
            let ends: [(RequestAnswer, () -> Void)] = [
                (.confirming(.allow), {}), (.sending(.allow), { stage.answers.desk.matches(true) }), (.sent(.allow), { stage.answers.desk.saves(.saved) }),
            ]
            for (answer, happens) in ends {
                happens()
                try await stage.comes(to: answer)
                try await stage.live.run()
                #expect(try await stage.offers(stage.second), "\(answer): both answers are on offer: \(stage.words)")
                #expect(stage.answer(stage.second) == RequestAnswer.none && stage.inbox.status(of: stage.second.id)?.isAnswerable == true, "\(answer)")
                #expect(Accessible.headings(stage.live.window).map(\.accessibilityLabel) == [PendingRequestScreen.title], "\(answer)")
                let own: [String] = stage.words.filter { $0.contains("Pending") || $0.contains("Confirming") || $0.contains("Sending") || $0.contains("Sent") }
                #expect(own.count == 1 && own[0].hasPrefix("Pending — expires in "), "\(answer): \(own)")
            }
            #expect(stage.answers.asked == 1 && stage.answers.written.map(\.promptID) == [stage.first.id])
        }
    }

    // MARK: The main screen's sheet

    /// The first prompt is open as the app enters the background, and another
    /// prompt's push is tapped while the system still closes its sheet. The
    /// other prompt's page has none of the first one's gates, whether the
    /// system went on with its sheet or made a new one; it stays as the app
    /// comes back, and Close closes it.
    @Test func aPushTappedAsTheSheetClosesOpensANewPage() async throws {
        try await Accessible.on {
            let root = try RootSheetTests.Root()
            defer { root.close() }
            #expect(try await root.shows(nil))
            try await root.tap(root.requests[0])
            #expect(try await root.shows("1"))
            let (gates, sheet) = (Self.gates(root.live.window), try #require(root.live.window.rootViewController?.presentedViewController))
            try #require(gates.count == 2)
            root.phase.value = .inactive
            #expect(try await root.shows("1"))
            try await root.entersTheBackground()
            let limit: ContinuousClock.Instant = .now + .seconds(10)
            while !sheet.isBeingDismissed, sheet.presentingViewController != nil, ContinuousClock.now < limit {
                await withCheckedContinuation { next in DispatchQueue.main.async { next.resume() } }
            }
            let isClosing: Bool = sheet.isBeingDismissed
            try await root.tap(root.requests[1])
            #expect(try await root.shows("2"), "in the background: \(root.standing)")
            let isKept: Bool = root.live.window.rootViewController?.presentedViewController === sheet
            print("The sheet was \(isClosing ? "closing" : "closed") as the push was tapped; the system \(isKept ? "went on with it" : "made a new one").")
            for phase in [ScenePhase.inactive, .active] {
                root.phase.value = phase
                #expect(try await root.shows("2"), "\(phase): \(root.standing)")
                #expect(Self.areNew(Self.gates(root.live.window), gates), "\(phase): its own gates")
            }
            try await root.press(PendingRequestScreen.closeTitle)
            #expect(try await root.shows(nil), "Close closes it")
        }
    }

    /// A sheet comes to stand for another prompt while it slides in: the window
    /// holds that prompt's two answers and no more, they take nothing on their
    /// way nor before the whole time since the sheet arrived, and then one: one
    /// match, for that prompt.
    @Test func aPageMadeWhileItsSheetSlidesInWaitsUntilItStands() async throws {
        try await Accessible.on {
            let stage = try Stage(slides: true)
            defer { stage.close() }
            let sheet = UIHostingController(rootView: stage.sheet)
            let root = try #require(stage.live.window.rootViewController)
            stage.live.window.layer.speed = 0.05
            root.present(sheet, animated: true)
            try #require(try await stage.offers(stage.first))
            stage.uptime.advance(100)
            stage.shown.value.id = stage.second.id
            try #require(try await stage.offers(stage.second))
            let titles: [String?] = Accessible.buttons(stage.live.window).map(\.accessibilityLabel)
            let places: Int = Accessible.places(stage.live.window).count
            try #require(sheet.isBeingPresented, "vacuity: it is on its way")
            #expect(titles.filter { $0 == Self.allow }.count == 1 && titles.filter { $0 == Self.deny }.count == 1 && places == 2, "\(titles), \(places) places")
            stage.uptime.advance(100)
            #expect(try await stage.refuses(), "on its way")
            try #require(sheet.isBeingPresented, "vacuity: it was on its way")
            // The time starts as it arrives, not as it was last seen on its way.
            stage.uptime.advance(100)
            for _ in 0..<3 where sheet.isBeingPresented { _ = try await Accessible.wait(stage.live) { !sheet.isBeingPresented } }
            try #require(!sheet.isBeingPresented)
            try await stage.live.run()
            #expect(try await stage.refuses(), "as the sheet arrives")
            stage.uptime.advance(TouchShield.time - TouchShieldTests.instant)
            #expect(try await stage.refuses(), "an instant before the whole time")
            #expect(stage.answers.asked == 0)
            stage.uptime.advance(TouchShieldTests.instant)
            #expect(try await stage.takes(), "the whole time")
            #expect(stage.answers.asked == 1 && stage.answer(stage.second) == .confirming(.allow) && stage.answer(stage.first) == RequestAnswer.none)
        }
    }

    // MARK: Where the identity stands

    typealias Source = CloudKitStructureTests.Source
    static let sheetFile: String = PendingRequestScreenTests.sheetFile
    static let rootFile: String = SettingsReachabilityTests.rootFile
    static let sheetHead = "struct PendingRequestSheet: View {"
    static let pageHead = "private struct PromptPage: View {"
    static let bodyHead = "var body: some View {"
    static let build = "PromptPage(inbox: inbox, id: id, clock: clock, touchClock: touchClock)"
    static let moment = "@State private var now: Date"

    /// The sheet's body is the page with the prompt's ID as its identity, the
    /// one identity of the app; the page is private to the file, built there
    /// alone, and holds the moment itself.
    static func identityFailures(_ app: [Source]) -> [String] {
        let code: String = ReplyStructureTests.text(sheetFile, in: app)
        func body(of head: String) -> String? { CloudKitStructureTests.body(after: head, in: code) }
        var failures: [String] = []
        let sheet: String? = body(of: sheetHead).flatMap { CloudKitStructureTests.body(after: bodyHead, in: $0) }
        if sheet.map(SettingsReachabilityTests.flat) != "\(build) .id(id)" { failures.append("the sheet is its prompt's page, with the prompt's ID as its identity") }
        if body(of: pageHead)?.contains(moment) != true { failures.append("the page holds its moment") }
        failures += ReplyStructureTests.sites(#"\.\s*id\s*\("#, ["Screen/PendingRequestSheet.swift": [".id(id)": 1]], app, rule: "the one identity of the app")
        failures += ReplyStructureTests.sites(#"@State\b"#, ["Screen/PendingRequestSheet.swift": [moment: 1]], app.filter { $0.path == sheetFile },
                                              rule: "the page's moment is the file's one state")
        failures += ReplyStructureTests.sites(#"\bPromptPage\b"#, ["Screen/PendingRequestSheet.swift": [pageHead: 1, build: 1]], app,
                                              rule: "the page is private, and the sheet's body alone builds it")
        return failures
    }

    @Test func theIdentityStandsOnThePageAlone() throws {
        let app: [Source] = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.identityFailures(app).isEmpty, "\(Self.identityFailures(app))")
        func change(_ path: String, _ edits: (String, String)...) -> [Source] {
            ReplyStructureTests.mutate(app, path) { text in edits.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) } }
        }
        let identity = "            .id(id)\n"
        let task = "        .task { await PendingRequestSheet.follow("
        ReplyStructureTests.checkCanaries([
            ("no identity", change(Self.sheetFile, (identity, ""))),
            ("another value", change(Self.sheetFile, (identity, "            .id(inbox.pendingRequests.count)\n"))),
            ("the identity inside the page's own body", change(Self.sheetFile, (identity, ""), (task, "        .id(id)\n\(task)"))),
            ("a second identity, in the main screen", change(Self.rootFile, ("PendingRequestSheet(inbox: inbox, id: id)", "PendingRequestSheet(inbox: inbox, id: id).id(id)"))),
            ("the moment held by the sheet", change(Self.sheetFile, ("    \(Self.moment)\n", ""), ("\(Self.sheetHead)\n", "\(Self.sheetHead)\n    \(Self.moment) = .now\n"))),
            ("a page that is not private", change(Self.sheetFile, (Self.pageHead, "struct PromptPage: View {"))),
            ("a second site that builds the page", change(Self.sheetFile, ("struct PromptTitle: View {", "struct Spare: View {\n    let inbox: RequestInbox\n    let id: PromptID\n"
                + "    var body: some View { PromptPage(inbox: inbox, id: id, clock: .system, touchClock: .system) }\n}\n\nstruct PromptTitle: View {"))),
        ], app, Self.identityFailures)
    }
}
