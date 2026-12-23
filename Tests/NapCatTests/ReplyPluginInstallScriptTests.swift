// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing

/// The reply plugin's two scripts, RUN, each time in a sandbox of its own and
/// never against this machine. A run executes a copy of the committed script
/// that differs from it in exactly two lines: the PATH pin, which gains the
/// sandbox's `tools` folder in front, so `codesign` (and `stat`, `id` or
/// another tool, where a test plants one) is a stub; and the fixed place,
/// which names the sandbox's own bundle. HOME is the sandbox's folder. The
/// caller's PATH is the sandbox's `bin`, holding a stub `claude` that records
/// every call with its working folder, followed by system folders that hold
/// no `claude`. The bundle is made here, for the test: its Info.plist and the
/// plugin's four files hold the committed text, and its helper is a text file
/// that would leave a mark if anything ran it. Nothing here reads or
/// writes the real home, Claude Code's configuration, the real receipt or an
/// installed NapCat.app.
struct ReplyPluginInstallScriptTests {
    static let installer = "install-claude-plugin.sh"
    static let uninstaller = "uninstall-claude-plugin.sh"
    /// The one line of each script that names the place.
    static let placeLine = "APP=\"/Applications/NapCat.app\""
    /// The plugin's four files, by their paths in the marketplace folder.
    static let committedFiles = [".claude-plugin/marketplace.json", "plugins/napcat/.claude-plugin/plugin.json",
                                 "plugins/napcat/hooks/hooks.json", "plugins/napcat/hooks/register.js"]
    static func committed(_ index: Int) throws -> String {
        try ChannelInstallStructureTests.read("Resources/claude/" + committedFiles[index])
    }
    /// The plugin's version, as its committed manifest names it.
    static func committedVersion() throws -> String {
        struct Manifest: Decodable { let version: String }
        return try JSONDecoder().decode(Manifest.self, from: Data(try committed(1).utf8)).version
    }

    static let marketplaceList = "plugin marketplace list --json"
    static let pluginList = "plugin list --json"
    static let lists = [marketplaceList, pluginList]
    static let install = "plugin install napcat@napcat-app --scope user --json"
    static let uninstall = "plugin uninstall napcat@napcat-app --scope user --json"
    static func add(_ sandbox: Sandbox) -> String { "plugin marketplace add \(sandbox.marketplaceRoot) --scope user --json" }

    enum Role: String, CaseIterable { case app, helper }

    // MARK: - The stubs

