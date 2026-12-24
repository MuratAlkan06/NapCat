// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import NapCatLink
import NapCatSeam
import Testing

/// The reply plugin's two scripts as TEXT, read at test time: the house
/// guards, the functions each defines, the one place, what they read from the
/// environment, the lines that name the helper, the one reader of Claude
/// Code's answers, the order of the installer's steps, the way to the
/// uninstaller's removals, the receipt's name, and the values they share with
/// the rest of the tree; and the text of the suite that runs the two scripts.
/// No script is executed by this suite, and each lock is held to the changes
/// it must catch.
struct ReplyPluginInstallStructureTests {
    typealias House = ChannelInstallStructureTests

    static let installPath = "scripts/install-claude-plugin.sh"
    static let uninstallPath = "scripts/uninstall-claude-plugin.sh"
    static let scriptPaths = [installPath, uninstallPath]

    // MARK: - The shell text and the reader's text

    static let readerHead = "ANSWER_READER='"
    static let readerEnd = "'"

    /// The script in two parts: its shell text, where the reader's body is
    /// one empty string, and that body. nil when there is not exactly one.
    static func parts(_ script: String) -> (shell: String, reader: [String])? {
        let all = House.lines(script)
        guard all.filter({ $0 == readerHead }).count == 1, let start = all.firstIndex(of: readerHead),
              let end = all[(start + 1)...].firstIndex(of: readerEnd) else { return nil }
        let shell = all[..<start] + ["ANSWER_READER=''"] + all[(end + 1)...]
        return (shell.joined(separator: "\n"), Array(all[(start + 1)..<end]))
    }

