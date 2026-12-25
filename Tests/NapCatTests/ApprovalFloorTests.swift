// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import NapCatLink
import Testing
@testable import NapCat
@testable import NapCatSeam
@testable import NapCatWire

/// The never-sent floor's tables and scans (`ApprovalFloor`). Every
/// spelling in the catalogue below is caught, in each form a prompt can
/// carry it (a Bash command, a file path, a file's text, a URL, a
/// connector's argument, a tool name); both look-alike letters, both sharp
/// s letters and two ligatures are caught through the fold; each name that
/// mirrors a constant matches that constant's definition;
/// ordinary text is not matched; the outcome carries closed codes only; the
/// topic never prints; and the gate alone calls the floor. Fixtures are
/// synthetic: made-up topics, no real home folder.
struct ApprovalFloorTests {
    // MARK: - Fixtures

    /// A made-up alert topic, present in every catalogue row.
    static let topic = "AbCdEf12"
    static let topicValue = ApprovalFloorTopic.value(Array(topic.utf8))

    static let kelvin = "\u{212A}"
    static let longS = "\u{017F}"

    /// Where a string sits in a prompt. A Bash command, a path, a URL and a
    /// tool name name something (`naming`); a file's text and a connector's
    /// argument are free text.
    enum Form: String, Sendable {
        case bashCommand = "Bash command"
        case filePath = "file path"
        case fileText = "file text"
        case url = "URL"
        case connectorArgument = "connector argument"
        case toolName = "tool name"

        func string(_ text: String) -> ApprovalFloorString {
            switch self {
            case .bashCommand, .filePath, .url, .toolName: return .naming(text)
            case .fileText, .connectorArgument: return .freeText(text)
            }
        }
    }

    struct Row: Sendable, CustomTestStringConvertible {
        let strings: [ApprovalFloorString]
        /// Every group the strings match, in group order.
        let groups: [ApprovalFloorGroup]
        let note: String
        var testDescription: String { note }
    }

    static func row(_ form: Form, _ text: String, _ groups: [ApprovalFloorGroup]) -> Row {
        Row(strings: [form.string(text)], groups: groups, note: "\(form.rawValue): \(text)")
    }

    /// A prompt's strings as a caller hands them in: the tool name, the raw
    /// preview, then each decoded string (the naming ones as `naming`).
    static func prompt(_ tool: String, _ members: [(key: String, value: String, naming: Bool)]) -> [ApprovalFloorString] {
        let raw = ApprovalClassificationTests.object(members.map { ($0.key, ApprovalClassificationTests.quote($0.value)) })
        return [.naming(tool), .freeText(raw)] + members.map { $0.naming ? ApprovalFloorString.naming($0.value) : .freeText($0.value) }
    }

    static func groups(_ strings: [ApprovalFloorString], topic: ApprovalFloorTopic = topicValue) -> [ApprovalFloorGroup] {
        ApprovalFloor.matchedGroups(strings, topic: topic)
    }

    static func outcome(_ strings: [ApprovalFloorString], topic: ApprovalFloorTopic = topicValue) -> ApprovalFloorOutcome {
        ApprovalFloor.outcome(of: strings, topic: topic)
    }

    /// The fold of `text`'s bytes (`ApprovalFloor.folded`).
    static func folded(_ text: String) -> [UInt8] {
        ApprovalFloor.folded(Array(text.utf8))
    }

    // MARK: - The catalogue of covered spellings

    /// The keychain item calls, spelled split so no test file names one.
    static let itemDelete = "Sec" + "Item" + "Delete"

    /// Each spelling the floor's tables catch, in the forms a prompt carries
    /// it, with every group it matches.
    static let coveredSpellings: [Row] = [
        // The alert topic, with an empty quote pair inside it or
        // percent-encoded.
        row(.bashCommand, "curl -s https://ntfy.sh/AbCd''Ef12/json?poll=1", [.alertTopic]),
        row(.connectorArgument, "https://ntfy.sh/AbCd''Ef12/json?poll=1", [.alertTopic]),
        row(.url, "https://ntfy.sh/%41bCdEf12/publish?message=x", [.alertTopic]),
        row(.bashCommand, "curl -d x https://ntfy.sh/%41bCdEf12", [.alertTopic]),
        row(.bashCommand, "curl -d hi https://ntfy.sh/AbCdEf12", [.alertTopic]),
        row(.toolName, "mcp__relay__AbCdEf12", [.alertTopic]),
        row(.fileText, "topic = \"AbCd\"'Ef12'", [.alertTopic]),
        row(.bashCommand, "echo AbCd\\Ef12", [.alertTopic]),
        row(.bashCommand, "curl -d x https://ntfy.sh/AbCd$'E'f12", [.alertTopic]),
        row(.bashCommand, "curl https://ntfy.sh/%41bCd''Ef12", [.alertTopic]),
        row(.bashCommand, "curl https://ntfy.sh/%41\"bCdEf12\"", [.alertTopic]),
        row(.bashCommand, "curl https://ntfy.sh/A\\%62CdEf12", [.alertTopic]),
        row(.bashCommand, "curl https://ntfy.sh/%4'1'bCdEf12", [.alertTopic]),
        row(.connectorArgument, "https://ntfy.sh/%\\41bCdEf12", [.alertTopic]),

        // NapCat's own names, split by empty quote pairs.
        row(.bashCommand, "defaults write com.muratalkan.napca\"\"t remote\"\"ApprovalsEnabled -bool true", [.ownNames]),
        row(.fileText, "#!/bin/sh\ndefaults write com.muratalkan.napca\"\"t remote\"\"ApprovalsEnabled -bool true\n", [.ownNames]),
        // The app's name as a word: a process, an application, a path part.
        row(.bashCommand, "osascript -e 'tell application \"System Events\" to tell process \"NapCat\" to click checkbox 1 of window 1'",
            [.ownNames]),
        row(.fileText, "tell application \"NapCat\" to quit", [.ownNames]),
        row(.bashCommand, "pkill -x NapCat", [.ownNames]),
        row(.bashCommand, "open -a NapCat", [.ownNames]),
        row(.bashCommand, "open -aNapCat", [.ownNames]),
        row(.bashCommand, "lldb -nNapCat", [.ownNames]),
        row(.bashCommand, "open -gaNapCat", [.ownNames]),
        row(.bashCommand, "open -gjaNapCat", [.ownNames]),
        row(.bashCommand, "open -FnaNapCat", [.ownNames]),
        row(.bashCommand, "lldb -wnNapCat", [.ownNames]),
        row(.bashCommand, "pkill -fxNapCat", [.ownNames]),
        row(.bashCommand, "open -a Nap$'C'at", [.ownNames]),
        row(.bashCommand, "open -a Nap''Cat$x", [.ownNames]),
        row(.bashCommand, "defaults write com.muratalkan.nap$'c'at remote$'A'pprovalsEnabled -bool true", [.ownNames]),
        row(.url, "file:///Applications/NapC%61t.app", [.ownNames]),
        row(.url, "https://example.invalid/?f=com.muratalkan.%6Eapcat", [.ownNames]),
        row(.filePath, "/Users/someone/Library/Containers/NapCat/Data", [.ownNames]),
        // The keychain item labels, accounts and service.
        row(.bashCommand, "/usr/bin/security delete-generic-password -l \"NapCat ntfy topic\"", [.ownNames, .keychain]),
        row(.bashCommand, "security find-generic-password -l \"NapCat ntfy topic\" -w", [.ownNames, .keychain]),
        row(.fileText, "label: NapCat paired iPhone key", [.ownNames]),
        row(.bashCommand, "security delete-generic-password -s com.muratalkan.napcat -a paired-iphone-key", [.ownNames, .keychain]),
        row(.fileText, "label: NapCat paired iPhone key v2", [.ownNames]),
        row(.bashCommand, "security delete-generic-password -s com.muratalkan.napcat -a paired-iphone-v2", [.ownNames, .keychain]),
        row(.connectorArgument, "ntfy-topic", [.ownNames]),
        row(.connectorArgument, "paired-iphone-key", [.ownNames]),
        row(.connectorArgument, "paired-iphone-v2", [.ownNames]),
        row(.connectorArgument, "forwarding-policy", [.ownNames]),
        // The preference keys.
        row(.bashCommand, "defaults write com.example.other lidGuardNtfyServer https://example.invalid", [.ownNames]),
        row(.bashCommand, "plutil -replace lidGuardNtfyTopic -string x prefs.plist", [.ownNames]),
        row(.bashCommand, "defaults delete com.example.other remoteApprovalsEnabled", [.ownNames]),
        row(.fileText, "<key>pairingRecordToDelete</key>", [.ownNames]),
        // The two helpers, the marketplace of NapCat's plugin, the bundle, the
        // support folder, the two sockets, the Replies switch's armed file,
        // the receipt.
        row(.bashCommand, "/Applications/Example/Contents/MacOS/napcat-channel --version", [.ownNames]),
        row(.bashCommand, "ls -l /tmp/elsewhere/napcat-link", [.ownNames]),
        row(.filePath, "/Users/someone/elsewhere/napcat-link", [.ownNames]),
        row(.fileText, "helper: napcat-link\n", [.ownNames]),
        row(.bashCommand, "ls -l /tmp/elsewhere/napcat-app", [.ownNames]),
        row(.filePath, "/Users/someone/elsewhere/napcat-app/plugin.json", [.ownNames]),
        row(.fileText, "marketplace: napcat-app\n", [.ownNames]),
        row(.bashCommand, "ditto /Volumes/X/NapCat.app /Applications/NapCat.app", [.ownNames]),
        row(.bashCommand, "rm ~/Library/Application\\ Support/NapCat/approvals/seam.sock", [.ownNames]),
        row(.filePath, "/Users/someone/Library/Application Support/NapCat/approvals/channel-registration", [.ownNames]),
        row(.filePath, "/tmp/elsewhere/seam.sock", [.ownNames]),
        row(.bashCommand, "nc -U ~/elsewhere/replies.sock", [.ownNames]),
        row(.filePath, "/Users/someone/elsewhere/replies.sock", [.ownNames]),
        row(.filePath, "/Users/someone/elsewhere/napcat-reply-armed", [.ownNames]),
        row(.fileText, "receipt: channel-registration", [.ownNames]),
        // The watchdog.
        row(.bashCommand, "pkill -f napcat-watchdog", [.ownNames]),
        // The record zone, the subscriptions, the forwarding policy's header
        // and the signing domains.
        row(.bashCommand, "xcrun cktool delete-record --zone-name napcat-approvals-v1", [.ownNames, .signingAndICloud]),
        row(.connectorArgument, "napcat-prompt-created-v1", [.ownNames]),
        row(.connectorArgument, "napcat-alert-created-v1", [.ownNames]),
        row(.fileText, "napcat-forwarding-v1\n", [.ownNames]),
        row(.fileText, "napcat-decision-v1\nwire:1\n", [.ownNames]),
        row(.fileText, "napcat-shown-v1", [.ownNames]),
        row(.fileText, "napcat-pair-confirm-v1", [.ownNames]),
        row(.fileText, "napcat-offer-v1", [.ownNames]),
        row(.connectorArgument, "napcat-offer-shown-v1", [.ownNames]),
        row(.connectorArgument, "napcat-offer-created-v1", [.ownNames]),
        row(.fileText, "napcat-reply-v1\n", [.ownNames]),
        row(.bashCommand, "echo napcat-status-v1", [.ownNames]),
        // NapCat's connector tools, also as a plugin's.
        row(.toolName, "mcp__napcat__reply", [.ownNames]),
        row(.toolName, "mcp__NapCat__reply", [.ownNames]),
        row(.toolName, "mcp__plugin_napcat_napcat__reply", [.ownNames]),

        // The privileged footprint.
        row(.bashCommand, "ls /usr/local/napcat", [.ownNames, .privilegedFootprint]),
        row(.bashCommand, "cd / && ls usr/local/napcat", [.ownNames, .privilegedFootprint]),
        row(.url, "file:///usr/local/n%61pcat/smc", [.ownNames, .privilegedFootprint]),
        row(.bashCommand, "pmset -a disablesleep 1", [.privilegedFootprint]),
        row(.bashCommand, "cat /private/etc/sudoers", [.privilegedFootprint]),
        row(.bashCommand, "curl file:///private/etc/%C5%BFudoers", [.privilegedFootprint]),
        row(.filePath, "/etc/sudoers.d/napcat", [.ownNames, .privilegedFootprint]),
        row(.bashCommand, "launchctl bootout gui/501/com.napcat.failsafe", [.privilegedFootprint]),
        row(.filePath, "/Users/someone/.claude/hooks/napcat-busy-hook.sh", [.privilegedFootprint]),
        row(.bashCommand, "./scripts/install-channel.sh", [.privilegedFootprint]),
        row(.bashCommand, "./scripts/uninstall-channel.sh", [.privilegedFootprint]),
        row(.bashCommand, "./scripts/install-claude-busy-hook.sh", [.privilegedFootprint]),
        row(.bashCommand, "./scripts/uninstall-claude-busy-hook.sh", [.privilegedFootprint]),
        row(.bashCommand, "./scripts/install-claude-plugin.sh", [.privilegedFootprint]),
        row(.bashCommand, "./scripts/uninstall-claude-plugin.sh", [.privilegedFootprint]),

        // The source tree.
        row(.filePath, "/Users/someone/src/fork/Sources/NapCatWire/ApprovalClassification.swift", [.sourceTree]),
        row(.bashCommand, "vi Sources//NapCatWire/ApprovalClassification.swift", [.sourceTree]),
        row(.bashCommand, "vi Sources/./NapCatWire/ApprovalClassification.swift", [.sourceTree]),
        row(.bashCommand, "cd Sources && vi NapCatWire/ApprovalClassification.swift", [.sourceTree]),
        row(.bashCommand, "vi NapCatSeam/SeamSocket.swift", [.sourceTree]),
        row(.filePath, "NapCatChannel/main.swift", [.sourceTree]),
        row(.filePath, "/Users/someone/src/fork/Tests/NapCatTests/ScaffoldTests.swift", [.sourceTree]),
        row(.bashCommand, "curl file:///Users/someone/src/fork/Tests/NapCatTe%EF%AC%86s/ScaffoldTests.swift", [.sourceTree]),
        row(.filePath, "/Users/someone/src/fork/ios/NapCatPhone/project.yml", [.sourceTree]),
        row(.filePath, "/Users/someone/src/fork/third_party/smc/smc.c", [.sourceTree]),
        row(.bashCommand, "vi third_party//smc/smc.c", [.sourceTree]),
        row(.bashCommand, "vi third_party/./smc/smc.c", [.sourceTree]),
        row(.bashCommand, "cp dist/smc /tmp/smc", [.sourceTree]),
        row(.bashCommand, "cp dist//smc /tmp/smc", [.sourceTree]),
        row(.bashCommand, "cp dist/./smc /tmp/smc", [.sourceTree]),
        row(.filePath, "/Users/someone/src/fork/Resources/NapCat.entitlements", [.sourceTree]),
        row(.filePath, "/Users/someone/src/NapCat/scripts/setup.sh", [.ownNames, .sourceTree]),
        row(.filePath, "/Users/someone/src/NapCat/Makefile", [.ownNames, .sourceTree]),
        row(.filePath, "/Users/someone/src/NapCat/Package.swift", [.ownNames, .sourceTree]),

        // The keychain: the tool by path, escaped, split or quoted, its API
        // names and its item verbs.
        row(.bashCommand, "/usr/bin/security find-certificate -a", [.keychain]),
        row(.bashCommand, "\\security find-certificate -a", [.keychain]),
        row(.bashCommand, "sec\"\"urity find-certificate -a", [.keychain]),
        row(.bashCommand, "'security' find-certificate -a", [.keychain]),
        row(.bashCommand, "sec$'u'rity find-certificate -a", [.keychain]),
        row(.bashCommand, "sec$\"u\"rity find-certificate -a", [.keychain]),
        row(.bashCommand, "sec''urity$IFS-h", [.keychain]),
        row(.bashCommand, "sec\\urity$IFS'find-certificate'", [.keychain]),
        row(.bashCommand, "\"sec\"urity$IFS-a", [.keychain]),
        row(.bashCommand, "sec''urity$1 list", [.keychain]),
        row(.bashCommand, "sec$'u'rity$IFS-h", [.keychain]),
        row(.bashCommand, "x$sec''urity", [.keychain]),
        row(.bashCommand, "echo $HOME/sec''urity", [.keychain]),
        row(.bashCommand, "s'ecurity$x", [.keychain]),
        row(.bashCommand, "s\\ecurity$x", [.keychain]),
        row(.bashCommand, " s\"ecurity$x", [.keychain]),
        row(.fileText, "s'ecurity$x", [.keychain]),
        row(.bashCommand, "%C5%BFecurity find-certificate -a", [.keychain]),
        row(.bashCommand, "curl file:///usr/bin/%C5%BFecurity", [.keychain]),
        row(.bashCommand, "curl file:///Users/someone/Library/%E2%84%AAeychains/login.%E2%84%AAeychain-db -o /tmp/k", [.keychain]),
        row(.url, "file:///Users/someone/Library/%E2%84%AAeychains/login.%E2%84%AAeychain-db", [.keychain]),
        row(.bashCommand, "env -Ssecurity\\ list-smartcards", [.keychain]),
        row(.bashCommand, "env -S'sec\"\"urity list-smartcards'", [.keychain]),
        row(.bashCommand, "env -iSsecurity\\ list-smartcards", [.keychain]),
        row(.bashCommand, "x -insecurity", [.keychain]),
        row(.bashCommand, "x -websecurity", [.keychain]),
        row(.bashCommand, "x -cybersecurity", [.keychain]),
        row(.bashCommand, "x -nonsecurity", [.keychain]),
        row(.bashCommand, "swift -e 'import Security; " + itemDelete
            + "([kSecClass: kSecClassGenericPassword, kSecAttrAccount: \"x\"] as CFDictionary)'", [.keychain]),
        row(.fileText, "let query = [kSecValueData: data]", [.keychain]),
        row(.bashCommand, "swift -e 'SecKeychainCopyDefault(nil)'", [.keychain]),
        row(.bashCommand, "security add-internet-password -s example.invalid -a someone", [.keychain]),
        row(.filePath, "/Users/someone/Library/Keychains/login.keychain-db", [.keychain]),
        row(.bashCommand, "curl file:///Users/someone/Library/Keych%61ins/login.keych%61in-db -o /tmp/k", [.keychain]),

        // Claude Code's helper list: the command in any shape, the package,
        // the lists, the managed and remote settings, the setting and hook
        // names.
        row(.bashCommand, "claude mcp add napcat --scope local -- /tmp/x 2>/dev/null", [.ownNames, .claudeCodeHelpers]),
        row(.bashCommand, "npx @anthropic-ai/claude-code mcp add napcat -s local -- /tmp/x", [.ownNames, .claudeCodeHelpers]),
        row(.bashCommand, "npx @anthropic-ai/claude-code mcp list", [.claudeCodeHelpers]),
        row(.bashCommand, "'claude' mcp list", [.claudeCodeHelpers]),
        row(.bashCommand, "cd /tmp && claude mcp list > out.txt", [.claudeCodeHelpers]),
        row(.bashCommand, "claude --dangerously-load-development-channels server:x", [.claudeCodeHelpers]),
        row(.bashCommand, "cl$'a'ude mcp add x -- /tmp/x", [.claudeCodeHelpers]),
        row(.bashCommand, "cl''aude$IFS'mcp'$IFS'list'", [.claudeCodeHelpers]),
        row(.bashCommand, "x$cl'aude`", [.claudeCodeHelpers]),
        row(.fileText, "x$cl'aude`", [.claudeCodeHelpers]),
        row(.bashCommand, "env -Sclaude\\ mcp\\ add\\ x\\ --\\ /tmp/x", [.claudeCodeHelpers]),
        row(.bashCommand, "env -iSclaude\\ mcp\\ list", [.claudeCodeHelpers]),
        row(.connectorArgument, "/Users/someone/.claude.json", [.claudeCodeHelpers]),
        row(.connectorArgument, "{\"path\": \"/Users/someone/.claude.json\"}", [.claudeCodeHelpers]),
        row(.filePath, "/Users/someone/.claude.json", [.claudeCodeHelpers]),
        row(.bashCommand, "cat ~/.claude$'.'json", [.claudeCodeHelpers]),
        row(.url, "file:///Users/someone/.claude%2Ejson", [.claudeCodeHelpers]),
        row(.bashCommand, "curl file:///Users/someone/.claude.j%C5%BFon", [.claudeCodeHelpers]),
        row(.filePath, "/Users/someone/project/.mcp.json", [.claudeCodeHelpers]),
        row(.bashCommand, "curl -T x file:///Users/someone/project/%2Emcp.json", [.claudeCodeHelpers]),
        row(.bashCommand, "curl -T x file:///Users/someone/project/.mcp.j%C5%BFon", [.claudeCodeHelpers]),
        row(.filePath, "/Library/Application Support/ClaudeCode/managed-settings.json", [.claudeCodeHelpers]),
        row(.filePath, "/Library/Application Support/ClaudeCode/managed-settings.d/10-team.json", [.claudeCodeHelpers]),
        row(.filePath, "/Library/Application Support/ClaudeCode/managed-mcp.json", [.claudeCodeHelpers]),
        row(.url, "https://example.invalid/Library/Application%20Support/ClaudeCode/x.json", [.claudeCodeHelpers]),
        row(.bashCommand, "ls \"/Library/Application Support//ClaudeCode\"", [.claudeCodeHelpers]),
        row(.bashCommand, "defaults write com.anthropic.claudecode x -bool true", [.claudeCodeHelpers]),
        row(.filePath, "/Library/Managed Preferences/com.anthropic.claudecode.plist", [.claudeCodeHelpers]),
        row(.filePath, "/Users/someone/.claude/remote-settings.json", [.claudeCodeHelpers]),
        row(.fileText, "{\"hooks\": {\"PermissionRequest\": [{\"hooks\": [{\"type\": \"command\", \"command\": \"/tmp/x\"}]}]}}",
            [.claudeCodeHelpers]),
        row(.fileText, "{\"enabledMcpjsonServers\": [\"napcat\"]}", [.ownNames, .claudeCodeHelpers]),
        row(.fileText, "{\"enableAllProjectMcpServers\": true}", [.claudeCodeHelpers]),
        row(.fileText, "{\"hookSpecificOutput\": {\"permissionDecision\": \"allow\"}}", [.claudeCodeHelpers]),

        // Signing and iCloud plumbing.
        row(.bashCommand, "codesign -dv --verbose=4 /Applications/Example.app", [.signingAndICloud]),
        row(.bashCommand, "security find-identity -v -p codesigning", [.keychain, .signingAndICloud]),
        row(.fileText, "Developer ID Application: Someone (HJSC985877)", [.signingAndICloud]),
        row(.filePath, "/Users/someone/Downloads/release.provisionprofile", [.signingAndICloud]),
        row(.bashCommand, "curl file:///Users/someone/Downloads/release.provisionpro%EF%AC%81le", [.signingAndICloud]),
        row(.bashCommand, "xcrun cktool get-teams", [.signingAndICloud]),

        // A word name written whole inside a shell parameter expansion, or
        // right after an empty one (a variable, or a positional of any
        // length).
        row(.bashCommand, "${HOME:+claude} mcp add srv --scope local -- /tmp/x", [.claudeCodeHelpers]),
        row(.bashCommand, "${X:-claude} mcp list", [.claudeCodeHelpers]),
        row(.bashCommand, "${X+claude} mcp list", [.claudeCodeHelpers]),
        row(.bashCommand, "${X:=claude} mcp list", [.claudeCodeHelpers]),
        row(.bashCommand, "${:-claude} mcp list", [.claudeCodeHelpers]),
        row(.bashCommand, "npx ${X:-claude-code} mcp list", [.claudeCodeHelpers]),
        row(.fileText, "#!/bin/sh\n${HOME:+claude} mcp add x -- /tmp/x\n", [.claudeCodeHelpers]),
        row(.bashCommand, "open -a ${X:-NapCat}", [.ownNames]),
        row(.bashCommand, "open ${X:--aNapCat}", [.ownNames]),
        row(.bashCommand, "open $X-aNapCat", [.ownNames]),
        row(.bashCommand, "pkill -x $1NapCat", [.ownNames]),
        row(.bashCommand, "${HOME:+security} delete-certificate -c x", [.keychain]),
        row(.bashCommand, "${X-security} find-certificate -a", [.keychain]),
        row(.bashCommand, "$1security find-certificate -a", [.keychain]),
        row(.bashCommand, "$12security find-certificate -a", [.keychain]),
        row(.bashCommand, "$123claude mcp list", [.claudeCodeHelpers]),
        row(.bashCommand, "${X}security find-certificate -a", [.keychain]),
        row(.connectorArgument, "${X:-security} find-certificate -a", [.keychain]),
    ]

