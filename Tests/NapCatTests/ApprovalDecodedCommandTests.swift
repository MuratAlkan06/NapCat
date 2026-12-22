// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCatWire

/// The iPhone's reader of a forwarded command (`ApprovalDecodedCommand`,
/// #334): what it takes, with the value it gives; what it refuses; that
/// every copy the gate forwards, under each set the tests build, decodes to
/// the command it was read from; and the locks that keep it the one reader,
/// over the gate's own strict reader, named by no Mac target.
/// Fixtures are synthetic: made-up commands and labels, no real home folder.
struct ApprovalDecodedCommandTests {
    typealias Gate = ApprovalClassificationTests
    typealias Oracle = ApprovalGateOracleTests

    // MARK: - Fixtures

    /// A JSON string as the gate's writer writes one in a copy.
    static func written(_ text: String) -> String { ApprovalChannel.quoted(text) }

    /// A copy from (key, raw JSON value) pairs, in order, keys as the gate's
    /// writer writes them.
    static func copy(_ members: [(String, String)]) -> String {
        "{" + members.map { written($0.0) + ":" + $0.1 }.joined(separator: ",") + "}"
    }

    /// A copy holding `command` alone.
    static func bash(_ command: String) -> String { copy([("command", written(command))]) }

    /// `text` as JSON escapes, one per UTF-16 code unit (two for a scalar
    /// past U+FFFF): a backslash, `u` and four hex digits each. Built from
    /// the code units, so this file itself is ASCII.
    static func escaped(_ text: String) -> String {
        text.utf16.map { (unit: UInt16) -> String in
            let hex = String(unit, radix: 16)
            return String(UnicodeScalar(UInt8(0x5C))) + "u" + String(repeating: "0", count: 4 - hex.count) + hex
        }.joined()
    }

    static func decode(_ preview: String, tool: String = "Bash", label: String = "") -> ApprovalDecodedCommand? {
        ApprovalDecodedCommand.decode(toolName: tool, inputPreview: preview, projectLabel: label)
    }

    /// One copy the reader takes, and what it gives.
    struct Accepted: Sendable, CustomTestStringConvertible {
        let note: String
        let preview: String
        var label: String = ""
        let command: String
        var timeout: Int?
        var background: Bool = false
        var testDescription: String { note }
    }

    static let letters2048 = String(repeating: "abcdefgh", count: 256)

    static var accepted: [Accepted] {
        var rows: [Accepted] = [
            Accepted(note: "a listed command, the empty label", preview: #"{"command":"git status"}"#, command: "git status"),
        ]
        rows += ApprovalGate.bashCommands.map { Accepted(note: "listed: \($0)", preview: bash($0), command: $0) }
        for timeout in [1, 120_000, 600_000] {
            rows.append(Accepted(note: "a timeout of \(timeout)", preview: copy([("command", written("make test")), ("timeout", "\(timeout)")]),
                                 command: "make test", timeout: timeout))
        }
        rows.append(Accepted(note: "run in the background", preview: copy([("command", written("npm test")), ("run_in_background", "true")]),
                             command: "npm test", background: true))
        let held: [(String, String)] = [
            ("a double quote", "echo \"hi\""),
            ("a backslash", "printf a\\nb"),
            ("two spaces in a row", "git  status"),
            ("a line feed", "make\nmake test"),
            ("a trailing space", "swift build "),
            ("all of them", "echo \"a\\b\"  x\ny "),
        ]
        rows += held.map { Accepted(note: "a command holding \($0.0)", preview: bash($0.1), command: $0.1) }
        rows.append(Accepted(note: "a 2,048-byte command", preview: bash(letters2048), command: letters2048))
        rows.append(Accepted(note: "the label demo", preview: bash("git diff"), label: "demo", command: "git diff"))
        rows.append(Accepted(note: "the label my app (2)", preview: bash("git diff"), label: "my app (2)", command: "git diff"))
        // Other spellings of the same value.
        rows.append(Accepted(note: "another order, both flags false",
                             preview: #"{"dangerouslyDisableSandbox":false,"run_in_background":false,"command":"git status"}"#,
                             command: "git status"))
        rows.append(Accepted(note: "spaces between the tokens", preview: #"{ "command" : "git status" , "timeout" : 5000 }"#,
                             command: "git status", timeout: 5_000))
        rows.append(Accepted(note: "a letter of the command escaped", preview: "{\"command\":\"" + escaped("g") + "it status\"}",
                             command: "git status"))
        rows.append(Accepted(note: "a letter of a key escaped", preview: "{\"" + escaped("c") + "ommand\":\"git status\"}",
                             command: "git status"))
        return rows
    }

    // MARK: - Accepted

    @Test(arguments: Self.accepted)
    func aCopyOfABashCommandDecodes(_ row: Accepted) throws {
        let decoded = try #require(Self.decode(row.preview, label: row.label), "\(row.note)")
        #expect(Array(decoded.command.utf8) == Array(row.command.utf8), "the command's bytes")
        #expect(decoded.timeoutMilliseconds == row.timeout)
        #expect(decoded.runsInBackground == row.background)
    }

    @Test func theAcceptedRowsCoverTheListAndTheEdges() {
        let rows: [Accepted] = Self.accepted
        #expect(ApprovalGate.bashCommands.count == 6, "the six listed commands")
        #expect(Self.letters2048.utf8.count == ApprovalGate.maxCommandBytes, "vacuity: the longest command")
        #expect(rows.contains { $0.command.contains("\"") } && rows.contains { $0.command.contains("\\") }
                && rows.contains { $0.command.contains("\n") })
    }

