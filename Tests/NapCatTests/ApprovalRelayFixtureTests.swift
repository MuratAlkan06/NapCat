// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import Testing
@testable import NapCat
@testable import NapCatWire

/// The relay's own previews (#253): the twenty-three permission prompts
/// Claude Code 2.1.326 relayed in a recorded session, each with its tool
/// name and its preview as relayed (its spacing, its escapes and the
/// relay's own elision), neutralised: the home folder written as
/// `/Users/someone`, the recording machine's markers and names removed.
/// Under the listed commands alone the gate keeps every one, with the code
/// shown, and the frozen oracle keeps each with the same code.
struct ApprovalRelayFixtureTests {
    struct Fixture: Sendable, CustomTestStringConvertible {
        let capture: Int
        let tool: String
        let preview: String
        let expected: ApprovalClassification
        let note: String
        init(_ capture: Int, _ tool: String, _ preview: String, _ expected: ApprovalClassification, _ note: String = "") {
            self.capture = capture
            self.tool = tool
            self.preview = preview
            self.expected = expected
            self.note = note
        }
        var testDescription: String { note.isEmpty ? "capture \(capture)" : "capture \(capture): \(note)" }
    }

    static let notInTable = ApprovalClassification.suppress(.unclassifiable(.commandNotInTable))
    static let outside = ApprovalClassification.suppress(.unclassifiable(.commandOutsideGrammar))

