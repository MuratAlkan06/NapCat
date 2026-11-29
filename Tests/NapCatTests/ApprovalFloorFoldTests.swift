// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCatWire

/// The never-sent floor's case fold (`ApprovalFloor.folded`), built scalar
/// by scalar, gives the bytes of the text round-trip it stands for
/// (`textRoundTrip`: the reading decoded as text, lowercased, uppercased and
/// lowercased again) on every input: every scalar, alone and in long
/// readings with one lookup table shared by all of them; letters whose
/// fold changes length or maps to several scalars; combining marks and
/// both canonical forms of a text; every two-byte input, so every byte
/// that is not UTF-8 and every truncated or overlong start; longer byte
/// strings that are not UTF-8; and the empty and very long readings. The
/// name scan's copies and distinct copies, each reading folded once per
/// scan, are the copies built with the text round-trip, string by string.
struct ApprovalFloorFoldTests {
    typealias Oracle = ApprovalGateOracleTests

    /// The fold as text: the reading decoded (each sequence that is not
    /// UTF-8 read as U+FFFD), lowercased, uppercased, lowercased again, and
    /// its bytes. The reference the fold is checked against.
    static func textRoundTrip(_ reading: [UInt8]) -> [UInt8] {
        Array(String(decoding: reading, as: UTF8.self).lowercased().uppercased().lowercased().utf8)
    }

    /// Whether `bytes` is UTF-8: decoding it as text changes no byte.
    static func isUTF8(_ bytes: [UInt8]) -> Bool {
        Array(String(decoding: bytes, as: UTF8.self).utf8) == bytes
    }

    static func bytes(_ scalars: some Sequence<Unicode.Scalar>) -> [UInt8] {
        var text = String.UnicodeScalarView()
        text.append(contentsOf: scalars)
        return Array(String(text).utf8)
    }

    /// The readings in `readings` whose fold is not the text round-trip,
    /// each folded alone and, in turn, with one table shared by all.
    static func failures(_ readings: [[UInt8]]) -> [String] {
        var failures: [String] = []
        var shared: [Unicode.Scalar: [UInt8]] = [:]
        for reading in readings {
            let expected: [UInt8] = textRoundTrip(reading)
            if ApprovalFloor.folded(reading) != expected { failures.append("alone: \(reading)") }
            if ApprovalFloor.folded(reading, &shared) != expected { failures.append("shared table: \(reading)") }
        }
        return Array(failures.prefix(20))
    }

    // MARK: - Every scalar

    /// Every scalar of the first plane, the scalars of the others that case
    /// mapping changes, and every 97th other one, with each plane's ends.
    static let scalars: [Unicode.Scalar] = {
        var scalars: [Unicode.Scalar] = (0...0xFFFF).compactMap { Unicode.Scalar(UInt32($0)) }
        for value in UInt32(0x10000)...0x10FFFF {
            guard let scalar = Unicode.Scalar(value) else { continue }
            if scalar.properties.changesWhenCaseMapped || value % 97 == 0 || value & 0xFFFF == 0 || value & 0xFFFF == 0xFFFF {
                scalars.append(scalar)
            }
        }
        return scalars
    }()

    /// Each scalar folds as the text round-trip folds it: alone, as the
    /// single-scalar fold, and in readings of 256 scalars in a row that
    /// share one table, so a scalar read after one equal to it as text (a
    /// canonical singleton after its target) still folds by its own value.
    @Test func theFoldIsTheTextRoundTripOnEveryScalar() {
        let scalars: [Unicode.Scalar] = Self.scalars
        #expect(scalars.count > 0xF800 + 1_000, "vacuity: \(scalars.count) scalars")
        var failures: [String] = []
        for scalar in scalars {
            let reading: [UInt8] = Array(String(scalar).utf8)
            let expected: [UInt8] = Self.textRoundTrip(reading)
            if ApprovalFloor.folded(reading) != expected { failures.append(String(scalar.value, radix: 16)) }
            if !scalar.isASCII, ApprovalFloor.foldedScalar(scalar) != expected { failures.append("scalar \(String(scalar.value, radix: 16))") }
        }
        #expect(failures.isEmpty, "\(failures.prefix(20))")
        let runs: [[UInt8]] = stride(from: 0, to: scalars.count, by: 256).map { Self.bytes(scalars[$0..<min($0 + 256, scalars.count)]) }
        #expect(Self.failures(runs).isEmpty, "\(Self.failures(runs))")
        // Vacuity: canonical twins that the text compares equal fold apart.
        let twins: [(Unicode.Scalar, Unicode.Scalar)] = [("\u{300}", "\u{340}"), ("\u{301}", "\u{341}"), ("\u{3A9}", "\u{2126}")]
        for (first, second) in twins {
            #expect(Character(first) == Character(second), "vacuity: one text")
            #expect(Array(String(first).utf8) != Array(String(second).utf8), "vacuity: two scalars")
        }
        #expect(ApprovalFloor.folded(Array("\u{300}\u{340}".utf8)) == Array("\u{300}\u{340}".utf8))
    }