    /// A stub `claude`: each call is one `<cwd>|<arguments>` line in
    /// claude/calls. It answers from claude/<answer>.out, .err and .exit,
    /// which a test may replace, and keeps what is registered as two marker
    /// files, `declared` and `installed`; an uninstall moves `installed`
    /// aside. A command whose answer's status is not 0 changes nothing, and
    /// any other command, a marketplace's removal among them, is an
    /// unexpected call.
    static let claudeStub = #"""
    #!/bin/bash
    set -u
    state="$NAPCAT_TEST_SANDBOX/claude"
    printf '%s|%s\n' "$PWD" "$*" >> "$state/calls"
    answer() {
        if [ -f "$state/$1.err" ]; then cat "$state/$1.err" >&2; fi
        cat "$state/$1.out"
        exit "$(cat "$state/$1.exit")"
    }
    succeeds() { [ "$(cat "$state/$1.exit")" = 0 ]; }
    case "$*" in
        "plugin marketplace list --json")
            if [ -f "$state/declared" ]; then answer marketplaces-declared; fi
            answer marketplaces ;;
        "plugin list --json")
            if [ -f "$state/installed" ]; then answer plugins-installed; fi
            answer plugins ;;
        "plugin marketplace add $(cat "$state/root") --scope user --json")
            if [ -f "$state/declared" ]; then answer add-again; fi
            if succeeds add; then : > "$state/declared"; fi
            answer add ;;
        "plugin install napcat@napcat-app --scope user --json")
            if [ -f "$state/installed" ]; then answer install-again; fi
            if succeeds install; then : > "$state/installed"; fi
            answer install ;;
        "plugin uninstall napcat@napcat-app --scope user --json")
            if [ ! -f "$state/installed" ]; then answer uninstall-again; fi
            if succeeds uninstall; then mv "$state/installed" "$state/was-installed"; fi
            answer uninstall ;;
    esac
    echo "claude stub: unexpected call: $*" >&2
    exit 99

    """#

    /// A stub `codesign`: answers for the app or its helper from
    /// codesign/<role>-*, and records each requirement. <role>-anchor stands
    /// for what Apple's certificate chain proves, "<identifier> <team>
    /// <certificate>"; with no such file (an ad-hoc or self-signed build)
    /// every requirement fails, status 3, as codesign's does. A requirement
    /// holds when each of its "and" clauses does; a clause the stub does not
    /// know fails it.
    static let codesignStub = #"""
    #!/bin/bash
    set -u
    fixtures="$NAPCAT_TEST_SANDBOX/codesign"
    printf '%s\n' "$*" >> "$fixtures/calls"
    case "${!#}" in
        */Contents/MacOS/napcat-link) role=helper ;;
        *) role=app ;;
    esac
    if [ "$#" -eq 3 ] && [ "$1 $2" = "--verify --strict" ]; then
        exit "$(cat "$fixtures/$role-verify")"
    fi
    if [ "$#" -eq 3 ] && [ "$1 $2" = "-d --verbose=2" ]; then
        cat "$fixtures/$role-description" >&2
        exit 0
    fi
    if [ "$#" -eq 5 ] && [ "$1 $2 $3 $4" = "-d --entitlements - --xml" ]; then
        cat "$fixtures/$role-entitlements"
        exit "$(cat "$fixtures/$role-entitlements-status")"
    fi
    if [ "$#" -eq 5 ] && [ "$1 $2 $3" = "--verify --strict -R" ]; then
        printf '%s\n' "$4" >> "$fixtures/requirements"
        [ -f "$fixtures/$role-anchor" ] || exit 3
        read -r identifier team certificate < "$fixtures/$role-anchor"
        rest="${4#=}"
        while :; do
            clause="${rest%% and *}"
            case "$clause" in
                "identifier \"$identifier\"" | "anchor apple generic" | "certificate leaf[subject.OU] = \"$team\"") ;;
                "certificate 1[field.1.2.840.113635.100.6.2.6] exists" | "certificate leaf[field.1.2.840.113635.100.6.1.13] exists")
                    [ "$certificate" = "developer-id" ] || exit 3 ;;
                *) exit 3 ;;
            esac
            [ "$clause" != "$rest" ] || exit 0
            rest="${rest#* and }"
        done
    fi
    echo "codesign stub: unexpected call: $*" >&2
    exit 2

    """#

    /// A stub `stat`: a `<format>|<path>|<answer>` line of the sandbox's
    /// stat-answers file is the answer for that format and path, and the
    /// answer "fails" is a `stat` that fails; anything else is the real
    /// one's.
    static let statStub = #"""
    #!/bin/bash
    if [ "$#" -eq 3 ] && [ "$1" = "-f" ]; then
        while IFS='|' read -r format path answer; do
            if [ "$2" = "$format" ] && [ "$3" = "$path" ]; then
                [ "$answer" != "fails" ] || exit 1
                printf '%s\n' "$answer"
                exit 0
            fi
        done < "$NAPCAT_TEST_SANDBOX/stat-answers"
    fi
    exec /usr/bin/stat "$@"

    """#
    /// The formats the installer asks `stat` for.
    static let deviceFormat = "%d", ownershipFormat = "%Hp %Lp %u %g", ownerFormat = "%u", linksFormat = "%l"

    /// A stub `osascript`: for the kind named in the sandbox's reader-kind
    /// file it takes the answer whole and prints the reader-word file in the
    /// reader's place; for any other kind it is the real one.
    static let readerStub = #"""
    #!/bin/bash
    if [ "$5" = "$(cat "$NAPCAT_TEST_SANDBOX/reader-kind")" ]; then
        cat > /dev/null
        cat "$NAPCAT_TEST_SANDBOX/reader-word"
        exit 0
    fi
    exec /usr/bin/osascript "$@"

    """#

    // MARK: - Claude Code's answers, in the layout it prints them

    /// Names of the other entries, which neither script may ever print.
    static let otherNames = ["example-tools", "example-helper", "example-synced", "example-builtin"]

    static func ownMarketplace(_ path: String, source: String = "directory") -> String {
        """
          {
            "name": "napcat-app",
            "source": "\(source)",
            "path": "\(path)",
            "installLocation": "\(path)"
          }
        """
    }
    static func marketplaces(_ own: String...) -> String {
        let other = """
          {
            "name": "example-tools",
            "source": "github",
            "repo": "someone/example-tools",
            "installLocation": "/Users/someone/plugins/marketplaces/example-tools"
          }
        """
        return "[\n" + ([other] + own).joined(separator: ",\n") + "\n]\n"
    }

    /// An entry of `claude plugin list --json`. `folder` nil: the entry has
    /// no readFromFolder; `more` is added as it stands.
    static func entry(_ id: String = "napcat@napcat-app", scope: String = "user", enabled: String = "true",
                      folder: String?, more: String = "") -> String {
        let reads = folder.map { "\n    \"readFromFolder\": \"\($0)\",\n    \"folderVersion\": \"1.0.0\"," } ?? ""
        return """
          {
            "id": "\(id)",
            "version": "1.0.0",
            "scope": "\(scope)",
            "enabled": \(enabled),
            "installPath": "/Users/someone/plugins/cache/example/1.0.0",\(reads)
            "installedAt": "2026-12-20T08:44:03.191Z",
            "lastUpdated": "2026-12-20T08:44:03.191Z",\(more)
            "projectEnabled": false
          }
        """
    }
    /// The list: `own`, then an ordinary install, a synced plugin and a
    /// built-in one, whose entry has no installPath.
    static func plugins(_ own: String...) -> String {
        let synced = """
          {
            "id": "example-synced@synced",
            "version": "2.0.0",
            "scope": "synced",
            "enabled": false,
            "installPath": "/Users/someone/plugins/synced/example-synced"
          }
        """
        let builtin = """
          {
            "id": "example-builtin@builtin",
            "version": "unknown",
            "scope": "user",
            "enabled": true,
            "displayName": "Example \u{2014} built in",
            "summary": "An example",
            "category": "example",
            "defaultEnabled": true
          }
        """
        let others = [entry("example-helper@example-tools", folder: nil), synced, builtin]
        return "[\n" + (own + others).joined(separator: ",\n") + "\n]\n"
    }

    static let added = #"{"command":"marketplace-add","outcome":"ok","marketplace":"napcat-app","message":"Successfully added marketplace: napcat-app (declared in user settings)"}"# + "\n"
    static let addedAgain = #"{"command":"marketplace-add","outcome":"ok","marketplace":"napcat-app","message":"Marketplace 'napcat-app' already on disk — declared in user settings"}"# + "\n"
    static let installed = #"{"command":"install","outcome":"ok","plugin":"napcat@napcat-app","pluginId":"napcat@napcat-app","scope":"user","message":"Successfully installed plugin: napcat@napcat-app (scope: user)"}"# + "\n"
    static let installedAgain = #"{"command":"install","outcome":"ok","plugin":"napcat@napcat-app","pluginId":"napcat@napcat-app","scope":"user","message":"Plugin \"napcat@napcat-app\" is already installed (scope: user) — it loads in place","installedVersion":"1.0.0","availableVersion":"1.0.0"}"# + "\n"
    static let uninstalled = #"{"command":"uninstall","outcome":"ok","plugin":"napcat@napcat-app","pluginId":"napcat@napcat-app","scope":"user","keptData":false,"message":"Successfully uninstalled plugin: napcat (scope: user)"}"# + "\n"
    static let notInstalled = #"{"command":"uninstall","outcome":"failed","plugin":"napcat@napcat-app","scope":"user","message":"Plugin \"napcat@napcat-app\" not found in installed plugins","failureCode":"not_installed"}"# + "\n"
    static let notInstalledLine = "\u{2718} Failed to uninstall plugin \"napcat@napcat-app\": Plugin \"napcat@napcat-app\" not found in installed plugins\n"

    // MARK: - The sandbox

    /// One sandbox: a NapCat.app (the committed Info.plist, a helper, the
    /// plugin's four files), signed for NapCat's team by default; a home; the
    /// stubs; Claude Code with other plugins, and none of NapCat's. Removed
    /// when the test lets go of it.
    final class Sandbox {
        let root: String
        let team: String
        let bundleIdentifier: String
        var home: String { root + "/home" }
        var bin: String { root + "/bin" }
        var tools: String { root + "/tools" }
        var applications: String { root + "/Applications" }
        var app: String { applications + "/NapCat.app" }
        var helper: String { app + "/Contents/MacOS/napcat-link" }
        var marketplaceRoot: String { app + "/Contents/Resources/claude" }
        var pluginRoot: String { marketplaceRoot + "/plugins/napcat" }
        var approvals: String { home + "/Library/Application Support/NapCat/approvals" }
        var receipt: String { approvals + "/napcat-link-registration" }
        /// The bundle's folders the installer checks, outermost first.
        var folders: [String] {
            [app, app + "/Contents", app + "/Contents/MacOS", app + "/Contents/Resources", marketplaceRoot,
             marketplaceRoot + "/.claude-plugin", marketplaceRoot + "/plugins", pluginRoot,
             pluginRoot + "/.claude-plugin", pluginRoot + "/hooks"]
        }
        var pluginFiles: [String] {
            ReplyPluginInstallScriptTests.committedFiles.map { marketplaceRoot + "/" + $0 }
        }
        private var listsAccess = false

        init() throws {
            // The user's own temporary folder, whatever TMPDIR says: every
            // folder above it passes the installer's rule.
            var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
            guard confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count) > 0,
                  let resolved = realpath(buffer, nil) else { throw CocoaError(.fileNoSuchFile) }
            root = String(cString: resolved) + "/napcat-plugin-\(UUID().uuidString)"
            free(resolved)
            team = try ChannelInstallScriptTests.team()
            bundleIdentifier = try ChannelInstallScriptTests.bundleIdentifier()
            for folder in [root, home, bin, tools, root + "/claude", root + "/codesign", applications] + folders {
                try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
                try mode(0o755, folder)
            }
            try write(app + "/Contents/Info.plist",
                      try ChannelInstallStructureTests.read(ChannelInstallStructureTests.infoPlistPath))
            try write(helper, "#!/bin/sh\n: > \"\(root)/helper-ran\"\n", mode: 0o755)
            for (index, file) in pluginFiles.enumerated() { try write(file, try ReplyPluginInstallScriptTests.committed(index)) }
            try write(bin + "/claude", ReplyPluginInstallScriptTests.claudeStub, mode: 0o755)
            try write(tools + "/codesign", ReplyPluginInstallScriptTests.codesignStub, mode: 0o755)
            for role in Role.allCases { try sign(role) }
            try write(root + "/claude/root", marketplaceRoot + "\n")
            try answer("marketplaces", ReplyPluginInstallScriptTests.marketplaces())
            try answer("marketplaces-declared", ReplyPluginInstallScriptTests.marketplaces(
                ReplyPluginInstallScriptTests.ownMarketplace(marketplaceRoot)))
            try answer("plugins", ReplyPluginInstallScriptTests.plugins())
            try answer("plugins-installed", ReplyPluginInstallScriptTests.plugins(
                ReplyPluginInstallScriptTests.entry(folder: pluginRoot)))
            try answer("add", ReplyPluginInstallScriptTests.added)
            try answer("add-again", ReplyPluginInstallScriptTests.addedAgain)
            try answer("install", ReplyPluginInstallScriptTests.installed)
            try answer("install-again", ReplyPluginInstallScriptTests.installedAgain)
            try answer("uninstall", ReplyPluginInstallScriptTests.uninstalled)
            try answer("uninstall-again", ReplyPluginInstallScriptTests.notInstalled, status: 1,
                       messages: ReplyPluginInstallScriptTests.notInstalledLine)
        }

        deinit {
            // An entry that denies deletion would keep the sandbox.
            if listsAccess { _ = try? ReplyPluginInstallScriptTests.start("/bin/chmod", ["-RN", root]) }
            try? FileManager.default.removeItem(atPath: root)
        }

        func write(_ path: String, _ text: String, mode bits: Int = 0o644) throws {
            try text.write(toFile: path, atomically: false, encoding: .utf8)
            try mode(bits, path)
        }
        func mode(_ bits: Int, _ path: String) throws {
            try FileManager.default.setAttributes([.posixPermissions: bits], ofItemAtPath: path)
        }
        func read(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }
        func exists(_ path: String) -> Bool {
            var info = Darwin.stat()
            return lstat(path, &info) == 0
        }
        /// Moves `path` out of the way (a missing file or folder).
        func setAside(_ path: String) throws {
            try FileManager.default.moveItem(atPath: path, toPath: root + "/aside-\(UUID().uuidString)")
        }
        /// Moves `path` out of the way and leaves a symlink to it there.
        func replaceByLink(_ path: String) throws {
            let moved = root + "/moved-\(UUID().uuidString)"
            try FileManager.default.moveItem(atPath: path, toPath: moved)
            try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: moved)
        }
        /// Puts `replacement` in the place of the one part of a plugin file
        /// that fits `pattern`.
        func change(_ index: Int, _ pattern: String, _ replacement: String) throws {
            let file = pluginFiles[index]
            let text = try #require(read(file))
            let part = try #require(text.range(of: pattern, options: .regularExpression), "\(file) must hold '\(pattern)'")
            let changed = text.replacingCharacters(in: part, with: replacement)
            try #require(changed != text, "'\(pattern)' must change \(file)")
            try write(file, changed)
        }
        /// Adds one access-control entry to `path`.
        func access(_ entry: String, _ path: String) throws {
            listsAccess = true
            let status = try ReplyPluginInstallScriptTests.start("/bin/chmod", ["+a", entry, path])
            try #require(status == 0, "chmod +a '\(entry)' \(path)")
        }
        /// Plants the stub `stat` with these answers.
        func statAnswers(_ answers: [(format: String, path: String, answer: String)]) throws {
            try write(tools + "/stat", ReplyPluginInstallScriptTests.statStub, mode: 0o755)
            try write(root + "/stat-answers", answers.map { "\($0.format)|\($0.path)|\($0.answer)\n" }.joined())
        }
        /// Plants a tool that fails.
        func failingTool(_ name: String) throws { try write(tools + "/" + name, "#!/bin/bash\nexit 1\n", mode: 0o755) }
        /// Plants the stub `osascript`: for `kind`, the reader prints `word`.
        func readerWord(_ kind: String, _ word: String) throws {
            try write(tools + "/osascript", ReplyPluginInstallScriptTests.readerStub, mode: 0o755)
            try write(root + "/reader-kind", kind + "\n")
            try write(root + "/reader-word", word)
        }

        /// Replaces one of Claude Code's answers.
        func answer(_ name: String, _ text: String, status: Int32 = 0, messages: String? = nil) throws {
            try answer(name, bytes: Data(text.utf8), status: status)
            if let messages { try write(root + "/claude/\(name).err", messages) }
        }
        func answer(_ name: String, bytes: Data, status: Int32 = 0) throws {
            try bytes.write(to: URL(fileURLWithPath: root + "/claude/\(name).out"))
            try write(root + "/claude/\(name).exit", "\(status)\n")
        }

        func identifier(_ role: Role) -> String { role == .app ? bundleIdentifier : bundleIdentifier + ".link" }

        /// Signs `role` in the stub's eyes: the team its description names
        /// (nil: "not set"), or `teamLines` in its place; the flags of its
        /// CodeDirectory line; and what Apple's chain proves, `proven`
        /// (nil: what the description claims), with `certificate`.
        func sign(_ role: Role, as name: String? = nil, team signer: String?? = .none, teamLines: [String]? = nil,
                  flags: String = "0x10000(runtime)", proven: (identifier: String, team: String)? = nil,
                  certificate: String = "developer-id") throws {
            let named: String? = signer ?? team
            let claimed = name ?? identifier(role)
            let description = ["Executable=" + (role == .app ? app + "/Contents/MacOS/NapCat" : helper),
                               "Identifier=" + claimed, "Format=Mach-O thin (arm64)",
                               "CodeDirectory v=20500 size=1000 flags=\(flags) hashes=20+7 location=embedded",
                               "Authority=NapCat Test Signer"] + (teamLines ?? ["TeamIdentifier=" + (named ?? "not set")])
            let base = root + "/codesign/" + role.rawValue
            try write(base + "-description", description.joined(separator: "\n") + "\n")
            try write(base + "-verify", "0\n")
            try write(base + "-entitlements", "")
            try write(base + "-entitlements-status", "0\n")
            if let anchor = proven ?? named.map({ (claimed, $0) }) {
                try write(base + "-anchor", "\(anchor.0) \(anchor.1) \(certificate)\n")
            } else if exists(base + "-anchor") {
                try setAside(base + "-anchor")
            }
        }

        /// Puts the marketplace, the plugin or both in Claude Code, as the
        /// installer leaves them.
        func register(marketplace: Bool = true, plugin: Bool = true) throws {
            if marketplace { try write(root + "/claude/declared", "") }
            if plugin { try write(root + "/claude/installed", "") }
        }
        var isDeclared: Bool { exists(root + "/claude/declared") }
        var isInstalled: Bool { exists(root + "/claude/installed") }
        /// Writes a receipt, and its folder.
        func writeReceipt(_ text: String) throws {
            try FileManager.default.createDirectory(atPath: approvals, withIntermediateDirectories: true)
            try mode(0o700, approvals)
            try write(receipt, text, mode: 0o600)
        }
        var matchingReceipt: String { "version=1.0.0\npath=\(marketplaceRoot)\ndate=2026-12-20T08:44:03Z\n" }

        /// Every claude call: (working folder, arguments).
        var claudeCalls: [(cwd: String, arguments: String)] {
            (read(root + "/claude/calls") ?? "").split(separator: "\n").map { line in
                let parts = line.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
                return (String(parts[0]), parts.count > 1 ? String(parts[1]) : "")
            }
        }
        var claudeArguments: [String] { claudeCalls.map(\.arguments) }
        var codesignCalls: [String] { (read(root + "/codesign/calls") ?? "").split(separator: "\n").map(String.init) }
        var requirements: [String] { (read(root + "/codesign/requirements") ?? "").split(separator: "\n").map(String.init) }

        struct Run {
            let status: Int32
            let stdout: String
            let stderr: String
            var lines: [String] { stdout.components(separatedBy: "\n") }
            var errors: [String] { stderr.components(separatedBy: "\n").filter { !$0.isEmpty } }
        }

        /// The copy of scripts/<name> a run executes.
        func copyText(_ name: String) throws -> String {
            let original = try ChannelInstallStructureTests.read("scripts/" + name)
            let pin = SetupScriptTests.pinnedPathLine
            for line in [pin, ReplyPluginInstallScriptTests.placeLine] {
                try #require(ChannelInstallStructureTests.lines(original).filter { $0 == line }.count == 1,
                             "\(name) must hold exactly one '\(line)'")
            }
            return ChannelInstallStructureTests.lines(original).map { line in
                switch line {
                case pin: return "PATH=\(tools):" + pin.dropFirst("PATH=".count)
                case ReplyPluginInstallScriptTests.placeLine: return "APP=\"\(app)\""
                default: return line
                }
            }.joined(separator: "\n")
        }

        /// Runs the copy. `environment` adds to the child's; `home` and
        /// `path` replace its HOME and PATH.
        func run(_ name: String, _ arguments: [String] = [], home other: String? = nil, path: String? = nil,
                 environment: [String: String] = [:]) throws -> Run {
            let copy = root + "/" + name
            try write(copy, try copyText(name), mode: 0o755)
            let used = other ?? home
            let isTheSandboxs: Bool = used.hasPrefix(root + "/") || !used.hasPrefix("/")
            try #require(used != NSHomeDirectory() && isTheSandboxs && !used.isEmpty, "the sandbox's home is never the real one")
            for system in ["/usr/bin/claude", "/bin/claude"] {
                try #require(!FileManager.default.fileExists(atPath: system), "\(system) would stand in for the stub")
            }
            let out = root + "/stdout", err = root + "/stderr"
            for file in [out, err] { try write(file, "") }
            let base = ["HOME": used, "PATH": path ?? bin + ":/usr/bin:/bin", "NAPCAT_TEST_SANDBOX": root]
            let status = try ReplyPluginInstallScriptTests.start(
                "/bin/bash", [copy] + arguments, environment: base.merging(environment) { _, added in added },
                folder: root, out: out, err: err)
            #expect(!exists(root + "/helper-ran"), "nothing runs the helper")
            return Run(status: status, stdout: read(out) ?? "", stderr: read(err) ?? "")
        }
        func install(environment: [String: String] = [:]) throws -> Run {
            try run(ReplyPluginInstallScriptTests.installer, environment: environment)
        }
        func uninstall(environment: [String: String] = [:]) throws -> Run {
            try run(ReplyPluginInstallScriptTests.uninstaller, environment: environment)
        }
    }

    /// Runs a tool or a sandbox's copy of a script to its end: its status.
    static func start(_ path: String, _ arguments: [String], environment: [String: String]? = nil,
                      folder: String? = nil, out: String? = nil, err: String? = nil) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let folder { process.currentDirectoryURL = URL(fileURLWithPath: folder) }
        process.standardInput = FileHandle.nullDevice
        let handles = try [out, err].map { file -> FileHandle in
            guard let file else { return FileHandle.nullDevice }
            return try #require(FileHandle(forWritingAtPath: file))
        }
        process.standardOutput = handles[0]
        process.standardError = handles[1]
        try process.run()
        process.waitUntilExit()
        for (file, handle) in zip([out, err], handles) where file != nil { try? handle.close() }
        return process.terminationStatus
    }

    // MARK: - What a refusal is

    static func expectOneError(_ run: Sandbox.Run, _ fragment: String, _ name: String, _ location: SourceLocation) {
        #expect(run.status == 1, "\(name): status \(run.status)", sourceLocation: location)
        let own = run.errors.filter { $0.hasPrefix("install-claude-plugin: error: ") }
        #expect(own.count == 1, "\(name): one error line, got \(run.errors)", sourceLocation: location)
        #expect(own.first?.contains(fragment) == true, "\(name): the error must say '\(fragment)', got \(run.errors)",
                sourceLocation: location)
        for other in otherNames {
            #expect(!run.stderr.contains(other) && !run.stdout.contains(other), "\(name): names \(other)", sourceLocation: location)
        }
    }

    /// What every refusal ends with, after a sentence that has ended.
    static let promise = ". Nothing was registered."

    /// A refusal before Claude Code is called: one error line that says
    /// nothing was registered, no call, no approvals folder.
    static func expectRefusedBeforeAnything(_ run: Sandbox.Run, _ sandbox: Sandbox, _ fragment: String, _ name: String,
                                            sourceLocation: SourceLocation = #_sourceLocation) {
        expectOneError(run, fragment, name, sourceLocation)
        #expect(run.errors.count == 1 && run.errors.first?.hasSuffix(promise) == true,
                "\(name): \(run.errors)", sourceLocation: sourceLocation)
        #expect(sandbox.claudeCalls.isEmpty, "\(name): Claude Code was called: \(sandbox.claudeArguments)", sourceLocation: sourceLocation)
        #expect(!sandbox.exists(sandbox.home + "/Library"), "\(name): the approvals folder was created", sourceLocation: sourceLocation)
    }

    /// A refusal once the lists may have been read: nothing but lists was
    /// asked, nothing is registered, and no receipt was written.
    static func expectRefusedUnregistered(_ run: Sandbox.Run, _ sandbox: Sandbox, _ fragment: String, _ name: String,
                                          asked: [String] = lists, sourceLocation: SourceLocation = #_sourceLocation) {
        expectOneError(run, fragment, name, sourceLocation)
        #expect(run.errors.last?.hasSuffix(promise) == true, "\(name): \(run.errors)", sourceLocation: sourceLocation)
        #expect(sandbox.claudeArguments == asked, "\(name): \(sandbox.claudeArguments)", sourceLocation: sourceLocation)
        #expect(!sandbox.isDeclared && !sandbox.isInstalled, "\(name): something was registered", sourceLocation: sourceLocation)
        #expect(sandbox.read(sandbox.receipt) == nil, "\(name): a receipt was written", sourceLocation: sourceLocation)
    }

    /// A stop after a registering call: `asked` were the calls, and no
    /// receipt was written.
    static func expectStoppedWithoutReceipt(_ run: Sandbox.Run, _ sandbox: Sandbox, _ fragments: [String], _ name: String,
                                            asked: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        for fragment in fragments { expectOneError(run, fragment, name, sourceLocation) }
        #expect(!run.stderr.contains("Nothing was registered."), "\(name): \(run.errors)", sourceLocation: sourceLocation)
        #expect(sandbox.claudeArguments == asked, "\(name): \(sandbox.claudeArguments)", sourceLocation: sourceLocation)
        let left = (try? FileManager.default.contentsOfDirectory(atPath: sandbox.approvals)) ?? []
        #expect(left.isEmpty, "\(name): the approvals folder holds \(left)", sourceLocation: sourceLocation)
    }

    static func registeredLine(_ sandbox: Sandbox) -> String {
        "registered: napcat@napcat-app at user scope, from the marketplace napcat-app at \(sandbox.marketplaceRoot)"
    }
    static func unchangedLine(_ sandbox: Sandbox) -> String {
        "ok:         napcat@napcat-app is already registered from \(sandbox.marketplaceRoot) (user scope); registration unchanged."
    }

    /// The receipt's three lines, or what is wrong with it: its date is the
    /// time in UTC, whatever zone the run was in. `version` nil: the
    /// committed manifest's.
    static func expectReceipt(_ sandbox: Sandbox, _ name: String, version: String? = nil,
                              sourceLocation: SourceLocation = #_sourceLocation) throws {
        let text = try #require(sandbox.read(sandbox.receipt), "\(name): no receipt", sourceLocation: sourceLocation)
        let lines = text.components(separatedBy: "\n")
        try #require(lines.count == 4 && lines[3].isEmpty, "\(name): \(lines)", sourceLocation: sourceLocation)
        let versionLine: String = "version=" + (try version ?? committedVersion())
        #expect(lines[0] == versionLine, "\(name): \(lines)", sourceLocation: sourceLocation)
        #expect(lines[1] == "path=\(sandbox.marketplaceRoot)", "\(name): \(lines)", sourceLocation: sourceLocation)
        #expect(ChannelInstallStructureTests.matches(lines[2], #"^date=20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$"#),
                "\(name): \(lines)", sourceLocation: sourceLocation)
        let written = try #require(ISO8601DateFormatter().date(from: String(lines[2].dropFirst("date=".count))), "\(name): \(lines)",
                                   sourceLocation: sourceLocation)
        #expect(abs(written.timeIntervalSinceNow) < 3600, "\(name): the date must be in UTC: \(lines[2])", sourceLocation: sourceLocation)
        let attributes = FileManager.default
        let receiptMode = try attributes.attributesOfItem(atPath: sandbox.receipt)[.posixPermissions] as? Int
        let folderMode = try attributes.attributesOfItem(atPath: sandbox.approvals)[.posixPermissions] as? Int
        #expect(receiptMode == 0o600 && folderMode == 0o700, "\(name): modes", sourceLocation: sourceLocation)
        #expect(try attributes.contentsOfDirectory(atPath: sandbox.approvals) == ["napcat-link-registration"],
                "\(name): nothing else is left there", sourceLocation: sourceLocation)
    }

    // MARK: - The happy path, twice

    /// Run 1 reads the two lists, adds, installs and reads the plugins back;
    /// run 2 reads the two lists and changes nothing. Both write the receipt
    /// and run Claude Code from `/`. Run 1 is in a time zone nine hours from
    /// UTC, and ends with what to know about new sessions and the undo.
    @Test func aSignedCopyRegistersOnceAndTheSecondRunChangesNothing() throws {
        let sandbox = try Sandbox()
        let first = try sandbox.install(environment: ["TZ": "Asia/Tokyo"])
        #expect(first.status == 0 && first.errors.isEmpty, "run 1: \(first.errors)")
        #expect(first.lines.contains(Self.registeredLine(sandbox)), "run 1: \(first.lines)")
        let sessions: String = first.lines.suffix(5).prefix(2).joined(separator: " ")
        #expect(sessions.hasPrefix("New Claude Code sessions load the plugin by themselves; there is nothing to add ")
                && sessions.hasSuffix(" If you move or rename NapCat.app, the plugin stops"), "run 1: \(first.lines)")
        let closing: [String] = ["until the app is back at \(sandbox.app) and you run this script again.",
                                 "Undo with ./scripts/uninstall-claude-plugin.sh and the one command it names.", ""]
        #expect(Array(first.lines.suffix(3)) == closing, "run 1: \(first.lines)")
        let registering = Self.lists + [Self.add(sandbox), Self.install, Self.pluginList]
        #expect(sandbox.claudeArguments == registering, "run 1: \(sandbox.claudeArguments)")
        #expect(sandbox.isDeclared && sandbox.isInstalled)
        try Self.expectReceipt(sandbox, "run 1")

        try sandbox.write(sandbox.receipt, "version=0\npath=/elsewhere\n", mode: 0o644)
        let second = try sandbox.install()
        #expect(second.status == 0 && second.errors.isEmpty, "run 2: \(second.errors)")
        #expect(second.lines.contains(Self.unchangedLine(sandbox)), "run 2: \(second.lines)")
        #expect(!second.lines.contains { $0.hasPrefix("registered:") }, "run 2: \(second.lines)")
        #expect(sandbox.claudeArguments == registering + Self.lists, "run 2: \(sandbox.claudeArguments)")
        try Self.expectReceipt(sandbox, "run 2 rewrites the receipt")
        #expect(sandbox.claudeCalls.allSatisfy { $0.cwd == "/" }, "Claude Code runs from /: \(sandbox.claudeCalls.map(\.cwd))")
    }

    /// The marketplace alone, or the plugin alone, is not the registration:
    /// both commands run, and Claude Code's "already" answers are ok ones.
    /// An empty list of load errors is no error.
    @Test func aHalfRegistrationIsCompleted() throws {
        for (marketplace, plugin) in [(true, false), (false, true)] {
            let sandbox = try Sandbox()
            try sandbox.register(marketplace: marketplace, plugin: plugin)
            try sandbox.answer("plugins-installed", Self.plugins(Self.entry(folder: sandbox.pluginRoot, more: "\n    \"errors\": [],")))
            let run = try sandbox.install()
            #expect(run.status == 0 && run.lines.contains(Self.registeredLine(sandbox)), "\(marketplace), \(plugin): \(run.errors)")
            #expect(sandbox.claudeArguments == Self.lists + [Self.add(sandbox), Self.install, Self.pluginList])
            try Self.expectReceipt(sandbox, "\(marketplace), \(plugin)")
        }
    }

    // MARK: - The copy a run executes

    /// Each copy differs from the committed script in exactly two lines, the
    /// PATH pin and the fixed place, and each committed line is the one the
    /// owner's run executes.
    @Test func theSandboxCopyDiffersInExactlyTwoLines() throws {
        let sandbox = try Sandbox()
        for name in [Self.installer, Self.uninstaller] {
            let original = ChannelInstallStructureTests.lines(try ChannelInstallStructureTests.read("scripts/" + name))
            let copy = ChannelInstallStructureTests.lines(try sandbox.copyText(name))
            try #require(original.count == copy.count, "\(name)")
            let changed = zip(original, copy).filter { $0.0 != $0.1 }
            #expect(changed.map(\.0) == [SetupScriptTests.pinnedPathLine, Self.placeLine], "\(name): \(changed)")
            #expect(changed.map(\.1) == ["PATH=\(sandbox.tools):/usr/bin:/bin:/usr/sbin:/sbin; export PATH", "APP=\"\(sandbox.app)\""],
                    "\(name): \(changed)")
        }
    }

    /// A variable of the caller's under a name the script uses changes
    /// neither the place, the team, the requirement nor what is registered:
    /// a second bundle named by each of them is never read.
    @Test func noVariableChangesThePlaceOrTheTeam() throws {
        let sandbox = try Sandbox()
        let elsewhere = sandbox.root + "/elsewhere/NapCat.app"
        let names = ["APP", "LINK_HELPER", "LINK_COUNT", "MARKETPLACE_ROOT", "PLUGIN_ROOT", "PLUGIN_FILES", "NAPCAT_APP", "PHYSICAL_APP", "FOLDERS", "ABOVE",
                     "INFO_PLIST", "APPROVALS_DIR", "RECEIPT", "CLAUDE_BIN", "CALLER_PATH", "ANSWER_READER", "KNOWN", "STRAY"]
        var environment = Dictionary(uniqueKeysWithValues: names.map { ($0, elsewhere) })
        for name in ["TEAM_IDENTIFIER", "TEAM_REQUIREMENT", "LINK_IDENTIFIER", "BUNDLE_IDENTIFIER", "MARKETPLACE_NAME", "PLUGIN_NAME",
                     "PLUGIN_ID", "MY_UID", "MARKETPLACE", "PLUGIN", "FAULT", "HELPER_FLAGS", "ANSWER_WORDS", "PLUGIN_SOURCE", "PLUGIN_MODULE",
                     "PLUGIN_VERSION", "FOUND_MARKETPLACE_NAME", "FOUND_PLUGIN_COUNT", "FOUND_PLUGIN_ENTRY", "FOUND_PLUGIN_SOURCE",
                     "FOUND_PLUGIN_NAME", "FOUND_MODULE_COUNT", "FOUND_MODULE"] {
            environment[name] = "ABCDE12345"
        }
        let run = try sandbox.install(environment: environment)
        #expect(run.status == 0 && run.lines.contains(Self.registeredLine(sandbox)), "\(run.errors)")
        try Self.expectReceipt(sandbox, "with the variables set")
        let requirements = sandbox.requirements
        #expect(requirements.count == 2 && requirements.allSatisfy { $0.contains(sandbox.team) }, "\(requirements)")

        let refused = try Sandbox()
        try refused.setAside(refused.app)
        Self.expectRefusedBeforeAnything(try refused.install(environment: environment), refused, "\(refused.app) is missing",
                                         "no app at the place, another one named by the variables")
    }

    // MARK: - This run

    @Test func anArgumentIsRefused() throws {
        let sandbox = try Sandbox()
        for arguments in [[sandbox.app], ["--force"], [""], ["-h"], [sandbox.app, sandbox.app]] {
            let run = try sandbox.run(Self.installer, arguments)
            Self.expectRefusedBeforeAnything(run, sandbox, "it takes no argument", "\(arguments)")
        }
        #expect(sandbox.codesignCalls.isEmpty, "nothing was verified either")
    }

    @Test func rootIsRefused() throws {
        let sandbox = try Sandbox()
        try sandbox.write(sandbox.tools + "/id", ChannelInstallScriptTests.idStub, mode: 0o755)
        try sandbox.write(sandbox.root + "/id-u", "0\n")
        Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "run this as yourself, not as root", "as root")
        #expect(sandbox.codesignCalls.isEmpty, "nothing was verified either")
    }

    @Test func aHomeThatIsNotAnExistingFolderIsRefused() throws {
        let sandbox = try Sandbox()
        try sandbox.write(sandbox.root + "/a-file", "")
        let cases = [("home", "HOME is not an absolute path."), (sandbox.root + "/nowhere", "does not exist."),
                     (sandbox.root + "/a-file", "does not exist.")]
        for (home, fragment) in cases {
            Self.expectRefusedBeforeAnything(try sandbox.run(Self.installer, home: home), sandbox, fragment, home)
        }
    }

    // MARK: - The place

    @Test func anAppThatIsMissingOrNotAFolderOrALinkIsRefused() throws {
        let shapes: [(String, (Sandbox) throws -> Void)] = [
            ("missing", { try $0.setAside($0.app) }),
            ("a file", { try $0.setAside($0.app); try $0.write($0.app, "") }),
            ("a symlink", { try $0.replaceByLink($0.app) }),
        ]
        for (name, shape) in shapes {
            let sandbox = try Sandbox()
            try shape(sandbox)
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "\(sandbox.app) is missing or is not a bundle directory", name)
        }
    }

    /// A symlink above the app, and the app's name in another letter case
    /// (where the volume finds it under both), do not resolve to themselves.
    @Test func anAppThatDoesNotResolveToItselfIsRefused() throws {
        let linked = try Sandbox()
        try linked.replaceByLink(linked.applications)
        Self.expectRefusedBeforeAnything(try linked.install(), linked, "\(linked.app) does not resolve to itself", "a symlink above")
        let renamed = try Sandbox()
        try FileManager.default.moveItem(atPath: renamed.app, toPath: renamed.applications + "/napcat.app")
        if renamed.exists(renamed.app) {
            Self.expectRefusedBeforeAnything(try renamed.install(), renamed, "\(renamed.app) does not resolve to itself", "another letter case")
        }
    }

    /// The startup volume is the device of its data volume or that of `/`:
    /// either is accepted, and no other. A data volume whose device cannot
    /// be read is no match.
    @Test func anAppOffTheStartupVolumeIsRefused() throws {
        let data = "/System/Volumes/Data"
        for (app, dataDevice, root, passes) in [("7", "8", "9", false), ("7", "7", "9", true), ("7", "8", "7", true),
                                               ("7", "fails", "9", false), ("7", "fails", "7", true)] {
            let sandbox = try Sandbox()
            try sandbox.statAnswers([(Self.deviceFormat, sandbox.app, app), (Self.deviceFormat, data, dataDevice), (Self.deviceFormat, "/", root)])
            let run = try sandbox.install()
            if passes {
                #expect(run.status == 0 && sandbox.isInstalled, "\(app), \(dataDevice), \(root): \(run.errors)")
            } else {
                Self.expectRefusedBeforeAnything(run, sandbox, "\(sandbox.app) is not on the startup volume.", "another device")
            }
        }
    }

    /// Every folder from `/` down is under the rule: each one of the
    /// bundle's in turn, the one above it, and `/` itself.
    @Test func aFolderOthersMayWriteToIsRefusedWhereverItIs() throws {
        for index in 0...10 {
            let sandbox = try Sandbox()
            let folder = ([sandbox.applications] + sandbox.folders)[index]
            try sandbox.mode(0o757, folder)
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "the folder \(folder) is writable by others.", folder)
        }
        for folder in ["/", "/private"] {
            let sandbox = try Sandbox()
            try sandbox.statAnswers([(Self.ownershipFormat, folder, "4 757 0 0")])
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "the folder \(folder) is writable by others.", folder)
        }
    }

    /// A folder that is a symlink, is no folder or is missing, belongs to
    /// another user, is writable by a group other than 0 or 80, or whose
    /// `stat` answer has another form. The error names the first such folder.
    @Test func aFolderOfTheWrongKindOwnerOrGroupIsRefused() throws {
        typealias Shape = (Sandbox) throws -> Void
        let cases: [(String, Shape, (Sandbox) -> String)] = [
            ("a symlink", { try $0.replaceByLink($0.marketplaceRoot + "/plugins") },
             { "the folder \($0.marketplaceRoot)/plugins is not a folder (a symlink is refused)." }),
            ("a file", { try $0.setAside($0.pluginRoot + "/hooks"); try $0.write($0.pluginRoot + "/hooks", "") },
             { "the folder \($0.pluginRoot)/hooks is not a folder (a symlink is refused)." }),
            ("missing", { try $0.setAside($0.pluginRoot + "/.claude-plugin") },
             { "the folder \($0.pluginRoot)/.claude-plugin is missing." }),
            ("another user's", { try $0.statAnswers([(Self.ownershipFormat, $0.app + "/Contents", "4 755 12345 0")]) },
             { "the folder \($0.app)/Contents is owned by neither root nor you." }),
            ("group-writable for another group", { try $0.statAnswers([(Self.ownershipFormat, $0.pluginRoot, "4 775 0 20")]) },
             { "the folder \($0.pluginRoot) is writable by a group other than wheel or admin." }),
            ("an answer of another form", { try $0.statAnswers([(Self.ownershipFormat, $0.app + "/Contents", "drwxr-xr-x root wheel")]) },
             { "the folder \($0.app)/Contents cannot be checked." }),
            ("two folders at fault", { try $0.mode(0o757, $0.pluginRoot); try $0.mode(0o757, $0.app + "/Contents/MacOS") },
             { "the folder \($0.app)/Contents/MacOS is writable by others." }),
        ]
        for (name, shape, fragment) in cases {
            let sandbox = try Sandbox()
            try shape(sandbox)
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, fragment(sandbox), name)
        }
    }

    /// What the stock /Applications is, passes: a folder root owns, writable
    /// by the group admin (80) or wheel (0), with an entry that denies
    /// deletion; and an entry that allows reading alone.
    @Test func theStockFoldersPass() throws {
        let sandbox = try Sandbox()
        try sandbox.statAnswers([(Self.ownershipFormat, sandbox.applications, "4 775 0 80"), (Self.ownershipFormat, "/", "4 775 0 0"),
                                 (Self.ownershipFormat, sandbox.helper, "10 775 0 80")])
        try sandbox.access("group:everyone deny delete", sandbox.applications)
        try sandbox.access("group:everyone deny write,append", sandbox.helper)
        try sandbox.access("user:nobody allow list,search,readattr,readextattr,readsecurity,file_inherit,directory_inherit,limit_inherit,only_inherit",
                           sandbox.pluginRoot)
        try sandbox.access("user:nobody allow read,execute", sandbox.pluginFiles[3])
        let run = try sandbox.install()
        #expect(run.status == 0 && sandbox.isInstalled, "\(run.errors)")
    }

    /// An access-control entry that allows any write-class right is refused
    /// on every folder and file under the rule, whatever else it allows.
    @Test func anAccessControlEntryThatAllowsAChangeIsRefusedWhereverItIs() throws {
        let onFolders = ["add_file", "add_subdirectory", "delete_child", "delete", "writeattr", "writeextattr", "writesecurity", "chown",
                         "list,add_file", "search,readattr,delete_child", "add_file,file_inherit,directory_inherit,only_inherit"]
        let onFiles = ["write", "append", "read,write", "writesecurity", "chown"]
        let count = try Sandbox().folders.count
        for index in 0...count {
            let sandbox = try Sandbox()
            let folder = ([sandbox.applications] + sandbox.folders)[index]
            try sandbox.access("group:everyone allow " + onFolders[index % onFolders.count], folder)
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "\(folder) carries an access-control entry that allows a change.",
                                             "\(onFolders[index % onFolders.count]) on \(folder)")
        }
        for (index, rights) in onFiles.enumerated() {
            let sandbox = try Sandbox()
            let file = ([sandbox.helper] + sandbox.pluginFiles)[index]
            try sandbox.access("group:everyone deny delete", file)
            try sandbox.access("user:nobody allow " + rights, file)
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "\(file) carries an access-control entry that allows a change.",
                                             "\(rights) on \(file)")
        }
    }

    /// An access-control listing the script cannot read is a refusal too: an
    /// entry of another form, a right it does not know, and no listing.
    @Test func anAccessControlListingItCannotReadIsRefused() throws {
        let cases = [("another form", "printf 'drwxr-xr-x+ 3 0 0 96 /\\n 0: everyone\\n'", "carries an access-control entry that allows a change."),
                     ("an unknown right", "printf 'drwxr-xr-x+ 3 0 0 96 /\\n 0: everyone allow list,rename\\n'",
                      "carries an access-control entry that allows a change."),
                     ("no listing", "exit 1", "cannot be checked.")]
        for (name, body, fragment) in cases {
            let sandbox = try Sandbox()
            try sandbox.write(sandbox.tools + "/ls", "#!/bin/bash\n\(body)\n", mode: 0o755)
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, fragment, name)
        }
    }

    /// The helper and each of the four files: missing, or writable by
    /// others; and, for the helper and one of them, every other fault.
    @Test func aBundledFileThatIsNotSafeIsRefused() throws {
        for index in 0...4 {
            for missing in [true, false] {
                let sandbox = try Sandbox()
                let file = ([sandbox.helper] + sandbox.pluginFiles)[index]
                if missing { try sandbox.setAside(file) } else { try sandbox.mode(0o757, file) }
                Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "the file \(file) is \(missing ? "missing" : "writable by others").", file)
            }
        }
        typealias Shape = (Sandbox, String) throws -> Void
        let shapes: [(String, Shape, String)] = [
            ("a symlink", { try $0.replaceByLink($1) }, "is not a regular file (a symlink is refused)."),
            ("a folder", { try $0.setAside($1); try FileManager.default.createDirectory(atPath: $1, withIntermediateDirectories: false) },
             "is not a regular file (a symlink is refused)."),
            ("another user's", { try $0.statAnswers([(Self.ownershipFormat, $1, "10 755 12345 0")]) }, "is owned by neither root nor you."),
            ("group-writable for another group", { try $0.statAnswers([(Self.ownershipFormat, $1, "10 775 0 20")]) },
             "is writable by a group other than wheel or admin."),
        ]
        for (name, shape, fragment) in shapes {
            for index in [0, 4] {
                let sandbox = try Sandbox()
                let file = ([sandbox.helper] + sandbox.pluginFiles)[index]
                try shape(sandbox, file)
                Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "the file \(file) \(fragment)", "\(name): \(file)")
            }
        }
        let sandbox = try Sandbox()
        try sandbox.mode(0o644, sandbox.helper)
        Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "the file \(sandbox.helper) is not executable.", "not executable")
    }

    /// The helper has exactly one name on disk; a count that cannot be read
    /// is refused too. No signature is read.
    @Test func aHelperWithASecondNameIsRefused() throws {
        let cases: [(String, (Sandbox) throws -> Void)] = [
            ("a second name", { try FileManager.default.linkItem(atPath: $0.helper, toPath: $0.root + "/a-second-name") }),
            ("no count", { try $0.statAnswers([(Self.linksFormat, $0.helper, "")]) }),
        ]
        for (name, shape) in cases {
            let sandbox = try Sandbox()
            try shape(sandbox)
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "the file \(sandbox.helper) must have exactly one name on disk.", name)
            #expect(sandbox.codesignCalls.isEmpty, "\(name)")
        }
    }

    /// The marketplace folder holds the four files and their folders and
    /// nothing else: an entry of any kind is refused, at its root and beside
    /// the module, and so is a listing that fails. No signature is read.
    @Test func anythingElseInTheMarketplaceFolderIsRefused() throws {
        typealias Shape = (Sandbox, String) throws -> Void
        let shapes: [(String, Shape)] = [
            ("a file", { try $0.write($1 + "/notes.txt", "") }),
            ("a dot-file", { try $0.write($1 + "/.notes", "") }),
            ("a name with a line break", { try $0.write($1 + "/\n", "") }),
            ("a folder", { try FileManager.default.createDirectory(atPath: $1 + "/more", withIntermediateDirectories: false) }),
            ("a symlink", { try FileManager.default.createSymbolicLink(atPath: $1 + "/more.js", withDestinationPath: $0.pluginFiles[3]) }),
        ]
        func expectRefused(_ sandbox: Sandbox, _ name: String) throws {
            Self.expectRefusedBeforeAnything(
                try sandbox.install(), sandbox,
                "the folder \(sandbox.marketplaceRoot) must hold the plugin's four files and their folders, and nothing else.", name)
            #expect(sandbox.codesignCalls.isEmpty, "\(name): \(sandbox.codesignCalls)")
        }
        for (name, shape) in shapes {
            for besideTheModule in [false, true] {
                let sandbox = try Sandbox()
                let folder = besideTheModule ? sandbox.pluginRoot + "/hooks" : sandbox.marketplaceRoot
                try shape(sandbox, folder)
                try expectRefused(sandbox, "\(name) in \(folder)")
            }
        }
        let unread = try Sandbox()
        try unread.failingTool("find")
        try expectRefused(unread, "a listing that fails")
    }

    // MARK: - The signatures

    @Test func aBrokenSignatureOrSealIsRefused() throws {
        for role in Role.allCases {
            let sandbox = try Sandbox()
            try sandbox.write(sandbox.root + "/codesign/\(role.rawValue)-verify", "1\n")
            let path = role == .app ? sandbox.app : sandbox.helper
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "\(path) fails codesign --verify --strict.", role.rawValue)
        }
    }

    @Test func aHelperOfAnotherNameIsRefused() throws {
        for identifier in ["com.muratalkan.napcat.channel", "com.muratalkan.napcat", "com.muratalkan.napcat.link2", "napcat-link"] {
            let sandbox = try Sandbox()
            try sandbox.sign(.helper, as: identifier)
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "\(sandbox.helper) is not signed as \(sandbox.identifier(.helper)).",
                                             identifier)
        }
    }

    /// Every way the two can fail to name NapCat's team: no team, a
    /// different one on either side, another on both, a malformed line.
    @Test func aBuildOfAnotherTeamIsRefused() throws {
        let other = "ABCDE12345"
        let probe = try Sandbox()
        let noTeam = "no team (an ad-hoc or unsigned build)"
        let ours = "team \(probe.team)", theirs = "team \(other)"
        typealias Signing = (Sandbox) throws -> Void
        let cases: [(String, Signing, String)] = [
            ("both ad-hoc", { try $0.sign(.app, team: .some(nil)); try $0.sign(.helper, team: .some(nil)) }, "signed for \(noTeam), not NapCat's \(ours)."),
            ("helper ad-hoc", { try $0.sign(.helper, team: .some(nil)) }, "is signed for \(noTeam), but "),
            ("app ad-hoc", { try $0.sign(.app, team: .some(nil)) }, "is signed for \(ours), but "),
            ("helper of another team", { try $0.sign(.helper, team: other) }, "is signed for \(theirs), but "),
            ("app of another team", { try $0.sign(.app, team: other) }, " for \(theirs)."),
            ("both of another team", { try $0.sign(.app, team: other); try $0.sign(.helper, team: other) },
             "signed for \(theirs), not NapCat's \(ours)."),
            ("a malformed helper team", { try $0.sign(.helper, teamLines: ["TeamIdentifier=ABCDE1234"]) }, "codesign names a malformed team for "),
            ("two app teams", { try $0.sign(.app, teamLines: ["TeamIdentifier=\($0.team)", "TeamIdentifier=\(other)"]) },
             "codesign names a malformed team for "),
        ]
        for (name, sign, fragment) in cases {
            let sandbox = try Sandbox()
            try sign(sandbox)
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, fragment, name)
        }
    }

    /// A signature that claims the identifier and the team while Apple's
    /// chain proves neither, another team, another identifier, or an Apple
    /// Development certificate.
    @Test func aClaimAppleDoesNotProveIsRefused() throws {
        for role in Role.allCases {
            typealias Signing = (Sandbox) throws -> Void
            let cases: [(String, Signing)] = [
                ("nothing proven", { try $0.sign(role); try $0.setAside($0.root + "/codesign/\(role.rawValue)-anchor") }),
                ("another team proven", { try $0.sign(role, proven: ($0.identifier(role), "ABCDE12345")) }),
                ("another identifier proven", { try $0.sign(role, proven: ("com.example.other", $0.team)) }),
                ("an Apple Development certificate", { try $0.sign(role, certificate: "development") }),
            ]
            for (name, sign) in cases {
                let sandbox = try Sandbox()
                try sign(sandbox)
                let path = role == .app ? sandbox.app : sandbox.helper
                Self.expectRefusedBeforeAnything(
                    try sandbox.install(), sandbox,
                    "\(path) is not signed as \(sandbox.identifier(role)) with a Developer ID Application certificate Apple issued to team \(sandbox.team).",
                    "\(role.rawValue): \(name)")
            }
        }
    }

    /// The two requirements compile for the REAL codesign: an Apple-signed
    /// binary of another team fails them with status 3 ("does not satisfy"),
    /// not 1 (a syntax error, which every signature would fail).
    @Test func theRequirementsCompileForTheRealCodesign() throws {
        let sandbox = try Sandbox()
        #expect(try sandbox.install().status == 0)
        let developerID = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
            + " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"\(sandbox.team)\""
        let expected = [Role.helper, .app].map { "=identifier \"\(sandbox.identifier($0))\" and " + developerID }
        #expect(sandbox.requirements == expected, "\(sandbox.requirements)")
        for requirement in expected {
            let status = try Self.start("/usr/bin/codesign", ["--verify", "--strict", "-R", requirement, "/usr/bin/true"])
            #expect(status == 3, "\(requirement) must compile, and not fit /usr/bin/true")
        }
        #expect(try Self.start("/usr/bin/codesign", ["--verify", "--strict", "-R", "=anchor apple generic and and", "/usr/bin/true"]) == 1,
                "vacuity: a syntax error is status 1")
    }

    @Test func aHelperWithEntitlementsIsRefused() throws {
        let entry = "<key>com.apple.security.get-task-allow</key><true/>"
        let plist = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>" + entry + "</dict></plist>"
        let empty = plist.replacingOccurrences(of: entry, with: "")
        for (name, text, status, fragment) in [("one entitlement", plist, "0", "carries entitlements."),
                                               ("an empty list of entitlements", empty, "0", "carries entitlements."),
                                               ("an answer that failed", "", "1", "codesign cannot read the entitlements of ")] {
            let sandbox = try Sandbox()
            try sandbox.write(sandbox.root + "/codesign/helper-entitlements", text)
            try sandbox.write(sandbox.root + "/codesign/helper-entitlements-status", status + "\n")
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, fragment, name)
        }
    }

    /// The hardened-runtime flag must be present on the helper, also when
    /// the app lacks it too; beside another flag it counts.
    @Test func aHelperWithoutTheHardenedRuntimeIsRefused() throws {
        for (name, flags, onBoth) in [("no flag", "0x0(none)", false), ("no flag on either", "0x0(none)", true),
                                      ("another flag", "0x2000(library-validation)", false), ("a longer name", "0x1(runtime-x)", false)] {
            let sandbox = try Sandbox()
            try sandbox.sign(.helper, flags: flags)
            if onBoth { try sandbox.sign(.app, flags: flags) }
            Self.expectRefusedBeforeAnything(try sandbox.install(), sandbox, "\(sandbox.helper) is signed without the hardened runtime.", name)
        }
        let sandbox = try Sandbox()
        try sandbox.sign(.helper, flags: "0x12000(library-validation,runtime)")
        #expect(try sandbox.install().status == 0, "the flag beside another")
    }

    @Test func aBundleOfAnotherIdentifierIsRefused() throws {
        let changed = try Sandbox()
        let plist = changed.app + "/Contents/Info.plist"
        let text = try #require(changed.read(plist))
        let other = text.replacingOccurrences(of: "<string>\(changed.bundleIdentifier)</string>", with: "<string>com.example.other</string>")
        try #require(other != text)
        try changed.write(plist, other)
        Self.expectRefusedBeforeAnything(try changed.install(), changed, "its bundle identifier is not \(changed.bundleIdentifier)", "another identifier")
        let missing = try Sandbox()
        try missing.setAside(missing.app + "/Contents/Info.plist")
        Self.expectRefusedBeforeAnything(try missing.install(), missing, "its bundle identifier is not \(missing.bundleIdentifier)", "no Info.plist")
    }

    // MARK: - The plugin's manifests

    /// Changes of the committed manifests, one value each: the file, the part
    /// that is replaced, and what stands there instead.
    typealias Change = (name: String, file: Int, pattern: String, replacement: String)

    static func expectManifestsRefused(_ changes: [Change]) throws {
        for (name, file, pattern, replacement) in changes {
            let sandbox = try Sandbox()
            try sandbox.change(file, pattern, replacement)
            expectRefusedBeforeAnything(
                try sandbox.install(), sandbox,
                "the plugin in \(sandbox.marketplaceRoot) is not the one this script registers", "\(name): \(committedFiles[file])")
            #expect(sandbox.requirements.count == 2, "\(name): read after the signatures")
        }
    }

    /// Each of the eight values, wrong alone.
    @Test func aPluginOfAnotherNamePlaceVersionOrModuleIsRefused() throws {
        try Self.expectManifestsRefused([
            ("another marketplace", 0, #""napcat-app""#, #""napcat-apps""#),
            ("two plugins", 0, #"\}\s*\]"#, #"}, { "name": "example-tool", "source": "./plugins/example-tool" } ]"#),
            ("no plugin", 0, #"(?s)"plugins": \[.*\]"#, #""plugins": []"#),
            ("another plugin in the marketplace", 0, #""name": "napcat","#, #""name": "napcat2","#),
            ("another source", 0, #""\./plugins/napcat""#, #""./plugins/example-tool""#),
            ("another plugin", 1, #""name": "napcat","#, #""name": "napcat2","#),
            ("a version of two numbers", 1, #""version": "[^"]*""#, #""version": "1.0""#),
            ("a version with a letter", 1, #""version": "[^"]*""#, #""version": "1.0.0b""#),
            ("an empty version", 1, #""version": "[^"]*""#, #""version": """#),
            ("a version with a number of ten digits", 1, #""version": "[^"]*""#, #""version": "1.0.1234567890""#),
            ("two modules", 2, #""\./register\.js""#, #""./register.js", "./example.js""#),
            ("no module", 2, #""\./register\.js""#, ""),
            ("another module", 2, #""\./register\.js""#, #""./example.js""#),
        ])
    }

    /// Each of the eight values missing, or of another kind: a dictionary
    /// whose one key is the text, and a text where a list belongs.
    @Test func aManifestThatDoesNotNameAValueAsTextIsRefused() throws {
        try Self.expectManifestsRefused([
            ("no marketplace name", 0, #""name": "napcat-app","#, ""),
            ("no list of plugins", 0, #"(?s),\s*"plugins": \[.*\]"#, ""),
            ("no plugin name in the marketplace", 0, #""name": "napcat","#, ""),
            ("no source", 0, #""source": "[^"]*","#, ""),
            ("no plugin name", 1, #""name": "napcat","#, ""),
            ("no version", 1, #""version": "[^"]*","#, ""),
            ("no list of modules", 2, #""modules": \[.*\]"#, ""),
            ("an empty list of modules", 2, #"\[.*\]"#, "[]"),
            ("a marketplace name of another kind", 0, #""napcat-app""#, #"{ "napcat-app": "" }"#),
            ("a list of plugins that is a text", 0, #"(?s)"plugins": \[.*\]"#, #""plugins": "1""#),
            ("a plugin name in the marketplace of another kind", 0, #""name": "napcat""#, #""name": { "napcat": "" }"#),
            ("a source of another kind", 0, #""\./plugins/napcat""#, #"{ "./plugins/napcat": "" }"#),
            ("a plugin name of another kind", 1, #""name": "napcat""#, #""name": { "napcat": "" }"#),
            ("a version of another kind", 1, #""version": "[^"]*""#, #""version": { "1.0.0": "" }"#),
            ("a list of modules that is a text", 2, #"\[.*\]"#, #""1""#),
            ("a module of another kind", 2, #""\./register\.js""#, #"{ "./register.js": "" }"#),
        ])
    }

    @Test func aManifestThatIsNotJSONIsRefused() throws {
        try Self.expectManifestsRefused((0...2).map { ("plain text", $0, #"(?s)^.*$"#, "this is no manifest\n") })
    }

    /// The receipt names the version the bundle's own manifest names.
    @Test func theReceiptNamesTheVersionOfThePluginInTheBundle() throws {
        for version in ["2.13.7", "123456789.123456789.123456789"] {
            let sandbox = try Sandbox()
            try sandbox.change(1, #""version": "[^"]*""#, "\"version\": \"\(version)\"")
            let run = try sandbox.install()
            #expect(run.status == 0 && run.lines.contains(Self.registeredLine(sandbox)), "\(version): \(run.errors)")
            try Self.expectReceipt(sandbox, version, version: version)
        }
    }

    // MARK: - The receipt's folder

    @Test func aReceiptFolderThatIsNotSafeIsRefused() throws {
        typealias Shape = (Sandbox) throws -> Void
        let cases: [(String, Shape, String)] = [
            ("the folder is a symlink", { sandbox in
                let elsewhere = sandbox.root + "/elsewhere"
                try FileManager.default.createDirectory(atPath: elsewhere, withIntermediateDirectories: true)
                try sandbox.writeReceipt("")
                try sandbox.setAside(sandbox.approvals)
                try FileManager.default.createSymbolicLink(atPath: sandbox.approvals, withDestinationPath: elsewhere)
            }, "is a symlink; refusing to write the receipt through it."),
            ("the folder is a file", { try $0.writeReceipt(""); try $0.setAside($0.approvals); try $0.write($0.approvals, "") }, "cannot create "),
            ("the folder above is a file", { sandbox in
                try sandbox.writeReceipt("")
                let above = String(sandbox.approvals.dropLast("/approvals".count))
                try sandbox.setAside(above)
                try sandbox.write(above, "")
            }, "cannot create "),
            ("another user's folder", { sandbox in
                try sandbox.writeReceipt("")
                try sandbox.setAside(sandbox.receipt)
                try sandbox.statAnswers([(Self.ownerFormat, sandbox.approvals, "12345")])
            }, "is not a directory of yours; refusing to write the receipt there."),
            ("the receipt is a symlink", { sandbox in
                try sandbox.writeReceipt("")
                try sandbox.setAside(sandbox.receipt)
                try FileManager.default.createSymbolicLink(atPath: sandbox.receipt, withDestinationPath: sandbox.root + "/nowhere")
            }, "is a symlink or not a regular file; refusing to write through it."),
            ("the receipt is a folder", { sandbox in
                try sandbox.writeReceipt("")
                try sandbox.setAside(sandbox.receipt)
                try FileManager.default.createDirectory(atPath: sandbox.receipt, withIntermediateDirectories: false)
            }, "is a symlink or not a regular file; refusing to write through it."),
        ]
        for (name, shape, fragment) in cases {
            let sandbox = try Sandbox()
            try shape(sandbox)
            let run = try sandbox.install()
            Self.expectRefusedUnregistered(run, sandbox, fragment, name, asked: [])
            #expect(!sandbox.exists(sandbox.root + "/elsewhere/napcat-link-registration") && !sandbox.exists(sandbox.root + "/nowhere"),
                    "\(name): written through the link")
        }
    }

    // MARK: - What Claude Code has registered

    @Test func noClaudeOnTheCallersPathIsRefused() throws {
        for (name, path) in [("none", "/usr/bin:/bin"), ("only by a relative folder", "bin:/usr/bin:/bin")] {
            let sandbox = try Sandbox()
            let run = try sandbox.run(Self.installer, path: path)
            Self.expectRefusedUnregistered(run, sandbox, "cannot find the claude command on your PATH.", name, asked: [])
        }
    }

    /// Answers that are not one JSON value of the documented shape, for
    /// either list: every one is unknown.
    static func unreadableLists(_ good: String) -> [(String, Data, Int32)] {
        let text = Data(good.utf8)
        // One name's "é" cut to its first byte: right but for that byte.
        let marked = Data(good.replacingOccurrences(of: "example-tools", with: "example\u{E9}tools").utf8)
        let badByte = Data(marked.filter { $0 != 0xA9 })
        return [
            ("another status", text, 3),
            ("nothing", Data(), 0),
            ("words", Data("No plugins installed.\n".utf8), 0),
            ("a second value", text + Data("[]\n".utf8), 0),
            ("a line before it", Data("Note\n".utf8) + text, 0),
            ("cut short", text.dropLast(3), 0),
            ("a byte that is not UTF-8", badByte, 0),
            ("a byte-order mark", Data([0xEF, 0xBB, 0xBF]) + text, 0),
            ("a NUL", text + Data([0]), 0),
            ("a property list", Data("({ name = x; id = \"x@y\"; })".utf8), 0),
            ("an object", Data("{\"installed\":\(good)}".utf8), 0),
            ("null", Data("null\n".utf8), 0),
            ("an entry that is not an object", Data("[[]]\n".utf8), 0),
        ]
    }
    /// Entries of the wrong shape: a missing member, or one of another type.
    static let misshapenMarketplaces = [
        #"[{"source":"directory","path":"/x"}]"#, #"[{"name":7,"source":"github"}]"#, #"[{"name":"","source":"github"}]"#,
        #"[{"name":"example-tools"}]"#, #"[{"name":"example-tools","source":{"source":"github"}}]"#,
        #"[{"name":"napcat-app","source":"directory"}]"#, #"[{"name":"napcat-app","source":"directory","path":null}]"#,
        #"[{"name":"napcat-app","source":"github","repo":"a/b"},{"name":"napcat-app","source":"github","repo":"a/b"}]"#,
    ]
    static let misshapenPlugins = [
        #"[{"scope":"user","enabled":true}]"#, #"[{"id":7,"scope":"user","enabled":true}]"#, #"[{"id":"napcat","scope":"user","enabled":true}]"#,
        #"[{"id":"napcat@","scope":"user","enabled":true}]"#, #"[{"id":"@x","scope":"user","enabled":true}]"#,
        #"[{"id":"napcat@a@b","scope":"user","enabled":true}]"#, #"[{"id":"x@y","enabled":true}]"#, #"[{"id":"x@y","scope":["user"],"enabled":true}]"#,
        #"[{"id":"x@y","scope":"user"}]"#, #"[{"id":"x@y","scope":"user","enabled":"true"}]"#, #"[{"id":"x@y","scope":"user","enabled":1}]"#,
        #"[{"id":"napcat@napcat-app","scope":"user","enabled":true,"readFromFolder":7}]"#,
        #"[{"id":"napcat@napcat-app","scope":"user","enabled":true,"errors":"none"}]"#,
        #"[{"id":"napcat@napcat-app","scope":"user","enabled":true,"errors":[7]}]"#,
        #"[{"id":"napcat@napcat-app","scope":"user","enabled":true},{"id":"napcat@napcat-app","scope":"user","enabled":true}]"#,
    ]

    @Test func anUnreadableListIsRefused() throws {
        for (answer, good, misshapen, asked, fragment) in [
            ("marketplaces", Self.marketplaces(), Self.misshapenMarketplaces, [Self.marketplaceList], "cannot read Claude Code's marketplaces: "),
            ("plugins", Self.plugins(), Self.misshapenPlugins, Self.lists, "cannot read Claude Code's plugins: "),
        ] {
            let shapes: [(String, Data, Int32)] = misshapen.map { ($0, Data($0.utf8), 0) }
            let answers: [(String, Data, Int32)] = Self.unreadableLists(good) + shapes
            for (name, bytes, status) in answers {
                let sandbox = try Sandbox()
                try sandbox.answer(answer, bytes: bytes, status: status)
                Self.expectRefusedUnregistered(try sandbox.install(), sandbox, fragment, "\(answer): \(name)", asked: asked)
            }
        }
    }

    /// A word that is not one of the reader's own for that list, an empty
    /// one among them, is an unknown answer: nothing is registered.
    @Test func aWordThatIsNotTheReadersOwnIsRefused() throws {
        for (kind, another, asked, fragment) in [
            ("marketplaces", "exact\n", [Self.marketplaceList], "cannot read Claude Code's marketplaces: "),
            ("plugins", "ours\n", Self.lists, "cannot read Claude Code's plugins: "),
        ] {
            for word in ["", "maybe\n", "none\nours\n", "none maybe\n", another] {
                let sandbox = try Sandbox()
                try sandbox.readerWord(kind, word)
                Self.expectRefusedUnregistered(try sandbox.install(), sandbox, fragment, "\(kind): '\(word)'", asked: asked)
            }
        }
    }

    /// The same words in the C locale and in the UTF-8 locale a Mac's
    /// Terminal sets, for an answer that is read and for one that is not.
    @Test func everyLocaleReadsTheSame() throws {
        for locale in ChannelInstallScriptTests.locales {
            for variable in ["LANG", "LC_ALL"] {
                let good = try Sandbox()
                let run = try good.install(environment: [variable: locale])
                #expect(run.status == 0 && run.lines.contains(Self.registeredLine(good)), "\(variable)=\(locale): \(run.errors)")
                let bad = try Sandbox()
                let bytes = try #require(Self.unreadableLists(Self.plugins()).first { $0.0 == "a byte that is not UTF-8" }).1
                try bad.answer("plugins", bytes: bytes)
                Self.expectRefusedUnregistered(try bad.install(environment: [variable: locale]), bad, "cannot read Claude Code's plugins: ",
                                               "\(variable)=\(locale)")
            }
        }
    }

    @Test func anotherMarketplaceOfTheNameIsLeftAlone() throws {
        let github = "  {\n    \"name\": \"napcat-app\",\n    \"source\": \"github\",\n    \"repo\": \"someone/napcat-app\",\n"
            + "    \"installLocation\": \"/Users/someone/x\"\n  }"
        let probe = try Sandbox()
        #expect(probe.marketplaceRoot.hasSuffix("/Contents/Resources/claude"))
        let cases: [(String, (Sandbox) -> String)] = [
            ("a github source", { _ in github }),
            ("a file source at the folder", { Self.ownMarketplace($0.marketplaceRoot, source: "file") }),
            ("another folder", { _ in Self.ownMarketplace("/Users/someone/market") }),
            ("a trailing slash", { Self.ownMarketplace($0.marketplaceRoot + "/") }),
            ("the folder above", { Self.ownMarketplace(String($0.marketplaceRoot.dropLast("/claude".count))) }),
        ]
        for (name, own) in cases {
            let sandbox = try Sandbox()
            try sandbox.answer("marketplaces", Self.marketplaces(own(sandbox)))
            Self.expectRefusedUnregistered(try sandbox.install(), sandbox, "another marketplace is registered as napcat-app; it was left alone. "
                + "See it with: 'claude plugin marketplace list'" + Self.promise, name)
        }
    }

    /// A plugin of the name from any other marketplace, at any scope, and
    /// this one at another scope, alone or beside the user-scope one.
    @Test func anotherPluginOfTheNameIsLeftAlone() throws {
        let cases: [(String, (Sandbox) -> [String])] = [
            ("another marketplace's", { _ in [Self.entry("napcat@example-market", folder: nil)] }),
            ("another marketplace's, disabled", { _ in [Self.entry("napcat@example-market", enabled: "false", folder: nil)] }),
            ("another marketplace's, for a project", { _ in [Self.entry("napcat@example-market", scope: "project", folder: nil)] }),
            ("a synced one", { _ in [Self.entry("napcat@synced", scope: "synced", folder: nil)] }),
            ("one of a skills folder", { _ in [Self.entry("napcat@skills-dir", folder: nil)] }),
            ("this one, for a project", { [Self.entry(scope: "project", folder: $0.pluginRoot)] }),
            ("this one, twice", { [Self.entry(folder: $0.pluginRoot), Self.entry(scope: "local", folder: $0.pluginRoot)] }),
            ("this one, beside another", { [Self.entry(folder: $0.pluginRoot), Self.entry("napcat@example-market", folder: nil)] }),
        ]
        for (name, own) in cases {
            let sandbox = try Sandbox()
            let entries = own(sandbox)
            try sandbox.answer("plugins", entries.count == 1 ? Self.plugins(entries[0]) : Self.plugins(entries[0], entries[1]))
            Self.expectRefusedUnregistered(try sandbox.install(), sandbox, "a plugin named napcat is already installed from another marketplace "
                + "or at another scope; it was left alone. See it with: 'claude plugin list'" + Self.promise, name)
        }
    }

    @Test func aDisabledPluginIsLeftAsItWasSet() throws {
        let sandbox = try Sandbox()
        try sandbox.answer("plugins", Self.plugins(Self.entry(enabled: "false", folder: sandbox.pluginRoot)))
        Self.expectRefusedUnregistered(try sandbox.install(), sandbox, "napcat@napcat-app is installed but disabled; it was left as you set it. "
            + "Enable it with: 'claude plugin enable napcat@napcat-app --scope user'" + Self.promise, "disabled")
    }

    // MARK: - The registration

    static func failed(_ command: String, _ name: String) -> String {
        "{\"command\":\"\(command)\",\"\(name)\":\"napcat\",\"outcome\":\"failed\",\"message\":\"It failed\",\"failureCode\":\"unknown\"}\n"
    }

    @Test func anAddThatDoesNotAnswerOkStopsThere() throws {
        let cases: [(String, String, Int32)] = [
            ("failed", Self.failed("marketplace-add", "marketplace"), 1),
            ("ok under another status", Self.added, 1),
            ("another marketplace", Self.added.replacingOccurrences(of: "\"marketplace\":\"napcat-app\"", with: "\"marketplace\":\"example\""), 0),
            ("another command", Self.added.replacingOccurrences(of: "marketplace-add", with: "marketplace-update"), 0),
            ("another outcome", Self.added.replacingOccurrences(of: "\"ok\"", with: "\"done\""), 0),
            ("a line before it", "Note\n" + Self.added, 0),
            ("a list", "[" + Self.added + "]", 0),
        ]
        for (name, text, status) in cases {
            let sandbox = try Sandbox()
            try sandbox.answer("add", text, status: status, messages: "\u{2718} It failed\n")
            let run = try sandbox.install()
            Self.expectStoppedWithoutReceipt(
                run, sandbox, ["did not answer that napcat-app was added. No plugin was installed and no receipt was written; "
                    + "the marketplace may be declared. See it with: claude plugin marketplace list"],
                name, asked: Self.lists + [Self.add(sandbox)])
            #expect(!sandbox.isInstalled, "\(name)")
            #expect(run.stderr.contains("It failed"), "\(name): Claude Code's own message is shown")
        }
    }

    @Test func anInstallThatDoesNotAnswerOkStopsThere() throws {
        let cases: [(String, String, Int32)] = [
            ("failed", Self.failed("install", "plugin"), 1),
            ("ok under another status", Self.installed, 1),
            ("another plugin", Self.installed.replacingOccurrences(of: "\"pluginId\":\"napcat@", with: "\"pluginId\":\"other@"), 0),
            ("no plugin", Self.installed.replacingOccurrences(of: "\"pluginId\":\"napcat@napcat-app\",", with: ""), 0),
            ("another scope", Self.installed.replacingOccurrences(of: "\"scope\":\"user\"", with: "\"scope\":\"project\""), 0),
            ("a second value", Self.installed + Self.installed, 0),
        ]
        for (name, text, status) in cases {
            let sandbox = try Sandbox()
            try sandbox.answer("install", text, status: status)
            let asked = Self.lists + [Self.add(sandbox), Self.install]
            Self.expectStoppedWithoutReceipt(try sandbox.install(), sandbox,
                                             ["did not answer that napcat@napcat-app was installed. The marketplace napcat-app is declared, "
                                                + "the plugin may be installed, and no receipt was written.", "./scripts/uninstall-claude-plugin.sh"],
                                             name, asked: asked)
        }
    }

    /// The read-back must show the one entry, at user scope, enabled, loaded
    /// from the bundle's own folder, without an error. The error says what
    /// may be registered, not that it is.
    @Test func aReadBackThatIsNotTheRegistrationStopsWithoutAReceipt() throws {
        let cases: [(String, (Sandbox) -> String, Int32)] = [
            ("not listed", { _ in Self.plugins() }, 0),
            ("disabled", { Self.plugins(Self.entry(enabled: "false", folder: $0.pluginRoot)) }, 0),
            ("a load error", { Self.plugins(Self.entry(folder: $0.pluginRoot, more: "\n    \"errors\": [\"It did not load\"],")) }, 0),
            ("loaded from a copy", { _ in Self.plugins(Self.entry(folder: nil)) }, 0),
            ("loaded from another folder", { Self.plugins(Self.entry(folder: $0.pluginRoot + "2")) }, 0),
            ("at another scope", { Self.plugins(Self.entry(scope: "project", folder: $0.pluginRoot)) }, 0),
            ("listed twice", { Self.plugins(Self.entry(folder: $0.pluginRoot), Self.entry(folder: $0.pluginRoot)) }, 0),
            ("beside another of the name", { Self.plugins(Self.entry(folder: $0.pluginRoot), Self.entry("napcat@example-market", folder: nil)) }, 0),
            ("another status", { Self.plugins(Self.entry(folder: $0.pluginRoot)) }, 1),
            ("not readable", { _ in "Installed plugins:\n" }, 0),
        ]
        for (name, text, status) in cases {
            let sandbox = try Sandbox()
            try sandbox.answer("plugins-installed", text(sandbox), status: status)
            let asked = Self.lists + [Self.add(sandbox), Self.install, Self.pluginList]
            Self.expectStoppedWithoutReceipt(try sandbox.install(), sandbox,
                                             ["does not list napcat@napcat-app once, at user scope, enabled, loaded from \(sandbox.pluginRoot), without an error. "
                                                + "The marketplace napcat-app and the plugin may be registered, and no receipt was written.",
                                              "./scripts/uninstall-claude-plugin.sh"], name, asked: asked)
        }
    }

    /// Each step of writing the receipt, failing: the error says the plugin
    /// is registered, and nothing is left in the folder.
    @Test func aReceiptThatCannotBeWrittenIsReported() throws {
        for tool in ["date", "mktemp", "chmod", "mv"] {
            let sandbox = try Sandbox()
            if tool == "chmod" {
                try sandbox.write(sandbox.tools + "/chmod", "#!/bin/bash\n[ \"$1\" != 600 ] || exit 1\nexec /bin/chmod \"$@\"\n", mode: 0o755)
            } else {
                try sandbox.failingTool(tool)
            }
            Self.expectStoppedWithoutReceipt(try sandbox.install(), sandbox,
                                             ["cannot write \(sandbox.receipt). napcat@napcat-app is registered and no receipt was written.",
                                              "./scripts/uninstall-claude-plugin.sh"],
                                             tool, asked: Self.lists + [Self.add(sandbox), Self.install, Self.pluginList])
        }
    }

    // MARK: - The uninstaller

    /// What every report of a declared marketplace ends with.
    static let advice = "This script never removes a marketplace's declaration. To remove it yourself: claude plugin marketplace remove "
        + "napcat-app --scope user (Claude Code then also uninstalls every plugin you installed from that marketplace, this plugin at "
        + "another scope or for one project included, and deletes what those plugins saved). To check that nothing is left, run this script again"
    /// The last line when that declaration is all that is left.
    static let stepLeft = "Finished. One step is left for you: see above."

    static func expectLeft(_ run: Sandbox.Run, _ sandbox: Sandbox, _ fragment: String, _ name: String, asked: [String] = lists,
                           sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(run.status == 1, "\(name): status \(run.status)", sourceLocation: sourceLocation)
        #expect(run.stderr.contains("uninstall-claude-plugin finished WITH ERRORS:") && !run.stderr.contains(stepLeft), "\(name): \(run.errors)",
                sourceLocation: sourceLocation)
        #expect(run.stderr.contains(fragment), "\(name): the error must say '\(fragment)', got \(run.errors)", sourceLocation: sourceLocation)
        #expect(!run.stdout.contains("removed: the plugin") && !run.stdout.contains("Done."), "\(name): \(run.lines)", sourceLocation: sourceLocation)
        #expect(sandbox.claudeArguments == asked, "\(name): \(sandbox.claudeArguments)", sourceLocation: sourceLocation)
        #expect(sandbox.claudeCalls.allSatisfy { $0.cwd == "/" }, "\(name): Claude Code runs from /", sourceLocation: sourceLocation)
        for other in otherNames {
            #expect(!run.stderr.contains(other) && !run.stdout.contains(other), "\(name): names \(other)", sourceLocation: sourceLocation)
        }
    }

    @Test func theUninstallerRefusesAnArgumentRootAndNoHome() throws {
        let sandbox = try Sandbox()
        try sandbox.register()
        try sandbox.writeReceipt(sandbox.matchingReceipt)
        func expectRefused(_ run: Sandbox.Run, _ fragment: String) {
            #expect(run.status == 1 && run.errors.count == 1, "\(run.errors)")
            #expect(run.stderr.hasPrefix("uninstall-claude-plugin: error: ") && run.stderr.contains(fragment), "\(run.errors)")
            #expect(run.stderr.contains("Nothing was removed.") && sandbox.claudeCalls.isEmpty && sandbox.exists(sandbox.receipt), "\(run.errors)")
        }
        expectRefused(try sandbox.run(Self.uninstaller, [sandbox.app]), "it takes no argument")
        expectRefused(try sandbox.run(Self.uninstaller, home: "home"), "HOME is not an absolute path.")
        expectRefused(try sandbox.run(Self.uninstaller, home: sandbox.root + "/nowhere"), "does not exist.")
        try sandbox.write(sandbox.tools + "/id", ChannelInstallScriptTests.idStub, mode: 0o755)
        try sandbox.write(sandbox.root + "/id-u", "0\n")
        expectRefused(try sandbox.uninstall(), "not as root")
    }

    /// Nothing registered: only the lists are asked for, and a receipt that
    /// was left is removed. It needs no app at the place.
    @Test func theUninstallerFindsNothingToRemove() throws {
        let sandbox = try Sandbox()
        try sandbox.setAside(sandbox.app)
        for hasReceipt in [false, true] {
            if hasReceipt { try sandbox.writeReceipt(sandbox.matchingReceipt) }
            let run = try sandbox.uninstall()
            #expect(run.status == 0 && run.errors.isEmpty, "\(run.errors)")
            #expect(run.lines.contains { $0.hasPrefix("ok: neither the marketplace napcat-app nor the plugin napcat@napcat-app") }, "\(run.lines)")
            #expect(run.lines.contains(hasReceipt ? "removed: \(sandbox.receipt)" : "ok: \(sandbox.receipt) not present; nothing to remove"))
            #expect(!sandbox.exists(sandbox.receipt))
        }
        #expect(sandbox.claudeArguments == Self.lists + Self.lists)
        #expect(sandbox.exists(sandbox.approvals), "the approvals folder stays")
    }

    /// The registration the receipt records: the plugin is uninstalled, also
    /// when it is disabled or does not load, and the receipt is removed with
    /// it. The marketplace stays declared: the run reports it, with the
    /// command that removes it, and a second run reports it again and
    /// changes nothing. Once the declaration is gone, a run finds nothing.
    /// The first two say that one step is left, not that something failed.
    @Test func theUninstallerRemovesWhatTheInstallerRegistered() throws {
        let entries: [(String, (Sandbox) -> String)] = [
            ("as the installer leaves it", { Self.entry(folder: $0.pluginRoot) }),
            ("disabled", { Self.entry(enabled: "false", folder: $0.pluginRoot) }),
            ("with a load error", { Self.entry(folder: $0.pluginRoot, more: "\n    \"errors\": [\"It did not load\"],") }),
        ]
        for (name, entry) in entries {
            let sandbox = try Sandbox()
            #expect(try sandbox.install().status == 0, "\(name)")
            let asked = sandbox.claudeArguments
            try sandbox.answer("plugins-installed", Self.plugins(entry(sandbox)))
            let run = try sandbox.uninstall()
            let removed: [String] = ["removed: the plugin napcat@napcat-app (user scope)", "removed: \(sandbox.receipt)", ""]
            let declared: String = "the marketplace napcat-app is still declared, at \(sandbox.marketplaceRoot). " + Self.advice
            let uninstalling: [String] = asked + Self.lists + [Self.uninstall]
            #expect(run.status == 1 && run.lines == removed, "\(name): \(run.lines)")
            #expect(run.errors == [declared, Self.stepLeft], "\(name): \(run.errors)")
            #expect(sandbox.claudeArguments == uninstalling, "\(name): \(sandbox.claudeArguments)")
            #expect(!sandbox.isInstalled && sandbox.isDeclared && !sandbox.exists(sandbox.receipt), "\(name)")
            #expect(sandbox.exists(sandbox.approvals), "\(name): the approvals folder stays")
            for path in sandbox.folders + sandbox.pluginFiles + [sandbox.helper] { #expect(sandbox.exists(path), "\(name): \(path)") }

            let again = try sandbox.uninstall()
            let alone: String = "left alone: the marketplace napcat-app is declared, at \(sandbox.marketplaceRoot), "
                + "without the plugin napcat@napcat-app (user scope). " + Self.advice
            let listedAgain: [String] = uninstalling + Self.lists
            #expect(again.status == 1 && again.lines == [""], "\(name): \(again.lines)")
            #expect(again.errors == [alone, Self.stepLeft], "\(name): \(again.errors)")
            #expect(sandbox.claudeArguments == listedAgain && sandbox.isDeclared, "\(name): \(sandbox.claudeArguments)")

            // Your own command, as the report names it: the declaration is gone.
            try sandbox.setAside(sandbox.root + "/claude/declared")
            let last = try sandbox.uninstall()
            #expect(last.status == 0 && last.errors.isEmpty, "\(name): \(last.errors)")
            try #require(last.lines.count == 4, "\(name): \(last.lines)")
            let noReceipt: String = "ok: \(sandbox.receipt) not present; nothing to remove"
            #expect(last.lines[0].hasSuffix("is registered; nothing to remove") && last.lines[1] == noReceipt, "\(name): \(last.lines)")
            #expect(last.lines[2].hasPrefix("Done. ") && last.lines[3].isEmpty, "\(name): \(last.lines)")
            let listedLast: [String] = listedAgain + Self.lists
            #expect(sandbox.claudeArguments == listedLast, "\(name): \(sandbox.claudeArguments)")
            #expect(sandbox.claudeCalls.allSatisfy { $0.cwd == "/" }, "\(name)")
        }
    }

    /// Beside the installer's registration, the plugin at another scope:
    /// the plugin at user scope is uninstalled and the receipt removed with
    /// it; the other install is reported and left, and the marketplace
    /// stays declared.
    @Test func anInstallAtAnotherScopeIsReportedAndLeft() throws {
        for scope in ["project", "local", "managed"] {
            let sandbox = try Sandbox()
            try sandbox.register()
            try sandbox.writeReceipt(sandbox.matchingReceipt)
            try sandbox.answer("plugins-installed", Self.plugins(Self.entry(folder: sandbox.pluginRoot), Self.entry(scope: scope, folder: sandbox.pluginRoot)))
            let run = try sandbox.uninstall()
            let removed: [String] = ["removed: the plugin napcat@napcat-app (user scope)", "removed: \(sandbox.receipt)", ""]
            let elsewhere: String = "  - left alone: napcat@napcat-app is installed at another scope, where the installer never puts it. "
                + "See them with: claude plugin marketplace list, and: claude plugin list"
            let declared: String = "  - the marketplace napcat-app is still declared, at \(sandbox.marketplaceRoot). " + Self.advice
            #expect(run.status == 1 && run.lines == removed, "\(scope): \(run.lines)")
            #expect(run.errors == ["uninstall-claude-plugin finished WITH ERRORS:", elsewhere, declared], "\(scope): \(run.errors)")
            #expect(sandbox.claudeArguments == Self.lists + [Self.uninstall], "\(scope): \(sandbox.claudeArguments)")
            #expect(!sandbox.isInstalled && sandbox.isDeclared && !sandbox.exists(sandbox.receipt), "\(scope)")
        }
    }

    /// The declared marketplace is the step left for you only when it is all
    /// that is left. Beside a failed step, another plugin of the name, a
    /// linked folder or a receipt that is still there, the run ends with the
    /// error heading and lists every entry.
    @Test func theDeclarationBesideAnythingElseIsAnError() throws {
        typealias Shape = (Sandbox) throws -> Void
        let foreign = Self.entry("napcat@example-market", folder: nil)
        let another = "  - left alone: a plugin named napcat is installed from another marketplace. "
        let cases: [(String, Shape, [String])] = [
            ("the receipt cannot be removed", { try $0.register(); try $0.writeReceipt($0.matchingReceipt); try $0.failingTool("rm") },
             ["  - the marketplace napcat-app is still declared, ", "  - could not remove "]),
            ("beside another plugin of the name", { sandbox in
                try sandbox.register()
                try sandbox.writeReceipt(sandbox.matchingReceipt)
                try sandbox.answer("plugins-installed", Self.plugins(Self.entry(folder: sandbox.pluginRoot), foreign))
            }, [another, "  - the marketplace napcat-app is still declared, "]),
            ("declared alone, beside another plugin of the name", { try $0.register(plugin: false); try $0.answer("plugins", Self.plugins(foreign)) },
             [another, "  - left alone: the marketplace napcat-app is declared, "]),
            ("declared alone, the approvals folder a symlink", { sandbox in
                try sandbox.register(plugin: false)
                try sandbox.writeReceipt("")
                try sandbox.setAside(sandbox.receipt)
                try sandbox.replaceByLink(sandbox.approvals)
            }, ["  - left alone: the marketplace napcat-app is declared, ", "  - "]),
            ("declared alone, a receipt there", { try $0.register(plugin: false); try $0.writeReceipt($0.matchingReceipt) },
             ["  - left alone: the marketplace napcat-app is declared, "]),
            ("declared alone, the receipt a symlink to nothing", { sandbox in
                try sandbox.register(plugin: false)
                try sandbox.writeReceipt("")
                try sandbox.setAside(sandbox.receipt)
                try FileManager.default.createSymbolicLink(atPath: sandbox.receipt, withDestinationPath: sandbox.root + "/nowhere")
            }, ["  - left alone: the marketplace napcat-app is declared, "]),
        ]
        for (name, shape, entries) in cases {
            let sandbox = try Sandbox()
            try shape(sandbox)
            let run = try sandbox.uninstall()
            #expect(run.status == 1 && run.errors.first == "uninstall-claude-plugin finished WITH ERRORS:", "\(name): \(run.errors)")
            let listed = Array(run.errors.dropFirst())
            #expect(listed.count == entries.count && zip(listed, entries).allSatisfy { $0.0.hasPrefix($0.1) }, "\(name): \(run.errors)")
            #expect(listed.filter { $0.hasSuffix(Self.advice) }.count == 1 && !run.stderr.contains(Self.stepLeft), "\(name): \(run.errors)")
        }
    }

    /// Without all three (the plugin at user scope, the marketplace at the
    /// folder, a receipt that records that folder) nothing is removed. A
    /// receipt that is there is kept, and the run says so.
    @Test func theUninstallerLeavesAloneWhatItCannotShowIsTheInstallers() throws {
        typealias Shape = (Sandbox) throws -> Void
        let noReceipt: [String] = [", so this script cannot show the installer registered it. To uninstall it yourself: "
            + "claude plugin uninstall napcat@napcat-app --scope user; then run this script again."]
        let marketplaceAlone: [String] = ["without the plugin napcat@napcat-app (user scope). " + Self.advice]
        let cases: [(String, Shape, [String])] = [
            ("no receipt", { try $0.setAside($0.receipt) }, noReceipt),
            ("a receipt of another path", { try $0.writeReceipt("version=1\npath=/Users/someone/market\n") }, noReceipt),
            ("a receipt of a longer path", { try $0.writeReceipt("version=1\npath=\($0.marketplaceRoot)/\n") }, noReceipt),
            ("two paths", { try $0.writeReceipt($0.matchingReceipt + "path=/Users/someone/market\n") }, noReceipt),
            ("no path", { try $0.writeReceipt("version=1\n") }, noReceipt),
            ("the path past the first 1 KiB", { sandbox in
                try sandbox.writeReceipt("version=" + String(repeating: "1", count: 1100) + "\n" + sandbox.matchingReceipt)
            }, noReceipt),
            ("another marketplace", { try $0.answer("marketplaces-declared", Self.marketplaces(Self.ownMarketplace("/Users/someone/market"))) },
             ["the marketplace registered as napcat-app is not NapCat's folder ", "/Contents/Resources/claude; nothing was removed. "]),
            ("no marketplace", { try $0.setAside($0.root + "/claude/declared") },
             ["the plugin napcat@napcat-app (user scope) is registered without the marketplace napcat-app"]),
            ("no plugin", { try $0.setAside($0.root + "/claude/installed") }, marketplaceAlone),
            ("the plugin at another scope only", { try $0.answer("plugins-installed", Self.plugins(Self.entry(scope: "project", folder: $0.pluginRoot))) },
             marketplaceAlone),
        ]
        for (name, shape, fragments) in cases {
            let sandbox = try Sandbox()
            try sandbox.register()
            try sandbox.writeReceipt(sandbox.matchingReceipt)
            try shape(sandbox)
            let before = sandbox.read(sandbox.receipt)
            let run = try sandbox.uninstall()
            for fragment in fragments { Self.expectLeft(run, sandbox, fragment, name) }
            let kept: String = "kept: \(sandbox.receipt), for the registration reported below"
            #expect(run.lines.contains(kept) == (before != nil), "\(name): \(run.lines)")
            #expect(sandbox.read(sandbox.receipt) == before, "\(name): the receipt is kept as it was")
        }
    }

    /// Another plugin of the name, or this one at another scope, is reported
    /// and left, whatever else the run does.
    @Test func theUninstallerReportsAnotherPluginOfTheName() throws {
        let foreign = "left alone: a plugin named napcat is installed from another marketplace."
        let elsewhere = "left alone: napcat@napcat-app is installed at another scope, where the installer never puts it."
        for (entry, fragment) in [(Self.entry("napcat@example-market", folder: nil), foreign), (Self.entry(scope: "project", folder: nil), elsewhere)] {
            let alone = try Sandbox()
            try alone.answer("plugins", Self.plugins(entry))
            Self.expectLeft(try alone.uninstall(), alone, fragment, "alone")
            let beside = try Sandbox()
            try beside.register()
            try beside.writeReceipt(beside.matchingReceipt)
            try beside.answer("plugins-installed", Self.plugins(Self.entry(folder: beside.pluginRoot), entry))
            let run = try beside.uninstall()
            #expect(run.status == 1 && run.stderr.contains(fragment) && !beside.isInstalled, "beside the installer's: \(run.errors)")
        }
    }

    /// What the uninstaller says of a list it cannot read.
    static let unreadLists = "cannot read Claude Code's marketplaces and plugins: it answered in a way this script does not recognise; "
        + "nothing was removed. "

    /// An unreadable answer to either list is an error, never "nothing to
    /// remove", and the receipt is kept.
    @Test func anUnreadableListIsAnUninstallError() throws {
        for (answer, good, asked) in [("marketplaces-declared", Self.marketplaces(), [Self.marketplaceList]), ("plugins-installed", Self.plugins(), Self.lists)] {
            for (name, bytes, status) in Self.unreadableLists(good) {
                let sandbox = try Sandbox()
                try sandbox.register()
                try sandbox.writeReceipt(sandbox.matchingReceipt)
                try sandbox.answer(answer, bytes: bytes, status: status)
                Self.expectLeft(try sandbox.uninstall(), sandbox, Self.unreadLists, "\(answer): \(name)", asked: asked)
                #expect(sandbox.exists(sandbox.receipt), "\(answer): \(name)")
            }
        }
        let sandbox = try Sandbox()
        try sandbox.writeReceipt(sandbox.matchingReceipt)
        let run = try sandbox.run(Self.uninstaller, path: "/usr/bin:/bin")
        Self.expectLeft(run, sandbox, "cannot find the claude command on your PATH; nothing was removed. ", "no claude", asked: [])
        #expect(sandbox.exists(sandbox.receipt))
    }

    /// The same for the uninstaller: nothing is uninstalled and the receipt
    /// is kept.
    @Test func aWordThatIsNotTheReadersOwnIsAnUninstallError() throws {
        for (kind, asked) in [("marketplaces", [Self.marketplaceList]), ("plugins", Self.lists)] {
            for word in ["", "maybe\n", "exact maybe\n"] {
                let sandbox = try Sandbox()
                try sandbox.register()
                try sandbox.writeReceipt(sandbox.matchingReceipt)
                try sandbox.readerWord(kind, word)
                Self.expectLeft(try sandbox.uninstall(), sandbox, Self.unreadLists, "\(kind): '\(word)'", asked: asked)
                #expect(sandbox.isInstalled && sandbox.read(sandbox.receipt) == sandbox.matchingReceipt, "\(kind): '\(word)'")
            }
        }
    }

    /// An uninstall that does not answer ok is an error, and the receipt is
    /// kept for a later run.
    @Test func anUninstallThatDoesNotAnswerOkKeepsTheReceipt() throws {
        let cases: [(String, String, Int32)] = [
            ("failed", Self.notInstalled, 1),
            ("ok under another status", Self.uninstalled, 1),
            ("another plugin", Self.uninstalled.replacingOccurrences(of: "\"pluginId\":\"napcat@", with: "\"pluginId\":\"other@"), 0),
            ("another scope", Self.uninstalled.replacingOccurrences(of: "\"scope\":\"user\"", with: "\"scope\":\"local\""), 0),
            ("another command", Self.uninstalled.replacingOccurrences(of: "\"command\":\"uninstall\"", with: "\"command\":\"install\""), 0),
            ("words", "Successfully uninstalled plugin: napcat (scope: user)\n", 0),
        ]
        for (name, text, status) in cases {
            let sandbox = try Sandbox()
            try sandbox.register()
            try sandbox.writeReceipt(sandbox.matchingReceipt)
            try sandbox.answer("uninstall", text, status: status)
            Self.expectLeft(try sandbox.uninstall(), sandbox, "claude plugin uninstall did not answer that napcat@napcat-app was removed", name,
                            asked: Self.lists + [Self.uninstall])
            #expect(sandbox.read(sandbox.receipt) == sandbox.matchingReceipt, "\(name)")
        }
    }

    /// A symlinked approvals folder: no receipt is read or removed through
    /// it. A receipt that is a symlink or a folder is reported and left. With
    /// the plugin registered, a receipt that is a symlink is not read
    /// either, whatever it records: nothing is uninstalled.
    @Test func theUninstallerFollowsNoLink() throws {
        for registered in [true, false] {
            let sandbox = try Sandbox()
            if registered { try sandbox.register() }
            try sandbox.writeReceipt(sandbox.matchingReceipt)
            try sandbox.replaceByLink(sandbox.approvals)
            Self.expectLeft(try sandbox.uninstall(), sandbox, "\(sandbox.approvals) is a symlink, which the installer refuses", "folder, \(registered)")
            #expect(sandbox.read(sandbox.receipt) == sandbox.matchingReceipt && sandbox.isInstalled == registered)
        }
        for asFolder in [true, false] {
            let sandbox = try Sandbox()
            try sandbox.writeReceipt(sandbox.matchingReceipt)
            if asFolder {
                try sandbox.setAside(sandbox.receipt)
                try FileManager.default.createDirectory(atPath: sandbox.receipt, withIntermediateDirectories: false)
            } else {
                try sandbox.replaceByLink(sandbox.receipt)
            }
            Self.expectLeft(try sandbox.uninstall(), sandbox, "\(sandbox.receipt) is ", "receipt, \(asFolder)")
            #expect(sandbox.exists(sandbox.receipt))
        }
        let linked = try Sandbox()
        try linked.register()
        try linked.writeReceipt(linked.matchingReceipt)
        try linked.replaceByLink(linked.receipt)
        Self.expectLeft(try linked.uninstall(), linked, "no readable receipt records \(linked.marketplaceRoot), so this script cannot show",
                        "a linked receipt, the plugin registered")
        #expect(linked.isInstalled && linked.read(linked.receipt) == linked.matchingReceipt)
    }
}