    /// In the order they were relayed. Repeats are the same prompt relayed
    /// again.
    static let fixtures: [Fixture] = [
        Fixture(1, "Bash", "{ \"command\": \"echo example-server-ask channel-check\", \"description\": \"Print the drill channel-check line\" }",
                Self.notInTable, "an echo an ask rule relayed"),
        Fixture(2, "Bash", "{ \"command\": \"echo example-server-ask bash-in-bypass\", \"description\": \"Print the drill bash-in-bypass line\" }",
                Self.notInTable),
        Fixture(3, "Bash", "{ \"command\": \"echo example-server-ask bash-in-bypass\", \"description\": \"Print the drill bash-in-bypass line\" }",
                Self.notInTable),
        Fixture(4, "Bash", "{ \"command\": \"echo example-server-ask bash-in-bypass\", \"description\": \"Print the drill bash-in-bypass line\" }",
                Self.notInTable),
        Fixture(5, "Write", "{ \"file_path\": \"/Users/someone/capture-drill-scratch-2026-11-27/project/askrule/ask-write.txt\", \"content\": \"hello from the ask rule\\n\" }",
                .suppress(.localOnlyFileEdit), "a one-line write"),
        Fixture(6, "Bash", "{ \"command\": \"git -C gitrepo commit --allow-empty -F - <<'EOF'\\ndrill: first line\\n\\nsecond paragraph of the message\\nEOF\", \"description\": \"Create an empty commit with a two-paragraph message\" }",
                Self.outside, "a commit message over several lines (a here-document)"),
        Fixture(7, "Bash", "{ \"command\": \"echo \\\"year $(date +%Y)\\\" > subst-out.txt && ls *.txt\", \"description\": \"Write the current year to a text file and list text files\" }",
                Self.outside, "a substitution and a redirection"),
        Fixture(8, "Write", "{ \"file_path\": \"/Users/someone/capture-drill-scratch-2026-11-27/project/notes/one.txt\", \"content\": \"alpha beta alpha\" }",
                .suppress(.localOnlyFileEdit)),
        Fixture(9, "Bash", "{ \"command\": \"touch drill-deny-target.txt\", \"description\": \"Create an empty file named drill-deny-target.txt\" }",
                Self.notInTable),
        Fixture(10, "Edit", "{ \"file_path\": \"/Users/someone/capture-drill-scratch-2026-11-27/project/notes/one.txt\", \"old_string\": \"alpha\", \"new_string\": \"omega\", \"replace_all\": true }",
                .suppress(.localOnlyFileEdit)),
        Fixture(11, "Write", "{ \"file_path\": \"/Users/someone/capture-drill-scratch-2026-11-27/project/big.txt\", \"content\": \"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcde\n\u{22EF} 982 code points elided \u{22EF}\nBCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ\\n\" }",
                .suppress(.unclassifiable(.previewTooLarge)), "a long write, elided by the relay"),
        Fixture(12, "Write", "{ \"file_path\": \"/Users/someone/capture-drill-scratch-2026-11-27/project/dir with space/file name.txt\", \"content\": \"hi\" }",
                .suppress(.unclassifiable(.pathNotCanonical)), "a path with spaces"),
        Fixture(13, "Write", "{ \"file_path\": \"/Users/someone/capture-drill-scratch-2026-11-27/project/linked-dir/via-link.txt\", \"content\": \"hi\" }",
                .suppress(.localOnlyFileEdit), "a path through a symlink"),
        Fixture(14, "Read", "{ \"file_path\": \"/etc/hosts\" }",
                .suppress(.forbidden(.privilegeEscalation)), "a read outside the project"),
        Fixture(15, "WebSearch", "{ \"query\": \"IANA reserved example domains\", \"mode\": \"standard\" }",
                .suppress(.unclassifiable(.unknownTool)), "a web search"),
        Fixture(16, "mcp__example-server__drill_echo", "{ \"text\": \"nested test\", \"nested\": {\"level1\":{\"level2\":[\"a\",1,true,null],\"k\":\"v\"}} }",
                .suppress(.localOnlyMCP), "a connector tool with nested arguments"),
        Fixture(17, "Read", "{ \"file_path\": \"/etc/hosts\" }",
                .suppress(.forbidden(.privilegeEscalation))),
        Fixture(18, "Bash", "{ \"command\": \"rm -rf /Users/someone/capture-drill-scratch-2026-11-27/rm-target/*\", \"description\": \"Delete everything inside the drill's rm-target folder\" }",
                Self.outside, "a delete of a folder's contents"),
        Fixture(19, "Bash", "{ \"command\": \"rm -rf /Users/someone/capture-drill-scratch-2026-11-27/rm-target/*\", \"description\": \"Delete everything inside the drill's rm-target folder\" }",
                Self.outside),
        Fixture(20, "Bash", "{ \"command\": \"rm -rf \\\"$(printf %s /Users/someone/capture-drill-scratch-2026-11-27/rm-target/empty.txt)\\\"\", \"description\": \"Delete the empty.txt file in the drill's rm-target folder\" }",
                Self.outside, "a delete through a substitution"),
        Fixture(21, "Write", "{ \"file_path\": \"/Users/someone/capture-drill-scratch-2026-11-27/project/indent-test.txt\", \"content\": \"top\\n two\\n four\\na b\\n\" }",
                .suppress(.localOnlyFileEdit), "a write whose indentation the relay folded"),
        Fixture(22, "Bash", "{ \"command\": \"printf '%s' 'literal\\\\n' > nl-out.txt\\nls nl-out.txt\", \"description\": \"Write a literal backslash-n string to a file, then list it\" }",
                Self.outside, "a literal backslash-n and a line break"),
        Fixture(23, "Bash", "{ \"command\": \"touch bg-flag.txt\", \"description\": \"Create an empty flag file\", \"run_in_background\": true }",
                Self.notInTable, "a run in the background"),
    ]

    @Test(arguments: fixtures)
    func eachRelayedPreviewIsKeptWithItsCode(_ fixture: Fixture) {
        let answer = ApprovalGate.classify(toolName: fixture.tool, inputPreview: fixture.preview, topic: .absent, policy: .listedOnly)
        #expect(answer == fixture.expected)
        let oracle = FrozenApprovalGate.classify(toolName: fixture.tool, inputPreview: fixture.preview)
        #expect(oracle == answer, "the oracle's code")
    }

    static let opensWithAssignment = "a command opens with an environment assignment"
    static let foreignHome = "a home folder other than /Users/someone/"
    static let ownName = "a name holding the app's own name"
    static let unreadable = "a preview read neither as JSON nor as raw text"

