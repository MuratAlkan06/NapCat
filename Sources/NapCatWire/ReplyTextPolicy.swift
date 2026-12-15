// NapCatWire — F4 replies: the TEXT RULES a reply's bytes must meet, and the
// variant an offer's context must meet (issue #357). Design:
// design/remote-approvals.md, "Replies: the wire core".
//
// The phone holds its composer to these rules and the Mac refuses any reply
// that breaks one. Nothing is repaired: a text is accepted exactly as it is,
// or refused whole.
//
// PURE — no imports, no I/O. The rules read the text's bytes alone: the
// UTF-8 is decoded here, strictly, and each code point is compared by its
// number with the table compiled in below. No character property of the
// operating system or of Swift's string type is used and nothing is
// normalised, so the Mac and the phone give every text the same verdict.
// `ReplyTextPolicyTests` pins every row on both devices.
//
// A reply is accepted only when, checked in this order:
// 1. it is at most 8,192 bytes;
// 2. it is well-formed UTF-8: no overlong form, no encoded surrogate,
//    nothing above U+10FFFF, no stray or missing continuation byte;
// 3. no code point is one the table refuses (`refusedRanges`); U+FE0F is
//    accepted only directly after an accepted code point at or above U+0080
//    that is not itself U+FE0F;
// 4. it holds at most 2,000 code points;
// 5. it holds at most 40 lines: its line feeds, plus one;
// 6. it holds something besides spaces (U+0020) and line feeds (U+000A),
//    and the first code point that is neither is not `/`, `!`, `#` or `&`.
// An offer's context is accepted when it meets rule 2: it is well-formed
// UTF-8 (issue #369).
//
// The phone draws an offer's context only when, checked in this order, it
// is at most 4,096 bytes, the context rule accepts it, and it holds at most
// 1,500 code points and at most 30 lines (issue #362): its line breaks,
// plus one. A line break is any one of U+000A to U+000D, U+0085, U+2028
// and U+2029, so a carriage return and a line feed are two. The context
// rule itself has no cap. A context the phone draws is shown exactly as
// received.

/// The reply text rules and the context variant, shared by the phone and
/// the Mac.
public enum ReplyTextPolicy {
    // MARK: - Caps

    /// The most bytes a reply holds.
    public static let maxByteCount = 8_192
    /// The most code points a reply holds.
    public static let maxScalarCount = 2_000
    /// The most lines a reply holds: its line feeds, plus one.
    public static let maxLineCount = 40

    /// The most bytes of an offer's context the phone draws.
    public static let maxShownContextByteCount = 4_096
    /// The most code points of an offer's context the phone draws.
    public static let maxShownContextScalarCount = 1_500
    /// The most lines of an offer's context the phone draws: its line
    /// breaks (`shownContextLineBreaks`), plus one.
    public static let maxShownContextLineCount = 30
    /// The code points that each end a line of an offer's context the
    /// phone draws, in code point order: line feed, line tabulation, form
    /// feed, carriage return, next line, line separator and paragraph
    /// separator. A carriage return and the line feed after it are two.
    public static let shownContextLineBreaks: [UInt32] = [0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029]

    // MARK: - Verdicts

    /// Why a text is refused: the closed vocabulary, first failure first.
    public enum Refusal: Equatable, Sendable {
        /// More than `maxByteCount` bytes.
        case tooManyBytes
        /// Not well-formed UTF-8.
        case notUTF8
        /// A code point the table refuses; `row` is its row in
        /// `refusedRanges`, counted from 1.
        case refusedScalar(row: Int)
        /// More than `maxScalarCount` code points.
        case tooManyScalars
        /// More than `maxLineCount` lines.
        case tooManyLines
        /// Nothing besides spaces and line feeds, or nothing at all.
        case empty
        /// The first code point besides spaces and line feeds is a sigil.
        case leading(Sigil)

        /// The refusal's closed code.
        public var code: String {
            switch self {
            case .tooManyBytes: "bytes"
            case .notUTF8: "utf8"
            case .refusedScalar: "scalar"
            case .tooManyScalars: "scalars"
            case .tooManyLines: "lines"
            case .empty: "empty"
            case .leading(let sigil): "sigil." + sigil.name
            }
        }
    }

    /// The code points a reply may not open with, after any spaces and line
    /// feeds.
    public enum Sigil: CaseIterable, Sendable {
        /// U+002F `/`.
        case slash
        /// U+0021 `!`.
        case bang
        /// U+0023 `#`.
        case numberSign
        /// U+0026 `&`.
        case amp

