// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCatWire

/// The never-sent floor's table scan and the risky-name matcher's location
/// scan read each copy in one pass for all of a table's names: each name is
/// indexed by its first byte, and at each place of a copy the names that
/// start with the byte there are compared. These are the comparisons, at
/// the places, that reading each name in turn makes, so each answer is the
/// one that reading gives: checked against references written apart from
/// the scans, on copies built around every name (names that share a first
/// byte in a row, a name at the copy's end, a name one byte short), seeded
/// copies with bytes of every value, and the floor's catalogue. Each check
/// folds its own readings: the fold state is created inside one scan and
/// kept by nothing else, so a check never reads what an earlier one folded.
struct ApprovalFloorScanTests {
    typealias Oracle = ApprovalGateOracleTests
    typealias Sources = ApprovalChannelStructureTests.Sources

    // MARK: - References, written apart from the scans

    /// Whether `name` stands anywhere in `copy`: compared whole at every
    /// place it fits. An empty name stands nowhere.
    static func holdsAnywhere(_ copy: [UInt8], _ name: [UInt8]) -> Bool {
        guard let first = name.first, copy.count >= name.count else { return false }
        return (0...(copy.count - name.count)).contains { (start: Int) -> Bool in
            copy[start] == first && copy[start..<(start + name.count)].elementsEqual(name)
        }
    }

    /// Whether `copy` holds a substring name of `table`, each name, from
    /// its text, searched in turn.
    static func holdsSubstringByName(_ table: ApprovalFloor.Table, _ copy: [UInt8]) -> Bool {
        table.substrings.contains { (name: String) -> Bool in holdsAnywhere(copy, Array(name.utf8)) }
    }

    /// The family of every location `copy` holds, each location read in
    /// turn, in the rules' order.
    static func locationsByName(_ copy: [UInt8]) -> [ForbiddenFamily] {
        ApprovalRiskyNames.locationSpellings.filter { ApprovalRiskyNames.holds(copy, $0) }.map(\.family)
    }

    // MARK: - Copies

    /// Every substring name of the floor's tables, and every location.
    static let floorNames: [[UInt8]] = ApprovalFloor.tables.flatMap { $0.substrings.map { Array($0.utf8) } }
    static let locationNames: [[UInt8]] = ApprovalRiskyNames.locationSpellings.map(\.bytes)

    /// Bytes set beside a name: a space, a slash, a tilde, a hyphen, a dot,
    /// a letter, an underscore, a capital and a byte outside ASCII.
    static let marks: [UInt8] = Array(" /~-.x_A".utf8) + [0xC3]

    /// Copies built around `names`: each name alone, after, before and
    /// between each mark; one byte short at either end; with its last byte
    /// changed; its first byte alone and its first bytes at the copy's end;
    /// and each two names that share a first byte in a row, both ways, with
    /// and without their shared byte written once.
    static func copies(around names: [[UInt8]]) -> [[UInt8]] {
        let lead: [UInt8] = Array("ab".utf8)
        var copies: [[UInt8]] = [[]]
        for name in names {
            guard let first = name.first, let last = name.last else { continue }
            let short: [UInt8] = Array(name.dropLast())
            copies.append(name)
            for mark in marks {
                let before: [UInt8] = [mark] + name
                copies.append(before)
                copies.append(name + [mark])
                copies.append(before + [mark])
            }
            copies.append(Array(name.dropFirst()))
            copies.append(short)
            copies.append(short + [last ^ 0x01])
            copies.append([first])
            copies.append(lead + short)
            copies.append(lead + name)
        }
        for (index, name) in names.enumerated() {
            for other in names[(index + 1)...] where other.first == name.first && other != name {
                let joined: [UInt8] = name + other
                let reversed: [UInt8] = other + name
                let overlapping: [UInt8] = name + Array(other.dropFirst())
                let overlappingBack: [UInt8] = other + Array(name.dropFirst())
                let shortFirst: [UInt8] = Array(name.dropLast()) + other
                let shortOther: [UInt8] = Array(other.dropLast()) + name
                copies += [joined, reversed, overlapping, overlappingBack, shortFirst, shortOther]
            }
        }
        return copies
    }