    // MARK: - Letters whose fold changes length or text

    /// Letters whose fold changes their length or maps one scalar to
    /// several, look-alike and fullwidth letters, case pairs of several
    /// scripts, and the combining marks.
    static let foldLetters: [String] = {
        var letters: [String] = ["\u{DF}", "\u{1E9E}", "\u{17F}", "\u{130}", "\u{131}", "\u{3C2}", "\u{3C3}", "\u{3A3}", "\u{FB00}", "\u{FB01}",
                                 "\u{FB02}", "\u{FB03}", "\u{FB04}", "\u{FB05}", "\u{FB06}", "\u{1FB7}", "\u{390}", "\u{3B0}", "\u{149}",
                                 "\u{1F0}", "\u{587}", "\u{212A}", "\u{2126}", "\u{212B}", "\u{345}", "\u{1E9B}", "\u{1C4}", "\u{1C5}",
                                 "\u{1C6}", "\u{1F1}", "\u{3D0}", "\u{3F4}", "\u{1E60}", "\u{FB13}", "\u{FB17}"]
        let ranges: [ClosedRange<UInt32>] = [0x1E96...0x1E9A, 0x1F50...0x1F56, 0x1F80...0x1FAF, 0x1FB2...0x1FB4, 0x1FB6...0x1FBC,
                                             0x1FC2...0x1FC7, 0x1FD2...0x1FD7, 0x1FE2...0x1FE7, 0x1FF2...0x1FF7, 0xFF21...0xFF3A,
                                             0xFF41...0xFF5A, 0x13A0...0x13FD, 0xAB70...0xABBF, 0x10400...0x1044F, 0x1C90...0x1CBF,
                                             0x300...0x36F]
        for range in ranges {
            letters += range.compactMap { Unicode.Scalar($0).map { String($0) } }
        }
        return letters
    }()

    /// The floor's and the matcher's names, and words of other scripts.
    static let names: [String] = {
        var names: [String] = ApprovalFloor.tables.flatMap { $0.words + $0.substrings }
        names += ApprovalGate.commandFamilies.map { $0.words.joined(separator: " ") }
        names += ApprovalRiskyNames.locationSpellings.map { String(decoding: $0.bytes, as: UTF8.self) }
        names += ApprovalRiskyNames.substringNames.map { String(decoding: $0.bytes, as: UTF8.self) }
        names += ["Stra\u{DF}e", "STRA\u{1E9E}E", "\u{130}stanbul", "\u{131}rmak", "\u{3A3}\u{3AF}\u{3C3}\u{3C5}\u{3C6}\u{3BF}\u{3C2}",
                  "\u{39F}\u{394}\u{3A5}\u{3A3}\u{3A3}\u{395}\u{3A5}\u{3A3}", "caf\u{E9}", "K\u{F6}ln", "\u{41F}\u{440}\u{438}\u{432}\u{435}\u{442}",
                  "\u{4E16}\u{754C}", "\u{1F600}\u{1F468}\u{200D}\u{1F469}", "\u{FF2B}\u{FF45}\u{FF59}"]
        return names
    }()

