import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// A prompt's answers keep their place (#422): measured on the screen, in
/// every state that offers one, at the default and the largest text size, on
/// both iPhones; each with one frame, whatever it says, at every text size;
/// from the sheet's first moment on; and what is said of the request, the
/// number of waiting prompts included, stands under them.
@MainActor @Suite(.serialized) struct AnswerPlacesTests {
    typealias F = RequestFixtures

    static let now = OutcomeFeelTests.now
    static let until = now.addingTimeInterval(540)
    static let notes: [RequestNote?] = [nil, .notConfirmed, .unsigned, .unsent, .unconfirmed(.allow), .unconfirmed(.deny)]
    static let allowTitle = PendingRequestScreen.allowTitle(.faceID)
    static let denyTitle = PendingRequestScreen.denyTitle(.faceID)
    /// The two iPhones' widths (`AlertRowTests.widths`, with the margins).
    nonisolated static let phones: [CGFloat] = [375, 420]

    @MainActor struct Shown {
        var status: RequestStatus = .pending(until: until, note: nil)
        var key: PhoneKeyring.Health = .paired
        var waiting = 0
        var kind: BiometryKind = .faceID
    }

    static func screen(_ shown: Shown) -> some View {
        SheetLookTests.request(shown.status, .available(shown.kind), shown.key, waiting: shown.waiting)
    }

    static func open(_ shown: Shown, _ width: CGFloat, _ size: DynamicTypeSize, height: CGFloat = 3200) async throws -> (LiveView, OutcomeFeelTests.Model<Shown>) {
        let model = OutcomeFeelTests.Model(shown)
        let live = try LiveView(OutcomeFeelTests.Host(model: model, screen: screen), size: CGSize(width: width, height: height), text: size)
        _ = try await Accessible.wait(live) { !Accessible.buttons(live.window).isEmpty }
        try await live.run()
        return (live, model)
    }

