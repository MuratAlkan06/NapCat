import CoreText
import Foundation
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// The request screen's input drawing (F4 S3, design review): a wrapped
/// line must never hide whether a space stood at the break, and a wrap the
/// screen made must never read as a line break the input holds.
///
/// Why marks, and why these:
///
/// - Every whitespace character is drawn as a mark, as an editor's "show
///   invisibles" does, so a blank at a line end cannot exist: `…/build`
///   and `…/ build` differ by a visible mark wherever the line breaks.
///   Every line break in the input is drawn as the return mark before the
///   break, so a line that ends without one is the screen's own wrap. Both
///   hold at every Dynamic Type size: they are decided by the text, not by
///   the layout.
/// - The space mark is the open box U+2423, Unicode's own graphic for a
///   space, NOT the middle dot U+00B7 editors often use. The Mac's gate
///   refuses U+00B7 in paths because it passes for a space; drawing spaces
///   as U+00B7 would make a real U+00B7 in a text field pass for a space
///   here. The open box looks like nothing an input plausibly holds.
/// - The marks are decoration by style as well as by shape: drawn in the
///   secondary ink while the input is in the ink, and every one is a glyph
///   of the monospaced system font, so it takes one cell like the input
///   around it. A mark glyph typed INTO the input is drawn as input, in
///   the ink: what is marked is decided by the input's characters, never
///   by how a glyph looks.
/// - Any other space (a no-break space, an em space, …) is a solid square
///   U+25A0: an exotic space in an Edit or Write must be seen. The light
///   shade U+2591 it replaced is a sparse dot pattern that thinned the mark
///   ink to about 1.3:1 on a light card.
/// - The input itself is never changed: the drawing gives back every
///   Unicode scalar of it, in order (compared as UTF-8 bytes, since
///   `String ==` would call a decomposed "é" equal to a precomposed one).
///   VoiceOver reads the input itself, from the card's label.
/// - A wrap draws nothing: the drawing is set in no language, so the system
///   never hyphenates it. A hyphen it added was drawn in the input's ink
///   ("con-" / "tent") and read as one the input holds, a flag in a command.
@Suite struct VisibleWhitespaceTests {
    typealias Segment = VisibleWhitespace.Segment

