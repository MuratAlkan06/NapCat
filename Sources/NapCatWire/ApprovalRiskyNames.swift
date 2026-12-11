// NapCatWire — F4 remote approvals: the risky-name matcher. Design:
// design/remote-approvals.md ("The risky-name matcher (#267)").
//
// PURE — no imports, no I/O, no clock, no logging. The gate alone calls it,
// once, about the command of a prompt of the shell kind (#297), and only
// under a set that admits that kind (ApprovalRiskyNamesTests locks the one
// call).
//
// It reads the strings of one prompt, in the form the never-sent floor
// takes them (`ApprovalFloorString`), and gives the risky kinds of the
// forwarding policy (`ApprovalRiskyKind`) that the strings name. Its names
// are the gate's own family tables, read where the gate keeps them: the
// command names (`ApprovalGate.commandFamilies`), the locations
// (`ApprovalGate.pathRules`) and the substrings
// (`ApprovalGate.commandNeedles`, and for the secrets kind
// `ApprovalGate.secretNames` and `ApprovalGate.maskMarkers`). A family
// names the risky kind it already is (`ForbiddenFamily.riskyKind`).
//
// The names are matched in every copy the floor's name scan reads
// (`ApprovalFloor.nameCopies`, which reads a name written whole inside a
// shell parameter expansion, `${X:-name}` or `${X+name}`, or right after
// `$1`, as a piece of its own), each distinct copy once
// (`ApprovalFloor.distinctCopies`), split as the floor splits it
// (`ApprovalFloor.pieces`), against each name's bytes, built once per
// table (`commandSpellings`, `locationSpellings`, `substringNames`):
// - A command name matches as a floor word does: a whole piece, or a piece
//   made of `-`, one or more ASCII letters or digits, then the name. A
//   name of two words matches as two pieces in a row, or with the
//   command's own options after its first word (`git -C . config`): the
//   next piece starts with `-`, and the second word is any later piece.
// - A location matches where its spelling stands whole: its parts with one
//   `/` between them, no piece byte (an ASCII letter, digit, `_`, `.`, `+`
//   or `-`) right before it unless the rule names how a component ends,
//   and none right after it unless the rule names how a component starts.
//   A rooted location's `/` stands at the start of the copy, or right after
//   a byte that is not a piece byte, a `/` or a `~`. Either kind may also
//   start right after an option cluster (`-o.zshenv`, `-so/opt/x`). Each
//   copy is read in one pass for all the locations.
// - A substring matches anywhere.
// Fail closed: a string that names a command, a path, a URL or a tool must
// be printable ASCII as written (the floor's rule), and when one is not,
// the answer is every risky kind.

enum ApprovalRiskyNames {
    /// The risky kinds `strings` name: every risky kind when a string that
    /// names something is not printable ASCII; otherwise the kind of every
    /// family whose name some copy of some string holds, in any table.
    static func kinds(in strings: [ApprovalFloorString]) -> Set<ApprovalRiskyKind> {
        if strings.contains(where: isUnreadable) {
            return Set(ApprovalRiskyKind.allCases)
        }
        var found: [ForbiddenFamily] = []
        for copy in ApprovalFloor.distinctCopies(strings) {
            found += families(in: copy)
        }
        return Set(found.map(\.riskyKind))
    }

    /// Whether `string` names something and is not printable ASCII as
    /// written: the floor cannot read it.
    static func isUnreadable(_ string: ApprovalFloorString) -> Bool {
        guard case .naming(let text) = string else { return false }
        return !ApprovalFloor.isPrintableASCII(text)
    }

    /// The families one copy names: by its command names, its locations and
    /// its substrings.
    static func families(in copy: [UInt8]) -> [ForbiddenFamily] {
        commandNames(in: ApprovalFloor.pieces(copy)) + locations(in: copy) + substrings(in: copy)
    }

    // MARK: - Command names

    /// One command rule as the matcher reads it: the bytes of its words.
    struct CommandSpelling: Sendable {
        let family: ForbiddenFamily
        let words: [[UInt8]]
    }

    /// Every command rule of the gate, spelled once, in the rules' order.
    static let commandSpellings: [CommandSpelling] = ApprovalGate.commandFamilies.map { rule in
        CommandSpelling(family: rule.family, words: rule.words.map { Array($0.utf8) })
    }

