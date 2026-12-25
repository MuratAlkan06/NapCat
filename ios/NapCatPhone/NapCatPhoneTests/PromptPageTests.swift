import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// A prompt's page on the sheet as the main screen presents it (#422): it
/// ends under its last line, for every command at every text size; a line that
/// goes leaves its room, so a page scrolled to its end stays where it is; and
/// each answer stands in one place in every frame that has it.
@MainActor @Suite(.serialized) struct PromptPageTests {
    typealias Stage = PromptTitleTests.Stage

    nonisolated static let phones: [CGSize] = PromptTitleTests.phones
    /// The space under a page's last line.
    static let space: CGFloat = SheetLookTests.theme.rowGap

    // MARK: The commands

    /// Whether the phone reads `command` from the copy it comes in.
    static func isRead(_ command: String) -> Bool {
        ApprovalDecodedCommand.decode(toolName: "Bash", inputPreview: Stage.preview(command), projectLabel: "napcat")?.command == command
    }

    /// The longest command a prompt can carry, of words.
    static let longest: String = {
        let words = "make build and test --verbose && "
        return String(String(repeating: words, count: ApprovalGate.maxCommandBytes / words.count + 1).prefix(ApprovalGate.maxCommandBytes))
    }()

    static func lines(_ line: String, _ count: Int) -> String { Array(repeating: line, count: count).joined(separator: "\n") }

    /// The tallest drawing a prompt can carry: one character a line, as many
    /// lines as the phone still reads.
    static let tallest: String = {
        var (read, not) = (1, ApprovalGate.maxCommandBytes)
        while not - read > 1 {
            let count: Int = (read + not) / 2
            if isRead(lines("a", count)) { read = count } else { not = count }
        }
        return lines("a", read)
    }()

    @Test func theCommandsAreTheLongestThatAreRead() {
        #expect(Self.longest.utf8.count == ApprovalGate.maxCommandBytes && Self.isRead(Self.longest) && !Self.isRead(Self.longest + "a"))
        #expect(Self.isRead(Self.tallest) && !Self.isRead(Self.tallest + "\na"))
    }

    // MARK: The page

    /// A page as it is laid out: how tall its content is, and where its last
    /// line ends in it.
    @MainActor struct Page {
        let content: CGFloat, line: CGFloat
        /// The room under the last line that is not the page's own space.
        var room: CGFloat { content - line - PromptPageTests.space }
        /// VoiceOver's frames are widened to whole points.
        var endsUnderItsLastLine: Bool { abs(room) <= 1 }
    }

