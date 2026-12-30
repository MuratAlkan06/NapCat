import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The sheets in the main screen's look (#413): the buttons' words, the
/// state's line, the reply's field and the sheets' one title style, as they
/// are laid out and drawn. Settings' blocks are in `SettingsBlockTests`.
@MainActor @Suite struct SheetLookTests {
    typealias Source = CloudKitStructureTests.Source

    nonisolated static let theme = ThemeID.fallback.theme
    nonisolated static let appDir = CloudKitStructureTests.appDir

    static func flat(_ file: String) throws -> String {
        let app = try CloudKitStructureTests.swiftFiles(under: appDir)
        let source = try #require(app.first { $0.path == "\(appDir)/\(file)" }, "\(file)")
        return SettingsReachabilityTests.flat(CloudKitStructureTests.codeOnly(source.text))
    }

    // MARK: The buttons

    /// Every button of the request, pairing and reply screens: its words and
    /// what it is drawn with. A reply's stands in a card, a card's padding in
    /// from either side.
    static func buttons() -> [(words: String, inCard: Bool, face: AnyView)] {
        func label(_ words: String, _ symbol: String, _ emphasis: RequestButtonStyle.Emphasis) -> (String, Bool, AnyView) {
            (words, false, AnyView(Button(action: {}) { Label(words, systemImage: symbol) }.buttonStyle(RequestButtonStyle(emphasis: emphasis))))
        }
        var all: [(String, Bool, AnyView)] = [
            label(PairingScreen.cameraTitle, PairingScreen.cameraSymbol, .accent),
            label(PairingScreen.matchTitle, PairingScreen.matchSymbol, .accent),
            label(PairingScreen.mismatchTitle, PairingScreen.cancelSymbol, .ink),
            label(PairingScreen.againTitle, PairingScreen.scanSymbol, .ink),
            (PairingScreen.settingsTitle, false,
             AnyView(Button(action: {}) { LinkOutLabel(title: PairingScreen.settingsTitle) }.buttonStyle(RequestButtonStyle(emphasis: .accent)))),
        ]
        // AMENDED (#442, deliberate): each answer with its own glyph (was: the
        // biometric's).
        // AMENDED (#446, deliberate): and Send with the biometric's, as the reply
        // screen draws it (was: its words alone).
        for kind in [BiometryKind.faceID, .touchID] {
            all += [label(PendingRequestScreen.allowTitle(kind), PendingRequestScreen.symbol(.allow), .accent),
                    label(PendingRequestScreen.denyTitle(kind), PendingRequestScreen.symbol(.deny), .ink)]
            for verdict in ApprovalWire.Verdict.allCases {
                all.append(label(PendingRequestScreen.againTitle(verdict, kind), PendingRequestScreen.symbol(verdict), .accent))
            }
            for again in [false, true] {
                let words = ReplyScreen.sendTitle(kind, again: again)
                all.append((words, true, AnyView(Button(action: {}) {
                    Label { Text(verbatim: words) } icon: { Image(systemName: kind.symbol) }
                }.buttonStyle(RequestButtonStyle(emphasis: .accent)))))
            }
        }
        return all
    }

    /// No word of a button is broken, at any of the twelve text sizes, on
    /// either iPhone; every line of it is centered, over or beside its glyph,
    /// within the button's padding; and none of it is cut.
    /// AMENDED (#446, deliberate): in the button's middle where the glyph has a
    /// line of its own, a card's button too, which has a glyph now; beside a glyph
    /// the two are in the middle together, as the next test has it (was: a card's
    /// button's words in the middle at every size).
    @Test(arguments: DynamicTypeSize.allCases) func theButtonsWordsAreWholeAndCentered(_ size: DynamicTypeSize) throws {
        #expect(DynamicTypeSize.allCases.count == 12 && Self.buttons().count == 17)
        for (words, inCard, face) in Self.buttons() {
            for sheet in AlertRowTests.widths {
                let width: CGFloat = inCard ? sheet - 2 * Self.theme.rowPadding : sheet
                let text = try #require(TextProbe.read(face, width: width, size: size).last)
                #expect(text.broken(in: words).isEmpty, "\(width) \(words): \(text.broken(in: words))")
                #expect(text.lines.flatMap { $0 }.max() ?? 0 >= words.utf16.count - 1, "\(width) \(words): cut")
                let middles: [CGFloat] = text.middles(in: words)
                #expect(middles.allSatisfy { abs($0 - (middles.first ?? 0)) <= 2 }, "\(width) \(words): \(middles)")
                #expect(text.frame.minX >= Self.theme.rowPadding - 1 && text.frame.maxX <= width - Self.theme.rowPadding + 1, "\(width) \(words): \(text.frame)")
                if size.isAccessibilitySize {
                    #expect(middles.allSatisfy { abs($0 - width / 2) <= 2 }, "\(width) \(words): \(middles) of \(width)")
                }
            }
        }
    }