    /// Spelled another way, the same value: member order, an explicit
    /// `false`, spaces between the tokens and an escaped letter never
    /// change what is drawn.
    @Test func otherSpellingsGiveThePlainSpellingsValue() throws {
        let plain = try #require(Self.decode(#"{"command":"git status"}"#))
        for preview in [#"{"dangerouslyDisableSandbox":false,"run_in_background":false,"command":"git status"}"#,
                        #"{ "command" : "git status" }"#, "{\"command\":\"" + Self.escaped("g") + "it status\"}",
                        "{\"" + Self.escaped("c") + "ommand\":\"git status\"}",
                        #"{"command":"git status","run_in_background":false}"#] {
            #expect(Self.decode(preview) == plain, "\(preview)")
        }
    }

    // MARK: - Refused

    /// One copy the reader refuses.
    struct Refused: Sendable, CustomTestStringConvertible {
        let note: String
        var tool: String = "Bash"
        let preview: String
        var label: String = ""
        var testDescription: String { note }
    }

    static let readCopy = #"{"file_path":"/Users/someone/project/a.txt"}"#
    static let writeCopy = #"{"file_path":"/Users/someone/project/a.txt","content":"hello"}"#
    static let editCopy = #"{"file_path":"/Users/someone/project/a.txt","old_string":"a","new_string":"b"}"#
    static let notebookCopy = #"{"notebook_path":"/Users/someone/project/a.ipynb","new_source":"x"}"#
    static let good = #"{"command":"git status"}"#

    static var refusedTools: [Refused] {
        var rows: [Refused] = ["bash", "Bash ", "BASH", "", "mcp__x"].map { Refused(note: "the tool '\($0)'", tool: $0, preview: good) }
        for (tool, own) in [("Read", readCopy), ("Write", writeCopy), ("Edit", editCopy), ("NotebookEdit", notebookCopy)] {
            rows.append(Refused(note: "\(tool), its own copy", tool: tool, preview: own))
            rows.append(Refused(note: "\(tool), a Bash copy", tool: tool, preview: good))
        }
        return rows
    }