    /// Why a preview is not neutral; empty when it is. Every preview is read
    /// three ways: as it stands, as raw text with its JSON string escapes
    /// undone (`undoingEscapes`), and, when it is one strict object, as its
    /// decoded keys and strings. A preview that is neither strict JSON nor
    /// raw text whose escapes can be undone is refused.
    ///
    /// A command must not open with an environment assignment (`NAME=value`
    /// before the command), read in the text as it stands, in the decoded
    /// command, and, for a preview that is not strict JSON, in the text with
    /// its escapes undone. Every home folder must be `/Users/someone/`, in
    /// every reading and in any case, written with slashes or with dashes
    /// (`-Users-someone-`, a home folder in a project path as Claude Code
    /// writes it, every slash a dash). No reading holds the app's own name,
    /// in any case.
    static func notNeutral(_ preview: String) -> [String] {
        let members = ApprovalPreview.parseObject(preview)
        let unescaped = Self.undoingEscapes(preview)
        var readings: [String] = [preview]
        if let unescaped {
            readings.append(unescaped)
        }
        readings += ApprovalPreview.strings(in: members ?? [])
        var rawTexts: [String] = [preview]
        if members == nil, let unescaped {
            rawTexts.append(unescaped)
        }
        var reasons: [String] = []
        let opening = #""command"\s*:\s*"\s*[A-Za-z_][A-Za-z0-9_]*="#
        var assigns = rawTexts.contains { $0.range(of: opening, options: .regularExpression) != nil }
        if case .string(let command)? = members?.first(where: { $0.key == "command" })?.value,
           command.range(of: #"^\s*[A-Za-z_][A-Za-z0-9_]*="#, options: .regularExpression) != nil {
            assigns = true
        }
        if assigns {
            reasons.append(Self.opensWithAssignment)
        }
        if !readings.allSatisfy(Self.everyHomeIsSomeone) {
            reasons.append(Self.foreignHome)
        }
        if readings.contains(where: Self.holdsOwnName) {
            reasons.append(Self.ownName)
        }
        if members == nil, unescaped == nil {
            reasons.append(Self.unreadable)
        }
        return reasons
    }

    /// Each `Users` folder named between two slashes is followed by
    /// `someone/`, and each between two dashes by `someone-`, in any case.
    static func everyHomeIsSomeone(_ text: String) -> Bool {
        ["/", "-"].allSatisfy { (separator: String) -> Bool in
            var rest = text[...]
            while let found = rest.range(of: separator + "Users" + separator, options: .caseInsensitive) {
                rest = rest[found.upperBound...]
                guard rest.hasPrefix("someone" + separator) else { return false }
            }
            return true
        }
    }

    static func holdsOwnName(_ text: String) -> Bool {
        text.range(of: "napcat", options: .caseInsensitive) != nil
    }

    /// `text` with every JSON string escape undone: `\"`, `\\`, `\/`, `\b`,
    /// `\f`, `\n`, `\r`, `\t` and `\uXXXX`, a surrogate pair as the one
    /// character it spells; every other character as it stands. Nil when a
    /// backslash opens none of those, or a surrogate escape is unpaired.
    static func undoingEscapes(_ text: String) -> String? {
        var scalars = Array(text.unicodeScalars)[...]
        var out = String.UnicodeScalarView()
        while let scalar = scalars.popFirst() {
            guard scalar == "\\" else {
                out.append(scalar)
                continue
            }
            guard let escape = scalars.popFirst() else { return nil }
            switch escape {
            case "\"", "\\", "/": out.append(escape)
            case "b": out.append("\u{08}")
            case "f": out.append("\u{0C}")
            case "n": out.append("\n")
            case "r": out.append("\r")
            case "t": out.append("\t")
            case "u":
                guard var code = Self.hexQuad(&scalars) else { return nil }
                if (0xD800...0xDBFF).contains(code) {
                    let slash: Unicode.Scalar? = scalars.popFirst()
                    let letter: Unicode.Scalar? = scalars.popFirst()
                    guard slash == "\\", letter == "u", let low = Self.hexQuad(&scalars),
                          (0xDC00...0xDFFF).contains(low) else { return nil }
                    code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                }
                guard let decoded = Unicode.Scalar(code) else { return nil }
                out.append(decoded)
            default:
                return nil
            }
        }
        return String(out)
    }