    /// The glyph and the words together are in the button's middle too, as
    /// drawn, whether they are beside each other or not.
    @Test(arguments: [DynamicTypeSize.large, .xxxLarge, .accessibility5]) func theButtonsFacesAreCentered(_ size: DynamicTypeSize) throws {
        for (words, inCard, face) in Self.buttons() {
            let width: CGFloat = inCard ? 311 : 343
            let picture = try #require(TextProbe.picture(face, width: width, size: size, scale: 2))
            let inside: Range<Int> = 12..<(picture.width - 12)
            let inks: [UInt32] = [Self.theme.accent, Self.theme.ink].map { PaletteLint.SRGB($0, .light).hex }
            let inked: [Int] = inside.filter { x in
                (16..<(picture.height - 20)).contains { y in inks.contains { picture.isNear($0, x, y, slack: 60) } }
            }
            let (first, last): (Int, Int) = (try #require(inked.first), try #require(inked.last))
            #expect(abs((first + last) / 2 - picture.width / 2) <= 8, "\(words): \(first) to \(last) of \(picture.width)")
        }
    }

    /// A button's words are the body's size: as tall as the body's own, and
    /// taller than the small labels they were.
    @Test func theButtonsWordsAreTheBodysSize() throws {
        func height(_ view: some View) throws -> CGFloat { try #require(TextProbe.read(view, width: 343, size: .large).last).frame.height }
        let face = try height(Button(action: {}) { Text(verbatim: "Deny") }.buttonStyle(RequestButtonStyle(emphasis: .ink)))
        let body = try height(Text(verbatim: "Deny").font(.system(.body, design: .monospaced, weight: .bold)))
        #expect(abs(face - body) <= 0.5)
        #expect(face > (try height(Text(verbatim: "Deny").font(Self.theme.metaFont))))
    }

    /// Allow and Deny are one face in two inks: of the same size, the same
    /// but for the words and their color.
    @Test func allowAndDenyAreAlike() throws {
        for size in [DynamicTypeSize.large, .accessibility3] {
            func face(_ emphasis: RequestButtonStyle.Emphasis) throws -> Picture {
                try #require(TextProbe.picture(Button(action: {}) { Label("Same words", systemImage: "faceid") }.buttonStyle(RequestButtonStyle(emphasis: emphasis)),
                                               width: 343, size: size, scale: 2))
            }
            let (allow, deny): (Picture, Picture) = (try face(.accent), try face(.ink))
            #expect(allow.width == deny.width && allow.height == deny.height)
            let accent = PaletteLint.SRGB(Self.theme.accent, .light).hex, ink = PaletteLint.SRGB(Self.theme.ink, .light).hex
            func rows(_ picture: Picture, _ hex: UInt32) -> [Int] { (16..<(picture.height - 20)).filter { picture.count(hex, x: 12..<(picture.width - 12), y: $0, slack: 40) > 0 } }
            #expect(rows(allow, accent).first == rows(deny, ink).first && rows(allow, accent).last == rows(deny, ink).last, "\(size)")
        }
    }

    /// The two answers as the screen holds them, with the words they have.
    /// AMENDED (#442, deliberate): and each with its own glyph (was: the
    /// biometric's).
    @ViewBuilder static func answers(_ kind: BiometryKind) -> some View {
        Button(action: {}) { Label(PendingRequestScreen.allowTitle(kind), systemImage: PendingRequestScreen.symbol(.allow)) }
            .buttonStyle(RequestButtonStyle(emphasis: .accent))
        Button(action: {}) { Label(PendingRequestScreen.denyTitle(kind), systemImage: PendingRequestScreen.symbol(.deny)) }
            .buttonStyle(RequestButtonStyle(emphasis: .ink))
    }

    /// Each framed block that spans `x`, from its top edge to its bottom one.
    static func blocks(in picture: Picture, x: Range<Int>, scale: Int) -> [ClosedRange<Int>] {
        let ink: UInt32 = PaletteLint.SRGB(theme.hairline, .light).hex
        let across: Int = x.count - Int(theme.hardShadow) * scale - 4
        let edges: [Int] = (0..<picture.height).filter { picture.count(ink, x: x, y: $0, slack: 6) >= across }
        let tops: [Int] = edges.filter { !edges.contains($0 - 1) }
        return stride(from: 0, to: tops.count - 1, by: 2).map { tops[$0]...tops[$0 + 1] }
    }

