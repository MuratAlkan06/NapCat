import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The rows, the days' blocks and the waiting prompt's card, as they are
/// laid out and drawn.
@MainActor @Suite struct AlertRowTests {
    nonisolated static let theme = ThemeID.fallback.theme
    /// A block's width on a small and on a large iPhone (375 and 420 pt).
    nonisolated static let widths: [CGFloat] = [343, 388]
    nonisolated static let time = AlertTime(drawn: "14 min. ago", spoken: "14 minutes ago")

    struct Texts {
        let sentence: TextProbe.Drawn, kind: TextProbe.Drawn, time: TextProbe.Drawn
    }

    /// The row's three texts, in the order they stand in: below the
    /// accessibility sizes the sentence is first, at them the kind.
    static func read(_ body: String, width: CGFloat, size: DynamicTypeSize) throws -> Texts {
        let row = AlertRow(alert: PhoneAlert(body: body, lane: .session, firedAt: .now), time: time)
        let texts = Array(TextProbe.read(row, width: width, size: size).suffix(3))
        try #require(texts.count == 3)
        return size.isAccessibilitySize ? Texts(sentence: texts[1], kind: texts[0], time: texts[2])
            : Texts(sentence: texts[0], kind: texts[1], time: texts[2])
    }

    // MARK: The row

    static let long = "Claude is waiting for you — 12 min in — 1 other still working"