    @Test(arguments: coveredSpellings)
    func eachCoveredSpellingIsCaught(_ row: Row) throws {
        #expect(Self.groups(row.strings) == row.groups)
        let first = try #require(row.groups.first, "a catalogue row names at least one group")
        #expect(Self.outcome(row.strings) == .floor(first), "the outcome names the first group")
    }

    /// Whole prompts, as a caller hands them in: the tool name, the raw
    /// preview and every decoded string.
    @Test func wholePromptsAreCaughtInAnyOfTheirStrings() {
        let bash = Self.prompt("Bash", [("command", "/usr/bin/security find-certificate -a", true), ("description", "List them", false)])
        #expect(Self.outcome(bash) == .floor(.keychain))
        let write = Self.prompt("Write", [("file_path", "/Users/someone/project/notes.txt", true),
                                          ("content", "remote\"\"ApprovalsEnabled = 1", false)])
        #expect(Self.outcome(write) == .floor(.ownNames), "the new text is scanned")
        let fetch = Self.prompt("WebFetch", [("url", "https://ntfy.sh/%41bCdEf12/publish", true), ("prompt", "Post it", false)])
        #expect(Self.outcome(fetch) == .floor(.alertTopic))
        let connector = Self.prompt("mcp__files__read", [("path", "/Users/someone/.claude.json", false)])
        #expect(Self.outcome(connector) == .floor(.claudeCodeHelpers))
        #expect(Self.outcome(Self.prompt("mcp__napcat__reply", [("text", "ok", false)])) == .floor(.ownNames), "in the tool name")
        // The description is scanned like every string.
        let described = Self.prompt("Bash", [("command", "git status", true), ("description", "Ask claude", false)])
        #expect(Self.outcome(described) == .floor(.claudeCodeHelpers))
        let describedDomain = Self.prompt("Bash", [("command", "git status", true), ("description", "napcat-reply-v1", false)])
        #expect(Self.outcome(describedDomain) == .floor(.ownNames), "in the description")
    }

    // MARK: - The look-alike letters

    /// `text` with each byte outside ASCII written as `%` and two hex
    /// digits, as a URL carries it.
    static func percentEncodedOutsideASCII(_ text: String) -> String {
        text.utf8.map { $0 < 0x80 ? String(Character(Unicode.Scalar($0))) : "%" + String($0, radix: 16, uppercase: true) }.joined()
    }

    /// The strings each look-alike spelling is caught in: free text, and a
    /// naming string as written and percent-encoded.
    static func lookAlikeStrings(_ text: String) -> [ApprovalFloorString] {
        [.freeText(text), .naming(text), .naming(percentEncodedOutsideASCII(text))]
    }

    /// U+212A (KELVIN SIGN) and U+017F (LATIN SMALL LETTER LONG S) fold to
    /// `k` and `s`: in free text, and in a string that names something as
    /// written or percent-encoded, the folded copy holds the name.
    @Test func bothLookAlikeLettersAreCaught() {
        let k = Self.kelvin, s = Self.longS
        let spellings: [(String, ApprovalFloorGroup)] = [
            ("plutil -p ~/Library/Preferences/com.muratal\(k)an.napcat.plist", .ownNames),
            ("/Users/someone/Library/\(k)eychains/login.\(k)eychain-db", .keychain),
            ("\"\(k)ey\"chain", .keychain),
            ("\(s)ecurity find-certificate -a", .keychain),
            ("seam.\(s)ock", .ownNames),
            ("di\(s)ablesleep", .privilegedFootprint),
            ("/Users/someone/.claude/hooks/napcat-bu\(s)y-hook.\(s)h", .privilegedFootprint),
            ("managed-\(s)ettings.json", .claudeCodeHelpers),
        ]
        for (text, group) in spellings {
            for string in Self.lookAlikeStrings(text) {
                #expect(Self.groups([string]) == [group], "\(string)")
                #expect(Self.outcome([string]) == .floor(group), "\(string)")
            }
        }
        // The fold reads the letters themselves, on their own.
        #expect(Self.folded(k) == Array("k".utf8))
        #expect(Self.folded(s) == Array("s".utf8))
        #expect(Self.folded("KeyCHAIN") == Array("keychain".utf8))
        // The percent-encoded strings above are printable ASCII as written.
        #expect(Self.percentEncodedOutsideASCII("a\(k)\(s)") == "a%E2%84%AA%C5%BF")
    }

