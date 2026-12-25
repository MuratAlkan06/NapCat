// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import Testing
@testable import NapCat

/// Locks the USER-RUN, root-run installer scripts to the app's closed
/// privileged surface (pre-publication security audit, findings F1 + F2,
/// 2026-10-19). Neither script is ever EXECUTED here — both are strictly
/// user-run, as root. Every rule is a pure lint over the script TEXT, read at
/// test time, so each one is canary-proven in-suite against mutated copies
/// (the ClaudeBusyHookScriptTests pattern).
///
/// F1 — PrivilegedCommandTests pins the enum to literals retyped in that test,
/// but nothing read scripts/setup.sh, the file that actually writes
/// /etc/sudoers.d/napcat: a PR could widen an entry to `smc -k * -w *` and the
/// suite stayed green. Now the sudoers heredoc and the failsafe LaunchAgent's
/// ProgramArguments are parsed out of the script and must byte-match
/// `PrivilegedCommand` (per architecture branch, no wildcards).
///
/// F2 — root must never write through a path the invoking user controls: the
/// symlink refusal and the `sudo -u` home writes in setup.sh (and the matching
/// guard in uninstall.sh) are lint-locked.
///
/// F-6 (issue #103) — the SUDO_USER check. Its one pure function is the only
/// script text ever RUN here: extracted from both scripts and fed synthetic
/// names (multi-line ones included) in a bare `bash -c`.
struct SetupScriptTests {
    // MARK: Paths + text helpers