    /// Below the accessibility sizes the glyph has a column of its own and
    /// the time is under the sentence, beside the kind where the two fit. At
    /// them each stands on its own, over the row's whole width.
    @Test(arguments: DynamicTypeSize.allCases) func theRowsTextStandsWhereItHasRoom(_ size: DynamicTypeSize) throws {
        for width in Self.widths {
            let texts = try Self.read(Self.long, width: width, size: size)
            let inset: CGFloat = Self.theme.rowPadding
            #expect(texts.time.frame.minY >= texts.sentence.frame.maxY - 1, "\(width): the time is under the sentence")
            #expect([texts.sentence, texts.kind, texts.time].allSatisfy { $0.frame.minX >= inset - 1 && $0.frame.maxX <= width - inset + 1 }, "\(width)")
            if size.isAccessibilitySize {
                #expect(abs(texts.sentence.frame.minX - inset) <= 2, "\(width): no indent, \(texts.sentence.frame)")
                #expect(abs(texts.time.frame.minX - inset) <= 4)
                #expect(texts.kind.frame.maxY <= texts.sentence.frame.minY + 1)
                #expect(texts.time.lines.count == 1 || texts.time.frame.width > width / 2)
            } else {
                #expect(texts.sentence.frame.minX >= inset + 24, "\(width): the glyph's column")
                #expect(abs(texts.kind.frame.minX - texts.sentence.frame.minX) <= 2)
                #expect(texts.kind.lines.count == 1 && texts.time.lines.count == 1, "\(width): neither is squeezed")
                let beside: Bool = abs(texts.time.frame.midY - texts.kind.frame.midY) <= 1
                #expect(beside || texts.time.frame.minY >= texts.kind.frame.maxY - 1)
                if size <= .large { #expect(beside && texts.time.frame.maxX >= width - inset - 2, "\(width): at the row's end") }
            }
        }
    }

    /// The glyph and its tint, as drawn: the accent for a session alert,
    /// whatever its subject, the warning's color for the lid lane.
    @Test(arguments: PaletteLint.schemes) func theGlyphHasItsLanesColor(_ scheme: ColorScheme) throws {
        for (body, _) in AlertSentenceTests.bodies {
            for (lane, color, other) in [(AlertWire.Lane.session, Self.theme.accent, Self.theme.warning), (.lid, Self.theme.warning, Self.theme.accent)] {
                let row = AlertRow(alert: PhoneAlert(body: body, lane: lane, firedAt: .now), time: Self.time).background(Self.theme.surface)
                let picture = try #require(TextProbe.picture(row, width: 343, scheme: scheme, scale: 2))
                func count(_ color: Color) -> Int {
                    (0..<picture.height).reduce(0) { $0 + picture.count(PaletteLint.SRGB(color, scheme).hex, x: 0..<picture.width, y: $1, slack: 6) }
                }
                #expect(count(color) > 60 && count(other) < 10, "\(lane) \(body): \(count(color)) \(count(other))")
            }
        }
    }

    /// The glyph as drawn is what the sentence is about, not its lane's, and
    /// the bell in the lid lane: of all the shapes, each drawn alone in the
    /// row's place for it, its own is the nearest.
    @Test func theGlyphIsItsSentences() throws {
        let (theme, column): (Theme, CGFloat) = (Self.theme, 24)
        func shape(_ view: some View, _ color: Color) throws -> Set<Int> {
            let picture = try #require(TextProbe.picture(view.background(theme.surface), width: 343, scale: 2))
            let across: Range<Int> = Int(theme.rowPadding * 2)..<Int((theme.rowPadding + column) * 2)
            let hex: UInt32 = PaletteLint.SRGB(color, .light).hex
            return Set((0..<100).flatMap { y in across.filter { picture.isNear(hex, $0, y, slack: 40) }.map { y * 1000 + $0 } })
        }
        for (lane, color) in [(AlertWire.Lane.session, theme.accent), (.lid, theme.warning)] {
            var shapes: [String: Set<Int>] = [:]
            for symbol in AlertSentence.Subject.allCases.map(\.symbol) + [AlertWire.Lane.lid.symbol] {
                let alone = HStack(alignment: .firstTextBaseline, spacing: theme.innerGap) {
                    Image(systemName: symbol).symbolVariant(theme.symbolVariant).fontWeight(theme.symbolWeight)
                        .font(theme.bodyFont).foregroundStyle(color).frame(width: column)
                    Text(verbatim: "A").font(theme.bodyFont).frame(maxWidth: .infinity, alignment: .leading)
                }
                shapes[symbol] = try shape(alone.padding(theme.rowPadding), color)
            }
            #expect(shapes.values.allSatisfy { $0.count > 100 } && Set(shapes.values).count == 6, "vacuity: six shapes")
            for (body, subject) in AlertSentenceTests.bodies {
                let drawn = try shape(AlertRow(alert: PhoneAlert(body: body, lane: lane, firedAt: .now), time: Self.time), color)
                let nearest: String? = shapes.min { $0.value.symmetricDifference(drawn).count < $1.value.symmetricDifference(drawn).count }?.key
                #expect(nearest == (lane == .lid ? "bell" : subject.symbol), "\(lane) \(body)")
            }
        }
    }

    // MARK: A word longer than a line

    /// 64 characters in one piece, the most a project's name or a tool's has.
    nonisolated static let project = "a_project_folder_named_in_one_piece_that_is_sixty_four_long_0123"
    nonisolated static let tool = "mcp__a_server_with_a_long_name__a_tool_named_in_one_piece_too_64"
    /// And a project's of 64 with no place a line may break at.
    nonisolated static let onePiece = "aprojectfoldernamedinonepiecewithnoplacetobreakthatissixtyfour64"

    static func unknown(_ word: String, _ lane: AlertWire.Lane) -> PhoneAlert {
        PhoneAlert(body: "Something new: \(word) is done", lane: lane, firedAt: .now)
    }

    /// Everywhere a text gets smaller to keep its words whole, a word too
    /// long for the smallest size wraps there: what holds it is as wide as
    /// its place, at every text size, and all of the word is there.
    /// AMENDED (#426, deliberate): a project's name with no place to break
    /// wraps at the owner's text size, or at the third accessibility size
    /// where that is larger (was: at the smallest size, whatever the owner's).
    @Test(arguments: DynamicTypeSize.allCases) func nothingIsWiderThanItsPlace(_ size: DynamicTypeSize) throws {
        #expect(Self.project.count == 64 && Self.tool.count == 64 && Self.onePiece.count == 64)
        let font: Font = Self.theme.headlineFont
        for long in [Self.project, Self.tool, String(repeating: "W", count: 64)] {
            let views: [(String, AnyView)] = [
                ("a name", AnyView(Shelf(name: long, holdsCat: false))),
                ("a name beside the cat", AnyView(Shelf(name: long, holdsCat: true))),
                ("a session alert", AnyView(AlertRow(alert: Self.unknown(long, .session), time: Self.time))),
                ("a lid alert", AnyView(AlertRow(alert: Self.unknown(long, .lid), time: Self.time))),
                ("a prompt's project", AnyView(Self.card(project: long))),
                ("a prompt's tool", AnyView(Self.card(long))),
                ("a prompt with no project", AnyView(Self.card(long, project: ""))),
                ("a prompt's both", AnyView(Self.card(long, project: long))),
                ("the empty screen's opening", AnyView(WholeWords(text: long, font: font, alignment: .top) { Text(verbatim: long).font(font) })),
            ]
            for width in Self.widths {
                for (what, view) in views {
                    let picture = try #require(TextProbe.picture(view, width: width, size: size))
                    #expect(picture.width == Int(width), "\(what), \(long.prefix(8)): \(picture.width) in \(width)")
                    let texts = TextProbe.read(view, width: width, size: size)
                    #expect(texts.contains { Set($0.lines.flatMap { $0 }).count >= 64 && $0.lines.count > 1 }, "\(what), \(long.prefix(8)), \(width): cut")
                    #expect(texts.allSatisfy { $0.frame.minX >= -1 && $0.frame.maxX <= width + 1 }, "\(what), \(long.prefix(8)), \(width)")
                }
            }
        }
        let texts = TextProbe.read(Self.card(project: Self.onePiece), width: 343, size: size)
        let drawn: CGFloat = try #require(texts.first { $0.lines.flatMap { $0 }.count >= 64 }).letterHeight
        let wanted: CGFloat = try LongNameTests.letterHeight(Self.theme.projectFont, min(size, .accessibility3))
        #expect(abs(drawn - wanted) <= 0.5, "\(drawn), not \(wanted)")
    }

    /// The text is no smaller than its longest word needs: at the owner's
    /// size where that fits, else at the first smaller one of these where it
    /// does.
    @Test(arguments: DynamicTypeSize.allCases) func theTextIsNoSmallerThanItsWordsNeed(_ size: DynamicTypeSize) throws {
        let font: Font = Self.theme.headlineFont
        let steps: [DynamicTypeSize] = [.accessibility5, .accessibility4, .accessibility3, .accessibility2, .accessibility1, .xxxLarge, .large, .xSmall]
        func drawn(_ size: DynamicTypeSize) throws -> Picture {
            try #require(TextProbe.picture(Text(verbatim: "NotebookEdit").font(font).fixedSize(), width: 2000, size: size))
        }
        for place in stride(from: CGFloat(100), through: 420, by: 20) {
            let sizes: [DynamicTypeSize] = [size] + steps.filter { $0 < size }
            let want: DynamicTypeSize = try sizes.first { CGFloat(try drawn($0).width) <= place } ?? .xSmall
            let view = WholeWords(text: "NotebookEdit", font: font) { Text(verbatim: "NotebookEdit").font(font).fixedSize(horizontal: false, vertical: true) }
            let text = try #require(TextProbe.read(view, width: place, size: size).last)
            let height: CGFloat = text.frame.height / CGFloat(text.lines.count)
            let needed = CGFloat(try drawn(want).height)
            #expect(abs(height - needed) <= 1.5, "\(place): \(height), not \(want)'s \(needed)")
        }
    }

    /// The whole screen with such names, on either iPhone: it scrolls up and
    /// down alone, its margins are bare, and its cards reach from one to the
    /// other.
    @Test(arguments: [DynamicTypeSize.large, .accessibility5]) func thePageIsAsWideAsThePhone(_ text: DynamicTypeSize) async throws {
        let theme = Self.theme
        let (ground, ink): (UInt32, UInt32) = (PaletteLint.SRGB(theme.ground, .light).hex, PaletteLint.SRGB(theme.ink, .light).hex)
        let alerts: [PhoneAlert] = [Self.unknown(Self.project, .session), Self.unknown(Self.tool, .lid)]
        func waiting(_ tool: String, _ project: String) -> PendingRequest { ReceiverScreenTests.waiting(tool, project: project, minutesAgo: 2) }
        let pages: [(String, ReceiverScreen)] = [
            ("alerts", ReceiverScreen(alerts: alerts, connection: .connected, fetch: .fetched)),
            ("a project", ReceiverScreen(alerts: alerts, connection: .connected, fetch: .fetched, requests: [waiting("Bash", Self.project)])),
            ("a tool", ReceiverScreen(alerts: alerts, connection: .pushNotSetUp, fetch: .fetched, requests: [waiting(Self.tool, "napcat")], replies: 2)),
            ("nothing else", ReceiverScreen(alerts: [], connection: .connected, fetch: .fetched, requests: [waiting(Self.tool, Self.project)])),
        ]
        for width: CGFloat in [375, 420] {
            for (name, page) in pages {
                let live = try LiveView(page, size: CGSize(width: width, height: 2000), text: text)
                defer { live.close() }
                let picture = try await live.picture()
                #expect(abs(try #require(live.scrollView).contentSize.width - width) <= 0.5, "\(name) \(width)")
                func pixels(_ points: CGFloat) -> Int { Int(points * live.scale) }
                let rows: Range<Int> = pixels(try #require(live.listTop))..<picture.height
                let left: Range<Int> = 0..<pixels(theme.margin - 1)
                let right: Range<Int> = pixels(width - theme.margin + theme.hardShadow + 1)..<picture.width
                let crossed: [Int] = rows.filter { picture.count(ground, x: left, y: $0) < left.count || picture.count(ground, x: right, y: $0) < right.count }
                #expect(crossed.isEmpty, "\(name) \(width): \(crossed.count) rows")
                let across: Int = pixels(width - 2 * theme.margin) - 2
                #expect(rows.contains { picture.count(ink, x: pixels(theme.margin)..<pixels(width - theme.margin), y: $0) >= across }, "\(name) \(width)")
            }
        }
    }

    /// What a line may not break: the text between its spaces, a hyphenated
    /// name's parts, each once. An unbreakable space and a hyphen before a
    /// digit are no places to break. AMENDED (#426, deliberate): a break point
    /// after an underscore is one, and an underscore without one is not (was:
    /// a hyphen alone).
    @Test func aHyphenIsAPlaceToBreak() {
        func words(_ text: String) -> [String] { WholeWords<EmptyView>.words(of: text) }
        #expect(words("ab-compatibility-system") == ["ab-", "compatibility-", "system"])
        #expect(words("release-2026 of my-app") == ["release-2026", "of", "my-", "app"])
        #expect(words("one two\none 12\u{A0}min") == ["one", "two", "12\u{A0}min"])
        #expect(words(AlertSentence.breakable("claude_code_helpers of release_2026")) == ["claude_", "code_", "helpers", "of", "release_", "2026"])
        #expect(words("claude_code_helpers of release_2026") == ["claude_code_helpers", "of", "release_2026"])
        #expect(words("").isEmpty)
    }

    // MARK: The block

    nonisolated static let ink: UInt32 = Palette.nightGroom.hairline.light
    nonisolated static let line: UInt32 = Palette.nightGroom.divider.light

    /// `count` alerts today and `before` three days ago, as the main screen
    /// or any other would show them.
    static func days(_ count: Int, before: Int = 0) -> some View {
        let now = AlertDayTests.at("2026-12-23 18:17")
        let alerts: [PhoneAlert] = (0..<count).map { AlertDayTests.alert(now.addingTimeInterval(Double(-60 * $0 - 60))) }
            + (0..<before).map { AlertDayTests.alert(now.addingTimeInterval(Double(-60 * $0) - 3 * 86_400)) }
        return AlertDays(alerts: alerts, clock: AlertClock(calendar: AlertDayTests.berlin)) { day, _ in Text(day) }
    }

    /// A block a day, framed all the way round, with a thin line between two
    /// rows, inside the frame, and none before the first or after the last;
    /// nothing of a shadow. It needs no more than the alerts and what stands
    /// over a day.
    @Test(arguments: [1, 2, 5]) func aDayIsOneFlatBlock(_ count: Int) async throws {
        let (wide, inset): (CGFloat, CGFloat) = (300, 20)
        let live = try LiveView(ScrollView { Self.days(count, before: 1).padding(inset) }.background(Self.theme.ground), size: CGSize(width: wide + 2 * inset, height: 900))
        defer { live.close() }
        let picture = try await live.picture()
        let scale = Int(live.scale)
        let (left, right): (Int, Int) = (Int(inset) * scale, Int(inset + wide) * scale)
        func runs(_ rows: [Int]) -> [ClosedRange<Int>] {
            rows.reduce(into: []) { found, y in
                if let last = found.last, last.upperBound == y - 1 { found[found.count - 1] = last.lowerBound...y } else { found.append(y...y) }
            }
        }
        let edges = runs((0..<picture.height).filter { picture.count(Self.ink, x: left..<right, y: $0) >= right - left - 2 })
        #expect(edges.count == 4, "two blocks, two edges each: \(edges)")
        #expect(edges.allSatisfy { $0.count == 2 * scale }, "a frame, and no shadow under it: \(edges)")
        try #require(edges.count == 4)
        for block in [edges[0].lowerBound...edges[1].upperBound, edges[2].lowerBound...edges[3].upperBound] {
            for x in [left, left + 1, right - 2, right - 1] {
                #expect(block.allSatisfy { picture.isNear(Self.ink, x, $0, slack: 6) }, "the frame is whole at \(x)")
            }
            #expect(block.allSatisfy { !picture.isNear(Self.ink, right + scale, $0, slack: 40) }, "no shadow beside it")
        }
        let across: Int = right - left - 4 * scale - 2
        let lines = runs((0..<picture.height).filter { picture.count(Self.line, x: left..<right, y: $0) >= across })
        #expect(lines.count == count - 1, "\(lines)")
        #expect(lines.allSatisfy { $0.count <= scale && $0.lowerBound > edges[0].upperBound + 20 && $0.upperBound < edges[1].lowerBound - 20 }, "\(lines)")
    }

    /// On the main screen the hard shadow is only under what can be tapped:
    /// the prompts and the replies' card. The alerts and the two cards about
    /// notifications lie flat.
    @Test func theHardShadowIsOnlyUnderWhatCanBeTapped() async throws {
        let size = CGSize(width: 440, height: 1500)
        func shadows(_ screen: ReceiverScreen) async throws -> Int {
            let live = try LiveView(screen, size: size)
            defer { live.close() }
            let picture = try await live.picture()
            let x = Int((size.width - Self.theme.margin + Self.theme.hardShadow / 2) * live.scale)
            let top = Int(try #require(live.listTop) * live.scale) + 4
            let inked: [Bool] = (top..<picture.height).map { picture.isNear(Self.ink, x, $0, slack: 20) }
            return zip(inked, inked.dropFirst()).filter { !$0 && $1 }.count
        }
        let alerts = FixtureSet.populated.alerts(now: .now)
        let prompts = [ReceiverScreenTests.waiting("Bash", project: "napcat", minutesAgo: 2), ReceiverScreenTests.waiting("Write", project: "", minutesAgo: 3)]
        #expect(try await shadows(ReceiverScreen(alerts: alerts, connection: .pushNotSetUp, fetch: .fetched)) == 0)
        #expect(try await shadows(ReceiverScreen(alerts: alerts, connection: .notificationsOff, fetch: .fetched)) == 0)
        #expect(try await shadows(ReceiverScreen(alerts: alerts, connection: .pushNotSetUp, fetch: .fetched, requests: prompts, replies: 1)) == 3)
    }

    // MARK: The names over the blocks

    /// No name is broken beside the cat, at any text size, on either iPhone,
    /// and a date's day is on its month's line.
    @Test(arguments: DynamicTypeSize.allCases) func theNamesAreWhole(_ size: DynamicTypeSize) throws {
        for name in ["Today", "Yesterday", "Wednesday, September\u{A0}30", "Wednesday, September\u{A0}23, 2026",
                     ReceiverScreen.waitingHeader, ReceiverScreen.repliesHeader] {
            for width in Self.widths {
                for holdsCat in [true, false] {
                    let text = try #require(TextProbe.read(Shelf(name: name, holdsCat: holdsCat), width: width, size: size).last)
                    #expect(text.broken(in: name).isEmpty, "\(width) \(name): \(text.broken(in: name))")
                    let end: CGFloat = holdsCat ? width - Self.theme.smallCatHeight - Self.theme.rowPadding : width
                    #expect(text.frame.minX >= -1 && text.frame.maxX <= end + 1, "\(width) \(name): \(text.frame)")
                }
            }
        }
    }

    /// The year is on the day's line too, wherever a line at the owner's text
    /// size can hold the three. Where it cannot, the year has the next line,
    /// and the text is no smaller for it than the same date's without a year.
    @Test(arguments: DynamicTypeSize.allCases) func theYearStandsWithItsDayWhereItFits(_ size: DynamicTypeSize) throws {
        let (dated, plain): (String, String) = ("Wednesday, December\u{A0}31, 2025", "Wednesday, December\u{A0}31,")
        let three = Text(verbatim: "December 31, 2025").font(Self.theme.shelfFont).fixedSize()
        let needed: Int = try #require(TextProbe.picture(three, width: 2000, size: size)).width
        func height(_ text: TextProbe.Drawn) -> CGFloat { text.frame.height / CGFloat(text.lines.count) }
        for width in Self.widths {
            for holdsCat in [true, false] {
                let place: CGFloat = holdsCat ? width - Self.theme.smallCatHeight - Self.theme.rowPadding - Self.theme.innerGap : width
                let text = try #require(TextProbe.read(Shelf(name: dated, holdsCat: holdsCat), width: width, size: size).last)
                let together: Bool = text.broken(in: "Wednesday, December\u{A0}31,\u{A0}2025").isEmpty
                #expect(together == (CGFloat(needed) <= place), "\(width) \(holdsCat): \(needed) in \(place), \(text.lines.map(\.count))")
                if size <= .xxxLarge { #expect(together, "\(width) \(holdsCat)") }
                if size == .accessibility5 { #expect(!together, "\(width) \(holdsCat)") }
                let yearless = try #require(TextProbe.read(Shelf(name: plain, holdsCat: holdsCat), width: width, size: size).last)
                #expect(abs(height(text) - height(yearless)) <= 1, "\(width) \(holdsCat): \(height(text)), not \(height(yearless))")
            }
        }
    }

    /// VoiceOver finds each of them as a heading, a day's as the others, and
    /// reads a row as one element, in its own words (`spoken`).
    nonisolated static func spokenFailures(shelf: String, days: String, row: String) -> [String] {
        let shapes: [(String, String)] = [
            (shelf, "Text(verbatim: name) .font(theme.shelfFont) .foregroundStyle(theme.inkSecondary) "
                + ".fixedSize(horizontal: false, vertical: true) "
                + #".accessibilityLabel(name.replacingOccurrences(of: "\u{A0}", with: " ")) .accessibilityAddTraits(.isHeader)"#),
            (days, "band(day.heading, isFirst)"),
            (row, ".padding(theme.rowPadding) .accessibilityElement(children: .ignore) .accessibilityLabel(spoken) }"),
        ]
        return shapes.filter { !SettingsReachabilityTests.flat($0.0).contains($0.1) }.map { "missing: \($0.1)" }
    }

    @Test func voiceOverFindsTheDaysAsHeadingsAndReadsARowWhole() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let shelf = try #require(app.first { $0.path == CatViewTests.catFile }).text
        let days = try #require(app.first { $0.path == MotionLintTests.daysFile }).text
        let row = try #require(app.first { $0.path == "\(CloudKitStructureTests.appDir)/Screen/AlertRow.swift" }).text
        #expect(Self.spokenFailures(shelf: shelf, days: days, row: row).isEmpty, "\(Self.spokenFailures(shelf: shelf, days: days, row: row))")
        let mutants = [
            (shelf.replacingOccurrences(of: "                            .accessibilityAddTraits(.isHeader)\n", with: ""), row),
            (shelf, row.replacingOccurrences(of: "        .accessibilityElement(children: .ignore)\n", with: "")),
            (shelf, row.replacingOccurrences(of: ".accessibilityLabel(spoken)", with: ".accessibilityLabel(alert.body)")),
        ]
        for (mutantShelf, mutantRow) in mutants {
            #expect(mutantShelf != shelf || mutantRow != row, "a mutation did not apply")
            #expect(Self.spokenFailures(shelf: mutantShelf, days: days, row: mutantRow).count == 1)
        }
    }

    // MARK: The waiting prompt

    static func card(_ tool: String = "Bash", project: String = "napcat") -> WaitingCard {
        WaitingCard(request: ReceiverScreenTests.waiting(tool, project: project, minutesAgo: 12), now: ReceiverScreenTests.ageStart)
    }

    /// Its words, whole at every text size on either iPhone: the tool, the
    /// project (broken at its hyphens and underscores only) and the age. None
    /// of them is smaller than an alert's sentence. AMENDED (#426,
    /// deliberate): the project is read as it is drawn (was: broken at its
    /// hyphens only).
    @Test(arguments: DynamicTypeSize.allCases) func theWaitingCardsWordsAreWhole(_ size: DynamicTypeSize) throws {
        let age: String = ReceiverScreen.age(of: Self.card().request, at: ReceiverScreenTests.ageStart, style: .short)
        for width in Self.widths {
            for (tool, project) in [("Bash", "napcat"), ("NotebookEdit", "weather-station"), ("Bash", "ab-compatibility-system"), ("Write", "a_long_name_in_one_piece")] {
                let texts = TextProbe.read(Self.card(tool, project: project), width: width, size: size)
                for words in [tool, AlertSentence.breakable(project), age] {
                    let drawn = texts.filter { $0.lines.flatMap { $0 }.count == words.utf16.count || $0.lines.flatMap { $0 }.max() == words.utf16.count - 1 }
                    #expect(!drawn.isEmpty, "\(width): '\(words)' is not whole on the card")
                    #expect(drawn.contains { $0.broken(in: words).isEmpty }, "\(width) \(words): \(drawn.map(\.lines))")
                    #expect(drawn.allSatisfy { $0.frame.minX >= 0 && $0.frame.maxX <= width }, "\(width) \(words)")
                }
            }
        }
        let texts = TextProbe.read(Self.card(), width: 388, size: size)
        if size <= .large {
            // On the name's line, at its end, beside the chevron.
            let (name, came) = (try #require(texts.first), try #require(texts.first { $0.lines.flatMap { $0 }.max() == age.utf16.count - 1 }))
            #expect(abs(name.frame.midY - came.frame.midY) <= 4 && came.frame.maxX >= 388 - Self.theme.rowPadding - 32, "\(came.frame)")
        }
        let sentence: CGFloat = try Self.read("Short", width: 388, size: size).sentence.frame.height
        #expect(texts.count >= 3 && texts.suffix(3).allSatisfy { $0.frame.height >= sentence - 0.5 }, "\(texts.map(\.frame)) \(sentence)")
    }

    /// The glyph's tile grows with the text up to the first accessibility
    /// size and no further: beyond that the name says more.
    @Test func theTileStopsGrowing() throws {
        let color: UInt32 = PaletteLint.SRGB(Self.theme.onAccent, .light).hex
        func side(_ size: DynamicTypeSize) throws -> Int {
            let picture = try #require(TextProbe.picture(Self.card(), width: 343, size: size))
            // Down its second column, from its first row to its last.
            let rows: [Int] = (0..<picture.height).filter { picture.isNear(color, Int(Self.theme.rowPadding) + 2, $0, slack: 6) }
            return zip(rows, rows.first.map { $0... } ?? 0...).prefix { $0 == $1 }.count
        }
        let (plain, largest): (Int, Int) = (try side(.large), try side(.accessibility1))
        #expect(abs(CGFloat(plain) - Self.theme.tileSide) <= 1 && largest > plain, "\(plain) \(largest)")
        #expect(try [DynamicTypeSize.accessibility2, .accessibility3, .accessibility5].allSatisfy { abs(try side($0) - largest) <= 1 }, "\(largest)")
    }

    /// Filled with the accent, in every palette, light and dark; its text,
    /// its glyph and the glyph's tile read at 4.5:1 on it, and the card
    /// itself at 3:1 on the ground.
    @Test(arguments: PaletteID.allCases, PaletteLint.schemes)
    func theWaitingCardIsTheAccents(_ palette: PaletteID, _ scheme: ColorScheme) throws {
        let theme = ThemeID.fallback.theme(palette: palette)
        func color(_ color: Color) -> PaletteLint.SRGB { PaletteLint.SRGB(color, scheme) }
        #expect(PaletteLint.contrast(color(theme.onAccent), color(theme.accent)) >= PaletteLint.textMinimum)
        #expect(PaletteLint.contrast(color(theme.accent), color(theme.ground)) >= PaletteLint.borderMinimum)
        let picture = try #require(TextProbe.picture(Self.card().environment(\.theme, theme), width: 343, scheme: scheme, scale: 2))
        func count(_ hex: UInt32) -> Int { (0..<picture.height).reduce(0) { $0 + picture.count(hex, x: 0..<picture.width, y: $1, slack: 6) } }
        let all: Int = picture.width * picture.height
        #expect(count(color(theme.accent).hex) > all / 2, "the fill")
        #expect(count(color(theme.onAccent).hex) > all / 20, "the tile")
        // Beside the tile, inside the frame: the words and the chevron alone.
        let left = Int((theme.rowPadding + theme.tileSide + theme.innerGap) * 2), inset = Int((theme.hardShadow + theme.borderWidth) * 2)
        let (across, down): (Range<Int>, Range<Int>) = (left..<(picture.width - 2 * inset), inset..<(picture.height - 2 * inset))
        func words(_ hex: UInt32) -> Int { down.reduce(0) { $0 + picture.count(hex, x: across, y: $1, slack: 6) } }
        let place: Int = across.count * down.count
        let written: Int = words(color(theme.onAccent).hex)
        #expect(written > place / 50, "the words: \(written) of \(place)")
        #expect(count(color(theme.surface).hex) < all / 100, "nothing of a plain card")
    }
}