    /// The family of every command rule whose words `pieces` hold in a row,
    /// or after the command's own options.
    static func commandNames(in pieces: [ArraySlice<UInt8>]) -> [ForbiddenFamily] {
        commandSpellings.filter { holdsInARow(pieces, $0.words) || holdsAfterOptions(pieces, $0.words) }.map(\.family)
    }

    /// Whether `pieces` hold `words` in a row: the first as a floor word
    /// (`isWord`), each other one as the next whole piece.
    static func holdsInARow(_ pieces: [ArraySlice<UInt8>], _ words: [[UInt8]]) -> Bool {
        guard let first = words.first, pieces.count >= words.count else { return false }
        return (0...(pieces.count - words.count)).contains { start in
            isWord(pieces[start], first) && zip(pieces[(start + 1)...], words.dropFirst()).allSatisfy { $0.elementsEqual($1) }
        }
    }

    /// Whether `pieces` hold a name of two or more words with the command's
    /// own options after its first word (`git -C . config`, `git -c a=b
    /// config`, `git --no-pager config`): the first word as a floor word,
    /// the next piece an option (it starts with `-`), then each other word,
    /// in order, as a whole piece anywhere later in the copy. An option's
    /// value is any text, so once options follow the first word, the other
    /// words are looked for in all of the rest.
    static func holdsAfterOptions(_ pieces: [ArraySlice<UInt8>], _ words: [[UInt8]]) -> Bool {
        guard let first = words.first, words.count > 1,
              let anchor = pieces.indices.dropLast().first(where: { isWord(pieces[$0], first) && pieces[$0 + 1].first == hyphen })
        else { return false }
        var rest = words.dropFirst()
        for piece in pieces[(anchor + 2)...] {
            guard let word = rest.first else { break }
            if piece.elementsEqual(word) { rest = rest.dropFirst() }
        }
        return rest.isEmpty
    }

    /// Whether `piece` is `word` as the floor matches a word name: whole,
    /// or glued to an option cluster.
    static func isWord(_ piece: ArraySlice<UInt8>, _ word: [UInt8]) -> Bool {
        piece.elementsEqual(word) || ApprovalFloor.isGluedToOptions(piece, word)
    }

    // MARK: - Locations

    /// One path rule as the matcher reads it: its spelling (its parts with
    /// one `/` between them, and a rooted rule's with a `/` before them),
    /// and how its two ends must stand.
    struct LocationSpelling: Sendable {
        let family: ForbiddenFamily
        let bytes: [UInt8]
        /// No piece byte stands right before it.
        let wholeStart: Bool
        /// No piece byte stands right after it.
        let wholeEnd: Bool
        /// Its first `/` stands at the root (`rootStands`).
        let rooted: Bool
    }

    /// Every path rule of the gate, spelled once, in the rules' order.
    static let locationSpellings: [LocationSpelling] = ApprovalGate.pathRules.map(spelling)

    static func spelling(_ rule: ApprovalGate.PathRule) -> LocationSpelling {
        let spelled: (String, Bool, Bool, Bool) -> LocationSpelling = { text, wholeStart, wholeEnd, rooted in
            LocationSpelling(family: rule.family, bytes: Array(text.utf8), wholeStart: wholeStart, wholeEnd: wholeEnd, rooted: rooted)
        }
        switch rule.pattern {
        case .component(let name): return spelled(name, true, true, false)
        case .componentPrefix(let prefix): return spelled(prefix, true, false, false)
        case .componentSuffix(let suffix): return spelled(suffix, false, true, false)
        case .run(let names): return spelled(names.joined(separator: slashText), true, true, false)
        case .rooted(let names): return spelled(slashText + names.joined(separator: slashText), true, true, true)
        }
    }

    /// The index of every location in `locationSpellings` by first byte:
    /// for each of the 256 byte values, the locations that start with it,
    /// in the rules' order. Built once, so one pass over a copy reads every
    /// location (`locations(in:)`).
    static let locationsByFirstByte: [[Int]] = {
        var byFirstByte: [[Int]] = Array(repeating: [], count: 256)
        for (index, location) in locationSpellings.enumerated() {
            if let first = location.bytes.first { byFirstByte[Int(first)].append(index) }
        }
        return byFirstByte
    }()