    /// `count` seeded copies, up to 64 bytes each, of whole names, their
    /// first or last bytes, their middles, marks and bytes of any value.
    static func seededCopies(_ names: [[UInt8]], seed: UInt64, count: Int) -> [[UInt8]] {
        (0..<count).map { (index: Int) -> [UInt8] in
            var generator = Oracle.Generator(seed: seed, index: index)
            var copy: [UInt8] = []
            while copy.count < 64, generator.chance(85) {
                let name: [UInt8] = generator.pick(names)
                let cut: Int = generator.below(max(name.count, 1))
                switch generator.below(6) {
                case 0, 1: copy += name
                case 2: copy += name.prefix(cut)
                case 3: copy += name.suffix(cut)
                case 4: copy.append(generator.pick(marks))
                default: copy.append(UInt8(generator.below(256)))
                }
            }
            return copy
        }
    }

    /// Every distinct copy the floor reads of each row of its catalogue and
    /// of each list of twins (one text, two byte strings).
    static var catalogueCopies: [[UInt8]] {
        let lists: [[ApprovalFloorString]] = ApprovalFloorTests.coveredSpellings.map(\.strings) + ApprovalFloorFoldTests.twinLists
        return lists.flatMap(ApprovalFloor.distinctCopies)
    }

    // MARK: - The floor's table scan

    /// Each table indexes its substring names by first byte: for each of
    /// the 256 byte values, the names that start with it, in the table's
    /// order, each name once; and names share a first byte, so a place of a
    /// copy compares more than one name.
    @Test func eachTableIndexesItsSubstringNamesByFirstByte() {
        var shared = 0
        for table in ApprovalFloor.tables {
            #expect(table.substringsByFirstByte.count == 256, "\(table.group)")
            for byte in 0..<256 {
                let expected: [[UInt8]] = table.substringBytes.filter { $0.first == UInt8(byte) }
                #expect(table.substringsByFirstByte[byte] == expected, "\(table.group), byte \(byte)")
                if expected.count > 1 { shared += 1 }
            }
            #expect(table.substringsByFirstByte.joined().count == table.substrings.count, "\(table.group): each name once")
        }
        #expect(shared >= 5, "vacuity: \(shared) first bytes start two names or more of one table")
    }