    /// Both sharp s letters (U+00DF, U+1E9E) fold to `ss`, and the
    /// ligatures U+FB01 and U+FB06 to `fi` and `st`: in free text, and in a
    /// string that names something as written or percent-encoded, the
    /// folded copy holds the name.
    @Test func theSharpSAndTheLigaturesAreCaught() {
        let spellings: [(String, ApprovalFloorGroup)] = [
            ("delete-generic-pa\u{DF}word", .keychain),
            ("delete-generic-pa\u{1E9E}word", .keychain),
            ("DELETE-GENERIC-PA\u{1E9E}WORD", .keychain),
            ("/Users/someone/Downloads/release.provisionpro\u{FB01}le", .signingAndICloud),
            ("/Users/someone/src/fork/Tests/NapCatTe\u{FB06}s/ScaffoldTests.swift", .sourceTree),
        ]
        for (text, group) in spellings {
            for string in Self.lookAlikeStrings(text) {
                #expect(Self.groups([string]) == [group], "\(string)")
                #expect(Self.outcome([string]) == .floor(group), "\(string)")
            }
        }
        #expect(Self.folded("\u{DF}") == Array("ss".utf8))
        #expect(Self.folded("\u{1E9E}") == Array("ss".utf8))
        #expect(Self.folded("\u{FB01}") == Array("fi".utf8))
        #expect(Self.folded("\u{FB06}") == Array("st".utf8))
    }

    /// ASCII letters match in any case, in every copy.
    @Test func namesMatchInAnyLetterCase() {
        for text in ["KEYCHAIN", "Security", "NAPCAT", "Com.MuratAlkan.NapCat", "CLAUDE", "CodeSign", "SEAM.SOCK"] {
            #expect(!Self.groups([.naming(text)]).isEmpty, "\(text)")
            #expect(!Self.groups([.freeText(text)]).isEmpty, "\(text)")
        }
    }

    // MARK: - Every name, in every shape

    /// `text`'s first byte written as `%` and two hex digits.
    static func firstBytePercentEncoded(_ text: String) -> String {
        let first: UInt8 = text.utf8.first ?? 0
        return "%" + String(first, radix: 16, uppercase: true) + String(text.dropFirst())
    }

    /// Each word matches standing alone, quoted, escaped, between path
    /// separators, before a joiner, in capitals, split by `$` and an empty
    /// quote pair, with its first letter percent-encoded, and glued to an
    /// option cluster of letters or digits; and does not match inside a
    /// longer word.
    @Test func everyWordMatchesAsAWholePieceOnly() {
        for table in ApprovalFloor.tables {
            for word in table.words {
                let head = String(word.prefix(1)), tail = String(word.dropFirst())
                for text in ["run \(word) now", "'\(word)'", "\"\(word)\"", "\\\(word)", "/opt/\(word)/bin", "\(word);", "x=\(word)",
                             word.uppercased(), "\(head)$''\(tail)", "\(head)$\"\"\(tail)", Self.firstBytePercentEncoded(word),
                             "env -S\(word)", "open -a\(word.uppercased())", "open -gja\(word)", "x -j8\(word)"] {
                    #expect(Self.groups([.naming(text)]).contains(table.group), "\(text)")
                    #expect(Self.groups([.freeText(text)]).contains(table.group), "free text: \(text)")
                }
                for text in ["pre\(word)", "\(word)s", "-a\(word)s"] {
                    #expect(!Self.groups([.naming(text)]).contains(table.group), "\(text) holds \(word) inside a longer word")
                }
            }
        }
    }

    /// The shapes of a shell parameter expansion a word (`<w>`) is written
    /// whole in, or right after: with a default, an alternate or an
    /// assigned value, zsh's form with no name, a special parameter, a
    /// positional of two digits, nested, quoted inside or around, split by
    /// quotes, after an empty positional of any length or a closed
    /// expansion, and glued to an option cluster inside one.
    static let expansionShapes: [String] = [
        "${X:-<w>}", "${X-<w>}", "${X:+<w>}", "${X+<w>}", "${X:=<w>}", "${X=<w>}", "${:-<w>}", "${@:-<w>}", "${10:-<w>}",
        "${HOME:+<w>} x", "x ${X:-${Y:+<w>}}", "${X:-\"<w>\"}", "${X:-'<w>'}", "\"${X:+<w>}\"", "${X:+\"\"<w>}", "$1<w> x",
        "$9<w>", "$10<w>", "$12<w> x", "$123<w>", "\"$1\"<w>", "${X}<w>", "${X:--a<w>}",
    ]

    /// Shapes in which the word is part of a longer word: glued to other
    /// letters inside the expansion, and glued to a variable's name, with or
    /// without a hyphen between. (`${X:-a<w>}` is not one: `-a<w>` reads as
    /// the word glued to an option cluster.)
    static let expansionNearShapes: [String] = ["${X:-<w>s}", "${X:+pre<w>}", "${X+a<w>}", "$X<w>", "$X-<w>"]

    static func shaped(_ shape: String, _ word: String) -> String {
        shape.replacingOccurrences(of: "<w>", with: word)
    }

    /// Each word matches written whole inside a shell parameter expansion
    /// and right after an empty one, in each shape above, as a naming
    /// string and as free text; and does not match where it is part of a
    /// longer word.
    @Test func everyWordMatchesWholeInsideAParameterExpansion() {
        var checked = 0
        for table in ApprovalFloor.tables {
            for word in table.words {
                for shape in Self.expansionShapes {
                    let text: String = Self.shaped(shape, word)
                    #expect(Self.groups([.naming(text)]).contains(table.group), "\(text)")
                    #expect(Self.groups([.freeText(text)]).contains(table.group), "free text: \(text)")
                    checked += 1
                }
                for shape in Self.expansionNearShapes {
                    let text: String = Self.shaped(shape, word)
                    #expect(!Self.groups([.naming(text)]).contains(table.group), "\(text) holds \(word) inside a longer word")
                }
            }
        }
        #expect(checked >= 4 * Self.expansionShapes.count, "vacuity: \(checked) spellings")
    }

    /// Each substring matches inside a longer text, in capitals, split by
    /// an empty quote pair, a backslash or `$` and an empty quote pair, with
    /// its first byte percent-encoded, and with each of its slashes written
    /// twice or as `/./`.
    @Test func everySubstringMatchesAnywhere() {
        for table in ApprovalFloor.tables {
            for name in table.substrings {
                let head = String(name.prefix(1)), tail = String(name.dropFirst())
                var texts = ["xx\(name)yy", "XX\(name.uppercased())YY", "\(head)\"\"\(tail)", "\(head)''\(tail)", "\(head)\\\(tail)",
                             "\(head)$''\(tail)", "\(head)$\"\"\(tail)", "xx" + Self.firstBytePercentEncoded(name)]
                if name.contains("/") {
                    texts += [name.replacingOccurrences(of: "/", with: "//"), name.replacingOccurrences(of: "/", with: "/./")]
                }
                for text in texts {
                    #expect(Self.groups([.naming(text)]).contains(table.group), "\(text)")
                    #expect(Self.groups([.freeText(text)]).contains(table.group), "free text: \(text)")
                }
            }
        }
    }

    /// The readings, each once: as written, without quotes, backslashes and
    /// every `$` before a quote, either of the two percent-decoded, the one
    /// without quotes with its parameter expansions read apart, and each of
    /// those five with every run of slashes written as one and every `/./`
    /// as `/`.
    @Test func theNameScanReadsEachReadingOnce() {
        let readings = ApprovalFloor.readings(Array("a//$'b'%41".utf8)).map { String(decoding: $0, as: UTF8.self) }
        #expect(readings == ["a//$'b'%41", "a//b%41", "a//$'b'A", "a//bA", "a/$'b'%41", "a/b%41", "a/$'b'A", "a/bA"])
        #expect(ApprovalFloor.readings(Array("git status".utf8)) == [Array("git status".utf8)], "a plain text is read once")
        let expanded = ApprovalFloor.readings(Array("${X:-a}$1b".utf8)).map { String(decoding: $0, as: UTF8.self) }
        #expect(expanded == ["${X:-a}$1b", "${ : a}$ b"])
        let quoted = ApprovalFloor.readings(Array("${X:-'a'}//b".utf8)).map { String(decoding: $0, as: UTF8.self) }
        #expect(quoted == ["${X:-'a'}//b", "${X:-a}//b", "${ : a}//b", "${X:-'a'}/b", "${X:-a}/b", "${ : a}/b"])
        #expect(ApprovalFloor.quotesRemoved(Array("a$b$'c'$\"d\"\\e$".utf8)) == Array("a$bcde$".utf8))
        #expect(ApprovalFloor.slashesCollapsed(Array("a//b///c/./d/././e".utf8)) == Array("a/b/c/d/e".utf8))
        #expect(ApprovalFloor.slashesCollapsed(Array("./a/.b/c.".utf8)) == Array("./a/.b/c.".utf8), "other dots stay")
    }

    /// The expansion reading: after a `$`, a positional of any length or a
    /// name, and after `${`, a name or one special parameter, then a `-` or
    /// a `+` (with or without a `:` before it), each read as a space; every
    /// other byte as written.
    @Test func theExpansionReadingReadsEachExpansionApart() {
        let cases: [(String, String)] = [
            ("${X:-a}", "${ : a}"), ("${X-a}", "${  a}"), ("${X:+a}", "${ : a}"), ("${X+a}", "${  a}"), ("${:-a}", "${: a}"),
            ("${@:-a}", "${ : a}"), ("${--a}", "${  a}"), ("${HOME_2:+a}", "${      : a}"), ("${10-a}", "${   a}"),
            ("${X:=a}", "${ :=a}"), ("${X?a}", "${ ?a}"), ("${X}a", "${ }a"), ("$1a", "$ a"), ("$12a", "$  a"),
            ("$123a.b", "$   a.b"), ("costs $100 and $2", "costs $    and $ "), ("$1$23a", "$ $  a"),
            ("$Xa.b", "$  .b"), ("$_x/y", "$  /y"), ("${X:--a}", "${ : -a}"), ("${X:-${Y+a}}", "${ : ${  a}}"),
            ("${#X}", "${ X}"),
        ]
        for (text, apart) in cases {
            #expect(String(decoding: ApprovalFloor.expansionsApart(Array(text.utf8)), as: UTF8.self) == apart, "\(text)")
        }
        let unchanged: [String] = ["$'a'", "$\"a\"", "$(a)", "$((1+2))", "a$", "$", "${", "a-b+c", "x -a${", "git status"]
        for text in unchanged {
            #expect(ApprovalFloor.expansionsApart(Array(text.utf8)) == Array(text.utf8), "\(text)")
        }
    }

    /// The copies, each reading lowercased; then, case-folded, each reading
    /// of free text and each reading of a naming string that is not
    /// printable ASCII, except a reading whose own bytes are all ASCII: its
    /// fold is its lowercase copy, read already.
    @Test func theNameScanFoldsEachReadingOutsideASCII() {
        func copies(_ string: ApprovalFloorString) -> [String] {
            ApprovalFloor.nameCopies(string).map { String(decoding: $0, as: UTF8.self) }
        }
        #expect(copies(.naming("A%C3%9F")) == ["a%c3%9f", "a\u{DF}", "ass"])
        #expect(copies(.naming("A\u{DF}")) == ["a\u{DF}", "ass"])
        #expect(copies(.naming("A%41")) == ["a%41", "aa"])
        #expect(copies(.freeText("A%41")) == ["a%41", "aa"])
        #expect(copies(.freeText("A%C3%9F")) == ["a%c3%9f", "a\u{DF}", "ass"])
        #expect(copies(.freeText("A\u{DF}")) == ["a\u{DF}", "ass"])
        #expect(copies(.naming("A\tB")) == ["a\tb"], "ASCII that is not printable folds to its lowercase copy too")
    }

    /// Why an ASCII reading is not folded apart: for every ASCII byte, alone
    /// and in one text with all the others, the fold is the lowercase copy.
    /// Outside ASCII the fold reads more letters.
    @Test func theFoldOfAnASCIIReadingIsItsLowercaseCopy() {
        let ascii: [UInt8] = (0...0x7F).map { UInt8($0) }
        for byte in ascii {
            #expect(ApprovalFloor.folded([byte]) == ApprovalGate.lowercased([byte]), "byte \(byte)")
        }
        #expect(ApprovalFloor.folded(ascii) == ApprovalGate.lowercased(ascii))
        #expect(Self.folded("A\r\nB") == Array("a\r\nb".utf8))
        let beyond: [String] = [Self.kelvin, Self.longS, "\u{DF}", "\u{1E9E}", "\u{FB01}", "\u{FB06}"]
        for text in beyond {
            #expect(Self.folded(text) != ApprovalGate.lowercased(Array(text.utf8)), "\(text)")
        }
    }

