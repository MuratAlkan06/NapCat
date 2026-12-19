// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import NapCatWire
import Testing

// MARK: - BEGIN REPLY TEXT POLICY
// This region is byte-identical in Tests/NapCatTests/ReplyTextPolicyTests.swift
// and ios/NapCatPhone/NapCatPhoneTests/ReplyTextPolicyTests.swift: the Mac's
// `ReplyTextPolicyTwinTests` compares the two, so both devices give every
// text the same verdict from the one shared table (NapCatWire's
// `ReplyTextPolicy`).

/// The reply text rules (#357), pinned row for row on BOTH devices: the
/// table of refused code points, each row with texts it refuses and texts
/// it accepts; every code point's verdict against the suite's own copy of
/// the table; the leading code points a reply may not open with; the three
/// caps at their number and one past it; strict UTF-8; the context rule,
/// which keeps every code point of well-formed UTF-8 and has no cap (#369);
/// and the rule a context the phone draws meets, with its three caps at
/// their number and one past it (#362) and each of its line breaks.
/// Nothing is repaired: a text is accepted as it is, or refused.
@Suite struct ReplyTextPolicyTests {
    // MARK: The table, the suite's own copy

    struct Row: Sendable, CustomTestStringConvertible {
        let row: Int
        let first: UInt32
        let last: UInt32
        let what: String
        var testDescription: String { "row \(row): \(what)" }
    }

    /// The refused code points as the design writes them, one row each, in
    /// code point order.
    static let rows: [Row] = [
        Row(row: 1, first: 0x0000, last: 0x0009, what: "C0 controls, TAB included"),
        Row(row: 2, first: 0x000B, last: 0x001F, what: "C0 controls, CR and ESC included"),
        Row(row: 3, first: 0x007F, last: 0x009F, what: "DELETE and the C1 controls"),
        Row(row: 4, first: 0x00A0, last: 0x00A0, what: "no-break space"),
        Row(row: 5, first: 0x00AD, last: 0x00AD, what: "soft hyphen"),
        Row(row: 6, first: 0x034F, last: 0x034F, what: "combining grapheme joiner"),
        Row(row: 7, first: 0x061C, last: 0x061C, what: "Arabic letter mark"),
        Row(row: 8, first: 0x115F, last: 0x1160, what: "Hangul fillers"),
        Row(row: 9, first: 0x1680, last: 0x1680, what: "Ogham space mark"),
        Row(row: 10, first: 0x17B4, last: 0x17B5, what: "Khmer inherent vowels"),
        Row(row: 11, first: 0x180B, last: 0x180F, what: "Mongolian variation selectors and vowel separator"),
        Row(row: 12, first: 0x2000, last: 0x200F, what: "spaces, zero-width space, joiners, direction marks"),
        Row(row: 13, first: 0x2028, last: 0x202F, what: "line and paragraph separators, embeddings, overrides, narrow no-break space"),
        Row(row: 14, first: 0x205F, last: 0x206F, what: "mathematical space, word joiner, invisible operators, isolates"),
        Row(row: 15, first: 0x2800, last: 0x2800, what: "Braille pattern blank"),
        Row(row: 16, first: 0x3000, last: 0x3000, what: "ideographic space"),
        Row(row: 17, first: 0x3164, last: 0x3164, what: "Hangul filler"),
        Row(row: 18, first: 0xE000, last: 0xF8FF, what: "private use"),
        Row(row: 19, first: 0xFDD0, last: 0xFDEF, what: "noncharacters"),
        Row(row: 20, first: 0xFE00, last: 0xFE0E, what: "variation selectors 1 to 15"),
        Row(row: 21, first: 0xFE0F, last: 0xFE0F, what: "variation selector 16, but after an accepted non-ASCII code point"),
        Row(row: 22, first: 0xFEFF, last: 0xFEFF, what: "byte order mark"),
        Row(row: 23, first: 0xFFA0, last: 0xFFA0, what: "halfwidth Hangul filler"),
        Row(row: 24, first: 0xFFF0, last: 0xFFFC, what: "specials"),
        Row(row: 25, first: 0xFFFE, last: 0xFFFF, what: "noncharacters"),
        Row(row: 26, first: 0x10000, last: 0x1EFFF, what: "supplementary scripts below the pictographs"),
        Row(row: 27, first: 0x1FB00, last: 0x10FFFF, what: "everything above the pictographs"),
    ]

    /// The row of the suite's table that holds `value`, or nil.
    static func suiteRow(_ value: UInt32) -> Int? {
        rows.first { $0.first <= value && value <= $0.last }?.row
    }

    /// The line breaks of a context the phone draws, the suite's own copy:
    /// U+000A to U+000D, U+0085, U+2028 and U+2029.
    static let lineBreaks: [UInt32] = [0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029]

    static func isSurrogate(_ value: UInt32) -> Bool { value >= 0xD800 && value <= 0xDFFF }

    // MARK: Helpers (the suite's own UTF-8 encoder: never the wire's)

    static func utf8(_ value: UInt32) -> [UInt8] {
        switch value {
        case 0..<0x80: [UInt8(value)]
        case 0x80..<0x800: [UInt8(0xC0 | value >> 6), UInt8(0x80 | value & 0x3F)]
        case 0x800..<0x10000: [UInt8(0xE0 | value >> 12), UInt8(0x80 | value >> 6 & 0x3F), UInt8(0x80 | value & 0x3F)]
        default: [UInt8(0xF0 | value >> 18), UInt8(0x80 | value >> 12 & 0x3F), UInt8(0x80 | value >> 6 & 0x3F), UInt8(0x80 | value & 0x3F)]
        }
    }