    private static func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)  // Tests/NapCatTests/<this file>
            .deletingLastPathComponent() // Tests/NapCatTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }
    private static var setupURL: URL { repoRoot().appendingPathComponent("scripts/setup.sh") }
    private static var uninstallURL: URL { repoRoot().appendingPathComponent("scripts/uninstall.sh") }

    private static func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    /// The script's lines as the shell reads them: each ends at a line feed
    /// byte, and a carriage return in front of it stays on its line. A NUL is
    /// dropped, as the shell drops it. The three characters Unicode equates
    /// with `;`, a backtick and `K` stand as U+FFFD, so a line equals an ASCII
    /// text only byte for byte.
    private static func lines(_ script: String) -> [String] {
        var text = script
        for lookAlike in ["\u{37E}", "\u{1FEF}", "\u{212A}"] {
            text = text.replacingOccurrences(of: lookAlike, with: "\u{FFFD}", options: .literal)
        }
        let scalars = text.unicodeScalars.filter { $0.value != 0 }
        return scalars.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
    }

    /// A line without the blanks and tabs around it, the two characters the
    /// shell skips there. Any other white space is part of a word and stays.
    private static func trimmed(_ line: String) -> String {
        line.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
    }

    /// Executable lines: trimmed, non-blank, not a full-line shell comment.
    /// Heredoc bodies are included; no rule that uses this matches them.
    private static func codeLines(_ script: String) -> [String] {
        lines(script)
            .map { trimmed($0) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    /// Whether `pattern` matches anywhere in `line`, whatever follows the
    /// match: asked of the NSString, whose ranges may end at any code unit.
    private static func matches(_ line: String, _ pattern: String) -> Bool {
        (line as NSString).range(of: pattern, options: .regularExpression).location != NSNotFound
    }

    // MARK: - F1: the sudoers entries

    /// The exact user spec every entry carries: the invoking user, run as root
    /// ONLY, no password. Any other sudoers line in the heredoc is a failure.
    static let entryPrefix = "$TARGET_USER ALL=(root) NOPASSWD: "

    /// Granted on every Mac, Intel included: stay awake.
    static let everyMacCommands: Set<PrivilegedCommand> = [.stayAwakeOn, .stayAwakeOff]
    /// Granted only inside the `IS_ARM64` branch: charge limiting.
    static let appleSiliconOnlyCommands: Set<PrivilegedCommand> = [
        .chargingDisableCH0B, .chargingDisableCH0C, .chargingDisableCHTE,
        .chargingEnableCH0B, .chargingEnableCH0C, .chargingEnableCHTE,
    ]

    /// Sudoers wildcard, negation, list separator and the ALL alias, plus the
    /// glob/regex/escape/quote characters: any of them widens (or empties) an
    /// exact-argument entry, so none may appear in a granted command part.
    static let forbiddenCommandTokens = ["*", "ALL", "!", ",", "?", "[", "]", "\\", "^", "$", "\""]

    /// The only line outside the heredoc allowed to mention `NOPASSWD:` — the
    /// closing summary, which READS the installed file and writes nothing.
    static let sudoersSummaryLine = #"grep "^$TARGET_USER" "$SUDOERS_FILE" | sed -e "s/^$TARGET_USER ALL=(root) NOPASSWD: /    /""#

    /// What the sudoers block of a setup.sh text grants, per branch, plus
    /// every violation found while parsing it.
    struct SudoersGrant {
        var everyMac: [PrivilegedCommand] = []
        var appleSiliconOnly: [PrivilegedCommand] = []
        var blockLines: ClosedRange<Int>?
        var failures: [String] = []
    }

    static func parseSudoersGrant(_ script: String) -> SudoersGrant {
        var grant = SudoersGrant()
        let all = lines(script)
        let trimmed = all.map { Self.trimmed($0) }

        // The ONE block that generates the sudoers file: `{ … } > "$TMP"`.
        guard let end = trimmed.firstIndex(of: #"} > "$TMP""#),
              let start = trimmed[..<end].lastIndex(of: "{") else {
            grant.failures.append(#"sudoers block `{ … } > "$TMP"` not found (the lock would be vacuous)"#)
            return grant
        }
        grant.blockLines = start...end

        let commandByLine = Dictionary(
            PrivilegedCommand.allCases.map { ($0.argv.joined(separator: " "), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var inHeredoc = false
        var inArm64 = false
        var sawArm64Branch = false
        for index in (start + 1)..<end {
            let raw = all[index]
            if inHeredoc {
                if raw == "EOF" { inHeredoc = false; continue }
                // The heredoc is UNQUOTED: a `$(…)` or backtick anywhere in it
                // (comments included) would run as root while the file is
                // generated. The one expansion allowed is the entry prefix;
                // the rest of the line is read byte for byte, as the shell
                // reads it: no `$` (0x24) and no backtick (0x60).
                let afterUser = raw.hasPrefix("$TARGET_USER ") ? String(raw.dropFirst("$TARGET_USER".count)) : raw
                if afterUser.utf8.contains(0x24) || afterUser.utf8.contains(0x60) {
                    grant.failures.append("shell expansion in the sudoers heredoc: '\(raw)'")
                }
                if raw.utf8.last == 0x5C {  // a backslash
                    grant.failures.append("line continuation in the sudoers heredoc: '\(raw)'")
                }
                // Blank lines and plain `# ` comments only. `#include`,
                // `#includedir` and `#<uid> …` are sudoers DIRECTIVES/RULES,
                // not comments — they fall through and fail as non-entries.
                if raw.isEmpty || raw.hasPrefix("# ") { continue }
                guard raw.hasPrefix(Self.entryPrefix) else {
                    grant.failures.append("not a canonical '\(Self.entryPrefix)<command>' entry: '\(raw)'")
                    continue
                }
                let command = String(raw.dropFirst(Self.entryPrefix.count))
                for part in command.split(separator: " ", omittingEmptySubsequences: false) {
                    for token in Self.forbiddenCommandTokens where part.contains(token) {
                        grant.failures.append("forbidden '\(token)' in granted command '\(command)'")
                    }
                }
                guard let granted = commandByLine[command] else {
                    grant.failures.append("granted command is not a PrivilegedCommand argv: '\(command)'")
                    continue
                }
                if inArm64 { grant.appleSiliconOnly.append(granted) } else { grant.everyMac.append(granted) }
                continue
            }
            // Outside a heredoc the block may hold only its known skeleton.
            switch trimmed[index] {
            case "cat <<EOF":
                inHeredoc = true
            case #"if [ "$IS_ARM64" = "1" ]; then"#:
                if inArm64 || sawArm64Branch { grant.failures.append("more than one IS_ARM64 branch in the sudoers block") }
                inArm64 = true
                sawArm64Branch = true
            case "fi":
                if !inArm64 { grant.failures.append("unbalanced 'fi' in the sudoers block") }
                inArm64 = false
            default:
                grant.failures.append("unexpected code in the sudoers block: '\(trimmed[index])'")
            }
        }
        if inHeredoc { grant.failures.append("unterminated heredoc in the sudoers block") }
        if !sawArm64Branch { grant.failures.append("no IS_ARM64 branch in the sudoers block (the per-arch lock would be vacuous)") }
        return grant
    }

    /// Every violation of the sudoers lock in a setup.sh text; empty == locked.
    static func sudoersLintFailures(_ script: String) -> [String] {
        let grant = parseSudoersGrant(script)
        var failures = grant.failures
        guard let block = grant.blockLines else { return failures }

        // Per architecture branch: exactly the expected set, no duplicates.
        if grant.everyMac.count != everyMacCommands.count || Set(grant.everyMac) != everyMacCommands {
            failures.append("every-Mac (Intel) entries \(grant.everyMac) != the \(everyMacCommands.count) stay-awake commands")
        }
        if grant.appleSiliconOnly.count != appleSiliconOnlyCommands.count
            || Set(grant.appleSiliconOnly) != appleSiliconOnlyCommands {
            failures.append("IS_ARM64 entries \(grant.appleSiliconOnly) != the \(appleSiliconOnlyCommands.count) charge-control commands")
        }

        let all = lines(script)
        for index in all.indices where !block.contains(index) {
            let line = trimmed(all[index])
            guard !line.hasPrefix("#") else { continue }
            // No passwordless grant may be written from anywhere else.
            if line.contains("NOPASSWD:") && line != sudoersSummaryLine {
                failures.append("NOPASSWD: outside the sudoers heredoc: '\(line)'")
            }
        }
        let code = codeLines(script)
        // One sudoers destination, defined once…
        let sudoersPaths = code.filter { $0.contains("/etc/sudoers") }
        if sudoersPaths != [#"SUDOERS_FILE="/etc/sudoers.d/napcat""#] {
            failures.append("sudoers paths in code must be exactly the SUDOERS_FILE definition: \(sudoersPaths)")
        }
        // …installed from $TMP, which only the parsed block writes.
        let tmpWrites = code.filter { matches($0, #">>?[ \t]*"\$TMP""#) }
        if tmpWrites != [#"} > "$TMP""#] {
            failures.append(#"$TMP must be written only by the parsed block: "# + "\(tmpWrites)")
        }
        let sudoersInstalls = code.filter { $0.contains("install") && LidGuardStructureTests.holds(#""$SUDOERS_FILE""#, in: $0) }
        if sudoersInstalls != [#"/usr/bin/install -m 0440 -o root -g wheel "$TMP" "$SUDOERS_FILE""#] {
            failures.append("the sudoers file must be installed from $TMP, 0440 root:wheel, once: \(sudoersInstalls)")
        }
        return failures
    }

    @Test func setupGrantsExactlyThePrivilegedCommandSetPerArchitecture() throws {
        let script = try Self.read(Self.setupURL)
        try #require(script.contains("USER-RUN ONLY, as root:   sudo ./scripts/setup.sh"))  // path-drift guard

        let failures = Self.sudoersLintFailures(script)
        #expect(failures.isEmpty, "setup.sh sudoers lock violations: \(failures)")

        // Intel: the two stay-awake entries only. Apple Silicon: those plus the
        // six charge-control entries — eight, the whole closed enum.
        let grant = Self.parseSudoersGrant(script)
        #expect(grant.everyMac.count == 2)
        #expect(grant.everyMac.count + grant.appleSiliconOnly.count == 8)
        #expect(Set(grant.everyMac + grant.appleSiliconOnly) == Set(PrivilegedCommand.allCases))

        // The partition this lock checks against must cover the enum exactly —
        // a new case fails here until it is deliberately placed in a branch.
        #expect(Self.everyMacCommands.isDisjoint(with: Self.appleSiliconOnlyCommands))
        #expect(Self.everyMacCommands.union(Self.appleSiliconOnlyCommands) == Set(PrivilegedCommand.allCases))

        // The granted argv strings themselves carry no sudoers wildcard.
        for command in PrivilegedCommand.allCases {
            for part in command.argv {
                for token in Self.forbiddenCommandTokens {
                    #expect(!part.contains(token), "\(command) argv part '\(part)' contains '\(token)'")
                }
            }
        }
    }

    /// Canary: every way of widening the grant must trip the lock — including
    /// the audit's own example, `smc -k * -w *`.
    @Test func sudoersLockCatchesWideningMutants() throws {
        let original = try Self.read(Self.setupURL)
        try #require(Self.sudoersLintFailures(original).isEmpty, "canary baseline must be clean")

        let pmsetOn = "NOPASSWD: /usr/bin/pmset -a disablesleep 1\n"
        let pmsetOff = "NOPASSWD: /usr/bin/pmset -a disablesleep 0\n"
        let ch0bDisable = "$TARGET_USER ALL=(root) NOPASSWD: /usr/local/napcat/smc -k CH0B -w 02\n"
        let comment = "# Remove with: sudo ./scripts/uninstall.sh\n"
        let visudoCheck = #"if ! /usr/sbin/visudo -cf "$TMP"; then"#
        let mutants: [(String, String, String)] = [
            ("wildcard smc write (audit example)",
             "smc -k CHTE -w 00000000", "smc -k * -w *"),
            ("extra command appended to an entry",
             pmsetOn, "NOPASSWD: /usr/bin/pmset -a disablesleep 1, /bin/sh\n"),
            ("runas widened to ALL",
             "ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1", "ALL=(ALL) NOPASSWD: /usr/bin/pmset -a disablesleep 1"),
            ("blanket NOPASSWD: ALL rule added",
             pmsetOff, pmsetOff + "$TARGET_USER ALL=(root) NOPASSWD: ALL\n"),
            ("#includedir directive disguised as a comment",
             pmsetOff, pmsetOff + "#includedir /tmp/napcat\n"),
            ("#uid rule disguised as a comment",
             pmsetOff, pmsetOff + "#0 ALL=(ALL) NOPASSWD: ALL\n"),
            ("command substitution in a heredoc comment",
             "# Remove with: sudo ./scripts/uninstall.sh\n", "# Remove with: $(touch /tmp/napcat-pwn)\n"),
            ("command substitution behind a joining letter",
             comment, "# Remove with: \u{D4E}$(touch /tmp/napcat-pwn)\n"),
            ("expansion whose $ carries a combining mark",
             comment, "# Remove with: $\u{301}\n"),
            ("backticks that carry a combining mark",
             comment, "# Remove with: `\u{301}; touch /tmp/napcat-pwn`\u{301}\n"),
            ("line continuation behind a joining letter",
             comment, "# Remove with: \u{D4E}\\\n"),
            ("line continuation in front of a NUL",
             comment, "# Remove with: \\\0\n"),
            ("heredoc opener whose delimiter ends in a no-break space",
             "cat <<EOF\n", "cat <<EOF\u{A0}\n"),
            ("rule on the line after a carriage return and a line feed",
             comment, "# Remove with:\r\nsomeone ALL=(ALL) NOPASSWD: ALL\n"),
            ("heredoc closed and reopened between carriage returns",
             comment, "# Remove with:\r\nEOF\n# a\r\ntouch /tmp/napcat-pwn\n# b\r\ncat <<EOF\n"),
            ("negated (any-but) entry",
             "/usr/bin/pmset -a disablesleep 0\nEOF", "!/usr/bin/pmset -a disablesleep 0\nEOF"),
            ("duplicate entry",
             pmsetOn, pmsetOn + "$TARGET_USER ALL=(root) " + pmsetOn),
            ("charge-control entry moved into the Intel (every-Mac) branch",
             pmsetOff + "EOF", pmsetOff + ch0bDisable + "EOF"),
            ("NOPASSWD grant written outside the heredoc",
             #"if ! /usr/sbin/visudo -cf "$TMP"; then"#,
             #"echo "$TARGET_USER ALL=(root) NOPASSWD: /bin/sh" >> "$TMP""# + "\n" + #"if ! /usr/sbin/visudo -cf "$TMP"; then"#),
            ("second writer behind a no-break space and a #",
             visudoCheck, "\u{A0}# || cat /tmp/napcat >> \"$TMP\"\n" + visudoCheck),
            ("sudoers file installed under a second name",
             visudoCheck, "/usr/bin/install -m 0440 /tmp/napcat \"$SUDOERS_FILE\"\u{301}\n" + visudoCheck),
            ("second sudoers file",
             #"SMC_DIR="/usr/local/napcat""#, #"EXTRA_SUDOERS="/etc/sudoers.d/napcat-extra""# + "\n" + #"SMC_DIR="/usr/local/napcat""#),
        ]
        for (name, target, replacement) in mutants {
            let mutant = original.replacingOccurrences(of: target, with: replacement)
            #expect(mutant != original, "canary setup '\(name)': target text must exist")
            #expect(!Self.sudoersLintFailures(mutant).isEmpty, "canary '\(name)' was NOT caught by the sudoers lock")
        }

        // A MOVED entry (no duplicate; every line still a valid argv) passes
        // exact matching — pin that the per-branch rule is what catches it.
        let moved = original.replacingOccurrences(of: ch0bDisable, with: "")
            .replacingOccurrences(of: pmsetOff + "EOF", with: pmsetOff + ch0bDisable + "EOF")
        let movedFailures = Self.sudoersLintFailures(moved)
        #expect(movedFailures.contains { $0.contains("every-Mac") } && movedFailures.contains { $0.contains("IS_ARM64 entries") },
                "a charge-control entry moved to the Intel branch must fail the per-architecture rule: \(movedFailures)")
    }

    // MARK: - F1: the failsafe LaunchAgent

    static let agentHeredocOpener = #"cat > "$TMP_AGENT" <<EOF"#

    /// Every violation of the LaunchAgent lock in a setup.sh text; empty == locked.
    static func failsafeAgentLintFailures(_ script: String) -> [String] {
        var failures: [String] = []
        let all = lines(script)
        let openers = all.indices.filter { trimmed(all[$0]) == agentHeredocOpener }
        guard openers.count == 1, let open = openers.first,
              let close = all[(open + 1)...].firstIndex(of: "EOF") else {
            return ["exactly one `\(agentHeredocOpener)` … `EOF` heredoc expected (the lock would be vacuous)"]
        }
        let body = all[(open + 1)..<close]
        // Read byte for byte, as the shell reads it: no `$` (0x24), no backtick (0x60).
        if body.contains(where: { $0.utf8.contains(0x24) || $0.utf8.contains(0x60) }) {
            failures.append("shell expansion inside the UNQUOTED agent heredoc (it would run as root at generation time)")
        }
        // No backslash (0x5C) and no byte 0x01 either: the file written is the
        // text parsed below, byte for byte.
        if body.contains(where: { $0.utf8.contains(0x5C) || $0.utf8.contains(0x01) }) {
            failures.append("a backslash or a byte 0x01 inside the UNQUOTED agent heredoc (the file written must be the text linted here)")
        }
        let data = Data(body.joined(separator: "\n").utf8)
        guard let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else {
            return failures + ["the agent heredoc is not a property-list dictionary"]
        }
        // No `Program`, no extra triggers or environment — just the one-shot.
        if Set(plist.keys) != ["Label", "ProgramArguments", "RunAtLoad"] {
            failures.append("agent keys \(plist.keys.sorted()) != exactly Label, ProgramArguments, RunAtLoad")
        }
        if plist["Label"] as? String != "com.napcat.failsafe" {
            failures.append("agent Label is not com.napcat.failsafe")
        }
        let arguments = plist["ProgramArguments"] as? [String]
        if arguments != PrivilegedCommand.stayAwakeOff.sudoArgv {
            failures.append("agent ProgramArguments \(arguments ?? []) != \(PrivilegedCommand.stayAwakeOff.sudoArgv)")
        }
        if plist["RunAtLoad"] as? Bool != true {
            failures.append("agent RunAtLoad is not true")
        }
        // The file installed is the file linted: only this heredoc writes it.
        let redirects = codeLines(script).filter { matches($0, #">>?[ \t]*"\$TMP_AGENT""#) }
        if redirects != [agentHeredocOpener] {
            failures.append(#"$TMP_AGENT must be written only by the linted heredoc: "# + "\(redirects)")
        }
        return failures
    }

    @Test func failsafeAgentRunsExactlyTheStayAwakeOffRevert() throws {
        let failures = Self.failsafeAgentLintFailures(try Self.read(Self.setupURL))
        #expect(failures.isEmpty, "setup.sh LaunchAgent lock violations: \(failures)")
        // Spelled out once: the agent's argv is the non-interactive revert.
        #expect(PrivilegedCommand.stayAwakeOff.sudoArgv
                == ["/usr/bin/sudo", "-n", "/usr/bin/pmset", "-a", "disablesleep", "0"])
    }

    /// Canary: the LaunchAgent lock must catch a changed revert, a dropped
    /// `-n`, an injected `Program`, shell expansion, and a second writer.
    @Test func failsafeAgentLockCatchesWideningMutants() throws {
        let original = try Self.read(Self.setupURL)
        try #require(Self.failsafeAgentLintFailures(original).isEmpty, "canary baseline must be clean")

        let mutants: [(String, String, String)] = [
            ("revert flipped to stay-awake ON at every login",
             "\t\t<string>0</string>\n", "\t\t<string>1</string>\n"),
            ("non-interactive -n dropped",
             "\t\t<string>-n</string>\n", ""),
            ("Program key injected",
             "<dict>\n", "<dict>\n\t<key>Program</key>\n\t<string>/bin/sh</string>\n"),
            ("command substitution in the plist heredoc",
             "<dict>\n", "<dict>\n<!-- $(id) -->\n"),
            ("command substitution behind a joining letter",
             "<dict>\n", "<dict>\n<!-- \u{D4E}$(id) -->\n"),
            ("expansion whose $ carries a combining mark",
             "<dict>\n", "<dict>\n<!-- $\u{301} -->\n"),
            ("backticks that carry a combining mark",
             "<dict>\n", "<dict>\n<!-- `\u{301}; id`\u{301} -->\n"),
            ("heredoc closed after a carriage return and a line feed",
             "<dict>\n", "<dict>\n<!--\r\nEOF\nid\n: -->\n"),
            ("heredoc closed by a delimiter in front of a NUL",
             "<dict>\n", "<dict>\n<!--\nEOF\0\nid\n: -->\n"),
            ("heredoc closed by a delimiter split over two lines",
             "<dict>\n", "<dict>\n<!--\nE\\\nOF\nid\n: -->\n"),
            ("last line of the plist ends in a backslash",
             "</plist>\nEOF\n", "</plist>\\\nEOF\n"),
            ("Program key behind a comment end split over two lines",
             "<dict>\n", "<dict>\n<!-- -\\\n->\n\t<key>Program</key>\n\t<string>/bin/sh</string>\n<!-- -->\n"),
            ("Program key behind a comment end that holds a byte 0x01",
             "<dict>\n", "<dict>\n<!-- -\u{1}->\n\t<key>Program</key>\n\t<string>/bin/sh</string>\n<!-- -->\n"),
            ("opener whose delimiter ends in a no-break space",
             Self.agentHeredocOpener + "\n", Self.agentHeredocOpener + "\u{A0}\n"),
            ("second writer appends to the linted file",
             #"if ! /usr/bin/plutil -lint -s "$TMP_AGENT"; then"#,
             #"echo "<!-- -->" >> "$TMP_AGENT""# + "\n" + #"if ! /usr/bin/plutil -lint -s "$TMP_AGENT"; then"#),
        ]
        for (name, target, replacement) in mutants {
            let mutant = original.replacingOccurrences(of: target, with: replacement)
            #expect(mutant != original, "canary setup '\(name)': target text must exist")
            #expect(!Self.failsafeAgentLintFailures(mutant).isEmpty, "canary '\(name)' was NOT caught by the LaunchAgent lock")
        }
    }

    // MARK: - F2: root never writes through the user's home

    /// The prefix every write under the invoking user's home must carry.
    static let asUser = #"/usr/bin/sudo -u "$TARGET_USER" "#

    /// A line that creates, copies, moves, links, removes or re-owns a file.
    private static func mutatesFiles(_ line: String) -> Bool {
        matches(line, #"(^|[ /;&|(])(install|mkdir|cp|mv|ln|rm|tee|touch|ditto|chown|chgrp|chmod)( |$)"#)
            || matches(line, #">>?[ \t]*"?\$(TARGET_HOME|AGENT_DIR|AGENT_FILE|DEFAULTS_PLIST)"#)
    }

    /// User-facing messages name paths and fix-up commands; they write nothing.
    private static func isMessage(_ line: String) -> Bool {
        line.hasPrefix("echo ") || line.hasPrefix("FAILURES+=") || line.hasPrefix("REVERTED+=")
    }

    private static func touchesUserHome(_ line: String) -> Bool {
        ["$TARGET_HOME", "$AGENT_DIR", "$AGENT_FILE", "$DEFAULTS_PLIST"].contains { LidGuardStructureTests.holds($0, in: line) }
    }

    /// Every F2 violation across both scripts; empty == locked.
    static func homeWriteLintFailures(setup: String, uninstall: String) -> [String] {
        var failures: [String] = []

        // --- setup.sh ---
        let code = codeLines(setup)
        // 1. The symlink refusal exists and really exits nonzero…
        if let start = code.firstIndex(of: "refuse_symlink() {"),
           let end = code[start...].firstIndex(of: "}") {
            let body = Array(code[start...end])
            if !body.contains(#"if [ -L "$1" ]; then"#) || !body.contains("exit 1") {
                failures.append("refuse_symlink must test `[ -L \"$1\" ]` and `exit 1`")
            }
        } else {
            failures.append("refuse_symlink() is missing from setup.sh")
        }
        // 2. …and is applied to ~/Library and ~/Library/LaunchAgents BEFORE the
        //    first write of any kind (temp files included).
        let firstWrite = code.firstIndex { !isMessage($0) && (mutatesFiles($0) || $0.contains("mktemp")) } ?? code.endIndex
        for path in [#""$TARGET_HOME/Library""#, #""$AGENT_DIR""#] {
            if let call = code.firstIndex(of: "refuse_symlink \(path)") {
                if call >= firstWrite {
                    failures.append("refuse_symlink \(path) runs after the first write ('\(code[firstWrite])')")
                }
            } else {
                failures.append("setup.sh never refuses a symlinked \(path)")
            }
        }
        // 3. Root never creates a file owned by the user on their behalf.
        for line in code where line.contains(#"-o "$TARGET_USER""#) {
            failures.append("root-run write chowned to the user: '\(line)'")
        }
        // 4. Every write under the user's home runs AS the user.
        for line in code where touchesUserHome(line) && !isMessage(line) && mutatesFiles(line) && !line.contains(asUser) {
            failures.append("setup.sh writes under the user's home as root: '\(line)'")
        }
        // Non-vacuity: the two LaunchAgent writes exist, as the user.
        if !code.contains(where: { $0.hasPrefix(asUser) && $0.contains("install -d") && $0.hasSuffix(#""$AGENT_DIR""#) }) {
            failures.append("setup.sh must create $AGENT_DIR via `sudo -u \"$TARGET_USER\" … install -d`")
        }
        if !code.contains(where: { $0.hasPrefix(asUser) && $0.contains("install") && $0.hasSuffix(#""$TMP_AGENT" "$AGENT_FILE""#) }) {
            failures.append("setup.sh must install the agent plist via `sudo -u \"$TARGET_USER\" … install`")
        }

        // --- uninstall.sh (error-collecting; same boundary) ---
        let uninstallCode = codeLines(uninstall)
        for line in uninstallCode where touchesUserHome(line) && !isMessage(line) && mutatesFiles(line) && !line.contains(asUser) {
            failures.append("uninstall.sh writes under the user's home as root: '\(line)'")
        }
        let agentRemoval = uninstallCode.firstIndex { $0.contains(asUser + #"/bin/rm -f "$AGENT_FILE""#) }
        let plistRemoval = uninstallCode.firstIndex { $0.contains(asUser + #"/bin/rm -f "$DEFAULTS_PLIST""#) }
        if agentRemoval == nil { failures.append("uninstall.sh must remove $AGENT_FILE as the user") }
        if plistRemoval == nil { failures.append("uninstall.sh must remove $DEFAULTS_PLIST as the user") }
        let guardLine = uninstallCode.firstIndex {
            $0.contains(#"[ -L "$TARGET_HOME/Library" ]"#) && $0.contains(#"[ -L "$AGENT_DIR" ]"#)
        }
        if let guardLine, let agentRemoval {
            if guardLine >= agentRemoval { failures.append("uninstall.sh checks for symlinks only after removing the agent") }
        } else {
            failures.append("uninstall.sh never refuses a symlinked ~/Library or ~/Library/LaunchAgents")
        }
        return failures
    }

    @Test func rootNeverWritesThroughTheUsersHome() throws {
        let failures = Self.homeWriteLintFailures(
            setup: try Self.read(Self.setupURL),
            uninstall: try Self.read(Self.uninstallURL)
        )
        #expect(failures.isEmpty, "F2 home-write lock violations: \(failures)")
    }

    /// Canary: reverting to the audited root-run write, dropping or neutering
    /// the symlink refusal, running it too late, or deleting as root in
    /// uninstall.sh must each trip the lock.
    @Test func homeWriteLockCatchesRegressionMutants() throws {
        let setup = try Self.read(Self.setupURL)
        let uninstall = try Self.read(Self.uninstallURL)
        try #require(Self.homeWriteLintFailures(setup: setup, uninstall: uninstall).isEmpty, "canary baseline must be clean")

        let libraryRefusal = #"refuse_symlink "$TARGET_HOME/Library""# + "\n"
        let firstTempFile = #"TMP="$(mktemp)""# + "\n"  // after the smc installs
        let setupMutants: [(String, (String) -> String)] = [
            ("audited root-run install -d -o USER restored", {
                $0.replacingOccurrences(
                    of: #"/usr/bin/sudo -u "$TARGET_USER" /usr/bin/install -d -m 755 -g "$TARGET_GROUP" "$AGENT_DIR""#,
                    with: #"/usr/bin/install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$AGENT_DIR""#)
            }),
            ("plist installed by root", {
                $0.replacingOccurrences(of: #"/usr/bin/sudo -u "$TARGET_USER" /usr/bin/install -m 0644"#,
                                        with: "/usr/bin/install -m 0644")
            }),
            ("LaunchAgents symlink refusal dropped", {
                $0.replacingOccurrences(of: #"refuse_symlink "$AGENT_DIR""# + "\n", with: "")
            }),
            ("symlink test neutered", {
                $0.replacingOccurrences(of: #"if [ -L "$1" ]; then"#, with: "if false; then")
            }),
            ("symlink test spelled with U+037E for its semicolon", {
                $0.replacingOccurrences(of: #"if [ -L "$1" ]; then"#, with: "if [ -L \"$1\" ]\u{37E} then\nfalse\nthen")
            }),
            ("root write to a path whose variable carries a combining mark", {
                $0.replacingOccurrences(of: firstTempFile, with: firstTempFile + "/bin/mkdir \"$AGENT_DIR\u{301}\"\n")
            }),
            ("root redirect to a path whose variable carries a combining mark", {
                $0.replacingOccurrences(of: firstTempFile, with: firstTempFile + ": > \"$AGENT_FILE\u{301}\"\n")
            }),
            ("~/Library refusal moved after the first write", {
                $0.replacingOccurrences(of: libraryRefusal, with: "")
                    .replacingOccurrences(of: firstTempFile, with: libraryRefusal + firstTempFile)
            }),
        ]
        for (name, transform) in setupMutants {
            let mutant = transform(setup)
            #expect(mutant != setup, "canary setup '\(name)': target text must exist")
            #expect(!Self.homeWriteLintFailures(setup: mutant, uninstall: uninstall).isEmpty,
                    "canary '\(name)' was NOT caught by the F2 lock")
        }

        let uninstallMutants: [(String, String, String)] = [
            ("agent removed as root",
             #"/usr/bin/sudo -u "$TARGET_USER" /bin/rm -f "$AGENT_FILE""#, #"rm -f "$AGENT_FILE""#),
            ("defaults plist removed as root",
             #"/usr/bin/sudo -u "$TARGET_USER" /bin/rm -f "$DEFAULTS_PLIST""#, #"rm -f "$DEFAULTS_PLIST""#),
            ("symlink guard dropped",
             #"{ [ -L "$TARGET_HOME/Library" ] || [ -L "$AGENT_DIR" ]; }"#, "false"),
        ]
        for (name, target, replacement) in uninstallMutants {
            let mutant = uninstall.replacingOccurrences(of: target, with: replacement)
            #expect(mutant != uninstall, "canary setup '\(name)': target text must exist")
            #expect(!Self.homeWriteLintFailures(setup: setup, uninstall: mutant).isEmpty,
                    "canary '\(name)' was NOT caught by the F2 lock")
        }
    }

    // MARK: - S1: a pinned PATH + umask before the first command

    /// The exact PATH both root scripts pin — stock system directories only.
    static let pinnedPathLine = "PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH"

    /// Every S1 violation in one root-script text; empty == locked. sudo is
    /// not guaranteed to reset the caller's PATH, so the pin must be in force
    /// before ANY command runs: the first code line is the `set -…` line, the
    /// next two are exactly the PATH pin and `umask 022`, and nothing assigns
    /// PATH again afterwards.
    static func pinnedPathLintFailures(_ script: String) -> [String] {
        var failures: [String] = []
        let code = codeLines(script)
        guard code.count >= 3 else { return ["script has fewer than three code lines (the lock would be vacuous)"] }
        if !code[0].hasPrefix("set -") {
            failures.append("the first code line must be the `set -…` line, got '\(code[0])'")
        }
        if code[1] != pinnedPathLine {
            failures.append("the line after `set -…` must be exactly '\(pinnedPathLine)', got '\(code[1])'")
        }
        if code[2] != "umask 022" {
            failures.append("the PATH pin must be followed by `umask 022`, got '\(code[2])'")
        }
        let assignments = code.filter { matches($0, #"(^|[;&|\s])(export\s+)?PATH="#) }
        if assignments != [pinnedPathLine] {
            failures.append("PATH must be assigned exactly once, by the pin: \(assignments)")
        }
        return failures
    }

    @Test func bothRootScriptsPinPathAndUmaskBeforeTheFirstCommand() throws {
        for url in [Self.setupURL, Self.uninstallURL] {
            let script = try Self.read(url)
            let failures = Self.pinnedPathLintFailures(script)
            #expect(failures.isEmpty, "\(url.lastPathComponent) S1 violations: \(failures)")
        }
    }

    /// Canary: a dropped, widened, extended, late or overridden PATH pin — or
    /// a dropped umask — must each trip the lock, in BOTH scripts.
    @Test func pinnedPathLockCatchesRegressionMutants() throws {
        let rootCheck = #"if [ "$(id -u)" -ne 0 ]; then"#
        let pinAndUmask = Self.pinnedPathLine + "\numask 022\n"
        for url in [Self.setupURL, Self.uninstallURL] {
            let original = try Self.read(url)
            let name = url.lastPathComponent
            try #require(Self.pinnedPathLintFailures(original).isEmpty, "\(name): canary baseline must be clean")
            let mutants: [(String, (String) -> String)] = [
                ("PATH pin dropped", { $0.replacingOccurrences(of: Self.pinnedPathLine + "\n", with: "") }),
                ("user dir prepended", {
                    $0.replacingOccurrences(of: "PATH=/usr/bin:", with: "PATH=/usr/local/bin:/usr/bin:")
                }),
                ("inherited PATH appended", {
                    $0.replacingOccurrences(of: "/usr/sbin:/sbin; export PATH", with: "/usr/sbin:/sbin:$PATH; export PATH")
                }),
                ("pin moved after the first command", {
                    $0.replacingOccurrences(of: pinAndUmask, with: "")
                        .replacingOccurrences(of: rootCheck, with: pinAndUmask + rootCheck)
                }),
                ("umask dropped", { $0.replacingOccurrences(of: "\numask 022\n", with: "\n") }),
                ("PATH reassigned later, its = with a combining mark", {
                    $0.replacingOccurrences(of: rootCheck, with: "PATH=\u{301}/tmp:$PATH\n" + rootCheck)
                }),
                ("PATH reassigned later", {
                    $0.replacingOccurrences(of: rootCheck, with: #"export PATH="$HOME/bin:$PATH""# + "\n" + rootCheck)
                }),
            ]
            for (mutantName, transform) in mutants {
                let mutant = transform(original)
                #expect(mutant != original, "\(name): canary setup '\(mutantName)': target text must exist")
                #expect(!Self.pinnedPathLintFailures(mutant).isEmpty,
                        "\(name): canary '\(mutantName)' was NOT caught by the S1 lock")
            }
        }
    }

    // MARK: - S2: uninstall.sh re-checks the helper before running it as root

    /// The guard that decides whether the root-run smc step may execute.
    static let smcGuardFunction = "smc_helper_trust_problem() {"
    static let smcGuardCall = #"SMC_TRUST_PROBLEM="$(smc_helper_trust_problem)""#
    static let smcGuardBranch = #"if [ -n "$SMC_TRUST_PROBLEM" ]; then"#
    static let smcRunBranch = #"elif [ -x "$SMC_BIN" ]; then"#

    /// Every S2 violation in an uninstall.sh text; empty == locked. Before
    /// `$SMC_BIN` runs as root, /usr/local, the helper dir and the binary are
    /// each re-checked (not a symlink, uid 0, no group/other write — the
    /// setup.sh `assert_root_owned_dir` rules); a failed check records a
    /// collected failure and skips ONLY that step (no `exit`).
    static func smcTrustLintFailures(_ script: String) -> [String] {
        var failures: [String] = []
        let all = lines(script)
        let code = codeLines(script)
        if let start = all.firstIndex(of: smcGuardFunction),
           let end = all[start...].firstIndex(of: "}") {
            let body = all[start...end].map { trimmed($0) }
            for rule in [#"for path in /usr/local "$SMC_DIR" "$SMC_BIN"; do"#,
                         #"if [ -L "$path" ]; then"#,
                         #"if [ "$owner" -ne 0 ]; then"#,
                         #"if [ $(( 8#$perms & 8#022 )) -ne 0 ]; then"#] where !body.contains(rule) {
                failures.append("smc_helper_trust_problem must check '\(rule)'")
            }
            if body.contains(where: { matches($0, #"(^|[;&|\s])exit(\s|$)"#) }) {
                failures.append("smc_helper_trust_problem must never exit — only the smc step is skipped")
            }
        } else {
            failures.append("\(smcGuardFunction) is missing from uninstall.sh")
        }
        guard let call = code.firstIndex(of: smcGuardCall),
              let guardBranch = code.firstIndex(of: smcGuardBranch),
              let runBranch = code.firstIndex(of: smcRunBranch) else {
            return failures + ["the guard call / skip branch / run branch of the smc step is missing"]
        }
        if !(call < guardBranch && guardBranch < runBranch) {
            failures.append("the smc step must be: guard call, then the skip branch, then the run branch")
        }
        let skip = code[(guardBranch + 1)..<runBranch]
        if !skip.contains(where: { $0.hasPrefix(#"FAILURES+=("$SMC_TRUST_PROBLEM"#) }) {
            failures.append("a failed helper check must be recorded as a collected failure")
        }
        if skip.contains(where: { matches($0, #"(^|[;&|\s])exit(\s|$)"#) }) {
            failures.append("a failed helper check must skip only the smc step, never exit")
        }
        // The helper runs ONLY inside the run branch, after the guard.
        let runs = code.indices.filter { LidGuardStructureTests.holds(#""$SMC_BIN" -k"#, in: code[$0]) }
        if runs.isEmpty { failures.append("no smc invocation found (the lock would be vacuous)") }
        for index in runs where index <= runBranch {
            failures.append("smc runs as root before the helper check: '\(code[index])'")
        }
        return failures
    }

    @Test func uninstallRechecksTheHelperBeforeRunningItAsRoot() throws {
        let failures = Self.smcTrustLintFailures(try Self.read(Self.uninstallURL))
        #expect(failures.isEmpty, "uninstall.sh S2 violations: \(failures)")
    }

    /// Canary: a neutered or partial check, an abort instead of a skip, or a
    /// helper run hoisted above the check must each trip the lock.
    @Test func smcTrustLockCatchesRegressionMutants() throws {
        let original = try Self.read(Self.uninstallURL)
        try #require(Self.smcTrustLintFailures(original).isEmpty, "canary baseline must be clean")
        let mutants: [(String, String, String)] = [
            ("skip branch neutered", Self.smcGuardBranch, "if false; then"),
            ("guard never called", Self.smcGuardCall, #"SMC_TRUST_PROBLEM="""#),
            ("symlink test dropped", #"if [ -L "$path" ]; then"#, "if false; then"),
            ("/usr/local not checked", #"for path in /usr/local "$SMC_DIR""#, #"for path in "$SMC_DIR""#),
            ("group/other-write test dropped", "8#$perms & 8#022", "8#$perms & 8#000"),
            ("owner test dropped", #"if [ "$owner" -ne 0 ]; then"#, "if false; then"),
            ("failure not recorded", #"FAILURES+=("$SMC_TRUST_PROBLEM"#, #"echo ("$SMC_TRUST_PROBLEM"#),
            ("skip turned into an abort", Self.smcGuardBranch, Self.smcGuardBranch + "\n    exit 1"),
            ("helper run before the check", Self.smcGuardCall,
             #""$SMC_BIN" -k CHTE -w 00000000"# + "\n" + Self.smcGuardCall),
            ("helper run before the check, its option with a combining mark", Self.smcGuardCall,
             "\"$SMC_BIN\" -k\u{301}\n" + Self.smcGuardCall),
        ]
        for (name, target, replacement) in mutants {
            let mutant = original.replacingOccurrences(of: target, with: replacement)
            #expect(mutant != original, "canary setup '\(name)': target text must exist")
            #expect(!Self.smcTrustLintFailures(mutant).isEmpty, "canary '\(name)' was NOT caught by the S2 lock")
        }
    }

    // MARK: - F-6: SUDO_USER is checked as one whole string

    static let shortNameFunctionHead = "is_valid_short_name() {"

    /// The validator's text, from its `name() {` line through the `}` that
    /// closes it at column 0 — or nil when the script has none.
    static func shortNameFunction(_ script: String) -> String? {
        let all = lines(script)
        guard let start = all.firstIndex(of: shortNameFunctionHead),
              let end = all[start...].firstIndex(of: "}") else { return nil }
        return all[start...end].joined(separator: "\n")
    }

    /// Runs `function` in a bare bash (the scripts' own /bin/bash) on ONE
    /// synthetic name, passed as an argument — nothing else of either script
    /// executes. Exit status 0 = accepted.
    static func shortNameCheckStatus(_ function: String, _ name: String, locale: String = "C") throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", function + "\nis_valid_short_name \"$1\"", "is_valid_short_name", name]
        process.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": locale]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    static let acceptedNames = ["alice", "a", "_svc", "bob-2", "x_y9"]
    /// Multi-line and CR values first: the old `printf | grep -Eq '^…$'`
    /// matched line by line and let "alice<newline>root" through.
    static let rejectedNames = ["alice\nroot", "alice\n", "\nalice", "root\nalice", "alice\r", "alice\r\nroot",
                                "", "Alice", "1abc", "-x", "al ice", "alice;id", "../x", "é", "alicé", "ALICE"]

    /// Every F-6 violation across both scripts; empty == locked. Both carry
    /// the SAME validator, it refuses `\n`/`\r` before its full-string
    /// anchored `=~` (C locale), both gate SUDO_USER through it, and the old
    /// line-based grep is gone.
    static func shortNameLintFailures(setup: String, uninstall: String) -> [String] {
        var failures: [String] = []
        guard let function = shortNameFunction(setup), let twin = shortNameFunction(uninstall) else {
            return ["\(shortNameFunctionHead) is missing from setup.sh or uninstall.sh"]
        }
        if function != twin { failures.append("setup.sh and uninstall.sh carry different is_valid_short_name bodies") }
        let body = lines(function).map { trimmed($0) }
        let newlineCase = body.firstIndex(of: #"*$'\n'* | *$'\r'*) return 1 ;;"#)
        let match = body.firstIndex(of: #"[[ "$1" =~ ^[a-z_][a-z0-9_-]*$ ]]"#)
        if let newlineCase, let match {
            if newlineCase > match { failures.append("the newline/CR refusal must come before the regex match") }
        } else {
            failures.append("is_valid_short_name must refuse \\n/\\r, then match `^[a-z_][a-z0-9_-]*$` with [[ =~ ]]")
        }
        if !body.contains("local LC_ALL=C") { failures.append("is_valid_short_name must match in the C locale") }
        if let setupCall = codeLines(setup).firstIndex(of: #"if ! is_valid_short_name "$TARGET_USER"; then"#) {
            if let firstUse = codeLines(setup).firstIndex(where: { $0.contains(#"id -u "$TARGET_USER""#) }),
               firstUse < setupCall {
                failures.append("setup.sh uses SUDO_USER before validating it")
            }
        } else {
            failures.append("setup.sh must refuse a SUDO_USER that fails is_valid_short_name")
        }
        if !codeLines(uninstall).contains(#"&& is_valid_short_name "$TARGET_USER" \"#) {
            failures.append("uninstall.sh must gate SUDO_USER through is_valid_short_name")
        }
        for (name, script) in [("setup.sh", setup), ("uninstall.sh", uninstall)]
        where codeLines(script).contains(where: { $0.contains("grep -Eq '^[a-z_]") }) {
            failures.append("\(name) still validates SUDO_USER with a line-based grep")
        }
        return failures
    }

    @Test func sudoUserIsValidatedAsOneWholeString() throws {
        let setup = try Self.read(Self.setupURL)
        let uninstall = try Self.read(Self.uninstallURL)
        let failures = Self.shortNameLintFailures(setup: setup, uninstall: uninstall)
        #expect(failures.isEmpty, "F-6 violations: \(failures)")

        let mutants: [(String, String, String)] = [
            ("newline refusal dropped", #"*$'\n'* | *$'\r'*) return 1 ;;"#, "*__never__*) return 1 ;;"),
            ("anchor dropped", #"=~ ^[a-z_][a-z0-9_-]*$ ]]"#, #"=~ [a-z_][a-z0-9_-]* ]]"#),
            ("locale pin dropped", "    local LC_ALL=C\n", ""),
            ("old grep restored", #"if ! is_valid_short_name "$TARGET_USER"; then"#,
             #"if ! printf '%s' "$TARGET_USER" | grep -Eq '^[a-z_][a-z0-9_-]*$'; then"#),
        ]
        for (name, target, replacement) in mutants {
            let mutant = setup.replacingOccurrences(of: target, with: replacement)
            #expect(mutant != setup, "canary setup '\(name)': target text must exist")
            #expect(!Self.shortNameLintFailures(setup: mutant, uninstall: uninstall).isEmpty,
                    "canary '\(name)' was NOT caught")
        }
    }

    /// Behavior: the extracted validator accepts plain short names and
    /// refuses every multi-line, CR, upper-case, non-ASCII or punctuated one —
    /// in the C locale and in a UTF-8 one.
    @Test func sudoUserCheckRefusesMultiLineAndForeignNames() throws {
        let function = try #require(Self.shortNameFunction(try Self.read(Self.setupURL)))
        for locale in ["C", "en_US.UTF-8"] {
            for name in Self.acceptedNames {
                #expect(try Self.shortNameCheckStatus(function, name, locale: locale) == 0, "\(locale): '\(name)' refused")
            }
            for name in Self.rejectedNames {
                #expect(try Self.shortNameCheckStatus(function, name, locale: locale) != 0,
                        "\(locale): \(String(reflecting: name)) accepted")
            }
        }
        // Teeth: the check it replaced lets a multi-line value through.
        let oldCheck = "is_valid_short_name() {\n    printf '%s' \"$1\" | grep -Eq '^[a-z_][a-z0-9_-]*$'\n}"
        #expect(try Self.shortNameCheckStatus(oldCheck, "alice\nroot") == 0, "vacuity: the old grep accepted it")
        #expect(try Self.shortNameCheckStatus(oldCheck, "alice\nroot") != Self.shortNameCheckStatus(function, "alice\nroot"))
    }

    // MARK: - S3: an identical installed helper still gets owner + mode re-asserted

    static let smcIdenticalBranch =
        #"if [ -f "$SMC_DEST" ] && [ ! -L "$SMC_DEST" ] && cmp -s "$SMC_SRC" "$SMC_DEST"; then"#

    /// Every S3 violation in a setup.sh text; empty == locked. The "already
    /// installed" branch must chown root:wheel + chmod 755 the binary (same
    /// bytes say nothing about owner/mode), a symlink never counts as
    /// installed, and the other branch installs 755 root:wheel.
    static func smcReinstallLintFailures(_ script: String) -> [String] {
        let code = codeLines(script)
        guard let open = code.firstIndex(of: smcIdenticalBranch),
              let elseLine = code[open...].firstIndex(of: "else"),
              let close = code[elseLine...].firstIndex(of: "fi") else {
            return ["the symlink-refusing 'already installed' branch for $SMC_DEST is missing"]
        }
        var failures: [String] = []
        let identical = code[(open + 1)..<elseLine]
        for required in [#"/usr/sbin/chown root:wheel "$SMC_DEST""#, #"/bin/chmod 755 "$SMC_DEST""#]
        where !identical.contains(required) {
            failures.append("the 'already installed' branch must run '\(required)'")
        }
        if !code[(elseLine + 1)..<close].contains(#"/usr/bin/install -m 755 -o root -g wheel "$SMC_SRC" "$SMC_DEST""#) {
            failures.append("the other branch must install $SMC_DEST 755 root:wheel")
        }
        return failures
    }

    @Test func anIdenticalHelperStillGetsOwnerAndModeReasserted() throws {
        let failures = Self.smcReinstallLintFailures(try Self.read(Self.setupURL))
        #expect(failures.isEmpty, "setup.sh S3 violations: \(failures)")
    }

    @Test func smcReinstallLockCatchesRegressionMutants() throws {
        let original = try Self.read(Self.setupURL)
        try #require(Self.smcReinstallLintFailures(original).isEmpty, "canary baseline must be clean")
        let mutants: [(String, String, String)] = [
            ("chown dropped", #"/usr/sbin/chown root:wheel "$SMC_DEST""# + "\n", ""),
            ("chmod dropped", #"/bin/chmod 755 "$SMC_DEST""# + "\n", ""),
            ("symlink counts as installed again", #" && [ ! -L "$SMC_DEST" ]"#, ""),
            ("mode widened", #"/bin/chmod 755 "$SMC_DEST""#, #"/bin/chmod 775 "$SMC_DEST""#),
        ]
        for (name, target, replacement) in mutants {
            let mutant = original.replacingOccurrences(of: target, with: replacement)
            #expect(mutant != original, "canary setup '\(name)': target text must exist")
            #expect(!Self.smcReinstallLintFailures(mutant).isEmpty, "canary '\(name)' was NOT caught by the S3 lock")
        }
    }
}