    /// Allow and Deny are of one height with their own words too, where one's
    /// take a line more: with Face ID and with Touch ID, at every text size,
    /// on either iPhone. Each is as tall as the taller needs to be.
    @Test func allowAndDenyAreOfOneHeight() async throws {
        let scale = 2
        var uneven: [(kind: BiometryKind, width: CGFloat, size: DynamicTypeSize)] = []
        for kind in [BiometryKind.faceID, .touchID] {
            for width in AlertRowTests.widths {
                for size in DynamicTypeSize.allCases {
                    func heights(_ view: some View) throws -> [Int] {
                        let picture = try #require(TextProbe.picture(view, width: width, size: size, scale: CGFloat(scale)))
                        return Self.blocks(in: picture, x: 0..<(Int(width) * scale), scale: scale).map(\.count)
                    }
                    let name = "\(kind) \(width) \(size)"
                    let own = try heights(VStack(spacing: Self.theme.rowGap) { Self.answers(kind) })
                    let even = try heights(EvenHeights(spacing: Self.theme.rowGap) { Self.answers(kind) })
                    try #require(own.count == 2 && even.count == 2, "\(name): \(own) \(even)")
                    #expect(even[0] == even[1] && abs(even[0] - (own.max() ?? 0)) <= 1, "\(name): \(even), of \(own)")
                    if abs(own[0] - own[1]) > 2 * scale { uneven.append((kind, width, size)) }
                }
            }
        }
        #expect(uneven.contains { $0 == (.faceID, 388, .accessibility2) } && uneven.contains { $0.kind == .touchID }, "vacuity: \(uneven)")
        // The screen's own two, there and at the default size.
        for (kind, width, size) in uneven + [(.faceID, 343, .large), (.touchID, 388, .large)] {
            let live = try LiveView(Self.request(.pending(until: OutcomeFeelTests.now.addingTimeInterval(400), note: nil), .available(kind)),
                                    size: CGSize(width: width + 2 * Self.theme.margin, height: 2400), text: size)
            defer { live.close() }
            let picture = try await live.picture(after: .milliseconds(300))
            let scale = Int(live.scale), left = Int(Self.theme.margin) * scale
            let blocks = Self.blocks(in: picture, x: left..<(left + Int(width) * scale), scale: scale)
            try #require(blocks.count == 3, "the card, Allow and Deny at \(kind) \(width) \(size): \(blocks)")
            #expect(abs(blocks[1].count - blocks[2].count) <= 1, "\(kind) \(width) \(size): \(blocks)")
            let accent: UInt32 = PaletteLint.SRGB(Self.theme.accent, .light).hex
            func holds(_ rows: ClosedRange<Int>) -> Bool { rows.contains { picture.count(accent, x: left..<(left + Int(width) * scale), y: $0, slack: 6) > 0 } }
            #expect(holds(blocks[1]) && !holds(blocks[2]), "Allow, in the accent, stands over Deny")
        }
    }

    // MARK: The state's line

