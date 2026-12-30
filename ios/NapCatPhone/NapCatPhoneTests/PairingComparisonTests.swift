import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The comparison of the codes, on the pairing sheet itself (#442): the time
/// left stands under the two buttons and never hurries; neither button moves
/// for as long as they are on offer; Codes Match takes a touch only through
/// the gate, and Codes Don't Match at once; and Done, once this iPhone has kept
/// its key, leaves it kept. Software keys, a scripted gate and a recording
/// writer only.
@MainActor @Suite(.serialized) struct PairingComparisonTests {
    static let theme: Theme = SheetLookTests.theme
    static let hint: String = PairingScreen.compareHint

    // MARK: The words

    /// Whole minutes, rounded down, then "under a minute" to the end; plain
    /// throughout, so VoiceOver hears no warning; and the line over the buttons
    /// says the same the whole time.
    @Test func theTimeLeftIsPlainToTheEnd() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let rows: [(left: TimeInterval, says: String)] = [
            (300, "5 min"), (299, "4 min"), (120, "2 min"), (119, "1 min"), (60, "1 min"), (59.9, "under a minute"), (1, "under a minute"),
            (0, "under a minute"), (-5, "under a minute")]
        for (left, says) in rows {
            let line: PhoneLine = PairingScreen.timeLeft(until: now.addingTimeInterval(left), now: now)
            #expect(line == PhoneLine(text: "Time left — \(says)", severity: .nominal), "\(left)")
            #expect(line.spoken == line.text, "\(left): no warning")
            let state: PhoneLine = PairingScreenTests.line(.waiting(PairingScreenTests.fingerprint, until: now.addingTimeInterval(left)))
            #expect(state == PhoneLine(text: "Waiting — confirm the code on your Mac", severity: .nominal), "\(left)")
        }
    }

    // MARK: On the sheet

    /// The pairing sheet on an iPhone, its ceremony over software keys; the
    /// date, the touches' clock and the scene phase are the test's.
    @MainActor final class Stage {
        let world = PairingCeremonyTests.World()
        let uptime = TestUptime()
        let phase = OutcomeFeelTests.Model(ScenePhase.active)
        private(set) var live: LiveView!

        var ceremony: PairingCeremony { world.ceremony }
        var window: UIWindow { live.window }

        struct Presenter: View {
            @State private var isUp = true
            let sheet: PairingSheet
            var body: some View { Color.white.sheet(isPresented: $isUp) { sheet } }
        }

        /// The sheet alone, `size` large; or, `isPresented`, over a screen that
        /// it can close.
        init(_ size: CGSize = CGSize(width: 375, height: 667), _ text: DynamicTypeSize = .large, isPresented: Bool = false) throws {
            let date: TestClock = world.clock
            // A wait that ends as the test's date comes to its moment.
            let clock = SheetClock(now: { date.now }) { moment in
                while date.now < moment { try await Task.sleep(for: .milliseconds(5)) }
            }
            let sheet = PairingSheet(ceremony: world.ceremony, camera: FixtureCamera(answer: .ready), clock: clock, touchClock: uptime.clock)
            live = try LiveView(OutcomeFeelTests.Host(model: phase) { phase in
                Group {
                    if isPresented { Presenter(sheet: sheet) } else { sheet }
                }
                .environment(\.scenePhase, phase)
            }, size: size, text: text)
        }

        func close() { live.close() }

        /// The code is scanned and the response saved: the codes are compared.
        func compares() async throws {
            await ceremony.scanned(PairingCeremonyTests.code)
            guard case .waiting = ceremony.phase else { throw Missing() }
            let isUp: Bool = try await Accessible.wait(live) { Accessible.buttons(self.window, PairingScreen.matchTitle).count == 1 }
            try #require(isUp, "\(Accessible.words(window))")
            try await Accessible.settle(live)
        }

        struct Missing: Error {}

        func button(_ words: String) throws -> NSObject {
            try #require(Accessible.buttons(window, words).first { $0.accessibilityLabel == words }, "\(words): \(Accessible.words(window))")
        }

        func activate(_ words: String) throws { _ = try button(words).accessibilityActivate() }

        /// Comes to say `words`.
        func says(_ words: String) async throws -> Bool {
            try await Accessible.wait(live) { Accessible.words(self.window).contains(words) }
        }

        /// Where both buttons are, as VoiceOver has them.
        func frames() throws -> [CGRect] {
            [try button(PairingScreen.matchTitle).accessibilityFrame, try button(PairingScreen.mismatchTitle).accessibilityFrame]
        }
    }

    static func stage(_ size: CGSize = CGSize(width: 375, height: 667), _ text: DynamicTypeSize = .large, isPresented: Bool = false,
                      _ work: (Stage) async throws -> Void) async throws {
        try await Accessible.on {
            let stage = try Stage(size, text, isPresented: isPresented)
            defer { stage.close() }
            try await work(stage)
        }
    }

    /// The time left as the sheet says it at each minute of the window, from
    /// the ceremony's own deadline.
    static let minutes: [(left: TimeInterval, says: String)] = [
        (299, "4 min"), (239, "3 min"), (179, "2 min"), (119, "1 min"), (59, "under a minute"), (1, "under a minute")]

    /// From the code's first moment to its last neither button moves, on both
    /// iPhones and at the default and the largest text size; the time left is
    /// under both, at each minute; and at the end the ceremony ends itself.
    @Test(arguments: AnswerPlacesTests.phones, [DynamicTypeSize.large, .accessibility5])
    func neitherButtonMovesForTheWholePhase(_ width: CGFloat, _ text: DynamicTypeSize) async throws {
        try await Self.stage(CGSize(width: width, height: 3200), text) { stage in
            try await stage.compares()
            let deadline: Date = try #require(stage.ceremony.deadline)
            let first: [CGRect] = try stage.frames()
            #expect(first[0].maxY < first[1].minY && first[0].width == first[1].width, "Codes Match over Codes Don't Match: \(first)")
            for (left, says) in Self.minutes {
                stage.world.clock.set(deadline.addingTimeInterval(-left))
                let line: String = "Time left — \(says)"
                #expect(try await stage.says(line), "\(left): \(Accessible.words(stage.window))")
                let frames: [CGRect] = try stage.frames()
                #expect(frames == first, "\(left): \(frames), not \(first)")
                let place: CGRect = try #require(Accessible.frame(of: line, in: stage.window))
                #expect(place.minY >= first[1].maxY, "\(left): under both buttons, \(place)")
                #expect(Accessible.words(stage.window).filter { $0.hasPrefix("Time left") || $0.contains("Warning") } == [line], "\(left)")
            }
            stage.world.clock.set(deadline.addingTimeInterval(1))
            #expect(try await Accessible.wait(stage.live) { stage.ceremony.phase == .expired })
            #expect(stage.world.keys.committed() == nil && stage.world.keys.provisional() == nil)
        }
    }

    // MARK: The gate

    /// Codes Match is refused until it has stood for the shield time, and is
    /// taken from then on, also as a new minute is drawn; a touch that began
    /// beside it never pairs.
    @Test func codesMatchStandsBehindTheGate() async throws {
        try await Self.stage { stage in
            try await stage.compares()
            let waiting: PairingCeremony.Phase = stage.ceremony.phase
            try stage.activate(PairingScreen.matchTitle)
            #expect(stage.ceremony.phase == waiting, "at once")
            stage.uptime.advance(TouchShield.time - TouchShieldTests.instant)
            try stage.activate(PairingScreen.matchTitle)
            #expect(stage.ceremony.phase == waiting, "an instant too early")
            stage.uptime.advance(1_000)
            let frame: CGRect = try #require(Accessible.frames(stage.window)[PairingScreen.matchTitle])
            for outside in frame.atEdges(-1) {
                try Accessible.touch(try stage.button(PairingScreen.matchTitle), in: stage.window, began: stage.uptime.now, at: outside)
                #expect(stage.ceremony.phase == waiting && stage.world.keys.committed() == nil, "\(outside), beside \(frame)")
            }
            stage.world.clock.advance(61)
            #expect(try await stage.says("Time left — 3 min"))
            stage.uptime.advance(TouchShield.time)
            try stage.activate(PairingScreen.matchTitle)
            guard case .paired = stage.ceremony.phase else {
                Issue.record("not taken: \(stage.ceremony.phase)")
                return
            }
            #expect(stage.world.keys.keyring.health() == .paired)
        }
    }

    /// A new minute is no change of what Codes Match is for, or of where it
    /// stands: its time does not start anew.
    @Test func aNewMinuteStartsNothing() async throws {
        try await Self.stage { stage in
            try await stage.compares()
            stage.uptime.advance(TouchShield.time)
            stage.world.clock.advance(61)
            #expect(try await stage.says("Time left — 3 min"))
            try stage.activate(PairingScreen.matchTitle)
            #expect(stage.ceremony.phase.isFinal && stage.world.keys.keyring.health() == .paired)
        }
    }

    /// The code changes under a Codes Match that has stood long, which stays
    /// where it was: its time starts anew, so a touch then is refused until the
    /// whole of it has run. A deadline that moves under the same code starts
    /// nothing anew.
    @Test func aChangedCodeStartsTheTimeAnew() async throws {
        try await Accessible.on {
            let (uptime, until) = (TestUptime(), OutcomeFeelTests.now.addingTimeInterval(200))
            let one: KeyFingerprint = PairingScreenTests.fingerprint
            let other = try #require(KeyFingerprint(phoneKey: PairingCeremonyTests.otherMacKey, mac: PairingCeremonyTests.mac))
            try #require(one != other && one.grouped.count == other.grouped.count, "vacuity: another code, as long")
            let model = OutcomeFeelTests.Model(PairingCeremony.Phase.waiting(one, until: until))
            var confirmed = 0
            let live = try LiveView(OutcomeFeelTests.Host(model: model) { phase in
                PairingScreen(phase: phase, camera: .ready, biometry: OutcomeFeelTests.faceID, liveCamera: false, scanned: { _ in }, scanFailed: {},
                              askCamera: {}, now: OutcomeFeelTests.now, terms: uptime.terms(), confirm: { confirmed += 1 }, cancel: {}, again: {})
            }, size: CGSize(width: 375, height: 1400))
            defer { live.close() }
            let isUp: Bool = try await Accessible.wait(live) { Accessible.buttons(live.window, PairingScreen.matchTitle).count == 1 }
            try #require(isUp, "\(Accessible.words(live.window))")
            try await Accessible.settle(live)
            @MainActor func activate() throws { _ = try #require(Accessible.buttons(live.window, PairingScreen.matchTitle).first).accessibilityActivate() }
            uptime.advance(10)
            try activate()
            #expect(confirmed == 1, "vacuity: it stood")
            let place: CGRect? = Accessible.frames(live.window)[PairingScreen.matchTitle]
            model.value = .waiting(other, until: until)
            try await live.run()
            #expect(place != nil && Accessible.frames(live.window)[PairingScreen.matchTitle] == place, "the same place")
            try activate()
            #expect(confirmed == 1, "another code, at once")
            uptime.advance(TouchShield.time - TouchShieldTests.instant)
            try activate()
            #expect(confirmed == 1, "not yet full")
            uptime.advance(TouchShieldTests.instant)
            try activate()
            #expect(confirmed == 2, "full")
            model.value = .waiting(other, until: until.addingTimeInterval(5))
            try await live.run()
            try activate()
            #expect(confirmed == 3, "the same code, another deadline")
        }
    }

    /// While the app is not active Codes Match takes nothing, and its time
    /// starts anew as the app is active again; Codes Don't Match still ends the
    /// ceremony.
    @Test func codesMatchTakesNothingWhileTheAppIsNotActive() async throws {
        try await Self.stage { stage in
            try await stage.compares()
            let waiting: PairingCeremony.Phase = stage.ceremony.phase
            stage.uptime.advance(1_000)
            stage.phase.value = .inactive
            try await stage.live.run()
            try stage.activate(PairingScreen.matchTitle)
            #expect(stage.ceremony.phase == waiting, "not active")
            stage.phase.value = .active
            try await stage.live.run()
            try stage.activate(PairingScreen.matchTitle)
            #expect(stage.ceremony.phase == waiting, "active again, at once")
            stage.phase.value = .inactive
            try await stage.live.run()
            try stage.activate(PairingScreen.mismatchTitle)
            #expect(stage.ceremony.phase == .cancelled)
        }
    }

    /// Codes Don't Match and Close are never held back: each is taken in the
    /// first moment, and nothing is paired.
    @Test(arguments: [PairingScreen.mismatchTitle, PairingScreen.closeTitle]) func aWayOutIsTakenAtOnce(_ words: String) async throws {
        try await Self.stage { stage in
            try await stage.compares()
            #expect(Accessible.places(stage.window).count == 1, "one gated button: Codes Match")
            try stage.activate(words)
            #expect(stage.ceremony.phase == .cancelled, "\(words)")
            #expect(stage.world.keys.committed() == nil && stage.world.keys.provisional() == nil)
        }
    }

    // MARK: Close and Done

    /// The bar's one button is Done once this iPhone has kept its key, and
    /// Close in every phase before. Done closes the sheet, and the key stays
    /// kept, to the byte.
    @Test func doneLeavesTheKeyKept() async throws {
        try await Self.stage(isPresented: true) { stage in
            let isUp: Bool = try await Accessible.wait(stage.live) { Accessible.buttons(stage.window, PairingScreen.closeTitle).count == 1 }
            try #require(isUp, "before the scan")
            try await stage.compares()
            #expect(Accessible.buttons(stage.window, PairingScreen.closeTitle).count == 1 && Accessible.buttons(stage.window, PairingScreen.doneTitle).isEmpty)
            stage.uptime.advance(TouchShield.time)
            try stage.activate(PairingScreen.matchTitle)
            let kept: StoredSigningKey = try #require(stage.world.keys.committed())
            let isDone: Bool = try await Accessible.wait(stage.live) { Accessible.buttons(stage.window, PairingScreen.doneTitle).count == 1 }
            try #require(isDone, "\(Accessible.words(stage.window))")
            #expect(Accessible.buttons(stage.window, PairingScreen.closeTitle).isEmpty, "Done in its stead")
            try stage.activate(PairingScreen.doneTitle)
            let isGone: Bool = try await Accessible.wait(stage.live) { stage.window.rootViewController?.presentedViewController == nil }
            #expect(isGone, "Done closes the sheet")
            #expect(stage.world.keys.keyring.health() == .paired && stage.world.keys.committed()?.itemData == kept.itemData)
            guard case .paired = stage.ceremony.phase else {
                Issue.record("\(stage.ceremony.phase)")
                return
            }
        }
    }

    /// Close is the bar's button in every phase but Paired.
    @Test func closeStandsInEveryPhaseBeforeTheKeyIsKept() async throws {
        try await Self.stage { stage in
            stage.world.gate.confirms = false
            await stage.ceremony.scanned(PairingCeremonyTests.code)
            #expect(stage.ceremony.phase == .failed(.notConfirmed))
            try await stage.live.run()
            #expect(Accessible.buttons(stage.window, PairingScreen.closeTitle).count == 1 && Accessible.buttons(stage.window, PairingScreen.doneTitle).isEmpty)
        }
    }

    // MARK: The look

    static func screen(_ phase: PairingCeremony.Phase) -> some View {
        PairingScreen(phase: phase, camera: .ready, biometry: OutcomeFeelTests.faceID, liveCamera: false, scanned: { _ in }, scanFailed: {}, askCamera: {},
                      now: OutcomeFeelTests.now, terms: Accessible.terms, confirm: {}, cancel: {}, again: {})
    }

    static var waiting: PairingCeremony.Phase { .waiting(PairingScreenTests.fingerprint, until: OutcomeFeelTests.now.addingTimeInterval(200)) }

    /// While the codes are compared the hint is as large as the line over it,
    /// and larger than the two quiet lines under the buttons.
    @Test func noOtherLineStandsOutMoreThanTheHint() async throws {
        let last: PairingCeremony.Phase = .waiting(PairingScreenTests.fingerprint, until: OutcomeFeelTests.now.addingTimeInterval(30))
        let texts: [TextProbe.Drawn] = try await TextProbe.live(Self.screen(last), size: CGSize(width: 375, height: 1400))
        // Each text is told by its length, which no other text here has.
        func height(_ words: String) throws -> CGFloat {
            let found: [TextProbe.Drawn] = texts.filter { ($0.lines.flatMap { $0 }.max() ?? 0) + 1 == words.utf16.count }
            try #require(found.count == 1, "\(words): \(found.count)")
            return found[0].letterHeight
        }
        let (hint, state): (CGFloat, CGFloat) = (try height(Self.hint), try height("Waiting — confirm the code on your Mac"))
        let (time, note): (CGFloat, CGFloat) = (try height("Time left — under a minute"), try height(PairingScreen.privateNote))
        #expect(abs(hint - state) < 0.5, "\(hint), and the line over it \(state)")
        #expect(hint > time && hint > note, "\(hint), \(time), \(note)")
    }

    /// Once this iPhone has kept its key the code's card lies flat, and the
    /// code stays in the ink it was compared in.
    @Test func aKeptCodeLiesFlatInTheInk() async throws {
        let (compared, kept) = (try await CardLook.read(Self.screen(Self.waiting)), try await CardLook.read(Self.screen(.paired(PairingScreenTests.fingerprint))))
        #expect(compared.shadow > 50 && kept.shadow == 0, "\(compared) \(kept)")
        // The first inked rows inside the card are the code's (its header is in
        // the secondary ink).
        #expect(compared.firstInk > 10 && kept.firstInk == compared.firstInk, "\(compared) \(kept)")
    }
}

/// A screen's first card as it is drawn: whether it is raised, and how much of
/// it is in the ink.
struct CardLook {
    /// The rows beside the card, in the margin, that hold its shadow.
    let shadow: Int
    /// The rows inside the cards that hold the ink.
    let ink: Int
    /// The first run of them.
    let firstInk: Int

    @MainActor static func read(_ screen: some View) async throws -> CardLook {
        let theme: Theme = ThemeID.fallback.theme
        let width: CGFloat = 375
        let live = try LiveView(screen, size: CGSize(width: width, height: 667))
        defer { live.close() }
        let picture = try await live.picture(after: .milliseconds(300))
        let (scale, ink): (CGFloat, UInt32) = (live.scale, PaletteLint.SRGB(theme.ink, .light).hex)
        func rows(_ from: CGFloat, _ to: CGFloat) -> [Int] {
            let across: Range<Int> = Int(from * scale)..<Int(to * scale)
            return (0..<picture.height).filter { picture.count(ink, x: across, y: $0, slack: 6) > 0 }
        }
        let beside: [Int] = rows(width - theme.margin + 1, width - theme.margin + theme.hardShadow - 1)
        let inside: [Int] = rows(theme.margin + theme.rowPadding, width - theme.margin - theme.rowPadding)
        // The card's own upper edge first, then clear space, then its words.
        let edges: Int = Int(theme.borderWidth * scale) + 1
        let runs: [Int] = inside.reduce(into: [(last: Int, count: Int)]()) { found, y in
            if let last = found.last, last.last == y - 1 { found[found.count - 1] = (y, last.count + 1) } else { found.append((y, 1)) }
        }.map(\.count)
        return CardLook(shadow: beside.count, ink: inside.count, firstInk: runs.first { $0 > edges } ?? 0)
    }
}