        public var scalar: UInt32 {
            switch self {
            case .slash: 0x2F
            case .bang: 0x21
            case .numberSign: 0x23
            case .amp: 0x26
            }
        }

        public var name: String {
            switch self {
            case .slash: "slash"
            case .bang: "bang"
            case .numberSign: "hash"
            case .amp: "amp"
            }
        }
    }

    // MARK: - The table

    /// One row of the table: the code points `first` through `last`, both
    /// included, are refused.
    public struct RefusedRange: Equatable, Sendable {
        public let first: UInt32
        public let last: UInt32
    }

    /// The code points a reply may not hold, one range per row, in code
    /// point order. Every code point that no row holds is accepted. Above
    /// U+FFFF only U+1F000 to U+1FAFF (the pictograph and symbol blocks) are
    /// accepted.
    public static let refusedRanges: [RefusedRange] = [
        RefusedRange(first: 0x0000, last: 0x0009),      // C0 controls, TAB included
        RefusedRange(first: 0x000B, last: 0x001F),      // C0 controls, CR and ESC included
        RefusedRange(first: 0x007F, last: 0x009F),      // DELETE and the C1 controls
        RefusedRange(first: 0x00A0, last: 0x00A0),      // no-break space
        RefusedRange(first: 0x00AD, last: 0x00AD),      // soft hyphen
        RefusedRange(first: 0x034F, last: 0x034F),      // combining grapheme joiner
        RefusedRange(first: 0x061C, last: 0x061C),      // Arabic letter mark
        RefusedRange(first: 0x115F, last: 0x1160),      // Hangul fillers
        RefusedRange(first: 0x1680, last: 0x1680),      // Ogham space mark
        RefusedRange(first: 0x17B4, last: 0x17B5),      // Khmer inherent vowels
        RefusedRange(first: 0x180B, last: 0x180F),      // Mongolian variation selectors, vowel separator
        RefusedRange(first: 0x2000, last: 0x200F),      // spaces, zero-width space and joiners, direction marks
        RefusedRange(first: 0x2028, last: 0x202F),      // line and paragraph separators, embeddings, overrides
        RefusedRange(first: 0x205F, last: 0x206F),      // mathematical space, word joiner, invisible operators, isolates
        RefusedRange(first: 0x2800, last: 0x2800),      // Braille pattern blank
        RefusedRange(first: 0x3000, last: 0x3000),      // ideographic space
        RefusedRange(first: 0x3164, last: 0x3164),      // Hangul filler
        RefusedRange(first: 0xE000, last: 0xF8FF),      // private use
        RefusedRange(first: 0xFDD0, last: 0xFDEF),      // noncharacters
        RefusedRange(first: 0xFE00, last: 0xFE0E),      // variation selectors 1 to 15
        RefusedRange(first: 0xFE0F, last: 0xFE0F),      // variation selector 16, but after an accepted non-ASCII code point
        RefusedRange(first: 0xFEFF, last: 0xFEFF),      // byte order mark
        RefusedRange(first: 0xFFA0, last: 0xFFA0),      // halfwidth Hangul filler
        RefusedRange(first: 0xFFF0, last: 0xFFFC),      // specials
        RefusedRange(first: 0xFFFE, last: 0xFFFF),      // noncharacters
        RefusedRange(first: 0x10000, last: 0x1EFFF),    // supplementary scripts below the pictographs
        RefusedRange(first: 0x1FB00, last: 0x10FFFF),   // everything above the pictographs
    ]

    static let tab: UInt32 = 0x09
    static let lineFeed: UInt32 = 0x0A
    static let space: UInt32 = 0x20
    static let variationSelector16: UInt32 = 0xFE0F

    // MARK: - The rules

    /// Why a reply may not carry `text`, or nil when it may.
    public static func replyRefusal(_ text: [UInt8]) -> Refusal? {
        guard text.count <= maxByteCount else { return .tooManyBytes }
        guard let scalars = decoded(text) else { return .notUTF8 }
        if let row = firstRefusedRow(scalars, acceptingTab: false) { return .refusedScalar(row: row) }
        guard scalars.count <= maxScalarCount else { return .tooManyScalars }
        guard scalars.filter({ $0 == lineFeed }).count + 1 <= maxLineCount else { return .tooManyLines }
        guard let first = scalars.first(where: { $0 != space && $0 != lineFeed }) else { return .empty }
        if let sigil = Sigil.allCases.first(where: { $0.scalar == first }) { return .leading(sigil) }
        return nil
    }