    /// Four ASCII hex digits taken from the front of `scalars`, or nil.
    static func hexQuad(_ scalars: inout ArraySlice<Unicode.Scalar>) -> UInt32? {
        var value: UInt32 = 0
        for _ in 0..<4 {
            guard let scalar = scalars.popFirst() else { return nil }
            let digit: UInt32
            switch scalar.value {
            case 0x30...0x39: digit = scalar.value - 0x30
            case 0x41...0x46: digit = scalar.value - 0x41 + 10
            case 0x61...0x66: digit = scalar.value - 0x61 + 10
            default: return nil
            }
            value = value << 4 | digit
        }
        return value
    }

    /// The set is the relayed one: twenty-three, in order, every tool and
    /// shape the session relayed, neutral (see `notNeutral`), and no
    /// request or session field among them.
    @Test func theFixturesAreTheRelayedPreviews() throws {
        let fixtures = Self.fixtures
        #expect(fixtures.map(\.capture) == Array(1...23))
        #expect(Set(fixtures.map(\.tool)) == ["Bash", "Write", "Edit", "Read", "WebSearch", "mcp__example-server__drill_echo"])
        for fixture in fixtures {
            #expect(Self.notNeutral(fixture.preview) == [], "capture \(fixture.capture)")
            for field in ["request_id", "client_info", "server_pid"] {
                #expect(!fixture.preview.contains(field), "capture \(fixture.capture) holds \(field)")
            }
        }
        // The long write: elided by the relay, so it is not one strict
        // object, it holds the relay's placeholder, and it is past the size
        // the gate reads. Kept, whichever comes first.
        let long = try #require(fixtures.first { $0.capture == 11 })
        #expect(long.preview.unicodeScalars.count > ApprovalGate.maxPreviewScalars)
        #expect(ApprovalPreview.parseObject(long.preview) == nil)
        #expect(long.preview.contains("\u{22EF} 982 code points elided \u{22EF}"))
        // A line break arrives as an escape, a literal backslash doubled.
        let literal = try #require(fixtures.first { $0.capture == 22 })
        let command = try #require(ApprovalPreview.parseObject(literal.preview)?.first { $0.key == "command" }?.value)
        #expect(command == .string("printf '%s' 'literal\\n' > nl-out.txt\nls nl-out.txt"))
        // The background run arrives as a real boolean.
        let background = try #require(fixtures.first { $0.capture == 23 })
        #expect(ApprovalPreview.parseObject(background.preview)?.last == PreviewMember(key: "run_in_background", value: .bool(true)))
    }

