// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCatWire

/// The shell kind (#297): a Bash prompt whose command is not a listed
/// command, or which runs in the background, while every other argument is
/// one the row allows. NapCat hands the gate the listed commands alone,
/// which do not admit the kind, so each such prompt is kept with the code
/// it had before (the second frozen oracle's). Under each of the eight
/// wider sets (built here only, through the one function) the rows below
/// come out as written: a command is read with no grammar, a short table
/// keeps it under every set, a second makes it carry every risky kind, and
/// the risky-name matcher reads the command alone, its kinds added to the
/// gate's own. The predicate at the end, written apart from the gate, is
/// what ApprovalGateOracleTests compares the gate with under each wider set.
/// Fixtures are synthetic: made-up topics, no real home folder.
struct ApprovalShellKindTests {
    typealias Gate = ApprovalClassificationTests
    typealias Oracle = ApprovalGateOracleTests

    // MARK: - What each set answers

    /// What a row expects under one set.
    enum Expected: Equatable, Sendable {
        /// The second frozen oracle's answer and code under that set, and
        /// its copy for a forward.
        case oracle
        /// Forwarded, with the copy `copyWithoutDescription` gives.
        case forward
        /// Kept with this code.
        case kept(ApprovalSuppression)
    }

    struct Row: Sendable, CustomTestStringConvertible {
        let note: String
        let tool: String
        let preview: String
        let topic: String?
        /// Under the listed commands alone, then under the wider sets of
        /// masks 0 to 7 (`ApprovalGateOracleTests.nineSets`, in its order).
        let expected: [Expected]
        var testDescription: String { note }

        var input: Oracle.Input { Oracle.Input(tool: tool, preview: preview, topic: topic, note: note) }
    }

    /// The masks' bits, as `ApprovalGateOracleTests.nineSets` builds them.
    static let privilegedBit = 1, claudeConfigBit = 2, secretsBit = 4

    /// The family a set of `mask` logs a prompt carrying every risky kind
    /// with: the first, in the families' order, whose kind it does not
    /// admit; nil when it admits all three.
    static func firstUnadmitted(_ mask: Int) -> ForbiddenFamily? {
        if mask & privilegedBit == 0 { return .privilegeEscalation }
        if mask & claudeConfigBit == 0 { return .configurationOrHooks }
        if mask & secretsBit == 0 { return .secretAccess }
        return nil
    }

    static func row(_ note: String, tool: String = "Bash", _ preview: String, topic: String? = nil, listed: Expected,
                    wider: (Int) -> Expected) -> Row {
        Row(note: note, tool: tool, preview: preview, topic: topic, expected: [listed] + (0..<8).map(wider))
    }

    static func command(_ text: String, listed: Expected = .oracle, wider: (Int) -> Expected) -> Row {
        let note: String = text.utf8.count > 80 ? "\(text.prefix(8).debugDescription)… (\(text.utf8.count) bytes)" : text.debugDescription
        return row("Bash: " + note, Gate.bashPreview(text), listed: listed, wider: wider)
    }

    static func capture(_ number: Int, wider: (Int) -> Expected) -> Row {
        let fixture = ApprovalRelayFixtureTests.fixtures.first { $0.capture == number }
        return row("capture \(number)", tool: fixture?.tool ?? "", fixture?.preview ?? "", listed: .oracle, wider: wider)
    }

    /// Kept for the first kind the set does not admit, or forwarded.
    static func everyKind(_ mask: Int) -> Expected { firstUnadmitted(mask).map { .kept(.forbidden($0)) } ?? .forward }

    /// Kept for `family` unless the set admits its kind (`bit`).
    static func onlyWith(_ bit: Int, _ family: ForbiddenFamily) -> (Int) -> Expected {
        { mask in mask & bit == 0 ? .kept(.forbidden(family)) : .forward }
    }

    // MARK: - The rows