    static func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }

    static func reply(_ text: String) -> ReplyTextPolicy.Refusal? { ReplyTextPolicy.replyRefusal(bytes(text)) }

    static func context(_ text: String) -> ReplyTextPolicy.Refusal? { ReplyTextPolicy.contextRefusal(bytes(text)) }

    static func shown(_ text: [UInt8]) -> ReplyTextPolicy.Refusal? { ReplyTextPolicy.shownContextRefusal(text) }

    /// `value` between two letters, so no other rule meets it.
    static func inside(_ value: UInt32) -> [UInt8] { [0x61] + utf8(value) + [0x62] }

    // MARK: The table itself

    @Test func theCapsArePinned() {
        #expect(ReplyTextPolicy.maxByteCount == 8_192)
        #expect(ReplyTextPolicy.maxScalarCount == 2_000)
        #expect(ReplyTextPolicy.maxLineCount == 40)
    }

    /// The compiled-in table is the suite's, row for row, in code point
    /// order, with no two rows touching the same code point.
    @Test func theTableIsPinned() {
        let compiled: [[UInt32]] = ReplyTextPolicy.refusedRanges.map { [$0.first, $0.last] }
        let suite: [[UInt32]] = Self.rows.map { [$0.first, $0.last] }
        #expect(compiled == suite)
        #expect(Self.rows.count == 27 && Self.rows.map(\.row) == Array(1...27))
        for index in Self.rows.indices.dropLast() {
            #expect(Self.rows[index].first <= Self.rows[index].last && Self.rows[index].last < Self.rows[index + 1].first, "row \(index + 1)")
        }
        #expect(Self.rows.allSatisfy { !Self.isSurrogate($0.first) && !Self.isSurrogate($0.last) })
    }

    /// Each row refuses its first, its last and a middle code point in a
    /// reply, and the code points just outside it that no other row holds
    /// are accepted. A context keeps every one of them, and the phone draws
    /// it.
    @Test(arguments: ReplyTextPolicyTests.rows)
    func eachRowRefusesItsCodePointsAndAcceptsItsNeighbours(_ row: Row) {
        for value in Set([row.first, row.first + (row.last - row.first) / 2, row.last]).sorted() {
            #expect(ReplyTextPolicy.replyRefusal(Self.inside(value)) == .refusedScalar(row: row.row), "U+\(String(value, radix: 16))")
            #expect(ReplyTextPolicy.contextRefusal(Self.inside(value)) == nil, "U+\(String(value, radix: 16)) in a context")
            #expect(Self.shown(Self.inside(value)) == nil, "U+\(String(value, radix: 16)) in a drawn context")
        }
        let neighbours: [UInt32] = [row.first > 0 ? row.first - 1 : nil, row.last < 0x10FFFF ? row.last + 1 : nil]
            .compactMap { $0 }.filter { !Self.isSurrogate($0) && Self.suiteRow($0) == nil }
        #expect(!neighbours.isEmpty, "vacuity: row \(row.row) has an accepted neighbour")
        for value in neighbours {
            #expect(ReplyTextPolicy.replyRefusal(Self.inside(value)) == nil, "U+\(String(value, radix: 16)) next to row \(row.row)")
            #expect(ReplyTextPolicy.contextRefusal(Self.inside(value)) == nil, "U+\(String(value, radix: 16)) next to row \(row.row)")
        }
    }

    /// Every code point, decoded from its UTF-8 and alone, gets the verdict
    /// of the suite's own table: 59,717 accepted and 1,052,347 refused (a
    /// lone U+FE0F among them). A context keeps every one of them, 1,112,064
    /// code points, and the phone draws each.
    @Test func everyCodePointHasTheTablesVerdict() {
        var accepted = 0, refused = 0, contextAccepted = 0
        var mismatches: [String] = []
        for value in UInt32(0)...0x10FFFF where !Self.isSurrogate(value) {
            let expected: Int? = Self.suiteRow(value)
            if ReplyTextPolicy.refusingRow(value, after: nil, acceptingTab: false) != expected, mismatches.count < 20 {
                mismatches.append("U+\(String(value, radix: 16))")
            }
            let contextVerdict: ReplyTextPolicy.Refusal? = ReplyTextPolicy.contextRefusal(Self.utf8(value))
            let shownVerdict: ReplyTextPolicy.Refusal? = Self.shown(Self.utf8(value))
            if contextVerdict != nil || shownVerdict != nil, mismatches.count < 20 {
                mismatches.append("U+\(String(value, radix: 16)) in a context")
            }
            if expected == nil { accepted += 1 } else { refused += 1 }
            if contextVerdict == nil && shownVerdict == nil { contextAccepted += 1 }
        }
        #expect(mismatches.isEmpty, "\(mismatches)")
        #expect(accepted == 59_717 && refused == 1_052_347, "\(accepted) accepted, \(refused) refused")
        #expect(contextAccepted == 1_112_064, "every code point in a context: \(contextAccepted)")
    }

    // MARK: U+FE0F

    /// U+FE0F is accepted in a reply only directly after an accepted code
    /// point at or above U+0080 that is not itself U+FE0F. A context keeps
    /// it wherever it stands.
    @Test func theVariationSelector16FollowsAnAcceptedNonASCIICodePoint() {
        let accepted: [String] = ["\u{00E9}\u{FE0F}", "\u{2764}\u{FE0F}", "\u{1F44D}\u{FE0F}", "\u{00A9}\u{FE0F}", "x \u{263A}\u{FE0F} y",
                                  "\u{00A1}\u{FE0F}", "\u{2764}\u{FE0F} \u{2764}\u{FE0F}"]
        for text in accepted {
            #expect(Self.reply(text) == nil, "\(text.unicodeScalars.map { String($0.value, radix: 16) })")
            #expect(Self.context(text) == nil, "\(text.unicodeScalars.map { String($0.value, radix: 16) })")
        }
        let refused: [(String, Int)] = [
            ("a\u{FE0F}", 21), ("\u{FE0F}", 21), ("\u{FE0F}a", 21), ("1\u{FE0F}", 21), ("#\u{FE0F}\u{20E3}", 21), ("x \u{FE0F}", 21),
            ("x\n\u{FE0F}", 21), ("~\u{FE0F}", 21), ("\u{2764}\u{FE0F}\u{FE0F}", 21), ("\u{2764} \u{FE0F}", 21),
            ("x\u{00A0}\u{FE0F}", 4), ("\u{E000}\u{FE0F}", 18), ("\u{FE0E}\u{FE0F}", 20),
        ]
        for (text, row) in refused {
            #expect(Self.reply(text) == .refusedScalar(row: row), "\(text.unicodeScalars.map { String($0.value, radix: 16) })")
            #expect(Self.context(text) == nil, "\(text.unicodeScalars.map { String($0.value, radix: 16) }) in a context")
        }
        // The rule reads the code point before, and whether that one is
        // accepted.
        #expect(ReplyTextPolicy.refusingRow(0xFE0F, after: 0xE9, acceptingTab: false) == nil)
        #expect(ReplyTextPolicy.refusingRow(0xFE0F, after: nil, acceptingTab: false) == 21)
        #expect(ReplyTextPolicy.refusingRow(0xFE0F, after: 0x7E, acceptingTab: false) == 21)
        #expect(ReplyTextPolicy.refusingRow(0xFE0F, after: 0x7F, acceptingTab: false) == 21)
        #expect(ReplyTextPolicy.refusingRow(0xFE0F, after: 0x80, acceptingTab: false) == 21, "after a refused code point")
        #expect(ReplyTextPolicy.refusingRow(0xFE0F, after: 0xA0, acceptingTab: false) == 21, "after a refused code point")
        #expect(ReplyTextPolicy.refusingRow(0xFE0F, after: 0xFE0F, acceptingTab: false) == 21, "after itself")
        #expect(ReplyTextPolicy.refusingRow(0xFE0F, after: 0x09, acceptingTab: true) == 21, "after an accepted TAB")
    }

    // MARK: The context rule

    /// A context keeps every code point of well-formed UTF-8, exactly as
    /// received, those a reply's table refuses among them, each by name
    /// here; it has no leading rule and no empty rule.
    @Test func aContextKeepsEveryCodePointAsReceived() {
        #expect(Self.context("a\tb") == nil && Self.reply("a\tb") == .refusedScalar(row: 1))
        #expect(Self.context("\t") == nil && Self.reply("\t") == .refusedScalar(row: 1))
        #expect(Self.context("a\r\nb") == nil && Self.reply("a\r\nb") == .refusedScalar(row: 2))
        let named: [(String, String, Int)] = [
            ("NUL", "a\u{0}b", 1), ("ESC", "a\u{1B}[2Jb", 2), ("CR", "a\rb", 2), ("U+200B", "a\u{200B}b", 12),
            ("U+202E", "a\u{202E}b", 13), ("U+2066", "a\u{2066}b", 14), ("U+FEFF", "a\u{FEFF}b", 22), ("U+E0041", "a\u{E0041}b", 27),
            ("a leading U+FE0F", "\u{FE0F}a", 21), ("private use", "a\u{E000}b\u{F8FF}", 18),
        ]
        for (name, text, row) in named {
            #expect(Self.context(text) == nil, "\(name) in a context")
            #expect(Self.shown(Self.bytes(text)) == nil, "\(name) in a drawn context")
            #expect(Self.reply(text) == .refusedScalar(row: row), "\(name) in a reply")
        }
        #expect(named.count == 10, "vacuity: every name runs")
        for text in ["", " ", "\n", "/x", "!x", "#x", "&x", "All 12 tests pass.\n\tDone."] {
            #expect(Self.context(text) == nil, "\(text.debugDescription)")
        }
        #expect(ReplyTextPolicy.contextRefusal([0x61, 0xC0, 0xAF]) == .notUTF8)
    }

    /// The context rule itself has no cap: past each of the drawn context's
    /// caps and each of the reply's, it still accepts a text that the drawn
    /// context's rule refuses.
    @Test func theContextRuleItselfHasNoCap() {
        let long: [[UInt8]] = [[UInt8](repeating: 0x61, count: 8_193), Self.bytes(String(repeating: "a", count: 2_001)),
                               Self.bytes(String(repeating: "a\n", count: 41))]
        for text in long {
            #expect(ReplyTextPolicy.contextRefusal(text) == nil, "\(text.count) bytes")
            #expect(ReplyTextPolicy.shownContextRefusal(text) != nil, "\(text.count) bytes")
        }
    }

    // MARK: The context the phone draws

    @Test func theShownContextCapsArePinned() {
        #expect(ReplyTextPolicy.maxShownContextByteCount == 4_096)
        #expect(ReplyTextPolicy.maxShownContextScalarCount == 1_500)
        #expect(ReplyTextPolicy.maxShownContextLineCount == 30)
    }

    /// Each cap at its number and one past it: 4,096 bytes are drawn and
    /// 4,097 are not (1,024 four-byte code points, so the code point cap is
    /// not met first); 1,500 code points and 1,501; 30 lines and 31.
    @Test func theShownContextRuleHoldsEachCap() {
        let mostBytes: [UInt8] = Array(repeating: Self.utf8(0x1F44D), count: 1_024).flatMap { $0 }
        #expect(mostBytes.count == 4_096 && ReplyTextPolicy.shownContextRefusal(mostBytes) == nil, "4,096 bytes")
        #expect(ReplyTextPolicy.shownContextRefusal(mostBytes + [0x61]) == .tooManyBytes, "4,097 bytes")
        #expect(ReplyTextPolicy.shownContextRefusal(Self.bytes(String(repeating: "a", count: 1_500))) == nil, "1,500 code points")
        #expect(ReplyTextPolicy.shownContextRefusal(Self.bytes(String(repeating: "a", count: 1_501))) == .tooManyScalars, "1,501 code points")
        #expect(ReplyTextPolicy.shownContextRefusal(Self.bytes(String(repeating: "a\n", count: 29) + "a")) == nil, "30 lines")
        #expect(ReplyTextPolicy.shownContextRefusal(Self.bytes(String(repeating: "a\n", count: 30) + "a")) == .tooManyLines, "31 lines")
        #expect(ReplyTextPolicy.shownContextRefusal(Self.bytes(String(repeating: "\n", count: 29))) == nil, "29 line feeds")
        #expect(ReplyTextPolicy.shownContextRefusal(Self.bytes(String(repeating: "\n", count: 30))) == .tooManyLines, "30 line feeds")
        #expect(ReplyTextPolicy.shownContextRefusal([]) == nil, "no context")
    }

    /// The drawn context's rule, in its order: the byte cap before the UTF-8
    /// is read, the context rule (well-formed UTF-8) before the counts, the
    /// code points before the lines. It keeps every code point, and has no
    /// empty rule and no leading rule.
    @Test func theShownContextRuleChecksInOrder() {
        #expect(ReplyTextPolicy.shownContextRefusal([UInt8](repeating: 0xFF, count: 4_097)) == .tooManyBytes, "before the UTF-8 is read")
        #expect(ReplyTextPolicy.shownContextRefusal([0x61, 0xFF]) == .notUTF8)
        #expect(Self.shown(Self.bytes(String(repeating: "a", count: 1_501)) + [0xC0, 0xAF]) == .notUTF8, "the UTF-8 before the code point cap")
        #expect(Self.shown(Self.bytes(String(repeating: "a\n", count: 30)) + [0xED, 0xA0, 0x80]) == .notUTF8, "the UTF-8 before the line cap")
        #expect(Self.shown(Self.bytes("\u{0}" + String(repeating: "a", count: 1_501))) == .tooManyScalars, "NUL is kept; the code point cap")
        #expect(Self.shown(Self.bytes(String(repeating: "a\n", count: 30) + "\u{200B}")) == .tooManyLines, "U+200B is kept; the line cap")
        #expect(ReplyTextPolicy.shownContextRefusal(Self.bytes(String(repeating: "a\n", count: 800))) == .tooManyScalars,
                "the code point cap before the line cap")
        #expect(Self.shown(Self.bytes(String(repeating: "a\u{2028}", count: 751))) == .tooManyScalars,
                "the code point cap before the line cap, at U+2028")
        for text in ["a\tb", "", " ", "\n", "/x", "!x", "#x", "&x", "All 12 tests pass.\n\tDone.", "a\u{202E}b", "\u{FE0F}"] {
            #expect(ReplyTextPolicy.shownContextRefusal(Self.bytes(text)) == nil, "\(text.debugDescription)")
        }
    }

    // MARK: The line breaks of the context the phone draws

    /// The wire's line breaks are the suite's, in code point order.
    @Test func theLineBreaksArePinned() {
        #expect(ReplyTextPolicy.shownContextLineBreaks == Self.lineBreaks)
        #expect(Self.lineBreaks == [0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029])
    }

    /// Each line break ends a line: 29 of one, alone or each after a
    /// letter, are 30 lines and drawn; 30 of it are 31 lines and refused. A
    /// carriage return and the line feed after it are two.
    @Test func eachLineBreakEndsALine() {
        for value in Self.lineBreaks {
            let one: [UInt8] = Self.utf8(value)
            let name = "U+\(String(value, radix: 16))"
            #expect(Self.shown(Array(repeating: one, count: 29).flatMap { $0 }) == nil, "29 of \(name)")
            #expect(Self.shown(Array(repeating: one, count: 30).flatMap { $0 }) == .tooManyLines, "30 of \(name)")
            #expect(Self.shown(Array(repeating: [0x61] + one, count: 29).flatMap { $0 } + [0x62]) == nil, "29 of \(name) after letters")
            #expect(Self.shown(Array(repeating: [0x61] + one, count: 30).flatMap { $0 } + [0x62]) == .tooManyLines,
                    "30 of \(name) after letters")
        }
        #expect(Self.lineBreaks.count == 7, "vacuity: every line break runs")
        #expect(Self.shown(Self.bytes(String(repeating: "a\r\n", count: 14) + "a\nb")) == nil, "14 CR LF and a line feed: 30 lines")
        #expect(Self.shown(Self.bytes(String(repeating: "a\r\n", count: 15) + "b")) == .tooManyLines, "15 CR LF: 31 lines")
        #expect(Self.shown(Self.bytes(String(repeating: "a\r\n", count: 14) + "a\rb")) == nil, "14 CR LF and a CR: 30 lines")
    }

    /// Every code point after 29 line feeds: drawn when it ends no line,
    /// refused at the line cap when it does. Exactly the suite's line
    /// breaks end one.
    @Test func everyCodePointEndsALineOnlyAsALineBreak() {
        let lineFeeds = [UInt8](repeating: 0x0A, count: 29)
        var breaking: [UInt32] = []
        var mismatches: [String] = []
        for value in UInt32(0)...0x10FFFF where !Self.isSurrogate(value) {
            let verdict: ReplyTextPolicy.Refusal? = Self.shown(lineFeeds + Self.utf8(value))
            if verdict == .tooManyLines {
                breaking.append(value)
            } else if verdict != nil, mismatches.count < 20 {
                mismatches.append("U+\(String(value, radix: 16))")
            }
        }
        #expect(mismatches.isEmpty, "\(mismatches)")
        #expect(breaking == Self.lineBreaks, "\(breaking.map { String($0, radix: 16) })")
    }

    // MARK: The leading rule

    struct LeadRow: Sendable, CustomTestStringConvertible {
        let name: String
        let accepted: [String]
        let refused: [String]
        let refusal: ReplyTextPolicy.Refusal
        var testDescription: String { name }
    }

    /// The leading rule, row by row: each with texts it accepts and texts
    /// it refuses. It reads the first code point that is not a space or a
    /// line feed.
    static let leadRows: [LeadRow] = [
        LeadRow(name: "empty", accepted: ["a", " a", "\n a \n", "a\n\n"],
                refused: ["", " ", "\n", "  \n \n  ", String(repeating: "\n", count: 39)], refusal: .empty),
        LeadRow(name: "slash", accepted: ["and/or", "1/2 done", "a /b"],
                refused: ["/clear", "\n/clear",
                          " /clear",
                          " \n /x",
                          "/"], refusal: .leading(.slash)),
        LeadRow(name: "bang", accepted: ["Yes!", "a !b"], refused: ["!ls", " !ls", "\n!ls", "!"], refusal: .leading(.bang)),
        LeadRow(name: "hash", accepted: ["issue #12", "a #b"], refused: ["#x", " #x", "\n#x", "#"], refusal: .leading(.numberSign)),
        LeadRow(name: "amp", accepted: ["this & that", "a &b"], refused: ["&x", " &x", "\n&x", "&"], refusal: .leading(.amp)),
        LeadRow(name: "at sign", accepted: ["@notes.txt", " @x", "mail @ home"], refused: ["/@notes.txt", " /@x"], refusal: .leading(.slash)),
        LeadRow(name: "question mark and colon", accepted: ["?", "? why", ":x:", ": ok", " ?"], refused: ["!?", " !:x:"],
                refusal: .leading(.bang)),
        LeadRow(name: "words and markers", accepted: ["think hard about it", "[Image #1]", "[Pasted text #1 +3 lines]"],
                refused: ["#[Image #1]", " # think hard"], refusal: .leading(.numberSign)),
    ]

    @Test(arguments: ReplyTextPolicyTests.leadRows)
    func theLeadingRuleIsPinned(_ row: LeadRow) {
        for text in row.accepted {
            #expect(Self.reply(text) == nil, "\(row.name): \(text.debugDescription) is accepted")
        }
        for text in row.refused {
            #expect(Self.reply(text) == row.refusal, "\(row.name): \(text.debugDescription) is refused")
        }
    }

    @Test func theSigilsArePinned() {
        #expect(ReplyTextPolicy.Sigil.allCases.map(\.scalar) == [0x2F, 0x21, 0x23, 0x26])
        #expect(ReplyTextPolicy.Sigil.allCases.map(\.name) == ["slash", "bang", "hash", "amp"])
    }

    /// White space other than spaces and line feeds is refused by the
    /// table before the leading rule is read.
    @Test func otherWhiteSpaceIsRefusedBeforeTheLeadingRule() {
        let rows: [(String, Int)] = [("\t/clear", 1), ("\r/clear", 2), ("\u{0B}/x", 2), ("\u{0C}/x", 2), ("\u{85}/x", 3), ("\u{A0}/x", 4),
                                     ("\u{1680}/x", 9), ("\u{2003}/x", 12), ("\u{200B}/x", 12), ("\u{2028}/x", 13), ("\u{2029}/x", 13),
                                     ("\u{205F}/x", 14), ("\u{3000}/x", 16), ("\u{FEFF}/x", 22), ("/\u{200B}x", 12)]
        for (text, row) in rows {
            #expect(Self.reply(text) == .refusedScalar(row: row), "\(text.debugDescription)")
        }
    }

    // MARK: The caps

    /// 8,192 bytes pass the byte cap and 8,193 do not. (2,000 code points
    /// hold at most 8,000 bytes, so the code point cap refuses first below
    /// it.)
    @Test func theByteCapHoldsAt8192() {
        #expect(ReplyTextPolicy.replyRefusal([UInt8](repeating: 0x61, count: 8_192)) == .tooManyScalars, "past the byte cap")
        #expect(ReplyTextPolicy.replyRefusal([UInt8](repeating: 0x61, count: 8_193)) == .tooManyBytes)
        #expect(ReplyTextPolicy.replyRefusal([UInt8](repeating: 0xFF, count: 8_193)) == .tooManyBytes, "before the UTF-8 is read")
        let largest: [UInt8] = Array(repeating: Self.utf8(0x1F44D), count: 2_000).flatMap { $0 }
        #expect(largest.count == 8_000 && ReplyTextPolicy.replyRefusal(largest) == nil, "the most bytes a reply can hold")
    }

    @Test func theScalarCapHoldsAt2000() {
        #expect(Self.reply(String(repeating: "a", count: 2_000)) == nil)
        #expect(Self.reply(String(repeating: "a", count: 2_001)) == .tooManyScalars)
        #expect(Self.reply(String(repeating: "\u{1F44D}", count: 2_000)) == nil)
        #expect(Self.reply(String(repeating: "\u{1F44D}", count: 2_001)) == .tooManyScalars)
        #expect(Self.reply("a" + String(repeating: "\u{0301}", count: 1_999)) == nil, "code points, not characters")
        #expect(Self.reply("a" + String(repeating: "\u{0301}", count: 2_000)) == .tooManyScalars, "code points, not characters")
    }

    @Test func theLineCapHoldsAt40() {
        #expect(Self.reply(String(repeating: "a\n", count: 39) + "a") == nil, "40 lines")
        #expect(Self.reply(String(repeating: "a\n", count: 40) + "a") == .tooManyLines, "41 lines")
        #expect(Self.reply(String(repeating: "a\n", count: 39)) == nil, "39 line feeds")
        #expect(Self.reply(String(repeating: "a\n", count: 40)) == .tooManyLines, "40 line feeds")
        #expect(Self.reply(String(repeating: "\n", count: 39) + "a") == nil)
        #expect(Self.reply(String(repeating: "\n", count: 40) + "a") == .tooManyLines)
    }

    // MARK: UTF-8

    /// Ill-formed UTF-8 is refused, never decoded into another code point:
    /// an overlong slash is no slash.
    @Test func illFormedUTF8IsRefused() {
        let rows: [(String, [UInt8])] = [
            ("an overlong slash, 2 bytes", [0xC0, 0xAF]), ("an overlong slash, 3 bytes", [0xE0, 0x80, 0xAF]),
            ("an overlong slash, 4 bytes", [0xF0, 0x80, 0x80, 0xAF]), ("an overlong NUL", [0xC0, 0x80]), ("an overlong 2-byte form", [0xC1, 0xBF]),
            ("an overlong 3-byte form", [0xE0, 0x9F, 0xBF]), ("an overlong 4-byte form", [0xF0, 0x8F, 0xBF, 0xBF]),
            ("a high surrogate", [0xED, 0xA0, 0x80]), ("a low surrogate", [0xED, 0xB0, 0x80]), ("the last surrogate", [0xED, 0xBF, 0xBF]),
            ("a surrogate pair", [0xED, 0xA0, 0xBD, 0xED, 0xB1, 0x8D]),
            ("U+110000", [0xF4, 0x90, 0x80, 0x80]), ("a lead byte F5", [0xF5, 0x80, 0x80, 0x80]), ("a lead byte F7", [0xF7, 0xBF, 0xBF, 0xBF]),
            ("a 5-byte form", [0xF8, 0x88, 0x80, 0x80, 0x80]), ("a 6-byte form", [0xFC, 0x84, 0x80, 0x80, 0x80, 0x80]),
            ("FE", [0xFE]), ("FF", [0xFF]), ("a stray continuation", [0x80]), ("another stray continuation", [0xBF]),
            ("a stray continuation inside", [0x61, 0x80, 0x62]), ("a lead at the end", [0x61, 0xC2]),
            ("a 3-byte form cut", [0xE2, 0x82]), ("a 4-byte form cut", [0xF0, 0x9F, 0x98]), ("a byte order mark cut", [0xEF, 0xBB]),
            ("a 2-byte form with an ASCII second byte", [0xC2, 0x41]), ("a 3-byte form with an ASCII second byte", [0xE2, 0x28, 0xA1]),
            ("a 3-byte form with an ASCII third byte", [0xE2, 0x82, 0x28]), ("a 4-byte form with an ASCII second byte", [0xF0, 0x28, 0x8C, 0xBC]),
            ("a 4-byte form with an ASCII third byte", [0xF0, 0x90, 0x28, 0xBC]), ("a 4-byte form with an ASCII fourth byte", [0xF0, 0x9F, 0x98, 0x28]),
            ("two leads", [0xC2, 0xC2, 0x80]),
            ("a 3-byte form with a lead as its third byte", [0xE2, 0x82, 0xC2]), ("a 3-byte form ending FF", [0xE2, 0x82, 0xFF]),
            ("a 4-byte form with a lead as its third byte", [0xF0, 0x9F, 0xC2, 0x80]),
            ("a 4-byte form with a lead as its fourth byte", [0xF0, 0x9F, 0x98, 0xC2]),
            ("a 3-byte form with C0 as its third byte", [0xE2, 0x82, 0xC0]), ("a 3-byte form with 7F as its third byte", [0xE2, 0x82, 0x7F]),
            ("a 4-byte form with C0 as its third byte", [0xF0, 0x9F, 0xC0, 0x80]), ("a 4-byte form with 7F as its third byte", [0xF0, 0x9F, 0x7F, 0x80]),
            ("a 4-byte form with C0 as its fourth byte", [0xF0, 0x9F, 0x98, 0xC0]), ("a 4-byte form with 7F as its fourth byte", [0xF0, 0x9F, 0x98, 0x7F]),
        ]
        for (name, bytes) in rows {
            for text in [bytes, [0x61] + bytes, bytes + [0x62], Array("ok ".utf8) + bytes + Array(" ok".utf8)] {
                #expect(ReplyTextPolicy.replyRefusal(text) == .notUTF8, "\(name)")
                #expect(ReplyTextPolicy.contextRefusal(text) == .notUTF8, "\(name) in a context")
                #expect(Self.shown(text) == .notUTF8, "\(name) in a drawn context")
            }
        }
        #expect(rows.count == 42, "vacuity: every row runs")
    }

    /// Well-formed text at every edge of the encoding decodes to its code
    /// point, which the table then judges.
    @Test func wellFormedEdgesAreDecoded() {
        let rows: [([UInt8], ReplyTextPolicy.Refusal?)] = [
            ([0x7E], nil), ([0xC2, 0x80], .refusedScalar(row: 3)), ([0xC2, 0xA1], nil), ([0xDF, 0xBF], nil), ([0xE0, 0xA0, 0x80], nil),
            ([0xED, 0x9F, 0xBF], nil), ([0xEE, 0x80, 0x80], .refusedScalar(row: 18)), ([0xEF, 0xBF, 0xBD], nil),
            ([0xEF, 0xBF, 0xBF], .refusedScalar(row: 25)), ([0xF0, 0x90, 0x80, 0x80], .refusedScalar(row: 26)), ([0xF0, 0x9F, 0x80, 0x80], nil),
            ([0xF0, 0x9F, 0xAB, 0xBF], nil), ([0xF0, 0x9F, 0xAC, 0x80], .refusedScalar(row: 27)), ([0xF4, 0x8F, 0xBF, 0xBF], .refusedScalar(row: 27)),
        ]
        for (bytes, verdict) in rows {
            #expect(ReplyTextPolicy.replyRefusal([0x61] + bytes) == verdict, "\(bytes)")
        }
    }

    /// The decoder agrees with Swift's own UTF-8 validation on every 1- and
    /// 2-byte sequence and on every 3- and 4-byte lead with every second
    /// byte.
    @Test func theDecoderAgreesWithAnotherValidator() {
        func wellFormed(_ bytes: [UInt8]) -> Bool { Array(String(decoding: bytes, as: UTF8.self).utf8) == bytes }
        var sequences: [[UInt8]] = (0...255).map { [UInt8($0)] }
        for first in 0...255 { for second in 0...255 { sequences.append([UInt8(first), UInt8(second)]) } }
        for lead in 0xE0...0xEF { for second in 0...255 { for third: UInt8 in [0x80, 0xBF, 0x41] { sequences.append([UInt8(lead), UInt8(second), third]) } } }
        for lead in 0xF0...0xF7 {
            for second in 0...255 { for tail: UInt8 in [0x80, 0xBF] { sequences.append([UInt8(lead), UInt8(second), tail, tail]) } }
        }
        var disagreements: [[UInt8]] = []
        var wellFormedCount = 0
        for bytes in sequences {
            let refusedAsUTF8: Bool = ReplyTextPolicy.contextRefusal(bytes) == .notUTF8
            if refusedAsUTF8 == wellFormed(bytes), disagreements.count < 10 { disagreements.append(bytes) }
            if !refusedAsUTF8 { wellFormedCount += 1 }
        }
        #expect(disagreements.isEmpty, "\(disagreements)")
        #expect(sequences.count > 80_000 && wellFormedCount > 20_000, "vacuity: \(sequences.count) sequences, \(wellFormedCount) well-formed")
    }

    // MARK: Nothing is normalised

    /// Text Swift calls equal in its composed and decomposed forms is two
    /// texts: both are accepted, as their own bytes.
    @Test func composedAndDecomposedFormsAreBothAccepted() {
        let pairs: [(String, String)] = [("caf\u{E9}", "cafe\u{301}"), ("\u{C5}ngstr\u{F6}m", "A\u{30A}ngstro\u{308}m"),
                                         ("\u{AC00}", "\u{1100}\u{1161}"), ("\u{212B}", "\u{C5}")]
        for (one, other) in pairs {
            #expect(one == other, "Swift calls \(one.debugDescription) and \(other.debugDescription) equal")
            #expect(Self.bytes(one) != Self.bytes(other), "two byte forms")
            #expect(Self.reply(one) == nil && Self.reply(other) == nil, "both accepted")
        }
    }

    // MARK: Verdicts

    /// The first failure wins, in the documented order: bytes, UTF-8, the
    /// table, code points, lines, the leading rule.
    @Test func theFirstFailureWins() {
        #expect(ReplyTextPolicy.replyRefusal([UInt8](repeating: 0x00, count: 8_193)) == .tooManyBytes)
        #expect(ReplyTextPolicy.replyRefusal([0x00, 0xFF]) == .notUTF8, "ill-formed anywhere comes before a refused code point")
        #expect(ReplyTextPolicy.replyRefusal([0xFF, 0x00]) == .notUTF8)
        #expect(Self.reply("\u{0}" + String(repeating: "a", count: 2_001)) == .refusedScalar(row: 1))
        #expect(Self.reply(String(repeating: "a", count: 2_001) + "\u{200B}") == .refusedScalar(row: 12))
        #expect(Self.reply(String(repeating: "a\n", count: 1_000) + "a") == .tooManyScalars)
        #expect(Self.reply(String(repeating: "/\n", count: 40) + "a") == .tooManyLines)
        #expect(Self.reply(String(repeating: "\n", count: 40)) == .tooManyLines, "before the empty rule")
        #expect(Self.reply("/\u{FE0F}") == .refusedScalar(row: 21), "before the leading rule")
    }

    @Test func theRefusalCodesArePinned() {
        let refusals: [ReplyTextPolicy.Refusal] = [.tooManyBytes, .notUTF8, .refusedScalar(row: 1), .tooManyScalars, .tooManyLines, .empty,
                                                   .leading(.slash), .leading(.bang), .leading(.numberSign), .leading(.amp)]
        #expect(refusals.map(\.code) == ["bytes", "utf8", "scalar", "scalars", "lines", "empty", "sigil.slash", "sigil.bang", "sigil.hash",
                                         "sigil.amp"])
        #expect(ReplyTextPolicy.Refusal.refusedScalar(row: 27).code == "scalar", "the row is not in the code")
    }

    /// Ordinary replies are accepted as they are.
    @Test func ordinaryRepliesAreAccepted() {
        let texts: [String] = ["Run the tests again, please.", "yes", "No \u{2014} use the other branch.", "Merci \u{1F44D}",
                               "Line one\nLine two", "\u{4F60}\u{597D}", "x = 1; y = 2", "100% sure", "Ship it \u{1F680}\u{1F389}",
                               "\u{05E9}\u{05DC}\u{05D5}\u{05DD}", "\u{0645}\u{0631}\u{062D}\u{0628}\u{0627}"]
        for text in texts {
            #expect(Self.reply(text) == nil, "\(text.debugDescription)")
        }
    }
}
// MARK: - END REPLY TEXT POLICY