    static func request(_ status: RequestStatus, _ biometry: BiometricAvailability = OutcomeFeelTests.faceID, _ key: PhoneKeyring.Health = .paired,
                        readOnly: Bool = false, waiting: Int = 0, terms: TouchTerms = Accessible.terms, allow: @escaping () -> Void = {},
                        deny: @escaping () -> Void = {}) -> some View {
        let decoded = ApprovalDecodedCommand.decode(toolName: "Bash", inputPreview: #"{"command":"git status"}"#, projectLabel: "napcat")!
        return PendingRequestScreen(request: ReceiverScreenTests.waiting("Bash", project: "napcat", minutesAgo: 1), decoded: decoded, status: status,
                                    now: OutcomeFeelTests.now, biometry: biometry, key: key, readOnly: readOnly, waiting: waiting,
                                    terms: terms, allow: allow, deny: deny)
    }

    /// Why no answer is offered is drawn as the state over it, in the ink at
    /// the body's size with the larger glyph; what is said of answers on
    /// offer stays the quiet line it was.
    @Test func whyThereAreNoAnswersIsDrawnAsTheState() async throws {
        let pending = RequestStatus.pending(until: OutcomeFeelTests.now.addingTimeInterval(400), note: nil)
        let keys: [PhoneKeyring.Health] = [.unpaired(.neverPaired), .unpaired(.enrollmentChanged), .unpaired(.unreadable), .unpaired(.pairAgain)]
        var cases: [(BiometricAvailability, PhoneKeyring.Health, Bool)] = keys.map { (OutcomeFeelTests.faceID, $0, false) }
        cases += [(.unavailable(.faceID), .paired, false), (.unavailable(.touchID), .paired, false), (.unavailable(nil), .paired, false),
                  (OutcomeFeelTests.faceID, .paired, true), (OutcomeFeelTests.faceID, .enrollmentChanged, false)]
        func lineHeight(_ font: Font) throws -> CGFloat { try #require(TextProbe.read(Text(verbatim: "Ag").font(font), width: 343, size: .large).last).frame.height }
        let (body, quiet) = (try lineHeight(Self.theme.bodyFont), try lineHeight(Self.theme.detailFont))
        #expect(body > quiet + 1)
        for (biometry, key, readOnly) in cases {
            let offer = PendingRequestScreen.offer(for: pending, biometry: biometry, key: key, readOnly: readOnly)
            let caption = try #require(offer.caption)
            #expect((offer.answers != nil) == (key == .enrollmentChanged))
            let texts = try await TextProbe.live(Self.request(pending, biometry, key, readOnly: readOnly), size: CGSize(width: 375, height: 1400))
            func height(_ line: PhoneLine) throws -> CGFloat {
                let text = try #require(texts.first { ($0.lines.flatMap { $0 }.max() ?? 0) + 1 == line.text.utf16.count }, "\(line.text)")
                return try #require(text.places.first?.values.map(\.height).max())
            }
            #expect(abs(try height(pending.line(at: OutcomeFeelTests.now, biometric: biometry.kind)) - body) <= 1, "the state")
            #expect(abs(try height(caption) - (offer.answers == nil ? body : quiet)) <= 1, "\(caption.text)")
        }
    }

    /// Every line that says how a request, a pairing or a reply stands or
    /// ended, with the glyph of a good one.
    static func outcomes() -> [(line: PhoneLine, good: String?)] {
        let now = ReceiverScreenTests.ageStart
        let statuses: [RequestStatus] = [.pending(until: now.addingTimeInterval(500), note: nil), .pending(until: now.addingTimeInterval(20), note: nil),
                                         .confirming(.allow), .sending(.deny), .sent(.allow), .sent(.deny), .answered, .expired, .withdrawn]
        let notes: [RequestNote] = [.notConfirmed, .unsigned, .unsent, .unconfirmed(.allow), .unconfirmed(.deny)]
        var all: [(PhoneLine, String?)] = statuses.map { ($0.line(at: now), PendingRequestScreen.confirmationSymbol($0)) }
        all += notes.compactMap { RequestStatus.pending(until: now, note: $0).note(key: .paired) }.map { ($0, nil) }
        all += PairingCeremony.Failure.allCases.map { (PairingScreen.failureLine($0), nil) }
        all += ReplyWrite.allCases.compactMap { write in ReplyScreen.writeLine(write).map { ($0, ReplyScreen.confirmationSymbol(write)) } }
        all += ReplyStatusWord.allCases.map { (ReplyScreen.statusLine($0), ReplyScreen.confirmationSymbol($0)) }
        all += [(ReplyScreen.frozenLine, nil), (ReplyScreen.lastMinuteLine, nil), (ReplyScreen.timeOverLine, nil), (ReplyScreen.draftUnsentLine, nil)]
        return all
    }

    /// Its words are in the ink at the body's size. Its glyph alone tells a
    /// good end from another, as before: the accent is on Sent and Delivered
    /// and on nothing else; a warning has the warning's color, an error the
    /// error's.
    @Test(arguments: PaletteLint.schemes) func theStatesLineClaimsNoMoreThanItsGlyph(_ scheme: ColorScheme) throws {
        func hex(_ color: Color) -> UInt32 { PaletteLint.SRGB(color, scheme).hex }
        #expect(Self.outcomes().filter { $0.good != nil }.map(\.line.text) == ["Sent — Allow is saved; your Mac hasn't confirmed it",
                                                                              "Sent — Deny is saved; your Mac hasn't confirmed it", "Sent", "Delivered"])
        for (line, good) in Self.outcomes() {
            let view = CaptionLine(line: line, confirmation: good).outcomeLines().frame(maxWidth: .infinity, alignment: .leading).background(Self.theme.ground)
            let picture = try #require(TextProbe.picture(view, width: 343, scheme: scheme, scale: 2))
            func count(_ color: Color) -> Int { (0..<picture.height).reduce(0) { $0 + picture.count(hex(color), x: 0..<picture.width, y: $1, slack: 6) } }
            #expect(count(Self.theme.ink) > 60, "\(line.text): in the ink")
            #expect((count(Self.theme.accent) > 40) == (good != nil) && (good != nil || count(Self.theme.accent) < 5), "\(line.text): the accent")
            #expect((count(Self.theme.warning) > 40) == (line.severity == .warning), "\(line.text): the warning's")
            #expect((count(Self.theme.error) > 40) == (line.severity == .error), "\(line.text): the error's")
        }
    }