    /// The scroll views in `view`: a page's first, then its command's box.
    static func scrolls(_ view: UIView) -> [UIScrollView] {
        ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrolls)
    }

    static func page(_ view: UIView) throws -> Page {
        let page: UIScrollView = try #require(scrolls(view).first)
        let lowest: CGFloat = try #require(Accessible.lowest(in: view))
        return Page(content: page.contentSize.height, line: page.convert(CGPoint(x: 0, y: lowest), from: nil).y)
    }

    /// The command's box on a page: how tall the command is drawn, and the box.
    typealias Box = (drawn: CGFloat, box: CGFloat)

    static func box(_ view: UIView) throws -> Box {
        let box: UIScrollView = try #require(scrolls(view).dropFirst().first)
        return (box.contentSize.height, box.bounds.height)
    }

    /// `page` scrolled to its end; says whether there was something to scroll.
    static func scrollToTheEnd(_ page: UIScrollView) -> Bool {
        let end: CGFloat = page.contentSize.height - page.bounds.height + page.adjustedContentInset.bottom
        guard end > -page.adjustedContentInset.top else { return false }
        page.contentOffset.y = end
        return true
    }

    /// A prompt's sheet, opened by the main screen, with both answers on offer.
    static func opened(_ phone: CGSize, _ size: DynamicTypeSize, _ command: String) async throws -> (Stage, UIView) {
        let stage = try Stage(phone, size, command: command, onTheMainScreen: true)
        stage.tap()
        let isUp: Bool = try await Accessible.wait(stage.live) { stage.sheet != nil && Accessible.frames(stage.live.window).count == 2 }
        try #require(isUp)
        try await stage.live.run()
        return (stage, try #require(stage.sheet?.view))
    }

    /// As it has opened, its page ends under its last line; gives the
    /// command's box.
    static func opens(_ phone: CGSize, _ size: DynamicTypeSize, _ command: String, _ name: String) async throws -> Box {
        let (stage, sheet) = try await opened(phone, size, command)
        defer { stage.close() }
        let page: Page = try page(sheet)
        #expect(page.endsUnderItsLastLine, "\(phone.width) \(size), \(name): the content is \(page.content) and its last line ends at \(page.line)")
        return try box(sheet)
    }

    /// At every text size, on both iPhones, with the longest command; and at
    /// the default and the largest one with a command of one line, with one
    /// just long enough to scroll in its box, and with the tallest.
    @Test(arguments: phones) func aPageEndsUnderItsLastLine(_ phone: CGSize) async throws {
        try await Accessible.on {
            #expect(DynamicTypeSize.allCases.count == 12)
            for size in DynamicTypeSize.allCases {
                let long: Box = try await Self.opens(phone, size, Self.longest, "the longest")
                #expect(long.drawn > long.box)
                guard size == .large || size == .accessibility5 else { continue }
                let one: Box = try await Self.opens(phone, size, "ls", "one line")
                #expect(AnswerPlacesTests.same(one.drawn, one.box) && one.drawn < long.box)
                let count = Int(long.box / one.drawn) + 1
                let more: Box = try await Self.opens(phone, size, Self.lines("ls", count), "\(count) lines")
                #expect(more.drawn > more.box && more.drawn < more.box + 2 * one.drawn, "just long enough to scroll: \(more), a line is \(one.drawn)")
                let tall: Box = try await Self.opens(phone, size, Self.tallest, "the tallest")
                #expect(tall.drawn > tall.box)
            }
        }
    }

    /// One sheet through every note, both states under way and an answer
    /// offered again: after each the page ends where the furthest of the lines
    /// shown so far did, and one scrolled to its end stays where it is. Once
    /// the request is over the page ends under its last line again.
    @Test(arguments: PromptTitleTests.layouts) func aLineThatGoesLeavesItsRoom(_ phone: CGSize, _ size: DynamicTypeSize) async throws {
        try await Accessible.on {
            let (stage, sheet) = try await Self.opened(phone, size, Self.longest)
            defer { stage.close() }
            let scroll: UIScrollView = try #require(Self.scrolls(sheet).first)
            var furthest: CGFloat = try Self.page(sheet).line
            var (rooms, ends) = (0, 0)
            for step in PromptTitleTests.walk {
                if Self.scrollToTheEnd(scroll) { ends += 1 }
                let offset: CGFloat = scroll.contentOffset.y
                try await stage.take(step)
                try await stage.live.run()
                let name = "\(phone.width) \(size), \(step)"
                #expect(AnswerPlacesTests.same(scroll.contentOffset.y, offset), "\(name): at \(scroll.contentOffset.y), not \(offset)")
                let page: Page = try Self.page(sheet)
                furthest = max(furthest, page.line)
                #expect(abs(page.content - furthest - Self.space) <= 1, "\(name): the content is \(page.content), and the furthest line ended at \(furthest)")
                if page.room > 10 { rooms += 1 }
            }
            #expect(rooms > 0, "vacuity: a line that went")
            #expect(size == .large || ends == PromptTitleTests.walk.count, "vacuity: there is something to scroll")
            for step in [Stage.Step.answered, .matched, .saved] { try await stage.take(step) }
            try await stage.live.run()
            let over: Page = try Self.page(sheet)
            #expect(stage.status == .sent(.allow) && over.endsUnderItsLastLine, "Sent: \(over)")
        }
    }

    // MARK: The screen alone

    @MainActor struct Shown {
        var size: DynamicTypeSize = .large
        var status: RequestStatus = .pending(until: AnswerPlacesTests.until, note: nil)
        var biometry: BiometricAvailability = .available(.faceID)
        var key: PhoneKeyring.Health = .paired
    }

    static func hosted(_ shown: Shown, _ size: CGSize) async throws -> (LiveView, OutcomeFeelTests.Model<Shown>) {
        let model = OutcomeFeelTests.Model(shown)
        let live = try LiveView(OutcomeFeelTests.Host(model: model) { shown in
            SheetLookTests.request(shown.status, shown.biometry, shown.key).environment(\.dynamicTypeSize, shown.size)
        }, size: size)
        try await live.run(for: .milliseconds(200))
        return (live, model)
    }

    /// `shown`, once both answers have come on offer; gives the page, and how
    /// much taller the answers with the space under each make it.
    static func offered(_ shown: Shown, on live: LiveView, _ model: OutcomeFeelTests.Model<Shown>) async throws -> (page: Page, answers: CGFloat) {
        model.value = shown
        let isUp: Bool = try await Accessible.wait(live) { Accessible.frames(live.window).count == 2 }
        try #require(isUp)
        try await live.run()
        return (try page(live.view), Accessible.frames(live.window).values.map { $0.height + space }.reduce(0, +))
    }

    /// From the largest text size to the default one, with a note standing.
    @Test(arguments: phones) func aPageEndsUnderItsLastLineAtAnotherTextSize(_ phone: CGSize) async throws {
        try await Accessible.on {
            let noted = RequestStatus.pending(until: AnswerPlacesTests.until, note: .notConfirmed)
            let (live, model) = try await Self.hosted(Shown(size: .accessibility5, status: noted), phone)
            defer { live.close() }
            let large: Page = try Self.page(live.view)
            let page: Page = try await Self.offered(Shown(status: noted), on: live, model).page
            #expect(large.endsUnderItsLastLine && page.endsUnderItsLastLine && page.content < large.content - 100, "\(large), then \(page)")
        }
    }

    /// The answers' places kept only after the first layout, whose lines were
    /// taller.
    @Test(arguments: PromptTitleTests.layouts) func aPageEndsUnderItsLastLineOnceItsPlacesAreKept(_ phone: CGSize, _ size: DynamicTypeSize) async throws {
        try await Accessible.on {
            let (live, model) = try await Self.hosted(Shown(size: size, biometry: .unavailable(.faceID)), phone)
            defer { live.close() }
            let without: Page = try Self.page(live.view)
            #expect(without.endsUnderItsLastLine && Accessible.places(live.window).isEmpty, "\(without)")
            let (page, answers) = try await Self.offered(Shown(size: size), on: live, model)
            #expect(page.endsUnderItsLastLine, "\(page)")
            #expect(without.content > page.content - answers + 10, "vacuity: taller lines before: \(without), then \(page), \(answers) of it the answers")
        }
    }

    /// The answers' places kept only after the first layout, whose lines were
    /// as tall: the page scrolled to its end stays where it is as an answer
    /// goes under way.
    @Test(arguments: [DynamicTypeSize.large, .accessibility5]) func aPageStaysOnceItsPlacesAreKept(_ size: DynamicTypeSize) async throws {
        try await Accessible.on {
            var alike = 0
            for phone in Self.phones {
                for note in [RequestNote.notConfirmed, .unsigned, .unsent] {
                    let name = "\(phone.width) \(size), \(note)"
                    var shown = Shown(size: size, key: .unpaired(.unreadable))
                    // Low enough that the page scrolls.
                    let (live, model) = try await Self.hosted(shown, CGSize(width: phone.width, height: 300))
                    defer { live.close() }
                    let without: Page = try Self.page(live.view)
                    #expect(without.endsUnderItsLastLine && Accessible.places(live.window).isEmpty, "\(name): \(without)")
                    (shown.key, shown.status) = (.paired, .pending(until: AnswerPlacesTests.until, note: note))
                    let (page, answers) = try await Self.offered(shown, on: live, model)
                    #expect(page.endsUnderItsLastLine, "\(name): \(page)")
                    guard AnswerPlacesTests.same(page.content - without.content, answers) else { continue }
                    alike += 1
                    let scroll: UIScrollView = try #require(Self.scrolls(live.view).first)
                    try #require(Self.scrollToTheEnd(scroll), "vacuity: there is something to scroll")
                    let offset: CGFloat = scroll.contentOffset.y
                    shown.status = .confirming(.allow)
                    model.value = shown
                    try await live.run(for: .milliseconds(120))
                    #expect(AnswerPlacesTests.same(scroll.contentOffset.y, offset), "\(name): at \(scroll.contentOffset.y), not \(offset)")
                    #expect(try Self.page(live.view).line < page.line - 10, "\(name), vacuity: a line that went")
                }
            }
            #expect(alike > 0, "vacuity: a layout whose lines are as tall after as before")
        }
    }

    // MARK: Each frame

    /// A frame handed to the display: where each answer stands in it, from the
    /// top, and whether the sheet has come to stand.
    struct Frame: Equatable {
        let answers: [CGRect]
        let sheetStands: Bool
    }

    /// Reads a stage each time a frame is handed to the display: as soon as a
    /// layout has been committed, and at each display refresh.
    @MainActor final class Frames: NSObject {
        private let stage: Stage
        private var observer: CFRunLoopObserver?
        private var link: CADisplayLink?
        /// Each that differs from the one before it.
        private(set) var seen: [Frame] = []

        init(of stage: Stage) {
            self.stage = stage
            super.init()
            // The system commits a layout as the run loop comes to wait, in an
            // observer of order 2,000,000; this one is the next.
            let moments: CFRunLoopActivity = [.beforeWaiting, .exit]
            observer = CFRunLoopObserverCreateWithHandler(nil, moments.rawValue, true, 2_000_001) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.read() }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            link = CADisplayLink(target: self, selector: #selector(refresh))
            link?.add(to: .main, forMode: .common)
        }

        func stop() {
            link?.invalidate()
            if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        }

        @objc private func refresh() { read() }

        private func read() {
            let answers: [CGRect] = Accessible.places(stage.live.window).map { $0.convert($0.bounds, to: nil) }.sorted { $0.minY < $1.minY }
            let frame = Frame(answers: answers, sheetStands: stage.sheet.map { !$0.isBeingPresented } ?? false)
            if frame != seen.last { seen.append(frame) }
        }
    }

    /// A prompt's sheet, from before the main screen has it up: in every frame
    /// from the first that has an answer until the sheet has come to stand,
    /// each answer stands where it stands once the sheet has settled. Gives the
    /// command's box.
    static func comesUp(_ phone: CGSize, _ size: DynamicTypeSize, _ command: String, _ name: String) async throws -> Box {
        let stage = try Stage(phone, size, command: command, onTheMainScreen: true)
        defer { stage.close() }
        let frames = Frames(of: stage)
        defer { frames.stop() }
        // From here on the screen runs by itself, however long it takes.
        @MainActor func wait(until done: () -> Bool) async throws {
            for _ in 0..<2_000 where !done() { try await Task.sleep(for: .milliseconds(5)) }
        }
        try await wait { !frames.seen.isEmpty }
        stage.tap()
        try await wait { frames.seen.last.map { $0.sheetStands && $0.answers.count == 2 } ?? false }
        try await stage.live.run()
        let settled: [String: CGRect] = Accessible.frames(stage.live.window)
        let places: [CGRect] = [try #require(settled[AnswerPlacesTests.allowTitle]), try #require(settled[AnswerPlacesTests.denyTitle])]
        let layout = "\(phone.width) \(size), \(name)"
        let first: Int = try #require(frames.seen.firstIndex { !$0.answers.isEmpty }, "\(layout)")
        #expect(first > 0, "\(layout), vacuity: a frame with no answer before the first that has one")
        #expect(!frames.seen[first].sheetStands && frames.seen.last?.sheetStands == true, "\(layout), vacuity: the first comes before the sheet has come to stand")
        for frame in frames.seen[first...] {
            let stands: Bool = frame.answers.count == 2 && zip(frame.answers, places).allSatisfy { AnswerPlacesTests.same($0, $1) }
            #expect(stands, "\(layout): \(frame), not \(places)")
        }
        return try box(try #require(stage.sheet?.view))
    }

    /// With a command of one line, with the tallest that does not scroll in its
    /// box, and with the longest.
    @Test(arguments: PromptTitleTests.layouts) func eachAnswerStandsInOnePlaceInEveryFrame(_ phone: CGSize, _ size: DynamicTypeSize) async throws {
        try await Accessible.on {
            let one: Box = try await Self.comesUp(phone, size, "ls", "one line")
            let long: Box = try await Self.comesUp(phone, size, Self.longest, "the longest")
            #expect(AnswerPlacesTests.same(one.drawn, one.box) && long.drawn > long.box)
            // As many lines as the settled box holds.
            let count = Int(long.box / one.drawn)
            let tall: Box = try await Self.comesUp(phone, size, Self.lines("ls", count), "\(count) lines")
            #expect(count > 1 && AnswerPlacesTests.same(tall.drawn, tall.box) && tall.drawn + one.drawn > long.box, "\(tall), a line is \(one.drawn), and the box at most \(long.box)")
        }
    }
}
