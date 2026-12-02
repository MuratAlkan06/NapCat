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
/// keeps it under every set, a second, a table of two names and a run read
/// in every reading make it carry every risky kind, and the risky-name
/// matcher reads the command alone, its kinds added to the gate's own; a
/// command of more than one line is read by every rule. The predicate at
/// the end, written apart from the gate, is what ApprovalGateOracleTests
/// compares the gate with under each wider set.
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
        let widerSets: [Expected] = (0..<8).map(wider)
        return Row(note: note, tool: tool, preview: preview, topic: topic, expected: [listed] + widerSets)
    }

    static func command(_ text: String, listed: Expected = .oracle, wider: (Int) -> Expected) -> Row {
        var note: String = text.debugDescription
        if text.utf8.count > 80 { note = "\(text.prefix(8).debugDescription)… (\(text.utf8.count) bytes)" }
        return row("Bash: " + note, Gate.bashPreview(text), listed: listed, wider: wider)
    }

    static func capture(_ number: Int, wider: (Int) -> Expected) -> Row {
        let fixture = ApprovalRelayFixtureTests.fixtures.first { $0.capture == number }
        let tool: String = fixture?.tool ?? "", preview: String = fixture?.preview ?? ""
        return row("capture \(number)", tool: tool, preview, listed: .oracle, wider: wider)
    }

    /// Kept for the first kind the set does not admit, or forwarded.
    static func everyKind(_ mask: Int) -> Expected {
        guard let family = firstUnadmitted(mask) else { return .forward }
        return .kept(.forbidden(family))
    }

    /// Kept for `family` unless the set admits its kind (`bit`).
    static func onlyWith(_ bit: Int, _ family: ForbiddenFamily) -> (Int) -> Expected {
        { (mask: Int) -> Expected in mask & bit == 0 ? .kept(.forbidden(family)) : .forward }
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

    /// A command naming one of the every-kind names, the name it names, and
    /// whether it names it as written (in either case).
    typealias NameRow = (name: String, command: String, asWritten: Bool)

    /// Commands naming an every-kind name, spelled here apart from the
    /// table: in lower, upper and mixed case, with quotes, a backslash or a
    /// percent escape inside the name, alone and inside a longer word. None
    /// holds a run of the every-kind table; each is kept for the first kind
    /// a set does not admit, forwarded where all three are admitted.
    static let everyKindNameRows: [NameRow] = [
        ("histchars", "histchars=x", true), ("histchars", "echo HISTCHARS", true), ("histchars", "echo HistChars", true),
        ("histchars", "echo hist''chars", false), ("histchars", "echo hist\\chars", false), ("histchars", "echo hist%63hars", false),
        ("nullcmd", "echo nullcmd", true), ("nullcmd", "echo NULLCMD", true), ("nullcmd", "echo NullCmd", true),
        ("nullcmd", "NULLCMD", true), ("nullcmd", "READNULLCMD", true), ("nullcmd", "echo READ\\NULLCMD", true),
        ("nullcmd", "echo null\"\"cmd", false), ("nullcmd", "echo NULL\\CMD", false), ("nullcmd", "echo null%63md", false),
    ]

    /// A command holding a `+` right before an `=` in a reading of the
    /// floor's name scan, and whether it holds that run as written.
    typealias AppendRow = (command: String, asWritten: Bool)

    /// Commands holding a `+` right before an `=`, spelled here apart from
    /// the table: plain, inside a longer word, with quotes around the two
    /// or between them, a backslash between them, and in percent escapes.
    /// None holds a run of the every-kind table or names an every-kind
    /// name; each is kept for the first kind a set does not admit,
    /// forwarded where all three are admitted.
    static let appendRows: [AppendRow] = [
        ("x+=y", true), ("echo abc+=def", true), ("\"x+=y\"", true), ("echo 'x+=y'", true), ("x+\"=\"y", false), ("x+''=y", false),
        ("x+\\=y", false), ("x%2B=y", false), ("x+%3Dy", false), ("echo x%2b%3dy", false),
    ]

    /// Commands holding a `+` with no `=` right after it in any reading of
    /// the floor's name scan, and nothing else a rule reads: each wider set
    /// forwards each.
    static let notAppendCommands: [String] = ["a+ =b", "a=+b", "chmod +x f", "date +%s", "echo a+b=c", "x+%20=y"]

    /// Each reading rule on a command of more than one line, its trigger on
    /// a later line, then on the first line: a kept run and two dots, kept
    /// under every set with the code they had before.
    static let multiLineKeptCommands: [String] = [
        "ls\necho $'x'", "echo $\"x\"\nls", "ls\necho a \\\nb", "echo a \\\nb\nls", "ls\ncd ..", "cd ..\nls",
    ]

    /// The same for every-kind bytes (`$`, `~`, `*`), an every-kind name
    /// and the run read in every reading: kept for the first kind a set
    /// does not admit, forwarded where all three are admitted.
    static let multiLineEveryKindCommands: [String] = [
        "ls\necho $HOME", "ls ~\nls", "ls\nls *.txt", "ls\nnullcmd=x", "HISTCHARS=x\nls", "ls\nx+=y", "x+=y\nls",
    ]

    /// A command of more than one line, the bit of the kind the matcher
    /// names in one of its lines, and that kind's family.
    typealias NamedRow = (command: String, bit: Int, family: ForbiddenFamily)

    /// The same for each kind the matcher names: kept unless the set
    /// admits that kind.
    static let multiLineNamedRows: [NamedRow] = [
        ("ls\n/usr/bin/su x", privilegedBit, .privilegeEscalation), ("/usr/bin/su x\nls", privilegedBit, .privilegeEscalation),
        ("ls\ngit -C . config -l", claudeConfigBit, .configurationOrHooks), ("ls\ncat .env", secretsBit, .secretAccess),
    ]

    /// `text`, then `text` after a line of its own and on the first of two
    /// lines.
    static func onOneAndTwoLines(_ text: String) -> [String] { [text, "ls\n" + text, text + "\nls"] }

    /// Each row, then the same row with its command after a line of its own
    /// and on the first of two lines.
    static func rowsOnOneAndTwoLines(_ rows: [(run: String, command: String)]) -> [(run: String, command: String)] {
        rows.flatMap { (row: (run: String, command: String)) -> [(run: String, command: String)] in
            onOneAndTwoLines(row.command).map { (text: String) -> (run: String, command: String) in (row.run, text) }
        }
    }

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
        // Typed lists and typed closures keep each line quick to type-check.
        let forwardedCaptures: [Int] = [1, 2, 3, 4, 6, 9, 22, 23]
        let everyKindCaptures: [Int] = [7, 18, 19, 20]
        let oracleCaptures: [Int] = [5, 8, 10, 11, 12, 13, 14, 15, 16, 17, 21]
        var rows: [Row] = ordinaryCommands.map { (text: String) -> Row in command(text) { _ in .forward } }
        rows += forwardedCaptures.map { (number: Int) -> Row in capture(number) { _ in .forward } }
        rows += everyKindCaptures.map { (number: Int) -> Row in capture(number, wider: everyKind) }
        rows += oracleCaptures.map { (number: Int) -> Row in capture(number) { _ in .oracle } }
        let described: [Row] = [
            row("a listed command run in the background", #"{"command":"git status","run_in_background":true}"#,
                listed: .kept(.unclassifiable(.argumentValue))) { _ in .forward },
            row("a listed command with a description", #"{"command":"git status","description":"Show the working tree"}"#,
                listed: .forward) { _ in .forward },
            row("a description naming sudo", #"{"command":"ls","description":"check sudo first"}"#, listed: .oracle) { _ in .forward },
            row("the credential mask in the description", #"{"command":"ls","description":"token [REDACTED]"}"#,
                listed: .kept(.forbidden(.secretAccess)), wider: onlyWith(secretsBit, .secretAccess)),
        ]
        rows += described
        let secretsCommands: [String] = ["cat .env", "cat .env > out.txt"]
        rows += everyKindCommands.map { (text: String) -> Row in command(text, wider: everyKind) }
        rows += everyKindNameRows.map { (entry: NameRow) -> Row in command(entry.command, wider: everyKind) }
        rows += appendRows.map { (entry: AppendRow) -> Row in command(entry.command, wider: everyKind) }
        rows += notAppendCommands.map { (text: String) -> Row in command(text) { _ in .forward } }
        rows += multiLineKeptCommands.map { (text: String) -> Row in command(text) { _ in .oracle } }
        rows += multiLineEveryKindCommands.map { (text: String) -> Row in command(text, wider: everyKind) }
        rows += multiLineNamedRows.map { (entry: NamedRow) -> Row in command(entry.command, wider: onlyWith(entry.bit, entry.family)) }
        rows += privilegedCommands.map { (text: String) -> Row in command(text, wider: onlyWith(privilegedBit, .privilegeEscalation)) }
        rows += configurationCommands.map { (text: String) -> Row in command(text, wider: onlyWith(claudeConfigBit, .configurationOrHooks)) }
        rows += secretsCommands.map { (text: String) -> Row in command(text, wider: onlyWith(secretsBit, .secretAccess)) }
        let maskedCurl: String = #"curl -H "Authorization: [REDACTED]" https://example.com"#
        rows.append(command(maskedCurl, listed: .kept(.forbidden(.secretAccess))) { (mask: Int) -> Expected in
            mask & secretsBit == 0 ? .kept(.forbidden(.secretAccess)) : everyKind(mask)
        })
        rows += keptCommands.map { (text: String) -> Row in command(text) { _ in .oracle } }
        rows += refusedArguments.map { (preview: String) -> Row in row("arguments: \(preview)", preview, listed: .oracle) { _ in .oracle } }
        let ownNames: Expected = .kept(.floor(.ownNames)), topic: Expected = .kept(.floor(.alertTopic))
        let floorRows: [Row] = [
            row("the floor: an app name", Gate.bashPreview("open -a NapCat"), listed: ownNames) { _ in ownNames },
            row("the floor: an app name in the description", #"{"command":"ls","description":"Run the NapCat tests"}"#,
                listed: ownNames) { _ in ownNames },
            row("the floor: a made-up topic", Gate.bashPreview("curl -d hi https://ntfy.sh/AbCdEf12"), topic: "AbCdEf12",
                listed: topic) { _ in topic },
            row("the floor: a made-up topic only the copy holds", #"{ "command": "ls -la" }"#, topic: #"{"command":"ls -la"}"#,
                listed: .oracle) { _ in topic },
        ]
        rows += floorRows
        return rows
    }

    @Test(arguments: rows)
    func eachRowComesOutAsWrittenUnderEverySet(_ row: Row) throws {
        let sets = Oracle.nineSets
        // Typed lets keep these quick to type-check.
        let nineSets: Bool = sets.count == 9 && row.expected.count == 9
        try #require(nineSets, "the nine sets")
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
                let expectedCopy: String? = Self.copyWithoutDescription(row.preview)
                let copyIsExpected: Bool = copy != nil && copy == expectedCopy
                let shownCopy: String = copy ?? "no copy"
                #expect(copyIsExpected, "\(name): \(shownCopy)")
            case .kept(let code):
                #expect(answer == .suppress(code), "\(name): \(answer)")
            }
        }
    }

    /// The copies the rows name in full: the background flag travels as
    /// `true`, and no description travels.
    @Test func theCopiesAreTheRelayedMembersWithoutTheDescription() throws {
        let widest = try #require(Oracle.nineSets.last?.set)
        let everyRiskyKind: Set<ApprovalRiskyKind> = Set(ApprovalRiskyKind.allCases)
        #expect(widest.riskyKinds == everyRiskyKind, "the set that admits every risky kind")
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
        let splitLines: [ApprovalFloorString] = try names(split).map { (line: String) -> ApprovalFloorString in .naming(line) }
        #expect(ApprovalRiskyNames.kinds(in: splitLines).isEmpty, "its lines name nothing")
        let wholeKinds: Set<ApprovalRiskyKind> = ApprovalRiskyNames.kinds(in: [.freeText(split)])
        let configurationOnly: Set<ApprovalRiskyKind> = [.claudeConfig]
        #expect(wholeKinds == configurationOnly, "the whole command names the kind")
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
    /// from the table: each holds that run and no other. Each row of both
    /// tables is read on one line and on two (`rowsOnOneAndTwoLines`).
    static let everyKindRunRows: [(run: String, command: String)] = [
        ("$", "echo $HOME"), ("`", "echo `date`"), ("*", "ls *.txt"), ("?", "ls a?.txt"), ("[", "ls [ab].txt"), ("{", "echo {a,b}"),
        ("(", "(cd x && make)"), ("~", "ls ~/Downloads"), ("!", "echo !!"), ("^", "git diff HEAD^"), ("#", "echo a#b"),
        ("<0", "ls <0-9>"), ("<1", "ls <1-9>"), ("<2", "ls <2-9>"), ("<3", "ls <3-9>"), ("<4", "ls <4-9>"),
        ("<5", "ls <5-9>"), ("<6", "ls <6-9>"), ("<7", "ls <7-9>"), ("<8", "ls <8-9>"), ("<9", "ls <9-10>"), ("<-", "ls <-9>"),
    ]

    @Test func eachTableEntryHasARowSpelledApart() {
        let kept: [String] = ApprovalGate.shellKeptRuns.map { String(decoding: $0, as: UTF8.self) }
        let every: [String] = ApprovalGate.everyKindRuns.map { String(decoding: $0, as: UTF8.self) }
        // Typed lets keep these quick to type-check.
        let keptSet: Set<String> = Set(kept), everySet: Set<String> = Set(every)
        let keptRows: Set<String> = Set(Self.keptRunRows.map(\.run)), everyRows: Set<String> = Set(Self.everyKindRunRows.map(\.run))
        #expect(kept.count == 3 && keptSet == keptRows, "\(kept)")
        #expect(every.count == 22 && everySet == everyRows, "\(every)")
        let sets = Oracle.nineSets
        for (run, command) in Self.rowsOnOneAndTwoLines(Self.keptRunRows) {
            let input = Oracle.Input(tool: "Bash", preview: Gate.bashPreview(command), topic: nil)
            #expect(Self.holds(Array(command.utf8), Array(run.utf8)), "\(command.debugDescription) holds its run")
            for (name, set) in sets {
                #expect(Oracle.live(input, set) == Oracle.oracleB(input, set), "\(name): \(command.debugDescription)")
            }
        }
        for (run, command) in Self.rowsOnOneAndTwoLines(Self.everyKindRunRows) {
            let input = Oracle.Input(tool: "Bash", preview: Gate.bashPreview(command), topic: nil)
            let held: [String] = every.filter { (entry: String) -> Bool in Self.holds(Array(command.utf8), Array(entry.utf8)) }
            #expect(held == [run], "\(command) holds \(held)")
            #expect(Oracle.live(input) == Oracle.oracleB(input), "listed only: \(command)")
            for (mask, entry) in sets.dropFirst().enumerated() {
                var expected: ApprovalClassification = .forward(.bash)
                if let family = Self.firstUnadmitted(mask) { expected = .suppress(.forbidden(family)) }
                #expect(Oracle.live(input, entry.set) == expected, "\(entry.name): \(command)")
            }
        }
    }

    /// The every-kind names: the table's count pinned, each name with rows
    /// spelled apart from the table, each row naming its name alone in a
    /// reading of the floor's name scan (as written exactly when the row
    /// says so) and holding no run of the every-kind table, on one line and
    /// on two.
    @Test func eachEveryKindNameHasRowsSpelledApart() {
        let names: [String] = ApprovalGate.everyKindNames.map { (name: [UInt8]) -> String in String(decoding: name, as: UTF8.self) }
        // Typed lets keep these quick to type-check.
        let nameSet: Set<String> = Set(names)
        let rowNames: Set<String> = Set(Self.everyKindNameRows.map(\.name))
        let tableMatches: Bool = names.count == 2 && nameSet == rowNames
        #expect(tableMatches, "\(names)")
        let runs: [[UInt8]] = ApprovalGate.everyKindRuns
        let sets = Oracle.nineSets
        let nameRows: [NameRow] = Self.everyKindNameRows.flatMap { (row: NameRow) -> [NameRow] in
            Self.onOneAndTwoLines(row.command).map { (text: String) -> NameRow in (row.name, text, row.asWritten) }
        }
        for row in nameRows {
            let bytes: [UInt8] = Array(row.command.utf8)
            let input = Oracle.Input(tool: "Bash", preview: Gate.bashPreview(row.command), topic: nil)
            let heldRuns: [[UInt8]] = runs.filter { (run: [UInt8]) -> Bool in Self.holds(bytes, run) }
            #expect(heldRuns.isEmpty, "\(row.command) holds a run of the every-kind table")
            let named: [String] = names.filter { (name: String) -> Bool in Self.namesInAReading(bytes, Array(name.utf8)) }
            let itsName: [String] = [row.name]
            let namesItsNameAlone: Bool = named == itsName
            #expect(namesItsNameAlone, "\(row.command) names \(named)")
            let written: Bool = Self.holds(Self.folded(bytes), Array(row.name.utf8))
            #expect(written == row.asWritten, "\(row.command): named as written \(written)")
            let listedOnly: ApprovalClassification = Oracle.live(input)
            let oracleAnswer: ApprovalClassification = Oracle.oracleB(input)
            #expect(listedOnly == oracleAnswer, "listed only: \(row.command)")
            for (mask, entry) in sets.dropFirst().enumerated() {
                var expected: ApprovalClassification = .forward(.bash)
                if let family = Self.firstUnadmitted(mask) { expected = .suppress(.forbidden(family)) }
                let answer: ApprovalClassification = Oracle.live(input, entry.set)
                #expect(answer == expected, "\(entry.name): \(row.command)")
            }
        }
    }

    /// The runs read in every reading of the floor's name scan: the table's
    /// count pinned, its one run a `+` right before an `=`, with rows
    /// spelled apart from the table, each holding the run in a reading (as
    /// written exactly when the row says so), no run of the every-kind
    /// table and no every-kind name, on one line and on two; and rows with
    /// a `+` and no `=` right after it in any reading, forwarded under every
    /// wider set.
    @Test func theAppendRunHasRowsSpelledApart() {
        let tableRuns: [[UInt8]] = ApprovalGate.everyKindReadingRuns
        let appendRun: [UInt8] = [0x2B, 0x3D]
        let tableIsTheRun: Bool = tableRuns == [appendRun]
        #expect(tableIsTheRun, "\(tableRuns)")
        let runs: [[UInt8]] = ApprovalGate.everyKindRuns
        let names: [[UInt8]] = ApprovalGate.everyKindNames
        let sets = Oracle.nineSets
        let appendRows: [AppendRow] = Self.appendRows.flatMap { (row: AppendRow) -> [AppendRow] in
            Self.onOneAndTwoLines(row.command).map { (text: String) -> AppendRow in (text, row.asWritten) }
        }
        for row in appendRows {
            let bytes: [UInt8] = Array(row.command.utf8)
            let input = Oracle.Input(tool: "Bash", preview: Gate.bashPreview(row.command), topic: nil)
            let heldRuns: [[UInt8]] = runs.filter { (run: [UInt8]) -> Bool in Self.holds(bytes, run) }
            #expect(heldRuns.isEmpty, "\(row.command) holds a run of the every-kind table")
            let named: [[UInt8]] = names.filter { (name: [UInt8]) -> Bool in Self.namesInAReading(bytes, name) }
            #expect(named.isEmpty, "\(row.command) names an every-kind name")
            let inAReading: Bool = Self.holdsInAReading(bytes, appendRun)
            #expect(inAReading, "\(row.command) holds the run in a reading")
            let written: Bool = Self.holds(bytes, appendRun)
            #expect(written == row.asWritten, "\(row.command): held as written \(written)")
            let listedOnly: ApprovalClassification = Oracle.live(input)
            let oracleAnswer: ApprovalClassification = Oracle.oracleB(input)
            #expect(listedOnly == oracleAnswer, "listed only: \(row.command)")
            for (mask, entry) in sets.dropFirst().enumerated() {
                var expected: ApprovalClassification = .forward(.bash)
                if let family = Self.firstUnadmitted(mask) { expected = .suppress(.forbidden(family)) }
                let answer: ApprovalClassification = Oracle.live(input, entry.set)
                #expect(answer == expected, "\(entry.name): \(row.command)")
            }
        }
        let apart: [String] = Self.notAppendCommands.flatMap { (text: String) -> [String] in Self.onOneAndTwoLines(text) }
        let forward: ApprovalClassification = .forward(.bash)
        for text in apart {
            let bytes: [UInt8] = Array(text.utf8)
            let input = Oracle.Input(tool: "Bash", preview: Gate.bashPreview(text), topic: nil)
            let inAReading: Bool = Self.holdsInAReading(bytes, appendRun)
            #expect(!inAReading, "\(text) holds the run in a reading")
            let heldRuns: [[UInt8]] = runs.filter { (run: [UInt8]) -> Bool in Self.holds(bytes, run) }
            #expect(heldRuns.isEmpty, "\(text) holds a run of the every-kind table")
            let named: [[UInt8]] = names.filter { (name: [UInt8]) -> Bool in Self.namesInAReading(bytes, name) }
            #expect(named.isEmpty, "\(text) names an every-kind name")
            let listedOnly: ApprovalClassification = Oracle.live(input)
            let oracleAnswer: ApprovalClassification = Oracle.oracleB(input)
            #expect(listedOnly == oracleAnswer, "listed only: \(text)")
            for entry in sets.dropFirst() {
                let answer: ApprovalClassification = Oracle.live(input, entry.set)
                #expect(answer == forward, "\(entry.name): \(text)")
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
        /// A command holding an every-kind byte, naming an every-kind name
        /// or holding a `+` right before an `=` in a reading, kept or
        /// forwarded.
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
        let lastStart: Int = bytes.count - run.count
        return (0...lastStart).contains { (start: Int) -> Bool in bytes[start..<(start + run.count)].elementsEqual(run) }
    }

    /// `bytes` with each ASCII capital letter in lower case.
    static func folded(_ bytes: [UInt8]) -> [UInt8] {
        let capitals: ClosedRange<UInt8> = 0x41...0x5A
        return bytes.map { (byte: UInt8) -> UInt8 in
            guard capitals.contains(byte) else { return byte }
            return byte + 0x20
        }
    }

    /// Whether `name` (lower case) stands in some reading of the floor's
    /// name scan of `bytes`, folded.
    static func namesInAReading(_ bytes: [UInt8], _ name: [UInt8]) -> Bool {
        ApprovalFloor.readings(bytes).contains { (reading: [UInt8]) -> Bool in holds(folded(reading), name) }
    }

    /// Whether `run` stands in some reading of the floor's name scan of
    /// `bytes`.
    static func holdsInAReading(_ bytes: [UInt8], _ run: [UInt8]) -> Bool {
        ApprovalFloor.readings(bytes).contains { (reading: [UInt8]) -> Bool in holds(reading, run) }
    }

    /// `text` split at each line feed alone.
    static func lines(_ text: String) -> [String] {
        let lineFeed: Unicode.Scalar = "\n"
        let parts: [String.UnicodeScalarView.SubSequence] = text.unicodeScalars.split(separator: lineFeed, omittingEmptySubsequences: false)
        return parts.map { (part: String.UnicodeScalarView.SubSequence) -> String in String(String.UnicodeScalarView(part)) }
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
                guard (1...6).contains(literal.utf8.count), literal.utf8.allSatisfy({ (byte: UInt8) -> Bool in byte >= 0x30 && byte <= 0x39 }),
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
            case .bool(let flag):
                let flagText: String = flag ? "true" : "false"
                fields.append(Gate.quote(member.key) + ":" + flagText)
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
    /// an every-kind byte, or, in any reading of the floor's name scan,
    /// names `histchars` or `nullcmd` (ASCII letters in either case) or
    /// holds a `+` right before an `=`; and the matcher's for the whole
    /// command and its lines; a kind the set does not admit keeps it with
    /// the first such family. Then the copy under the floor; else the
    /// forward.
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
        // Typed lets and typed closures keep each step quick to type-check.
        guard input.tool == "Bash", let members = ApprovalPreview.parseObject(input.preview), membersAllowed(members),
              case .string(let command)? = members.first(where: { (member: PreviewMember) -> Bool in member.key == "command" })?.value else {
            return (oracle, nil, .members)
        }
        let bytes: [UInt8] = Array(command.utf8)
        let printable: Bool = bytes.allSatisfy { (byte: UInt8) -> Bool in (byte >= 0x20 && byte <= 0x7E) || byte == 0x0A }
        let notBlank: Bool = bytes.contains { (byte: UInt8) -> Bool in byte != 0x20 && byte != 0x0A }
        let readable: Bool = bytes.count <= 2_048 && printable && notBlank
        guard readable else { return (oracle, nil, .unread) }
        let keptRuns: [[UInt8]] = [[0x24, 0x27], [0x24, 0x22], [0x5C, 0x0A]]
        let dotDot: [UInt8] = [0x2E, 0x2E]
        if keptRuns.contains(where: { (run: [UInt8]) -> Bool in holds(bytes, run) }) {
            return (oracle, nil, .keptRun)
        }
        if ApprovalFloor.readings(bytes).contains(where: { (reading: [UInt8]) -> Bool in holds(reading, dotDot) }) {
            return (oracle, nil, .keptRun)
        }
        let everyKindBytes: [UInt8] = Array("$`*?[{(~!^#".utf8)
        let lessThan: UInt8 = 0x3C, hyphen: UInt8 = 0x2D
        let digits: ClosedRange<UInt8> = 0x30...0x39
        let holdsEveryKindByte: Bool = bytes.contains { (byte: UInt8) -> Bool in everyKindBytes.contains(byte) }
        let holdsLessThanRun: Bool = zip(bytes, bytes.dropFirst()).contains { (pair: (UInt8, UInt8)) -> Bool in
            pair.0 == lessThan && (digits.contains(pair.1) || pair.1 == hyphen)
        }
        let everyKindNames: [[UInt8]] = [Array("histchars".utf8), Array("nullcmd".utf8)]
        let namesEveryKindName: Bool = everyKindNames.contains { (name: [UInt8]) -> Bool in namesInAReading(bytes, name) }
        let plusThenEquals: [UInt8] = [0x2B, 0x3D]
        let holdsAppendRun: Bool = holdsInAReading(bytes, plusThenEquals)
        let holdsEveryKindRun: Bool = holdsEveryKindByte || holdsLessThanRun
        let readsEveryKind: Bool = namesEveryKindName || holdsAppendRun
        let everyKind: Bool = holdsEveryKindRun || readsEveryKind
        let lineNames: [ApprovalFloorString] = lines(command).map { (line: String) -> ApprovalFloorString in .naming(line) }
        let handIn: [ApprovalFloorString] = [.freeText(command)] + lineNames
        let named: Set<ApprovalRiskyKind> = ApprovalRiskyNames.kinds(in: handIn)
        let kinds: Set<ApprovalRiskyKind> = everyKind ? Set(ApprovalRiskyKind.allCases) : named
        let unadmitted: ForbiddenFamily? = ForbiddenFamily.allCases.first { (family: ForbiddenFamily) -> Bool in
            let kind: ApprovalRiskyKind = kindOf[family]!
            return kinds.contains(kind) && !set.riskyKinds.contains(kind)
        }
        if let family = unadmitted {
            let keptPath: Path = everyKind ? .everyKindKept : .namedKept
            return (.suppress(.forbidden(family)), nil, keptPath)
        }
        guard let copy = copyWithoutDescription(input.preview) else { return (oracle, nil, .members) }
        if let code = Oracle.floorCode(Oracle.floorOnCopy(tool: input.tool, copy: copy, topic: topic)) {
            return (.suppress(code), nil, .copyKept)
        }
        let namedPath: Path = named.isEmpty ? .forward : .namedForward
        let forwardPath: Path = everyKind ? .everyKindForward : namedPath
        return (.forward(.bash), copy, forwardPath)
    }
}