/// The phone runs the very same suite: the region between the markers is
/// byte-identical in both files (like the signing vectors' twins), so a row
/// changed on one device alone fails here.
struct ReplyTextPolicyTwinTests {
    static let macFile = "Tests/NapCatTests/ReplyTextPolicyTests.swift"
    static let phoneFile = "ios/NapCatPhone/NapCatPhoneTests/ReplyTextPolicyTests.swift"
    static let opening = "\n// MARK: - BEGIN REPLY TEXT POLICY\n"
    static let closing = "\n// MARK: - END REPLY TEXT POLICY\n"

    /// The one region from the opening marker line through the closing one,
    /// or nil when either marker is missing or doubled.
    static func region(_ text: String) -> String? {
        guard ApprovalChannelStructureTests.count(opening, in: text) == 1, ApprovalChannelStructureTests.count(closing, in: text) == 1,
              let start = text.range(of: opening), let end = text.range(of: closing, range: start.upperBound..<text.endIndex)
        else { return nil }
        return String(text[start.lowerBound..<end.upperBound])
    }

    static func file(_ path: String) throws -> String {
        try String(contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent(path), encoding: .utf8)
    }

    @Test func thePhoneRunsTheSameRules() throws {
        let mac = try #require(Self.region(try Self.file(Self.macFile)))
        let phone = try #require(Self.region(try Self.file(Self.phoneFile)))
        let whole: Bool = mac.contains("@Suite struct ReplyTextPolicyTests {") && mac.contains("static let rows: [Row] = [")
            && mac.contains("func ordinaryRepliesAreAccepted()")
        #expect(whole && mac.count > 15_000, "vacuity: the whole suite is compared (\(mac.count))")
        #expect(mac == phone, "the phone's reply text rules drifted from the Mac's — keep the twins alike")
        // The comparison bites: one changed bound, a dropped row, a second
        // region, a missing end.
        let bound = mac.replacingOccurrences(of: "Row(row: 12, first: 0x2000, last: 0x200F,", with: "Row(row: 12, first: 0x2000, last: 0x200E,")
        #expect(bound != mac && bound != phone)
        let dropped = mac.replacingOccurrences(of: "(\"a 3-byte form cut\", [0xE2, 0x82]), ", with: "")
        #expect(dropped != mac && dropped != phone)
        #expect(Self.region("x" + Self.opening + "a" + Self.closing + Self.opening + "b" + Self.closing) == nil)
        #expect(Self.region("x" + Self.opening + "a") == nil)
    }
}