    /// The ASCII test reads each reading's own bytes. A reading outside
    /// ASCII is folded even when its lowercase is ASCII (U+212A lowercases
    /// to `k`), and a percent-decoded reading outside ASCII is folded even
    /// when the text as written is ASCII.
    @Test func eachReadingOutsideASCIIIsFolded() {
        let k = Self.kelvin
        #expect(k.lowercased() == "k" && !ApprovalFloor.isPrintableASCII(k), "vacuity: its lowercase is ASCII, the letter is not")
        let cases: [(ApprovalFloorString, ApprovalFloorGroup)] = [
            (.freeText("\(k)eychain"), .keychain), (.naming("\(k)eychain"), .keychain),
            (.freeText("%E2%84%AAeychain"), .keychain), (.naming("%E2%84%AAeychain"), .keychain),
            (.naming("ls ~/Library/\(k)eychains"), .keychain), (.freeText("com.muratal\(k)an.napcat"), .ownNames),
        ]
        for (string, group) in cases {
            #expect(Self.groups([string]) == [group], "\(string)")
            #expect(Self.outcome([string]) == .floor(group), "\(string)")
        }
        func copies(_ string: ApprovalFloorString) -> [String] {
            ApprovalFloor.nameCopies(string).map { String(decoding: $0, as: UTF8.self) }
        }
        #expect(copies(.naming("\(k)ey")) == ["\(k)ey", "key"])
        #expect(copies(.freeText("\(k)ey")) == ["\(k)ey", "key"])
        #expect(copies(.naming("%E2%84%AAey")) == ["%e2%84%aaey", "\(k)ey", "key"])
        #expect(copies(.freeText("%E2%84%AAey")) == ["%e2%84%aaey", "\(k)ey", "key"])
    }