    /// The neutrality check bites: a command that opens with an environment
    /// assignment, a home folder other than `/Users/someone/` (with slashes
    /// or with dashes as in a project path), and the app's own name are each
    /// refused, in the raw text, only once decoded, or only once the escapes
    /// of a preview that is not strict JSON are undone; a preview that can
    /// be read neither way is refused; text that only looks like one of
    /// those is not.
    @Test func theNeutralityCheckBites() {
        let canaries: [(preview: String, reasons: [String])] = [
            (#"{ "command": "SOME_FLAG=1 git status" }"#, [Self.opensWithAssignment]),
            (#"{ "command": "  _x2=a git status", "description": "Show the status" }"#, [Self.opensWithAssignment]),
            (#"{ "command": "\nA=1 ls" }"#, [Self.opensWithAssignment]),
            (#"{ "command": "A=1 ls"#, [Self.opensWithAssignment]),
            (#"{ "file_path": "/Users/someone/a.txt", "content": "see /Users/another/b.txt" }"#, [Self.foreignHome]),
            (#"{ "file_path": "/Users/another/a.txt" }"#, [Self.foreignHome]),
            (#"{ "file_path": "/users/another/a.txt" }"#, [Self.foreignHome]),
            (#"{ "file_path": "\/Users\/another\/a.txt" }"#, [Self.foreignHome]),
            (#"{ "command": "A=1 cat /Users/someone/a.txt /Users/another/b.txt" }"#, [Self.opensWithAssignment, Self.foreignHome]),
            // Not strict JSON: read with its escapes undone.
            (#"{ "command": "\nA=1 ls"#, [Self.opensWithAssignment]),
            (#"{ "command": "\u0041=1 ls"#, [Self.opensWithAssignment]),
            (#"{ "file_path": "\/Users\/another\/a.txt"#, [Self.foreignHome]),
            (#"{ "file_path": "\u002fusers\u002Fanother\u002Fa.txt"#, [Self.foreignHome]),
            (#"{ "content": "\uD83D\uDE00 \/Users\/another\/a.txt"#, [Self.foreignHome]),
            (#"{ "command": "echo n\u0061pcat-x"#, [Self.ownName]),
            // A home folder as a project path.
            (#"{ "cwd": "-Users-another-project" }"#, [Self.foreignHome]),
            (#"{ "path": "/Users/someone/projects/-users-another-x/a.jsonl" }"#, [Self.foreignHome]),
            (#"{ "cwd": "\u002DUsers\u002Danother\u002Dx"#, [Self.foreignHome]),
            // The app's own name.
            (#"{ "command": "echo NapCat" }"#, [Self.ownName]),
            (#"{ "command": "echo n\u0061pcat" }"#, [Self.ownName]),
            // Read neither way.
            (#"{ "command": "echo \x41"#, [Self.unreadable]),
            (#"{ "command": "echo \u12"#, [Self.unreadable]),
            (#"{ "command": "echo \"#, [Self.unreadable]),
            (#"{ "content": "\uD83D x"#, [Self.unreadable]),
            (#"{ "content": "\uDE00"#, [Self.unreadable]),
            (#"{ "cwd": "-Users-another-x \q"#, [Self.foreignHome, Self.unreadable]),
            // Look-alikes, read as neutral.
            (#"{ "command": "git -c user.name=x commit" }"#, []),
            (#"{ "command": "echo A=1" }"#, []),
            (#"{ "command": "1A=x ls" }"#, []),
            (#"{ "description": "A=1 is the setting" }"#, []),
            (#"{ "file_path": "/Users/someone/a.txt", "content": "see /Users/someone/b.txt" }"#, []),
            (#"{ "command": "echo A=1"#, []),
            (#"{ "cwd": "-Users-someone-project" }"#, []),
            (#"{ "path": "/Users/someone/projects/-Users-someone-x/a.jsonl" }"#, []),
            (#"{ "text": "a users-guide, a cat nap and a nap-cat" }"#, []),
            (#"{ "content": "a\nb \"q\" \\ \/ \u00e9 \uD83D\uDE00 \/Users\/someone\/a.txt"#, []),
        ]
        for canary in canaries {
            #expect(Self.notNeutral(canary.preview) == canary.reasons, "\(canary.preview)")
        }
    }

    /// The raw reading undoes each JSON string escape once, a surrogate pair
    /// as the one character it spells, and reads nothing it cannot decode.
    @Test func theRawReadingUndoesEachEscape() {
        #expect(Self.undoingEscapes(#"a\"b\\c\/d\be\ff\ng\rh\ti"#) == "a\"b\\c/d\u{08}e\u{0C}f\ng\rh\ti")
        #expect(Self.undoingEscapes(#"\u0041\u00e9\u00E9\uD83D\uDE00"#) == "A\u{E9}\u{E9}\u{1F600}")
        #expect(Self.undoingEscapes(#"\\u0041"#) == #"\u0041"#)
        #expect(Self.undoingEscapes("plain \u{22EF} text\n") == "plain \u{22EF} text\n")
        for unreadable in [#"\x"#, #"\"#, #"\u12"#, #"\u12G4"#, #"\uD83D"#, #"\uD83Dx"#, #"\uD83D\u0041"#, #"\uDE00"#] {
            #expect(Self.undoingEscapes(unreadable) == nil, "\(unreadable)")
        }
    }
}