/// The reply wire's four files read bytes and numbers only (Mac only: it
/// reads the sources); the link's frames (#377) joined the three. No file names a character property of the operating
/// system or of Swift's string type, a case or locale mapping, a
/// normalisation, or a hashed collection, so no verdict, token or name
/// depends on the system it runs on.
struct ReplyWireSourceScanTests {
    static let files = ["ReplyWire.swift", "ReplySigning.swift", "ReplyTextPolicy.swift", "ReplyFrames.swift"]

    /// Character properties, case and locale mappings, normalisation.
    static let propertyTokens = ["Character", "properties", "Properties", "isWhitespace", "isNewline", "isLetter", "isNumber",
                                 "isPunctuation", "isSymbol", "isCased", "isUppercase", "isLowercase", "isASCII", "isHexDigit",
                                 "isWholeNumber", "lowercased", "uppercased", "capitalized", "localized", "Locale", "precomposed",
                                 "decomposed", "normaliz", "Normaliz", "unicodeScalars", "UnicodeScalar", "Unicode.", "generalCategory",
                                 "compare(", "caseInsensitive", "NSString", "Foundation"]
    /// Hashed collections.
    static let hashedTokens = ["Set<", "Set(", ": Set", "Dictionary", "[String:", "[String :", "Hashable", "Hasher", "hashValue",
                               "hash(into", "NSSet", "NSDictionary"]