    /// Texts built from the letters and the names: each letter alone, in
    /// capitals, at the start and end of a word and of a sentence, around
    /// ASCII, after a final letter (the final sigma), repeated to the size
    /// limit; each name respelled with a fold letter, with a combining mark,
    /// in both canonical forms, and percent-encoded; and percent-encoded
    /// bytes that are not UTF-8 once decoded, beside names.
    static let texts: [String] = {
        var texts: [String] = ["", "a", "A", "ΑΣ", "ΑΣ Β", "Σ.", "aΣ", "ΣA", "σς", "ΣΣΣ", "İi", "Iı", "ǅǄǆ", "\u{3B9}\u{308}\u{301}"]
        for letter in Self.foldLetters {
            texts += [letter, letter.uppercased(), letter + letter, "a" + letter, letter + "Z", "KEY" + letter + "CHAIN", "\u{3A3}" + letter + "\u{3A3}",
                      "x " + letter + " y", "-" + letter + "/"]
        }
        let k = "\u{212A}", s = "\u{17F}"
        for name in Self.names {
            let precomposed = name.precomposedStringWithCanonicalMapping, decomposed = name.decomposedStringWithCanonicalMapping
            texts += [name, name.uppercased(), precomposed, decomposed, name + "\u{301}", (name + "\u{301}").precomposedStringWithCanonicalMapping,
                      name.replacingOccurrences(of: "k", with: k), name.replacingOccurrences(of: "s", with: s),
                      name.replacingOccurrences(of: "ss", with: "\u{DF}"), name.replacingOccurrences(of: "fi", with: "\u{FB01}"),
                      name.replacingOccurrences(of: "i", with: "\u{131}"), name.replacingOccurrences(of: "i", with: "\u{130}"),
                      ApprovalFloorTests.percentEncodedOutsideASCII(name.replacingOccurrences(of: "k", with: k))]
        }
        // Percent-encoded bytes that are not UTF-8 once decoded, beside names.
        let broken: [String] = ["%80", "%BF", "%C3", "%E2%84", "%F0%9F%98", "%C0%80", "%E0%80%80", "%ED%A0%80", "%F4%90%80%80", "%FF",
                                "%C3%41", "%E2%41%84"]
        for bytes in broken {
            texts += [bytes, "keychain" + bytes, bytes + "KEYCHAIN", "\u{212A}eychain" + bytes, bytes + "codesign\u{DF}", "a" + bytes + "\u{1FB7}"]
        }
        // Long readings: every letter run together, and each of a few to the size limit.
        texts.append(Self.foldLetters.joined())
        for unit in ["\u{1FB7}", "\u{390}", "\u{DF}", "a\u{DF}'%41$1//", "\u{3A3}a", "\u{130}\u{131}"] {
            texts.append(String(repeating: unit, count: 3_000 / unit.unicodeScalars.count))
        }
        return texts
    }()

    /// Each text, and each reading the name scan makes of it (so its
    /// percent-decoded readings, which may not be UTF-8), folds as the text
    /// round-trip folds it; and so does every pair of ASCII bytes.
    @Test func theFoldIsTheTextRoundTripOnText() {
        let texts: [String] = Self.texts
        var readings: [[UInt8]] = []
        for text in texts {
            readings += ApprovalFloor.readings(Array(text.utf8))
        }
        #expect(readings.count >= 5_000, "vacuity: \(readings.count) readings")
        #expect(readings.contains { !Self.isUTF8($0) }, "vacuity: a reading that is not UTF-8")
        #expect(readings.contains { $0.count >= 6_000 }, "vacuity: a long reading")
        #expect(Self.failures(readings).isEmpty, "\(Self.failures(readings))")
        let pairs: [[UInt8]] = (0..<0x4000).map { [UInt8($0 >> 7), UInt8($0 & 0x7F)] }
        #expect(Self.failures(pairs).isEmpty, "\(Self.failures(pairs))")
        // The fold changes these: vacuity for the comparison.
        let changed: [(String, String)] = [("\u{1FB7}", "\u{3B1}\u{342}\u{3B9}"), ("\u{390}", "\u{3B9}\u{308}\u{301}"), ("\u{130}", "i\u{307}"),
                                           ("\u{1E9E}", "ss"), ("\u{FB03}", "ffi"), ("\u{3C2}", "\u{3C3}"), ("\u{FF2B}", "\u{FF4B}")]
        for (text, fold) in changed {
            #expect(ApprovalFloor.folded(Array(text.utf8)) == Array(fold.utf8), "\(text)")
        }
    }

    // MARK: - Bytes that are not UTF-8

