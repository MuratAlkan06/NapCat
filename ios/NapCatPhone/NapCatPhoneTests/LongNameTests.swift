import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing

/// A project's name that is longer than a line, in an alert's row and on a
/// waiting prompt's card, as they are laid out and drawn: where it breaks,
/// how large it stays, and that nothing is drawn that is not in it.
@MainActor @Suite struct LongNameTests {
    /// The letters' height of `font` at a text size.
    static func letterHeight(_ font: Font, _ size: DynamicTypeSize) throws -> CGFloat {
        try #require(TextProbe.read(Text(verbatim: "Ag").font(font), width: 2000, size: size).last).letterHeight
    }

    /// A named sentence, as the Mac writes it.
    nonisolated static func body(_ name: String) -> String { AlertProjectTests.body(name) }

    /// The drawn text that holds `name`, with the string it draws, in a row
    /// and on a card.
    static func drawings(_ name: String, width: CGFloat, size: DynamicTypeSize) throws -> [(place: String, font: Font, string: String, text: TextProbe.Drawn)] {
        let sentence: String = AlertSentence.breakable(AlertSentence.drawn(body(name)))
        let label: String = AlertSentence.breakable(name)
        let row = try AlertRowTests.read(body(name), width: width, size: size).sentence
        let last: Int = label.utf16.count - 1
        let card = try #require(TextProbe.read(AlertRowTests.card(project: name), width: width, size: size)
            .last { $0.lines.flatMap { $0 }.max() == last }, "\(name) is whole on the card")
        return [("the row", AlertRowTests.theme.bodyFont, sentence, row), ("the card", AlertRowTests.theme.projectFont, label, card)]
    }

    // MARK: A break after an underscore

    /// `|` stands for a break point: directly after an underscore that an
    /// ASCII letter or digit follows, and nowhere else.
    @Test func aBreakPointFollowsAnUnderscoreBeforeALetterOrDigit() {
        let rows: [String] = [
            "", "_", "garden", "claude_|code_|helpers", "release_|2026", "_|private", "a__|b", "A_|B_|9", "a_|b_",
            "a_", "a_ b", "a_-b", "a_.b", "a_(b)", "a_&b", "a_,b", "a_+b", "a_\u{A0}b", "a_\nb", "a_\u{E9}", "a_\u{301}b",
            "in \u{201C}notes_\u{201D} after", "in \u{201C}my_|notes_\u{201D} — 12\u{A0}min", "in \u{201C}_|x\u{201D}",
        ]
        for row in rows {
            let text: String = row.replacingOccurrences(of: "|", with: "")
            let drawn: String = AlertSentence.breakable(text)
            #expect(Array(drawn.utf8) == Array(row.replacingOccurrences(of: "|", with: "\u{200B}").utf8), "\(row)")
        }
    }

    /// Read back, the drawn string is the Mac's text, byte for byte.
    @Test func theDrawnStringReadBackIsTheMacsText() {
        let names: [String] = AlertProjectTests.labels + AlertSentenceTests.names
        let texts: [String] = AlertSentenceTests.bodies.map(\.body) + names + names.map(Self.body)
        for text in texts {
            let drawn: String = AlertSentence.breakable(AlertSentence.drawn(text))
            let back: String = drawn.replacingOccurrences(of: "\u{200B}", with: "").replacingOccurrences(of: "\u{A0}", with: " ")
            #expect(Array(back.utf8) == Array(text.utf8), "\(text)")
        }
        #expect(texts.contains { AlertSentence.breakable($0) != $0 }, "vacuity")
    }

    /// A name whose parts fit stands at the owner's text size, whole but for
    /// its underscores, in a row and on the card.
    @Test(arguments: DynamicTypeSize.allCases) func aNameWithUnderscoresStaysLarge(_ size: DynamicTypeSize) throws {
        for width in AlertRowTests.widths {
            for (place, font, string, text) in try Self.drawings("claude_code_helpers", width: width, size: size) {
                #expect(text.broken(in: string).isEmpty, "\(place) \(width): \(text.broken(in: string))")
                let wanted: CGFloat = try Self.letterHeight(font, size)
                #expect(abs(text.letterHeight - wanted) <= 0.5, "\(place) \(width): \(text.letterHeight), not \(wanted)")
                if size == .accessibility5 { #expect(text.lines.count > 2, "\(place) \(width)") }
            }
        }
    }

    // MARK: A name with no place to break

    /// Names of 19 to 64 characters, and one as wide as a name can be.
    nonisolated static let pieces: [String] = [19, 28, 31, 39, 64].map { String(AlertRowTests.onePiece.prefix($0)) } + [String(repeating: "W", count: 64)]

    /// At every text size, on both iPhones, in a row and on the card: it
    /// stands at the owner's size or, where that is larger, at the third
    /// accessibility size at least; all of it is there; and nothing is wider
    /// than its place. On the card, below the accessibility sizes, one that
    /// stands on one line may be smaller (the next test).
    @Test(arguments: DynamicTypeSize.allCases) func aNameInOnePieceIsNeverSmall(_ size: DynamicTypeSize) throws {
        for width in AlertRowTests.widths {
            for name in Self.pieces {
                for (place, font, string, text) in try Self.drawings(name, width: width, size: size) {
                    let what = "\(place) \(width), \(name.count) characters"
                    let mayBeSmaller: Bool = place == "the card" && !size.isAccessibilitySize && text.lines.count == 1
                    let floor: CGFloat = try Self.letterHeight(font, mayBeSmaller ? .xSmall : min(size, .accessibility3))
                    let most: CGFloat = try Self.letterHeight(font, size)
                    #expect(text.letterHeight >= floor - 0.5 && text.letterHeight <= most + 0.5, "\(what): \(text.letterHeight), not \(floor) to \(most)")
                    if name.count == 64 { #expect(abs(text.letterHeight - floor) <= 0.5 && text.lines.count > 1, "\(what): \(text.letterHeight)") }
                    let there: Set<Int> = Set(text.lines.flatMap { $0 })
                    let units: [UInt16] = Array(string.utf16)
                    #expect(units.indices.allSatisfy { there.contains($0) || units[$0] == 0x20 }, "\(what): cut")
                    #expect(text.frame.minX >= -1 && text.frame.maxX <= width + 1, "\(what): \(text.frame)")
                }
                guard name.count == 64 else { continue }
                for view in [AnyView(AlertRow(alert: PhoneAlert(body: Self.body(name), lane: .session, firedAt: .now), time: AlertRowTests.time)),
                             AnyView(AlertRowTests.card(project: name))] {
                    #expect(try #require(TextProbe.picture(view, width: width, size: size)).width == Int(width), "\(width) \(name)")
                }
            }
        }
    }

    /// Below the accessibility sizes, on the card: a name that fits a line at
    /// a smaller one of the sizes tried stands whole on that line, at the
    /// largest that holds it. One that fits at none wraps at the owner's.
    @Test(arguments: DynamicTypeSize.allCases.filter { !$0.isAccessibilitySize })
    func aNameThatFitsALineSmallerIsNotBrokenOnTheCard(_ size: DynamicTypeSize) throws {
        let font: Font = AlertRowTests.theme.projectFont
        let sizes: [DynamicTypeSize] = [size] + [.xxxLarge, .large, .xSmall].filter { $0 < size }
        let station = "WeatherStationDashboard"
        for width in AlertRowTests.widths {
            // The name's place, from its beginning to where the line of the
            // tool and the age ends.
            let short = TextProbe.read(AlertRowTests.card("B", project: "a"), width: width, size: size)
            try #require(short.count >= 3 && short[1].lines.count == 1 && abs(short[0].frame.midY - short[1].frame.midY) <= 4)
            let place: CGFloat = short[1].frame.maxX - short[short.count - 1].frame.minX
            var (smaller, broken) = (0, 0)
            for name in [station] + (12...40).map({ String(AlertRowTests.onePiece.prefix($0)) }) {
                let wide: [CGFloat] = try sizes.map {
                    try #require(TextProbe.read(Text(verbatim: name).font(font).fixedSize(), width: 2000, size: $0).last).frame.width
                }
                // Too near to tell.
                if wide.contains(where: { abs($0 - place) < 1 }) { continue }
                let holds: DynamicTypeSize? = zip(sizes, wide).first { $0.1 < place }?.0
                let card = try #require(try Self.drawings(name, width: width, size: size).last)
                let wanted: CGFloat = try Self.letterHeight(font, holds ?? size)
                let what = "\(width) \(name): \(card.text.lines.count) lines, \(card.text.letterHeight), not \(wanted)"
                #expect((card.text.lines.count == 1) == (holds != nil) && abs(card.text.letterHeight - wanted) <= 0.5, "\(what)")
                if name == station && width == 343 && size == .large { #expect(holds == .xSmall, "\(wide) in \(place)") }
                if holds == nil { broken += 1 } else if holds != size { smaller += 1 }
            }
            #expect(broken > 0 && (smaller > 0 || size == .xSmall), "vacuity: \(smaller) smaller, \(broken) broken")
        }
    }

    /// That size is at least twice the default setting's, for both, and no
    /// smaller one is.
    @Test func theSmallestSizeIsTwiceTheDefault() throws {
        for font in [AlertRowTests.theme.bodyFont, AlertRowTests.theme.projectFont] {
            let plain: CGFloat = try Self.letterHeight(font, .large)
            #expect(try Self.letterHeight(font, .smallestWithAName) >= 2 * plain)
            #expect(try Self.letterHeight(font, .accessibility2) < 2 * plain)
        }
    }

    // MARK: No hyphen that is not in the name

    /// Where it wraps, each character of the string is drawn once and in its
    /// order: a hyphen the system adds would be drawn at the place of the
    /// character before it. The same text in the system's language has one,
    /// so the read-back sees it.
    @Test(arguments: [DynamicTypeSize.large, .xxxLarge, .accessibility5]) func noHyphenIsDrawnThatIsNotInTheName(_ size: DynamicTypeSize) throws {
        for width in AlertRowTests.widths {
            for name in Self.pieces + [AlertProjectTests.longest, "claude_code_helpers", "ab-compatibility-system", "internationalization"] {
                for (place, _, _, text) in try Self.drawings(name, width: width, size: size) {
                    let drawn: [Int] = text.lines.flatMap { $0 }
                    #expect(Set(drawn).count == drawn.count && drawn == drawn.sorted(), "\(place) \(width) \(name): \(text.lines)")
                }
            }
            let plain = try #require(TextProbe.read(Text(verbatim: Self.pieces[4]).font(AlertRowTests.theme.bodyFont), width: 200, size: size).last)
            let drawn: [Int] = plain.lines.flatMap { $0 }
            #expect(Set(drawn).count < drawn.count, "the system no longer hyphenates here: the read-back is unproven")
        }
    }

    // MARK: The source

    typealias Source = CloudKitStructureTests.Source
    static let rowFile = "Screen/AlertRow.swift"
    static let screenFile = "Screen/ReceiverScreen.swift"

    /// The two drawings, each whole: plain text, set in no language.
    static let shapes: [(file: String, shape: String)] = [
        (rowFile, "private var drawnBody: String { AlertSentence.breakable(AlertSentence.drawn(alert.body)) } "
            + "private var sentence: some View { Text(verbatim: drawnBody) .unhyphenated() .font(theme.bodyFont) "
            + ".foregroundStyle(theme.ink) .fixedSize(horizontal: false, vertical: true) }"),
        (screenFile, "private var drawnProject: String { AlertSentence.breakable(request.projectLabel) } "
            + "@ViewBuilder private var project: some View { if !request.projectLabel.isEmpty { "
            + "WholeWords(text: drawnProject, font: theme.projectFont, smallest: .smallestWithAName) { Text(verbatim: drawnProject) .unhyphenated() "
            + ".font(theme.projectFont) .fixedSize(horizontal: false, vertical: true) } } }"),
        ("Screen/WholeWords.swift", "func unhyphenated() -> Text { typesettingLanguage(Locale.Language(identifier: \"zxx\")) }"),
    ]
    /// The drawn strings, where they are made and drawn: in no label,
    /// comparison or reader.
    static let drawnSites: [(pattern: String, allowed: [String: Int])] = [
        (#"\bdrawnBody\b"#, CloudKitStructureTests.appSites([rowFile: [
            "WholeWords(text: drawnBody, font: theme.bodyFont, smallest: .smallestWithAName) {": 1,
            "private var drawnBody: String { AlertSentence.breakable(AlertSentence.drawn(alert.body)) }": 1, "Text(verbatim: drawnBody)": 1]])),
        (#"\bdrawnProject\b"#, CloudKitStructureTests.appSites([screenFile: [
            "WholeWords(text: drawnProject, font: theme.projectFont, smallest: .smallestWithAName) {": 1,
            "private var drawnProject: String { AlertSentence.breakable(request.projectLabel) }": 1, "Text(verbatim: drawnProject)": 1]])),
        (#"\b(?:drawn|breakable)\s*\("#, CloudKitStructureTests.appSites([
            rowFile: ["private var drawnBody: String { AlertSentence.breakable(AlertSentence.drawn(alert.body)) }": 2],
            screenFile: ["private var drawnProject: String { AlertSentence.breakable(request.projectLabel) }": 1],
            "Model/AlertSentence.swift": ["static func drawn(_ body: String) -> String {": 1, "static func breakable(_ text: String) -> String {": 1]])),
        // One constant spells the character; the request screen has its own.
        (#"(?i)200B|\b8203\b|\x{200B}"#, CloudKitStructureTests.appSites([
            "Model/AlertSentence.swift": [#"static let breakPoint: Character = "\u{200B}""#: 1],
            "Screen/VisibleWhitespace.swift": [#"static let wrapPoint = "\u{200B}""#: 1]])),
        (#"\bbreakPoint\b"#, CloudKitStructureTests.appSites([
            "Model/AlertSentence.swift": [#"static let breakPoint: Character = "\u{200B}""#: 1,
                "if afterUnderscore && character.isASCII && (character.isLetter || character.isNumber) { line.append(breakPoint) }": 1],
            "Screen/WholeWords.swift": [#"if character == " " || character == "\n" || character == AlertSentence.breakPoint { end(); continue }"#: 1]])),
        // The two views that draw a name are each built at one place.
        (#"\bWaitingCard\s*(?:\.\s*init\s*)?\("#, CloudKitStructureTests.appSites([
            screenFile: ["Button { open(request) } label: { WaitingCard(request: request, now: context.date) }": 1]])),
        (#"\bAlertRow\s*(?:\.\s*init\s*)?\("#, CloudKitStructureTests.appSites([
            "Screen/AlertDays.swift": ["AlertRow(alert: alert, time: day.time(of: alert, now: now, calendar: clock.calendar))": 1]])),
    ]
    /// Never in the files that draw a name: a text read as more than text.
    static let bans: [String] = [
        #"\bText\s*\(\s*(?!verbatim:|Self\.repliesLine\()"#, #"\bLocalizedString\w*"#, #"\bAttributedString\b"#, #"(?i)markdown"#,
        #"\bLink\b"#, #"\b(?:openURL|NSDataDetector|UIViewRepresentable)\b"#,
    ]

    static func failures(_ app: [Source]) -> [String] {
        let code: [Source] = app.map { ($0.path, CloudKitStructureTests.codeOnly($0.text)) }
        func path(_ file: String) -> String { "\(CloudKitStructureTests.appDir)/\(file)" }
        var failures: [String] = shapes.filter { shape in
            !SettingsReachabilityTests.flat(code.first { $0.path == path(shape.file) }?.text ?? "").contains(shape.shape)
        }.map { "\($0.file) lost '\($0.shape)'" }
        for copy in CloudKitStructureTests.constructorScanCopies(code) {
            for (pattern, allowed) in drawnSites {
                failures += CloudKitStructureTests.appSiteFailures(pattern, in: copy, allowed: allowed, rule: "a name is drawn here alone, from a string for drawing alone")
            }
            for source in copy {
                if CloudKitStructureTests.hits(#"\btextSelection\b"#, in: source.text) { failures.append("\(source.path): no text can be selected") }
                guard [rowFile, screenFile, "Screen/WholeWords.swift", "Screen/AlertDays.swift"].map(path).contains(source.path) else { continue }
                failures += bans.filter { CloudKitStructureTests.hits($0, in: source.text) }.map { "'\($0)' in \(source.path)" }
            }
        }
        return CloudKitStructureTests.unique(failures)
    }

    /// A name is drawn as plain text alone, and the string it is drawn from
    /// is made where it is drawn and goes nowhere else.
    @Test func aNameIsDrawnAsPlainTextAlone() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.failures(app).isEmpty, "\(Self.failures(app))")
        func changed(_ file: String, _ old: String, _ new: String) -> [Source] {
            app.map { $0.path == "\(CloudKitStructureTests.appDir)/\(file)" ? ($0.path, $0.text.replacingOccurrences(of: old, with: new)) : $0 }
        }
        let canaries: [(String, [Source])] = [
            ("a localized key in the row", changed(Self.rowFile, "Text(verbatim: drawnBody)", "Text(LocalizedStringKey(drawnBody))")),
            ("a localized key on the card", changed(Self.screenFile, "Text(verbatim: drawnProject)", "Text(LocalizedStringKey(drawnProject))")),
            ("an attributed text", changed(Self.rowFile, "Text(verbatim: drawnBody)", "Text(AttributedString(drawnBody))")),
            ("the drawn string spoken", changed(Self.rowFile, ". \\(alert.body)\"", ". \\(drawnBody)\"")),
            ("a sentence that can be selected", changed(Self.rowFile, ".unhyphenated()\n", ".unhyphenated()\n            .textSelection(.enabled)\n")),
            ("a list that can be selected", changed("Screen/AlertDays.swift", "    var body: some View {\n", "    var spare: some View { body.textSelection(.enabled) }\n    var body: some View {\n")),
            ("the system's hyphen", changed(Self.rowFile, "            .unhyphenated()\n", "")),
            ("the system's hyphen on the card", changed(Self.screenFile, "                    .unhyphenated()\n", "")),
            ("the character spelled again", changed(Self.rowFile, "AlertSentence.breakable(AlertSentence.drawn(alert.body))",
                                                    #"AlertSentence.drawn(alert.body).replacingOccurrences(of: "_", with: "_\u{200b}")"#)),
            ("a third drawing", changed("Screen/PendingRequestScreen.swift", "import SwiftUI\n", "import SwiftUI\nlet spare = AlertSentence.breakable(\"a\")\n")),
            ("a second card", changed("Screen/AlertDays.swift", "import SwiftUI\n", "import SwiftUI\nlet spare = WaitingCard(request: request, now: .now)\n")),
            ("a second row", changed(Self.screenFile, "import SwiftUI\n", "import SwiftUI\nlet spare = AlertRow(alert: alert, time: time)\n")),
        ]
        for (name, mutant) in canaries {
            #expect(mutant.map(\.text) != app.map(\.text), "canary '\(name)' did not apply")
            #expect(!Self.failures(mutant).isEmpty, "canary '\(name)' did not bite")
        }
    }
}