    /// No word of a state is broken by its larger glyph, at any text size, on
    /// either sheet's width or in a reply's card.
    @Test(arguments: DynamicTypeSize.allCases) func theStatesWordsAreWhole(_ size: DynamicTypeSize) throws {
        for (line, good) in Self.outcomes() {
            // #446: the last minute's line stands in a card too.
            let isInCard: Bool = ReplyWrite.allCases.compactMap(ReplyScreen.writeLine).contains(line)
                || [ReplyScreen.lastMinuteLine, ReplyScreen.timeOverLine, ReplyScreen.draftUnsentLine].contains(line)
            for width in AlertRowTests.widths + (isInCard ? [311] : []) {
                let view = CaptionLine(line: line, confirmation: good).outcomeLines()
                let text = try #require(TextProbe.read(view, width: width, size: size).last)
                #expect(text.broken(in: line.text).isEmpty, "\(width) \(line.text): \(text.broken(in: line.text))")
                #expect(text.frame.maxX <= width + 1, "\(width) \(line.text)")
            }
        }
    }

    /// Larger than a quiet line, words and glyph; and quiet again where a
    /// screen says so.
    @Test func theStatesLineIsLargerThanAQuietOne() throws {
        let line = ReplyScreen.frozenLine
        func words(_ view: some View) throws -> CGFloat {
            let text = try #require(TextProbe.read(view, width: 2000, size: .large).last)
            return text.frame.height
        }
        func glyph(_ view: some View) throws -> Int {
            let picture = try #require(TextProbe.picture(view.background(Self.theme.ground), width: 2000, scale: 2))
            return picture.rows(holding: PaletteLint.SRGB(Self.theme.warning, .light).hex, slack: 40).count
        }
        let quiet = CaptionLine(line: line), state = CaptionLine(line: line).outcomeLines()
        #expect(try words(state) > words(quiet) && glyph(state) >= glyph(quiet) + 4)
        #expect(abs(try words(state) - words(Text(verbatim: line.text).font(Self.theme.bodyFont))) <= 0.5, "the body's size")
        #expect(try words(CaptionLine(line: line).outcomeLines(false).outcomeLines()) == words(quiet))
    }