    /// The review's ambiguous pairs: each pair drew pixel-identically.
    static let reviewPairs: [(String, String)] = [
        (#"{"command":"echo 01234567890 && rm -rf ./tmp/aaaaaaaaaaaaaa/build"}"#,
         #"{"command":"echo 01234567890 && rm -rf ./tmp/aaaaaaaaaaaaaa/ build"}"#),
        (#"{"command":"swift test -- --mode"}"#, #"{"command":"swift test -- -- mode"}"#),
    ]

    static let corpus: [String] = [
        "", " ", "  ", "\n", "\r\n", "\r", "\t",
        FixtureRequests.inputPreview,
        // Pretty-printed JSON: the only place a strict preview holds raw
        // line breaks and tabs.
        "{\n\t\"command\": \"ls\",\r\n  \"timeout\": 5\r}\n",
        "  leading and trailing  ",
        // A JSON escape stays two visible characters.
        #"{"content":"line 1\nline 2\ttabbed"}"#,
        // Other spaces and separators: no-break, en, ideographic, narrow
        // no-break, line and paragraph separators, next line.
        "a\u{00A0}b\u{2002}c\u{3000}d\u{202F}e\u{2028}f\u{2029}g\u{0085}h\u{000B}i\u{000C}j",
        // Mark glyphs (and the shade the other-space mark once was) and the
        // space look-alike typed into the input.
        "\u{2423}\u{2192}\u{25A0}\u{2591}\u{23CE}\u{00B7}\u{200B}",
        // A combining mark after a space, decomposed vs precomposed, emoji.
        "a \u{0301}b", "e\u{0301} é", "👩‍👩‍👧 🇹🇷 x",
    ] + reviewPairs.flatMap { [$0.0, $0.1] }

    /// Up to the wire's 32 KB: a long heredoc of a prompt.
    static let longInput: String = {
        var body = #"{"command": "cat <<EOF > notes.txt"#
        var line = 0
        while body.utf8.count < 32 * 1024 - 64 {
            body += #"\nline \#(line) of a long heredoc body that keeps going"#
            line += 1
        }
        return body + #"\nEOF"}"#
    }()

    /// 32 KB inputs at the extremes: no whitespace at all (one run longer
    /// than any chunk), and almost nothing but line breaks.
    static let longInputs: [String] = [
        longInput,
        #"{"content":""# + String(repeating: "a\u{0301}", count: 10 * 1024) + #""}"#,
        "{" + String(repeating: "\r\n", count: 16 * 1024 - 32) + #""command":"ls"}"#,
    ]

    /// Text another view would read as a link, markup or data, or that
    /// steers how text is drawn (#368): an offer's context or a draft's
    /// preview holding it is drawn as plain text, its characters and the
    /// whitespace marks alone.
    static let inertRows: [String] = [
        "https://example.com/notes?page=2#top",         // a bare link
        "www.example.com",                              // a www host
        "someone@example.com",                          // an e-mail address
        "+1 555 0100",                                  // a phone number
        "15 December 2026 at 09:30",                    // a date
        "**b**",                                        // Markdown's strong
        "[t](https://example.com)",                     // Markdown's link
        "<https://example.com>",                        // an autolink
        "[notes](https://example.com) _b_ `c` a\\*b",   // more of Markdown
        "a\u{202E}cba\u{202C}d",                        // a direction override
        "a\u{200B}b",                                   // a zero-width space
        "a\u{E0041}b",                                  // a tag character
    ]

    /// An offer's context at its caps (#368), each drawn in chunks of
    /// bounded size: 1,500 combining marks on one base, 29 line separators,
    /// 1,024 four-byte code points, 1,499 direction overrides.
    static let capRows: [String] = [
        "a" + String(repeating: "\u{0301}", count: 1_500),
        String(repeating: "line\u{2028}", count: 29) + "line",
        String(repeating: "\u{1F600}\u{10FFFD}\u{1D400}\u{20000}", count: 256),
        String(repeating: "\u{202E}", count: 1_499) + "a",
    ]

    static func shown(_ input: String) -> String {
        VisibleWhitespace.segments(input).map(\.shown).joined()
    }

    /// What the screen draws: each chunk's text, stacked; a chunk that ends
    /// on a return mark ends a line of the input, any other chunk end is
    /// the screen's own break. Read back as one string, with "\n" where a
    /// chunk ends on a line break.
    static func stacked(_ input: String, mark: Color = .gray) -> String {
        VisibleWhitespace.chunks(input).map { chunk in
            String(VisibleWhitespace.attributed(chunk, mark: mark).characters) + (chunk.last?.endsLine == true ? "\n" : "")
        }.joined()
    }

    // MARK: Plain text, whatever the input spells

    /// The attributes a run of the drawing carries, whole: the drawing's
    /// language, and on a mark the mark's color.
    static func runAttributes(mark: Color?) -> AttributeContainer {
        var run = AttributedString("x")
        if let mark { run.swiftUI.foregroundColor = mark }
        run.languageIdentifier = VisibleWhitespace.language
        return run.runs.first?.attributes ?? AttributeContainer()
    }

    /// Every run of the drawing carries exactly the drawing's language, and
    /// a mark the mark's color, and nothing else (#368): no link, no
    /// presentation (Markdown's or any other) and no writing direction of
    /// its own, whatever the input spells.
    @Test(arguments: corpus + inertRows + capRows)
    func noRunCarriesAnAttributeOfItsOwn(_ input: String) {
        let mark = Color.orange
        let plain = Self.runAttributes(mark: nil), marked = Self.runAttributes(mark: mark)
        #expect(plain != marked && plain != AttributeContainer(), "vacuity: the two shapes differ and are not empty")
        for chunk in VisibleWhitespace.chunks(input) {
            let drawing = VisibleWhitespace.attributed(chunk, mark: mark)
            for run in drawing.runs {
                #expect(run.link == nil && run.inlinePresentationIntent == nil && run.presentationIntent == nil)
                if #available(iOS 26, *) {
                    #expect(run.writingDirection == nil)
                }
                #expect(run.attributes == plain || run.attributes == marked, "\(input.debugDescription.prefix(80)): \(run.attributes)")
            }
        }
    }

    /// What the drawing holds is the input's code points, in order, with
    /// each whitespace character's mark in its place (#368): its runs in
    /// the input's ink are exactly the input's code points but whitespace,
    /// and its marked runs hold mark glyphs, wrap points and line breaks
    /// alone.
    @Test(arguments: corpus + inertRows + capRows)
    func theDrawingIsTheInputsCodePointsAndItsMarks(_ input: String) {
        var plain: [Unicode.Scalar] = [], marks: [Unicode.Scalar] = []
        for chunk in VisibleWhitespace.chunks(input) {
            let drawing = VisibleWhitespace.attributed(chunk, mark: .orange)
            for run in drawing.runs {
                if run[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] == nil {
                    plain += drawing[run.range].unicodeScalars
                } else {
                    marks += drawing[run.range].unicodeScalars
                }
            }
        }
        #expect(plain == Array(input.unicodeScalars.filter { !$0.properties.isWhitespace }), "\(input.debugDescription.prefix(80))")
        let markScalars = Set((VisibleWhitespace.markGlyphs + [VisibleWhitespace.wrapPoint, "\n"]).flatMap(\.unicodeScalars))
        #expect(marks.allSatisfy(markScalars.contains), "\(input.debugDescription.prefix(80))")
    }

    /// The rows at the caps are what they stand for.
    @Test func theRowsAtTheCapsAreWhatTheyName() {
        let rows = Self.capRows
        #expect(rows.count == 4)
        #expect(rows[0].count == 1 && rows[0].unicodeScalars.dropFirst().allSatisfy { $0 == "\u{0301}" })
        #expect(rows[0].unicodeScalars.count == 1_501)
        #expect(rows[1].unicodeScalars.filter { $0 == "\u{2028}" }.count == 29)
        #expect(rows[2].unicodeScalars.count == 1_024 && rows[2].utf8.count == 4_096)
        #expect(rows[2].unicodeScalars.allSatisfy { $0.utf8.count == 4 })
        #expect(rows[3].unicodeScalars.filter { $0 == "\u{202E}" }.count == 1_499)
    }

    /// Each row at the caps is laid out by the screen's drawing, one text
    /// for each chunk, unbroken and at a phone's width.
    @MainActor @Test(arguments: capRows)
    func eachRowAtTheCapsIsLaidOutInItsChunks(_ input: String) {
        let chunks = VisibleWhitespace.chunks(input)
        for chunk in chunks {
            #expect(chunk.map(\.shown.unicodeScalars.count).reduce(0, +) <= 3 * VisibleWhitespace.chunkSize)
        }
        for width: CGFloat in [100_000, 320] {
            let drawn = Self.readBack(InputDrawing(input: input, muted: false), width: width)
            #expect(drawn.count == chunks.count, "\(drawn.count) texts drawn for \(chunks.count) chunks at \(width) pt")
            #expect(drawn.allSatisfy { !$0.isEmpty }, "a chunk drew no line at \(width) pt")
        }
    }

    // MARK: The input is never changed

    @Test(arguments: corpus + longInputs + inertRows + capRows)
    func theDrawingGivesBackTheInputByteForByte(_ input: String) {
        let segments = VisibleWhitespace.segments(input)
        let back = VisibleWhitespace.source(of: segments)
        #expect(Array(back.utf8) == Array(input.utf8), "\(input.debugDescription.prefix(200)) came back changed")
        // Its input runs are drawn exactly as they are.
        for segment in segments where !segment.isMark {
            #expect(segment.shown.utf8.elementsEqual(segment.source.utf8))
            #expect(!segment.source.isEmpty)
        }
        // Chunked, it is still the whole input, in order...
        let chunks = VisibleWhitespace.chunks(input)
        #expect(Array(VisibleWhitespace.source(of: chunks.flatMap { $0 }).utf8) == Array(input.utf8))
        // ...and the stacked texts the screen draws are exactly these runs.
        #expect(Array(Self.stacked(input).unicodeScalars) == Array(Self.shown(input).unicodeScalars))
    }

    /// No chunk's text is taller than the system will draw: each holds at
    /// most three chunk sizes of scalars and the line-break cap, and none
    /// ends on a bare line break (which would draw an empty line the input
    /// does not hold). Every line break ends its line: inside a chunk as a
    /// break after its mark, at a chunk's end as the chunk's end.
    @Test(arguments: corpus + longInputs + capRows)
    func everyChunkStaysDrawable(_ input: String) {
        for chunk in VisibleWhitespace.chunks(input) {
            #expect(!chunk.isEmpty)
            #expect(chunk.map(\.shown.unicodeScalars.count).reduce(0, +) <= 3 * VisibleWhitespace.chunkSize)
            #expect(chunk.filter(\.endsLine).count <= VisibleWhitespace.chunkLineBreaks)
            let text = String(VisibleWhitespace.attributed(chunk, mark: .gray).characters)
            #expect(!text.hasSuffix("\n"), "a chunk ends on a bare line break")
        }
        if input.utf8.count > 16 * 1024 {
            #expect(VisibleWhitespace.chunks(input).count > 4, "a long input is drawn in several texts")
        }
    }

    // MARK: No blank and no unmarked break

    /// Nothing in the drawing renders as a blank or a break unless a mark
    /// is drawn there: the only whitespace left is the break right after a
    /// return mark.
    @Test(arguments: corpus)
    func noWhitespaceIsDrawnBare(_ input: String) {
        let shown = Self.shown(input).replacingOccurrences(of: VisibleWhitespace.lineBreakMark + "\n", with: "")
        let bare = shown.unicodeScalars.filter(\.properties.isWhitespace)
        #expect(bare.isEmpty, "\(input.debugDescription): bare \(bare.map { String(format: "U+%04X", $0.value) })")
    }

    /// Each line break of the input is one return mark and one break, so a
    /// line the screen ends without the mark is its own wrap.
    @Test(arguments: corpus)
    func everyLineBreakEndsWithItsMark(_ input: String) {
        let shown = Self.shown(input)
        // Counted in place: filtered into a new string, a lone CR and the
        // LF after it would merge into one CR LF.
        let breaks = input.reduce(0) { $0 + ($1.isNewline ? 1 : 0) }
        #expect(shown.components(separatedBy: "\n").count - 1 == breaks)
        #expect(shown.components(separatedBy: VisibleWhitespace.lineBreakMark + "\n").count - 1 == breaks)
    }

    /// The review's pairs now draw differently, by a space mark where the
    /// space was.
    @Test func theReviewPairsDrawDifferently() {
        for (without, with) in Self.reviewPairs {
            #expect(Self.shown(without) != Self.shown(with))
            #expect(Self.shown(with).components(separatedBy: VisibleWhitespace.spaceMark).count
                    == Self.shown(without).components(separatedBy: VisibleWhitespace.spaceMark).count + 1)
        }
        #expect(Self.shown(Self.reviewPairs[0].1).hasSuffix("/\u{2423}\u{200B}build\"}"))
        #expect(Self.shown(Self.reviewPairs[0].0).hasSuffix("/build\"}"))
    }