    /// Byte strings that are not UTF-8, and the bytes around them: lone
    /// continuation bytes, truncated sequences, overlong forms, encoded
    /// surrogates, sequences past the last scalar, and bytes that never
    /// start one, alone, between ASCII and valid letters, in runs; every
    /// two-byte input; and seeded random byte strings.
    static func invalid() -> [[UInt8]] {
        let pieces: [[UInt8]] = [
            [0x80], [0xBF], [0x80, 0x80], [0xC2], [0xDF], [0xE0], [0xE2, 0x84], [0xEF, 0xBF], [0xF0], [0xF0, 0x9F], [0xF0, 0x9F, 0x98],
            [0xF4, 0x8F, 0xBF], [0xC0, 0x80], [0xC1, 0xBF], [0xC0, 0xAF], [0xE0, 0x80, 0x80], [0xE0, 0x9F, 0xBF], [0xF0, 0x80, 0x80, 0x80],
            [0xF0, 0x8F, 0xBF, 0xBF], [0xED, 0xA0, 0x80], [0xED, 0xAF, 0xBF], [0xED, 0xB0, 0x80], [0xED, 0xBF, 0xBF],
            [0xED, 0xA0, 0xBD, 0xED, 0xB8, 0x80], [0xF4, 0x90, 0x80, 0x80], [0xF5, 0x80, 0x80, 0x80], [0xF7, 0xBF, 0xBF, 0xBF],
            [0xF8, 0x88, 0x80, 0x80, 0x80], [0xFC, 0x84, 0x80, 0x80, 0x80, 0x80], [0xFE], [0xFF], [0xC3, 0x41], [0xE2, 0x41, 0x84],
            [0xE2, 0x84, 0xC3, 0x9F], [0xC3, 0xC3, 0x9F], [0xEF, 0xBB, 0xBF],
        ]
        let around: [[UInt8]] = [[], Array("A".utf8), Array("\u{DF}".utf8), Array("\u{212A}".utf8), Array("\u{1FB7}".utf8), Array("KEYCHAIN".utf8)]
        var inputs: [[UInt8]] = []
        for piece in pieces {
            for before in around {
                for after in around {
                    inputs.append(before + piece + after)
                }
            }
            inputs.append(Array([[UInt8]](repeating: piece + Array("x".utf8), count: 40).joined()))
        }
        inputs += (0..<0x10000).map { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
        var generator = Oracle.Generator(seed: 0x0288_F01D_0B17_E5ED, index: 0)
        let alphabet: [UInt8] = Array("Aa%/ '".utf8) + [0x80, 0x9F, 0xBF, 0xC0, 0xC3, 0xCE, 0xCF, 0xE0, 0xE1, 0xE2, 0xED, 0xEF, 0xF0, 0xF4, 0xF5, 0xFF]
        for _ in 0..<20_000 {
            let length = generator.below(24)
            inputs.append((0..<length).map { _ in generator.chance(70) ? generator.pick(alphabet) : UInt8(generator.below(256)) })
        }
        return inputs
    }

    /// Every input above folds as the text round-trip folds it: each
    /// sequence that is not UTF-8 is read as the text decoding reads it.
    @Test func theFoldIsTheTextRoundTripOnBytesThatAreNotUTF8() {
        let inputs: [[UInt8]] = Self.invalid()
        #expect(inputs.count >= 80_000, "vacuity: \(inputs.count) inputs")
        let notText: Int = inputs.filter { !Self.isUTF8($0) }.count
        #expect(notText >= 50_000, "vacuity: \(notText) inputs that are not UTF-8")
        #expect(Self.failures(inputs).isEmpty, "\(Self.failures(inputs))")
        // A sequence that is not UTF-8 is one U+FFFD per maximal part, as
        // the text decoding reads it.
        #expect(ApprovalFloor.folded([0xE2, 0x84, 0x41]) == Array("\u{FFFD}a".utf8))
        #expect(ApprovalFloor.folded([0xC0, 0x80]) == Array("\u{FFFD}\u{FFFD}".utf8))
        #expect(ApprovalFloor.folded([0xED, 0xA0, 0x80]) == Array("\u{FFFD}\u{FFFD}\u{FFFD}".utf8))
    }

    // MARK: - The copies

    /// The name scan's copies as they were built with the text round-trip:
    /// each reading lowercased, then the fold of each reading outside ASCII
    /// that the string's kind folds.
    static func roundTripCopies(_ string: ApprovalFloorString) -> [[UInt8]] {
        let readings: [[UInt8]] = ApprovalFloor.readings(Array(ApprovalFloor.text(of: string).utf8))
        let toFold: [[UInt8]]
        switch string {
        case .naming: toFold = readings.filter { !$0.allSatisfy(ApprovalFloor.isPrintableASCII) }
        case .freeText: toFold = readings
        }
        return readings.map(ApprovalGate.lowercased) + toFold.filter { !$0.allSatisfy { $0 < 0x80 } }.map(textRoundTrip)
    }

    /// The distinct copies of `strings` as they were built: every string's
    /// copies, each repeat after the first left out.
    static func roundTripDistinct(_ strings: [ApprovalFloorString]) -> [[UInt8]] {
        var plain: [[UInt8]] = []
        var seen: Set<[UInt8]> = []
        for copy in strings.flatMap(roundTripCopies) where seen.insert(copy).inserted {
            plain.append(copy)
        }
        return plain
    }

    /// Strings that give the same reading twice and canonical twins whose
    /// readings differ as bytes: a name written with U+212A and a combining
    /// mark, beside the text equal to it with a plain `K` and a precomposed
    /// letter, whose fold holds no name.
    static let twinLists: [[ApprovalFloorString]] = [
        [.freeText("Keychai\u{144}"), .freeText("\u{212A}eychain\u{301}")],
        [.freeText("\u{212A}eychain\u{301}"), .freeText("Keychai\u{144}")],
        [.naming("Keychai\u{144}"), .freeText("\u{212A}eychain\u{301}"), .naming("\u{212A}eychain\u{301}")],
        [.freeText("seam.soc\u{1E30}"), .freeText("seam.soc\u{212A}\u{301}")],
        [.freeText("A\u{DF}"), .naming("a\u{DF}"), .freeText("A\u{DF}"), .freeText("%C3%9F")],
        [.freeText("\u{1FB7}'%41"), .freeText("\u{1FB7}'%41"), .naming("\u{1FB7}A")],
    ]

    /// The copies are the ones built with the text round-trip: each
    /// string's copies, and every list's distinct copies, on the floor's
    /// catalogue, the texts above (a third of them as naming strings, a
    /// third as free text) and the twin lists.
    @Test func theCopiesAreTheTextRoundTripCopies() {
        var strings: [ApprovalFloorString] = ApprovalFloorTests.coveredSpellings.flatMap(\.strings)
        let texts: [String] = Self.texts.filter { $0.unicodeScalars.count < 400 }
        for index in stride(from: 0, to: texts.count, by: 3) {
            strings += [.naming(texts[index]), .freeText(texts[(index + 1) % texts.count])]
        }
        #expect(strings.count >= 2_000, "vacuity: \(strings.count) strings")
        let failures: [String] = strings.filter { ApprovalFloor.nameCopies($0) != Self.roundTripCopies($0) }.prefix(10).map { "\($0)" }
        #expect(failures.isEmpty, "\(failures)")
        var lists: [[ApprovalFloorString]] = ApprovalFloorTests.coveredSpellings.map(\.strings) + Self.twinLists
        lists += [strings, strings.reversed()]
        for list in lists {
            #expect(ApprovalFloor.distinctCopies(list) == Self.roundTripDistinct(list), "\(list.count) strings")
        }
    }

    /// Each reading is folded once per scan, by its bytes: a reading the
    /// scan folded already gives only its lowercase copy, and one equal to
    /// it only as text is folded anew. So a name that only the fold of the
    /// second twin holds is caught after the first, in the floor and in
    /// the matcher.
    @Test func eachReadingIsFoldedOncePerScanByItsBytes() {
        let plain = "Keychai\u{144}", look = "\u{212A}eychain\u{301}"
        #expect(plain == look && Array(plain.utf8) != Array(look.utf8), "vacuity: one text, two byte strings")
        #expect(ApprovalFloor.matchedGroups([.freeText(plain)], topic: .absent).isEmpty, "vacuity: the first twin names nothing")
        #expect(ApprovalFloor.matchedGroups([.naming(look)], topic: .absent) == [.keychain], "vacuity: the fold of the second holds the name")
        #expect(!ApprovalGate.lowercased(Array(look.utf8)).elementsEqual(Array("keychain\u{301}".utf8)), "vacuity: its lowercase copy does not")
        var folding = ApprovalFloor.Folding()
        #expect(ApprovalFloor.nameCopies(.freeText(plain), &folding) == [Array("keychai\u{144}".utf8), Array("keychai\u{144}".utf8)])
        #expect(ApprovalFloor.nameCopies(.freeText(look), &folding) == [Array("\u{212A}eychain\u{301}".utf8), Array("keychain\u{301}".utf8)])
        #expect(ApprovalFloor.nameCopies(.freeText(look), &folding) == [Array("\u{212A}eychain\u{301}".utf8)], "folded once")
        #expect(ApprovalFloor.nameCopies(.naming("\u{212A}EYCHAIN\u{301}"), &folding).count == 2, "another reading is folded")
        #expect(folding.readings.count == 3)
        for list in Self.twinLists.prefix(3) {
            #expect(ApprovalFloor.matchedGroups(list, topic: .absent) == [.keychain], "\(list)")
            #expect(ApprovalFloor.outcome(of: list, topic: .absent) == .floor(.keychain), "\(list)")
        }
        for list in Self.twinLists.prefix(2) {
            #expect(ApprovalRiskyNames.kinds(in: list) == [.secrets], "\(list)")
        }
        let socket: [ApprovalFloorString] = Self.twinLists[3]
        #expect(ApprovalFloor.text(of: socket[0]) == ApprovalFloor.text(of: socket[1]), "vacuity: one text")
        #expect(ApprovalFloor.matchedGroups([socket[0]], topic: .absent).isEmpty, "vacuity: the first twin names nothing")
        #expect(ApprovalFloor.matchedGroups(socket, topic: .absent) == [.ownNames])
    }
}