    /// The one-pass scan gives, on every copy and for every table, the
    /// answer of searching for each substring name in turn: on copies built
    /// around every floor name and every location, seeded copies with bytes
    /// of every value, and the floor's catalogue.
    @Test func theTableScanGivesTheAnswerOfEachNameSearchedInTurn() {
        let copies: [[UInt8]] = Self.copies(around: Self.floorNames) + Self.copies(around: Self.locationNames)
            + Self.seededCopies(Self.floorNames, seed: 0x5CA0_0294_F100_0001, count: 4_000) + Self.catalogueCopies
        var held = 0, notHeld = 0
        var failures: [String] = []
        for copy in copies {
            for table in ApprovalFloor.tables {
                let expected: Bool = Self.holdsSubstringByName(table, copy)
                if ApprovalFloor.holdsSubstring(table, copy) != expected {
                    failures.append("\(table.group): \(String(decoding: copy, as: UTF8.self).debugDescription)")
                }
                if expected { held += 1 } else { notHeld += 1 }
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(10))")
        #expect(copies.count >= 10_000 && held >= 2_000 && notHeld >= 20_000, "vacuity: \(copies.count) copies, \(held) held, \(notHeld) not")
        // A name at the copy's very end, right after a name of its first
        // byte, and a name one byte short are each read as searched.
        let ownNames: ApprovalFloor.Table = ApprovalFloor.ownNames
        #expect(ApprovalFloor.holdsSubstring(ownNames, Array("napcat-shonapcat-shown".utf8)))
        #expect(!ApprovalFloor.holdsSubstring(ownNames, Array("napcat-shonapcat-show".utf8)))
        #expect(ApprovalFloor.holdsSubstring(ownNames, Array("x napcat-show seam.sock".utf8)))
        #expect(!ApprovalFloor.holdsSubstring(ownNames, Array("x napcat-show seam.soc".utf8)))
        #expect(!ApprovalFloor.holdsSubstring(ownNames, []))
    }

    // MARK: - The matcher's location scan

    /// The matcher indexes its locations by first byte: for each of the 256
    /// byte values, the index of each location that starts with it, in the
    /// rules' order, each location once; and locations share a first byte.
    @Test func theMatcherIndexesItsLocationsByFirstByte() {
        let spellings: [ApprovalRiskyNames.LocationSpelling] = ApprovalRiskyNames.locationSpellings
        let index: [[Int]] = ApprovalRiskyNames.locationsByFirstByte
        #expect(index.count == 256)
        var shared = 0
        for byte in 0..<256 {
            let expected: [Int] = spellings.indices.filter { spellings[$0].bytes.first == UInt8(byte) }
            #expect(index[byte] == expected, "byte \(byte)")
            if expected.count > 1 { shared += 1 }
        }
        #expect(index.joined().count == spellings.count, "each location once")
        #expect(shared >= 3, "vacuity: \(shared) first bytes start two locations or more")
    }

    /// The one-pass location scan gives, on every copy, the families of
    /// reading each location in turn, in the rules' order: on copies built
    /// around every location and every floor name, each location's path
    /// spellings, seeded copies with bytes of every value, and the floor's
    /// catalogue.
    @Test func theLocationScanGivesTheAnswerOfEachLocationReadInTurn() {
        var copies: [[UInt8]] = Self.copies(around: Self.locationNames) + Self.copies(around: Self.floorNames)
            + Self.seededCopies(Self.locationNames, seed: 0x5CA0_0294_10CA_0002, count: 4_000) + Self.catalogueCopies
        for rule in ApprovalGate.pathRules {
            for text in ApprovalRiskyNamesTests.spellings(ofPath: ApprovalClassificationTests.samplePath(rule.pattern)) {
                copies += ApprovalFloor.nameCopies(.naming(text))
            }
        }
        var named = 0, several = 0
        var failures: [String] = []
        for copy in copies {
            let expected: [ForbiddenFamily] = Self.locationsByName(copy)
            if ApprovalRiskyNames.locations(in: copy) != expected {
                failures.append(String(decoding: copy, as: UTF8.self).debugDescription)
            }
            if !expected.isEmpty { named += 1 }
            if expected.count > 1 { several += 1 }
        }
        #expect(failures.isEmpty, "\(failures.prefix(10))")
        #expect(copies.count >= 15_000 && named >= 4_000 && several >= 150, "vacuity: \(copies.count) copies, \(named) named, \(several) several")
    }

    // MARK: - Each check folds its own readings

    /// Lists whose names only a fold holds (U+212A, U+017F, a sharp s, a
    /// ligature), the twin lists, and lists that give one reading twice.
    static let foldLists: [[ApprovalFloorString]] = ApprovalFloorFoldTests.twinLists + [
        [.freeText("\u{212A}eychain")], [.naming("\u{212A}eychain")], [.freeText("\u{17F}eam.\u{17F}ock")],
        [.freeText("napcat-pair-\u{FB01}le"), .freeText("napcat-pair-\u{FB01}le")], [.freeText("code\u{17F}ign"), .naming("code\u{17F}ign")],
        [.freeText("di\u{17F}ablesleep \u{DF}")], [.freeText("\u{212A}SEC \u{1E9E}")],
    ]

    /// The answers of one check of `list`: its distinct copies, the floor's
    /// groups and outcome, and the matcher's kinds.
    static func answers(_ list: [ApprovalFloorString]) -> String {
        let copies: [[UInt8]] = ApprovalFloor.distinctCopies(list)
        let groups: [ApprovalFloorGroup] = ApprovalFloor.matchedGroups(list, topic: .absent)
        let outcome: ApprovalFloorOutcome = ApprovalFloor.outcome(of: list, topic: .absent)
        let kinds: [String] = ApprovalRiskyNames.kinds(in: list).map(\.rawValue).sorted()
        return "\(copies) \(groups) \(outcome) \(kinds)"
    }

    /// Each check of a list gives the same answers as the first, however
    /// many checks of it or of lists that share its readings ran before:
    /// each check folds its own readings.
    @Test func eachCheckFoldsItsOwnReadings() {
        let first: [String] = Self.foldLists.map(Self.answers)
        for _ in 0..<3 {
            #expect(Self.foldLists.map(Self.answers) == first)
            #expect(Self.foldLists.reversed().map(Self.answers) == first.reversed())
        }
        for _ in 0..<3 {
            #expect(ApprovalFloor.outcome(of: [.freeText("\u{212A}eychain")], topic: .absent) == .floor(.keychain))
            #expect(ApprovalFloor.outcome(of: [.freeText("\u{17F}eam.\u{17F}ock")], topic: .absent) == .floor(.ownNames))
            #expect(ApprovalRiskyNames.kinds(in: [.freeText("\u{212A}eychain")]).contains(.secrets))
        }
        let folded: Int = Self.foldLists.filter { !ApprovalFloor.matchedGroups($0, topic: .absent).isEmpty }.count
        #expect(folded >= 10, "vacuity: \(folded) lists name a floor group")
    }

    // MARK: - The fold state lives inside one scan

    static let floorPath = "Sources/NapCatWire/ApprovalFloor.swift"
    static let matcherPath = ApprovalRiskyNamesTests.matcherPath

    /// The two scans that create a fold state, each as the first line of
    /// its body: one string's copies, and the distinct copies of a prompt's
    /// strings, which each floor check and each matcher check reads once.
    static let foldStateSites: [String] = [
        "static func nameCopies(_ string: ApprovalFloorString) -> [[UInt8]] { var folding = Folding()",
        "static func distinctCopies(_ strings: [ApprovalFloorString]) -> [[UInt8]] { var folding = Folding()",
    ]
    /// The fold state's type, named in the floor's file only: by its
    /// declaration, the two scans that create one and the one parameter
    /// that hands it on.
    static let foldingPattern = #"\bFolding\b"#
    static let foldingConstruction = #"\bFolding\s*(?:\.\s*init\s*)?\("#
    static let foldingMentions = 4
    /// What could keep state from one check to the next, in the floor's and
    /// the matcher's files: a static, class or lazy variable, one exempt
    /// from isolation checks, a task-local value, a class or an actor, or a
    /// mutable pointer.
    static let keptStatePattern = #"\bstatic\s+var\b|\bclass\s+var\b|\blazy\b|\bnonisolated\s*\(\s*unsafe\s*\)|@TaskLocal\b|\bclass\s+[A-Za-z_]|\bactor\s+[A-Za-z_]|\bUnsafeMutable"#

    /// The floor's file (by path) creates the fold state only as the first
    /// line of each of the two scans, names its type only there, in its
    /// declaration and in the one parameter that hands it on; neither the
    /// floor's file nor the matcher's keeps any state between checks; and
    /// no other source names the fold state. Read on every scan copy,
    /// flattened.
    static func foldStateFailures(_ sources: Sources) -> [String] {
        typealias Lock = ApprovalRecordPathStructureTests
        var failures: [String] = []
        let floor: String = ApprovalChannelStructureTests.text(floorPath, in: sources)
        if !floor.contains("struct Folding {") {
            failures.append("\(floorPath) is not read or declares no fold state: the lock would be vacuous")
        }
        for copy in LidGuardStructureTests.constructorScanCopies(floor) {
            let flat: String = MenuPanelStructureTests.flat(copy)
            for site in foldStateSites where ApprovalChannelStructureTests.count(site, in: flat) != 1 {
                failures.append("the fold state must be created once, as the first line of '\(site)', in \(floorPath)")
            }
            let constructions: Int = Lock.matches(foldingConstruction, in: flat).count
            if constructions != foldStateSites.count {
                failures.append("\(constructions) fold states created in \(floorPath), expected one inside each of the two scans")
            }
            let mentions: Int = Lock.matches(foldingPattern, in: flat).count
            if mentions != foldingMentions {
                failures.append("\(mentions) mentions of the fold state in \(floorPath), expected \(foldingMentions)")
            }
        }
        for path in [floorPath, matcherPath] {
            let text: String = ApprovalChannelStructureTests.text(path, in: sources)
            if text.isEmpty { failures.append("\(path) is not read: the lock would be vacuous") }
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                for found in Lock.matches(keptStatePattern, in: MenuPanelStructureTests.flat(copy)) {
                    failures.append("'\(found)' in \(path): no state is kept from one check to the next")
                }
            }
        }
        for (name, text) in sources where name != floorPath {
            for copy in LidGuardStructureTests.constructorScanCopies(text) where !Lock.matches(foldingPattern, in: copy).isEmpty {
                failures.append("\(name) names the fold state: only the floor's two scans create one")
            }
        }
        return Lock.unique(failures)
    }