    /// Why an offer may not show `text` as its context, or nil when it may:
    /// well-formed UTF-8, every code point kept as it is.
    public static func contextRefusal(_ text: [UInt8]) -> Refusal? {
        guard decoded(text) != nil else { return .notUTF8 }
        return nil
    }

    /// Why the phone may not draw `text` as an offer's context, or nil when
    /// it may: at most `maxShownContextByteCount` bytes, then the context
    /// rule (`contextRefusal`), then at most `maxShownContextScalarCount`
    /// code points and at most `maxShownContextLineCount` lines, a line
    /// ended by each code point of `shownContextLineBreaks`.
    public static func shownContextRefusal(_ text: [UInt8]) -> Refusal? {
        guard text.count <= maxShownContextByteCount else { return .tooManyBytes }
        if let refusal = contextRefusal(text) { return refusal }
        guard let scalars = decoded(text) else { return .notUTF8 }
        guard scalars.count <= maxShownContextScalarCount else { return .tooManyScalars }
        let lineBreaks = scalars.filter { shownContextLineBreaks.contains($0) }.count
        guard lineBreaks + 1 <= maxShownContextLineCount else { return .tooManyLines }
        return nil
    }

    /// The row that refuses `scalar` when `previous` comes directly before
    /// it (nil: it comes first), or nil when no row refuses it. U+FE0F is
    /// accepted directly after an accepted code point at or above U+0080
    /// that is not itself U+FE0F; with `acceptingTab`, U+0009 is accepted.
    public static func refusingRow(_ scalar: UInt32, after previous: UInt32?, acceptingTab: Bool) -> Int? {
        if acceptingTab && scalar == tab { return nil }
        if scalar == variationSelector16, let previous, previous >= 0x80, previous != variationSelector16,
           refusingRow(previous, after: nil, acceptingTab: acceptingTab) == nil {
            return nil
        }
        guard let index = refusedRanges.firstIndex(where: { $0.first <= scalar && scalar <= $0.last }) else { return nil }
        return index + 1
    }

    /// The row that refuses the first refused code point of `scalars`.
    static func firstRefusedRow(_ scalars: [UInt32], acceptingTab: Bool) -> Int? {
        var previous: UInt32?
        for scalar in scalars {
            if let row = refusingRow(scalar, after: previous, acceptingTab: acceptingTab) { return row }
            previous = scalar
        }
        return nil
    }

    /// The code points of well-formed UTF-8 `bytes`, decoded strictly by
    /// the table of well-formed byte sequences, or nil for any other bytes:
    /// an overlong form, an encoded surrogate, a code point above U+10FFFF,
    /// a stray, missing or wrong continuation byte.
    static func decoded(_ bytes: [UInt8]) -> [UInt32]? {
        var scalars: [UInt32] = []
        scalars.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            let lead = bytes[index]
            let length: Int
            var scalar: UInt32
            // The range of the byte after the lead; every later byte is 0x80
            // to 0xBF.
            var low: UInt8 = 0x80
            var high: UInt8 = 0xBF
            switch lead {
            case 0x00...0x7F:
                scalars.append(UInt32(lead))
                index += 1
                continue
            case 0xC2...0xDF:
                length = 2
                scalar = UInt32(lead & 0x1F)
            case 0xE0:
                length = 3
                scalar = UInt32(lead & 0x0F)
                low = 0xA0
            case 0xE1...0xEC, 0xEE...0xEF:
                length = 3
                scalar = UInt32(lead & 0x0F)
            case 0xED:
                length = 3
                scalar = UInt32(lead & 0x0F)
                high = 0x9F
            case 0xF0:
                length = 4
                scalar = UInt32(lead & 0x07)
                low = 0x90
            case 0xF1...0xF3:
                length = 4
                scalar = UInt32(lead & 0x07)
            case 0xF4:
                length = 4
                scalar = UInt32(lead & 0x07)
                high = 0x8F
            default:
                return nil
            }
            guard bytes.count - index >= length else { return nil }
            for offset in 1..<length {
                let byte = bytes[index + offset]
                guard byte >= (offset == 1 ? low : 0x80), byte <= (offset == 1 ? high : 0xBF) else { return nil }
                scalar = scalar << 6 | UInt32(byte & 0x3F)
            }
            scalars.append(scalar)
            index += length
        }
        return scalars
    }
}