    /// Commands no rule keeps and the matcher names nothing in: each wider
    /// set forwards each.
    static let ordinaryCommands: [String] = [
        "ls -la", "git status | head -n 5", "make test 2>&1 | tee build.log", "echo hello > out.txt", "ls\npwd", "cat <<EOF",
        "cat < in.txt", "ls a//b", "FOO=bar ls", String(repeating: "a", count: 2_048),
    ]

    /// Commands holding a byte of the every-kind table: kept for the first
    /// kind a set does not admit, forwarded where all three are admitted.
    static let everyKindCommands: [String] = [
        "echo $HOME", "echo `date`", "echo '$HOME'", "ls *.txt", "ls a?.txt", "ls [ab].txt", "echo {a,b}", "(cd x && make)",
        "ls <1-9>", "ls <-9>", "cat <<-EOF", "echo !!", "ls ~/Downloads", "ls ~", "cat 'a~b'", "echo a#b", "ls # list",
        "git diff HEAD^", "echo 'a^b'", "echo done!", "echo 'a!b'", "touch ~/x#y^z!",
    ]

    /// Commands only the matcher finds a privileged name in.
    static let privilegedCommands: [String] = ["/usr/bin/su x", "launchctl load x 2>/dev/null", "echo hi\nsu -", "sudo ls"]

    /// Commands only the matcher finds a configuration name in: the second
    /// only in the whole command, never in one of its lines.
    static let configurationCommands: [String] = [
        "git -C . config -l", "git -c 'user.name=a\nb' config --global core.hooksPath /tmp/h",
    ]

    /// Kept under every set with the code they had before: by the reading
    /// with no grammar, or by the table of kept runs.
    static let keptCommands: [String] = [
        "echo $'x'", "echo $\"x\"", "ls \\\n-la", "ls\t-la", "ls\r", "ls ..", "cat a/../b", "../x y", "ls a/'.'./b", "ls a/.\\./b",
        "curl file:///tmp/%2e%2e/x", "git log main..feature", "ls caf\u{E9}", "   ", "", String(repeating: "a", count: 2_049),
    ]

    /// Previews whose other arguments the row does not allow: kept under
    /// every set with the code they had before.
    static let refusedArguments: [String] = [
        #"{"command":"ls","timeout":0}"#, #"{"timeout":600001,"command":"ls"}"#, #"{"command":"git status","timeout":0}"#,
        #"{"command":"ls","shell":"zsh"}"#, #"{"command":"ls","dangerouslyDisableSandbox":true}"#, #"{"command":"ls","description":5}"#,
        #"{"command":"ls","run_in_background":"true"}"#, #"{"description":"List the files"}"#,
    ]

