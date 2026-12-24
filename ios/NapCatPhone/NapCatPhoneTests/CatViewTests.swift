import Foundation
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The cat (#409): one turn of the menu bar's own order and then nothing
/// runs, still under Reduce Motion, on the top edge of the first block or on
/// his floor line with the message under it, never over him.
@MainActor @Suite struct CatViewTests {
    static let catFile = "\(CloudKitStructureTests.appDir)/Screen/CatView.swift"
    /// A theme that draws him in a color nothing else on the screen comes
    /// near, so the tests can tell his pixels from every other, however a
    /// simulator rounds them.
    static let marked: Theme = {
        var theme = ThemeID.fallback.theme
        theme.cat = Color(.sRGB, red: 1, green: 0, blue: 1)
        return theme
    }()
    static let ink: UInt32 = Palette.nightGroom.ink.light

    /// The rows that hold at least `least` pixels of him or of his floor.
    static func catRows(_ picture: Picture, atLeast least: Int) -> [Int] {
        picture.rows(holding: 0xFF00FF, atLeast: least, slack: 24)
    }

    // MARK: He grooms once, then sits

    /// From the sit back to the sit: the paw goes up by every second
    /// drawing, then all seventeen in their order. It is the menu bar's own
    /// loop, begun at the sit, at its own rate.
    @Test func theTurnIsTheMenuBarsLoopFromTheSitToTheSit() throws {
        #expect(CatView.turn.first == CatView.seated && CatView.turn.last == CatView.seated)
        let loop: [Int] = Array(0..<17) + [15, 13, 11, 9, 7, 5]
        #expect(CatView.turn == [16] + loop.suffix(6) + loop.prefix(17))
        #expect(zip(CatView.turn, CatView.turn.dropFirst()).allSatisfy { $0 != $1 })
        #expect(CatView.step == .seconds(1.0 / 3))
        let mac = try String(contentsOf: CloudKitStructureTests.repoRoot.appendingPathComponent("Sources/NapCat/AnimationEngine.swift"), encoding: .utf8)
        #expect(mac.contains("case .idle: return Array(0..<frameCount) + [15, 13, 11, 9, 7, 5]"), "the Mac's order changed: change the phone's")
        #expect(mac.contains("case .idle: return 17") && mac.contains("case .idle: return 3"), "the Mac's cat changed: change the phone's")
    }

    /// The turn is shown once, a pause after each drawing, and is over: the
    /// call returns with nothing left to wait for.
    @Test func groomingShowsTheTurnOnceAndReturns() async {
        var shown: [Int] = [], pauses = 0
        await CatView.groom(pause: { pauses += 1 }, show: { shown.append($0) })
        #expect(shown == CatView.turn)
        #expect(pauses == CatView.turn.count)
    }

    /// Stopped (he is off the screen, or a prompt came), it returns at once.
    @Test func aStoppedTurnShowsNothingMore() async {
        var shown: [Int] = []
        await CatView.groom(pause: { if shown.count == 5 { throw CancellationError() } }, show: { shown.append($0) })
        #expect(shown == Array(CatView.turn.prefix(5)))
    }

    /// Nothing in his file can run on: no timer, no display link, no
    /// repeating animation and no open loop; one wait, inside the turn.
    static func runningOnFailures(_ text: String) -> [String] {
        let code = CloudKitStructureTests.codeOnly(text)
        let words = #"\b(?:Timer|CADisplayLink|TimelineView|repeatForever|phaseAnimator|PhaseAnimator|keyframeAnimator|KeyframeAnimator|DispatchSource|asyncAfter|while|repeat)\b"#
        var failures: [String] = []
        if CloudKitStructureTests.hits(words, in: code) { failures.append("something can run on") }
        if CloudKitStructureTests.occurrences(of: "sleep(", in: code) != 1 { failures.append("one wait") }
        let shape = ".task(id: moves) { drawing = Self.seated guard moves else { return } "
            + "await Self.groom(pause: { try await Task.sleep(for: Self.step) }, show: { drawing = $0 }) groomed() }"
        if !SettingsReachabilityTests.flat(text).contains(shape) { failures.append("missing: \(shape)") }
        return failures
    }

    @Test func nothingRunsOnceHeSits() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let cat = try #require(app.first { $0.path == Self.catFile }).text
        #expect(Self.runningOnFailures(cat).isEmpty, "\(Self.runningOnFailures(cat))")
        let mutants = [
            cat.replacingOccurrences(of: "        for drawing in turn {", with: "        while true { for drawing in turn {"),
            cat.replacingOccurrences(of: "                groomed()\n", with: ""),
            cat.replacingOccurrences(of: "guard moves else { return }", with: ""),
            cat + "\nlet spare = Timer.publish(every: 1, on: .main, in: .common)\n",
        ]
        for mutant in mutants {
            #expect(mutant != cat, "a mutation did not apply")
            #expect(!Self.runningOnFailures(mutant).isEmpty)
        }
    }

    // MARK: Reduce Motion

    @Test func heMovesOnlyWhenAskedAndAllowed() {
        #expect(CatView.moves(grooms: true, reduceMotion: false))
        #expect(!CatView.moves(grooms: true, reduceMotion: true))
        #expect(!CatView.moves(grooms: false, reduceMotion: false))
        #expect(!CatView.moves(grooms: false, reduceMotion: true))
    }

    /// The live view, asked to groom: under Reduce Motion he is the sitting
    /// cat and stays it; without it he has moved.
    @Test func underReduceMotionHeOnlySits() async throws {
        let size = CGSize(width: 260, height: 260)
        func cat(grooms: Bool, still: Bool) -> some View {
            CatView(height: 212, grooms: grooms).environment(\._accessibilityReduceMotion, still)
        }
        let sitting = try LiveView(cat(grooms: false, still: false), size: size)
        defer { sitting.close() }
        let still = try LiveView(cat(grooms: true, still: true), size: size)
        defer { still.close() }
        let moving = try LiveView(cat(grooms: true, still: false), size: size)
        defer { moving.close() }
        let seated = try await sitting.picture()
        #expect(seated.rows(holding: Palette.nightGroom.cat.light, atLeast: 40).count > 80, "vacuity: he is drawn")
        #expect(try await still.picture().looksLike(seated))
        // Past the first drawings of the turn.
        #expect(try await still.picture(after: .milliseconds(1500)).looksLike(seated))
        #expect(try await !moving.picture().looksLike(seated))
        #expect(try await sitting.picture().looksLike(seated), "asked for nothing, he sits")
    }

    // MARK: Decoration

    /// VoiceOver never meets him, on the shelf or on the floor, and a touch
    /// goes through him; the empty screen reads as its message.
    static func decorationFailures(cat: String, empty: String) -> [String] {
        let code = SettingsReachabilityTests.flat(cat)
        var failures: [String] = []
        if !code.contains(".foregroundStyle(theme.cat) .accessibilityHidden(true) .allowsHitTesting(false)") { failures.append("the cat") }
        if !code.contains(".frame(height: theme.borderWidth) } .accessibilityHidden(true) }") { failures.append("the floor") }
        if !SettingsReachabilityTests.flat(empty).contains(".accessibilityElement(children: .ignore) .accessibilityLabel(hero.message)") {
            failures.append("the empty screen")
        }
        return failures
    }

    @Test func voiceOverNeverMeetsHim() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let cat = try #require(app.first { $0.path == Self.catFile }).text
        let empty = try #require(app.first { $0.path == "\(CloudKitStructureTests.appDir)/Screen/EmptyStateView.swift" }).text
        #expect(Self.decorationFailures(cat: cat, empty: empty).isEmpty, "\(Self.decorationFailures(cat: cat, empty: empty))")
        let mutants = [
            (cat.replacingOccurrences(of: "            .accessibilityHidden(true)\n", with: ""), empty),
            (cat.replacingOccurrences(of: "        }\n        .accessibilityHidden(true)\n", with: "        }\n"), empty),
            (cat, empty.replacingOccurrences(of: ".accessibilityElement(children: .ignore)", with: ".accessibilityElement(children: .contain)")),
        ]
        for (mutantCat, mutantEmpty) in mutants {
            #expect(mutantCat != cat || mutantEmpty != empty, "a mutation did not apply")
            #expect(Self.decorationFailures(cat: mutantCat, empty: mutantEmpty).count == 1)
        }
    }

    // MARK: On the floor, the message under him

    nonisolated static let texts: [DynamicTypeSize] = [.xSmall, .large, .xxxLarge, .accessibility1, .accessibility3, .accessibility5]

    /// At every width and text size, with every answer's message: all of him
    /// stands above his floor line, his paws on it, and the first letter is
    /// below.
    @Test(arguments: EmptyHero.allCases.filter { $0 != .checking }, texts)
    func theMessageIsNeverOverTheCat(_ hero: EmptyHero, _ size: DynamicTypeSize) throws {
        for width: CGFloat in [288, 343, 388] {
            let view = EmptyStateView(hero: hero).environment(\.theme, Self.marked).background(Self.marked.ground)
            let picture = try #require(TextProbe.picture(view, width: width, size: size))
            let cat: [Int] = Self.catRows(picture, atLeast: 2)
            let floor: Int = try #require(Self.catRows(picture, atLeast: Int(min(width, Self.marked.floorWidth)) - 4).last)
            let first: Int = try #require(picture.rows(holding: Self.ink).first)
            #expect(cat.last == floor, "\(hero) \(width): nothing of him below the floor")
            #expect(first > floor + 8, "\(hero) \(width): the message starts at \(first), the floor is at \(floor)")
            // He is whole: as tall as he is drawn, and right on the line.
            #expect((205...211).contains(floor - cat[0]), "\(hero) \(width): he is \(floor - cat[0]) tall")
            #expect(cat.suffix(6) == Array((floor - 5)...floor)[...], "\(hero) \(width): his paws are off the line")
        }
    }

    /// While the app is still checking there is no cat that the answer would
    /// take away or move: the sentence stands alone, its first line where the
    /// good outcome's will be, in as much room, at every width and text size.
    /// What is seen is measured on the screen's ground.
    @Test(arguments: DynamicTypeSize.allCases)
    func whileCheckingTheSentenceStandsAloneInTheAnswersPlace(_ size: DynamicTypeSize) throws {
        func place(_ hero: EmptyHero, _ width: CGFloat) throws -> CGRect {
            let count: Int = hero.opening.utf16.count
            return try #require(TextProbe.read(EmptyStateView(hero: hero), width: width, size: size)
                .first { $0.lines.flatMap { $0 }.max() == count - 1 }).frame
        }
        for width: CGFloat in [288, 343, 388] {
            let checking = try #require(TextProbe.picture(EmptyStateView(hero: .checking), width: width, size: size))
            let answered = try #require(TextProbe.picture(EmptyStateView(hero: .noAlerts), width: width, size: size))
            #expect(checking.height == answered.height, "\(width): \(checking.height) and \(answered.height)")
            let (now, then): (CGRect, CGRect) = (try place(.checking, width), try place(.noAlerts, width))
            #expect(abs(now.minY - then.minY) <= 1, "\(width): the sentence starts at \(now.minY), the answer's at \(then.minY)")
            // Nothing is drawn but the sentence; the answer has him on top.
            let seen: [Int] = checking.rows(seenOn: Palette.nightGroom.ground.light)
            let (first, last): (Int, Int) = (try #require(seen.first), try #require(seen.last))
            #expect(CGFloat(first) >= now.minY - 1 && CGFloat(last) <= now.maxY + 1, "\(width): something else is drawn")
            #expect(try #require(answered.rows(seenOn: Palette.nightGroom.ground.light).first) < 10)
        }
    }

    /// The whole screen, as a launch goes: while checking it has no cat at
    /// all, whatever waits on it, and an empty answer finds the sentence's
    /// place and the page's length as they were.
    @Test(arguments: [DynamicTypeSize.large, .accessibility5])
    func nothingJumpsWhenTheAnswerComes(_ text: DynamicTypeSize) async throws {
        let size = CGSize(width: 390, height: 844)
        func shown(_ screen: ReceiverScreen) async throws -> (cat: Int, first: Int, length: CGFloat) {
            let live = try LiveView(screen.environment(\.theme, Self.marked), size: size, text: text)
            defer { live.close() }
            let picture = try await live.picture()
            let list = try #require(live.scrollView)
            let below = Int(try #require(live.listTop) + Self.marked.largeCatHeight) * Int(live.scale)
            return (Self.catRows(picture, atLeast: 4).count,
                    try #require(picture.rows(holding: Self.ink, atLeast: 4, in: below..<picture.height).first), list.contentSize.height)
        }
        let checking = try await shown(ReceiverScreenTests.screen(.checking, .pending, listed: false))
        let connected = try await shown(ReceiverScreenTests.screen(.connected, .pending, listed: false))
        let answered = try await shown(ReceiverScreenTests.screen(.connected, listed: false))
        #expect(checking.cat == 0 && connected.cat == 0 && answered.cat > 40)
        // The first letters differ, so their tops do, by a few points.
        #expect(abs(checking.first - answered.first) <= 18 && abs(connected.first - answered.first) <= 18)
        #expect(abs(checking.length - answered.length) <= 1 && abs(connected.length - answered.length) <= 1)
        let waiting = try await shown(ReceiverScreenTests.screen(.checking, .pending, listed: false, waiting: true, replies: 2))
        #expect(waiting.cat == 0, "nor on a card, to be swapped for the large one")
    }

    /// No word of a message is broken, on any width, at any text size.
    @Test(arguments: EmptyHero.allCases, DynamicTypeSize.allCases)
    func theMessagesWordsAreWhole(_ hero: EmptyHero, _ size: DynamicTypeSize) throws {
        for width: CGFloat in [288, 343, 388] {
            let texts = TextProbe.read(EmptyStateView(hero: hero), width: width, size: size)
            for sentence in [hero.opening, hero.rest].compactMap({ $0 }) {
                let count: Int = sentence.utf16.count
                let drawn = texts.filter { $0.lines.flatMap { $0 }.max().map { $0 + 1 } == count }
                #expect(drawn.count == 1, "\(hero) \(width): '\(sentence)'")
                #expect(drawn.allSatisfy { $0.broken(in: sentence).isEmpty }, "\(hero) \(width): \(drawn.map { $0.broken(in: sentence) })")
                #expect(drawn.allSatisfy { $0.frame.minX >= -1 && $0.frame.maxX <= width + 1 }, "\(hero) \(width)")
            }
        }
    }

    /// Replies with none open: the same cat on the same floor, sitting, over
    /// the present sentence, which is still a caption of its own.
    @Test func theRepliesWithNoneOpenShowTheCatAndTheSentence() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let screen = SettingsReachabilityTests.flat(try #require(app.first { $0.path == ReplyStructureTests.screenFile }).text)
        #expect(screen.contains("if cards.isEmpty { VStack(spacing: theme.innerGap * 3) { CatOnTheFloor() CaptionLine(line: Self.emptyLine) } "
            + ".frame(maxWidth: .infinity) .modifier(HeroBox()) } ForEach(cards)"))
        #expect(ReplyScreen.emptyLine == PhoneLine(text: "No reply is open.", severity: .nominal))
    }

    // MARK: On the first block

    /// Every way the list can begin, drawn: one cat, about 58 points tall,
    /// under the header, his paws on the top edge of the first card.
    @Test(arguments: [DynamicTypeSize.large, .accessibility5])
    func heSitsOnTheFirstCardsEdge(_ text: DynamicTypeSize) async throws {
        let size = CGSize(width: 390, height: text == .large ? 800 : 1600)
        let twoDays: [PhoneAlert] = [60, 3 * 86_400].map { AlertDayTests.alert(Date.now.addingTimeInterval(-$0)) }
        let screens: [(String, ReceiverScreen)] = [
            ("alerts", ReceiverScreenTests.screen(.iCloudUnavailable, .failed)),
            ("two days", ReceiverScreen(alerts: twoDays, connection: .iCloudUnavailable, fetch: .failed)),
            ("waiting", ReceiverScreenTests.screen(.connected, waiting: true, replies: 2)),
            ("replies", ReceiverScreenTests.screen(.connected, .failed, replies: 2)),
            ("permission", ReceiverScreenTests.screen(.notificationsOff, waiting: true)),
            ("no push", ReceiverScreenTests.screen(.pushNotSetUp)),
            ("no push, waiting", ReceiverScreenTests.screen(.pushNotSetUp, waiting: true)),
        ]
        for (name, screen) in screens {
            let live = try LiveView(screen.environment(\.theme, Self.marked), size: size, text: text)
            defer { live.close() }
            let picture = try await live.picture()
            let header = Int(try #require(live.listTop) * live.scale)
            let across = Int((size.width - 2 * Self.marked.margin - 4) * live.scale)
            let edge: Int = try #require(picture.rows(holding: Self.ink, atLeast: across, in: header..<picture.height).first)
            let cat: [Int] = Self.catRows(picture, atLeast: 4)
            let (head, paws): (Int, Int) = (try #require(cat.first), try #require(cat.last))
            #expect(head >= header, "\(name): he is under the header")
            #expect((edge - 3)..<edge ~= paws, "\(name): his paws are at \(paws), the card's edge at \(edge)")
            let tall: CGFloat = CGFloat(edge - head) / live.scale
            #expect((55...58).contains(tall), "\(name): he is \(tall) tall")
        }
    }

    /// An empty list has one cat, the large one, also under a card.
    @Test func anEmptyListHasOneCat() async throws {
        let screen = ReceiverScreenTests.screen(.notificationsOff, listed: false)
        let live = try LiveView(screen.environment(\.theme, Self.marked), size: CGSize(width: 390, height: 844))
        defer { live.close() }
        let picture = try await live.picture()
        let cat: [Int] = Self.catRows(picture, atLeast: 4)
        let tall: CGFloat = CGFloat(try #require(cat.last) - cat[0]) / live.scale
        #expect((205...211).contains(tall), "\(tall)")
    }
}