    static func hits(_ code: String) -> [String] {
        (Self.propertyTokens + Self.hashedTokens).filter { code.contains($0) }
    }

    @Test func theReplyFilesReadBytesAndNumbersOnly() throws {
        var read = 0
        for file in Self.files {
            let code: String = try WireContractTests.wireCode(file)
            read += code.count
            #expect(Self.hits(code).isEmpty, "\(file): \(Self.hits(code))")
        }
        #expect(read > 30_000, "vacuity: the four files are read (\(read))")
        let policy: String = try WireContractTests.wireCode("ReplyTextPolicy.swift")
        #expect(policy.contains("static func decoded(_ bytes: [UInt8]) -> [UInt32]?"), "vacuity: the policy decodes bytes itself")
        // The scan can fail: each token, added to a file, is seen.
        for token in Self.propertyTokens + Self.hashedTokens {
            #expect(Self.hits(policy + "\nlet zz = " + token + "\n").contains(token), "'\(token)' was not seen")
        }
        let lines: [String] = ["let zz = text.unicodeScalars.first?.properties.isWhitespace", "let zz: Set<String> = []",
                               "let zz: [String: Int] = [:]", "let zz = Character(\"a\").isLetter", "let zz = token.lowercased() == x"]
        for line in lines {
            #expect(!Self.hits(policy + "\n" + line + "\n").isEmpty, "'\(line)' was not seen")
        }
        // Over-match controls: names that only look like a token.
        #expect(Self.hits("let offset = 1; let isSlot = true; let reserveCapacity = 2; let scalars = [1]").isEmpty)
    }
}