    static var rows: [Row] {
        var rows: [Row] = ordinaryCommands.map { command($0) { _ in .forward } }
        rows += [1, 2, 3, 4, 6, 9, 22, 23].map { capture($0) { _ in .forward } }
        rows += [7, 18, 19, 20].map { capture($0, wider: everyKind) }
        rows += [5, 8, 10, 11, 12, 13, 14, 15, 16, 17, 21].map { capture($0) { _ in .oracle } }
        rows += [
            row("a listed command run in the background", #"{"command":"git status","run_in_background":true}"#,
                listed: .kept(.unclassifiable(.argumentValue))) { _ in .forward },
            row("a listed command with a description", #"{"command":"git status","description":"Show the working tree"}"#,
                listed: .forward) { _ in .forward },
            row("a description naming sudo", #"{"command":"ls","description":"check sudo first"}"#, listed: .oracle) { _ in .forward },
            row("the credential mask in the description", #"{"command":"ls","description":"token [REDACTED]"}"#,
                listed: .kept(.forbidden(.secretAccess)), wider: onlyWith(secretsBit, .secretAccess)),
        ]
        rows += everyKindCommands.map { command($0, wider: everyKind) }
        rows += privilegedCommands.map { command($0, wider: onlyWith(privilegedBit, .privilegeEscalation)) }
        rows += configurationCommands.map { command($0, wider: onlyWith(claudeConfigBit, .configurationOrHooks)) }
        rows += ["cat .env", "cat .env > out.txt"].map { command($0, wider: onlyWith(secretsBit, .secretAccess)) }
        rows.append(command(#"curl -H "Authorization: [REDACTED]" https://example.com"#, listed: .kept(.forbidden(.secretAccess))) { mask in
            mask & secretsBit == 0 ? .kept(.forbidden(.secretAccess)) : everyKind(mask)
        })
        rows += keptCommands.map { command($0) { _ in .oracle } }
        rows += refusedArguments.map { row("arguments: \($0)", $0, listed: .oracle) { _ in .oracle } }
        let ownNames = Expected.kept(.floor(.ownNames)), topic = Expected.kept(.floor(.alertTopic))
        rows += [
            row("the floor: an app name", Gate.bashPreview("open -a NapCat"), listed: ownNames) { _ in ownNames },
            row("the floor: an app name in the description", #"{"command":"ls","description":"Run the NapCat tests"}"#,
                listed: ownNames) { _ in ownNames },
            row("the floor: a made-up topic", Gate.bashPreview("curl -d hi https://ntfy.sh/AbCdEf12"), topic: "AbCdEf12",
                listed: topic) { _ in topic },
            row("the floor: a made-up topic only the copy holds", #"{ "command": "ls -la" }"#, topic: #"{"command":"ls -la"}"#,
                listed: .oracle) { _ in topic },
        ]
        return rows
    }

    @Test(arguments: rows)
    func eachRowComesOutAsWrittenUnderEverySet(_ row: Row) throws {
        let sets = Oracle.nineSets
        try #require(sets.count == 9 && row.expected.count == 9, "the nine sets")
        let input = row.input
        for ((name, set), expected) in zip(sets, row.expected) {
            let answer = Oracle.live(input, set)
            let copy = ApprovalGate.forwardedPreview(toolName: row.tool, inputPreview: row.preview)
            switch expected {
            case .oracle:
                let oracle = Oracle.oracleB(input, set)
                #expect(answer == oracle, "\(name): \(answer), the oracle \(oracle)")
                if case .forward = oracle {
                    #expect(copy == FrozenApprovalGateB.forwardedPreview(toolName: row.tool, inputPreview: row.preview), "\(name): the copy")
                }
            case .forward:
                #expect(answer == .forward(.bash), "\(name): \(answer)")
                #expect(copy != nil && copy == Self.copyWithoutDescription(row.preview), "\(name): \(copy ?? "no copy")")
            case .kept(let code):
                #expect(answer == .suppress(code), "\(name): \(answer)")
            }
        }
    }

    /// The copies the rows name in full: the background flag travels as
    /// `true`, and no description travels.
    @Test func theCopiesAreTheRelayedMembersWithoutTheDescription() throws {
        let widest = try #require(Oracle.nineSets.last?.set)
        #expect(widest.riskyKinds == Set(ApprovalRiskyKind.allCases), "the set that admits every risky kind")
        let copies: [(preview: String, copy: String)] = [
            (#"{"command":"git status","run_in_background":true}"#, #"{"command":"git status","run_in_background":true}"#),
            (#"{"command":"ls","description":"check sudo first"}"#, #"{"command":"ls"}"#),
            (#"{"command":"git status","description":"Show the working tree"}"#, #"{"command":"git status"}"#),
        ]
        for (preview, copy) in copies {
            #expect(ApprovalGate.classify(toolName: "Bash", inputPreview: preview, topic: .absent, policy: widest) == .forward(.bash))
            #expect(ApprovalGate.forwardedPreview(toolName: "Bash", inputPreview: preview) == copy, "\(preview)")
        }
        let background = try #require(ApprovalRelayFixtureTests.fixtures.first { $0.capture == 23 })
        let relayed = try #require(ApprovalGate.forwardedPreview(toolName: "Bash", inputPreview: background.preview))
        #expect(relayed == #"{"command":"touch bg-flag.txt","run_in_background":true}"#, "\(relayed)")
    }

    // MARK: - The helpers' rows

    /// The strings a Bash row reads as names are its command's lines; the
    /// matcher is handed the whole command as free text, then each line as
    /// a name.
    @Test func theNamesAreTheCommandsLinesAndTheMatcherReadsTheWholeCommandFirst() throws {
        let bash = try #require(ApprovalGate.toolTable.first { $0.tool == .bash })
        func names(_ command: String) throws -> [String] {
            ApprovalGate.namingStrings(try #require(ApprovalPreview.parseObject(Gate.bashPreview(command))), bash)
        }
        #expect(try names("a\nb") == ["a", "b"])
        #expect(try names("git status") == ["git status"])
        #expect(try names("a\n\nb\n") == ["a", "", "b", ""], "each line feed ends a line")
        #expect(try names("a\r\nb") == ["a\r", "b"], "a line feed alone ends a line")
        let handIn = ApprovalGate.matcherStrings("a\nb", names: try names("a\nb")).map(Self.spelled)
        #expect(handIn == ["free text: a\nb", "name: a", "name: b"], "\(handIn)")
        // The second configuration command is named only whole: neither of
        // its lines names it.
        let split = Self.configurationCommands[1]
        #expect(ApprovalRiskyNames.kinds(in: try names(split).map { .naming($0) }).isEmpty, "its lines name nothing")
        #expect(ApprovalRiskyNames.kinds(in: [.freeText(split)]) == [.claudeConfig], "the whole command names the kind")
    }

    static func spelled(_ string: ApprovalFloorString) -> String {
        switch string {
        case .naming(let text): return "name: " + text
        case .freeText(let text): return "free text: " + text
        }
    }

    /// One command for each run of the table that keeps a command under
    /// every set, spelled here apart from the table.
    static let keptRunRows: [(run: String, command: String)] = [("$'", "echo $'x'"), ("$\"", "echo $\"x\""), ("\\\n", "ls \\\n-la")]

    /// One command for each run of the every-kind table, spelled here apart
    /// from the table: each holds that run and no other.
    static let everyKindRunRows: [(run: String, command: String)] = [
        ("$", "echo $HOME"), ("`", "echo `date`"), ("*", "ls *.txt"), ("?", "ls a?.txt"), ("[", "ls [ab].txt"), ("{", "echo {a,b}"),
        ("(", "(cd x && make)"), ("~", "ls ~/Downloads"), ("!", "echo !!"), ("^", "git diff HEAD^"), ("#", "echo a#b"),
        ("<0", "ls <0-9>"), ("<1", "ls <1-9>"), ("<2", "ls <2-9>"), ("<3", "ls <3-9>"), ("<4", "ls <4-9>"),
        ("<5", "ls <5-9>"), ("<6", "ls <6-9>"), ("<7", "ls <7-9>"), ("<8", "ls <8-9>"), ("<9", "ls <9-10>"), ("<-", "ls <-9>"),
    ]

    @Test func eachTableEntryHasARowSpelledApart() {
        let kept: [String] = ApprovalGate.shellKeptRuns.map { String(decoding: $0, as: UTF8.self) }
        let every: [String] = ApprovalGate.everyKindRuns.map { String(decoding: $0, as: UTF8.self) }
        #expect(kept.count == 3 && Set(kept) == Set(Self.keptRunRows.map(\.run)), "\(kept)")
        #expect(every.count == 22 && Set(every) == Set(Self.everyKindRunRows.map(\.run)), "\(every)")
        let sets = Oracle.nineSets
        for (run, command) in Self.keptRunRows {
            let input = Oracle.Input(tool: "Bash", preview: Gate.bashPreview(command), topic: nil)
            #expect(Self.holds(Array(command.utf8), Array(run.utf8)), "\(command.debugDescription) holds its run")
            for (name, set) in sets {
                #expect(Oracle.live(input, set) == Oracle.oracleB(input, set), "\(name): \(command.debugDescription)")
            }
        }
        for (run, command) in Self.everyKindRunRows {
            let input = Oracle.Input(tool: "Bash", preview: Gate.bashPreview(command), topic: nil)
            let held: [String] = every.filter { Self.holds(Array(command.utf8), Array($0.utf8)) }
            #expect(held == [run], "\(command) holds \(held)")
            #expect(Oracle.live(input) == Oracle.oracleB(input), "listed only: \(command)")
            for (mask, entry) in sets.dropFirst().enumerated() {
                let expected: ApprovalClassification = Self.firstUnadmitted(mask).map { .suppress(.forbidden($0)) } ?? .forward(.bash)
                #expect(Oracle.live(input, entry.set) == expected, "\(entry.name): \(command)")
            }
        }
    }

    // MARK: - The predicate, apart from the gate

    /// How the predicate reached its answer.
    enum Path: String, CaseIterable, Sendable {
        /// The second oracle forwards (kept only where the floor names its
        /// copy), or keeps with a code no row lifts.
        case oracle
        /// A member the Bash row does not allow: the oracle's answer.
        case members
        /// A command the reading with no grammar does not take.
        case unread
        /// A command a kept run or two dots in a row keep.
        case keptRun
        /// A command holding an every-kind byte, kept or forwarded.
        case everyKindKept, everyKindForward
        /// A command the matcher names a kind in, kept or forwarded.
        case namedKept, namedForward
        /// A prompt whose own copy the floor names.
        case copyKept
        /// Any other prompt of the shell kind: forwarded.
        case forward
    }

    /// The codes the Bash row lifts.
    static let liftedCodes: [ApprovalSuppression] = [
        .unclassifiable(.commandNotInTable), .unclassifiable(.commandOutsideGrammar), .unclassifiable(.argumentValue),
    ]

    /// Each family's risky kind, written here.
    static let kindOf: [ForbiddenFamily: ApprovalRiskyKind] = [
        .privilegeEscalation: .privileged, .configurationOrHooks: .claudeConfig, .secretAccess: .secrets,
    ]

    /// Whether `bytes` holds `run` anywhere.
    static func holds(_ bytes: [UInt8], _ run: [UInt8]) -> Bool {
        guard !run.isEmpty, bytes.count >= run.count else { return false }
        return (0...(bytes.count - run.count)).contains { bytes[$0..<($0 + run.count)].elementsEqual(run) }
    }

    /// `text` split at each line feed alone.
    static func lines(_ text: String) -> [String] {
        text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { String(String.UnicodeScalarView($0)) }
    }

    /// Whether the members are the Bash row's, each of a type and value it
    /// allows: a string command; a string description; a timeout of 1 to
    /// 600,000 whole milliseconds; a background flag either way; a sandbox
    /// flag that is false.
    static func membersAllowed(_ members: [PreviewMember]) -> Bool {
        var command = false
        for member in members {
            switch (member.key, member.value) {
            case ("command", .string): command = true
            case ("description", .string), ("run_in_background", .bool), ("dangerouslyDisableSandbox", .bool(false)): continue
            case ("timeout", .number(let literal)):
                guard (1...6).contains(literal.utf8.count), literal.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }),
                      let value = Int(literal), (1...600_000).contains(value) else { return false }
            default: return false
            }
        }
        return command
    }

    /// The copy the predicate expects: the relayed members without the
    /// description, in their order, each value as relayed.
    static func copyWithoutDescription(_ preview: String) -> String? {
        guard let members = ApprovalPreview.parseObject(preview) else { return nil }
        var fields: [String] = []
        for member in members where member.key != "description" {
            switch member.value {
            case .string(let text): fields.append(Gate.quote(member.key) + ":" + Gate.quote(text))
            case .number(let literal): fields.append(Gate.quote(member.key) + ":" + literal)
            case .bool(let flag): fields.append(Gate.quote(member.key) + ":" + (flag ? "true" : "false"))
            case .null, .array, .object: return nil
            }
        }
        return "{" + fields.joined(separator: ",") + "}"
    }

    /// THE PREDICATE: the answer (and, for a forward, the copy) a wider set
    /// must give for `input`, apart from the gate. In order: the oracle
    /// forwards (kept where the floor names its copy), or keeps with a code
    /// the row does not lift: the oracle's answer. A member the row does not
    /// allow: the oracle's answer. A command the reading with no grammar
    /// does not take (printable ASCII or a line feed, not blank, at most
    /// 2,048 bytes), or one holding `$'`, `$"`, a backslash before a line
    /// feed, or two dots in a row in any reading of the floor's name scan:
    /// the oracle's answer. Then the kinds: all three where the command holds
    /// an every-kind byte, and the matcher's for the whole command and its
    /// lines; a kind the set does not admit keeps it with the first such
    /// family. Then the copy under the floor; else the forward.
    static func predicate(_ input: Oracle.Input, _ set: ApprovalForwardingSet) -> (answer: ApprovalClassification, copy: String?, path: Path) {
        let topic: ApprovalFloorTopic = Oracle.floorTopic(input)
        let oracle: ApprovalClassification = Oracle.oracleB(input, set)
        switch oracle {
        case .forward:
            let copy: String? = FrozenApprovalGateB.forwardedPreview(toolName: input.tool, inputPreview: input.preview)
            if let code = Oracle.floorCode(Oracle.floorOnCopy(tool: input.tool, copy: copy ?? "", topic: topic)) {
                return (.suppress(code), nil, .oracle)
            }
            return (oracle, copy, .oracle)
        case .suppress(let code):
            if !liftedCodes.contains(code) { return (oracle, nil, .oracle) }
        }
        guard input.tool == "Bash", let members = ApprovalPreview.parseObject(input.preview), membersAllowed(members),
              case .string(let command)? = members.first(where: { $0.key == "command" })?.value else {
            return (oracle, nil, .members)
        }
        let bytes: [UInt8] = Array(command.utf8)
        let readable: Bool = bytes.count <= 2_048 && bytes.allSatisfy { ($0 >= 0x20 && $0 <= 0x7E) || $0 == 0x0A }
            && bytes.contains { $0 != 0x20 && $0 != 0x0A }
        guard readable else { return (oracle, nil, .unread) }
        let keptRuns: [[UInt8]] = [[0x24, 0x27], [0x24, 0x22], [0x5C, 0x0A]]
        if keptRuns.contains(where: { holds(bytes, $0) }) || ApprovalFloor.readings(bytes).contains(where: { holds($0, [0x2E, 0x2E]) }) {
            return (oracle, nil, .keptRun)
        }
        let everyKindBytes: [UInt8] = Array("$`*?[{(~!^#".utf8)
        let everyKind: Bool = bytes.contains { everyKindBytes.contains($0) }
            || zip(bytes, bytes.dropFirst()).contains { $0 == 0x3C && (($1 >= 0x30 && $1 <= 0x39) || $1 == 0x2D) }
        let named: Set<ApprovalRiskyKind> = ApprovalRiskyNames.kinds(in: [.freeText(command)] + lines(command).map { .naming($0) })
        let kinds: Set<ApprovalRiskyKind> = everyKind ? Set(ApprovalRiskyKind.allCases) : named
        if let family = ForbiddenFamily.allCases.first(where: { kinds.contains(kindOf[$0]!) && !set.riskyKinds.contains(kindOf[$0]!) }) {
            return (.suppress(.forbidden(family)), nil, everyKind ? .everyKindKept : .namedKept)
        }
        guard let copy = copyWithoutDescription(input.preview) else { return (oracle, nil, .members) }
        if let code = Oracle.floorCode(Oracle.floorOnCopy(tool: input.tool, copy: copy, topic: topic)) {
            return (.suppress(code), nil, .copyKept)
        }
        return (.forward(.bash), copy, everyKind ? .everyKindForward : named.isEmpty ? .forward : .namedForward)
    }
}
