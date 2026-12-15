// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

/// F4 replies on the Mac (#371): the offer's context gate, row by row and
/// over seeded tails. The context is the end of the tail the link claims,
/// byte for byte, or nothing: the whole tail at most 16 KiB and well-formed
/// UTF-8, then its longest end on a code point that the phone's own drawn
/// context rule accepts. Every code point of a well-formed tail is kept
/// exactly as received. The label is kept as it stands, or not at all. Code
/// points outside printable ASCII are written below as escapes.
struct ReplyOfferContextTests {
    typealias Gate = ReplyOfferContext

    static func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }

    /// The text of these code points (a literal cannot spell a
    /// noncharacter).
    static func scalars(_ values: [UInt32]) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: values.compactMap(Unicode.Scalar.init))
        return String(view)
    }

    /// The context the gate gives `tail`, and its state.
    static func context(_ tail: [UInt8]) -> (bytes: [UInt8], state: ReplyWire.ContextState) { Gate.context(of: tail) }

    /// Whether the gate gives `tail` exactly `bytes`, in `state`.
    static func gives(_ tail: [UInt8], _ bytes: [UInt8], _ state: ReplyWire.ContextState) -> Bool {
        let result = Gate.context(of: tail)
        return result.bytes == bytes && result.state == state
    }

    /// The shown digest over exactly `label`, `context` and `state`, taken
    /// here from the wire's builder.
    static func digest(label: [UInt8], context: [UInt8], state: ReplyWire.ContextState) throws -> [UInt8] {
        Array(SHA256.hash(data: try #require(ReplySigning.offerShownInput(label: label, context: context, contextState: state))))
    }

    /// The offsets at which `tail`'s code points start, read here through
    /// Swift's own decoding of well-formed UTF-8.
    static func codePointStarts(_ tail: [UInt8]) -> [Int] {
        var starts: [Int] = []
        var offset = 0
        for scalar in String(decoding: tail, as: UTF8.self).unicodeScalars {
            starts.append(offset)
            offset += String(scalar).utf8.count
        }
        return starts
    }

    // MARK: - Shown whole, byte for byte

    /// A tail within the caps is the context whole, every code point exactly
    /// as received; each row names one.
    @Test func aTailWithinTheCapsIsShownWholeByteForByte() throws {
        let rows: [(String, String)] = [
            ("words", "All tests pass."),
            ("NUL", "before\u{0}after"),
            ("ESC", "\u{1B}[31mred\u{1B}[0m"),
            ("CR", "one\rtwo"),
            ("TAB", "a\tb"),
            ("CR LF", "one\r\ntwo\r\n"),
            ("zero-width space", "no\u{200B}space"),
            ("right-to-left override", "abc\u{202E}def"),
            ("left-to-right isolate", "\u{2066}isolated\u{2069}"),
            ("byte order mark, leading", "\u{FEFF}text"),
            ("tag character", "flag\u{E0041}"),
            ("variation selector 16, leading", "\u{FE0F}after"),
            ("private use", "\u{E000}\u{F8FF}"),
            ("decomposed letter", "e\u{301}t\u{E9}"),
            ("joined emoji", "\u{1F469}\u{200D}\u{1F4BB}"),
            ("no-break space and soft hyphen", "a\u{A0}b\u{AD}c"),
            ("next line", "a\u{85}b"),
            ("line and paragraph separators", "a\u{2028}b\u{2029}c"),
            ("line tabulation and form feed", "a\u{B}b\u{C}c"),
            ("DELETE and a C1 control", "a\u{7F}b\u{9B}c"),
            ("noncharacters", Self.scalars([0xFDD0, 0xFFFE, 0x10FFFF])),
            ("a supplementary letter", "\u{10400}"),
            ("one byte", "a"),
        ]
        for (name, text) in rows {
            let tail = Self.bytes(text)
            let shown = Self.context(tail)
            #expect(shown.bytes == tail && shown.state == .shown, "\(name)")
        }
    }

    // MARK: - Suppressed: exactly an empty, a long or an ill-formed tail

    /// No context exactly when the tail is empty, longer than 16,384 bytes,
    /// or not well-formed UTF-8 anywhere (in the part that would be shown
    /// or the part that would not); a suppressed context is empty.
    @Test func noContextExactlyForAnEmptyALongOrAnIllFormedTail() throws {
        #expect(Gate.maxTailByteCount == 16_384)
        let empty = Self.context([])
        #expect(empty.bytes.isEmpty && empty.state == .suppressed, "empty")
        let longest = Self.context([UInt8](repeating: 0x61, count: 16_384))
        #expect(longest.state == .cut && longest.bytes == [UInt8](repeating: 0x61, count: ReplyTextPolicy.maxShownContextScalarCount),
                "16,384 bytes are read")
        let over = Self.context([UInt8](repeating: 0x61, count: 16_385))
        #expect(over.bytes.isEmpty && over.state == .suppressed, "16,385 bytes are not")
        let illFormed: [(String, [UInt8])] = [
            ("a stray continuation byte", [0x80]),
            ("an overlong slash", [0xC0, 0xAF]),
            ("an encoded surrogate", [0xED, 0xA0, 0x80]),
            ("above U+10FFFF", [0xF4, 0x90, 0x80, 0x80]),
            ("a lead byte with no continuation", [0xE2, 0x82]),
            ("a byte never in UTF-8", [0xFF]),
        ]
        let words = Self.bytes(String(repeating: "word ", count: 400))
        for (name, bad) in illFormed {
            for (place, tail) in [("alone", bad), ("in the part not shown", bad + words), ("in the part shown", words + bad),
                                  ("between", words + bad + words)] {
                let result = Self.context(tail)
                #expect(result.bytes.isEmpty && result.state == .suppressed, "\(name), \(place)")
            }
        }
        // The same tails, well-formed, give a context: the ill-formed byte is
        // what suppressed them.
        let control = Self.context(words + words)
        #expect(control.state == .cut && !control.bytes.isEmpty, "vacuity: the words alone are cut, not suppressed")
        let atEdge = Self.context([UInt8](repeating: 0x61, count: 16_383) + [0xC3])
        #expect(atEdge.state == .suppressed, "a lead byte cut off at the tail's end")
    }

    // MARK: - The cut: the longest end within each cap

    /// Each of the drawn context's three caps at its number and one past it:
    /// at the number the tail is shown whole; one past it, the longest end
    /// within the cap, cut.
    @Test func theCutIsTheLongestEndWithinEachCap() throws {
        let emoji = "\u{1F600}"
        // Bytes: 1,024 four-byte code points are 4,096 bytes.
        let bytesAt = Self.bytes(String(repeating: emoji, count: 1_024))
        #expect(Self.gives(bytesAt, bytesAt, .shown), "4,096 bytes")
        let bytesOver = Self.bytes("a" + String(repeating: emoji, count: 1_024))
        #expect(Self.gives(bytesOver, bytesAt, .cut), "4,097 bytes")
        // The byte cap inside a code point: the end starts at the next one.
        let straddling = Self.bytes(String(repeating: emoji, count: 1_024) + "abc")
        let after = Self.bytes(String(repeating: emoji, count: 1_023) + "abc")
        #expect(Self.gives(straddling, after, .cut), "the 4,096th byte back inside a code point")
        // Code points: 1,500 one-byte code points, then 1,501.
        let pointsAt = [UInt8](repeating: 0x61, count: 1_500)
        #expect(Self.gives(pointsAt, pointsAt, .shown), "1,500 code points")
        #expect(Self.gives([0x62] + pointsAt, pointsAt, .cut), "1,501 code points")
        let twoByte = Self.bytes(String(repeating: "\u{E9}", count: 1_500))
        #expect(Self.gives(Self.bytes("\u{E9}") + twoByte, twoByte, .cut),
                "1,501 two-byte code points: the end starts on a lead byte")
        // Lines: 29 breaks of each kind are 30 lines; 30 breaks are 31.
        for scalar in ReplyTextPolicy.shownContextLineBreaks {
            let mark = String(Character(try #require(Unicode.Scalar(scalar))))
            let at = Self.bytes(String(repeating: "w" + mark, count: 29) + "end")
            #expect(Self.gives(at, at, .shown), "29 of U+\(String(scalar, radix: 16))")
            let over = Self.bytes("w" + mark) + at
            #expect(Self.gives(over, at, .cut), "30 of U+\(String(scalar, radix: 16))")
        }
        // A carriage return and a line feed are two breaks: fifteen pairs
        // are 31 lines, and the end starts at the first pair's line feed.
        let pairs = Self.bytes(String(repeating: "x\r\n", count: 15))
        #expect(Self.gives(pairs, Array(pairs.dropFirst(2)), .cut), "15 CR LF")
        let fourteen = Self.bytes(String(repeating: "x\r\n", count: 14) + "x\r")
        #expect(Self.gives(fourteen, fourteen, .shown), "14 CR LF and a CR")
    }

    /// The caps are read in the wire's order and the cut keeps to the first
    /// that binds: many one-byte lines bind by lines, long text by code
    /// points, wide code points by bytes.
    @Test func whicheverCapBindsFirstDecidesTheCut() throws {
        let lines = Self.bytes(String(repeating: "\n", count: 100))
        #expect(Self.gives(lines, [UInt8](repeating: 0x0A, count: 29), .cut))
        let text = Self.bytes(String(repeating: "abcd ", count: 1_000))
        let cut = Self.context(text)
        #expect(cut.state == .cut && cut.bytes == Array(text.suffix(1_500)))
        let wide = Self.bytes(String(repeating: "\u{20AC}", count: 1_400))
        #expect(Self.gives(wide, Array(wide.suffix(4_095)), .cut), "1,365 three-byte code points")
    }

    // MARK: - The label

    /// The label is kept exactly as it stands when it is ASCII the label
    /// rule admits on the wire; otherwise the offer has none. It is never
    /// trimmed, collapsed, cut or repaired, and it never moves the context.
    @Test func theLabelIsKeptAsItStandsOrNotAtAll() throws {
        let tail = Self.bytes("All tests pass.")
        let rows: [(String, [UInt8], Bool)] = [
            ("a label", Self.bytes("Project (2)"), true),
            ("letters, digits and the label's marks", Self.bytes("a.b_c-d (e) & f + g, 7"), true),
            ("64 bytes", [UInt8](repeating: 0x61, count: 64), true),
            ("65 bytes", [UInt8](repeating: 0x61, count: 65), false),
            ("two spaces inside", Self.bytes("a  b"), false),
            ("a leading space", Self.bytes(" a"), false),
            ("a trailing space", Self.bytes("a "), false),
            ("a tab", Self.bytes("a\tb"), false),
            ("a slash", Self.bytes("a/b"), false),
            ("no letter or digit", Self.bytes("()"), false),
            ("a non-ASCII letter", Self.bytes("caf\u{E9}"), false),
            ("ill-formed bytes", [0x61, 0xC0, 0xAF], false),
            ("a NUL", [0x61, 0x00], false),
            ("none", [], false),
        ]
        for (name, label, kept) in rows {
            let shown = try #require(Gate.shown(label: label, tail: tail), "\(name)")
            #expect(shown.label == (kept ? label : []), "\(name)")
            #expect(Gate.keeps(label: label) == (kept || label.isEmpty), "\(name)")
            #expect(shown.context == tail && shown.contextState == .shown, "\(name): the label never moves the context")
        }
    }

    // MARK: - The shown digest

    /// The shown digest is SHA-256 of the wire's shown input over exactly
    /// the label, the context and the state the record carries: never over
    /// the tail that was cut, nor over a label that was not kept.
    @Test func theDigestCoversExactlyTheBytesTheRecordCarries() throws {
        let rows: [(String, [UInt8], [UInt8])] = [
            ("shown", Self.bytes("Project"), Self.bytes("All tests pass.")),
            ("cut", Self.bytes("Project"), [UInt8](repeating: 0x61, count: 2_000)),
            ("suppressed", Self.bytes("Project"), []),
            ("a label not kept", Self.bytes("a  b"), Self.bytes("done")),
            ("ill-formed", [], [0x61, 0xFF]),
        ]
        for (name, label, tail) in rows {
            let shown = try #require(Gate.shown(label: label, tail: tail), "\(name)")
            let expected = try Self.digest(label: shown.label, context: shown.context, state: shown.contextState)
            #expect(shown.digest == expected && shown.digest.count == 32, "\(name)")
        }
        let cut = try #require(Gate.shown(label: [], tail: [UInt8](repeating: 0x61, count: 2_000)))
        let uncut: [UInt8] = try Self.digest(label: [], context: [UInt8](repeating: 0x61, count: 2_000), state: .cut)
        #expect(cut.digest != uncut,
                "not over the tail before the cut")
    }

    // MARK: - Never printed

    /// The shown value prints, debug-prints, dumps and reflects as its type's
    /// name: no byte of the label, the context or the digest.
    @Test func theShownValuePrintsAsItsTypeName() throws {
        let shown = try #require(Gate.shown(label: Self.bytes("Neutral label"), tail: Self.bytes("plain neutral words")))
        let hex = shown.digest.map { String(format: "%02x", $0) }.joined()
        #expect(Mirror(reflecting: shown).children.isEmpty)
        var dumped = ""
        dump(shown, to: &dumped)
        for text in [String(describing: shown), String(reflecting: shown), "\(shown)", dumped] {
            #expect(text.contains("ReplyOfferShown") && !text.contains("neutral") && !text.contains("Neutral") && !text.contains(hex), "\(text)")
        }
        // Described and debug-described as exactly the type's name.
        #expect(String(describing: shown) == "ReplyOfferShown")
        #expect(String(reflecting: shown) == "ReplyOfferShown")
    }

    // MARK: - Over seeded tails

    /// A small seeded generator, so a failure names the tail that made it.
    struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// The pieces a seeded tail is made of: words and spaces; one code point
    /// from the start, the middle and the end of each row the reply table
    /// refuses (surrogates aside); every line break and CR LF; and code
    /// points of two, three and four bytes, so a cap edge falls inside one.
    static let pieces: [[UInt8]] = {
        var scalars: [UInt32] = [0x61, 0x20, 0x30, 0x2E, 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029, 0xE9, 0x20AC, 0x1F600, 0x10400]
        for row in ReplyTextPolicy.refusedRanges {
            scalars += [row.first, row.first + (row.last - row.first) / 2, row.last]
        }
        var pieces: [[UInt8]] = scalars.filter { !(0xD800...0xDFFF).contains($0) }.compactMap { Unicode.Scalar($0) }
            .map { Array(String($0).utf8) }
        pieces.append(Array("\r\n".utf8))
        pieces.append(Array("word ".utf8))
        return pieces
    }()

    /// One seeded tail: mostly near the caps (code points around 1,500,
    /// bytes around 4,096, lines around 30), some short, a few long; one in
    /// twenty with an ill-formed byte somewhere.
    static func tail(_ random: inout SplitMix) -> [UInt8] {
        let shape = Int.random(in: 0..<20, using: &random)
        let count: Int = switch shape {
        case 0..<4: Int.random(in: 0...60, using: &random)
        case 4..<17: Int.random(in: 1_300...1_700, using: &random)
        default: Int.random(in: 3_000...5_000, using: &random)
        }
        let lineWeight = Int.random(in: 0...3, using: &random)
        var tail: [UInt8] = []
        tail.reserveCapacity(count * 2)
        for _ in 0..<count {
            let roll = Int.random(in: 0..<100, using: &random)
            if roll < 55 {
                tail.append(UInt8.random(in: 0x61...0x7A, using: &random))
            } else if roll < 55 + lineWeight {
                tail += [[0x0A], [0x0D, 0x0A], Array("\u{2028}".utf8), Array("\u{85}".utf8)][Int.random(in: 0..<4, using: &random)]
            } else {
                tail += pieces[Int.random(in: 0..<pieces.count, using: &random)]
            }
        }
        if shape == 19, !tail.isEmpty {
            let bad: [[UInt8]] = [[0x80], [0xC0, 0xAF], [0xED, 0xA0, 0x80], [0xFF], [0xF4, 0x90, 0x80, 0x80]]
            tail.insert(contentsOf: bad[Int.random(in: 0..<bad.count, using: &random)], at: Int.random(in: 0...tail.count, using: &random))
        }
        return tail
    }

    /// Over 10,000 seeded tails: every context is empty and suppressed
    /// exactly for an empty, long or ill-formed tail; otherwise it is an end
    /// of the tail byte for byte, starts on a code point, is accepted by the
    /// phone's drawn context rule, and is the longest such end (one code
    /// point more is refused); it is `shown` exactly when it is the whole
    /// tail, and its digest covers exactly its bytes.
    @Test func overTenThousandSeededTailsTheContextIsTheLongestDrawnEnd() throws {
        var random = SplitMix(state: 0x0371_0371_0371_0371)
        var tally: [String: Int] = [:]
        for index in 0..<10_000 {
            let tail = Self.tail(&random)
            let (context, state) = Self.context(tail)
            let wellFormed = ReplyTextPolicy.contextRefusal(tail) == nil
            guard !tail.isEmpty, tail.count <= Gate.maxTailByteCount, wellFormed else {
                #expect(context.isEmpty && state == .suppressed, "tail \(index): suppressed")
                tally["suppressed", default: 0] += 1
                continue
            }
            tally[state.token, default: 0] += 1
            #expect(!context.isEmpty && context.count <= tail.count, "tail \(index): not empty")
            #expect(Array(tail.suffix(context.count)) == context, "tail \(index): an end of the tail, byte for byte")
            let start = tail.count - context.count
            let starts: [Int] = Self.codePointStarts(tail)
            let position: Int? = starts.firstIndex(of: start)
            #expect(position != nil, "tail \(index): starts on a code point")
            #expect(ReplyTextPolicy.shownContextRefusal(context) == nil, "tail \(index): the drawn context's rule accepts it")
            #expect(state == (context.count == tail.count ? .shown : .cut), "tail \(index): shown exactly when whole")
            if let position, position > 0 {
                #expect(ReplyTextPolicy.shownContextRefusal(Array(tail[starts[position - 1]...])) != nil,
                        "tail \(index): one code point more is refused")
            }
            if index % 50 == 0 {
                let shown = try #require(Gate.shown(label: [], tail: tail))
                let expected: [UInt8] = try Self.digest(label: [], context: context, state: state)
                #expect(shown.context == context && shown.digest == expected, "tail \(index)")
            }
        }
        // Vacuity: the seeds reach every outcome, and each cap binds.
        #expect((tally["shown"] ?? 0) > 1_000 && (tally["cut"] ?? 0) > 1_000 && (tally["suppressed"] ?? 0) > 200, "\(tally)")
    }
}