    @Test func theFoldStateIsCreatedInsideOneScanOnly() throws {
        let sources: Sources = try ApprovalForwardingPolicyTests.sources()
        #expect(Self.foldStateFailures(sources).isEmpty, "\(Self.foldStateFailures(sources))")
        #expect(sources.contains { $0.name == Self.floorPath } && sources.contains { $0.name == Self.matcherPath },
                "vacuity: the floor's and the matcher's files are read, by path")
        #expect(sources.contains { $0.name.hasPrefix("ios/NapCatPhone/NapCatPhone/") }, "vacuity: the phone app is read")
        let gatePath: String = ApprovalForwardingPolicyTests.gatePath
        let distinct = "    static func distinctCopies(_ strings: [ApprovalFloorString]) -> [[UInt8]] {\n        var folding = Folding()\n"
        let one = "    static func nameCopies(_ string: ApprovalFloorString) -> [[UInt8]] {\n        var folding = Folding()\n"
        let floor: String = ApprovalChannelStructureTests.text(Self.floorPath, in: sources)
        #expect(floor.contains(distinct) && floor.contains(one), "vacuity: the canaries below apply")
        // The lock can fail: a fold state kept in a static variable, one
        // exempt from isolation checks, a static constant of one, a scalar
        // table kept between checks, a scan handed a state it did not
        // create, a class holding one in the matcher's file, and the type
        // named in the gate's file are each seen.
        let shared = "    nonisolated(unsafe) static var shared = Folding()\n"
        let mutants: [(String, Sources)] = [
            ("the distinct copies' state kept in a static", ApprovalForwardingPolicyTests.mutate(sources, Self.floorPath) {
                $0.replacingOccurrences(of: distinct, with: shared
                    + "    static func distinctCopies(_ strings: [ApprovalFloorString]) -> [[UInt8]] {\n        var folding = shared\n") }),
            ("a static constant of the state", ApprovalForwardingPolicyTests.mutate(sources, Self.floorPath) {
                $0 + "\nextension ApprovalFloor { static let zzFolding = Folding() }\n" }),
            ("a scalar table kept between checks", ApprovalForwardingPolicyTests.mutate(sources, Self.floorPath) {
                $0 + "\nextension ApprovalFloor { nonisolated(unsafe) static var zzScalars: [Unicode.Scalar: [UInt8]] = [:] }\n" }),
            ("one string's scan handed a state", ApprovalForwardingPolicyTests.mutate(sources, Self.floorPath) {
                $0.replacingOccurrences(of: one, with: "    static func nameCopies(_ string: ApprovalFloorString, zz: Folding = Folding()) -> [[UInt8]] {\n        var folding = zz\n") }),
            ("a class holding a state in the matcher", ApprovalForwardingPolicyTests.mutate(sources, Self.matcherPath) {
                $0 + "\nfinal class ZZBox: @unchecked Sendable { var folding = ApprovalFloor.Folding() }\n" }),
            ("a lazy table in the matcher", ApprovalForwardingPolicyTests.mutate(sources, Self.matcherPath) {
                $0 + "\nstruct ZZTable { lazy var seen: Set<[UInt8]> = [] }\n" }),
            ("the type named in the gate", ApprovalForwardingPolicyTests.mutate(sources, gatePath) {
                $0 + "\nextension ApprovalGate { static let zzFolding = ApprovalFloor.Folding() }\n" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.foldStateFailures(mutant).isEmpty, "canary '\(name)': the lock must report it")
        }
        // Controls: an identifier that only contains the type's name, and a
        // comment naming it, are not mentions.
        let controls = ApprovalForwardingPolicyTests.mutate(sources, ApprovalForwardingPolicyTests.intakePath) {
            $0 + LidGuardStructureTests.codeOnly("\n// The scan creates a Folding per check.\n") + "\nlet zzFoldingCount = 1, foldingNote = 2\n"
        }
        #expect(controls.map { $0.text } != sources.map { $0.text }, "the controls applied")
        #expect(Self.foldStateFailures(controls).isEmpty, "controls: \(Self.foldStateFailures(controls))")
    }
}