    /// The request's card starts higher by more than the name over its
    /// command has grown, at every text size: no less of a command is in
    /// view than there was.
    @Test(arguments: DynamicTypeSize.allCases) func theCommandStartsNoLower(_ size: DynamicTypeSize) throws {
        func height(_ font: Font) throws -> Int { try #require(TextProbe.picture(Text(PendingRequestScreen.inputHeader).font(font), width: 343, size: size)).height }
        let was: CGFloat = Self.theme.rowGap + CGFloat(try height(.system(.footnote, design: .monospaced, weight: .bold)))
        #expect(Self.theme.innerGap + CGFloat(try height(Self.theme.shelfFont)) <= was)
        #expect(try Self.flat("Screen/PendingRequestScreen.swift").contains(".padding(.top, theme.innerGap) .padding(.bottom, theme.rowGap) } .onGeometryChange("))
        #expect(abs(PendingRequestScreen.inputShare * 3 - 1) < 0.001, "the command's box has its share of the screen")
    }

    /// The sheets keep their full height: none asks for a smaller one.
    @Test func noSheetIsShorter() throws {
        for source in try CloudKitStructureTests.swiftFiles(under: Self.appDir) {
            #expect(!CloudKitStructureTests.hits(#"\bpresentationDetents\b"#, in: CloudKitStructureTests.codeOnly(source.text)), "\(source.path)")
        }
    }

    // MARK: The reply's field

    /// The reply's text stands as far from its field's border as a card's
    /// own, and none of it is left out.
    @Test func theReplysTextHasRoomToTheBorder() {
        let view = UITextView(frame: CGRect(x: 0, y: 0, width: 300, height: 88))
        #expect(view.caretRect(for: view.beginningOfDocument).minX < 8, "vacuity: the system's own room")
        ReplyTextInput.configure(view)
        #expect(view.textContainerInset == UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16) && view.textContainer.lineFragmentPadding == 0)
        #expect(Self.theme.rowPadding == 16 && Self.theme.innerGap == 8)
        #expect(view.textContainer.maximumNumberOfLines == 0 && view.isScrollEnabled)
        view.text = String(repeating: "word ", count: 60)
        view.layoutIfNeeded()
        #expect(view.caretRect(for: view.beginningOfDocument).minX >= 15)
    }

    // MARK: Names and titles

    /// What is drawn as a section's name on each screen, in the main
    /// screen's font, as written; and each sheet's title, in one style.
    /// AMENDED (#422, deliberate): the middle of the prompt sheet's bar is
    /// `PromptTitle`, which draws the title through `SheetTitle` (was:
    /// `SheetTitle` itself); `PromptTitleTests` pins the rest of it.
    static func nameFailures(_ app: [Source]) -> [String] {
        func code(_ file: String) -> String { SettingsReachabilityTests.flat(CloudKitStructureTests.codeOnly(app.first { $0.path == "\(appDir)/\(file)" }?.text ?? "")) }
        var failures: [String] = app.filter { CloudKitStructureTests.hits(#"\.uppercase\b"#, in: CloudKitStructureTests.codeOnly($0.text)) }
            .map { "\($0.path) sets a name in capitals" }
        let shapes: [(String, String)] = [
            ("Screen/PendingRequestScreen.swift", "Text(Self.inputHeader) .font(theme.shelfFont) .foregroundStyle(theme.inkSecondary)"),
            ("Screen/PairingScreen.swift", "Text(Self.codeHeader) .font(theme.shelfFont) .foregroundStyle(theme.inkSecondary)"),
            ("Screen/ReplyScreen.swift", "Text(verbatim: words) .font(theme.shelfFont) .foregroundStyle(theme.inkSecondary)"),
            ("Settings/SettingsScreen.swift", "private func header(_ text: String) -> some View { Shelf(name: text, holdsCat: false) .textCase(nil) "
                + ".besideBlock(.top, in: theme) }"),
            ("Screen/SheetTitle.swift", "Text(verbatim: title) .font(theme.sheetTitleFont) .foregroundStyle(theme.ink) .accessibilityAddTraits(.isHeader) "
                + ".accessibilityRemoveTraits(.isStaticText)"),
            ("Settings/SettingsScreen.swift", "ToolbarItem(placement: .principal) { SheetTitle(title: Self.title) }"),
            ("Screen/PendingRequestSheet.swift", "ToolbarItem(placement: .principal) { PromptTitle(line: "),
            ("Screen/PendingRequestSheet.swift", ".font(theme.sheetTitleFont) .imageScale(.large) } else { SheetTitle(title: PendingRequestScreen.title) }"),
            ("Screen/PairingScreen.swift", "ToolbarItem(placement: .principal) { SheetTitle(title: PairingScreen.title) }"),
        ]
        failures += shapes.filter { !code($0.0).contains($0.1) }.map { "\($0.0) lost '\($0.1)'" }
        return failures
    }

    @Test func theNamesAndTheTitlesAreTheMainScreens() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: Self.appDir)
        #expect(Self.nameFailures(app).isEmpty, "\(Self.nameFailures(app))")
        for (file, old, new) in [("Screen/PairingScreen.swift", ".font(theme.shelfFont)\n", ".font(theme.shelfFont)\n                .textCase(.uppercase)\n"),
                                 ("Settings/SettingsScreen.swift", "Shelf(name: text, holdsCat: false)", "Text(text)"),
                                 ("Screen/SheetTitle.swift", "theme.sheetTitleFont", "theme.metaFont"),
                                 ("Screen/PendingRequestSheet.swift", "SheetTitle(title: PendingRequestScreen.title)", "Text(PendingRequestScreen.title)")] {
            let mutant: [Source] = app.map { $0.path == "\(Self.appDir)/\(file)" ? ($0.path, $0.text.replacingOccurrences(of: old, with: new)) : $0 }
            #expect(mutant.map(\.text) != app.map(\.text), "a mutation did not apply")
            #expect(!Self.nameFailures(mutant).isEmpty, "\(file)")
        }
    }
}