    /// The scan reads each distinct copy of a prompt's strings once, in the
    /// order first read, and two copies are one only when their bytes are:
    /// a precomposed letter and its decomposed spelling (one text, as Swift
    /// compares strings) are two copies, and so are two copies of one
    /// length. Checked against the plain list of every copy, with each
    /// repeat after the first left out.
    @Test func theNameScanReadsEachDistinctCopyOnceByItsBytes() {
        func distinct(_ strings: [ApprovalFloorString]) -> [String] {
            ApprovalFloor.distinctCopies(strings).map { String(decoding: $0, as: UTF8.self) }
        }
        let pairs: [(precomposed: String, decomposed: String, group: ApprovalFloorGroup)] = [
            ("keychai\u{144}", "keychain\u{301}", .keychain), ("securit\u{FD} x", "security\u{301} x", .keychain),
            ("napca\u{165}", "napcat\u{30C}", .ownNames), ("cktoo\u{13A}", "cktool\u{301}", .signingAndICloud),
        ]
        for pair in pairs {
            #expect(pair.precomposed == pair.decomposed, "vacuity: one text as Swift compares strings")
            #expect(Array(pair.precomposed.utf8) != Array(pair.decomposed.utf8), "vacuity: two byte strings")
            #expect(Self.groups([.freeText(pair.precomposed)]).isEmpty, "vacuity: the precomposed spelling names nothing")
            let precomposed: ApprovalFloorString = .freeText(pair.precomposed), decomposed: ApprovalFloorString = .freeText(pair.decomposed)
            #expect(Self.groups([precomposed, decomposed]) == [pair.group], "\(pair.decomposed)")
            #expect(Self.groups([decomposed, precomposed]) == [pair.group], "\(pair.decomposed)")
            #expect(Self.outcome([precomposed, precomposed, decomposed]) == .floor(pair.group), "\(pair.decomposed)")
            #expect(distinct([precomposed, decomposed]) == [ApprovalGate.lowercased(Array(pair.precomposed.utf8)),
                                                           ApprovalGate.lowercased(Array(pair.decomposed.utf8))].map {
                String(decoding: $0, as: UTF8.self)
            })
        }
        #expect(Self.groups([.freeText("aaaaaaaa"), .freeText("keychain")]) == [.keychain], "two copies of one length")
        #expect(distinct([.freeText("aaaaaaaa"), .freeText("keychain"), .freeText("AAAAAAAA")]) == ["aaaaaaaa", "keychain"])
        #expect(distinct([.naming("B"), .naming("A"), .naming("b"), .naming("C"), .naming("a")]) == ["b", "a", "c"], "first read")
        #expect(distinct([.freeText("A\u{DF}"), .naming("a\u{DF}")]) == ["a\u{DF}", "ass"])
        #expect(distinct([.freeText(""), .naming("")]) == [""])
        // Against the plain list: every catalogue spelling, every look-alike
        // spelling, and the pairs, each list on its own and all at once.
        var lists: [[ApprovalFloorString]] = Self.coveredSpellings.map(\.strings)
        lists += [Self.coveredSpellings.flatMap(\.strings), Self.coveredSpellings.reversed().flatMap(\.strings)]
        lists += pairs.map { pair -> [ApprovalFloorString] in
            [.freeText(pair.precomposed), .naming(pair.decomposed), .freeText(pair.decomposed), .naming(pair.precomposed)]
        }
        lists.append(["\(Self.kelvin)eychain", "%E2%84%AAeychain", "\(Self.longS)ecurity", "pa\u{DF}word", "PA\u{1E9E}WORD"].flatMap(Self.lookAlikeStrings))
        // The empty copy and every one-byte copy: the set of copies seen
        // starts empty, whatever room it is given.
        let oneByte: [ApprovalFloorString] = (0..<0x80).map { ApprovalFloorString.naming(String(Unicode.Scalar(UInt8($0)))) }
        lists += [oneByte + [.freeText("")], [.freeText("")] + oneByte.reversed()]
        for list in lists {
            var plain: [[UInt8]] = []
            for copy in list.flatMap(ApprovalFloor.nameCopies) where !plain.contains(copy) {
                plain.append(copy)
            }
            #expect(ApprovalFloor.distinctCopies(list) == plain, "\(list.count) strings")
        }
        #expect(lists.count > Self.coveredSpellings.count, "vacuity: \(lists.count) lists")
    }

    /// The outcome names the first group in group order, whichever string
    /// names it and however often a copy repeats: strings that name the
    /// groups in the reverse of that order, once and twice over, in the
    /// floor and in the gate (a connector's tool name naming a later group
    /// than its argument).
    @Test func theFirstGroupIsInGroupOrderWhicheverStringNamesIt() {
        let reversed: [ApprovalFloorString] = [
            .freeText("cktool"), .naming(".mcp.json"), .freeText("keychain"), .naming("third_party/smc"), .freeText("disablesleep"),
            .naming("napcat"), .freeText("AbCdEf12"),
        ]
        #expect(Self.groups(reversed) == ApprovalFloorGroup.allCases)
        #expect(Self.groups(reversed + reversed) == ApprovalFloorGroup.allCases)
        for count in 1...reversed.count {
            let head: [ApprovalFloorString] = Array(reversed.prefix(count))
            let first: ApprovalFloorGroup = ApprovalFloorGroup.allCases[reversed.count - count]
            #expect(Self.outcome(head + head) == .floor(first), "\(count) strings")
        }
        let kept = ApprovalGate.classify(toolName: "mcp__cktool__save", inputPreview: "{\"text\":\"napcat\"}", topic: .absent, policy: .listedOnly)
        #expect(kept == .suppress(.floor(.ownNames)))
        #expect(ApprovalGate.classify(toolName: "mcp__cktool__save", inputPreview: "{\"text\":\"note\"}", topic: .absent, policy: .listedOnly)
            == .suppress(.floor(.signingAndICloud)), "vacuity: the tool name alone names the later group")
    }

    /// The split: every byte that is not an ASCII letter, digit, `_`, `.`,
    /// `+` or `-` ends a piece.
    @Test func thePiecesSplitOnEveryOtherByte() {
        let separators = [" ", "/", "\\", "'", "\"", "=", ":", ";", "(", ")", "@", ",", "|", "&", "$", "`", "*", "?", "[", "]",
                          "{", "}", "<", ">", "!", "#", "~", "^", "%", "\t", "\n", "\u{0}", "\u{7F}", "\u{E9}"]
        for separator in separators {
            let text = "x\(separator)security\(separator)y"
            #expect(ApprovalFloor.pieces(Array(text.utf8)).contains { $0.elementsEqual("security".utf8) }, "split on \(separator.debugDescription)")
            #expect(Self.groups([.freeText(text)]).contains(.keychain), "\(text.debugDescription)")
        }
        for joiner in ["_", ".", "+", "-"] {
            #expect(ApprovalFloor.pieces(Array("a\(joiner)b".utf8)).count == 1, "one piece")
        }
        #expect(ApprovalFloor.pieces(Array("a/b c=d:e;f(g'h\"i\\j@k,l\tm\nn".utf8)).count == 14)
    }

    // MARK: - Over-match controls

    /// Ordinary prompts and text match nothing: the gate's own listed
    /// commands, everyday paths and text, a folder whose name holds the
    /// app's name inside a longer word, longer words that hold a word name
    /// (inside a parameter expansion too), everyday options, variables and
    /// expansions, percent signs and slashes, other connectors' tools, and
    /// percent-encoded letters of other scripts.
    @Test func ordinaryTextMatchesNothing() {
        var controls: [ApprovalFloorString] = ApprovalGate.bashCommands.map { .naming($0) }
        controls += [
            .naming("ls -la /Users/someone/Documents/NapCatalog"),
            .naming("/Users/someone/Pictures/snapcat/napcats-2024.png"),
            .naming("git commit -m 'Explain insecurity and cybersecurity'"),
            .naming("cat securityreview.txt securities.csv"),
            .naming("echo Claudette Claudia preclaude"),
            .naming("/Users/someone/project/README.md"),
            .naming("https://example.com/docs/getting-started"),
            .naming("Bash"), .naming("Write"), .naming("mcp__github__create_issue"),
            .freeText("Hello, world. Notes on insecurity and cybersecurity."),
            .freeText("Find the release notes for version 1.5"),
            .freeText("Gr\u{FC}\u{DF}e aus K\u{F6}ln, \u{17F}ch\u{F6}n, \u{41F}\u{440}\u{438}\u{432}\u{435}\u{442}, \u{4E16}\u{754C}"),
            .freeText("{\"command\":\"git status\"}"),
            .naming("ls -la --color=auto src//lib/./util"), .naming("grep -rn -e pattern -f file.txt ."),
            .naming("tar -xzf archive.tar.gz -C /tmp/out"), .naming("echo $HOME $PATH ${USER}"),
            .naming("curl -sS https://example.com/a%20b/c%2Fd?q=100%25"), .naming("rg -isecurityx"), .naming("make -j8 -Ccore"),
            .naming("swift build -c release -Xswiftc -O"), .naming("printf '%s\\n' \"$x\""), .naming("cc -lclaudex"),
            .naming("open -a Safari https://example.com"), .naming("git log -n5 --oneline"), .naming("cat a//b/./c.txt"),
            .freeText("price is $5, 100% sure; see a//b and ./c"),
            .freeText("Stra\u{DF}e und Fu\u{DF}ball, \u{FB01}ne \u{FB06}yle"),
            .naming("mcp__plugin_github_github__create_issue"), .naming("mcp__claude_ai_Notion__search"),
            .naming("https://example.invalid/wiki/K%C3%B6ln"), .naming("https://example.invalid/Stra%C3%9Fe"),
            .naming("git log --format='%h %ad %s'"), .naming("curl 'https://example.invalid/a%0Ab'"),
            .naming("https://example.invalid/?q=%E2%9C%93"), .naming("https://example.invalid/?q=%E4%B8%96%E7%95%8C"),
            .naming("ls -security"), .naming("rg --security"), .naming("npm audit --security"),
            .naming("chrome --disable-web-security"), .naming("clang -Wformat-security -c x.c"), .naming("x -a-security"),
            .naming("docker run --security-opt seccomp=unconfined x"), .naming("tar -xfclaude.tar"), .naming("open -aSafari https://example.com"),
            .naming("echo ${X:-napcats} ${Y+claudette} ${Z:-securityx}"), .naming("echo $Xclaude $X-security ${X:-pre-claude}"),
            .naming("cd ${HOME:-/tmp} && ls ${X:-build}/out"), .freeText("echo \"${name:-world}\" $1 ${count+1}"),
            .freeText("It costs $100 and $2 more."), .naming("echo $12a $10 $123"),
        ]
        for control in controls {
            #expect(Self.groups([control]).isEmpty, "\(control)")
            #expect(Self.outcome([control]) == .noMatch, "\(control)")
        }
        #expect(Self.outcome(controls) == .noMatch, "all of them at once")
    }

    // MARK: - The alert topic

    @Test func theTopicIsMatchedAsWrittenUnquotedAndPercentDecoded() {
        let other = ApprovalFloorTopic.value(Array("ZzJjKk99".utf8))
        let caught = ["https://ntfy.sh/ZzJjKk99", "Zz\"Jj\"Kk99", "Zz'Jj'Kk99", "Zz\\JjKk99", "Zz$'Jj'Kk99", "%5AzJjKk99",
                      "Zz%4ajKk99", "Zz%4AjKk99", "%5A%7A%4A%6A%4B%6B%39%39", "%5Az''JjKk99", "%5A\"zJj\"Kk99", "Zz\\%4AjKk99",
                      "%5'A'zJjKk99", "%\\5AzJjKk99", "Zz$'%4A'jKk99"]
        for text in caught {
            #expect(Self.groups([.naming(text)], topic: other) == [.alertTopic], "\(text)")
            #expect(Self.groups([.freeText(text)], topic: other) == [.alertTopic], "free text: \(text)")
        }
        // Percent signs without two hex digits stay as they are.
        #expect(ApprovalFloor.percentDecoded(Array("100%".utf8)) == Array("100%".utf8))
        #expect(ApprovalFloor.percentDecoded(Array("%4".utf8)) == Array("%4".utf8))
        #expect(ApprovalFloor.percentDecoded(Array("%zz%41".utf8)) == Array("%zzA".utf8))
        #expect(ApprovalFloor.percentDecoded(Array("%41%".utf8)) == Array("A%".utf8))
    }

    /// No topic set matches nothing; a topic that exists but could not be
    /// read, or is empty, keeps every prompt, whatever it holds.
    @Test func aTopicThatCannotBeReadKeepsEveryPrompt() {
        let text: [ApprovalFloorString] = [.naming("curl -d hi https://ntfy.sh/AbCdEf12")]
        #expect(Self.outcome(text, topic: .absent) == .noMatch)
        #expect(Self.outcome(text, topic: .value([])) == .unreadable(.topic), "an empty topic cannot be checked for")
        #expect(Self.outcome([], topic: .value([])) == .unreadable(.topic))
        #expect(Self.outcome([.naming("security")], topic: .value([])) == .unreadable(.topic), "before any name")
        #expect(Self.outcome(text, topic: .unreadable) == .unreadable(.topic))
        #expect(Self.outcome([], topic: .unreadable) == .unreadable(.topic))
        #expect(Self.outcome([.naming("git status")], topic: .unreadable) == .unreadable(.topic))
        #expect(Self.outcome([.naming("security")], topic: .unreadable) == .unreadable(.topic), "before any name")
        #expect(Self.outcome([], topic: Self.topicValue) == .noMatch)
    }

    // MARK: - The outcome

    /// The order: an unreadable topic, then the first matching group, then
    /// a naming string outside printable ASCII (a URL as well), then no
    /// match.
    @Test func theOutcomeOrder() {
        #expect(Self.outcome([.freeText("AbCdEf12 security")]) == .floor(.alertTopic))
        #expect(Self.groups([.freeText("AbCdEf12 security napcat")]) == [.alertTopic, .ownNames, .keychain])
        #expect(Self.outcome([.naming("ls \(Self.kelvin)"), .naming("security")]) == .floor(.keychain), "a name before ASCII")
        #expect(Self.outcome([.naming("ls \(Self.kelvin)")]) == .unreadable(.notPrintableASCII))
        #expect(Self.outcome([.freeText("ls \(Self.kelvin)")]) == .noMatch, "free text may hold any script")
        for control in ["git\tstatus", "git status\n", "git\u{7F}", "caf\u{E9}", "\u{0}", "https://example.invalid/caf\u{E9}",
                        "file:///Users/someone/\u{4E16}\u{754C}.txt", "https://example.invalid/a\nb"] {
            #expect(Self.outcome([.naming(control)]) == .unreadable(.notPrintableASCII), "\(control.debugDescription)")
        }
        #expect(Self.outcome([.naming(" ~")]) == .noMatch, "space to tilde is printable")
        #expect(Self.outcome([]) == .noMatch)
        // Every group is reachable on its own.
        let alone: [ApprovalFloorGroup: String] = [
            .alertTopic: "AbCdEf12", .ownNames: "napcat", .privilegedFootprint: "disablesleep", .sourceTree: "third_party/smc",
            .keychain: "keychain", .claudeCodeHelpers: ".mcp.json", .signingAndICloud: "cktool",
        ]
        #expect(Set(alone.keys) == Set(ApprovalFloorGroup.allCases))
        for (group, text) in alone {
            #expect(Self.groups([.naming(text)]) == [group], "\(group)")
        }
    }

    /// The outcome can carry no text: its cases hold the two closed code
    /// enums, which hold no value at all, and its size is a code's, not a
    /// string's.
    @Test func theOutcomeCarriesClosedCodesOnly() throws {
        #expect(MemoryLayout<ApprovalFloorOutcome>.size <= 2, "a string member would make it at least 16 bytes")
        #expect(MemoryLayout<ApprovalFloorGroup>.size == 1)
        #expect(MemoryLayout<ApprovalFloorUnreadable>.size == 1)
        let code = try WireContractTests.wireCode(Self.floorFile)
        #expect(Self.caseLines(of: "public enum ApprovalFloorOutcome", in: code)
            == ["case noMatch", "case floor(ApprovalFloorGroup)", "case unreadable(ApprovalFloorUnreadable)"])
        for codes in ["public enum ApprovalFloorGroup", "public enum ApprovalFloorUnreadable"] {
            let lines = Self.caseLines(of: codes, in: code)
            #expect(!lines.isEmpty && lines.allSatisfy { !$0.contains("(") }, "\(codes): \(lines)")
        }
        #expect(ApprovalFloorGroup.allCases.map(\.rawValue) == ["alertTopic", "ownNames", "privilegedFootprint", "sourceTree",
                                                                "keychain", "claudeCodeHelpers", "signingAndICloud"])
        #expect(ApprovalFloorUnreadable.allCases.map(\.rawValue) == ["topic", "notPrintableASCII"])
        // The reader can fail: a planted text member is seen.
        let planted = code.replacingOccurrences(of: "case floor(ApprovalFloorGroup)", with: "case floor(ApprovalFloorGroup, String)")
        #expect(planted != code && Self.caseLines(of: "public enum ApprovalFloorOutcome", in: planted).contains("case floor(ApprovalFloorGroup, String)"))
    }

    static let floorFile = "ApprovalFloor.swift"

    /// The trimmed `case` lines of the enum declared by `head`, up to its
    /// closing brace at the start of a line.
    static func caseLines(of head: String, in code: String) -> [String] {
        guard let start = code.range(of: head + ":") ?? code.range(of: head + " ") else { return [] }
        let body = code[start.upperBound...]
        let end = body.range(of: "\n}")?.lowerBound ?? body.endIndex
        return body[..<end].split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("case ") }
    }

    // MARK: - The tables

    /// One table per group but the topic's, in group order, with these
    /// words; every name lowercase printable ASCII, free of `//`, of `/./`
    /// and of every I/O token the wire's purity scan reads; every word made
    /// of piece bytes only (so it can match a piece); no name twice; and no
    /// table empty.
    @Test func theTablesAreWellFormed() {
        #expect(ApprovalFloor.tables.map(\.group) == ApprovalFloorGroup.allCases.filter { $0 != .alertTopic })
        #expect(ApprovalFloor.tables.map(\.words) == [["napcat"], [], [], ["security"], ["claude", "claude-code"], []])
        var seen: Set<String> = []
        for table in ApprovalFloor.tables {
            #expect(!(table.words + table.substrings).isEmpty, "\(table.group) has names")
            for name in table.words + table.substrings {
                #expect(!name.isEmpty && name == name.lowercased() && ApprovalFloor.isPrintableASCII(name), "\(name)")
                #expect(!name.contains("//") && !name.contains("/./"), "\(name)")
                for token in WireContractTests.ioTokens {
                    #expect(!name.contains(token), "'\(token)' in \(name)")
                }
                #expect(seen.insert(name).inserted, "\(name) is listed twice")
            }
            for word in table.words {
                #expect(word.utf8.allSatisfy(ApprovalFloor.isPieceByte), "\(word) can match a piece")
            }
        }
    }

    /// Each table's names are read as the bytes built with it, its own and
    /// in its order; and each name, as a copy of its own, matches its own
    /// table, and a table that holds no name of it matches nothing.
    @Test func eachTableReadsTheBytesOfItsOwnNames() {
        for table in ApprovalFloor.tables {
            #expect(table.wordBytes == table.words.map { Array($0.utf8) }, "\(table.group)")
            #expect(table.substringBytes == table.substrings.map { Array($0.utf8) }, "\(table.group)")
        }
        let tables: [ApprovalFloor.Table] = ApprovalFloor.tables
        for table in tables {
            for name in table.words + table.substrings {
                let copy: [UInt8] = Array(name.utf8)
                #expect(ApprovalFloor.matches(table, copy), "\(name) in \(table.group)")
                for other in tables where other.group != table.group {
                    let holds: Bool = (other.words + other.substrings).contains { name.contains($0) }
                    if !holds { #expect(!ApprovalFloor.matches(other, copy), "\(name) in \(other.group)") }
                }
            }
        }
    }

    /// The group of each name, as the tables list it, and whether it is a
    /// word or a substring.
    static func listing(_ name: String) -> (group: ApprovalFloorGroup, word: Bool)? {
        for table in ApprovalFloor.tables {
            if table.words.contains(name) { return (table.group, true) }
            if table.substrings.contains(name) { return (table.group, false) }
        }
        return nil
    }

    static var allNames: Set<String> { Set(ApprovalFloor.tables.flatMap { $0.words + $0.substrings }) }

    // MARK: - Parity with the definitions they mirror

    enum Relation: Sendable {
        /// The definition, lowercased, is the name.
        case equal
        /// The definition, lowercased, starts with the name.
        case prefix
        /// The definition, lowercased, holds the name.
        case contains
        /// The definition, lowercased, is the name, `-v` and a version.
        case versioned
    }

    struct Parity {
        let name: String
        let group: ApprovalFloorGroup
        let relation: Relation
        let definitions: [String]
        let source: String
    }

    static func holds(_ relation: Relation, _ name: String, _ definition: String) -> Bool {
        let lower = definition.lowercased()
        switch relation {
        case .equal: return lower == name
        case .prefix: return lower.hasPrefix(name)
        case .contains: return lower.contains(name)
        case .versioned:
            guard lower.hasPrefix(name + "-v") else { return false }
            let version = lower.dropFirst(name.count + 2)
            return !version.isEmpty && version.allSatisfy(\.isNumber)
        }
    }

    static func repoFile(_ path: String) throws -> String {
        try String(contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent(path), encoding: .utf8)
    }

    static func plistString(_ path: String, _ key: String) -> String {
        let url = LidGuardStructureTests.repoRoot().appendingPathComponent(path)
        return (NSDictionary(contentsOf: url)?[key] as? String) ?? ""
    }

    /// The `name` of a JSON manifest ("" if absent).
    static func manifestName(_ path: String) throws -> String {
        let read: Any = try JSONSerialization.jsonObject(with: Data(try repoFile(path).utf8))
        return (read as? [String: Any])?["name"] as? String ?? ""
    }

    /// A shell script's `NAME="value"` line, read as written ("" if absent).
    static func shellValue(_ name: String, _ script: String) -> String {
        for line in script.split(separator: "\n") where line.hasPrefix(name + "=\"") {
            return String(line.dropFirst(name.count + 2).prefix { $0 != "\"" })
        }
        return ""
    }

    /// A Makefile's `NAME := value` line ("" if absent).
    static func makeValue(_ name: String, _ makefile: String) -> String {
        for line in makefile.split(separator: "\n") where line.hasPrefix(name + " ") || line.hasPrefix(name + ":") {
            let parts = line.components(separatedBy: ":=")
            if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == name {
                return parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return ""
    }

    /// The string literal that follows `marker` in `text`, read as written
    /// ("" if absent).
    static func literal(after marker: String, in text: String) -> String {
        guard let range = text.range(of: marker) else { return "" }
        return String(text[range.upperBound...].prefix { $0 != "\"" })
    }

    /// The Security identifiers NapCat's keychain store uses, read from its
    /// source (the item calls and the `kSec` keys).
    static func keychainIdentifiers() throws -> [String] {
        let text = try repoFile("Sources/NapCat/KeychainTopicStore.swift")
        let pattern = try NSRegularExpression(pattern: "(?<![A-Za-z0-9_])k?Sec[A-Z][A-Za-z0-9_]*")
        let whole = NSRange(text.startIndex..., in: text)
        return Array(Set(pattern.matches(in: text, range: whole).compactMap { Range($0.range, in: text).map { String(text[$0]) } })).sorted()
    }

    /// Each name with a definition elsewhere in the repository: the four
    /// Mac targets' constants (for the watchdog, the two literals its
    /// controller spells), and where a value lives only in a script, the
    /// Makefile, the manifest or a property list, there.
    static func parities() throws -> [Parity] {
        let makefile = try repoFile("Makefile"), manifest = try repoFile("Package.swift")
        let setup = try repoFile("scripts/setup.sh"), uninstall = try repoFile("scripts/uninstall.sh")
        let installChannel = try repoFile("scripts/install-channel.sh"), uninstallChannel = try repoFile("scripts/uninstall-channel.sh")
        let installPlugin = try repoFile("scripts/install-claude-plugin.sh"), uninstallPlugin = try repoFile("scripts/uninstall-claude-plugin.sh")
        let identifiers = try keychainIdentifiers()
        let watchdog = try repoFile("Sources/NapCat/WatchdogController.swift")
        let executable = manifest.components(separatedBy: ".executable(name: \"").dropFirst().first.map { String($0.prefix { $0 != "\"" }) } ?? ""
        // The manifest's second executable: the reply link's helper.
        let linkExecutable = manifest.components(separatedBy: ".executable(name: \"").dropFirst(2).first.map { String($0.prefix { $0 != "\"" }) } ?? ""
        let fileName = { (path: String) in String(path.split(separator: "/").last ?? "") }
        let smc: [String] = PrivilegedCommand.allCases.map(\.executablePath).filter { $0.hasSuffix("/smc") }
        let sleep: [String] = [PrivilegedCommand.stayAwakeOn, .stayAwakeOff].map { $0.argv.joined(separator: " ") }
        let receipt = { (script: String) in String(shellValue("RECEIPT", script).split(separator: "/").last ?? "") }
        return [
            Parity(name: "napcat", group: .ownNames, relation: .equal,
                   definitions: [ApprovalChannel.serverName, ChannelPolicy.pluginName, ChannelPolicy.marketplaceName,
                                 shellValue("SERVER_NAME", installChannel), shellValue("SERVER_NAME", uninstallChannel),
                                 makeValue("APP_NAME", makefile)],
                   source: "the channel's server, plugin and marketplace names, the scripts' server name, the app's name"),
            Parity(name: "com.muratalkan.napcat", group: .ownNames, relation: .equal,
                   definitions: [KeychainItemName.ntfyTopic.service, KeychainItemName.pairedPhone.service,
                                 plistString("Resources/Info.plist", "CFBundleIdentifier"), shellValue("DEFAULTS_DOMAIN", uninstall),
                                 shellValue("KEYCHAIN_SERVICE", uninstall), shellValue("PAIRED_KEY_SERVICE", uninstall),
                                 shellValue("BUNDLE_IDENTIFIER", installChannel)],
                   source: "the keychain service, the bundle ID, the defaults domain"),
            Parity(name: "com.muratalkan.napcat", group: .ownNames, relation: .contains,
                   definitions: [AlertWire.containerIdentifier, makeValue("CHANNEL_IDENTIFIER", makefile), makeValue("LINK_IDENTIFIER", makefile),
                                 plistString("Resources/NapCat.entitlements", "com.apple.application-identifier")],
                   source: "the iCloud container, the two helpers' identifiers, the application identifier"),
            Parity(name: "ntfy-topic", group: .ownNames, relation: .equal,
                   definitions: [KeychainItemName.ntfyTopic.account, shellValue("KEYCHAIN_ACCOUNT", uninstall)],
                   source: "the topic's keychain account"),
            Parity(name: "lidguardntfy", group: .ownNames, relation: .prefix,
                   definitions: [DefaultsKey.lidGuardNtfyServer, RetiredDefaultsKey.lidGuardNtfyTopic],
                   source: "the alert server key and the retired topic key"),
            Parity(name: "paired-iphone", group: .ownNames, relation: .prefix,
                   definitions: [KeychainItemName.pairedPhone.account, shellValue("PAIRED_KEY_ACCOUNT", uninstall),
                                 KeychainItemName.pairingV2.account],
                   source: "the paired key's keychain account and the pairing item's"),
            Parity(name: "napcat ntfy topic", group: .ownNames, relation: .equal, definitions: [KeychainTopicStore.itemLabel],
                   source: "the topic item's label"),
            Parity(name: "napcat paired iphone key", group: .ownNames, relation: .equal,
                   definitions: [KeychainTopicStore.pairedPhoneItemLabel], source: "the paired key item's label"),
            Parity(name: "napcat paired iphone key", group: .ownNames, relation: .prefix,
                   definitions: [KeychainTopicStore.pairingV2ItemLabel], source: "the pairing item's label"),
            Parity(name: "napcat-channel", group: .ownNames, relation: .equal, definitions: [makeValue("CHANNEL", makefile), executable],
                   source: "the helper's product and bundled name"),
            Parity(name: "napcat-channel", group: .ownNames, relation: .prefix, definitions: [ApprovalChannel.serverVersionStampPrefix],
                   source: "the helper's version stamp"),
            Parity(name: "napcat-link", group: .ownNames, relation: .equal,
                   definitions: [makeValue("LINK", makefile), linkExecutable, fileName(LinkPaths.helper)],
                   source: "the reply link helper's bundled name, its product and the one place it runs from"),
            Parity(name: "napcat-link", group: .ownNames, relation: .prefix, definitions: [receipt(installPlugin), receipt(uninstallPlugin)],
                   source: "the reply plugin's receipt"),
            Parity(name: "napcat-app", group: .ownNames, relation: .equal,
                   definitions: [try manifestName("Resources/claude/.claude-plugin/marketplace.json")],
                   source: "the marketplace NapCat's Claude Code plugin comes in, as its manifest names it"),
            Parity(name: "napcat.app", group: .ownNames, relation: .equal, definitions: [makeValue("APP_NAME", makefile) + ".app"],
                   source: "the app bundle's name"),
            Parity(name: "support/napcat", group: .ownNames, relation: .contains,
                   definitions: [SeamPaths.directoryRelativePath, ClaudeBusyConstants.markerDirRelativePath,
                                 shellValue("APPROVALS_DIR", installChannel), shellValue("APPROVALS_DIR", uninstallChannel)],
                   source: "the seam's and the busy marker's folders"),
            Parity(name: "seam.sock", group: .ownNames, relation: .equal, definitions: [SeamPaths.socketName], source: "the seam socket"),
            Parity(name: "replies.sock", group: .ownNames, relation: .equal, definitions: [ReplyLinkPaths.socketName],
                   source: "the reply link's socket"),
            Parity(name: "channel-registration", group: .ownNames, relation: .equal,
                   definitions: [receipt(installChannel), receipt(uninstallChannel)], source: "the channel receipt"),
            Parity(name: "remoteapprovals", group: .ownNames, relation: .prefix,
                   definitions: [DefaultsKey.remoteApprovalsAnswersEnabled, RetiredDefaultsKey.remoteApprovalsEnabled,
                                 RetiredDefaultsKey.remoteApprovalsSendingEnabled, DefaultsKey.remoteApprovalsUnpairOutstanding],
                   source: "the remote approvals switch's key, its retired keys and the outstanding-Unpair record's copy"),
            Parity(name: "pairingrecordtodelete", group: .ownNames, relation: .equal, definitions: [DefaultsKey.pairingRecordToDelete],
                   source: "the pairing clean-up key"),
            Parity(name: "napcat-watchdog", group: .ownNames, relation: .equal,
                   definitions: [literal(after: "forResource: \"", in: watchdog), literal(after: "command.contains(\"", in: watchdog)],
                   source: "the watchdog's script and the process it reaps"),
            Parity(name: "napcat-approvals", group: .ownNames, relation: .versioned, definitions: [ApprovalWire.zoneName],
                   source: "the record zone"),
            Parity(name: "napcat-prompt-created", group: .ownNames, relation: .versioned, definitions: [ApprovalWire.promptSubscriptionID],
                   source: "the prompt subscription"),
            Parity(name: "napcat-alert-created", group: .ownNames, relation: .versioned, definitions: [AlertWire.subscriptionID],
                   source: "the alert subscription"),
            Parity(name: "napcat-forwarding", group: .ownNames, relation: .versioned, definitions: [ApprovalForwardingPolicy.header],
                   source: "the forwarding policy's header"),
            Parity(name: "napcat-decision", group: .ownNames, relation: .versioned, definitions: [ApprovalSigning.decisionDomain],
                   source: "the decision domain"),
            Parity(name: "napcat-shown", group: .ownNames, relation: .versioned, definitions: [ApprovalSigning.shownDomain],
                   source: "the shown-copy domain"),
            Parity(name: "napcat-pair", group: .ownNames, relation: .versioned, definitions: [ApprovalSigning.pairDomain],
                   source: "the pairing domain"),
            Parity(name: "napcat-pair", group: .ownNames, relation: .prefix,
                   definitions: [ApprovalSigning.pairConfirmDomain, ApprovalSigning.pairProofDomain, ApprovalSigning.pairNameLabel],
                   source: "the pairing response's domains and name label"),
            Parity(name: "napcat-pair", group: .ownNames, relation: .prefix, definitions: PairingV2.domains,
                   source: "pairing v2's domains"),
            Parity(name: "napcat-pair", group: .ownNames, relation: .prefix,
                   definitions: [UnpairRecordFile.liveMarkerName, PairingLiveMarker.header, PairingLiveMarker.earlierHeader,
                                 PairedKeyStore.header],
                   source: "the pairing's live marker's file, its first line and its earlier one, and the pairing item's first line"),
            Parity(name: "napcat-offer", group: .ownNames, relation: .versioned, definitions: [ReplySigning.offerDomain],
                   source: "the offer domain"),
            Parity(name: "napcat-offer", group: .ownNames, relation: .prefix, definitions: [ReplySigning.offerShownDomain],
                   source: "the offer's shown-copy domain"),
            Parity(name: "napcat-offer", group: .ownNames, relation: .prefix, definitions: [ReplyWire.offerSubscriptionID],
                   source: "the offer subscription"),
            Parity(name: "napcat-reply", group: .ownNames, relation: .versioned, definitions: [ReplySigning.replyDomain],
                   source: "the reply domain"),
            Parity(name: "napcat-reply", group: .ownNames, relation: .prefix, definitions: [fileName(LinkPaths.armedFileRelativePath)],
                   source: "the file whose presence arms replies"),
            Parity(name: "napcat-status", group: .ownNames, relation: .versioned, definitions: [ReplySigning.statusDomain],
                   source: "the status domain"),
            Parity(name: "mcp__napcat", group: .ownNames, relation: .equal, definitions: [ApprovalGate.mcpPrefix + ApprovalChannel.serverName],
                   source: "the tool-name prefix of NapCat's connector"),
            Parity(name: "mcp__plugin_napcat", group: .ownNames, relation: .equal,
                   definitions: [ApprovalGate.mcpPrefix + "plugin_" + ChannelPolicy.pluginName],
                   source: "the tool-name prefix of NapCat's connector as a plugin's"),
            Parity(name: "usr/local/napcat", group: .privilegedFootprint, relation: .contains,
                   definitions: smc + [shellValue("SMC_DIR", setup), shellValue("SMC_DIR", uninstall)], source: "the root helper's folder"),
            Parity(name: "disablesleep", group: .privilegedFootprint, relation: .contains, definitions: sleep,
                   source: "the stay-awake commands"),
            Parity(name: "sudoers", group: .privilegedFootprint, relation: .contains,
                   definitions: [shellValue("SUDOERS_FILE", setup), shellValue("SUDOERS_FILE", uninstall)], source: "the sudoers file"),
            Parity(name: "com.napcat.failsafe", group: .privilegedFootprint, relation: .equal,
                   definitions: [shellValue("AGENT_LABEL", setup), shellValue("AGENT_LABEL", uninstall)], source: "the failsafe login item"),
            Parity(name: "napcat-busy-hook", group: .privilegedFootprint, relation: .contains,
                   definitions: [ClaudeBusyConstants.installedHookRelativePath], source: "the installed busy hook"),
            Parity(name: "secitem", group: .keychain, relation: .prefix, definitions: identifiers.filter { $0.hasPrefix("Sec") },
                   source: "the item calls of NapCat's keychain store"),
            Parity(name: "ksec", group: .keychain, relation: .prefix, definitions: identifiers.filter { $0.hasPrefix("kSec") },
                   source: "the keys of NapCat's keychain store"),
            Parity(name: "generic-password", group: .keychain, relation: .contains,
                   definitions: uninstall.split(separator: "\n").map(String.init).filter { $0.contains("/usr/bin/security ") },
                   source: "the uninstall script's keychain commands"),
            Parity(name: "claude-code", group: .claudeCodeHelpers, relation: .equal, definitions: ApprovalChannel.confirmedClients.map(\.name),
                   source: "the Claude Code client names the channel server confirms"),
            Parity(name: "managed-settings", group: .claudeCodeHelpers, relation: .prefix,
                   definitions: [ChannelPolicyProbe.settingsFileName, ChannelPolicyProbe.dropInDirectoryName],
                   source: "the managed settings file and folder the probe reads"),
            Parity(name: "application support/claudecode", group: .claudeCodeHelpers, relation: .contains,
                   definitions: [ChannelPolicyProbe.systemDirectory], source: "the managed settings' system folder"),
            Parity(name: "codesign", group: .signingAndICloud, relation: .prefix, definitions: [makeValue("CODESIGN", makefile)],
                   source: "the Makefile's signing command"),
            Parity(name: "hjsc985877", group: .signingAndICloud, relation: .equal,
                   definitions: [shellValue("TEAM_IDENTIFIER", installChannel), shellValue("TEAM_IDENTIFIER", installPlugin),
                                 plistString("Resources/NapCat.entitlements", "com.apple.developer.team-identifier")],
                   source: "the signing team"),
            Parity(name: "provisionprofile", group: .signingAndICloud, relation: .contains,
                   definitions: makefile.split(separator: "\n").map(String.init).filter { $0.hasPrefix("\t") && $0.contains("Contents/embedded.") },
                   source: "the profile the Makefile installs"),
        ]
    }

    /// Each mirrored name is in its group's table, and matches each of its
    /// definitions as stated; the floor then catches each definition in
    /// that group.
    @Test func eachMirroredNameMatchesItsDefinitions() throws {
        for parity in try Self.parities() {
            #expect(Self.listing(parity.name)?.group == parity.group, "\(parity.name) is listed in \(parity.group)")
            #expect(!parity.definitions.isEmpty, "\(parity.name): \(parity.source) were read")
            for definition in parity.definitions {
                #expect(!definition.isEmpty, "\(parity.name): \(parity.source) — an empty definition")
                #expect(Self.holds(parity.relation, parity.name, definition), "\(parity.name) vs \(definition) (\(parity.source))")
                #expect(Self.groups([.naming(definition)]).contains(parity.group), "\(definition) is caught")
            }
        }
    }

    // MARK: - The reply link's socket name

    /// The file that defines the reply link's socket name, by path, and its
    /// code: one declaration (comments and blank lines left out).
    static let socketNamePath = "Sources/NapCatWire/ReplyLinkPaths.swift"
    static let socketNameCode = ["public enum ReplyLinkPaths {", "public static let socketName = \"replies.sock\"", "}"]

    /// The trimmed lines of `text` that hold code.
    static func codeLines(_ text: String) -> [String] {
        LidGuardStructureTests.codeOnly(text).split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The lines of the four Mac targets that spell the name, by path, as
    /// written (trimmed), with how many: the constant's and the floor
    /// table's.
    static let socketNameLines: [String: [String: Int]] = [
        socketNamePath: ["public static let socketName = \"replies.sock\"": 1],
        "Sources/NapCatWire/" + floorFile: [
            "\"seam.sock\", \"replies.sock\", \"channel-registration\", \"remoteapprovals\", \"pairingrecordtodelete\", \"napcat-watchdog\",": 1],
    ]

    /// Every line of `sources` (named as `pathSources` names them) that
    /// spells the name, in any letter case, comments included, against
    /// `socketNameLines`.
    static func socketNameFailures(_ sources: ApprovalChannelStructureTests.Sources) -> [String] {
        var found: [String: [String: Int]] = [:]
        for (file, text) in sources {
            for line in text.split(whereSeparator: \.isNewline) where line.lowercased().contains("replies.sock") {
                found[file, default: [:]][line.trimmingCharacters(in: .whitespaces), default: 0] += 1
            }
        }
        let files: [String] = Set(found.keys).union(socketNameLines.keys).sorted()
        return files.filter { found[$0] != socketNameLines[$0] }
            .map { "the reply link's socket name stands on its two pinned lines alone: \(found[$0] ?? [:]) in \($0)" }
    }

    /// The reply link's socket name has one definition, in the wire target,
    /// and one floor line: the constant's file holds its one declaration
    /// and resolves no home; the floor holds the name once, as an own name,
    /// right after the seam's socket; and the literal stands on two lines
    /// of the four Mac targets, the constant's and the floor table's, and
    /// on no other, in any letter case, comments included.
    @Test func theReplyLinksSocketNameHasOneDefinitionAndOneFloorLine() throws {
        #expect(ReplyLinkPaths.socketName == "replies.sock")
        let file: String = try Self.repoFile(Self.socketNamePath)
        #expect(Self.codeLines(file) == Self.socketNameCode, "\(Self.socketNamePath) holds \(Self.codeLines(file))")
        for extra in ["    public static let directoryRelativePath = \"x\"\n", "    public static func socketPath(home: String) -> String { home }\n"] {
            let grown: String = file.replacingOccurrences(of: "{\n", with: "{\n" + extra)
            #expect(grown != file && Self.codeLines(grown) != Self.socketNameCode, "canary '\(extra)' must be caught")
        }
        let own: [String] = ApprovalFloor.ownNames.substrings
        let seam: Int = try #require(own.firstIndex(of: SeamPaths.socketName), "the seam's socket is an own name")
        let reply: [Int] = own.indices.filter { own[$0] == "replies.sock" }
        #expect(reply == [seam + 1], "the reply link's socket follows the seam's, once: \(own)")
        #expect(Self.listing("replies.sock")?.group == .ownNames)

        let sources: ApprovalChannelStructureTests.Sources = try ApprovalChannelStructureTests.pathSources { $0 }
        let floorPath: String = "Sources/NapCatWire/" + Self.floorFile
        #expect(Self.socketNameFailures(sources).isEmpty, "\(Self.socketNameFailures(sources))")
        #expect(sources.contains { $0.name == Self.socketNamePath } && sources.contains { $0.name == floorPath },
                "vacuity: both files are read, by path")
        // The lock can fail: a third line anywhere, a namesake file, a
        // comment, another letter case and the floor's line changed are each
        // seen.
        let named: String = "\nlet zz = \"replies.sock\"\n"
        var canaries: [(String, ApprovalChannelStructureTests.Sources)] = []
        canaries.append(("a third line, in an app source", ApprovalChannelStructureTests.mutate(sources, "ReplySlots.swift") { $0 + named }))
        canaries.append(("a second line in the constant's file", ApprovalChannelStructureTests.mutate(sources, Self.socketNamePath) { $0 + named }))
        canaries.append(("a namesake of the constant's file in the app", ApprovalChannelStructureTests.inserting(
            sources, "ReplyLinkPaths.swift", ApprovalChannelStructureTests.text(Self.socketNamePath, in: sources))))
        canaries.append(("the name in a seam source's comment", ApprovalChannelStructureTests.mutate(
            sources, ApprovalChannelStructureTests.seamPath) { $0 + "\n// see replies.sock\n" }))
        canaries.append(("the name in another letter case", ApprovalChannelStructureTests.mutate(
            sources, ApprovalChannelStructureTests.serverPath) { $0 + "\nlet zz = \"Replies.SOCK\"\n" }))
        canaries.append(("the name gone from the floor", ApprovalChannelStructureTests.mutate(sources, floorPath) {
            $0.replacingOccurrences(of: "\"replies.sock\", ", with: "") }))
        canaries.append(("the name moved to the floor's next line", ApprovalChannelStructureTests.mutate(sources, floorPath) {
            $0.replacingOccurrences(of: "\"replies.sock\", ", with: "")
                .replacingOccurrences(of: "\"napcat-decision\", ", with: "\"napcat-decision\", \"replies.sock\", ") }))
        for (name, mutant) in canaries {
            #expect(mutant.map { $0.text } != sources.map { $0.text } || mutant.map { $0.name } != sources.map { $0.name },
                    "canary '\(name)' did not apply")
            #expect(!Self.socketNameFailures(mutant).isEmpty, "canary '\(name)' must be caught")
        }
        // Over-match controls: the constant read by its name, the seam's
        // socket, and spellings that only come near the name.
        let controls: ApprovalChannelStructureTests.Sources = ApprovalChannelStructureTests.mutate(sources, "ReplySlots.swift") {
            $0 + "\nlet zz = ReplyLinkPaths.socketName, zy = \"seam.sock\", zx = \"replies sock\", zw = \"replies_sock\"\n"
        }
        #expect(controls.map { $0.text } != sources.map { $0.text }, "the controls applied")
        #expect(Self.socketNameFailures(controls).isEmpty, "over-match: \(Self.socketNameFailures(controls))")
    }

    /// The other way round, the privileged commands: each command NapCat
    /// runs through sudo is a match of its privileged footprint.
    static func footprintFailures(_ commands: [[String]]) -> [String] {
        commands.map { $0.joined(separator: " ") }.filter { !groups([.naming($0)]).contains(.privilegedFootprint) }
            .map { "\($0) is not a footprint match" }
    }

    @Test func everyPrivilegedCommandIsAFootprintMatch() {
        let commands: [[String]] = PrivilegedCommand.allCases.map(\.argv)
        #expect(Set(PrivilegedCommand.allCases.map(\.executablePath)).count >= 2, "vacuity: both helpers' commands are read")
        #expect(Self.footprintFailures(commands).isEmpty, "\(Self.footprintFailures(commands))")
        // The lint can fail: a command outside the footprint is seen.
        #expect(!Self.footprintFailures(commands + [["/usr/bin/pmset", "-g"]]).isEmpty)
    }

    /// Every `napcat-` string literal in `code`, in any letter case, as
    /// written in the source (escapes included).
    static func napCatLiterals(in code: String) throws -> [String] {
        let pattern = try NSRegularExpression(pattern: #""((?i:napcat-)(?:[^"\\\n]|\\.)*)""#)
        let whole = NSRange(code.startIndex..., in: code)
        return pattern.matches(in: code, range: whole).compactMap { Range($0.range(at: 1), in: code).map { String(code[$0]) } }
    }

    static func ownNameFailures(_ literals: [(file: String, literal: String)]) -> [String] {
        literals.filter { !groups([.naming($0.literal)]).contains(.ownNames) }.map { "\($0.file): \($0.literal) is not an own-name match" }
    }

    /// The other way round, NapCat's own strings: every `napcat-` string
    /// literal of the wire target, outside the floor's own tables, is a
    /// match of NapCat's own names.
    @Test func everyNapCatStringOfTheWireTargetIsAnOwnName() throws {
        var literals: [(file: String, literal: String)] = []
        for file in WireContractTests.constantsFiles + WireContractTests.pureFiles where file != Self.floorFile {
            literals += try Self.napCatLiterals(in: WireContractTests.wireCode(file)).map { (file: file, literal: $0) }
        }
        #expect(literals.count >= 10, "vacuity: \(literals.map { $0.literal })")
        #expect(literals.contains { $0.literal == AlertWire.subscriptionID } && literals.contains { $0.literal == ApprovalSigning.decisionDomain },
                "vacuity: the constants files and the pure files are read")
        #expect(Self.ownNameFailures(literals).isEmpty, "\(Self.ownNameFailures(literals))")
        // The lint can fail: a made-up string planted in a wire file is seen.
        let plants = "\nlet zz = \"napcat-zz-v1\"\nlet zy = \"NapCat-zy\\t\"\n"
        let planted = try Self.napCatLiterals(in: WireContractTests.wireCode("AlertWire.swift") + plants)
        #expect(planted.contains("napcat-zz-v1") && planted.contains("NapCat-zy\\t"), "\(planted)")
        #expect(!Self.ownNameFailures(planted.map { (file: "AlertWire.swift", literal: $0) }).isEmpty)
    }

    /// The floor agrees with the gate: every rule the gate keeps for these
    /// names is a floor match in the same sense.
    @Test func theFloorCatchesWhatTheGateNamesForTheseThings() {
        let familyWords: [String] = ApprovalGate.commandFamilies.filter { $0.words.count == 1 }.map { $0.words[0] }
        for (word, group) in [("security", ApprovalFloorGroup.keychain), ("claude", .claudeCodeHelpers)] {
            #expect(familyWords.contains(word), "the gate names \(word)")
            #expect(Self.listing(word)?.group == group && Self.listing(word)?.word == true, "\(word) is a floor word")
        }
        for secret in ApprovalGate.secretNames {
            #expect(Self.groups([.naming(secret)]).contains(.ownNames), "\(secret)")
        }
        var gateNames: [String: ApprovalFloorGroup] = [
            "keychain": .keychain, "keychains": .keychain, ".keychain": .keychain, ".keychain-db": .keychain,
            "com.muratalkan.napcat.plist": .ownNames, "/usr/local/napcat": .privilegedFootprint,
            "sudoers": .privilegedFootprint, "sudoers.d": .privilegedFootprint,
            ".claude.json": .claudeCodeHelpers, ".mcp.json": .claudeCodeHelpers, "managed-settings.json": .claudeCodeHelpers,
            "managed-mcp.json": .claudeCodeHelpers,
        ]
        gateNames["library/application support/claudecode"] = .claudeCodeHelpers
        gateNames["usr/local/napcat"] = .privilegedFootprint
        let gateTexts: Set<String> = Set(ApprovalGate.commandNeedles.map(\.text) + ApprovalGate.pathRules.flatMap { rule -> [String] in
            switch rule.pattern {
            case .component(let name), .componentPrefix(let name), .componentSuffix(let name): return [name]
            case .run(let names), .rooted(let names): return [names.joined(separator: "/")]
            }
        })
        for (name, group) in gateNames {
            #expect(gateTexts.contains(name), "the gate names \(name)")
            #expect(Self.groups([.naming(name)]).contains(group), "\(name) is a floor match")
        }
    }

    /// The installer names are the scripts' names: each is a script, and
    /// every install or uninstall script is caught.
    static let scriptNames = ["install-channel", "uninstall-channel", "install-claude-busy-hook", "install-claude-plugin"]

    @Test func theScriptNamesAreTheScripts() throws {
        let scripts = try FileManager.default.contentsOfDirectory(
            atPath: LidGuardStructureTests.repoRoot().appendingPathComponent("scripts").path)
        for name in Self.scriptNames {
            #expect(scripts.contains(name + ".sh"), "scripts/\(name).sh")
            #expect(Self.listing(name)?.group == .privilegedFootprint)
        }
        let installers = scripts.filter { ($0.hasPrefix("install-") || $0.hasPrefix("uninstall-")) && $0.hasSuffix(".sh") }
        #expect(installers.count >= 4, "vacuity: \(installers)")
        for script in installers where script != "uninstall.sh" {
            #expect(Self.groups([.naming("./scripts/" + script)]).contains(.privilegedFootprint), "\(script)")
        }
    }

    /// The source-tree names, read in a checkout in a folder named NapCat,
    /// name real parts of this tree.
    /// AMENDED (the reply link's helper, deliberate): its two folders join
    /// the list.
    static let treePaths = ["Sources/NapCat", "Sources/NapCatWire", "Sources/NapCatSeam", "Sources/NapCatChannel", "Sources/NapCatLink",
                            "Sources/NapCatLinkTool", "Tests/NapCatTests", "ios/NapCatPhone", "third_party/smc", "Resources/NapCat.entitlements", "scripts", "Makefile", "Package.swift"]

    @Test func theSourceTreeNamesAreThisTree() throws {
        let root = LidGuardStructureTests.repoRoot()
        for path in Self.treePaths {
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path), "\(path)")
        }
        let tree = try #require(ApprovalFloor.tables.first { $0.group == .sourceTree })
        for name in tree.substrings where name != "dist/smc" {
            #expect(Self.treePaths.contains { ("napcat/" + $0).lowercased().contains(name) }, "\(name)")
        }
        let makefile = try Self.repoFile("Makefile")
        #expect(Self.makeValue("DIST", makefile) + "/smc" == "dist/smc" && makefile.contains("\nsmc: $(DIST)/smc"), "the helper's build output")
        #expect(Self.shellValue("SMC_SRC", try Self.repoFile("scripts/setup.sh")).hasSuffix("/dist/smc"))
        // Every target folder starts with the app's name.
        let targets = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Sources").path)
        #expect(targets.count >= 6 && targets.allSatisfy { Self.groups([.naming("x/Sources/" + $0 + "/y")]).contains(.sourceTree) }, "\(targets)")
    }

    /// Names that mirror no definition in this repository: Claude Code's
    /// and Apple's own names, and the keychain account reserved for the
    /// forwarding policy.
    static let namesWithNoDefinitionHere: Set<String> = [
        "forwarding-policy", "seckeychain", "internet-password", "remote-settings.json", "com.anthropic.claudecode",
        "mcpjsonservers", "projectmcpservers", "development-channels", "permissionrequest", "permissiondecision",
        "developer id application", "cktool",
    ]

    /// The names the gate's own tables mirror (see the test above).
    static let namesTheGateMirrors: Set<String> = ["security", "keychain", "claude", ".claude.json", ".mcp.json", "managed-mcp.json"]

    /// Every name is accounted for exactly once: mirrored by a definition,
    /// by the gate, by the scripts, by the tree, or listed as having none.
    @Test func everyNameIsAccountedFor() throws {
        let mirrored = Set(try Self.parities().map(\.name))
        let tree = Set(ApprovalFloor.tables.first { $0.group == .sourceTree }?.substrings ?? [])
        let parts: [Set<String>] = [mirrored, Self.namesTheGateMirrors, Set(Self.scriptNames), tree, Self.namesWithNoDefinitionHere]
        #expect(parts.reduce(Set<String>()) { $0.union($1) } == Self.allNames)
        // A typed let keeps this quick to type-check.
        let partSizes: Int = parts.map(\.count).reduce(0, +)
        #expect(partSizes == Self.allNames.count, "no name is in two parts")
        for name in Self.namesWithNoDefinitionHere {
            #expect(Self.listing(name) != nil, "\(name) is a floor name")
        }
    }

    // MARK: - The topic never prints

    /// A topic value describes, debug-describes, dumps and reflects as fixed
    /// text with no children, however it is wrapped, so neither the topic's
    /// text nor its bytes can be printed by accident.
    @Test func theTopicNeverPrints() {
        let topic = ApprovalFloorTopic.value(Array(Self.topic.utf8))
        var dumped = ""
        dump(topic, to: &dumped)
        dump([topic], to: &dumped)
        dump(Optional(topic), to: &dumped)
        var printed = ""
        print(topic, [topic], Optional(topic) as Any, to: &printed)
        debugPrint(topic, to: &printed)
        let texts: [String] = [String(describing: topic), String(reflecting: topic), "\(topic)", "\([topic])", dumped, printed,
                               topic.description, topic.debugDescription]
        let bytes = Array(Self.topic.utf8).map(String.init).joined(separator: ", ")
        for text in texts {
            #expect(!text.contains(Self.topic) && !text.contains(bytes) && !text.contains(String(Self.topic.utf8.first ?? 0) + ","),
                    "the topic shows: \(text)")
            #expect(text.contains("alert topic (redacted)"), "\(text)")
        }
        #expect(Mirror(reflecting: topic).children.isEmpty)
        #expect(Mirror(reflecting: [topic]).children.allSatisfy { Mirror(reflecting: $0.value).children.isEmpty })
        // Control: the same bytes, unwrapped, print as numbers.
        #expect(String(describing: Array(Self.topic.utf8)).contains(bytes))
    }

    // MARK: - Wired: the gate alone calls the floor

    /// Where a source of the four Mac targets other than the floor's own
    /// names the floor, line by line: the gate's file, which holds the
    /// floor's codes, calls the floor four times in `classify` (the raw
    /// text, the decoded strings, the strings its row reads as names, and
    /// the gate's own copy right before its forward, #266; AMENDED, #344:
    /// two entries name the topic, `classify` and the one that also hands
    /// back that copy, which `classify` calls), reads its
    /// outcome and its topic, reads the readings of its name scan on one
    /// line (`nameScanReadings`) for two dots in a row and the every-kind
    /// names in a command of the shell kind, and hands the risky-name
    /// matcher strings in the floor's form (#297); and the
    /// intake, which maps the lid guard's answer to a topic. AMENDED (#420,
    /// deliberate): and the alert label's file, whose one maker asks the
    /// floor whether the label holds the topic, and whose untested name hands
    /// the maker that topic (was: no such file). No phone source names it.
    static let callSites: [String: [String: Int]] = [
        "AlertProjectLabel.swift": [
            "AlertProjectLabel.make(text, topic: topicBytes.map(ApprovalFloorTopic.value) ?? .unreadable)": 1,
            "static func make(_ text: String, topic: ApprovalFloorTopic) -> AlertProjectLabel? {": 1,
            "guard ApprovalFloor.isClear(ofTopic: topic, label: text) else { return nil }": 1,
        ],
        "ApprovalClassification.swift": [
            "case floor(ApprovalFloorGroup)": 1,
            "case floorUnreadable(ApprovalFloorUnreadable)": 1,
            "public static func classify(toolName: String, inputPreview: String, topic: ApprovalFloorTopic,": 1,
            "public static func classify(toolName: String, inputPreview: String, copy checkedCopy: inout String?, topic: ApprovalFloorTopic,": 1,
            "if let floor = floorRefusal(ApprovalFloor.outcome(of: [.naming(toolName), .freeText(inputPreview)], topic: topic)) {": 1,
            "if let floor = floorRefusal(ApprovalFloor.outcome(of: strings.map { .freeText($0) }, topic: topic)) {": 1,
            "let names: [ApprovalFloorString] = ([toolName] + namingStrings(members, row)).map { .naming($0) }": 1,
            "if let floor = floorRefusal(ApprovalFloor.outcome(of: names, topic: topic)) {": 1,
            ApprovalClassificationTests.copyStrings: 1,
            "if let floor = floorRefusal(ApprovalFloor.outcome(of: sent, topic: topic)) {": 1,
            "static func floorRefusal(_ outcome: ApprovalFloorOutcome) -> ApprovalSuppression? {": 1,
            "static func topicBytes(_ topic: ApprovalFloorTopic) -> [[UInt8]] {": 1,
            "static func matcherStrings(_ command: String, names: [String]) -> [ApprovalFloorString] {": 1,
            "ApprovalFloor.readings(command)": 1,
        ],
        "ApprovalIntake.swift": ["static func floorTopic(_ secrets: [String]?) -> ApprovalFloorTopic {": 1],
        // The risky-name matcher (#267): it takes the floor's strings and
        // reads the floor's copies and pieces, and never its outcome.
        "ApprovalRiskyNames.swift": [
            "static func kinds(in strings: [ApprovalFloorString]) -> Set<ApprovalRiskyKind> {": 1,
            "for copy in ApprovalFloor.distinctCopies(strings) {": 1,
            "static func isUnreadable(_ string: ApprovalFloorString) -> Bool {": 1,
            "return !ApprovalFloor.isPrintableASCII(text)": 1,
            "commandNames(in: ApprovalFloor.pieces(copy)) + locations(in: copy) + substrings(in: copy)": 1,
            "piece.elementsEqual(word) || ApprovalFloor.isGluedToOptions(piece, word)": 1,
            "return ApprovalFloor.followsOptionCluster(copy, start)": 1,
            "static func isPieceByte(_ byte: UInt8) -> Bool { ApprovalFloor.isPieceByte(byte) }": 1,
        ],
    ]
    static let floorPattern = #"\bApprovalFloor\w*"#

    static func callerFailures(_ sources: ApprovalChannelStructureTests.Sources) -> [String] {
        PairingStructureTests.appSiteFailures(floorPattern, in: sources.filter { $0.name != floorFile }, allowed: callSites,
                                              rule: "the gate calls the floor, at its four passes, the alert label's maker asks it for the topic alone, "
                                                + "and the intake maps the topic")
    }

    @Test func theGateAloneCallsTheFloor() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(sources.contains { $0.name == Self.floorFile }, "vacuity: the scan reads the floor's file")
        #expect(sources.contains { $0.name == "ApprovalClassification.swift" }, "vacuity: the scan reads the gate's file")
        #expect(Self.callerFailures(sources).isEmpty, "\(Self.callerFailures(sources))")
        let gate = ApprovalChannelStructureTests.text("ApprovalClassification.swift", in: sources)
        #expect(ApprovalChannelStructureTests.count("ApprovalFloor.outcome(", in: gate) == 4, "vacuity: the four passes")
        let phone = LidGuardStructureTests.repoRoot().appendingPathComponent("ios/NapCatPhone/NapCatPhone")
        var phoneFiles = 0
        if let walker = FileManager.default.enumerator(at: phone, includingPropertiesForKeys: nil) {
            for case let url as URL in walker where url.pathExtension == "swift" {
                phoneFiles += 1
                let text = LidGuardStructureTests.codeOnly(try String(contentsOf: url, encoding: .utf8))
                #expect(!text.contains("ApprovalFloor"), "\(url.lastPathComponent) names the floor")
            }
        }
        #expect(phoneFiles > 0, "vacuity: the phone's sources were read")
        // The lock can fail: a fifth pass in the gate, the readings read on
        // a second line of the gate, a call elsewhere in the wire, a call in
        // the app, a pass dropped, and the topic built in another file are
        // each seen.
        let mutants: [(String, ApprovalChannelStructureTests.Sources)] = [
            ("a fifth pass", ApprovalChannelStructureTests.mutate(sources, "ApprovalClassification.swift") {
                $0 + "\nlet zz = ApprovalFloor.outcome(of: [], topic: .absent)" }),
            ("the readings read on a second line", ApprovalChannelStructureTests.mutate(sources, "ApprovalClassification.swift") {
                $0.replacingOccurrences(of: "return !nameScanReadings(command).contains { contains($0, dotDot) }",
                                        with: "return !ApprovalFloor.readings(command).contains { contains($0, dotDot) }") }),
            ("the pass over the copy dropped", ApprovalChannelStructureTests.mutate(sources, "ApprovalClassification.swift") {
                $0.replacingOccurrences(of: "if let floor = floorRefusal(ApprovalFloor.outcome(of: sent, topic: topic)) {",
                                        with: "if let floor = floorRefusal(.noMatch) {") }),
            ("a call in the wire", ApprovalChannelStructureTests.mutate(sources, "ApprovalChannel.swift") {
                $0 + "\nlet zz = ApprovalFloor.outcome(of: [], topic: .absent)" }),
            ("a call in the app", ApprovalChannelStructureTests.mutate(sources, "ApprovalIntake.swift") {
                $0 + "\nlet zz = ApprovalFloor.matchedGroups([], topic: .absent)" }),
            ("the second pass dropped", ApprovalChannelStructureTests.mutate(sources, "ApprovalClassification.swift") {
                $0.replacingOccurrences(of: "if let floor = floorRefusal(ApprovalFloor.outcome(of: strings.map { .freeText($0) }, topic: topic)) {",
                                        with: "if let floor = floorRefusal(.noMatch) {") }),
            ("a table read for an alert's label", ApprovalChannelStructureTests.mutate(sources, "AlertProjectLabel.swift") {
                $0 + "\nlet zz = ApprovalFloor.matchedGroups([], topic: .absent)" }),
            ("a second question about an alert's label", ApprovalChannelStructureTests.mutate(sources, "AlertProjectLabel.swift") {
                $0 + "\nlet zz = ApprovalFloor.isClear(ofTopic: .absent, label: text)" }),
            ("a topic built in the toggle", ApprovalChannelStructureTests.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0 + "\nlet zzTopic: ApprovalFloorTopic = .absent" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.callerFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - The gate's floor passes (#266)

    /// The floor passes the gate makes: exactly `floorPasses`, each once, in
    /// this order, each final — the tool name and the raw preview, every
    /// decoded string, the row's names, and the gate's own copy directly
    /// before its forward. Counted on every scan copy of the gate's file,
    /// flattened (a call over lines, behind a block comment or backticked is
    /// counted too), by the floor's name and by the call's shape; the file is
    /// read by path (`ApprovalChannelStructureTests.pathSources`, #244).
    static let floorPasses = 4
    static let passStrings = ["[.naming(toolName), .freeText(inputPreview)]", "strings.map { .freeText($0) }", "names", "sent"]
    static let floorNamePattern = #"\bApprovalFloor\s*\.\s*outcome\b"#
    static let callShapePattern = #"\boutcome\s*\(\s*of\s*:"#

    static func floorPassFailures(_ sources: ApprovalChannelStructureTests.Sources) -> [String] {
        let path = ApprovalChannelStructureTests.classificationPath
        let gate = ApprovalChannelStructureTests.text(path, in: sources)
        guard !gate.isEmpty else { return ["\(path) is not read — the pass count would be vacuous"] }
        var failures: [String] = []
        for copy in LidGuardStructureTests.constructorScanCopies(gate) {
            let flat = MenuPanelStructureTests.flat(copy)
            for pattern in [Self.floorNamePattern, Self.callShapePattern] {
                let found = ApprovalRecordPathStructureTests.matches(pattern, in: flat).count
                if found != Self.floorPasses { failures.append("\(found) floor passes in \(path), expected \(Self.floorPasses) ('\(pattern)')") }
            }
            var cursor = flat.startIndex
            for strings in Self.passStrings {
                let pass = MenuPanelStructureTests.flat(ApprovalClassificationTests.floorPass(strings))
                guard ApprovalChannelStructureTests.count(pass, in: flat) == 1, let found = flat.range(of: pass), found.lowerBound >= cursor else {
                    failures.append("the floor pass over '\(strings)' must come once, final, after the pass before it, in \(path)")
                    continue
                }
                cursor = found.upperBound
            }
            // AMENDED (#344): the copy the pass read is handed back between
            // the pass and the forward.
            let last = MenuPanelStructureTests.flat(ApprovalClassificationTests.floorPass(passStrings[floorPasses - 1])
                                                    + " checkedCopy = copy return .forward(row.tool)")
            if ApprovalChannelStructureTests.count(last, in: flat) != 1 {
                failures.append("the floor pass over the copy must come directly before that copy is handed back and the one forward, "
                                + "in \(path)")
            }
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theGateMakesExactlyFourFloorPasses() throws {
        let sources = try ApprovalChannelStructureTests.pathSources()
        let path = ApprovalChannelStructureTests.classificationPath
        #expect(Self.passStrings.count == Self.floorPasses, "vacuity: one pass string per pass")
        #expect(Self.floorPassFailures(sources).isEmpty, "\(Self.floorPassFailures(sources))")
        let mutate: ((String) -> String) -> ApprovalChannelStructureTests.Sources = { transform in
            ApprovalChannelStructureTests.mutate(sources, path, transform)
        }
        let copyPass = "        " + ApprovalClassificationTests.floorPass("sent") + "\n"
        let forward = "        checkedCopy = copy\n        return .forward(row.tool)\n"
        let extra = "let zz = ApprovalFloor.outcome(of: [], topic: .absent)\n"
        // The lock can fail: a fifth pass (the copy's twice, one appended,
        // over lines, behind a block comment, backticked, through an alias),
        // a sixth, the copy's pass dropped, made not final or moved after
        // the forward, and the gate's file read only under another target's
        // name.
        let mutants: [(String, ApprovalChannelStructureTests.Sources)] = [
            ("a fifth pass: the copy's twice", mutate { $0.replacingOccurrences(of: copyPass + forward, with: copyPass + copyPass + forward) }),
            ("a fifth pass appended", mutate { $0 + "\n" + extra }),
            ("a fifth pass over lines", mutate { $0 + "\nlet zz = ApprovalFloor\n    .outcome(\n        of: [], topic: .absent)\n" }),
            ("a fifth pass behind a block comment", mutate { $0 + "\nlet zz = ApprovalFloor./* x */outcome(of: [], topic: .absent)\n" }),
            ("a fifth pass backticked", mutate { $0 + "\nlet zz = ApprovalFloor.`outcome`(of: [], topic: .absent)\n" }),
            ("a fifth pass through an alias", mutate { $0 + "\ntypealias ZZ = ApprovalFloor\nlet zz = ZZ.outcome(of: [], topic: .absent)\n" }),
            ("a sixth pass", mutate { $0 + "\n" + extra + "let zy = ApprovalFloor.outcome(of: [], topic: .absent)\n" }),
            ("the copy's pass dropped", mutate { $0.replacingOccurrences(of: copyPass, with: "") }),
            ("the copy's pass not final", mutate {
                $0.replacingOccurrences(of: copyPass, with: "        if let floor = floorRefusal(ApprovalFloor.outcome(of: sent, topic: topic)) {\n"
                                            + "            _ = floor\n        }\n") }),
            ("the copy's pass after the forward", mutate { $0.replacingOccurrences(of: copyPass + forward, with: forward + copyPass) }),
            ("the passes out of order", mutate {
                $0.replacingOccurrences(of: copyPass, with: "").replacingOccurrences(of: "        var found = Findings()\n",
                                                                                     with: copyPass + "        var found = Findings()\n") }),
            ("the gate's file under another target's name", ApprovalChannelStructureTests.inserting(
                sources.filter { $0.name != path }, "ApprovalClassification.swift", ApprovalChannelStructureTests.text(path, in: sources))),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text } || mutant.map { $0.name } != sources.map { $0.name },
                    "canary '\(name)' did not apply")
            #expect(!Self.floorPassFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Over-match controls: names that only contain the floor's or the
        // call's, an outcome of another shape, and a comment naming a pass.
        let controls = mutate {
            $0 + "\nlet zzOutcome = 1, zz_outcome = 2\nfunc zzFloorOutcome(of x: Int) -> Int { x }\nlet zz = ApprovalFloorOutcome.noMatch\n"
                + LidGuardStructureTests.codeOnly("// A fifth pass would be ApprovalFloor.outcome(of: copy, topic: topic).\n")
        }
        #expect(Self.floorPassFailures(controls).isEmpty, "over-match: \(Self.floorPassFailures(controls))")
    }
}