    static let refusedShapes: [Refused] = [
        Refused(note: "plain text", preview: "git status"),
        Refused(note: "an array", preview: #"["git status"]"#),
        Refused(note: "an empty object", preview: "{}"),
        Refused(note: "no command", preview: #"{"timeout":5000}"#),
        Refused(note: "a number", preview: #"{"command":1}"#),
        Refused(note: "a bool", preview: #"{"command":true}"#),
        Refused(note: "null", preview: #"{"command":null}"#),
        Refused(note: "an array value", preview: #"{"command":["git","status"]}"#),
        Refused(note: "an object value", preview: #"{"command":{"a":"b"}}"#),
        Refused(note: "a duplicate key", preview: #"{"command":"git status","command":"git diff"}"#),
        Refused(note: "trailing text", preview: #"{"command":"git status"} x"#),
        Refused(note: "a byte order mark", preview: "\u{FEFF}" + #"{"command":"git status"}"#),
    ]

    static let refusedMembers: [Refused] = [
        Refused(note: "a description", preview: #"{"command":"git status","description":"Show the tree"}"#),
        Refused(note: "an unknown key", preview: #"{"command":"git status","shell":"zsh"}"#),
        Refused(note: "Command", preview: #"{"Command":"git status"}"#),
        Refused(note: "a timeout of 0", preview: #"{"command":"git status","timeout":0}"#),
        Refused(note: "a timeout of 600001", preview: #"{"command":"git status","timeout":600001}"#),
        Refused(note: "a timeout as an exponent", preview: #"{"command":"git status","timeout":1e5}"#),
        Refused(note: "a timeout as a fraction", preview: #"{"command":"git status","timeout":5000.0}"#),
        Refused(note: "a negative timeout", preview: #"{"command":"git status","timeout":-1}"#),
        Refused(note: "a timeout as a string", preview: #"{"command":"git status","timeout":"5000"}"#),
        Refused(note: "run_in_background as a string", preview: #"{"command":"git status","run_in_background":"true"}"#),
        Refused(note: "run_in_background as a number", preview: #"{"command":"git status","run_in_background":1}"#),
        Refused(note: "run_in_background as null", preview: #"{"command":"git status","run_in_background":null}"#),
        Refused(note: "the sandbox off", preview: #"{"command":"git status","dangerouslyDisableSandbox":true}"#),
    ]

    /// A character the command may not hold: as written raw (where JSON
    /// allows it) and as an escape.
    static let refusedCharacters: [(name: String, raw: String?, escapes: [String])] = [
        ("a tab", nil, [#"\t"#, #"\u0009"#]),
        ("a carriage return", nil, [#"\r"#, #"\u000d"#]),
        ("CR LF", nil, [#"\r\n"#, #"\u000d\u000a"#]),
        ("ESC", nil, [#"\u001b"#]),
        ("DEL", "\u{7F}", [#"\u007f"#]),
        ("a no-break space", "\u{A0}", [escaped("\u{A0}")]),
        ("a zero-width space", "\u{200B}", [escaped("\u{200B}")]),
        ("a right-to-left override", "\u{202E}", [escaped("\u{202E}")]),
        ("a line separator", "\u{2028}", [escaped("\u{2028}")]),
        ("a fullwidth letter", "\u{FF41}", [escaped("\u{FF41}")]),
        ("a combining mark", "e\u{301}", ["e" + escaped("\u{301}")]),
        ("e acute, composed", "\u{E9}", [escaped("\u{E9}")]),
        ("e acute, decomposed", "e\u{301}", [escaped("e\u{301}")]),
        ("an emoji", "\u{1F600}", [escaped("\u{1F600}")]),
        ("a unit separator", nil, [escaped("\u{1F}")]),
        ("a backspace", nil, [escaped("\u{8}")]),
        ("a form feed", nil, [escaped("\u{C}")]),
    ]

    static var refusedCommands: [Refused] {
        var rows: [Refused] = []
        for character in refusedCharacters {
            if let raw = character.raw {
                rows.append(Refused(note: "\(character.name), raw", preview: #"{"command":"echo a"# + raw + #"b"}"#))
            }
            rows += character.escapes.map { Refused(note: "\(character.name) as \($0)", preview: #"{"command":"echo a"# + $0 + #"b"}"#) }
        }
        rows += [
            Refused(note: "empty", preview: #"{"command":""}"#),
            Refused(note: "only spaces", preview: #"{"command":"   "}"#),
            Refused(note: "only line feeds", preview: #"{"command":"\n\n"}"#),
            Refused(note: "spaces and line feeds", preview: #"{"command":" \n "}"#),
            Refused(note: "2,049 bytes", preview: bash(letters2048 + "a")),
        ]
        return rows
    }

    /// `{` and `}` around `"command":"git status"`, padded inside with
    /// spaces to `scalars` code points in all.
    static func padded(to scalars: Int) -> String {
        let body = #""command":"git status""#
        return "{" + String(repeating: " ", count: scalars - body.unicodeScalars.count - 2) + body + "}"
    }

    static let refusedSizes: [Refused] = [
        Refused(note: "padded past 3,000 scalars", preview: padded(to: ApprovalGate.maxPreviewScalars + 1)),
        Refused(note: "over 32,768 bytes", preview: padded(to: ApprovalGate.maxPreviewBytes + 1)),
    ]

    static let refusedLabels: [Refused] = [
        " demo", "my  app", "de\nmo", "\u{E9}", String(repeating: "a", count: 65), "a/b", "de\"mo", "..",
    ].map { Refused(note: "the label '\($0)'", preview: good, label: $0) }

    static var refused: [Refused] { refusedTools + refusedShapes + refusedMembers + refusedCommands + refusedSizes + refusedLabels }

    @Test(arguments: Self.refused)
    func aCopyThatDoesNotReadAsABashCommandIsRefused(_ row: Refused) {
        #expect(Self.decode(row.preview, tool: row.tool, label: row.label) == nil, "\(row.note)")
    }

    /// Each refusal is the one change from a copy the reader takes.
    @Test func theRefusalsAreNotVacuous() throws {
        #expect(Self.decode(Self.good) != nil, "the good copy")
        #expect(Self.decode(#"{"command":"echo ab"}"#) != nil, "the command template")
        #expect(Self.decode(Self.padded(to: ApprovalGate.maxPreviewScalars)) != nil, "a copy of the longest size")
        #expect(Self.decode(Self.good, label: String(repeating: "a", count: 64)) != nil, "the longest label")
        #expect(Self.decode(#"{"command":"git status","dangerouslyDisableSandbox":false}"#) != nil, "the sandbox on")
        #expect(Self.decode(#"{"command":"git status","run_in_background":false}"#) != nil, "run_in_background as a bool")
        let characters: Int = Self.refusedCharacters.count
        let commands: Int = Self.refusedCommands.count
        #expect(characters == 17 && commands == 35, "vacuity: every character, raw where JSON allows it and escaped")
        for character in Self.refusedCharacters {
            for escape in character.escapes {
                #expect(escape.utf8.allSatisfy { $0 >= 0x20 && $0 <= 0x7E } && escape.utf8.contains(0x5C),
                        "vacuity: \(character.name) is written as an escape")
            }
        }
        #expect(Array(Self.escaped("g").utf8) == [0x5C, 0x75, 0x30, 0x30, 0x36, 0x37], "vacuity: an escape is six ASCII bytes")
        #expect(Self.escaped("\u{1F600}").utf8.count == 12, "vacuity: a scalar past U+FFFF is two escapes")
        let spelled: [Accepted] = Self.accepted.filter { $0.note.hasSuffix("escaped") }
        #expect(spelled.count == 2 && spelled.allSatisfy { $0.preview.utf8.contains(0x5C) }, "vacuity: the escaped spellings hold an escape")
        let large: String = try #require(Self.refusedSizes.last?.preview)
        #expect(large.utf8.count > ApprovalGate.maxPreviewBytes)
    }

    // MARK: - Properties

    /// The relayed preview's command, timeout and background reading.
    static func relayed(_ preview: String) -> (command: String?, timeout: Int?, background: Bool) {
        let members: [PreviewMember] = ApprovalPreview.parseObject(preview) ?? []
        func value(_ name: String) -> PreviewValue? { members.first { $0.key.utf8.elementsEqual(name.utf8) }?.value }
        var command: String?
        if case .string(let text)? = value("command") { command = text }
        var timeout: Int?
        if case .number(let literal)? = value("timeout") { timeout = Int(literal) }
        var background = false
        if case .bool(let flag)? = value("run_in_background") { background = flag }
        return (command, timeout, background)
    }

    /// One set's forwards over `inputs`: how many, and every forward whose
    /// copy does not decode to what was relayed.
    static func coupling(_ name: String, _ set: ApprovalForwardingSet, _ inputs: [Oracle.Input]) -> (forwards: Int, failures: [String]) {
        var forwards = 0
        var failures: [String] = []
        for (index, input) in inputs.enumerated() where Oracle.live(input, set) == .forward(.bash) {
            forwards += 1
            let label: String = "\(name): input \(index) (\(input.note))"
            guard let copy = ApprovalGate.forwardedPreview(toolName: input.tool, inputPreview: input.preview),
                  let decoded = Self.decode(copy) else {
                failures.append("\(label): the copy does not decode")
                continue
            }
            let sent = relayed(input.preview)
            if sent.command.map({ Array($0.utf8) }) != Array(decoded.command.utf8) { failures.append("\(label): another command") }
            if sent.timeout != decoded.timeoutMilliseconds { failures.append("\(label): another timeout") }
            if sent.background != decoded.runsInBackground { failures.append("\(label): another background reading") }
        }
        return (forwards, failures)
    }

    /// Every copy the gate forwards, under each of the nine sets, over the
    /// catalogue, the floor's spellings, the captures and the seeded corpus,
    /// decodes to the command it was read from, with its timeout and its
    /// background reading. Some forward under the listed commands alone and
    /// under the widest set.
    @Test func everyForwardedCopyDecodesToTheCommandItWasReadFrom() async {
        let sets = Oracle.nineSets
        #expect(sets.count == 9 && sets.first?.set == .listedOnly, "vacuity: the nine sets")
        let inputs: [Oracle.Input] = Oracle.nineSetInputs
        let runs: [Int: (forwards: Int, failures: [String])] = await withTaskGroup(of: (Int, Int, [String]).self) { group in
            for (index, entry) in sets.enumerated() {
                group.addTask {
                    let run = Self.coupling(entry.name, entry.set, inputs)
                    return (index, run.forwards, run.failures)
                }
            }
            var all: [Int: (forwards: Int, failures: [String])] = [:]
            for await (index, forwards, failures) in group { all[index] = (forwards, failures) }
            return all
        }
        for index in sets.indices {
            for failure in runs[index]?.failures.prefix(20) ?? [] { Issue.record(Comment(rawValue: failure)) }
        }
        #expect((runs[0]?.forwards ?? 0) > 0, "vacuity: some forward under the listed commands alone")
        #expect((runs[sets.count - 1]?.forwards ?? 0) > 0, "vacuity: some forward under the widest set")
    }

    /// The comparison can fail: a forward whose copy holds another command,
    /// or none, is named.
    @Test func theCouplingCatchesAnotherCommand() {
        let relayedPreview = #"{"command":"git status","timeout":5000}"#
        let sent = Self.relayed(relayedPreview)
        #expect(sent.command == "git status" && sent.timeout == 5_000 && !sent.background)
        let other = Self.decode(#"{"command":"git diff","timeout":5000}"#)
        #expect(other.map { Array($0.command.utf8) } != sent.command.map { Array($0.utf8) })
        #expect(Self.relayed(#"{"command":"npm test","run_in_background":true}"#).background)
    }

    /// For every accepted copy, the gate's own writing of it decodes alike.
    @Test(arguments: Self.accepted)
    func theGatesWritingOfAnAcceptedCopyDecodesAlike(_ row: Accepted) throws {
        let copy: String = try #require(ApprovalGate.forwardedPreview(toolName: "Bash", inputPreview: row.preview), "\(row.note)")
        let decoded: ApprovalDecodedCommand? = Self.decode(row.preview, label: row.label)
        #expect(decoded != nil)
        #expect(Self.decode(copy, label: row.label) == decoded, "\(row.note)")
    }

    /// The members the reader knows are exactly the Bash row's arguments
    /// that leave the Mac; the one the row withholds refuses a copy.
    @Test func theReaderKnowsExactlyTheMembersTheBashRowSends() throws {
        let row = try #require(ApprovalGate.toolTable.first { $0.tool == .bash })
        let sent: [String] = (row.required + row.optional).filter { argument in
            if case .withheld = argument.kind { return false }
            return true
        }.map(\.name)
        #expect(ApprovalDecodedCommand.memberNames == sent)
        let withheld: [String] = (row.required + row.optional).map(\.name).filter { !sent.contains($0) }
        #expect(withheld == ["description"], "vacuity: the withheld member")
        let values: [String: String] = ["timeout": "5000", "run_in_background": "true", "dangerouslyDisableSandbox": "false"]
        for name in sent where name != "command" {
            let value: String = try #require(values[name], "\(name)")
            #expect(Self.decode(Self.copy([("command", Self.written("git status")), (name, value)])) != nil, "\(name)")
        }
        for name in withheld {
            #expect(Self.decode(Self.copy([("command", Self.written("git status")), (name, Self.written("x"))])) == nil, "\(name)")
        }
    }

    /// The label the Mac writes for a project folder is one the reader
    /// admits.
    @Test func theLabelOfAProjectFolderIsAdmitted() {
        let roots = ["/Users/someone/project", "/Users/someone/my app (2)", "/Users/someone/  spaced   name  ", "/Users/someone/demo/",
                     "/Users/someone/caf\u{E9}", "/"]
        var named = 0
        for root in roots {
            let label = ApprovalProjectLabel.label(forProjectRoot: root)
            if !label.isEmpty { named += 1 }
            #expect(Self.decode(Self.good, label: label) != nil, "\(root) gives '\(label)'")
        }
        #expect(named == 4, "vacuity: four roots give a label")
    }

    // MARK: - Locks

    static let decoderPath = "Sources/NapCatWire/ApprovalDecodedCommand.swift"
    /// AMENDED (the reply link's helper, deliberate): its two folders join
    /// the list, so neither names the reader.
    static let macTargets = ["Sources/NapCat", "Sources/NapCatSeam", "Sources/NapCatChannel", "Sources/NapCatLink", "Sources/NapCatLinkTool"]

    /// The Mac targets but the wire's, by path, comment-stripped.
    static func macSources() throws -> [(name: String, text: String)] {
        try LidGuardStructureTests.rawScanSources(macTargets).map { ($0.name, LidGuardStructureTests.codeOnly($0.text)) }
    }

    /// No Mac app target names the reader: it is the phone's, linked in
    /// with the wire.
    static func macUseFailures(_ sources: [(name: String, text: String)]) -> [String] {
        PairingStructureTests.appSiteFailures(#"\bApprovalDecodedCommand\b"#, in: sources, allowed: [:],
                                              rule: "no Mac target names the phone's reader of a forwarded command")
    }

    @Test func noMacTargetNamesTheReader() throws {
        let sources = try Self.macSources()
        #expect(Self.macUseFailures(sources).isEmpty, "\(Self.macUseFailures(sources))")
        for target in Self.macTargets {
            #expect(sources.contains { $0.name.hasPrefix(target + "/") }, "vacuity: \(target) is read")
        }
        let relay = ApprovalChannelStructureTests.relayPath
        let canaries: [(String, String, String)] = [
            ("a use in the relay", relay, "\nlet zz = ApprovalDecodedCommand.decode(toolName: t, inputPreview: p, projectLabel: l)"),
            ("a use in the seam, behind backticks", "Sources/NapCatSeam/SeamSocket.swift", "\nlet zz: `ApprovalDecodedCommand`? = nil"),
            ("a use in the app", "Sources/NapCat/ApprovalIntake.swift", "\nfunc zz(_ d: NapCatWire.ApprovalDecodedCommand) {}"),
            ("a use in the reply link's relay", "Sources/NapCatLink/LinkRelay.swift", "\nlet zz: ApprovalDecodedCommand? = nil"),
            ("a use in the link helper's main", "Sources/NapCatLinkTool/main.swift", "\nlet zz: ApprovalDecodedCommand? = nil"),
        ]
        for (name, path, plant) in canaries {
            let mutant: [(name: String, text: String)] = sources.map { $0.name == path ? ($0.name, $0.text + plant) : $0 }
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.macUseFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
    }

    /// The reader reads the copy once, with the gate's strict reader, and
    /// checks the label with the label rule once; its file never names the
    /// gate's writer, comments included.
    static func readerFailures(code: String, raw: String) -> [String] {
        var failures: [String] = []
        for call in ["ApprovalPreview.parseObject(", "ApprovalProjectLabel.admitsOnTheWire("]
        where ApprovalChannelStructureTests.count(call, in: code) != 1 {
            failures.append("the reader must call '\(call)' exactly once")
        }
        if raw.contains("forwardedPreview") { failures.append("the reader names the gate's writer") }
        return failures
    }

    @Test func theReaderReadsTheCopyOnceWithTheGatesReader() throws {
        let raw = try String(contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent(Self.decoderPath), encoding: .utf8)
        let code = LidGuardStructureTests.codeOnly(raw)
        #expect(Self.readerFailures(code: code, raw: raw).isEmpty, "\(Self.readerFailures(code: code, raw: raw))")
        let labelCall = "guard ApprovalProjectLabel.admitsOnTheWire(projectLabel) else { return nil }"
        #expect(ApprovalChannelStructureTests.count(labelCall, in: code) == 1, "vacuity: the label call as written")
        let canaries: [(String, String, String)] = [
            ("a second parse", code + "\nlet again = ApprovalPreview.parseObject(inputPreview)", raw),
            ("the label call removed", code.replacingOccurrences(of: labelCall, with: ""), raw),
            ("the writer named in a comment", code, raw + "\n// not ApprovalGate.forwardedPreview\n"),
        ]
        for (name, mutantCode, mutantRaw) in canaries {
            #expect(mutantCode != code || mutantRaw != raw, "canary '\(name)' did not apply")
            #expect(!Self.readerFailures(code: mutantCode, raw: mutantRaw).isEmpty, "canary '\(name)' must fail the lock")
        }
    }

    /// This file is ASCII: a character the reader refuses is written here
    /// as a Swift scalar escape, or built by `escaped`.
    @Test func thisFileIsASCII() throws {
        let path = "Tests/NapCatTests/ApprovalDecodedCommandTests.swift"
        let raw = try String(contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent(path), encoding: .utf8)
        #expect(raw.utf8.allSatisfy { $0 < 0x80 })
        #expect(raw.utf8.count > 10_000, "vacuity: the file is read")
    }
}
