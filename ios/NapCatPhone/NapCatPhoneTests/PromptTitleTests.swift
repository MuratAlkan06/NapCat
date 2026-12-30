import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The title in the bar of a prompt's sheet (#422): while an answer is under
/// way, and while a line under the answers says why one did not go out or that
/// it may have, it says that line's first word with its glyph; and whatever it
/// says, it, Close, the page and both answers stay where they were, at every
/// text size, on both iPhones.
@MainActor @Suite(.serialized) struct PromptTitleTests {
    typealias Source = CloudKitStructureTests.Source

    static let now = PendingRequestScreenTests.now
    static let theme: Theme = SheetLookTests.theme
    static let title: String = PendingRequestScreen.title
    /// The two iPhones, whole.
    nonisolated static let phones: [CGSize] = [CGSize(width: 375, height: 667), CGSize(width: 420, height: 912)]
    nonisolated static let layouts: [(CGSize, DynamicTypeSize)] = phones.flatMap { phone in [DynamicTypeSize.large, .accessibility5].map { (phone, $0) } }

    // MARK: What it says

    static let statuses: [RequestStatus] = PendingRequestScreenTests.everyStatus + PendingRequestScreenTests.everyResend

    /// A note's word with its severity, an answer's under way with none, and
    /// the title for every other state; read out as the whole line it stands
    /// for.
    @Test func theTitleSaysTheFirstWordOfItsLine() {
        var words: Set<String> = []
        for status in Self.statuses {
            let line: PhoneLine? = PendingRequestScreen.titleLine(status, at: Self.now, key: .paired, biometric: .faceID)
            let expected: String?
            switch status {
            case .pending(_, nil), .sent, .answered, .expired, .withdrawn: expected = nil
            case .pending(_, .notConfirmed?): expected = "Unverified"
            case .pending(_, .unsigned?): expected = "Unsigned"
            case .pending(_, .unsent?): expected = "Unsent"
            case .pending(_, .unconfirmed?): expected = "Unconfirmed"
            case .confirming: expected = "Confirming"
            case .sending: expected = "Sending"
            }
            #expect(line.map(PromptTitle.word) == expected, "\(status)")
            guard let line, let expected else { continue }
            #expect(line == status.note(key: .paired) ?? status.line(at: Self.now, biometric: .faceID), "\(status): the line itself")
            #expect(line.severity == status.note(key: .paired)?.severity ?? .nominal, "\(status)")
            #expect(line.text.hasPrefix(expected + " — ") && ListStateTests.captionRegisterFailures(line.text).isEmpty, "one word: \(line.text)")
            words.insert(expected)
        }
        #expect(words.count == 6)
        #expect(Set(PromptTitle.everything.compactMap { $0 }.map(PromptTitle.word)) == words && PromptTitle.everything.contains(nil),
                "its frame is measured with everything it can say")
    }

    /// Drawn, a word stands in the ink on one line, after the glyph of its
    /// severity in that severity's color; one with no severity to show has no
    /// glyph. At two sizes a bar draws text at.
    @Test(arguments: [DynamicTypeSize.large, .xxLarge], PaletteLint.schemes)
    func theWordStandsBesideItsGlyph(_ size: DynamicTypeSize, _ scheme: ColorScheme) throws {
        func hex(_ color: Color) -> UInt32 { PaletteLint.SRGB(color, scheme).hex }
        for line in PromptTitle.everything {
            let name: String = line.map(PromptTitle.word) ?? Self.title
            let view = PromptTitle(line: line).background(Self.theme.ground)
            let text: TextProbe.Drawn = try #require(TextProbe.read(view, width: 1_000, size: size).last)
            #expect(text.lines == [Array(0..<name.utf16.count)], "\(name), on one line")
            let picture = try #require(TextProbe.picture(view, width: 1_000, size: size, scheme: scheme, scale: 2))
            func columns(_ color: Color) -> [Int] {
                (0..<picture.width).filter { x in (0..<picture.height).contains { picture.isNear(hex(color), x, $0, slack: 6) } }
            }
            let ink: [Int] = columns(Self.theme.ink)
            #expect(ink.count > 40, "\(name): in the ink")
            for severity in [PhoneSeverity.warning, .error] {
                let glyph: [Int] = columns(Self.theme.tint(for: severity))
                #expect((glyph.count > 12) == (line?.severity == severity), "\(name): \(glyph.count) columns of the \(severity)'s color")
                if line?.severity == severity { #expect(try #require(glyph.last) < #require(ink.first), "\(name): the glyph comes first") }
            }
        }
    }

    // MARK: On the sheet

    /// The match and the save of the answers, each waiting until the test says
    /// how it ends.
    @MainActor final class Desk: BiometricGate, DecisionWriter {
        private var match: CheckedContinuation<BiometricResult, Never>?
        private var save: CheckedContinuation<DecisionWriteOutcome, Never>?

        func availability() -> BiometricAvailability { .available(.faceID) }

        func confirm(reason: String) async -> BiometricResult { await withCheckedContinuation { match = $0 } }

        func write(_ decision: PhoneDecision) async -> DecisionWriteOutcome { await withCheckedContinuation { save = $0 } }

        func matches(_ isGiven: Bool) {
            match?.resume(returning: isGiven ? .confirmed(TestMatch()) : .notConfirmed)
            match = nil
        }

        func saves(_ outcome: DecisionWriteOutcome) {
            save?.resume(returning: outcome)
            save = nil
        }

        /// Ends what still waits.
        func close() {
            matches(false)
            saves(.failed)
        }
    }

    /// A prompt's sheet on an iPhone, and what can happen to its answer: the
    /// sheet alone, or the main screen, which opens it from a tapped push.
    @MainActor final class Stage {
        let live: LiveView
        let played = OutcomeFeelTests.Played()
        private let desk = Desk()
        private let keys = PhoneKeyringTests.World()
        private let inbox: RequestInbox
        private let id: PromptID
        private let clock: TestClock
        /// The main screen's own defaults; nil with the sheet alone.
        private let defaults: String?

        init(_ phone: CGSize, _ size: DynamicTypeSize, command: String = "git status --short", onTheMainScreen: Bool = false) throws {
            _ = try keys.pair()
            // The sheet the main screen opens is on the system's clock.
            clock = onTheMainScreen ? TestClock(Date()) : TestClock()
            inbox = RequestInbox(writer: desk, biometrics: desk, keyring: keys.keyring, clock: { [clock] in clock.now })
            let request = RequestFixtures.request(1, createdAt: clock.now, preview: Self.preview(command))
            id = request.id
            let play: @MainActor @Sendable (OutcomeFeel) -> Void = { [played] in played.feels.append($0) }
            guard onTheMainScreen else {
                defaults = nil
                inbox.receive([request])
                let still = SheetClock(now: { [clock] in clock.now }, sleep: { _ in throw CancellationError() })
                let sheet = PendingRequestSheet(inbox: inbox, id: id, clock: still)
                live = try LiveView(sheet.environment(\.scenePhase, .active).environment(\.playFeel, play), size: phone, text: size)
                return
            }
            let name = "prompt-stage-\(UUID().uuidString)"
            defaults = name
            let root = ReceiverRoot(feed: NotificationTapTests.feed(), inbox: inbox).defaultAppStorage(try #require(UserDefaults(suiteName: name)))
            live = try LiveView(root.environment(\.scenePhase, .active).environment(\.playFeel, play), size: phone, text: size)
            live.window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(size)
            inbox.receive([request])
        }

        /// The prompt's push is tapped: the main screen opens its sheet.
        func tap() { inbox.open(id) }

        /// The copy a command of letters, spaces and line breaks comes in.
        static func preview(_ command: String) -> String {
            #"{"command":"\#(command.replacingOccurrences(of: "\n", with: #"\n"#))"}"#
        }

        func close() {
            desk.close()
            live.close()
            if let defaults { UserDefaults.standard.removePersistentDomain(forName: defaults) }
        }

        /// The sheet the main screen has up; nil with none, and with the sheet
        /// alone.
        var sheet: UIViewController? { live.window.rootViewController?.presentedViewController }

        var status: RequestStatus? { inbox.status(of: id) }
        /// The note the request carries, as its sheet says it.
        var note: PhoneLine? { status?.note(key: inbox.keyHealth) }

        /// What can come next.
        enum Step { case answered, refused, matched, unsigned, unsaved, unconfirmed, saved }

        /// `step` happens: the request comes to its next state a moment later.
        func begin(_ step: Step) {
            keys.enclave.forced = step == .unsigned ? .notAuthorized : nil
            switch step {
            case .answered: Task { [inbox, id] in await inbox.allow(id) }
            case .refused: desk.matches(false)
            case .matched, .unsigned: desk.matches(true)
            case .unsaved: desk.saves(.failed)
            case .unconfirmed: desk.saves(.unconfirmed)
            case .saved: desk.saves(.saved)
            }
        }

        /// `step`, until the request has come to its next state.
        func take(_ step: Step) async throws {
            let before: RequestStatus? = status
            begin(step)
            let isDone: Bool = try await Accessible.wait(live) { self.status != before }
            try #require(isDone, "\(step), from \(String(describing: before))")
        }

        /// The line the title stands for now.
        var line: PhoneLine? { status.flatMap { PendingRequestScreen.titleLine($0, at: clock.now, key: inbox.keyHealth, biometric: .faceID) } }
    }

    /// One sheet through every note and both states under way.
    static let walk: [Stage.Step] = [.answered, .refused, .answered, .unsigned, .answered, .matched, .unsaved,
                                     .answered, .matched, .unconfirmed, .answered, .matched, .unconfirmed]
    /// What its title says after each, nothing said of the request first.
    static let said: [String] = ["Confirming", "Unverified", "Confirming", "Unsigned", "Confirming", "Sending", "Unsent",
                                 "Confirming", "Sending", "Unconfirmed", "Confirming", "Sending", "Unconfirmed"]

    /// The bar's one heading reads the whole line the title stands for, the
    /// severity's word first, and the title where nothing is said of the
    /// request and once it is Sent; and the haptic of a note is played once
    /// each time it comes, and none for a state under way.
    /// AMENDED (#442, deliberate): each note's own severity word is read first
    /// (was: "Warning" before every one).
    @Test(arguments: layouts) func theTitleIsReadAsItsWholeLine(_ phone: CGSize, _ size: DynamicTypeSize) async throws {
        try await Accessible.on {
            let stage = try Stage(phone, size)
            defer { stage.close() }
            @MainActor func reads(_ words: String) async throws -> Bool {
                try await Accessible.wait(stage.live) { Accessible.headings(stage.live.window).map(\.accessibilityLabel) == [words] }
            }
            #expect(try await reads(Self.title))
            for (step, word) in zip(Self.walk, Self.said) {
                stage.played.feels = []
                try await stage.take(step)
                let line: PhoneLine = try #require(stage.line)
                #expect(PromptTitle.word(of: line) == word && line == stage.note ?? line, "\(step)")
                let isRead: Bool = try await reads(line.spoken)
                try #require(isRead, "\(word): \(Accessible.headings(stage.live.window).map(\.accessibilityLabel))")
                let first: [String: String] = ["Unverified": "Warning: ", "Unconfirmed": "Warning: ", "Unsigned": "Error: ", "Unsent": "Error: "]
                #expect(line.spoken.hasPrefix("\(first[word] ?? "")\(word) — "), "\(line.spoken)")
                try await stage.live.run()
                #expect(stage.played.feels == [OutcomeFeel(line, isConfirmation: false)].compactMap { $0 }, "\(word)")
            }
            for step in [Stage.Step.answered, .matched, .saved] { try await stage.take(step) }
            #expect(stage.status == .sent(.allow))
            #expect(try await reads(Self.title))
            #expect(Self.walk.count == Self.said.count && Set(Self.said).count == 6)
        }
    }

    // MARK: One frame

    /// Where the bar, its title and Close, the page under it and the answers on
    /// offer are.
    struct Look {
        let bar: CGRect, title: CGRect, close: CGRect, page: CGRect
        let answers: [String: CGRect]
    }

    static func look(_ live: LiveView) throws -> Look {
        let window: UIWindow = live.window
        let title: NSObject = try #require(Accessible.headings(window).first)
        let close: NSObject = try #require(Accessible.buttons(window, PendingRequestScreen.closeTitle).first)
        let page: UIScrollView = try #require(live.scrollView)
        func bars(_ view: UIView) -> [UIView] { (view is UINavigationBar ? [view] : []) + view.subviews.flatMap(bars) }
        let bar: UIView = try #require(bars(window).first)
        return Look(bar: bar.convert(bar.bounds, to: nil), title: title.accessibilityFrame, close: close.accessibilityFrame,
                    page: page.convert(page.bounds, to: nil).inset(by: page.adjustedContentInset), answers: Accessible.frames(window))
    }

    /// `look` has every frame `first` has: the title's and Close's to within a
    /// pixel (VoiceOver's own are widened to whole ones), the bar's, the page's
    /// and each answer's exactly.
    static func check(_ look: Look, _ first: Look, _ scale: CGFloat, _ name: String) throws {
        func near(_ one: CGRect, _ other: CGRect) -> Bool {
            let apart: [CGFloat] = [one.minX - other.minX, one.minY - other.minY, one.maxX - other.maxX, one.maxY - other.maxY]
            return apart.allSatisfy { abs($0) < 1 / scale + 0.01 }
        }
        #expect(near(look.title, first.title), "\(name): the title \(look.title), not \(first.title)")
        #expect(near(look.close, first.close), "\(name): Close \(look.close), not \(first.close)")
        #expect(AnswerPlacesTests.same(look.bar, first.bar), "\(name): the bar \(look.bar), not \(first.bar)")
        #expect(AnswerPlacesTests.same(look.page, first.page), "\(name): the page \(look.page), not \(first.page)")
        let places: [String: CGRect] = [
            AnswerPlacesTests.allowTitle: try #require(first.answers[AnswerPlacesTests.allowTitle]),
            AnswerPlacesTests.denyTitle: try #require(first.answers[AnswerPlacesTests.denyTitle]),
            PendingRequestScreen.againTitle(.allow, .faceID): try #require(first.answers[AnswerPlacesTests.allowTitle]),
        ]
        for (title, frame) in look.answers {
            let place: CGRect = try #require(places[title], "\(name): \(title)")
            #expect(AnswerPlacesTests.same(frame, place), "\(name): \(title) \(frame), not \(place)")
        }
    }

    static func opened(_ phone: CGSize, _ size: DynamicTypeSize) async throws -> (Stage, Look) {
        let stage = try Stage(phone, size)
        let isUp: Bool = try await Accessible.wait(stage.live) { Accessible.frames(stage.live.window).count == 2 }
        try #require(isUp)
        try await stage.live.run()
        return (stage, try look(stage.live))
    }

    /// The title's own size at each text size, drawn alone.
    static func alone(_ view: some View, _ size: DynamicTypeSize) -> CGSize {
        UIHostingController(rootView: view.environment(\.dynamicTypeSize, size)).sizeThatFits(in: CGSize(width: 4_000, height: 4_000))
    }

    /// The text size the bar draws at: the one at which the title alone is as
    /// large as it is in the bar. So nothing it can say is cut or shrunk there.
    static func barSize(_ frame: CGRect, _ scale: CGFloat) -> DynamicTypeSize? {
        DynamicTypeSize.allCases.first { size in
            let own: CGSize = alone(PromptTitle(line: nil), size)
            return abs(own.width - frame.width) < 1 + 1 / scale && abs(own.height - frame.height) < 1 + 1 / scale
        }
    }

    /// At every text size, on both iPhones: with nothing said, while an answer
    /// is under way, and with the note whose word is the longest.
    @Test func theTitleMovesNothingAtAnyTextSize() async throws {
        try await Accessible.on {
            #expect(DynamicTypeSize.allCases.count == 12)
            let longest: String = try #require(PromptTitle.everything.compactMap { $0 }.map(PromptTitle.word).max { $0.count < $1.count })
            #expect(longest == "Unconfirmed")
            var narrower = 0
            for phone in Self.phones {
                for size in DynamicTypeSize.allCases {
                    let name = "\(phone.width) \(size)"
                    let (stage, first) = try await Self.opened(phone, size)
                    defer { stage.close() }
                    let scale: CGFloat = stage.live.scale
                    let drawn: DynamicTypeSize = try #require(Self.barSize(first.title, scale), "\(name): \(first.title.size) in the bar is no size of its own")
                    for step in [Stage.Step.answered, .matched, .unconfirmed] {
                        try await stage.take(step)
                        try await stage.live.run()
                        try Self.check(try Self.look(stage.live), first, scale, "\(name) \(step)")
                    }
                    let note: PhoneLine = try #require(stage.note)
                    #expect(PromptTitle.word(of: note) == longest)
                    if Self.alone(SheetTitle(title: Self.title), drawn).width > Self.word(note, drawn).width + 10 { narrower += 1 }
                }
            }
            #expect(narrower > 0, "vacuity: a word with its glyph that needs less room than the title")
        }
    }

    /// A line's word with its glyph, as wide as it is without the room kept
    /// for the rest.
    static func word(_ line: PhoneLine, _ size: DynamicTypeSize) -> CGSize {
        alone(GlyphAndWords(isOutcome: false) {
            Image(systemName: line.severity.symbol ?? "").symbolVariant(theme.symbolVariant).fontWeight(theme.symbolWeight)
            Text(verbatim: PromptTitle.word(of: line))
        }.font(theme.sheetTitleFont).imageScale(.large), size)
    }

    /// One sheet through every note and both states under way, also looked at
    /// while each change is on its way.
    @Test(arguments: layouts) func theTitleMovesNothingWhileTheSheetIsOpen(_ phone: CGSize, _ size: DynamicTypeSize) async throws {
        try await Accessible.on {
            let (stage, first) = try await Self.opened(phone, size)
            defer { stage.close() }
            for (step, word) in zip(Self.walk, Self.said) {
                let before: RequestStatus? = stage.status
                stage.begin(step)
                // From the moment it happens, however long the change takes.
                for _ in 0..<1_000 where stage.status == before {
                    try Self.check(try Self.look(stage.live), first, stage.live.scale, "to \(word)")
                    try await stage.live.run(for: .milliseconds(2))
                }
                try #require(stage.line.map(PromptTitle.word) == word)
                for turn in 0..<14 {
                    try Self.check(try Self.look(stage.live), first, stage.live.scale, "\(word), \(turn)")
                    try await stage.live.run(for: .milliseconds(turn < 12 ? 4 : 60))
                }
            }
        }
    }

    /// At the largest text size on the small iPhone the longest word is all
    /// there in the bar: its ink covers as many columns and rows as it does
    /// drawn alone at the bar's own text size.
    @Test func theLongestWordIsWholeInTheBar() async throws {
        try await Accessible.on {
            let (stage, first) = try await Self.opened(Self.phones[0], .accessibility5)
            defer { stage.close() }
            for step in [Stage.Step.answered, .matched, .unconfirmed] { try await stage.take(step) }
            try await stage.live.run(for: .milliseconds(300))
            let scale: CGFloat = stage.live.scale
            let size: DynamicTypeSize = try #require(Self.barSize(first.title, scale))
            let ink: UInt32 = PaletteLint.SRGB(Self.theme.ink, .light).hex
            /// How many columns and rows of `picture` hold the words' ink.
            func inked(_ picture: Picture, x: Range<Int>, y: Range<Int>) -> (columns: Int, rows: Int) {
                (x.filter { x in y.contains { picture.isNear(ink, x, $0, slack: 60) } }.count, y.filter { picture.count(ink, x: x, y: $0, slack: 60) > 0 }.count)
            }
            let picture: Picture = try await stage.live.picture()
            let shown = inked(picture, x: Int(first.title.minX * scale)..<Int(first.title.maxX * scale), y: Int(first.title.minY * scale)..<Int(first.title.maxY * scale))
            @MainActor func alone(_ line: PhoneLine?) throws -> (columns: Int, rows: Int) {
                let picture: Picture = try #require(TextProbe.picture(PromptTitle(line: line).background(Self.theme.ground), width: 1_000, size: size, scale: scale))
                return inked(picture, x: 0..<picture.width, y: 0..<picture.height)
            }
            let whole = try alone(try #require(stage.line))
            #expect(abs(shown.columns - whole.columns) <= whole.columns / 30 && abs(shown.rows - whole.rows) <= 2, "\(shown), and \(whole) alone")
            let shorter = try alone(RequestStatus.pending(until: Self.now, note: .unsent).note(key: .paired))
            #expect(shorter.columns < whole.columns * 9 / 10, "vacuity: \(shorter) with a shorter word")
        }
    }

    // MARK: Its source

    static let sheetFile = PendingRequestScreenTests.sheetFile
    static let everythingShape = "static let everything: [PhoneLine?] = [nil] + ["
    static let wordShape = "static func word(of line: PhoneLine) -> String { line.text.components(separatedBy: \" — \").first ?? line.text }"
    static let titleBody = "ZStack(alignment: Alignment(horizontal: .center, vertical: .firstTextBaseline)) { "
        + "ForEach(Self.everything.indices, id: \\.self) { face(Self.everything[$0]) } .hidden() face(line) } "
        + ".contentShape(.accessibility, Rectangle()) .accessibilityElement(children: .ignore) .accessibilityLabel(line?.spoken ?? PendingRequestScreen.title) .accessibilityAddTraits(.isHeader)"
    static let faceBody = "if let line { GlyphAndWords(isOutcome: false) { if let glyph = line.severity.symbol { Image(systemName: glyph) "
        + ".symbolVariant(theme.symbolVariant) .fontWeight(theme.symbolWeight) .foregroundStyle(theme.tint(for: line.severity)) } "
        + "Text(verbatim: Self.word(of: line)) .foregroundStyle(theme.ink) } .font(theme.sheetTitleFont) .imageScale(.large) } "
        + "else { SheetTitle(title: PendingRequestScreen.title) }"
    /// AMENDED (#453, deliberate): the title is told where the pairing stands,
    /// as the note under the answers is (was: the state, the time and the
    /// biometric).
    static let barShape = "ToolbarItem(placement: .cancellationAction) { Button(PendingRequestScreen.closeTitle) { dismiss() } } "
        + "ToolbarItem(placement: .principal) { PromptTitle(line: status.flatMap { "
        + "PendingRequestScreen.titleLine($0, at: now, key: inbox.keyHealth, biometric: inbox.biometry.kind) }) } } }"
    /// What the file does: it holds one control, Close.
    static let controls = #"\b(?:Button|Menu|Link|NavigationLink|Toggle|Picker|ShareLink|GatedButton|[gG]esture|on\w*Gesture\w*|accessibilityAction\w*|contextMenu|UIControl)\b"#

    static func titleFailures(_ app: [Source]) -> [String] {
        let code: String = ReplyStructureTests.text(sheetFile, in: app)
        let flat: String = SettingsReachabilityTests.flat(code)
        var failures: [String] = [everythingShape, wordShape, barShape, "let status = inbox.status(of: id, at: now) NavigationStack {"]
            .filter { !flat.contains($0) }.map { "the sheet lost '\($0)'" }
        let title: String = String(flat[(flat.range(of: "struct PromptTitle: View {")?.lowerBound ?? flat.endIndex)...])
        if !title.contains("var body: some View { \(titleBody) }") { failures.append("the title's body — exactly as pinned") }
        failures += ReplyStructureTests.pinned("@ViewBuilder private func face(_ line: PhoneLine?) -> some View {", faceBody, in: sheetFile, app, what: "the title's face")
        failures += ReplyStructureTests.sites(#"\bPromptTitle\b"#, ["Screen/PendingRequestSheet.swift": [
            "PromptTitle(line: status.flatMap { PendingRequestScreen.titleLine($0, at: now, key: inbox.keyHealth, biometric: inbox.biometry.kind) })": 1,
            "struct PromptTitle: View {": 1,
        ]], app, rule: "one sheet's bar has it")
        failures += ReplyStructureTests.sites(controls, ["Screen/PendingRequestSheet.swift": ["Button(PendingRequestScreen.closeTitle) { dismiss() }": 1]],
                                              app.filter { $0.path == sheetFile }, rule: "the sheet's file holds one control, Close")
        return failures
    }

    @Test func theTitleIsItsLinesOwnWordAndNoControl() throws {
        let app: [Source] = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.titleFailures(app).isEmpty, "\(Self.titleFailures(app))")
        func change(_ old: String, _ new: String) -> [Source] { ReplyStructureTests.mutate(app, Self.sheetFile) { $0.replacingOccurrences(of: old, with: new) } }
        ReplyStructureTests.checkCanaries([
            ("a word of the title's own", change("Text(verbatim: Self.word(of: line))", "Text(verbatim: line.severity == .warning ? \"Problem\" : Self.word(of: line))")),
            ("the word without its glyph", change("if let glyph = line.severity.symbol {", "if let glyph = Optional<String>.none {")),
            ("the title as a button", change("            face(line)\n", "            Button(action: {}) { face(line) }\n")),
            ("a touch on the title", change("        .accessibilityAddTraits(.isHeader)\n", "        .accessibilityAddTraits(.isHeader)\n        .onTapGesture {}\n")),
            ("the title as wide as what it says", change("            ForEach(Self.everything.indices, id: \\.self) { face(Self.everything[$0]) }\n                .hidden()\n", "")),
            ("only the word read out", change("line?.spoken ?? PendingRequestScreen.title", "line.map(Self.word) ?? PendingRequestScreen.title")),
            ("the title drawn from another status", change("PromptTitle(line: status.flatMap {", "PromptTitle(line: inbox.status(of: id).flatMap {")),
            ("a second control in the bar", change("                ToolbarItem(placement: .principal) {\n",
                                                   "                ToolbarItem(placement: .primaryAction) { Menu(\"\") {} }\n                ToolbarItem(placement: .principal) {\n")),
        ], app, Self.titleFailures)
    }
}