    /// Where Allow and Deny stand with nothing said of the request.
    static func plain(_ width: CGFloat, _ size: DynamicTypeSize) async throws -> (allow: CGRect, deny: CGRect) {
        let (live, _) = try await open(Shown(), width, size)
        defer { live.close() }
        let frames = Accessible.frames(live.window)
        return (try #require(frames[allowTitle]), try #require(frames[denyTitle]))
    }

    /// Each answer on offer has the whole frame it has with nothing said,
    /// whatever its title.
    static func check(_ live: LiveView, _ shown: Shown, _ plain: (allow: CGRect, deny: CGRect), _ name: String) throws {
        let frames: [String: CGRect] = Accessible.frames(live.window)
        guard case .pending(_, let note) = shown.status else { return }
        let kind: String = shown.kind.name
        let expected: [String: CGRect] = switch note {
        case .unconfirmed(.allow): ["Send Allow again with \(kind)": plain.allow]
        case .unconfirmed(.deny): ["Send Deny again with \(kind)": plain.deny]
        default: ["Allow with \(kind)": plain.allow, "Deny with \(kind)": plain.deny]
        }
        #expect(Set(frames.keys) == Set(expected.keys), "\(name)")
        for (title, place) in expected {
            let frame: CGRect = try #require(frames[title], "\(name): \(title)")
            #expect(same(frame, place), "\(name): \(title) \(frame), not \(place)")
        }
    }

    /// Equal but for the arithmetic: a hundredth of a point.
    static func same(_ one: CGFloat, _ other: CGFloat) -> Bool { abs(one - other) < 0.01 }

    static func same(_ one: CGRect, _ other: CGRect) -> Bool {
        same(one.minX, other.minX) && same(one.minY, other.minY) && same(one.width, other.width) && same(one.height, other.height)
    }

    nonisolated static let layouts: [(CGFloat, DynamicTypeSize)] = phones.flatMap { width in [DynamicTypeSize.large, .accessibility5].map { (width, $0) } }

    /// Every state that offers an answer, one after the other on one screen,
    /// and each once more on a screen that opens on it.
    @Test(arguments: layouts) func theAnswersStandWhereTheyStood(_ width: CGFloat, _ size: DynamicTypeSize) async throws {
        try await Accessible.on {
            let plain = try await Self.plain(width, size)
            #expect(plain.allow.maxY < plain.deny.minY && Self.same(plain.allow.height, plain.deny.height))
            #expect(Self.phones == AlertRowTests.widths.map { $0 + 2 * ThemeID.fallback.theme.margin })
            let (live, model) = try await Self.open(Shown(), width, size)
            defer { live.close() }
            var seen = 0
            for left: TimeInterval in [540, 30] {
                for key in [PhoneKeyring.Health.paired, .enrollmentChanged] {
                    for waiting in [0, 1, 12] {
                        for note in Self.notes {
                            let shown = Shown(status: .pending(until: Self.now.addingTimeInterval(left), note: note), key: key, waiting: waiting)
                            model.value = shown
                            try await live.run(for: .milliseconds(40))
                            try Self.check(live, shown, plain, "\(left) \(key) \(waiting) \(String(describing: note))")
                            seen += 1
                        }
                    }
                }
            }
            #expect(seen == 72)
            for note in Self.notes {
                let shown = Shown(status: .pending(until: Self.now.addingTimeInterval(30), note: note), key: .enrollmentChanged, waiting: 2)
                let (fresh, _) = try await Self.open(shown, width, size)
                defer { fresh.close() }
                try Self.check(fresh, shown, plain, "opened on \(String(describing: note))")
            }
        }
    }

    // MARK: One frame at every text size

    /// Every text size on both iPhones, and Touch ID's name once.
    static let sweep: [(width: CGFloat, size: DynamicTypeSize, kind: BiometryKind)] = phones.flatMap { width in
        DynamicTypeSize.allCases.map { (width, $0, BiometryKind.faceID) }
    } + [(375, .accessibility5, .touchID)]

    /// A title in an answer's button, alone at the width the page gives it: how
    /// tall the button is, and the words as they are laid out in it.
    /// AMENDED (#442, deliberate): drawn with its own answer's glyph, from the
    /// function the screen reads (was: the biometric's).
    static func alone(_ title: String, _ verdict: ApprovalWire.Verdict, _ width: CGFloat, _ size: DynamicTypeSize) throws -> (height: CGFloat, words: TextProbe.Drawn) {
        let face = Button(action: {}) { Label(title, systemImage: PendingRequestScreen.symbol(verdict)) }.buttonStyle(RequestButtonStyle(emphasis: .ink))
        let host = UIHostingController(rootView: face.environment(\.dynamicTypeSize, size))
        let inside: CGFloat = width - 2 * ThemeID.fallback.theme.margin
        let height: CGFloat = host.sizeThatFits(in: CGSize(width: inside, height: 10_000)).height
        return (height, try #require(TextProbe.read(face, width: inside, size: size).last))
    }

    /// One line of an answer's words at `size`, neither wrapped nor shrunk.
    static func line(_ size: DynamicTypeSize) throws -> CGFloat {
        try #require(TextProbe.read(Text(verbatim: "Deny").font(ThemeID.fallback.theme.buttonFont).fixedSize(), width: 2_000, size: size).last).frame.height
    }

    /// Whether `words` are all of `title`, each character `line` high.
    static func isWhole(_ words: TextProbe.Drawn, _ title: String, _ line: CGFloat) -> Bool {
        let drawn: Set<Int> = Set(words.lines.flatMap { $0 })
        let heights: [CGFloat] = words.places.flatMap { $0.values.map(\.height) }
        return drawn == Set(0..<title.utf16.count) && !heights.isEmpty && heights.allSatisfy { abs($0 - line) < 0.1 }
    }

    /// At every text size, on both iPhones, each answer has one frame, whatever
    /// it says: both as tall as the tallest of the four titles needs, none cut
    /// and none shrunk, and a row's space between them.
    @Test func eachAnswerHasOneFrameAtEveryTextSize() async throws {
        try await Accessible.on {
            #expect(DynamicTypeSize.allCases.count == 12 && Self.sweep.count == 25)
            var longer = 0
            for (width, size, kind) in Self.sweep {
                let name = "\(width) \(size) \(kind)"
                let usual: [String] = ["Allow with \(kind.name)", "Deny with \(kind.name)"]
                let again: [String] = ["Send Allow again with \(kind.name)", "Send Deny again with \(kind.name)"]
                let line: CGFloat = try Self.line(size)
                var heights: [String: CGFloat] = [:]
                for (title, verdict) in zip(usual + again, ApprovalWire.Verdict.allCases + ApprovalWire.Verdict.allCases) {
                    let (height, words) = try Self.alone(title, verdict, width, size)
                    #expect(Self.isWhole(words, title, line), "\(name): \(title), alone, in \(words.lines.count) lines")
                    heights[title] = height
                }
                let (tallest, tallestUsual) = (try #require(heights.values.max()), try #require(usual.compactMap { heights[$0] }.max()))
                if tallest > tallestUsual + 10 { longer += 1 }

                let (live, model) = try await Self.open(Shown(kind: kind), width, size)
                defer { live.close() }
                let first: [String: CGRect] = Accessible.frames(live.window)
                let (allow, deny) = (try #require(first[usual[0]], "\(name)"), try #require(first[usual[1]], "\(name)"))
                #expect(Self.same(allow.height, deny.height) && Self.same(deny.minY - allow.maxY, ThemeID.fallback.theme.rowGap), "\(name): \(allow) \(deny)")
                #expect(abs(allow.height - tallest) < 0.6, "\(name): \(allow.height), and the tallest title needs \(tallest)")
                let said = Shown(status: .pending(until: Self.until, note: .notConfirmed), key: .enrollmentChanged, waiting: 2, kind: kind)
                let allowAgain = Shown(status: .pending(until: Self.until, note: .unconfirmed(.allow)), kind: kind)
                let denyAgain = Shown(status: .pending(until: Self.until, note: .unconfirmed(.deny)), kind: kind)
                for step in [said, allowAgain, denyAgain] {
                    model.value = step
                    try await live.run(for: .milliseconds(60))
                    try Self.check(live, step, (allow, deny), "\(name) \(step.status)")
                }
            }
            #expect(longer > 0, "vacuity: a title sent again that needs a line more")
        }
    }

    /// On the screen the longer title is all there: as much of the button is
    /// inked as where it is drawn alone.
    @Test func aLongerTitleIsDrawnWhole() async throws {
        try await Accessible.on {
            let (width, size): (CGFloat, DynamicTypeSize) = (375, .accessibility5)
            let theme: Theme = SheetLookTests.theme
            let inks: [ApprovalWire.Verdict: (RequestButtonStyle.Emphasis, Color)] = [.allow: (.accent, theme.accent), .deny: (.ink, theme.ink)]
            for (verdict, (emphasis, color)) in inks {
                let title: String = PendingRequestScreen.againTitle(verdict, .faceID)
                // Low enough to be drawn in one picture.
                let (live, _) = try await Self.open(Shown(status: .pending(until: Self.until, note: .unconfirmed(verdict))), width, size, height: 1400)
                defer { live.close() }
                let frame: CGRect = try #require(Accessible.frames(live.window)[title])
                let hex: UInt32 = PaletteLint.SRGB(color, .light).hex
                /// The rows of the button's face, inside its border, that hold its words' ink.
                @MainActor func inked(_ picture: Picture, _ scale: CGFloat, _ button: CGRect) -> Int {
                    let inside: CGRect = button.insetBy(dx: 12, dy: 12)
                    let across: Range<Int> = Int(inside.minX * scale)..<Int(inside.maxX * scale)
                    return (Int(inside.minY * scale)..<Int(inside.maxY * scale)).filter { picture.count(hex, x: across, y: $0, slack: 40) > 0 }.count
                }
                try #require(frame.maxY < 1400)
                let shown: Int = inked(try await live.picture(), live.scale, frame)
                // AMENDED (#442, deliberate): with the answer's own glyph (was:
                // the biometric's).
                @MainActor func alone(_ words: String) throws -> Int {
                    let face = Button(action: {}) { Label(words, systemImage: PendingRequestScreen.symbol(verdict)) }.buttonStyle(RequestButtonStyle(emphasis: emphasis))
                    let inside = CGRect(x: 0, y: 0, width: frame.width, height: try Self.alone(words, verdict, width, size).height)
                    return inked(try #require(TextProbe.picture(face, width: frame.width, size: size, scale: live.scale)), live.scale, inside)
                }
                let (whole, usual) = (try alone(title), try alone(PendingRequestScreen.title(verdict, .faceID, .usual)))
                #expect(abs(shown - whole) <= whole / 50, "\(title): \(shown) rows, and \(whole) alone")
                #expect(usual < whole * 9 / 10, "vacuity: \(usual) rows with its usual words")
            }
        }
    }

    // MARK: Over time

    nonisolated static let long = String(repeating: "git log --oneline --decorate --graph --all && ", count: 40) + "git status"

    /// One sheet, from its first moment through a match, a note, a save under
    /// way and one that iCloud left unconfirmed: from the first moment an
    /// answer is there each stands where it stood then, also under a command
    /// long enough to scroll in its box.
    @Test(arguments: ["git status", long]) func theAnswersNeverMoveWhileTheSheetIsOpen(_ command: String) async throws {
        let decoded = try #require(ApprovalDecodedCommand.decode(toolName: "Bash", inputPreview: #"{"command":"\#(command)"}"#, projectLabel: "napcat"))
        let model = OutcomeFeelTests.Model(Shown())
        try await Accessible.on {
            let live = try LiveView(OutcomeFeelTests.Host(model: model) { shown in
                PendingRequestScreen(request: ReceiverScreenTests.waiting("Bash", project: "napcat", minutesAgo: 1), decoded: decoded, status: shown.status,
                                     now: Self.now, biometry: .available(.faceID), key: shown.key, readOnly: false, waiting: shown.waiting,
                                     terms: Accessible.terms, allow: {}, deny: {})
            }, size: CGSize(width: 375, height: 667))
            defer { live.close() }
            var places: [String: Set<CGFloat>] = [:]
            @MainActor func look(_ times: Int) async throws {
                for _ in 0..<times {
                    for (title, frame) in Accessible.frames(live.window) { places[title.contains("Allow") ? "Allow" : "Deny", default: []].insert(frame.minY) }
                    try await live.run(for: .milliseconds(4))
                }
            }
            // From the first moment on, however long the screen takes.
            for _ in 0..<50 where places.count < 2 { try await look(60) }
            try #require(places.count == 2, "both are on offer")
            try await look(30)
            #expect(places.values.allSatisfy { $0.count == 1 }, "as it opens: \(places)")
            let soon: Date = Self.now.addingTimeInterval(30)
            let steps: [Shown] = [
                Shown(status: .confirming(.deny)), Shown(status: .pending(until: Self.until, note: .notConfirmed)),
                Shown(status: .pending(until: Self.until, note: .notConfirmed), waiting: 1), Shown(status: .confirming(.allow), waiting: 3),
                Shown(status: .sending(.allow), waiting: 3), Shown(status: .pending(until: Self.until, note: .unconfirmed(.allow)), waiting: 3),
                Shown(status: .sending(.allow, afterUnconfirmed: true), key: .enrollmentChanged), Shown(status: .pending(until: soon, note: .unsigned)),
                Shown(status: .pending(until: soon, note: .unconfirmed(.deny)), key: .enrollmentChanged, waiting: 1),
            ]
            for step in steps {
                model.value = step
                try await look(12)
            }
            #expect(places.values.allSatisfy { $0.count == 1 }, "\(places)")
        }
    }

    /// No answer is on offer until the card over it has its height; both are
    /// as soon as it has.
    @Test func noAnswerIsOnOfferBeforeTheCardStands() async throws {
        let live = try LiveView(Self.screen(Shown()), size: CGSize(width: 375, height: 0))
        defer { live.close() }
        try await live.run(for: .milliseconds(300))
        #expect(Accessible.places(live.window).isEmpty)
        live.window.frame.size.height = 667
        #expect(try await Accessible.wait(live) { Accessible.places(live.window).count == 2 })
    }

    /// A page scrolled to its end stays where it is as an answer goes under
    /// way and comes back, though fewer lines stand on it meanwhile.
    @Test func aPageScrolledToItsEndStays() async throws {
        try await Accessible.on {
            let shown = Shown(status: .pending(until: Self.until, note: .unsent), key: .enrollmentChanged, waiting: 2)
            let (live, model) = try await Self.open(shown, 375, .accessibility5)
            defer { live.close() }
            live.window.frame.size.height = 667
            try await live.run(for: .milliseconds(200))
            let page = try #require(live.scrollView)
            let end: CGFloat = page.contentSize.height - page.bounds.height + page.adjustedContentInset.bottom
            try #require(end > 300, "vacuity: there is something to scroll")
            page.contentOffset.y = end
            let steps: [RequestStatus] = [.confirming(.deny), .sending(.deny), .pending(until: Self.until, note: nil),
                                          .pending(until: Self.until, note: .unconfirmed(.deny))]
            for status in steps {
                model.value = Shown(status: status)
                try await live.run(for: .milliseconds(120))
                #expect(Self.same(page.contentOffset.y, end), "\(status): \(page.contentOffset.y), not \(end)")
            }
        }
    }

    /// The places are there for as long as an answer can come back to them,
    /// and for no other request.
    @Test func thePlacesAreKeptWhileAnAnswerCanComeBack() {
        func places(_ status: RequestStatus, _ biometry: BiometricAvailability = .available(.touchID), _ key: PhoneKeyring.Health = .paired,
                    readOnly: Bool = false) -> BiometryKind? {
            PendingRequestScreen.places(for: status, biometry: biometry, key: key, readOnly: readOnly)
        }
        let pending = RequestStatus.pending(until: Self.until, note: nil)
        for status in [pending, .confirming(.allow), .sending(.deny), .sending(.deny, afterUnconfirmed: true)] { #expect(places(status) == .touchID, "\(status)") }
        for status in [RequestStatus.sent(.allow), .answered, .expired, .withdrawn] { #expect(places(status) == nil, "\(status)") }
        #expect(places(pending, .available(.faceID), .enrollmentChanged) == .faceID)
        #expect(places(pending, .unavailable(.faceID)) == nil && places(pending, .available(.faceID), .unpaired(.neverPaired)) == nil)
        #expect(places(pending, readOnly: true) == nil)
        #expect(PendingRequestScreen.cardStands(input: 20, screen: 600))
        for (input, screen): (CGFloat?, CGFloat?) in [(nil, 600), (20, nil), (nil, nil), (20, 0)] {
            #expect(!PendingRequestScreen.cardStands(input: input, screen: screen))
        }
    }

    /// The room the lines under the answers keep is never less at one width
    /// and text size; at another of either it is the lines' own; and there is
    /// none where the answers' places are not kept.
    @Test func theLinesKeepTheirRoom() {
        typealias Lines = PendingRequestScreen.LinesHeight
        func lines(_ height: CGFloat, width: CGFloat = 343, _ size: DynamicTypeSize = .large, kept: Bool = true) -> Lines {
            Lines(height: height, width: width, textSize: size, placesAreKept: kept)
        }
        func room(_ reading: Lines, _ before: Lines?) -> Lines? { PendingRequestScreen.keptRoom(after: reading, before: before) }
        let (short, tall) = (lines(100), lines(300))
        #expect(room(short, nil) == short && room(short, tall) == tall && room(tall, short) == tall)
        #expect(room(short, lines(900, width: 72)) == short, "another width")
        #expect(room(short, lines(900, .accessibility5)) == short, "another text size")
        #expect(room(lines(100, kept: false), tall) == nil && room(lines(100, kept: false), nil) == nil, "no places")
    }

    // MARK: How many wait

    @Test func theNumberOfWaitingPromptsIsSaidInItsWords() {
        #expect(PendingRequestScreen.moreWaiting(0) == nil && ReplyScreen.promptsWaiting(0) == nil)
        #expect(PendingRequestScreen.moreWaiting(1) == PhoneLine(text: "1 more prompt is waiting", severity: .info))
        #expect(PendingRequestScreen.moreWaiting(2) == PhoneLine(text: "2 more prompts are waiting", severity: .info))
        #expect(ReplyScreen.promptsWaiting(1) == PhoneLine(text: "1 prompt is waiting", severity: .info))
        #expect(ReplyScreen.promptsWaiting(2) == PhoneLine(text: "2 prompts are waiting", severity: .info))
    }

    /// On the open prompt's sheet: under its state, without the open one and
    /// without those that are finished.
    @Test func anOpenPromptSaysHowManyOthersWait() async throws {
        try await Accessible.on {
            let clock = TestClock()
            let inbox = F.inbox(clock)
            let requests: [PendingRequest] = (1...4).map { F.request($0, createdAt: clock.now.addingTimeInterval($0 == 4 ? -F.ttl + 1 : 0)) }
            inbox.receive(requests)
            clock.advance(2)
            inbox.withdraw(requests[2].id)
            #expect(inbox.phase(of: requests[2].id) == .withdrawn && inbox.phase(of: requests[3].id) == .expired)
            let sheet = PendingRequestSheet(inbox: inbox, id: requests[0].id, clock: SheetClock(now: { clock.now }, sleep: { _ in throw CancellationError() }))
            let live = try LiveView(sheet.environment(\.scenePhase, .active), size: CGSize(width: 375, height: 667))
            defer { live.close() }
            _ = try await Accessible.wait(live) { !Accessible.buttons(live.window, Self.denyTitle).isEmpty }
            let words: [String] = Accessible.words(live.window)
            let state = try #require(words.firstIndex { $0.hasPrefix("Pending") }, "\(words)")
            let deny = try #require(words.firstIndex(of: Self.denyTitle), "\(words)")
            #expect(words[words.index(after: state)] == PendingRequestScreen.moreWaiting(1)?.spoken && deny < state, "\(words)")
            inbox.receive(requests + [F.request(5, createdAt: clock.now)])
            #expect(try await Accessible.wait(live) { Accessible.words(live.window).contains("Note: 2 more prompts are waiting") })
        }
    }

    // MARK: A refused activation

    enum Way: CaseIterable { case voiceOver, touch }

    /// An answer touched, or activated by VoiceOver, before the time is full
    /// asks for no match, writes nothing and changes no state; the same once
    /// it is full asks for one match and sends one answer. Offered again, it
    /// waits anew.
    @Test(arguments: ApprovalWire.Verdict.allCases, Way.allCases)
    func aRefusedAnswerDoesNothing(_ verdict: ApprovalWire.Verdict, _ way: Way) async throws {
        try await Accessible.on {
            let world = RequestAnsweringTests.World(outcome: .unconfirmed)
            let uptime = TestUptime()
            let clock = SheetClock(now: { [clock = world.clock] in clock.now }, sleep: { _ in throw CancellationError() })
            let sheet = PendingRequestSheet(inbox: world.inbox, id: world.request.id, clock: clock, touchClock: uptime.clock)
            let live = try LiveView(sheet.environment(\.scenePhase, .active), size: CGSize(width: 375, height: 667))
            defer { live.close() }
            @MainActor func answer(_ title: String) async throws {
                _ = try await Accessible.wait(live) { !Accessible.buttons(live.window, title).isEmpty }
                try await Accessible.settle(live)
                let button = try #require(Accessible.buttons(live.window, title).first, "\(title)")
                switch way {
                case .voiceOver: _ = button.accessibilityActivate()
                case .touch: try Accessible.touch(button, in: live.window, began: uptime.now) { uptime.advance(3) }
                }
                try await live.run(for: .milliseconds(150))
            }
            let pending = RequestStatus.pending(until: world.request.expiresAt, note: nil)
            var steps: [(title: String, asked: Int)] = [(verdict == .allow ? Self.allowTitle : Self.denyTitle, 0)]
            steps.append((verdict == .allow ? "Send Allow again with Face ID" : "Send Deny again with Face ID", 1))
            for (title, asked) in steps {
                let before: RequestStatus? = world.inbox.status(of: world.request.id)
                if asked == 0 { #expect(before == pending) }
                uptime.advance(way == .touch ? 0 : TouchShield.time - TouchShieldTests.instant)
                try await answer(title)
                var written = await world.writer.written
                #expect(world.gate.requests.count == asked && written.count == asked, "too early: \(title)")
                #expect(world.inbox.status(of: world.request.id) == before)
                uptime.advance(TouchShield.time)
                try await answer(title)
                let after = RequestStatus.pending(until: world.request.expiresAt, note: .unconfirmed(verdict))
                let isSent: Bool = try await Accessible.wait(live) {
                    world.gate.requests.count == asked + 1 && world.inbox.status(of: world.request.id) == after
                }
                written = await world.writer.written
                #expect(isSent && written.count == asked + 1 && written.last?.verdict == verdict, "\(title)")
            }
        }
    }

    /// A touch counts only if it began on the answer itself, however long that
    /// had stood.
    @Test func aTouchBesideAnAnswerIsRefused() async throws {
        final class Asked { var verdicts: [ApprovalWire.Verdict] = [] }
        try await Accessible.on {
            let (uptime, asked) = (TestUptime(), Asked())
            let live = try LiveView(SheetLookTests.request(Shown().status, .available(.faceID), terms: uptime.terms(), allow: { asked.verdicts.append(.allow) },
                                                           deny: { asked.verdicts.append(.deny) }), size: CGSize(width: 375, height: 667))
            defer { live.close() }
            _ = try await Accessible.wait(live) { Accessible.frames(live.window).count == 2 }
            try await Accessible.settle(live)
            uptime.advance(1_000)
            for (title, verdict) in [(Self.allowTitle, ApprovalWire.Verdict.allow), (Self.denyTitle, .deny)] {
                let button: NSObject = try #require(Accessible.buttons(live.window, title).first)
                let frame: CGRect = try #require(Accessible.frames(live.window)[title])
                for (inside, outside) in zip(frame.atEdges(1), frame.atEdges(-1)) {
                    try Accessible.touch(button, in: live.window, began: uptime.now, at: outside)
                    #expect(asked.verdicts.isEmpty, "\(outside), beside \(title) \(frame)")
                    try Accessible.touch(button, in: live.window, began: uptime.now, at: inside)
                    #expect(asked.verdicts == [verdict], "\(inside), on \(title) \(frame)")
                    asked.verdicts = []
                }
            }
        }
    }

    /// After an Allow that iCloud left unconfirmed, at the largest text size: a
    /// touch that began on Deny's place, handed to "Send Allow again", asks for
    /// no match and writes nothing, however long that had stood; one that
    /// began on its own last line is taken.
    @Test func aTouchOnDenysPlaceNeverSendsAllow() async throws {
        try await Accessible.on {
            let world = RequestAnsweringTests.World(outcome: .unconfirmed)
            let uptime = TestUptime()
            let clock = SheetClock(now: { [clock = world.clock] in clock.now }, sleep: { _ in throw CancellationError() })
            let sheet = PendingRequestSheet(inbox: world.inbox, id: world.request.id, clock: clock, touchClock: uptime.clock)
            let live = try LiveView(sheet.environment(\.scenePhase, .active), size: CGSize(width: 375, height: 3200), text: .accessibility5)
            defer { live.close() }
            _ = try await Accessible.wait(live) { Accessible.frames(live.window)[Self.denyTitle] != nil }
            try await Accessible.settle(live)
            let before: [String: CGRect] = Accessible.frames(live.window)
            let (allow, deny) = (try #require(before[Self.allowTitle]), try #require(before[Self.denyTitle]))
            uptime.advance(TouchShield.time)
            _ = try #require(Accessible.buttons(live.window, Self.allowTitle).first).accessibilityActivate()
            let again = "Send Allow again with Face ID"
            _ = try await Accessible.wait(live) { Accessible.frames(live.window)[again] != nil }
            try await Accessible.settle(live)
            let button: NSObject = try #require(Accessible.buttons(live.window, again).first)
            let status: RequestStatus? = world.inbox.status(of: world.request.id)
            #expect(status == .pending(until: world.request.expiresAt, note: .unconfirmed(.allow)))
            uptime.advance(1_000)
            for point in [deny.origin, CGPoint(x: deny.midX, y: deny.midY), CGPoint(x: deny.maxX - 1, y: deny.maxY - 1)] {
                try Accessible.touch(button, in: live.window, began: uptime.now, at: point)
                try await live.run(for: .milliseconds(150))
                let written = await world.writer.written
                #expect(world.gate.requests.count == 1 && written.count == 1 && world.inbox.status(of: world.request.id) == status, "\(point) of \(deny)")
            }
            try Accessible.touch(button, in: live.window, began: uptime.now, at: CGPoint(x: allow.midX, y: allow.maxY - 1))
            #expect(try await Accessible.wait(live) { world.gate.requests.count == 2 }, "on its own last line")
        }
    }

    /// The app away and back: the time starts anew as the scene becomes
    /// active, on an answer that never moved.
    @Test func theAppBecomingActiveStartsTheTimeAnew() async throws {
        try await Accessible.on {
            let world = RequestAnsweringTests.World()
            let uptime = TestUptime()
            let clock = SheetClock(now: { [clock = world.clock] in clock.now }, sleep: { _ in throw CancellationError() })
            let phase = OutcomeFeelTests.Model(ScenePhase.active)
            let live = try LiveView(OutcomeFeelTests.Host(model: phase) { phase in
                PendingRequestSheet(inbox: world.inbox, id: world.request.id, clock: clock, touchClock: uptime.clock).environment(\.scenePhase, phase)
            }, size: CGSize(width: 375, height: 667))
            defer { live.close() }
            _ = try await Accessible.wait(live) { !Accessible.buttons(live.window, Self.denyTitle).isEmpty }
            try await Accessible.settle(live)
            uptime.advance(100)
            @MainActor func deny() async throws -> Int {
                _ = try #require(Accessible.buttons(live.window, Self.denyTitle).first).accessibilityActivate()
                try await live.run(for: .milliseconds(100))
                return world.gate.requests.count
            }
            for step in [ScenePhase.inactive, .active] {
                phase.value = step
                try await live.run()
                #expect(try await deny() == 0, "\(step)")
            }
            uptime.advance(TouchShield.time)
            _ = try await deny()
            #expect(try await Accessible.wait(live) { world.gate.requests.count == 1 })
        }
    }
}