    /// Code lines outside every function (a function runs from its `name() {`
    /// line to the first line that is `}` alone).
    static func topLevelLines(_ shell: String) -> [String] {
        var inside = false
        var kept: [String] = []
        for line in House.lines(shell) {
            if House.matches(line, #"^[a-z_]+\(\) \{$"#) { inside = true }
            if !inside { kept.append(line) }
            if line == "}" { inside = false }
        }
        return House.codeLines(kept.joined(separator: "\n"))
    }

    // MARK: - The house guards

    /// The only Claude Code commands each script may run, each through
    /// `claude_cli` and into the reader.
    static let listCalls = ["claude_cli plugin marketplace list --json 2> /dev/null | read_answer marketplaces",
                            "claude_cli plugin list --json 2> /dev/null | read_answer plugins"]
    static let addCall = "claude_cli plugin marketplace add \"$MARKETPLACE_ROOT\" --scope user --json | read_answer marketplace-add"
    static let installCall = "claude_cli plugin install \"$PLUGIN_ID\" --scope user --json | read_answer install"
    static let uninstallCall = "claude_cli plugin uninstall \"$PLUGIN_ID\" --scope user --json | read_answer uninstall"
    static let calls = [installPath: listCalls + [addCall, installCall], uninstallPath: listCalls + [uninstallCall]]
    /// A marketplace's removal, which neither script runs: the canaries' text.
    static let removeCall = "claude_cli plugin marketplace remove \"$MARKETPLACE_NAME\" --scope user --json | read_answer marketplace-remove"
    /// The only removals, whole lines.
    static let removals = [installPath: ["trap 'rm -f \"$RECEIPT_TMP\"' EXIT"], uninstallPath: ["if rm -f \"$RECEIPT\"; then"]]

    /// Every house-style violation in one script's text; empty == locked. The
    /// first code lines are `set -euo pipefail`, the caller's PATH kept
    /// aside, the PATH pin and `umask 022`; PATH is assigned only by the pin,
    /// and the caller's PATH reaches only Claude Code; nothing runs sudo,
    /// names Claude Code's configuration or a shell profile, appends, or
    /// redirects anywhere but /dev/null, a standard stream or the receipt's
    /// temporary file; every file-changing line names only the receipt and
    /// its folder, and a removal is one of the pinned lines; and Claude Code
    /// runs only through `claude_cli`, with exactly the pinned commands, each
    /// once and each answer into the reader.
    static func guardFailures(_ script: String, _ path: String) -> [String] {
        guard let shell = parts(script)?.shell else { return ["\(path) must hold the reader once"] }
        let code = House.codeLines(shell)
        guard code.count >= 4 else { return ["fewer than four code lines (the lock would be vacuous)"] }
        var failures: [String] = []
        let head = ["set -euo pipefail", House.callerPathCapture, SetupScriptTests.pinnedPathLine, "umask 022"]
        if Array(code.prefix(4)) != head { failures.append("the first four code lines are \(Array(code.prefix(4)))") }
        let assignments = code.filter {
            House.matches($0.replacingOccurrences(of: House.callerEnvironment, with: ""), #"(^|[;&|\s(])(export\s+)?PATH="#)
        }
        if assignments != [SetupScriptTests.pinnedPathLine] { failures.append("PATH is assigned by \(assignments)") }
        for line in code where line.contains("CALLER_PATH") && line != House.callerPathCapture
            && !House.callerUses.contains(where: { line.contains($0) }) {
            failures.append("the caller's PATH may only find and run Claude Code: '\(line)'")
        }
        for line in code { failures += lineFailures(line, removals[path] ?? []) }
        let allowed = calls[path] ?? []
        for call in allowed where House.count(call, in: shell) != 1 { failures.append("'\(call)' must stand exactly once") }
        for line in code where line.contains("claude_cli ") && !allowed.contains(where: { line.contains($0) }) {
            failures.append("an unexpected Claude Code command: '\(line)'")
        }
        let runs = code.filter { line in
            House.captures(#""\$CLAUDE_BIN"\s+(\S+)"#, in: line).contains { !$0.hasPrefix("]") && $0 != "in" }
        }
        if runs.count != 1 || !runs[0].contains(House.callerUses[1]) { failures.append("Claude Code's binary runs in \(runs)") }
        return failures
    }

    /// The part of the guards one code line can break by itself.
    static func lineFailures(_ line: String, _ removals: [String]) -> [String] {
        var failures: [String] = []
        if House.matches(line, #"(^|[^A-Za-z0-9_])sudo([^A-Za-z0-9_]|$)"#) { failures.append("sudo: '\(line)'") }
        for name in House.configNames where line.contains(name) { failures.append("names \(name): '\(line)'") }
        if line.contains(">>") { failures.append("appends: '\(line)'") }
        for target in House.captures(House.redirectPattern, in: line) where !House.redirectTargets.contains(target) {
            failures.append("redirects to \(target): '\(line)'")
        }
        // `claude plugin install` is a command of Claude Code's, not install(1).
        if House.matches(line.replacingOccurrences(of: "plugin install ", with: ""), House.fileChangePattern) {
            let named = Set(House.captures(#"\$\{?([A-Za-z_][A-Za-z0-9_]*)"#, in: line)).subtracting(["MY_UID"])
            if named.isEmpty || !named.isSubset(of: House.fileChangeVariables) || line.contains("~") {
                failures.append("changes a file other than the receipt and its folder: '\(line)'")
            }
        }
        if House.matches(line, #"(^|[\s;&|('])(rm|rmdir|unlink)\s"#), !removals.contains(line) { failures.append("removes: '\(line)'") }
        if House.matches(line, #"(^|[;&|(]|\bthen|\bdo|\belse)\s*claude\s"#) { failures.append("runs claude outside claude_cli: '\(line)'") }
        return failures
    }

    @Test func bothScriptsKeepTheHouseGuards() throws {
        for path in Self.scriptPaths {
            let failures = Self.guardFailures(try House.read(path), path)
            #expect(failures.isEmpty, "\(path): \(failures)")
        }
    }

    /// Canaries, in BOTH scripts: each guard dropped or weakened, the
    /// caller's PATH put to other use, sudo, a profile or Claude Code's
    /// configuration edited, output to a file, a folder removed, another
    /// Claude Code command or scope, an answer read past the reader, and
    /// Claude Code run bare or by its binary.
    @Test func theGuardLockCatchesMutants() throws {
        let anchor = "MARKETPLACE_NAME=\"napcat-app\"\n"
        let exit = "\nexit 0\n"
        let inserted: [(String, String)] = [
            ("sudo", "sudo -v"),
            ("profile appended", "echo x >> \"$HOME/.zshrc\""),
            ("Claude config edited", "sed -i '' 's/a/b/' \"$HOME/.claude.json\""),
            ("config written through a variable", "cp \"$RECEIPT\" \"$CONFIG_FILE\""),
            ("output to a file", "printf '%s' \"$PLUGIN_ID\" > \"$OUT\""),
            ("the bundle changed", "chmod 755 \"$MARKETPLACE_ROOT\""),
            ("the approvals folder removed", "rm -rf \"$APPROVALS_DIR\""),
            ("the folder removed when empty", "rmdir \"$APPROVALS_DIR\""),
            ("a project scope", "claude_cli plugin install \"$PLUGIN_ID\" --scope project --json | read_answer install"),
            ("the marketplace removed", Self.removeCall),
            ("another command", "claude_cli plugin enable \"$PLUGIN_ID\" > /dev/null"),
            ("a list read as text", "claude_cli plugin list | grep -q napcat"),
            ("the list read twice", "claude_cli plugin list --json 2> /dev/null | read_answer plugins"),
            ("claude run bare", "claude plugin uninstall napcat"),
            ("claude's binary run directly", "\"$CLAUDE_BIN\" plugin list > /dev/null"),
            ("the caller's PATH for another tool", "/usr/bin/env PATH=\"$CALLER_PATH\" codesign -dv \"$0\""),
            ("the caller's PATH restored", "export PATH=\"$CALLER_PATH\""),
        ]
        for path in Self.scriptPaths {
            let original = try House.read(path)
            try #require(Self.guardFailures(original, path).isEmpty, "\(path): canary baseline must be clean")
            var mutants: [(String, String)] = [
                ("set -e dropped", original.replacingOccurrences(of: "set -euo pipefail\n", with: "set -uo pipefail\n")),
                ("pipefail dropped", original.replacingOccurrences(of: "set -euo pipefail\n", with: "set -eu\n")),
                ("PATH pin dropped", original.replacingOccurrences(of: SetupScriptTests.pinnedPathLine + "\n", with: "")),
                ("PATH pin widened", original.replacingOccurrences(of: "PATH=/usr/bin:", with: "PATH=/usr/local/bin:/usr/bin:")),
                ("umask dropped", original.replacingOccurrences(of: "\numask 022\n", with: "\n")),
                ("a second reader", original.replacingOccurrences(of: anchor, with: "ANSWER_READER='\n'\n" + anchor)),
            ]
            mutants += inserted.map { ($0.0, original.replacingOccurrences(of: exit, with: "\n" + $0.1 + exit)) }
            for (name, mutant) in mutants {
                #expect(mutant != original, "\(path): canary setup '\(name)': target text must exist")
                #expect(!Self.guardFailures(mutant, path).isEmpty, "\(path): canary '\(name)' must be caught")
            }
        }
    }

    // MARK: - The functions

    /// Every function of each script, in order.
    static let functions: [String: [String]] = [
        installPath: ["die", "refuse", "device_of", "ownership_fault", "access_fault", "signature_team", "team_label", "manifests_differ",
                      "claude_cli", "read_answer", "registered_marketplace", "registered_plugin", "receipt_failed"],
        uninstallPath: ["die", "claude_cli", "read_answer", "registered_marketplace", "registered_plugin", "receipt_path", "leave"],
    ]
    /// The functions both scripts hold with one body.
    static let sharedFunctions = ["claude_cli", "registered_marketplace", "registered_plugin"]

    /// The script defines exactly its pinned functions, each once and in
    /// order, and each head is a line of its own.
    static func functionFailures(_ script: String, _ path: String) -> [String] {
        guard let shell = parts(script)?.shell else { return ["\(path) must hold the reader once"] }
        let code = House.codeLines(shell)
        let expected: [String] = functions[path] ?? []
        var failures: [String] = []
        let named: [String] = code.flatMap { House.captures(#"([^\s(){};&|=$"'`]+)\s*\(\s*\)"#, in: $0) }
        if named != expected { failures.append("the functions are \(named)") }
        let heads: [String] = code.flatMap { House.captures(#"^([a-z_]+)\(\) \{$"#, in: $0) }
        if heads != expected { failures.append("the functions' own lines are \(heads)") }
        for line in code where House.matches(line, #"(^|[\s;&|({])function\s"#) { failures.append("a function by its keyword: '\(line)'") }
        return failures
    }

    /// The shared functions' bodies are the same in both scripts.
    static func sharedFailures(_ install: String, _ uninstall: String) -> [String] {
        sharedFunctions.compactMap { name -> String? in
            let own: [String] = House.functionBody(name + "() {", in: install) ?? []
            let other: [String] = House.functionBody(name + "() {", in: uninstall) ?? []
            return own.count > 2 && own == other ? nil : "\(name) differs: \(own) and \(other)"
        }
    }

    @Test func eachScriptDefinesItsPinnedFunctionsAlone() throws {
        for path in Self.scriptPaths {
            let failures = Self.functionFailures(try House.read(path), path)
            #expect(failures.isEmpty, "\(path): \(failures)")
        }
        let shared = Self.sharedFailures(try House.read(Self.installPath), try House.read(Self.uninstallPath))
        #expect(shared.isEmpty, "\(shared)")
    }

    /// Canaries, in BOTH scripts: a second reader of the answers, a tool's
    /// name defined as a function, by either spelling or on a shared line, a
    /// function renamed, a head written another way; and each shared body
    /// changed in one script.
    @Test func theFunctionLockCatchesMutants() throws {
        let exit = "\nexit 0\n"
        let inserted: [(String, String)] = [
            ("a second read_answer", "read_answer() {\n    echo ours\n}"),
            ("a function named printf", "printf() {\n    echo \"$@\"\n}"),
            ("a function by its keyword", "function codesign {\n    return 0\n}"),
            ("a function on a shared line", "umask 022; stat () { echo 1; }"),
        ]
        for path in Self.scriptPaths {
            let original = try House.read(path)
            try #require(Self.functionFailures(original, path).isEmpty, "\(path): canary baseline must be clean")
            var mutants = inserted.map { ($0.0, original.replacingOccurrences(of: exit, with: "\n" + $0.1 + exit)) }
            mutants.append(("a function renamed", original.replacingOccurrences(of: "registered_plugin", with: "listed_plugin")))
            mutants.append(("a head written another way", original.replacingOccurrences(of: "\nread_answer() {\n", with: "\nread_answer () {\n")))
            for (name, mutant) in mutants {
                #expect(mutant != original, "\(path): canary setup '\(name)': target text must exist")
                #expect(!Self.functionFailures(mutant, path).isEmpty, "\(path): canary '\(name)' must be caught")
            }
        }
        let install = try House.read(Self.installPath), uninstall = try House.read(Self.uninstallPath)
        for name in Self.sharedFunctions {
            let drifted = uninstall.replacingOccurrences(of: "\n" + name + "() {\n", with: "\n" + name + "() {\n    cd /tmp\n")
            #expect(drifted != uninstall, "canary setup '\(name)': target text must exist")
            #expect(Self.sharedFailures(install, drifted).count == 1, "canary '\(name) changed in one script' must be caught")
        }
    }

    // MARK: - The one place, and nothing that changes it

    /// Lines both scripts hold, and lines the installer alone holds: the
    /// place, every path built from it, and the names.
    static let sharedConstants = [
        "APP=\"/Applications/NapCat.app\"",
        "MARKETPLACE_ROOT=\"$APP/Contents/Resources/claude\"",
        "PLUGIN_ROOT=\"$MARKETPLACE_ROOT/plugins/napcat\"",
        "MARKETPLACE_NAME=\"napcat-app\"",
        "PLUGIN_NAME=\"napcat\"",
        "PLUGIN_ID=\"$PLUGIN_NAME@$MARKETPLACE_NAME\"",
        "APPROVALS_DIR=\"$HOME/\(SeamPaths.directoryRelativePath)\"",
        "RECEIPT=\"$APPROVALS_DIR/napcat-link-registration\"",
    ]
    static let installerConstants = [
        "LINK_HELPER=\"$APP/Contents/MacOS/napcat-link\"",
        "LINK_IDENTIFIER=\"com.muratalkan.napcat.link\"",
        "BUNDLE_IDENTIFIER=\"com.muratalkan.napcat\"",
        "INFO_PLIST=\"$APP/Contents/Info.plist\"",
        "PLUGIN_SOURCE=\"./plugins/napcat\"",
        "PLUGIN_MODULE=\"./register.js\"",
        "MY_UID=\"$(id -u)\" || refuse \"cannot tell which user this is.\"",
    ]
    /// The four files, in the array's own lines.
    static let pluginFiles = [
        "PLUGIN_FILES=(",
        "\"$MARKETPLACE_ROOT/.claude-plugin/marketplace.json\"",
        "\"$PLUGIN_ROOT/.claude-plugin/plugin.json\"",
        "\"$PLUGIN_ROOT/hooks/hooks.json\"",
        "\"$PLUGIN_ROOT/hooks/register.js\"",
        ")",
    ]
    /// Names a script reads and never assigns: the caller's home, and
    /// bash's own match array.
    static let unassigned: [String: Set<String>] = [installPath: ["HOME", "BASH_REMATCH"], uninstallPath: ["HOME"]]
    /// Words that read a variable or a file by another road.
    static let otherReads = #"(^|[\s;&|(])(eval|source|\.|printenv|getopts|declare|typeset|export|launchctl|defaults)\s"#

    /// Every way a script could take the place, a name or a requirement from
    /// anywhere but its own text: a constant that is not the pinned line, or
    /// is assigned twice; the place spelled a second time; a variable read
    /// that the script never assigns; a positional parameter used outside a
    /// function; an indirect read.
    static func placeFailures(_ script: String, _ path: String) -> [String] {
        guard let shell = parts(script)?.shell else { return ["\(path) must hold the reader once"] }
        let code = House.codeLines(shell)
        var failures: [String] = []
        let constants = sharedConstants + (path == installPath ? installerConstants : [])
        for line in constants {
            let name = line.components(separatedBy: "=")[0]
            let assigning = code.filter { House.matches($0, "(^|[\\s;&|(])" + name + "\\+?=") }
            if assigning != [line] { failures.append("\(name) must be assigned once, by '\(line)': \(assigning)") }
        }
        if path == installPath {
            let start = code.firstIndex(of: pluginFiles[0]) ?? 0
            if Array(code[start...].prefix(pluginFiles.count)) != pluginFiles { failures.append("the plugin's files are not the four") }
            if code.filter({ House.matches($0, #"PLUGIN_FILES\+?="#) }) != [pluginFiles[0]] { failures.append("PLUGIN_FILES is assigned again") }
        }
        if House.count("/Applications/NapCat.app", in: code.joined(separator: "\n")) != 1 { failures.append("the place is spelled more than once") }
        var assigned: Set<String> = []
        for line in code {
            assigned.formUnion(House.captures(#"(?:^|[\s;&|(])([A-Za-z_][A-Za-z0-9_]*)\+?="#, in: line))
            assigned.formUnion(House.captures(#"^for ([A-Za-z_][A-Za-z0-9_]*) in "#, in: line))
            assigned.formUnion(House.captures(#"\bread -r ([A-Za-z_][A-Za-z0-9_]*)"#, in: line))
        }
        let read = Set(code.flatMap { House.captures(#"\$\{?[#!]?([A-Za-z_][A-Za-z0-9_]*)"#, in: $0) })
        if read.subtracting(assigned) != unassigned[path] { failures.append("reads \(read.subtracting(assigned).sorted()) without assigning it") }
        for line in code where line.contains("${!") || (House.matches(line, otherReads) && line != SetupScriptTests.pinnedPathLine) {
            failures.append("an indirect read: '\(line)'")
        }
        for line in topLevelLines(shell) where House.matches(line, #"\$(\{?[1-9@*])"#) { failures.append("takes an argument: '\(line)'") }
        return failures
    }

    @Test func thePlaceAndTheNamesAreTheScriptsOwn() throws {
        for path in Self.scriptPaths {
            let failures = Self.placeFailures(try House.read(path), path)
            #expect(failures.isEmpty, "\(path): \(failures)")
        }
        #expect(SeamPaths.directoryRelativePath.hasSuffix("/approvals"), "vacuity: the folder the receipt is held to")
    }

    /// Canaries: the place, a path in it, a name or the receipt drifted; the
    /// place from an argument, a variable or a default; a second assignment;
    /// a fifth file, or three.
    @Test func thePlaceLockCatchesMutants() throws {
        let place = Self.sharedConstants[0]
        let exit = "\nexit 0\n"
        for path in Self.scriptPaths {
            let original = try House.read(path)
            try #require(Self.placeFailures(original, path).isEmpty, "\(path): canary baseline must be clean")
            var mutants: [(String, String)] = [
                ("the place from an argument", original.replacingOccurrences(of: place, with: "APP=\"${1:-/Applications/NapCat.app}\"")),
                ("the place from a variable", original.replacingOccurrences(of: place, with: "APP=\"${NAPCAT_APP:-/Applications/NapCat.app}\"")),
                ("the place assigned again", original.replacingOccurrences(of: exit, with: "\nAPP=\"$PWD\"" + exit)),
                ("another variable read", original.replacingOccurrences(of: exit, with: "\necho \"$NAPCAT_DEBUG\"" + exit)),
                ("a length read", original.replacingOccurrences(of: exit, with: "\necho \"${#NAPCAT_DEBUG}\"" + exit)),
                ("an indirect read", original.replacingOccurrences(of: exit, with: "\necho \"${!PLUGIN_NAME}\"" + exit)),
                ("a printed variable", original.replacingOccurrences(of: exit, with: "\nprintenv NAPCAT_APP" + exit)),
                ("a sourced file", original.replacingOccurrences(of: exit, with: "\nsource \"$APPROVALS_DIR/settings\"" + exit)),
                ("the arguments used", original.replacingOccurrences(of: exit, with: "\necho \"$@\"" + exit)),
            ]
            for line in Self.sharedConstants + (path == Self.installPath ? Self.installerConstants : []) {
                let drifted = String(line.dropLast()) + "2\""
                mutants.append(("drifted: \(line)", original.replacingOccurrences(of: "\n" + line + "\n", with: "\n" + drifted + "\n")))
            }
            if path == Self.installPath {
                let last = "    " + Self.pluginFiles[4] + "\n"
                mutants.append(("three files", original.replacingOccurrences(of: last, with: "")))
                mutants.append(("a fifth file", original.replacingOccurrences(of: last, with: last + "    \"$PLUGIN_ROOT/hooks/more.js\"\n")))
            }
            for (name, mutant) in mutants {
                #expect(mutant != original, "\(path): canary setup '\(name)': target text must exist")
                #expect(!Self.placeFailures(mutant, path).isEmpty, "\(path): canary '\(name)' must be caught")
            }
        }
    }

    // MARK: - The lines that name the helper

    /// The installer's code lines that name the helper or its folder, whole
    /// and in order. The uninstaller has none.
    static let helperLines = [
        "LINK_HELPER=\"$APP/Contents/MacOS/napcat-link\"",
        "\"$APP/Contents/MacOS\"",
        "for file in \"$LINK_HELPER\" \"${PLUGIN_FILES[@]}\"; do",
        "[ -x \"$LINK_HELPER\" ] || refuse \"the file $LINK_HELPER is not executable.\"",
        "LINK_COUNT=\"$(stat -f %l \"$LINK_HELPER\" 2> /dev/null)\" || LINK_COUNT=\"\"",
        "[ \"$LINK_COUNT\" = \"1\" ] || refuse \"the file $LINK_HELPER must have exactly one name on disk.\"",
        "for entry in \"${FOLDERS[@]}\" \"$LINK_HELPER\" \"${PLUGIN_FILES[@]}\"; do",
        "codesign --verify --strict \"$LINK_HELPER\" || refuse \"$LINK_HELPER fails codesign --verify --strict.\"",
        "HELPER_SIGNATURE=\"$(codesign -d --verbose=2 \"$LINK_HELPER\" 2>&1)\" || refuse \"codesign cannot describe $LINK_HELPER.\"",
        "|| refuse \"$LINK_HELPER is not signed as $LINK_IDENTIFIER.\"",
        "HELPER_TEAM=\"$(signature_team \"$HELPER_SIGNATURE\")\" || refuse \"codesign names a malformed team for $LINK_HELPER.\"",
        "|| refuse \"$LINK_HELPER is signed for $(team_label \"$HELPER_TEAM\"), but $APP for $(team_label \"$APP_TEAM\").\"",
        "codesign --verify --strict -R \"=identifier \\\"$LINK_IDENTIFIER\\\" and $TEAM_REQUIREMENT\" \"$LINK_HELPER\" \\",
        "|| refuse \"$LINK_HELPER is not signed as $LINK_IDENTIFIER with a Developer ID Application certificate Apple issued to team $TEAM_IDENTIFIER.\"",
        "HELPER_ENTITLEMENTS=\"$(codesign -d --entitlements - --xml \"$LINK_HELPER\" 2> /dev/null)\" \\",
        "|| refuse \"codesign cannot read the entitlements of $LINK_HELPER.\"",
        "[ -z \"$HELPER_ENTITLEMENTS\" ] || refuse \"$LINK_HELPER carries entitlements.\"",
        "|| refuse \"cannot read the signature flags of $LINK_HELPER.\"",
        "*) refuse \"$LINK_HELPER is signed without the hardened runtime.\" ;;",
    ]

    static func namesTheHelper(_ line: String) -> Bool {
        line.contains("LINK_HELPER") || line.contains("Contents/MacOS")
            || line.replacingOccurrences(of: "napcat-link-registration", with: "").contains("napcat-link")
    }

    /// The code lines that name the helper are exactly the pinned ones, it
    /// has one variable, and the reader's text never names it.
    static func helperFailures(_ script: String, _ path: String) -> [String] {
        guard let (shell, reader) = parts(script) else { return ["\(path) must hold the reader once"] }
        var failures: [String] = []
        let code = House.codeLines(shell)
        let naming = code.filter(namesTheHelper)
        let expected = path == installPath ? helperLines : []
        if naming != expected {
            let odd = naming.filter { !expected.contains($0) } + expected.filter { !naming.contains($0) }
            failures.append("the lines that name the helper are not the pinned ones: \(odd)")
        }
        for line in code where House.matches(line, #"(^|[^A-Z_])HELPER([^A-Z_]|$)"#) { failures.append("a second variable for the helper: '\(line)'") }
        for line in reader where namesTheHelper(line) { failures.append("the reader names the helper: '\(line)'") }
        return failures
    }

    @Test func theHelperIsNamedOnItsPinnedLinesAlone() throws {
        for path in Self.scriptPaths {
            let failures = Self.helperFailures(try House.read(path), path)
            #expect(failures.isEmpty, "\(path): \(failures)")
        }
    }

    /// Canaries: the helper run bare, in a substitution or after `exec`, a
    /// pinned line dropped, its folder named again, a second variable, the
    /// reader naming it, and any such line in the uninstaller. Controls: the
    /// receipt's lines, a line about the helper's team, and a comment.
    @Test func theHelperLockCatchesMutants() throws {
        let exit = "\nexit 0\n"
        let inserted: [(String, String)] = [
            ("run bare", "\"$LINK_HELPER\" --version"), ("run by its path", "/Applications/NapCat.app/Contents/MacOS/napcat-link"),
            ("run after exec", "exec \"$LINK_HELPER\""), ("its folder named again", "ls \"$APP/Contents/MacOS\" > /dev/null"),
            ("a second variable", "HELPER=\"$APP\""),
        ]
        for path in Self.scriptPaths {
            let original = try House.read(path)
            try #require(Self.helperFailures(original, path).isEmpty, "\(path): canary baseline must be clean")
            var mutants = inserted.map { ($0.0, original.replacingOccurrences(of: exit, with: "\n" + $0.1 + exit)) }
            mutants.append(("the reader names it", original.replacingOccurrences(of: "    return \"ok\";", with: "    // napcat-link\n    return \"ok\";")))
            var controls: [(String, String)] = [
                ("a comment", original.replacingOccurrences(of: exit, with: "\n# The helper is Contents/MacOS/napcat-link." + exit)),
                ("the receipt's line", original.replacingOccurrences(of: "/napcat-link-registration\"\n", with: "/napcat-link-registration.old\"\n")),
            ]
            if path == Self.installPath {
                mutants.append(("run in a substitution", original.replacingOccurrences(
                    of: "codesign --verify --strict \"$LINK_HELPER\" ||", with: "codesign --verify --strict \"$(\"$LINK_HELPER\")\" ||")))
                mutants.append(("a pinned line dropped", original.replacingOccurrences(of: "\n[ -x \"$LINK_HELPER\" ] ||", with: "\n# ||")))
                controls.append(("the teams' line", original.replacingOccurrences(of: "[ \"$HELPER_TEAM\" = \"$APP_TEAM\" ]", with: "[ \"$APP_TEAM\" = \"$HELPER_TEAM\" ]")))
            }
            for (name, mutant) in mutants {
                #expect(mutant != original, "\(path): canary setup '\(name)': target text must exist")
                #expect(!Self.helperFailures(mutant, path).isEmpty, "\(path): canary '\(name)' must be caught")
            }
            for (name, control) in controls {
                #expect(control != original, "\(path): control setup '\(name)': target text must exist")
                #expect(Self.helperFailures(control, path).isEmpty, "\(path): over-match '\(name)': \(Self.helperFailures(control, path))")
            }
        }
    }

    // MARK: - The one reader

    static let readerNames: Set<String> = ["$.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile",
                                           "$.NSString.alloc.initWithDataEncoding", "$.NSUTF8StringEncoding"]
    static let readerLines = [
        "const bytes = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;",
        "const text = $.NSString.alloc.initWithDataEncoding(bytes, $.NSUTF8StringEncoding);",
        "need(!text.isNil() && text.dataUsingEncoding($.NSUTF8StringEncoding).isEqualToData(bytes));",
        "const answer = JSON.parse(text.js);",
    ]
    /// The reader's one call site, whole: the words it may print, after each
    /// kind, and the function that runs it and passes no other word on.
    static let readAnswer = [
        "ANSWER_WORDS='^(marketplaces (none|ours|other)|plugins (none|exact|disabled|differs)( elsewhere)?( foreign)?|(marketplace-add|install|uninstall) ok)$'",
        "read_answer() {",
        "local word",
        "word=\"$(osascript -l JavaScript -e \"$ANSWER_READER\" \"$1\" \"$MARKETPLACE_NAME\" \"$PLUGIN_NAME\" \"$MARKETPLACE_ROOT\" \"$PLUGIN_ROOT\" 2> /dev/null)\" || return 1",
        "[[ \"$1 $word\" =~ $ANSWER_WORDS ]] || return 1",
        "printf '%s\\n' \"$word\"",
        "}",
    ]
    /// The reader's body, whole: every line between its two quotes.
    static let readerBody = #"""
    function run(argv) {
        const [kind, marketplaceName, pluginName, marketplaceRoot, pluginRoot] = argv;
        const need = (holds) => { if (!holds) { throw new Error("unknown answer"); } };
        const isObject = (value) => typeof value === "object" && value !== null && !Array.isArray(value);
        const isText = (value) => typeof value === "string" && value !== "";

        const bytes = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
        const text = $.NSString.alloc.initWithDataEncoding(bytes, $.NSUTF8StringEncoding);
        need(!text.isNil() && text.dataUsingEncoding($.NSUTF8StringEncoding).isEqualToData(bytes));
        const answer = JSON.parse(text.js);

        if (kind === "marketplaces") {
            need(Array.isArray(answer));
            for (const entry of answer) { need(isObject(entry) && isText(entry.name) && isText(entry.source)); }
            const named = answer.filter((entry) => entry.name === marketplaceName);
            need(named.length <= 1);
            if (named.length === 0) { return "none"; }
            if (named[0].source !== "directory") { return "other"; }
            need(isText(named[0].path));
            return named[0].path === marketplaceRoot ? "ours" : "other";
        }

        if (kind === "plugins") {
            need(Array.isArray(answer));
            const named = [];
            for (const entry of answer) {
                need(isObject(entry) && isText(entry.id) && isText(entry.scope) && typeof entry.enabled === "boolean");
                const parts = entry.id.split("@");
                need(parts.length === 2 && parts.every(isText));
                if (parts[0] === pluginName) { named.push({ entry: entry, from: parts[1] }); }
            }
            const own = named.filter((plugin) => plugin.from === marketplaceName).map((plugin) => plugin.entry);
            const atUser = own.filter((entry) => entry.scope === "user");
            need(atUser.length <= 1);
            let words = ["none"];
            if (atUser.length === 1) {
                const { enabled, readFromFolder, errors } = atUser[0];
                need(readFromFolder === undefined || isText(readFromFolder));
                need(errors === undefined || (Array.isArray(errors) && errors.every((line) => typeof line === "string")));
                const loads = readFromFolder === pluginRoot && (errors === undefined || errors.length === 0);
                words = [!enabled ? "disabled" : (loads ? "exact" : "differs")];
            }
            if (own.length > atUser.length) { words.push("elsewhere"); }
            if (named.length > own.length) { words.push("foreign"); }
            return words.join(" ");
        }

        need(isObject(answer) && answer.command === kind && answer.outcome === "ok");
        if (kind === "marketplace-add") {
            need(answer.marketplace === marketplaceName);
        } else {
            need(kind === "install" || kind === "uninstall");
            need(answer.pluginId === pluginName + "@" + marketplaceName && answer.scope === "user");
        }
        return "ok";
    }
    """#

    /// Every violation in the reader: its body is the pinned text, whole; it
    /// takes standard input whole, as UTF-8 and nothing else, through one
    /// JSON.parse; it uses no other system name, and every `$` begins one of
    /// its three; it returns fixed words only; osascript runs at one site,
    /// with that text alone; and that site passes on only the pinned words.
    static func readerFailures(_ script: String) -> [String] {
        guard let (shell, reader) = parts(script) else { return ["the script must hold the reader once"] }
        var failures: [String] = []
        let lines = reader.map { $0.trimmingCharacters(in: .whitespaces) }
        let start = lines.firstIndex(of: readerLines[0]) ?? 0
        if Array(lines[start...].prefix(readerLines.count)) != readerLines { failures.append("the input is not read by the four pinned lines") }
        let text = reader.joined(separator: "\n")
        if House.count("JSON.parse", in: text) != 1 { failures.append("one JSON.parse") }
        let used = Set(House.captures(#"((?:\$|\b(?:ObjC|Application|Path|Library|Automation))[.(][A-Za-z0-9.]*)"#, in: text))
        if used != readerNames { failures.append("the reader uses \(used.sorted())") }
        let names = readerNames.sorted().map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        let rest = text.replacingOccurrences(of: "(?:\(names))(?![A-Za-z0-9_.$])", with: "", options: .regularExpression)
        if rest.contains("$") { failures.append("every $ in the reader begins one of its three names") }
        if House.matches(text, #"\b(eval|Function|import|require|delay|console)\b"#) { failures.append("the reader runs or prints more") }
        let returned = House.captures(#"\breturn ([^;]+);"#, in: text).filter { !$0.hasPrefix("\"") }
        if returned != ["named[0].path === marketplaceRoot ? \"ours\" : \"other\"", "words.join(\" \")"] {
            failures.append("the reader returns \(returned)")
        }
        let words = House.captures(#"words(?: = |\.push\()([^;]+);"#, in: text)
        if words != ["[\"none\"]", "[!enabled ? \"disabled\" : (loads ? \"exact\" : \"differs\")]", "\"elsewhere\")", "\"foreign\")"] {
            failures.append("the reader's words are \(words)")
        }
        if reader.joined(separator: "\n") != readerBody { failures.append("the reader's body is not the pinned text") }
        let code = House.codeLines(shell)
        let site = code.firstIndex(of: readAnswer[0]).map { Array(code[$0...].prefix(readAnswer.count)) }
        if site != readAnswer { failures.append("the reader's call site is \(site ?? [])") }
        for (name, pinned) in [("osascript", [readAnswer[3]]), ("ANSWER_READER", ["ANSWER_READER=''", readAnswer[3]]),
                               ("ANSWER_WORDS", [readAnswer[0], readAnswer[4]])]
        where code.filter({ $0.contains(name) }) != pinned {
            failures.append("\(name) stands in \(code.filter { $0.contains(name) })")
        }
        if code.contains(where: { House.matches($0, #"\b(jq|python3?|perl|ruby|awk)\b"#) }) { failures.append("another reader") }
        return failures
    }

    @Test func claudeCodesAnswersAreReadByTheOneReader() throws {
        for path in Self.scriptPaths {
            let failures = Self.readerFailures(try House.read(path))
            #expect(failures.isEmpty, "\(path): \(failures)")
        }
    }

    /// Canaries: an answer read leniently, evaluated or read twice, the
    /// round trip dropped, a shell run from the reader, an entry's own text
    /// returned, a line added to the reader, another osascript text, a word
    /// passed on unchecked or added, the words or the reader set a second
    /// time, and another tool.
    @Test func theReaderLockCatchesMutants() throws {
        for path in Self.scriptPaths {
            let original = try House.read(path)
            try #require(Self.readerFailures(original).isEmpty, "\(path): canary baseline must be clean")
            let mutants: [(String, String)] = [
                ("the round trip dropped", original.replacingOccurrences(
                    of: " && text.dataUsingEncoding($.NSUTF8StringEncoding).isEqualToData(bytes));", with: ");")),
                ("another encoding", original.replacingOccurrences(of: "(bytes, $.NSUTF8StringEncoding)", with: "(bytes, $.NSISOLatin1StringEncoding)")),
                ("evaluated", original.replacingOccurrences(of: "JSON.parse(text.js)", with: "eval(text.js)")),
                ("a shell from the reader", original.replacingOccurrences(
                    of: "    return \"ok\";", with: "    Application.currentApplication().doShellScript(\"true\");\n    return \"ok\";")),
                ("an entry's own text", original.replacingOccurrences(of: "return words.join(\" \");", with: "return named[0].entry.id;")),
                ("an entry's own word", original.replacingOccurrences(of: "words.push(\"foreign\")", with: "words.push(named[0].from)")),
                ("the bridge under a name", original.replacingOccurrences(of: "    return \"ok\";", with: "    const bridge = $;\n    return \"ok\";")),
                ("a name of the bridge's by its text", original.replacingOccurrences(of: "    return \"ok\";", with: "    $[\"NSTask\"];\n    return \"ok\";")),
                ("another text", original.replacingOccurrences(of: "-e \"$ANSWER_READER\"", with: "-e \"$1\"")),
                ("another tool", original.replacingOccurrences(of: "\nexit 0\n", with: "\necho \"$PLUGIN_ID\" | awk '{ print }'\nexit 0\n")),
                ("a line added to the reader", original.replacingOccurrences(of: "    return \"ok\";", with: "    const more = 1;\n    return \"ok\";")),
                ("any word passed on", original.replacingOccurrences(of: "\n    [[ \"$1 $word\" =~ $ANSWER_WORDS ]] || return 1", with: "")),
                ("a word more", original.replacingOccurrences(of: "(none|ours|other)", with: "(none|ours|other|maybe)")),
                ("the words set again", original.replacingOccurrences(of: "\nexit 0\n", with: "\nANSWER_WORDS='.'\nexit 0\n")),
                ("the reader set again", original.replacingOccurrences(
                    of: "\nexit 0\n", with: "\nANSWER_READER='function run() { return \"ours\"; }'\nexit 0\n")),
                ("another word passed on", original.replacingOccurrences(of: "\n    printf '%s\\n' \"$word\"\n", with: "\n    printf '%s\\n' \"ok\"\n")),
            ]
            for (name, mutant) in mutants {
                #expect(mutant != original, "\(path): canary setup '\(name)': target text must exist")
                #expect(!Self.readerFailures(mutant).isEmpty, "\(path): canary '\(name)' must be caught")
            }
        }
    }

    // MARK: - The installer's steps

    /// The reads and comparisons of the plugin's three manifests, whole: for
    /// each value its read, then what it must be.
    static let manifestLines: [String] = [
        "FOUND_MARKETPLACE_NAME=\"$(plutil -extract name raw -expect string -o - \"${PLUGIN_FILES[0]}\" 2> /dev/null)\" || FOUND_MARKETPLACE_NAME=\"\"",
        "[ \"$FOUND_MARKETPLACE_NAME\" = \"$MARKETPLACE_NAME\" ] || manifests_differ",
        "FOUND_PLUGIN_COUNT=\"$(plutil -extract plugins raw -o - \"${PLUGIN_FILES[0]}\" 2> /dev/null)\" || FOUND_PLUGIN_COUNT=\"\"",
        "[ \"$FOUND_PLUGIN_COUNT\" = \"1\" ] || manifests_differ",
        "FOUND_PLUGIN_ENTRY=\"$(plutil -extract plugins.0.name raw -expect string -o - \"${PLUGIN_FILES[0]}\" 2> /dev/null)\" || FOUND_PLUGIN_ENTRY=\"\"",
        "[ \"$FOUND_PLUGIN_ENTRY\" = \"$PLUGIN_NAME\" ] || manifests_differ",
        "FOUND_PLUGIN_SOURCE=\"$(plutil -extract plugins.0.source raw -expect string -o - \"${PLUGIN_FILES[0]}\" 2> /dev/null)\" || FOUND_PLUGIN_SOURCE=\"\"",
        "[ \"$FOUND_PLUGIN_SOURCE\" = \"$PLUGIN_SOURCE\" ] || manifests_differ",
        "FOUND_PLUGIN_NAME=\"$(plutil -extract name raw -expect string -o - \"${PLUGIN_FILES[1]}\" 2> /dev/null)\" || FOUND_PLUGIN_NAME=\"\"",
        "[ \"$FOUND_PLUGIN_NAME\" = \"$PLUGIN_NAME\" ] || manifests_differ",
        "PLUGIN_VERSION=\"$(plutil -extract version raw -expect string -o - \"${PLUGIN_FILES[1]}\" 2> /dev/null)\" || PLUGIN_VERSION=\"\"",
        "[[ \"$PLUGIN_VERSION\" =~ ^[0-9]{1,9}[.][0-9]{1,9}[.][0-9]{1,9}$ ]] || manifests_differ",
        "FOUND_MODULE_COUNT=\"$(plutil -extract modules raw -o - \"${PLUGIN_FILES[2]}\" 2> /dev/null)\" || FOUND_MODULE_COUNT=\"\"",
        "[ \"$FOUND_MODULE_COUNT\" = \"1\" ] || manifests_differ",
        "FOUND_MODULE=\"$(plutil -extract modules.0 raw -expect string -o - \"${PLUGIN_FILES[2]}\" 2> /dev/null)\" || FOUND_MODULE=\"\"",
        "[ \"$FOUND_MODULE\" = \"$PLUGIN_MODULE\" ] || manifests_differ",
    ]

    /// The installer's steps, in order: each the start of exactly one line
    /// outside the functions. Every check on disk comes before Claude Code is
    /// first called, the receipt's folder before anything is registered, and
    /// the receipt after the registration was read back.
    static let steps: [String] = checksOnDisk + manifestLines + registration
    static let checksOnDisk: [String] = [
        "[ \"$#\" -eq 0 ] || refuse ",
        "[ \"$MY_UID\" -ne 0 ] || refuse ",
        "/*) [ -d \"$HOME\" ] || refuse ",
        "if [ -L \"$APP\" ] || [ ! -d \"$APP\" ]; then",
        "PHYSICAL_APP=\"$(cd -P -- \"$APP\" && /bin/pwd -P && echo .)\" || refuse ",
        "PHYSICAL_APP=\"${PHYSICAL_APP%??}\"",
        "[ \"$PHYSICAL_APP\" = \"$APP\" ] || refuse ",
        "if [ \"$APP_DEVICE\" != \"$DATA_DEVICE\" ] && [ \"$APP_DEVICE\" != \"$ROOT_DEVICE\" ]; then",
        "for folder in \"${FOLDERS[@]}\"; do",
        "FAULT=\"$(ownership_fault \"$folder\" 4 folder)\" || refuse ",
        "[ -z \"$FAULT\" ] || refuse \"the folder $folder $FAULT.\"",
        "for file in \"$LINK_HELPER\" \"${PLUGIN_FILES[@]}\"; do",
        "FAULT=\"$(ownership_fault \"$file\" 10 \"regular file\")\" || refuse ",
        "[ -z \"$FAULT\" ] || refuse \"the file $file $FAULT.\"",
        "[ -x \"$LINK_HELPER\" ] || refuse ",
        "LINK_COUNT=\"$(stat -f %l \"$LINK_HELPER\" 2> /dev/null)\" || LINK_COUNT=\"\"",
        "[ \"$LINK_COUNT\" = \"1\" ] || refuse ",
        "for entry in \"${FOLDERS[@]}\" \"$LINK_HELPER\" \"${PLUGIN_FILES[@]}\"; do",
        "FAULT=\"$(access_fault \"$entry\")\" || refuse ",
        "[ -z \"$FAULT\" ] || refuse \"$entry $FAULT.\"",
        "KNOWN=()",
        "for known in \"${FOLDERS[@]}\" \"${PLUGIN_FILES[@]}\"; do",
        "KNOWN+=(! -path \"$known\")",
        "STRAY=\"$(find \"$MARKETPLACE_ROOT\" \"${KNOWN[@]}\" 2> /dev/null)\" || STRAY=\"unread\"",
        "[ -z \"$STRAY\" ] || refuse ",
        "codesign --verify --strict \"$LINK_HELPER\" || refuse ",
        "codesign --verify --strict \"$APP\" || refuse ",
        "grep -qxF \"Identifier=$LINK_IDENTIFIER\" <<< \"$HELPER_SIGNATURE\" \\",
        "[ \"$HELPER_TEAM\" = \"$APP_TEAM\" ] \\",
        "[ \"$APP_TEAM\" = \"$TEAM_IDENTIFIER\" ] \\",
        "codesign --verify --strict -R \"=identifier \\\"$LINK_IDENTIFIER\\\" and $TEAM_REQUIREMENT\" \"$LINK_HELPER\" \\",
        "codesign --verify --strict -R \"=identifier \\\"$BUNDLE_IDENTIFIER\\\" and $TEAM_REQUIREMENT\" \"$APP\" \\",
        "[ -z \"$HELPER_ENTITLEMENTS\" ] || refuse ",
        "*,runtime,*) ;;",
        "[ \"$FOUND_BUNDLE_IDENTIFIER\" = \"$BUNDLE_IDENTIFIER\" ] || refuse ",
    ]
    static let registration: [String] = [
        "[ ! -L \"$APPROVALS_DIR\" ] || refuse ",
        "if [ -L \"$APPROVALS_DIR\" ] || [ ! -d \"$APPROVALS_DIR\" ] || [ \"$(stat -f %u \"$APPROVALS_DIR\")\" != \"$MY_UID\" ]; then",
        "chmod 700 \"$APPROVALS_DIR\" || refuse ",
        "if [ -L \"$RECEIPT\" ] || { [ -e \"$RECEIPT\" ] && [ ! -f \"$RECEIPT\" ]; }; then",
        "[ -n \"$CLAUDE_BIN\" ] || refuse ",
        "MARKETPLACE=\"$(registered_marketplace)\" \\",
        "PLUGIN=\"$(registered_plugin)\" \\",
        "[ \"$MARKETPLACE\" != \"other\" ] \\",
        "*\" elsewhere\"* | *\" foreign\"*)",
        "disabled)",
        "if [ \"$MARKETPLACE\" = \"ours\" ] && [ \"$PLUGIN\" = \"exact\" ]; then",
        "ADDED=\"$(" + addCall + ")\" || ADDED=\"\"",
        "[ \"$ADDED\" = \"ok\" ] \\",
        "INSTALLED=\"$(" + installCall + ")\" || INSTALLED=\"\"",
        "[ \"$INSTALLED\" = \"ok\" ] \\",
        "PLUGIN=\"$(registered_plugin)\" || PLUGIN=\"\"",
        "[ \"$PLUGIN\" = \"exact\" ] \\",
        "RECEIPT_TMP=\"$(mktemp \"$APPROVALS_DIR/.napcat-link-registration.XXXXXXXX\" 2> /dev/null)\" || receipt_failed",
        "printf 'version=%s\\npath=%s\\ndate=%s\\n' \"$PLUGIN_VERSION\" \"$MARKETPLACE_ROOT\" \"$REGISTERED_AT\" > \"$RECEIPT_TMP\" || receipt_failed",
        "chmod 600 \"$RECEIPT_TMP\" || receipt_failed",
        "mv -f \"$RECEIPT_TMP\" \"$RECEIPT\" || receipt_failed",
    ]
    /// A step that ends in a backslash: its next line must refuse or stop.
    static let stops = ["|| refuse ", "|| die "]

    static func stepFailures(_ install: String) -> [String] {
        guard let shell = parts(install)?.shell else { return ["the script must hold the reader once"] }
        let code = topLevelLines(shell)
        var failures: [String] = []
        var positions: [Int] = []
        for step in steps {
            let at = code.indices.filter { code[$0].hasPrefix(step) }
            guard at.count == 1 else {
                failures.append("'\(step)' must stand exactly once, found \(at.count)")
                continue
            }
            positions.append(at[0])
            let next = at[0] + 1 < code.count ? code[at[0] + 1] : ""
            if step.hasSuffix("\\"), !stops.contains(where: { next.hasPrefix($0) }) { failures.append("'\(step)' no longer stops the run: '\(next)'") }
        }
        if positions != positions.sorted() { failures.append("the steps are out of order: \(positions)") }
        if code.contains(where: { $0.contains("|| true") || $0.contains("|| :") }) { failures.append("a failure is ignored") }
        return failures
    }

    @Test func theInstallerChecksFirstAndWritesTheReceiptLast() throws {
        let failures = Self.stepFailures(try House.read(Self.installPath))
        #expect(failures.isEmpty, "\(failures)")
    }

    /// Canaries: every step dropped, one at a time; and steps moved: the
    /// seal, the team and the receipt's folder after the registration,
    /// Info.plist and the manifests read before the seal, the receipt before
    /// the registration.
    @Test func theStepLockCatchesMutants() throws {
        let install = try House.read(Self.installPath)
        try #require(Self.stepFailures(install).isEmpty, "canary baseline must be clean")
        let all = House.lines(install)
        func index(_ prefix: String) throws -> Int {
            try #require(all.firstIndex { $0.trimmingCharacters(in: .whitespaces).hasPrefix(prefix) }, "no line starts '\(prefix)'")
        }
        for step in Self.steps {
            var mutant = all
            mutant.remove(at: try index(step))
            #expect(!Self.stepFailures(mutant.joined(separator: "\n")).isEmpty, "canary 'dropped: \(step)' must be caught")
        }
        /// `count` lines from the one that starts `from`, moved before the
        /// line that starts `to`.
        func moved(_ from: String, _ count: Int, before to: String) throws -> String {
            let start = try index(from)
            let block = Array(all[start..<(start + count)])
            var mutant = all
            mutant.removeSubrange(start..<(start + count))
            let target = try #require(mutant.firstIndex { $0.trimmingCharacters(in: .whitespaces).hasPrefix(to) })
            mutant.insert(contentsOf: block, at: target)
            return mutant.joined(separator: "\n")
        }
        let receipt = "# --- 7. The receipt ---"
        let mutants: [(String, String)] = [
            ("the seal after the registration", try moved("codesign --verify --strict \"$APP\"", 1, before: receipt)),
            ("the team after the registration", try moved("[ \"$APP_TEAM\" = ", 2, before: receipt)),
            ("the folder's link check after the registration", try moved("[ ! -L \"$APPROVALS_DIR\" ]", 1, before: receipt)),
            ("the bundle identifier before the seal", try moved("[ \"$FOUND_BUNDLE_IDENTIFIER\" = ", 1, before: "codesign --verify --strict \"$APP\"")),
            ("the manifests before the seal", try moved(Self.manifestLines[0], Self.manifestLines.count, before: "codesign --verify --strict \"$APP\"")),
            ("the receipt before the registration", try moved("RECEIPT_TMP=", 1, before: "MARKETPLACE=\"$(registered_marketplace)\"")),
            ("an unreadable list read as none", install.replacingOccurrences(
                of: "PLUGIN=\"$(registered_plugin)\" \\\n    || refuse ", with: "PLUGIN=\"$(registered_plugin)\" \\\n    || PLUGIN=\"none\" # ")),
            ("a failure ignored", install.replacingOccurrences(
                of: "[ \"$ADDED\" = \"ok\" ] \\\n        || die ", with: "[ \"$ADDED\" = \"ok\" ] \\\n        || true # ")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant != install, "canary setup '\(name)': target text must exist")
            #expect(!Self.stepFailures(mutant).isEmpty, "canary '\(name)' must be caught")
        }
    }

    /// Every folder on the way is in the list: the app and the nine inside
    /// it, then each one above it, up to `/`.
    @Test func everyFolderOnTheWayIsListed() throws {
        let code = Self.topLevelLines(try #require(Self.parts(try House.read(Self.installPath))).shell)
        let expected = ["FOLDERS=(", "\"$APP\"", "\"$APP/Contents\"", "\"$APP/Contents/MacOS\"", "\"$APP/Contents/Resources\"",
                        "\"$MARKETPLACE_ROOT\"", "\"$MARKETPLACE_ROOT/.claude-plugin\"", "\"$MARKETPLACE_ROOT/plugins\"", "\"$PLUGIN_ROOT\"",
                        "\"$PLUGIN_ROOT/.claude-plugin\"", "\"$PLUGIN_ROOT/hooks\"", ")", "ABOVE=\"$APP\"", "while [ \"$ABOVE\" != \"/\" ]; do",
                        "ABOVE=\"${ABOVE%/*}\"", "ABOVE=\"${ABOVE:-/}\"", "FOLDERS=(\"$ABOVE\" \"${FOLDERS[@]}\")", "done"]
        let start = try #require(code.firstIndex(of: expected[0]))
        #expect(Array(code[start...].prefix(expected.count)) == expected, "\(Array(code[start...].prefix(expected.count)))")
    }

    // MARK: - The way to the uninstaller's removals

    /// The uninstaller's branches from the first look for Claude Code to the
    /// receipt's removal, in order: each condition whole, and of each line
    /// that only reports, its first word.
    static let chain = [
        "if [ -z \"$CLAUDE_BIN\" ]; then", "leave",
        "elif ! MARKETPLACE=\"$(registered_marketplace)\" || ! PLUGIN=\"$(registered_plugin)\"; then", "leave",
        "else",
        "RECORDED=\"$(receipt_path)\" || RECORDED=\"\"",
        "case \"$PLUGIN\" in", "*\" elsewhere\"*)", "FAILURES", "esac",
        "case \"$PLUGIN\" in", "*\" foreign\"*) FAILURES", "esac",
        "if [ \"$MARKETPLACE\" = \"other\" ]; then", "leave",
        "elif [ \"$MARKETPLACE\" = \"none\" ] && [ \"${PLUGIN%% *}\" = \"none\" ]; then", "echo",
        "elif [ \"$MARKETPLACE\" != \"ours\" ]; then", "leave",
        "elif [ \"${PLUGIN%% *}\" = \"none\" ]; then", "leave",
        "elif [ \"$RECORDED\" != \"$MARKETPLACE_ROOT\" ]; then", "leave",
        "elif UNINSTALLED=\"$(" + uninstallCall + ")\" && [ \"$UNINSTALLED\" = \"ok\" ]; then", "echo", "FAILURES",
        "else", "leave", "fi", "fi",
        "if [ -L \"$APPROVALS_DIR\" ]; then", "FAILURES",
        "elif [ -n \"$KEEP_RECEIPT\" ]; then", "if [ -e \"$RECEIPT\" ] || [ -L \"$RECEIPT\" ]; then", "echo", "fi",
        "elif [ -L \"$RECEIPT\" ]; then", "FAILURES",
        "elif [ -f \"$RECEIPT\" ]; then", "if rm -f \"$RECEIPT\"; then", "echo", "else", "FAILURES", "fi",
        "elif [ -e \"$RECEIPT\" ]; then", "FAILURES",
        "else", "echo", "fi",
    ]
    /// What `leave` does: it lists the line and keeps the receipt.
    static let leave = ["leave() {", "FAILURES+=(\"$1\")", "KEEP_RECEIPT=1", "}"]
    /// How the uninstaller ends, whole: the declaration as the one entry,
    /// with no receipt there, is the step left for you; anything else is
    /// listed as errors. Both end with status 1.
    static let ending = [
        "if [ \"${#FAILURES[@]}\" -gt 0 ]; then",
        "echo \"\" >&2",
        "if [ \"${#FAILURES[@]}\" -eq 1 ] && [[ \"${FAILURES[0]}\" == *\"$MARKETPLACE_ADVICE\" ]] \\",
        "&& [ ! -e \"$RECEIPT\" ] && [ ! -L \"$RECEIPT\" ]; then",
        "echo \"${FAILURES[0]}\" >&2",
        "echo \"Finished. One step is left for you: see above.\" >&2",
        "exit 1",
        "fi",
        "echo \"uninstall-claude-plugin finished WITH ERRORS:\" >&2",
        "for failure in \"${FAILURES[@]}\"; do",
        "echo \"  - $failure\" >&2",
        "done",
        "exit 1",
        "fi",
        "echo \"Done. New Claude Code sessions start without the plugin.\"",
        "exit 0",
    ]
    /// The lines that name the advice, each by its start: where it is set,
    /// the two reports of a declared marketplace, and the end.
    static let advised = [
        "MARKETPLACE_ADVICE=\"This script never removes a marketplace's declaration. ",
        "leave \"left alone: the marketplace $MARKETPLACE_NAME is declared, at $MARKETPLACE_ROOT, without the plugin ",
        "FAILURES+=(\"the marketplace $MARKETPLACE_NAME is still declared, at $MARKETPLACE_ROOT. ",
        ending[2],
    ]

    static func chainFailures(_ uninstall: String) -> [String] {
        guard let shell = parts(uninstall)?.shell else { return ["the script must hold the reader once"] }
        let code = topLevelLines(shell), all = House.codeLines(shell)
        var failures: [String] = []
        guard let start = code.firstIndex(of: chain[0]), let stop = code.firstIndex(of: ending[0]), start < stop else { return ["the branches are not there"] }
        let found = code[start..<stop].map { line -> String in
            let report = House.captures(#"^((?:\*" foreign"\*\) )?(?:leave|echo|FAILURES))(?: |\+?=)"#, in: line).first
            guard let report else { return line }
            if line.contains("$(") || line.contains("`") { failures.append("a report runs a command: '\(line)'") }
            return report
        }
        if found != chain {
            let at = zip(found, chain).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? min(found.count, chain.count)
            failures.append("the branches differ from line \(at): \(found.dropFirst(at).prefix(2))")
        }
        for name in ["MARKETPLACE", "PLUGIN", "UNINSTALLED"] where all.filter({ House.matches($0, "(^|[\\s;&|(])" + name + "=") }).count != 1 {
            failures.append("\(name) must be read once")
        }
        let body = all.firstIndex(of: leave[0]).map { Array(all[$0...].prefix(leave.count)) }
        if body != leave { failures.append("leave is \(body ?? [])") }
        let kept = all.filter { $0.contains("KEEP_RECEIPT=") }
        if kept != ["KEEP_RECEIPT=\"\"", "KEEP_RECEIPT=1"] { failures.append("KEEP_RECEIPT is set by \(kept)") }
        if Array(code[stop...]) != ending { failures.append("the end is \(Array(code[stop...]))") }
        let advice = all.filter { $0.contains("MARKETPLACE_ADVICE") }
        if advice.count != advised.count || !zip(advice, advised).allSatisfy({ $0.0.hasPrefix($0.1) }) { failures.append("the advice stands in \(advice)") }
        return failures
    }

    /// The plugin is uninstalled at one place, reached only when both lists
    /// were read, the marketplace is NapCat's folder, the plugin is there at
    /// user scope and the receipt records that folder. The marketplace's
    /// declaration is removed nowhere: it is reported.
    @Test func theRemovalsStandBehindEveryCondition() throws {
        let failures = Self.chainFailures(try House.read(Self.uninstallPath))
        #expect(failures.isEmpty, "\(failures)")
    }

    /// Canaries: each condition dropped or ignored, the marketplace removed,
    /// a list read again, the declaration only printed or not reported, a
    /// failed step that no longer keeps the receipt, and a report that runs
    /// a command. Of the end: anything but the declaration alone shown as
    /// the step left, that step shown as a success, and the advice given for
    /// another report or set again.
    @Test func theRemovalLockCatchesMutants() throws {
        let uninstall = try House.read(Self.uninstallPath)
        try #require(Self.chainFailures(uninstall).isEmpty, "canary baseline must be clean")
        let edits: [(String, String, String)] = [
            ("no Claude Code", "if [ -z \"$CLAUDE_BIN\" ]; then", "if false; then"),
            ("a list unread", "|| ! PLUGIN=\"$(registered_plugin)\"; then", "|| ! { PLUGIN=\"$(registered_plugin)\" || PLUGIN=none; }; then"),
            ("another marketplace", "if [ \"$MARKETPLACE\" = \"other\" ]; then", "if false; then"),
            ("no marketplace", "elif [ \"$MARKETPLACE\" != \"ours\" ]; then", "elif false; then"),
            ("no plugin", "    elif [ \"${PLUGIN%% *}\" = \"none\" ]; then", "    elif false; then"),
            ("the receipt's folder", "elif [ \"$RECORDED\" != \"$MARKETPLACE_ROOT\" ]; then", "elif false; then"),
            ("the uninstall's answer", " && [ \"$UNINSTALLED\" = \"ok\" ]; then", "; then"),
            ("the marketplace removed", "        echo \"removed: the plugin", "        " + Self.removeCall + "\n        echo \"removed: the plugin"),
            ("the list read again", "        echo \"removed: the plugin", "        PLUGIN=\"$(registered_plugin)\"\n        echo \"removed: the plugin"),
            ("the declaration only printed", "FAILURES+=(\"the marketplace $MARKETPLACE_NAME is still declared",
             "echo (\"the marketplace $MARKETPLACE_NAME is still declared"),
            ("the declaration not reported", "        FAILURES+=(\"the marketplace $MARKETPLACE_NAME is still declared",
             "        # (\"the marketplace $MARKETPLACE_NAME is still declared"),
            ("one entry of any kind as the step left", "-eq 1 ] && [[ \"${FAILURES[0]}\" == *\"$MARKETPLACE_ADVICE\" ]] \\", "-eq 1 ] \\"),
            ("a second entry beside the step left", "[ \"${#FAILURES[@]}\" -eq 1 ] && [[", "[["),
            ("a receipt beside the step left", " \\\n        && [ ! -e \"$RECEIPT\" ] && [ ! -L \"$RECEIPT\" ]; then", "; then"),
            ("the step left as a success", "see above.\" >&2\n        exit 1", "see above.\" >&2\n        exit 0"),
            ("the advice on a failed step", "(any message of its own is above). $SEE_LISTS", "(any message of its own is above). $MARKETPLACE_ADVICE"),
            ("the advice set again", "RECORDED=\"$(receipt_path)\" ||", "MARKETPLACE_ADVICE=\"\"; RECORDED=\"$(receipt_path)\" ||"),
            ("a list's word set in a function", "    local found\n", "    local found\n    PLUGIN=\"exact\"\n"),
            ("the receipt not kept", "    KEEP_RECEIPT=1\n", ""),
            ("the receipt removed all the same", "elif [ -n \"$KEEP_RECEIPT\" ]; then", "elif false; then"),
            ("a report that runs a command", "echo \"removed: the plugin", "echo \"$(date) removed: the plugin"),
        ]
        for (name, target, replacement) in edits {
            let mutant = uninstall.replacingOccurrences(of: target, with: replacement)
            #expect(mutant != uninstall, "canary setup '\(name)': target text must exist")
            #expect(!Self.chainFailures(mutant).isEmpty, "canary '\(name)' must be caught")
        }
    }

    // MARK: - The suite that runs the scripts

    static let scriptTestPath = "Tests/NapCatTests/ReplyPluginInstallScriptTests.swift"
    /// This suite's own file.
    static let structurePath = "Tests/NapCatTests/ReplyPluginInstallStructureTests.swift"
    /// The programs its one runner starts, in order.
    static let programs = ["/bin/chmod", "/bin/chmod", "/bin/bash", "/usr/bin/codesign", "/usr/bin/codesign"]
    static let shellLine = "\"/bin/bash\", [copy] + arguments,"
    /// The file it calls the helper, and the check after each run.
    static let fixtureLine = "try write(helper, \"#!/bin/sh\\n: > \\\"\\(root)/helper-ran\\\"\\n\", mode: 0o755)"
    static let markLine = "#expect(!exists(root + \"/helper-ran\"), \"nothing runs the helper\")"
    static let placeDefinition = "static let placeLine = \"APP=\\\"/Applications/NapCat.app\\\"\""
    /// What it uses of other suites.
    static let members: Set<String> = [
        "ChannelInstallScriptTests.team", "ChannelInstallScriptTests.bundleIdentifier", "ChannelInstallScriptTests.idStub",
        "ChannelInstallScriptTests.locales", "ChannelInstallStructureTests.read", "ChannelInstallStructureTests.lines",
        "ChannelInstallStructureTests.matches", "ChannelInstallStructureTests.infoPlistPath", "SetupScriptTests.pinnedPathLine",
    ]

    /// The suite starts a process at one site, in one runner whose every
    /// call names its program; the shell is given the sandbox's copy; the
    /// file it calls the helper is its own text, which leaves a mark when
    /// run, and each run checks for the mark; it names no built helper and
    /// no installed app; and it uses the pinned members of other suites.
    static func runnerFailures(_ text: String) -> [String] {
        let lines = House.lines(text).map { $0.trimmingCharacters(in: .whitespaces) }
        let code = lines.filter { !$0.hasPrefix("//") }.joined(separator: "\n")
        var failures: [String] = []
        func pin(_ what: String, _ found: [String], _ expected: [String]) { if found != expected { failures.append("\(what): \(found)") } }
        func holding(_ word: String) -> [String] { lines.filter { $0.contains(word) } }

        pin("the process site", lines.filter { House.matches($0, #"\bProcess\b"#) }, ["let process = Process()"])
        pin("the programs", House.captures(#"\b(?:Self|ReplyPluginInstallScriptTests)\.start\(\s*"([^"\\]*)"\s*,"#, in: code), programs)
        let declared = House.count("static func start(_ path: String, _ arguments: [String],", in: code)
        if declared != 1 || House.captures(#"\b(start)\b"#, in: code).count != programs.count + 1 { failures.append("the runner is named elsewhere") }
        let shells = holding("\"/bin/bash\"")
        if shells.count != 1 || !shells[0].hasPrefix(shellLine) { failures.append("the shell is given \(shells)") }

        pin("the helper's file", holding("write(helper"), [fixtureLine])
        pin("the mark", holding("helper-ran"), [fixtureLine, markLine])
        if let mark = lines.firstIndex(of: markLine) {
            let functions = lines[..<mark].filter { $0.hasPrefix("func ") }
            if functions.last?.hasPrefix("func run(_ name: String") != true { failures.append("the mark is not checked in run") }
        }
        for word in ["copyItem", ".build", "dist/"] where !holding(word).isEmpty { failures.append("holds \(word): \(holding(word))") }
        let lowered = text.lowercased()
        for name in ["linkpaths.helper", "link_binary", "napcatlinktool"] where lowered.contains(name) { failures.append("names the built helper: \(name)") }
        pin("the place", holding("/Applications/NapCat.app"), [placeDefinition])
        let suites = House.captures(#"\b([A-Z][A-Za-z0-9]*Tests\b(?:\.[A-Za-z_][A-Za-z0-9_]*)?)"#, in: text)
        let used = Set(suites.filter { !$0.hasPrefix("ReplyPluginInstallScriptTests") })
        if used != members { failures.append("uses of other suites: \(used.symmetricDifference(members).sorted())") }
        return failures
    }

    @Test func theScriptSuiteStartsItsPinnedProgramsAlone() throws {
        let failures = Self.runnerFailures(try House.read(Self.scriptTestPath))
        #expect(failures.isEmpty, "\(failures)")
    }

    /// Canaries: a second process site, a program in a variable or another
    /// one, the runner under a second name, the shell given another file, the
    /// helper's file copied, the mark unchecked, a built helper or the
    /// installed app named, and more of another suite. Controls: a comment
    /// about a process, and a local renamed.
    @Test func theRunnerLockCatchesMutants() throws {
        let original = try House.read(Self.scriptTestPath)
        try #require(Self.runnerFailures(original).isEmpty, "canary baseline must be clean")
        let added: [(String, String)] = [
            ("a second process", "let second = Process()"),
            ("a process run at once", "let second = try Process.run(tool, arguments: [])"),
            ("the runner under a second name", "let second = ReplyPluginInstallScriptTests.start"),
            ("a build folder", "let built = \".build/release\""), ("the packaged app", "let built = \"dist/NapCat.app\""),
            ("the built helper's constant", "let built = LinkPaths.helper"), ("the tool by its name", "let built = \"NapCatLinkTool\""),
            ("the place again", "let place = \"/Applications/NapCat.app\""),
            ("a member of another suite", "let other = ChannelInstallScriptTests.installer"),
            ("another suite under a name", "typealias Other = LidGuardStructureTests"),
        ]
        var mutants = added.map { ($0.0, original + "\n" + $0.1 + "\n") }
        let edits: [(String, String, String)] = [
            ("a program in a variable", "Self.start(\"/usr/bin/codesign\", [\"--verify\", \"--strict\", \"-R\", requirement,",
             "Self.start(requirement, [\"--verify\", \"--strict\", \"-R\", requirement,"),
            ("another program", "start(\"/bin/chmod\", [\"-RN\"", "start(\"/bin/ls\", [\"-RN\""),
            ("the shell given another file", Self.shellLine, "\"/bin/bash\", [helper] + arguments,"),
            ("the helper's file copied", Self.fixtureLine, "try FileManager.default.copyItem(atPath: built, toPath: helper)"),
            ("the mark unchecked", Self.markLine, ""),
            ("the runner's declaration", "static func start(_ path: String,", "static func launch(_ path: String,"),
        ]
        mutants += edits.map { ($0.0, original.replacingOccurrences(of: $0.1, with: $0.2)) }
        for (name, mutant) in mutants {
            #expect(mutant != original, "canary setup '\(name)': target text must exist")
            #expect(!Self.runnerFailures(mutant).isEmpty, "canary '\(name)' must be caught")
        }
        let controls = [("a comment", original + "\n// Each process ends before its test does.\n"),
                        ("a local renamed", original.replacingOccurrences(of: "let resolved = realpath", with: "let physical = realpath"))]
        for (name, control) in controls {
            #expect(control != original, "control setup '\(name)': target text must exist")
            #expect(Self.runnerFailures(control).isEmpty, "over-match '\(name)': \(Self.runnerFailures(control))")
        }
    }

    // MARK: - The values the rest of the tree holds too

    /// The two scripts, and every text their values are held to.
    struct Tree {
        var install, uninstall, channelInstaller, makefile, releaseCheck: String
        var marketplace, plugin, hooks: String

        init() throws {
            install = try House.read(ReplyPluginInstallStructureTests.installPath)
            uninstall = try House.read(ReplyPluginInstallStructureTests.uninstallPath)
            channelInstaller = try House.read(House.installPath)
            makefile = try House.read(House.makefilePath)
            releaseCheck = try House.read(House.checkPath)
            let manifests: [String] = try ReplyPluginStructureTests.files.prefix(3).map {
                try House.read(ReplyPluginStructureTests.marketplaceFolder + "/" + $0)
            }
            (marketplace, plugin, hooks) = (manifests[0], manifests[1], manifests[2])
        }
    }
    struct Manifest: Decodable {
        let name: String?, version: String?, plugins: [Entry]?, modules: [String]?
        struct Entry: Decodable { let name: String, source: String }
        init(_ text: String) throws { self = try JSONDecoder().decode(Manifest.self, from: Data(text.utf8)) }
    }

    /// A script's constant with the folders it is built from put in.
    static func value(_ name: String, _ script: String) -> String {
        resolved(ApprovalFloorTests.shellValue(name, script), script)
    }
    static func resolved(_ text: String, _ script: String) -> String {
        ["PLUGIN_ROOT", "MARKETPLACE_ROOT", "APP"].reduce(text) {
            $0.replacingOccurrences(of: "$" + $1, with: ApprovalFloorTests.shellValue($1, script))
        }
    }

    /// The team and the requirement are the channel installer's lines; the
    /// helper's identifier is the Makefile's and the release check's; the
    /// place, the helper and both folders are the link's own; the names, the
    /// plugin's folder and its one module are the committed manifests', and
    /// the plugin's version has the accepted form.
    static func valueFailures(_ tree: Tree) throws -> [String] {
        var failures: [String] = []
        func same(_ what: String, _ found: String, _ expected: String) {
            if found.isEmpty || found != expected { failures.append("\(what) is '\(found)', not '\(expected)'") }
        }
        for name in ["TEAM_IDENTIFIER=", "TEAM_REQUIREMENT="] {
            let own: [String] = House.lines(tree.install).filter { $0.hasPrefix(name) }
            let theirs: [String] = House.lines(tree.channelInstaller).filter { $0.hasPrefix(name) }
            if own.count != 1 || own != theirs { failures.append("\(name) is \(own), not \(theirs)") }
        }
        let identifier: String = value("LINK_IDENTIFIER", tree.install)
        same("the Makefile's link identifier", ApprovalFloorTests.makeValue("LINK_IDENTIFIER", tree.makefile), identifier)
        same("the release check's link identifier", value("LINK_IDENTIFIER", tree.releaseCheck), identifier)

        let marketplace = try Manifest(tree.marketplace), plugin = try Manifest(tree.plugin), hooks = try Manifest(tree.hooks)
        for script in [tree.install, tree.uninstall] {
            same("the place", value("APP", script), LinkPaths.app)
            same("the marketplace folder", value("MARKETPLACE_ROOT", script), LinkPaths.marketplaceRoot)
            same("the plugin's folder", value("PLUGIN_ROOT", script), LinkPaths.pluginRoot)
            same("the marketplace's name", value("MARKETPLACE_NAME", script), marketplace.name ?? "")
            same("the plugin's name", value("PLUGIN_NAME", script), plugin.name ?? "")
        }
        same("the helper", value("LINK_HELPER", tree.install), LinkPaths.helper)
        let entries: [Manifest.Entry] = marketplace.plugins ?? []
        if entries.count != 1 { failures.append("the marketplace holds \(entries.count) plugins") }
        same("the plugin's name in the marketplace", entries.first?.name ?? "", value("PLUGIN_NAME", tree.install))
        let source: String = value("PLUGIN_SOURCE", tree.install), module: String = value("PLUGIN_MODULE", tree.install)
        same("the plugin's source", entries.first?.source ?? "", source)
        same("the source's folder", LinkPaths.marketplaceRoot + source.dropFirst(), LinkPaths.pluginRoot)
        if hooks.modules != [module] { failures.append("the modules are \(hooks.modules ?? []), not \(module)") }
        same("the module's file", LinkPaths.pluginRoot + "/hooks" + module.dropFirst(), resolved(String(pluginFiles[4].dropFirst().dropLast()), tree.install))
        let version: String = plugin.version ?? ""
        same("the plugin's version", version, ReplyPluginStructureTests.pluginVersionPin)
        let forms: [String] = House.captures(#"\[\[ "\$PLUGIN_VERSION" =~ (\S+) \]\]"#, in: tree.install)
        if forms.count != 1 || !House.matches(version, forms[0]) { failures.append("the version \(version) has not the accepted form \(forms)") }
        return failures
    }

    /// What the bundle ships is what the installer checks: the helper, put
    /// there as an executable file, and the plugin's four files, by the
    /// lines that copy them and the release check's own; and the helper's
    /// hardened-runtime flag is read by one expression in both scripts.
    static func bundleFailures(_ tree: Tree) -> [String] {
        var failures: [String] = []
        let makefile: [String] = House.lines(tree.makefile), check: [String] = House.codeLines(tree.releaseCheck)
        func once(_ line: String, in lines: [String], _ file: String) {
            if lines.filter({ $0 == line }).count != 1 { failures.append("\(file) must hold '\(line)' once") }
        }
        let shipped: [String] = pluginFiles.dropFirst().dropLast().map { resolved(String($0.dropFirst().dropLast()), tree.install) }
        let expected: [String] = ReplyPluginStructureTests.files.map { LinkPaths.marketplaceRoot + "/" + $0 }
        if shipped != expected { failures.append("the plugin's files are \(shipped)") }
        for line in House.pluginCopies + House.pluginComparisons + [House.installLink] { once(line, in: makefile, "the Makefile") }
        for line in House.checkPluginWhole { if !check.contains(line) { failures.append("the release check lost '\(line)'") } }
        once(House.checkLinkPath, in: check, "the release check")
        let flags = #"sed -n 's/^CodeDirectory .* flags=0x[0-9a-f]*(\([^)]*\)).*$/\1/p' <<< "#
        for (file, text) in [("the installer", tree.install), ("the release check", tree.releaseCheck)] where House.count(flags, in: text) != 1 {
            failures.append("\(file) must read the runtime flag by '\(flags)'")
        }
        return failures
    }

    /// The helper's entitlements, in three places: the build signs it with
    /// none, the release check refuses a helper that has any, and the
    /// installer refuses a helper for which codesign prints any.
    static func entitlementFailures(_ tree: Tree) -> [String] {
        var failures: [String] = []
        if House.lines(tree.makefile).filter({ $0 == House.signLink }).count != 1 { failures.append("the Makefile must sign the helper by '\(House.signLink)'") }
        let checked: [String] = House.functionBody(House.checkLinkFunctionHead, in: tree.releaseCheck) ?? []
        let rules: [String] = House.checkLinkRules.filter { $0.contains("link.plist") }
        let own: [String] = House.codeLines(tree.install)
        let refusals: [String] = helperLines.filter { $0.contains("HELPER_ENTITLEMENTS") }
        if rules.count != 2 || refusals.count != 2 { failures.append("vacuity: \(rules), \(refusals)") }
        for rule in rules where !checked.contains(rule) { failures.append("the release check lost '\(rule)'") }
        for line in refusals where !own.contains(line) { failures.append("the installer lost '\(line)'") }
        return failures
    }

    static func treeFailures(_ tree: Tree) throws -> [String] {
        try valueFailures(tree) + bundleFailures(tree) + entitlementFailures(tree)
    }

    @Test func theScriptsValuesAreTheTreesOwn() throws {
        let failures = try Self.treeFailures(try Tree())
        #expect(failures.isEmpty, "\(failures)")
        let committed: [String] = try ReplyPluginStructureTests.listing(ReplyPluginStructureTests.url(ReplyPluginStructureTests.marketplaceFolder))
        let listed: [String] = ReplyPluginStructureTests.files.sorted()
        #expect(committed == listed, "the committed folder holds \(committed)")
    }

    /// Canaries: each shared value drifted in one place alone.
    @Test func theSharedValueLockCatchesEveryDrift() throws {
        let tree = try Tree()
        try #require(try Self.treeFailures(tree).isEmpty, "canary baseline must be clean")
        typealias Text = WritableKeyPath<Tree, String>
        let edits: [(String, Text, String, String)] = [
            ("the channel installer's team", \.channelInstaller, "TEAM_IDENTIFIER=\"HJSC", "TEAM_IDENTIFIER=\"ABCD"),
            ("the channel installer's requirement", \.channelInstaller, "TEAM_REQUIREMENT=\"anchor apple generic", "TEAM_REQUIREMENT=\"anchor apple"),
            ("the installer's requirement", \.install, "TEAM_REQUIREMENT=\"anchor apple generic", "TEAM_REQUIREMENT=\"anchor apple"),
            ("the Makefile's identifier", \.makefile, "LINK_IDENTIFIER := com.muratalkan.napcat.link", "LINK_IDENTIFIER := com.muratalkan.napcat.reply"),
            ("the release check's identifier", \.releaseCheck, "\nLINK_IDENTIFIER=\"com.", "\nLINK_IDENTIFIER=\"org."),
            ("the installer's helper", \.install, "LINK_HELPER=\"$APP/Contents/MacOS/", "LINK_HELPER=\"$APP/Contents/Helpers/"),
            ("the uninstaller's place", \.uninstall, "APP=\"/Applications/NapCat.app\"", "APP=\"/Applications/Other.app\""),
            ("the marketplace's name", \.marketplace, "\"name\": \"napcat-app\"", "\"name\": \"napcat-apps\""),
            ("the plugin's name in the marketplace", \.marketplace, "\"name\": \"napcat\"", "\"name\": \"napcat2\""),
            ("the plugin's source", \.marketplace, "\"./plugins/napcat\"", "\"./plugins/other\""),
            ("the plugin's own name", \.plugin, "\"name\": \"napcat\"", "\"name\": \"napcat2\""),
            ("a version of two numbers", \.plugin, "\"version\": \"1.0.0\"", "\"version\": \"1.0\""),
            ("the version's form", \.install, "=~ ^[0-9]{1,9}[.]", "=~ ^v[0-9]{1,9}[.]"),
            ("another module", \.hooks, "\"./register.js\"", "\"./other.js\""),
            ("a second module", \.hooks, "\"./register.js\"", "\"./register.js\", \"./other.js\""),
            ("the helper installed without its execute bit", \.makefile, House.installLink, House.installLink.replacingOccurrences(of: "0755", with: "0644")),
            ("a file no longer copied", \.makefile, House.pluginCopies[2] + "\n", ""),
            ("a file the release check skips", \.releaseCheck, " plugins/napcat/hooks/register.js; do", "; do"),
            ("the runtime flag read another way", \.releaseCheck, "flags=0x[0-9a-f]*", "flags=0x[0-9]*"),
            ("the helper signed with entitlements", \.makefile, "$(CODESIGN) --identifier $(LINK_IDENTIFIER)",
             "$(CODESIGN) --entitlements \"$(ENTITLEMENTS)\" --identifier $(LINK_IDENTIFIER)"),
            ("the release check's entitlements rule", \.releaseCheck, "\"$WORK/link.plist\" | jq -c .)\" != \"{}\" ]; then", "\"$WORK/link.plist\" | jq -c .)\" = \"\" ]; then"),
            ("the installer's entitlements rule", \.install, "[ -z \"$HELPER_ENTITLEMENTS\" ] || refuse", "[ -n \"$HELPER_ENTITLEMENTS\" ] || refuse"),
        ]
        for (name, text, target, replacement) in edits {
            var mutant = tree
            mutant[keyPath: text] = tree[keyPath: text].replacingOccurrences(of: target, with: replacement)
            #expect(mutant[keyPath: text] != tree[keyPath: text], "canary setup '\(name)': target text must exist")
            let failures = try Self.treeFailures(mutant)
            #expect(!failures.isEmpty, "canary '\(name)' must be caught")
        }
    }

    // MARK: - The receipt

    /// The receipt's name is one string in both scripts, and the temporary
    /// file beside it carries the same name. Neither script names the file
    /// that arms replies.
    @Test func theReceiptsNameIsOneString() throws {
        let name = "napcat-link-registration"
        for path in Self.scriptPaths {
            let shell = try #require(Self.parts(try House.read(path))).shell
            let naming = House.codeLines(shell).filter { $0.contains(name) }
            let expected = path == Self.installPath ? 2 : 1
            #expect(naming.count == expected && naming.first == "RECEIPT=\"$APPROVALS_DIR/\(name)\"", "\(path): \(naming)")
        }
        let install = try House.read(Self.installPath)
        #expect(!House.codeLines(install).contains { $0.contains("napcat-reply-armed") }, "the installer arms nothing")
        #expect(!House.codeLines(try House.read(Self.uninstallPath)).contains { $0.contains("napcat-reply-armed") })
    }
}