    // MARK: Each mark, and only for whitespace

    @Test func eachMarkStandsForItsWhitespace() {
        let wrap = VisibleWhitespace.wrapPoint
        #expect(VisibleWhitespace.segments("a b\tc\u{00A0}d\r\ne\nf\u{2028}g") == [
            Segment(shown: "a", source: "a", isMark: false),
            Segment(shown: "\u{2423}" + wrap, source: " ", isMark: true),
            Segment(shown: "b", source: "b", isMark: false),
            Segment(shown: "\u{2192}" + wrap, source: "\t", isMark: true),
            Segment(shown: "c", source: "c", isMark: false),
            Segment(shown: "\u{25A0}" + wrap, source: "\u{00A0}", isMark: true),
            Segment(shown: "d", source: "d", isMark: false),
            Segment(shown: "\u{23CE}\n", source: "\r\n", isMark: true),
            Segment(shown: "e", source: "e", isMark: false),
            Segment(shown: "\u{23CE}\n", source: "\n", isMark: true),
            Segment(shown: "f", source: "f", isMark: false),
            Segment(shown: "\u{23CE}\n", source: "\u{2028}", isMark: true),
            Segment(shown: "g", source: "g", isMark: false),
        ])
        // Two spaces are two marks, never one.
        #expect(VisibleWhitespace.segments("  ").filter(\.isMark).count == 2)
    }

    /// A mark glyph or the space look-alike typed into the input is input,
    /// not a mark.
    @Test func marksComeFromTheInputNeverFromHowItLooks() {
        let typed = VisibleWhitespace.markGlyphs.joined() + "\u{00B7}"
        #expect(VisibleWhitespace.segments(typed) == [Segment(shown: typed, source: typed, isMark: false)])
    }

    // MARK: The marks are decoration

    /// Marks carry the mark color and the input carries none (it takes the
    /// view's ink): colored runs are exactly the marks.
    @Test(arguments: corpus)
    func onlyTheMarksCarryTheMarkColor(_ input: String) {
        let mark = Color.orange
        for chunk in VisibleWhitespace.chunks(input) {
            let drawing = VisibleWhitespace.attributed(chunk, mark: mark)
            var marks = "", plain = ""
            for run in drawing.runs {
                let text = String(drawing[run.range].characters)
                if let color = run[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] {
                    #expect(color == mark)
                    marks += text
                } else {
                    plain += text
                }
            }
            let drawnMarks = chunk.filter(\.isMark).map(\.shown).joined()
            let expectedMarks = chunk.last?.endsLine == true ? String(drawnMarks.dropLast()) : drawnMarks
            #expect(Array(marks.unicodeScalars) == Array(expectedMarks.unicodeScalars), "\(input.debugDescription)")
            #expect(Array(plain.unicodeScalars) == Array(chunk.filter { !$0.isMark }.map(\.shown).joined().unicodeScalars),
                    "\(input.debugDescription)")
        }
    }

    /// Every mark glyph is in the monospaced system font the input is drawn
    /// in (no fallback font), so it takes one cell like the input around it.
    @Test(arguments: VisibleWhitespace.markGlyphs)
    func eachMarkIsAGlyphOfTheInputsFont(_ glyph: String) {
        let font = UIFont.monospacedSystemFont(ofSize: 17, weight: .regular) as CTFont
        let units = Array(glyph.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        #expect(CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count), "\(glyph) falls back to another font")
        #expect(glyph.unicodeScalars.allSatisfy { !$0.properties.isWhitespace })
    }

    /// How a glyph of the input's font (the monospaced system font at
    /// `size` pt) inks its own bounding box, drawn by Core Text at 3 px a
    /// point: the share of the box it covers, the box's height, and the
    /// font's x-height.
    static func ink(_ glyph: String, size: CGFloat = 17) -> (coverage: Double, height: CGFloat, xHeight: CGFloat) {
        let scale: CGFloat = 3
        let font = UIFont.monospacedSystemFont(ofSize: size * scale, weight: .regular) as CTFont
        let units = Array(glyph.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        guard units.count == 1, CTFontGetGlyphsForCharacters(font, units, &glyphs, 1) else { return (0, 0, 0) }
        let box = CTFontGetBoundingRectsForGlyphs(font, .horizontal, glyphs, nil, 1)
        let width = Int(ceil(box.maxX - min(box.minX, 0))) + 4
        let height = Int(ceil(box.maxY - min(box.minY, 0))) + 4
        guard box.width > 0, box.height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return (0, 0, 0) }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(gray: 1, alpha: 1)
        var origin = CGPoint(x: 2 - min(box.minX, 0), y: 2 - min(box.minY, 0))
        CTFontDrawGlyphs(font, glyphs, &origin, 1, context)
        let inked = (0..<width * height).reduce(0.0) { $0 + Double(data[$1]) / 255 }
        return (inked / Double(box.width * box.height), box.height / scale, CTFontGetXHeight(font) / scale)
    }

    /// The other-space mark carries a warning (an exotic space in an Edit or
    /// Write must be seen), so it is solid: it covers its box, it is at least
    /// as tall as the font's x-height, and, averaged over its box as the eye
    /// reads a small glyph, it keeps the mark ink's text contrast (4.5:1,
    /// AA) on the card in every palette, light and dark. Not vacuous: the
    /// light shade it replaced falls below even a graphic's 3:1.
    @Test(arguments: PaletteID.allCases, PaletteLint.schemes)
    func theOtherSpaceMarkIsSolidAndSeen(_ palette: PaletteID, _ scheme: ColorScheme) {
        let theme = ThemeID.fallback.theme(palette: palette)
        let card = PaletteLint.SRGB(theme.surface, scheme)
        let markInk = PaletteLint.SRGB(theme.inkSecondary, scheme)
        func seen(_ glyph: String) -> Double {
            PaletteLint.contrast(markInk.over(card, alpha: min(Self.ink(glyph).coverage, 1)), card)
        }
        let mark = Self.ink(VisibleWhitespace.otherSpaceMark)
        #expect(mark.coverage >= 0.9, "\(mark.coverage)")
        #expect(mark.height >= mark.xHeight, "\(mark.height) < \(mark.xHeight)")
        #expect(seen(VisibleWhitespace.otherSpaceMark) >= PaletteLint.textMinimum,
                "\(PaletteLint.ratio(seen(VisibleWhitespace.otherSpaceMark)))")
        #expect(Self.ink("\u{2591}").coverage < 0.9)
        if scheme == .light {
            #expect(seen("\u{2591}") < PaletteLint.borderMinimum, "\(PaletteLint.ratio(seen("\u{2591}")))")
        }
    }

    /// The space mark is not the middle dot: a dot would let a real U+00B7
    /// in the input pass for a space.
    @Test func theSpaceMarkIsNotASpaceLookAlike() {
        #expect(VisibleWhitespace.spaceMark == "\u{2423}")
        #expect(!VisibleWhitespace.markGlyphs.contains("\u{00B7}"))
        #expect(Set(VisibleWhitespace.markGlyphs).count == VisibleWhitespace.markGlyphs.count)
    }

    // MARK: A wrap draws nothing the input does not hold

    /// The design re-review's case: the screen broke "content" as "con-" /
    /// "tent", the hyphen in the input's ink (the system hyphenates a
    /// text-style font by the text's language).
    static let hyphenated = #"{"file_path":"notes.txt","content":"rm\#u{00A0}-rf build\#u{2003}now\tok\#u{202F}./out"}"#
    /// The same, in the drawing's second chunk.
    static let hyphenatedLater = String(repeating: "x\n", count: VisibleWhitespace.chunkLineBreaks) + hyphenated

    /// Every chunk is set in no language, all of it.
    @Test(arguments: corpus + longInputs)
    func everyChunkIsSetInNoLanguage(_ input: String) {
        #expect(VisibleWhitespace.language == "zxx")
        for chunk in VisibleWhitespace.chunks(input) {
            let languages = VisibleWhitespace.attributed(chunk, mark: .gray).runs[\.languageIdentifier].map(\.0)
            #expect(languages == ["zxx"], "\(input.debugDescription.prefix(80)): \(languages)")
        }
    }

    /// The texts in `content` as laid out `width` points wide (the
    /// unbroken default is wider than any line here), in view order, read
    /// back glyph by glyph: per line, the character each glyph draws, as
    /// its UTF-16 offset in its paragraph (the layout counts from each
    /// paragraph's start). A glyph the layout adds (a hyphen) reads back as
    /// a character drawn twice.
    @MainActor static func readBack(_ content: some View, width: CGFloat = 100_000,
                                    size: DynamicTypeSize = .large) -> [[[Int]]] {
        let notes = Notes<[[[Int]]]>()
        let laidOut = content.environment(\.dynamicTypeSize, size).backgroundPreferenceValue(Text.LayoutKey.self) { texts in
            // CharacterIndex is a frozen wrapper of that offset.
            notes.note(texts.map { text in
                text.layout.map { line in line.flatMap { run in run.characterIndices.map { unsafeBitCast($0, to: Int.self) } } }
            })
            return Color.clear
        }
        let renderer = ImageRenderer(content: laidOut)
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        renderer.render { _, _ in }
        return notes.all.last ?? []
    }

    /// A chunk's text paragraph by paragraph (it breaks only at "\n", after
    /// a return mark): for each UTF-16 offset, the input character drawn
    /// there in the input's ink (its ordinal in the chunk), or nil for a
    /// mark. And which characters must show a glyph: all but
    /// default-ignorable ones (a typed zero-width space draws nothing,
    /// wrapped or not).
    static func inputCharacters(_ chunk: [Segment]) -> (paragraphs: [[Int?]], shown: Set<Int>) {
        let text = VisibleWhitespace.attributed(chunk, mark: .gray)
        var at: [Int?] = [], shown = Set<Int>(), ordinal = 0
        for run in text.runs {
            let string = String(text[run.range].characters)
            guard run[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] == nil else {
                at += Array(repeating: nil, count: string.utf16.count)
                continue
            }
            for character in string {
                at += Array(repeating: ordinal, count: character.utf16.count)
                if !character.unicodeScalars.allSatisfy(\.properties.isDefaultIgnorableCodePoint) { shown.insert(ordinal) }
                ordinal += 1
            }
        }
        var paragraphs: [[Int?]] = [], start = 0
        for (offset, unit) in String(text.characters).utf16.enumerated() where unit == 0x0A {
            paragraphs.append(Array(at[start...offset]))
            start = offset + 1
        }
        return (paragraphs + [Array(at[start...])], shown)
    }

    /// The screen's drawing at every width from a narrow phone's to past the
    /// widest, at the default and a large text size. Unbroken, each line of
    /// a chunk draws, in the input's ink, the input's characters in order,
    /// each shown. Wrapped, every chunk draws exactly the glyphs it draws
    /// unbroken, in the same order. So the glyphs in the input's ink are the
    /// input's characters at every width: a wrap inserts none (no hyphen)
    /// and drops none, and the marks stay as they were.
    @MainActor @Test(arguments: corpus + [hyphenated, hyphenatedLater])
    func aWrapDrawsNoGlyphTheInputDoesNotHold(_ input: String) {
        let chunks = VisibleWhitespace.chunks(input)
        let characters = chunks.map(Self.inputCharacters)
        let name = input.debugDescription.prefix(80)
        for size in [DynamicTypeSize.large, .accessibility3] {
            let unbroken = Self.readBack(InputDrawing(input: input, muted: false), size: size)
            guard unbroken.count == chunks.count else {
                Issue.record("\(name): \(unbroken.count) texts drawn for \(chunks.count) chunks")
                return
            }
            for (lines, chars) in zip(unbroken, characters) {
                #expect(lines.count == chars.paragraphs.count, "\(name): one unbroken line per line of the input")
                let inInk = zip(lines, chars.paragraphs).flatMap { glyphs, at in
                    glyphs.map { at.indices.contains($0) ? at[$0] : -1 }
                }.compactMap { $0 }
                #expect(!inInk.contains(-1), "\(name): a glyph outside its text")
                #expect(inInk == inInk.sorted(), "\(name): the input drawn out of order")
                #expect(chars.shown.isSubset(of: Set(inInk)), "\(name): a character of the input not drawn")
            }
            let glyphs = { (drawing: [[[Int]]]) in drawing.map { Array($0.joined()) } }
            for width in stride(from: 120, through: 400, by: 3) {
                let wrapped = Self.readBack(InputDrawing(input: input, muted: false), width: CGFloat(width), size: size)
                guard glyphs(wrapped) == glyphs(unbroken) else {
                    let drawn = "\(wrapped)".prefix(300), whole = "\(unbroken)".prefix(300)
                    Issue.record("\(name) at \(width) pt, \(size): drawn \(drawn), unbroken \(whole)")
                    break
                }
            }
        }
    }

    /// The re-review's case, at the widths where the screen drew "con-" /
    /// "tent": the line still breaks inside "content" (a soft wrap: no
    /// return mark, nothing drawn at it), and no hyphen is drawn. Not
    /// vacuous: set in the system's language, the same text draws the
    /// hyphen at some of these widths, and the read-back sees it.
    @MainActor @Test func contentStillWrapsButDrawsNoHyphen() throws {
        let chunk = try #require(VisibleWhitespace.chunks(Self.hyphenated).first)
        let text = VisibleWhitespace.attributed(chunk, mark: .gray)
        let string = String(text.characters)
        let word = try #require(string.range(of: "content"))
        let start = string.utf16.distance(from: string.startIndex, to: word.lowerBound)
        let insideWord = (start + 1)..<(start + "content".utf16.count)
        let unbroken = Self.readBack(InputDrawing(input: Self.hyphenated, muted: false))
        var brokeInsideWord = false
        for width in 280...360 {
            let wrapped = Self.readBack(InputDrawing(input: Self.hyphenated, muted: false), width: CGFloat(width))
            #expect(wrapped.map { Array($0.joined()) } == unbroken.map { Array($0.joined()) },
                    "at \(width) pt: \("\(wrapped)".prefix(300))")
            if wrapped.first?.dropFirst().contains(where: { insideWord.contains($0.first ?? -1) }) == true {
                brokeInsideWord = true
            }
        }
        #expect(brokeInsideWord, "no width broke inside the word: the case is not exercised")
        var inTheSystemsLanguage = text
        inTheSystemsLanguage.languageIdentifier = nil
        let hyphenText = Text(inTheSystemsLanguage).font(ThemeID.fallback.theme.bodyFont.monospaced())
        let unhyphenated = Self.readBack(hyphenText).map { Array($0.joined()) }
        #expect((280...360).contains { Self.readBack(hyphenText, width: CGFloat($0)).map { Array($0.joined()) } != unhyphenated },
                "the system no longer hyphenates here: the read-back is unproven")
    }

    // MARK: The drawing's source

    typealias Source = CloudKitStructureTests.Source

    /// The drawing's two files (#368), read as code: the drawing
    /// (`VisibleWhitespace.attributed`, each run built from its shown
    /// string alone) and the view that draws it (`InputDrawing`), each
    /// pinned whole; the drawing drawn by that view alone; no other
    /// attributed text built in either file; and neither names Markdown, a
    /// link, a localized key, a URL opener, a data detector, a text view,
    /// text selection or a web view. Run against canaries, so it cannot
    /// pass vacuously.
    static let drawingFile = "\(CloudKitStructureTests.appDir)/Screen/VisibleWhitespace.swift"
    static let viewFile = "\(CloudKitStructureTests.appDir)/Screen/PendingRequestScreen.swift"
    static let attributedHead = "static func attributed(_ chunk: [Segment], mark: Color) -> AttributedString {"
    static let attributedBody = "var drawing = AttributedString() for (index, segment) in chunk.enumerated() { "
        + "let shown = index == chunk.count - 1 && segment.endsLine ? String(segment.shown.dropLast()) : segment.shown "
        + "var run = AttributedString(shown) if segment.isMark { run.swiftUI.foregroundColor = mark } drawing.append(run) } "
        + "drawing.languageIdentifier = language return drawing"
    static let viewHead = "struct InputDrawing: View, Equatable {"
    static let drawnLine = "Text(VisibleWhitespace.attributed(chunks[index], mark: theme.inkSecondary))"
    static let viewBody = "let input: String let muted: Bool @Environment(\\.theme) private var theme "
        + "nonisolated static func == (lhs: InputDrawing, rhs: InputDrawing) -> Bool { lhs.input == rhs.input && lhs.muted == rhs.muted } "
        + "var body: some View { let chunks = VisibleWhitespace.chunks(input) LazyVStack(alignment: .leading, spacing: 0) { "
        + "ForEach(chunks.indices, id: \\.self) { index in " + drawnLine + " .fixedSize(horizontal: false, vertical: true) "
        + ".frame(maxWidth: .infinity, alignment: .leading) } } .font(theme.bodyFont.monospaced()) "
        + ".foregroundStyle(muted ? theme.inkSecondary : theme.ink) }"
    static let drawingBans: [String] = [
        #"(?i)markdown"#, #"(?i)link"#, #"(?i)locali[sz]ed"#, #"\b(?:openURL|OpenURLAction|UIApplication)\b"#, #"(?i)detector"#,
        #"\b(?:UITextView|TextEditor|UITextField|TextField|UILabel)\b"#, #"(?i)select(?:ion|able)"#, #"(?i)webkit|webview|webpage|safari"#,
    ]
    /// The attributed text each file builds: the drawing and its runs, and
    /// the request screen's spoken announcement (fixed words).
    static let attributedSites: [String: Int] = CloudKitStructureTests.appSites([
        "Screen/VisibleWhitespace.swift": ["var drawing = AttributedString()": 1, "var run = AttributedString(shown)": 1],
        "Screen/PendingRequestScreen.swift": ["var spoken = AttributedString(text)": 1],
    ])

    static func drawingFailures(_ app: [Source]) -> [String] {
        let code: [Source] = app.map { ($0.path, CloudKitStructureTests.codeOnly($0.text)) }
        let files = [drawingFile, viewFile]
        func text(_ path: String) -> String { code.first { $0.path == path }?.text ?? "" }
        var failures: [String] = []
        for (path, head, body, what) in [(drawingFile, attributedHead, attributedBody, "the drawing"),
                                         (viewFile, viewHead, viewBody, "the view that draws it")] {
            guard let found = CloudKitStructureTests.body(after: head, in: text(path)) else {
                failures.append("\(what) moved (the lock would be vacuous)")
                continue
            }
            if SettingsReachabilityTests.flat(found) != body { failures.append("\(what) — exactly as pinned") }
        }
        for path in files {
            let copies = CloudKitStructureTests.constructorScanCopies(text(path))
            if copies.first?.isEmpty ?? true { failures.append("\(path) is not read (the lock would be vacuous)") }
            for copy in copies {
                for pattern in drawingBans where CloudKitStructureTests.hits(pattern, in: copy) {
                    failures.append("'\(pattern)' in \(path) — the drawing is plain text")
                }
            }
        }
        failures += CloudKitStructureTests.appSiteFailures(#"\bAttributedString\s*\("#, in: code.filter { files.contains($0.path) },
                                                           allowed: attributedSites, rule: "no other attributed text in the drawing's files")
        failures += CloudKitStructureTests.appSiteFailures(#"\bVisibleWhitespace\s*\.\s*attributed\b"#, in: code,
                                                           allowed: CloudKitStructureTests.appSites(["Screen/PendingRequestScreen.swift": [drawnLine: 1]]),
                                                           rule: "the drawing is drawn by the input drawing alone")
        return CloudKitStructureTests.unique(failures)
    }

    @Test func theDrawingIsPlainTextByItsSource() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.drawingFailures(app).isEmpty, "\(Self.drawingFailures(app))")
        func mutate(_ path: String, _ change: (String) -> String) -> [Source] {
            app.map { $0.path == path ? ($0.path, change($0.text)) : $0 }
        }
        let run = "            var run = AttributedString(shown)\n"
        let fixed = "                    .fixedSize(horizontal: false, vertical: true)\n"
        var canaries: [(String, [Source])] = [
            ("the run read as Markdown", mutate(Self.drawingFile) {
                $0.replacingOccurrences(of: run, with: "            var run = (try? AttributedString(markdown: shown)) ?? AttributedString(shown)\n") }),
            ("a link on a run", mutate(Self.drawingFile) {
                $0.replacingOccurrences(of: run, with: run + "            run.link = URL(string: shown)\n") }),
            ("a writing direction on a run", mutate(Self.drawingFile) {
                $0.replacingOccurrences(of: run, with: run + "            run.writingDirection = .rightToLeft\n") }),
            ("a presentation on a run", mutate(Self.drawingFile) {
                $0.replacingOccurrences(of: run, with: run + "            run.inlinePresentationIntent = .code\n") }),
            ("the input through a localized key", mutate(Self.viewFile) {
                $0.replacingOccurrences(of: Self.drawnLine, with: "Text(LocalizedStringKey(input))") }),
            ("the drawing selectable", mutate(Self.viewFile) {
                $0.replacingOccurrences(of: fixed, with: fixed + "                    .textSelection(.enabled)\n") }),
            ("another attributed text", mutate(Self.viewFile) { $0 + "\nfunc spare(i: String) -> Text { Text(AttributedString(i)) }" }),
            ("the drawing drawn elsewhere", mutate("\(CloudKitStructureTests.appDir)/Screen/ReplyScreen.swift") {
                $0 + "\nfunc spare(c: [VisibleWhitespace.Segment]) -> AttributedString { VisibleWhitespace.attributed(c, mark: .gray) }" }),
        ]
        let plants = [
            "let spare = try? AttributedString(markdown: \"x\")", "let spare = Link(\"x\", destination: u)", "let spare = LocalizedStringKey(\"x\")",
            "@Environment(\\.openURL) private var spare", "let spare = NSDataDetector.self", "let spare = UITextView()",
            "let spare = Text(\"x\").textSelection(.enabled)", "let spare = WKWebView()",
        ]
        for path in [Self.drawingFile, Self.viewFile] {
            canaries += plants.map { plant in ("'\(plant)' in \(path)", mutate(path) { $0 + "\n" + plant }) }
        }
        for (name, mutant) in canaries {
            #expect(mutant.map(\.text) != app.map(\.text), "canary '\(name)' did not apply")
            #expect(!Self.drawingFailures(mutant).isEmpty, "canary '\(name)' did not bite")
        }
        #expect(Self.drawingFailures(mutate(Self.drawingFile) {
            $0 + "\n/// never Markdown, never a link, never selectable\nlet spareDrawn = 1"
        }).isEmpty, "a doc comment may name what the drawing keeps out")
    }
}