    /// The family of every location `copy` holds, in the rules' order, read
    /// in one pass: at each place of the copy, each location that starts
    /// with the byte there (`locationsByFirstByte`) and is not held yet is
    /// checked as `holds` checks it there (`stands`). These are the
    /// comparisons, at the places, that reading each location in turn
    /// makes, so the answer is the same.
    static func locations(in copy: [UInt8]) -> [ForbiddenFamily] {
        let spellings: [LocationSpelling] = locationSpellings
        let byFirstByte: [[Int]] = locationsByFirstByte
        var held: [Bool] = Array(repeating: false, count: spellings.count)
        var start = 0
        while start < copy.count {
            for index in byFirstByte[Int(copy[start])] where !held[index] {
                if stands(copy, start, spellings[index]) { held[index] = true }
            }
            start += 1
        }
        return spellings.indices.filter { held[$0] }.map { spellings[$0].family }
    }

    /// Whether `copy` holds `location` at a place where both its ends stand
    /// as it asks.
    static func holds(_ copy: [UInt8], _ location: LocationSpelling) -> Bool {
        let length = location.bytes.count
        guard length > 0, copy.count >= length else { return false }
        var start = 0
        while start <= copy.count - length {
            if stands(copy, start, location) { return true }
            start += 1
        }
        return false
    }

    /// Whether `location` stands at `start` of `copy`: it ends within the
    /// copy, its bytes are there, and both its ends stand as it asks.
    static func stands(_ copy: [UInt8], _ start: Int, _ location: LocationSpelling) -> Bool {
        let bytes = location.bytes
        let length = bytes.count
        guard length > 0, start + length <= copy.count else { return false }
        return copy[start] == bytes[0] && endStands(copy, start + length, location)
            && copy[start..<(start + length)].elementsEqual(bytes) && startStands(copy, start, location)
    }

    /// Whether `location` may start at `start` of `copy`: a rooted one at
    /// the start of the copy or after a byte that is not a piece byte, a
    /// `/` or a `~`; another, when its start must stand whole, at the start
    /// of the copy or after a byte that is not a piece byte. Either may also
    /// start right after an option cluster that starts its piece
    /// (`-o.zshenv`, `-so/opt/x`), as a command name may.
    static func startStands(_ copy: [UInt8], _ start: Int, _ location: LocationSpelling) -> Bool {
        guard start > 0 else { return true }
        let before = copy[start - 1]
        if isPieceByte(before), location.wholeStart || location.rooted {
            return ApprovalFloor.followsOptionCluster(copy, start)
        }
        return !location.rooted || (before != slash && before != tilde)
    }

    /// Whether `location` may end at `end` of `copy`: when its end must
    /// stand whole, at the end of the copy or before a byte that is not a
    /// piece byte.
    static func endStands(_ copy: [UInt8], _ end: Int, _ location: LocationSpelling) -> Bool {
        !location.wholeEnd || end == copy.count || !isPieceByte(copy[end])
    }

    /// The floor's piece bytes: an ASCII letter, digit, `_`, `.`, `+` or `-`.
    static func isPieceByte(_ byte: UInt8) -> Bool { ApprovalFloor.isPieceByte(byte) }

    // MARK: - Substrings

    /// One substring and the family it names.
    struct SubstringName: Sendable {
        let family: ForbiddenFamily
        let bytes: [UInt8]
    }

    /// The gate's substrings: its command needles, then the names of where
    /// the alert topic is stored and the relay's credential placeholder,
    /// both of the secrets kind (as the gate notes them).
    static let substringNames: [SubstringName] =
        ApprovalGate.commandNeedles.map { SubstringName(family: $0.family, bytes: Array($0.text.utf8)) }
        + (ApprovalGate.secretNames + ApprovalGate.maskMarkers).map { SubstringName(family: .secretAccess, bytes: Array($0.utf8)) }

    /// The family of every substring `copy` holds.
    static func substrings(in copy: [UInt8]) -> [ForbiddenFamily] {
        substringNames.filter { ApprovalGate.contains(copy, $0.bytes) }.map(\.family)
    }

    // MARK: - Bytes

    private static let slashText = "/"
    private static let slash = UInt8(ascii: "/")
    private static let tilde = UInt8(ascii: "~")
    private static let hyphen = UInt8(ascii: "-")
}
