// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// Command Line Tools frameworks folder does not ship.
import AppKit
import NapCatLink
import Testing

/// F4 replies: the reply link helper's source, read as TEXT. Its two folders
/// read no environment, no argument, no preferences and no keychain, write
/// no file, make no socket call of their own and name no network API, print
/// nothing and trap nowhere; each file's imports are pinned, and none spawns
/// a process or loads a library by name; `main` is pinned whole; the one
/// site that hands a reply's text on, the resolver, the place's comparison
/// and the clock are pinned; the fixed places are defined once; no test
/// depends on the tool or starts it; and no source of the other targets
/// names the link, but for the armed file's name on the Replies switch's
/// one line. Each lock fails on mutants of its own. Files are matched by
/// path.
struct LinkStructureTests {
    typealias Sources = [(path: String, text: String)]
    typealias RecordPath = ApprovalRecordPathStructureTests

    static let libraryFolder = "Sources/NapCatLink"
    static let toolFolder = "Sources/NapCatLinkTool"
    static let folders = [libraryFolder, toolFolder]
    static let mainPath = toolFolder + "/main.swift"
    static let pathsPath = libraryFolder + "/LinkPaths.swift"
    static let relayPath = libraryFolder + "/LinkRelay.swift"
    static let shellPath = libraryFolder + "/LinkShell.swift"
    static let otherTargets = ["Sources/NapCat", "Sources/NapCatSeam", "Sources/NapCatChannel", "Sources/NapCatWire"]
    static let thisFile = "Tests/NapCatTests/LinkStructureTests.swift"

    static func read(_ path: String) throws -> String {
        try String(contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent(path), encoding: .utf8)
    }

    /// Every file of `folders`, by path, sorted.
    static func files(_ folders: [String], suffix: String = ".swift") throws -> Sources {
        let root = LidGuardStructureTests.repoRoot()
        var files: Sources = []
        for folder in folders {
            for name in try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(folder).path).sorted()
            where name.hasSuffix(suffix) {
                files.append((folder + "/" + name, try read(folder + "/" + name)))
            }
        }
        return files
    }

    static func linkSources() throws -> Sources { try files(folders) }

    static func mutate(_ sources: Sources, _ path: String, _ transform: (String) -> String) -> Sources {
        sources.map { $0.path == path ? ($0.path, transform($0.text)) : $0 }
    }

    /// Code alone: comments removed, block comments and backticks cleaned.
    static func code(_ text: String) -> String {
        LidGuardStructureTests.cleaned(LidGuardStructureTests.codeOnly(text))
    }

    /// Code with every comment and every literal's characters blanked, line
    /// breaks kept.
    static func bare(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        let kinds = LidGuardStructureTests.lexemes(scalars)
        var kept = String.UnicodeScalarView()
        for index in scalars.indices {
            kept.append(kinds[index] == .code || scalars[index] == "\n" ? scalars[index] : " ")
        }
        return String(kept)
    }

    static func hits(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return ["<bad pattern \(pattern)>"] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    // MARK: - What the two folders never touch

    /// The keychain's item calls, named in parts, as the suite's keychain
    /// lint asks of every test file.
    static let itemCall = "Sec" + "Item"

    /// Each rule and the pattern that breaks it, read on the code alone.
    static let confinement: [(rule: String, pattern: String)] = [
        ("an environment read", #"\b(getenv|secure_getenv|environ|ProcessInfo|NSProcessInfo|_NSGetEnviron)\b"#),
        ("an argument read", #"\b(CommandLine|_NSGetArgv|_NSGetArgc)\b"#),
        ("a file write", #"\b(FileManager|FileHandle|fopen|freopen|fdopen|creat|openat|mkdir|unlink|rename|truncate|ftruncate|symlink)\b|\bopen\s*\(|\.write\s*\(\s*to"#),
        ("preferences", #"\b(UserDefaults|NSUserDefaults|CFPreferences\w*)\b"#),
        ("the keychain", #"\b("# + itemCall + #"\w*|kSec\w*|SecKeychain\w*|SecAccessControl\w*)\b"#),
        ("a Security import", #"\bimport\b[^\n]*\bSecurity\b"#),
        ("a socket call", #"(?<!SeamClient\.)\b(socket|socketpair|connect|bind|listen|accept|sendto|sendmsg|recvfrom|recvmsg|getsockopt|setsockopt|shutdown)\s*\("#),
        ("a network name", #"\b(Network|URLSession|URLRequest|NWConnection|NWListener|NWPathMonitor|NWEndpoint|CFStream\w*|CFSocket\w*|getaddrinfo|gethostbyname)\b"#),
        ("a print or log call", #"\b(print|debugPrint|dump|NSLog|fputs|fprintf|printf|puts|perror|os_log|Logger)\s*\(|\b(stderr|STDERR_FILENO|standardError)\b"#),
        ("a description of a value", #"\\\(|\bString\s*\(\s*(describing|reflecting)\s*:"#),
    ]

    /// The helper's one log line, whole: the closed code its link ended
    /// with, and no other value.
    static let logLine = ##"note: { Logger(subsystem: "com.muratalkan.napcat", category: "link").notice("\($0.code, privacy: .public)") },"##
    /// `main`'s two pinned uses of the error stream (pointed at /dev/null
    /// first, and handed to the shell, which never writes it) and its one
    /// log line.
    static let mainExemptions = [#"dup2(open("/dev/null", O_WRONLY), STDERR_FILENO) != STDERR_FILENO"#, "errorStream: STDERR_FILENO,", logLine]

    static func confinementFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (path, text) in sources {
            var scanned = code(text)
            if path == mainPath { for exemption in mainExemptions { scanned = scanned.replacingOccurrences(of: exemption, with: " ") } }
            for (rule, pattern) in confinement where !hits(pattern, in: scanned).isEmpty {
                failures.append("\(path): \(rule): \(hits(pattern, in: scanned))")
            }
        }
        return failures
    }

    @Test func theLinkFoldersTouchNothingButTheirDescriptorsAndTheSeam() throws {
        let sources = try Self.linkSources()
        #expect(sources.map(\.path) == [Self.pathsPath, Self.relayPath, Self.shellPath, Self.mainPath], "vacuity: \(sources.map(\.path))")
        let failures = Self.confinementFailures(sources)
        #expect(failures.isEmpty, "\(failures)")
    }

    @Test func theConfinementLockCatchesEachPlant() throws {
        let sources = try Self.linkSources()
        try #require(Self.confinementFailures(sources).isEmpty)
        let plants: [String] = [
            "let zz = getenv(\"PWD\")", "let zz = ProcessInfo.processInfo.environment", "let zz = CommandLine.arguments",
            "let zz = FileManager.default", "let zz = fopen(\"/tmp/x\", \"w\")", "let zz = open(\"/tmp/x\", O_CREAT)",
            "let zz = UserDefaults.standard", "let zz = " + Self.itemCall + "CopyMatching", "import Security", "let zz = Darwin.socket(AF_UNIX, 1, 0)",
            "let zz = connect(1, nil, 0)", "import Network", "let zz = URLSession.shared", "print(1)", "fputs(\"x\", stderr)",
            "let zz = write(STDERR_FILENO, nil, 0)", "let zz = Logger()", "let zz = \"\\(1)\"", "let zz = String(describing: 1)",
            "let zz = String(reflecting: 1)",
        ]
        for plant in plants {
            for path in [Self.shellPath, Self.mainPath] {
                let mutant = Self.mutate(sources, path) { $0 + "\n" + plant + "\n" }
                #expect(!Self.confinementFailures(mutant).isEmpty, "\(path): '\(plant)' must be caught")
            }
        }
        // The one log line, given another value or said twice.
        for (name, target, replacement) in [("the whole end logged", "$0.code, privacy", "$0, privacy"),
                                            ("a described end logged", "$0.code, privacy", "String(describing: $0), privacy"),
                                            ("a second value logged", "privacy: .public)\")", "privacy: .public) \\($0)\")")] {
            let mutant = Self.mutate(sources, Self.mainPath) { $0.replacingOccurrences(of: target, with: replacement) }
            #expect(mutant.map(\.text) != sources.map(\.text), "canary setup '\(name)': target text must exist")
            #expect(!Self.confinementFailures(mutant).isEmpty, "canary '\(name)' must be caught")
        }
        // Over-match controls: the seam's connect, a comment naming the
        // rules, and the error stream handed in by name.
        let controls = Self.mutate(sources, Self.shellPath) {
            $0 + "\n// getenv, print(x), Logger(), FileManager\nlet zy = SeamClient.connect(socketPath: \"\", queue: .main)\nlet zx = 1 != 2\n"
        }
        #expect(Self.confinementFailures(controls).isEmpty, "\(Self.confinementFailures(controls))")
    }

    // MARK: - Each file's imports, no process spawned, no library loaded

    /// Each file's imports, exactly, in order, by path.
    static let pinnedImports: [String: [String]] = [
        pathsPath: ["import NapCatSeam", "import NapCatWire"],
        relayPath: ["import CryptoKit", "import NapCatWire"],
        shellPath: ["import Darwin", "import Dispatch", "import NapCatSeam", "import NapCatWire"],
        mainPath: ["import Darwin", "import Dispatch", "import NapCatLink", "import NapCatSeam", "import os"],
    ]

    /// The pinned files that `sources` lacks: a lock would read nothing
    /// there.
    static func absent(in sources: Sources) -> [String] {
        pinnedImports.keys.sorted().filter { path in !sources.contains { $0.path == path } }.map { "\($0) is not read: the lock would be vacuous" }
    }

    /// Every file of the two folders is a pinned one, and in every scan copy
    /// of it the lines naming the import keyword are exactly its pinned
    /// imports (read as the seam's and the channel server's fence reads
    /// them).
    static func importFailures(_ sources: Sources) -> [String] {
        var failures: [String] = absent(in: sources)
        for (path, text) in sources {
            guard let pinned = pinnedImports[path] else {
                failures.append("\(path) is not a pinned file: a new file joins this lock first")
                continue
            }
            for copy in LidGuardStructureTests.constructorScanCopies(LidGuardStructureTests.codeOnly(text)) {
                let imports: [String] = SeamChannelStructureTests.importLines(copy)
                if imports != pinned { failures.append("\(path) imports \(imports), not exactly \(pinned)") }
            }
        }
        return RecordPath.unique(failures)
    }

    /// The seam's and the channel server's spawn pattern, over the two
    /// folders, in every scan copy, with no allowed site.
    static func spawnFailures(_ sources: Sources) -> [String] {
        var failures: [String] = absent(in: sources)
        for (path, text) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(LidGuardStructureTests.wholeLineCommentsRemoved(text)) {
                failures += RecordPath.siteFailures(SeamChannelStructureTests.spawnPattern, in: copy, file: path, allowed: [:],
                                                    rule: "the reply link's helper spawns no process and loads no library by name")
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func eachLinkFileImportsExactlyItsPinnedModules() throws {
        let sources: Sources = try Self.linkSources()
        #expect(Self.importFailures(sources).isEmpty, "\(Self.importFailures(sources))")
        #expect(sources.map(\.path).sorted() == Self.pinnedImports.keys.sorted(), "vacuity: the lock reads its four files, by path")
        for path in Self.pinnedImports.keys.sorted() {
            let first: String = try #require(Self.pinnedImports[path]?.first)
            let edits: [(String, (String) -> String)] = [
                ("a module added", { "import Foundation\n" + $0 }),
                ("one declaration imported", { "import struct Foundation.URL\n" + $0 }),
                ("a submodule imported", { "import Darwin.C\n" + $0 }),
                ("an import across two lines", { "import\n    Foundation\n" + $0 }),
                ("an import behind a condition", { "#if canImport(Foundation)\nimport Foundation\n#endif\n" + $0 }),
                ("a module name backticked", { "import `Foundation`\n" + $0 }),
                ("a module name behind a block comment", { "import /* x */ Foundation\n" + $0 }),
                ("an import re-exported", { $0.replacingOccurrences(of: first + "\n", with: "@_exported " + first + "\n") }),
                ("an import given an access level", { $0.replacingOccurrences(of: first + "\n", with: "public " + first + "\n") }),
                ("two imports on one line", { $0.replacingOccurrences(of: first + "\n", with: first + "; import Foundation\n") }),
                ("an import dropped", { $0.replacingOccurrences(of: first + "\n", with: "") }),
                ("an import twice", { $0.replacingOccurrences(of: first + "\n", with: first + "\n" + first + "\n") }),
            ]
            for (name, edit) in edits {
                let mutant: Sources = Self.mutate(sources, path, edit)
                #expect(mutant.map(\.text) != sources.map(\.text), "canary setup '\(name)' in \(path)")
                #expect(Self.importFailures(mutant).contains { $0.contains(path) }, "\(path): '\(name)' must be caught")
            }
            let gone: Sources = sources.filter { $0.path != path }
            #expect(Self.importFailures(gone).contains { $0.contains(path) }, "\(path) gone must be caught")
            // Over-match controls: whitespace, a trailing comment, and names
            // that only contain the keyword.
            let control: Sources = Self.mutate(sources, path) {
                $0.replacingOccurrences(of: first + "\n", with: first.replacingOccurrences(of: " ", with: "\t") + "  // once\n")
                    + "\nlet important = 1, reimport = 2, imports = 3\n/// never import Foundation\n"
            }
            #expect(control.map(\.text) != sources.map(\.text), "control setup in \(path)")
            #expect(Self.importFailures(control).isEmpty, "over-match: \(Self.importFailures(control))")
        }
        for folder in Self.folders {
            let added: String = folder + "/ZZNew.swift"
            #expect(Self.importFailures(sources + [(added, "enum ZZ {}\n")]).contains { $0.contains(added) }, "\(added) must be caught")
        }
    }

    @Test func noLinkFileSpawnsAProcessOrLoadsALibrary() throws {
        let sources: Sources = try Self.linkSources()
        #expect(Self.spawnFailures(sources).isEmpty, "\(Self.spawnFailures(sources))")
        #expect(sources.map(\.path).sorted() == Self.pinnedImports.keys.sorted(), "vacuity: the lock reads its four files, by path")
        let plants: [String] = [
            "_ = Process()", "_ = Foundation.Process()", "_ = NSTask()", "let spawn = posix_spawn", "let spawn = posix_spawnp",
            "_ = posix_spawn_file_actions_init", "let exec = execv", "let exec = Darwin.execve", "let split = `fork`", "_ = vfork()",
            "let run = Darwin./* x */system", "_ = popen(\"zz\", \"r\")", "_ = dlopen(nil, 0)", "let look = dlsym",
        ]
        for path in Self.pinnedImports.keys.sorted() {
            for plant in plants {
                let mutant: Sources = Self.mutate(sources, path) { $0 + "\nenum ZZ { static func zz() {\n    " + plant + "\n} }\n" }
                #expect(ApprovalChannelStructureTests.names(Self.spawnFailures(mutant), path), "\(path): '\(plant)' must be caught")
            }
            #expect(!Self.spawnFailures(sources.filter { $0.path != path }).isEmpty, "\(path) gone must be caught")
        }
        for folder in Self.folders {
            let added: String = folder + "/ZZSpawn.swift"
            let mutant: Sources = sources + [(added, "import Darwin\n\nenum ZZSpawn {\n    static let spawn = posix_spawn\n}\n")]
            #expect(ApprovalChannelStructureTests.names(Self.spawnFailures(mutant), added), "a spawn in \(added) must be caught")
        }
        // Over-match controls: names that only contain a word of the
        // pattern (the log's `subsystem:` and the `LinkSystem` type among
        // them already), and a whole-line comment naming some.
        let controls: Sources = Self.mutate(sources, Self.shellPath) {
            $0 + "\nlet processed = 0, systems = 1, forked = 2, execute = 3, dlopened = 4\n/// never Process(), never posix_spawn, never fork()\n"
        }
        #expect(Self.spawnFailures(controls).isEmpty, "over-match: \(Self.spawnFailures(controls))")
    }

    // MARK: - Nothing traps

    static let trapPatterns: [(rule: String, pattern: String)] = [
        ("a trap call", #"\b(fatalError|precondition|preconditionFailure|assert|assertionFailure)\s*\("#),
        ("a forced try or cast", #"\b(try|as)!"#),
        ("a forced unwrap", #"[\w\)\]\}]!(?!=)"#),
    ]

    static func trapFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (path, text) in sources {
            let scanned = bare(text)
            for (rule, pattern) in trapPatterns where !hits(pattern, in: scanned).isEmpty {
                failures.append("\(path): \(rule): \(hits(pattern, in: scanned))")
            }
        }
        return failures
    }

    @Test func theLinkFoldersNeverTrap() throws {
        let sources = try Self.linkSources()
        #expect(Self.trapFailures(sources).isEmpty, "\(Self.trapFailures(sources))")
        for plant in ["fatalError(\"x\")", "precondition(true)", "assert(true)", "let zz = try! f()", "let zz = x as! Int", "let zz = x!",
                      "let zz = f()!.count", "let zz = a[0]!"] {
            let mutant = Self.mutate(sources, Self.relayPath) { $0 + "\n" + plant + "\n" }
            #expect(!Self.trapFailures(mutant).isEmpty, "'\(plant)' must be caught")
        }
        let controls = Self.mutate(sources, Self.relayPath) { $0 + "\nlet zz = !ok && a != b\n// x!\nlet zy = \"a!\"\n" }
        #expect(Self.trapFailures(controls).isEmpty, "\(Self.trapFailures(controls))")
    }

    // MARK: - Whole pins: main, the reply's one site, the resolver, the clock

    /// `main`, whole, flattened (comments removed).
    static let mainWhole: String = [
        "import Darwin import Dispatch import NapCatLink import NapCatSeam import os",
        #"if dup2(open("/dev/null", O_WRONLY), STDERR_FILENO) != STDERR_FILENO { exit(1) }"#,
        "LinkShell(given: LinkSystem(",
        "ownPath: LinkSystem.runningImagePath, home: SeamPaths.homeDirectory, workingDirectory: LinkSystem.currentDirectory,",
        "peerReader: SeamSocket.peer(of:), clock: LinkSystem.continuousNanoseconds, input: STDIN_FILENO, output: STDOUT_FILENO,",
        #"errorStream: STDERR_FILENO, frameTimeout: LinkShell.frameTimeout, queue: DispatchQueue(label: "link"),"#,
        logLine, "exit: { exit($0.status) }",
        ")).start()",
        "dispatchMain()",
    ].joined(separator: " ")

    /// The one site a reply's text is handed toward the session, whole:
    /// every check, in order, then its one line.
    static let commitWhole: String = [
        "mutating func handOn(slot: ReplyFrames.Slot, text: ReplyFrames.ReplyText, now: UInt64) -> LinkStep {",
        "let held: LinkHold = hold", "hold = .none",
        "guard case .ready(let readySlot, let digest, let readyAt) = held, readySlot == slot else {",
        "return end(.reply(Self.refusal(held, slot)))", "}",
        "guard now >= readyAt else { return end(.reply(.backwards)) }",
        "guard now - readyAt <= Self.commitWindow else { return end(.reply(.late)) }",
        "guard ReplyTextPolicy.replyRefusal(text.bytes) == nil else { return end(.reply(.text)) }",
        "guard Array(SHA256.hash(data: text.bytes)) == digest.bytes else { return end(.reply(.digest)) }",
        "hold = .spent(slot: slot)",
        "let (windowEnd, overflow) = readyAt.addingReportingOverflow(Self.commitWindow)",
        "return .forward(ReplyFrames.line(.replyText(slot: slot, text: text), form: .escaped), to: .pipe,",
        "by: overflow ? UInt64.max : windowEnd)", "}",
    ].joined(separator: " ")

    /// The host's frames toward the session, whole: a reply's text goes to
    /// `handOn` and nowhere else.
    static let hostFrameWhole: String = [
        "mutating func hostFrame(_ frame: ReplyFrame, now: UInt64) -> LinkStep {", "switch frame {",
        "case .replyText(let slot, let text):", "return handOn(slot: slot, text: text, now: now)",
        "case .prepare(let slot, let digest):", "hold = .prepared(slot: slot, digest: digest)",
        "case .bye:", "return .forwardThenEnd(ReplyFrames.line(.bye, form: .escaped), to: .pipe, .bye)",
        "default:", "break", "}",
        "return .forward(ReplyFrames.line(frame, form: .escaped), to: .pipe, by: nil)", "}",
    ].joined(separator: " ")

    /// The resolver, whole: the path of the running image as the kernel
    /// gives it, given back only when it is its own canonical form, and
    /// compared nowhere but in the shell.
    static let resolverWhole: String = [
        "public static func runningImagePath() -> String? {",
        "var image = [CChar](repeating: 0, count: imagePathBufferSize)",
        "guard proc_pidpath(getpid(), &image, UInt32(image.count)) > 0 else { return nil }",
        "var canonical = [CChar](repeating: 0, count: Int(PATH_MAX))",
        "guard realpath(image, &canonical) != nil, strcmp(image, canonical) == 0 else { return nil }",
        "return text(image)", "}",
    ].joined(separator: " ")

    /// The clock, whole: the one that keeps counting while the Mac sleeps.
    static let clockWhole = "public static func continuousNanoseconds() -> UInt64 { clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) }"

    /// The shell's first steps, whole: the place, compared over its bytes,
    /// before anything else.
    static let beginHead: String = [
        "func begin() {",
        "guard let path = given.ownPath(), path.utf8.elementsEqual(LinkPaths.helper.utf8) else { return end(.place, noted: false) }",
        "guard let home = given.home(), !home.isEmpty else { return end(.home) }",
    ].joined(separator: " ")

    /// Every pin: the file, then the flattened text it must hold once.
    static let wholePins: [(path: String, whole: String)] = [
        (relayPath, commitWhole), (relayPath, hostFrameWhole), (shellPath, resolverWhole), (shellPath, clockWhole), (shellPath, beginHead),
    ]

    static func pinFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        let flat: [String: String] = Dictionary(uniqueKeysWithValues: sources.map { ($0.path, MenuPanelStructureTests.flat(code($0.text))) })
        if flat[mainPath] != mainWhole { failures.append("main.swift is not its pin: \(flat[mainPath] ?? "missing")") }
        for (path, whole) in wholePins where ApprovalChannelStructureTests.count(whole, in: flat[path] ?? "") != 1 {
            failures.append("\(path) does not hold, once: \(whole)")
        }
        let all = sources.map { MenuPanelStructureTests.flat(code($0.text)) }.joined(separator: "\n")
        // One construction of a reply's text, five lines written in all, one
        // clock and one image-path read, held once to its canonical form.
        for (token, expected) in [(".replyText(slot:", 1), ("ReplyFrames.line(", 5), ("proc_pidpath(", 1), ("realpath(", 1), ("strcmp(", 1)] {
            if ApprovalChannelStructureTests.count(token, in: all) != expected {
                failures.append("'\(token)' must appear \(expected) time(s), found \(ApprovalChannelStructureTests.count(token, in: all))")
            }
        }
        for token in ["clock_gettime", "mach_absolute_time", "mach_continuous_time", "DispatchTime", "ContinuousClock", "SuspendingClock",
                      "Date(", "CLOCK_"] {
            let count = ApprovalChannelStructureTests.count(token, in: all)
            let allowed = clockWhole.contains(token) ? 1 : 0
            if count != allowed { failures.append("'\(token)' must appear \(allowed) time(s), found \(count)") }
        }
        return failures
    }

    @Test func mainTheReplysOneSiteTheResolverAndTheClockArePinned() throws {
        let sources = try Self.linkSources()
        #expect(Self.pinFailures(sources).isEmpty, "\(Self.pinFailures(sources))")
    }

    /// The shell's first two steps, as the source spells them.
    static let placeLine =
        "        guard let path = given.ownPath(), path.utf8.elementsEqual(LinkPaths.helper.utf8) else { return end(.place, noted: false) }\n"
    static let homeLine = "        guard let home = given.home(), !home.isEmpty else { return end(.home) }\n"

    @Test func thePinsCatchEachMutant() throws {
        let sources = try Self.linkSources()
        try #require(Self.pinFailures(sources).isEmpty)
        let mutants: [(String, String, String, String)] = [
            ("main: the error stream left open", Self.mainPath, #"if dup2(open("/dev/null", O_WRONLY), STDERR_FILENO) != STDERR_FILENO { exit(1) }"#, ""),
            ("main: the home from elsewhere", Self.mainPath, "home: SeamPaths.homeDirectory", "home: { \"/Users/someone/\" }"),
            ("main: another resolver", Self.mainPath, "ownPath: LinkSystem.runningImagePath", "ownPath: { LinkPaths.helper }"),
            ("main: the peer check skipped", Self.mainPath, "peerReader: SeamSocket.peer(of:)", "peerReader: { _ in nil }"),
            ("main: another log category", Self.mainPath, "category: \"link\"", "category: \"replies\""),
            ("main: a second log line", Self.mainPath, "    exit: { exit($0.status) }",
             "    exit: { Logger(subsystem: \"com.muratalkan.napcat\", category: \"link\").notice(\"end\"); exit($0.status) }"),
            ("the window loosened", Self.relayPath, "now - readyAt <= Self.commitWindow", "now - readyAt <= 2 * Self.commitWindow"),
            ("the digest on a prefix", Self.relayPath, "Array(SHA256.hash(data: text.bytes)) == digest.bytes",
             "Array(SHA256.hash(data: text.bytes)).prefix(16) == digest.bytes.prefix(16)"),
            ("the rules skipped", Self.relayPath, "guard ReplyTextPolicy.replyRefusal(text.bytes) == nil else { return end(.reply(.text)) }", ""),
            ("a second site", Self.relayPath, "        case .bye:\n",
             "        case .cancel(let slot):\n            _ = ReplyFrames.line(.replyText(slot: slot, text: .init([65])!), form: .escaped)\n        case .bye:\n"),
            ("a commit through the generic path", Self.relayPath, "        case .replyText(let slot, let text):\n            return handOn(slot: slot, text: text, now: now)\n", ""),
            ("argv as the resolver", Self.shellPath, "guard proc_pidpath(getpid(), &image, UInt32(image.count)) > 0 else { return nil }",
             "guard CommandLine.arguments.count > 0 else { return nil }"),
            ("the canonical form given back", Self.shellPath, "return text(image)", "return text(canonical)"),
            ("the canonical form not required", Self.shellPath, "guard realpath(image, &canonical) != nil, strcmp(image, canonical) == 0 else",
             "guard realpath(image, &canonical) != nil else"),
            ("the suspending clock", Self.shellPath, "CLOCK_MONOTONIC_RAW", "CLOCK_UPTIME_RAW"),
            ("a second clock", Self.relayPath, "hold = .spent(slot: slot)", "hold = .spent(slot: slot); _ = DispatchTime.now()"),
            ("the place after the home", Self.shellPath,
             Self.placeLine + Self.homeLine, Self.homeLine + Self.placeLine),
            ("the path rule loosened", Self.shellPath, "path.utf8.elementsEqual(LinkPaths.helper.utf8)", "path.hasSuffix(\"/napcat-link\")"),
            ("the path compared as text", Self.shellPath, "path.utf8.elementsEqual(LinkPaths.helper.utf8)", "path == LinkPaths.helper"),
        ]
        for (name, path, target, replacement) in mutants {
            let mutant = Self.mutate(sources, path) { $0.replacingOccurrences(of: target, with: replacement) }
            #expect(mutant.map(\.text) != sources.map(\.text), "canary setup '\(name)': target text must exist")
            #expect(!Self.pinFailures(mutant).isEmpty, "canary '\(name)' must be caught")
        }
        // Over-match: a comment and reflowed whitespace inside a pin.
        let control = Self.mutate(sources, Self.relayPath) {
            $0.replacingOccurrences(of: "        hold = .spent(slot: slot)\n", with: "        // spent\n        hold =\n            .spent(slot: slot)\n")
        }
        #expect(Self.pinFailures(control).isEmpty, "\(Self.pinFailures(control))")
    }

    // MARK: - The fixed places, defined once

    /// Each literal of a fixed place stands once in the Mac targets' code,
    /// in LinkPaths.swift.
    static let placeLiterals = ["\"/Applications/NapCat.app\"", "\"/Contents/MacOS/napcat-link\"", "\"/Contents/Resources/claude\"",
                                "\"/plugins/napcat\"", "\"/napcat-reply-armed\""]

    /// The never-sent floor's one line that holds the helper's name, by its
    /// file's path: the name stands there so a prompt that holds it is kept.
    static let floorPath = "Sources/NapCatWire/ApprovalFloor.swift"
    static let floorLine =
        "\"napcat paired iphone key\", \"forwarding-policy\", \"napcat-channel\", \"napcat-link\", \"napcat.app\", \"support/napcat\","

    /// `sources` with the floor's one line blanked, there alone.
    static func besidesTheFloorLine(_ sources: Sources) -> Sources {
        mutate(sources, floorPath) { text in
            ApprovalChannelStructureTests.count(floorLine, in: text) == 1 ? text.replacingOccurrences(of: floorLine, with: " ") : text
        }
    }

    static func placeFailures(_ read: Sources) -> [String] {
        let sources: Sources = besidesTheFloorLine(read)
        var failures: [String] = []
        if sources.map(\.text) == read.map(\.text) { failures.append("\(floorPath) must hold the helper's name on its one line: \(floorLine)") }
        for literal in placeLiterals {
            let holders = sources.filter { ApprovalChannelStructureTests.count(literal, in: code($0.text)) > 0 }
            let count = sources.map { ApprovalChannelStructureTests.count(literal, in: code($0.text)) }.reduce(0, +)
            if count != 1 || holders.map(\.path) != [pathsPath] { failures.append("\(literal) must stand once, in \(pathsPath): \(holders.map(\.path))") }
        }
        for (path, text) in sources where path != pathsPath && code(text).lowercased().contains("napcat-link") {
            failures.append("\(path) spells the helper's name; read LinkPaths")
        }
        return failures
    }

    @Test func theFixedPlacesAreDefinedOnce() throws {
        let sources = try Self.files(Self.folders + Self.otherTargets)
        #expect(sources.count > 60, "vacuity: \(sources.count)")
        #expect(Self.placeFailures(sources).isEmpty, "\(Self.placeFailures(sources))")
        for (name, path, plant) in [("a second app path", Self.shellPath, "let zz = \"/Applications/NapCat.app\""),
                                    ("a copy in the app", "Sources/NapCat/ReplySlots.swift", "let zz = \"/plugins/napcat\""),
                                    ("the helper spelled out", Self.relayPath, "let zz = \"NapCat-Link\""),
                                    ("the helper spelled again in the floor's file", Self.floorPath, "let zz = \"napcat-link\""),
                                    ("the floor's line said twice", Self.floorPath, Self.floorLine)] {
            let mutant = Self.mutate(sources, path) { $0 + "\n" + plant + "\n" }
            #expect(mutant.map(\.text) != sources.map(\.text), "canary setup '\(name)'")
            #expect(!Self.placeFailures(mutant).isEmpty, "canary '\(name)' must be caught")
        }
    }

    // MARK: - Unwired

    /// The link's module and types, by name; its helper and armed file, in
    /// any letter case. Comments included.
    static let linkNamePatterns = [#"\b(NapCatLink\w*|LinkPaths|LinkShell|LinkRelay|LinkSystem|LinkHop|LinkEnd|LinkStep|LinkHold|LinkCommitRefusal)\b"#,
                                   fileNamePattern]
    static let fileNamePattern = #"(?i)napcat-link|napcat-reply-armed"#

    /// AMENDED (the Replies switch, deliberate): the app makes and removes
    /// the armed file, so its name stands on one whole line of the switch's
    /// file, by path, once. Any other line there, and any line elsewhere, is
    /// named as before. `RepliesControllerTests` keeps the app's path and
    /// the link's own constant one place.
    static let armedPath = "Sources/NapCat/RepliesController.swift"
    static let armedLine = #"static let name = "napcat-reply-armed""#

    /// The floor's one line aside (`floorLine`), and the Replies switch's
    /// one (`armedLine`).
    static func unwiredFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        if !sources.contains(where: { $0.path == armedPath }) { failures.append("\(armedPath) is not read: its one line would be vacuous") }
        for (path, text) in besidesTheFloorLine(sources) {
            for pattern in linkNamePatterns {
                if path == armedPath, pattern == fileNamePattern {
                    failures += RecordPath.siteFailures(pattern, in: text, file: path, allowed: [armedLine: 1],
                                                        rule: "the Replies switch names the armed file on its one line, and nothing else of the link")
                } else if !hits(pattern, in: text).isEmpty {
                    failures.append("\(path) names \(hits(pattern, in: text))")
                }
            }
        }
        return failures
    }

    @Test func noSourceOfTheOtherTargetsNamesTheLink() throws {
        let sources = try Self.files(Self.otherTargets)
        #expect(sources.contains { $0.path == "Sources/NapCat/NapCatApp.swift" }, "vacuity: the app's sources are read")
        #expect(Self.unwiredFailures(sources).isEmpty, "\(Self.unwiredFailures(sources))")
        // Over-match control: the wire's socket name and the channel's link.
        let controls = Self.mutate(sources, "Sources/NapCat/ReplySlots.swift") { $0 + "\nlet zz = ReplyLinkPaths.socketName\nprotocol ZZChannelLink {}\n" }
        #expect(Self.unwiredFailures(controls).isEmpty, "over-match: \(Self.unwiredFailures(controls))")
        for (path, plant) in [("Sources/NapCat/NapCatApp.swift", "import NapCatLink"),
                              ("Sources/NapCat/ReplySlots.swift", "// starts Napcat-Link"),
                              ("Sources/NapCatSeam/SeamSocket.swift", "let zz = LinkPaths.helper"),
                              ("Sources/NapCatWire/ReplyFrames.swift", "let zz = \"napcat-reply-armed\""),
                              ("Sources/NapCatWire/ApprovalFloor.swift", "// starts napcat-link"),
                              ("Sources/NapCat/MenuStateModel.swift", Self.floorLine),
                              // The Replies switch's one line: said twice, in
                              // another file, and any other name beside it.
                              (Self.armedPath, Self.armedLine),
                              ("Sources/NapCat/NapCatApp.swift", Self.armedLine),
                              (Self.armedPath, "let zz = \"napcat-reply-armed\""),
                              (Self.armedPath, "// starts napcat-link"),
                              (Self.armedPath, "let zz = LinkPaths.armedFileRelativePath")] {
            let mutant = Self.mutate(sources, path) { $0 + "\n" + plant + "\n" }
            #expect(!Self.unwiredFailures(mutant).isEmpty, "'\(plant)' in \(path) must be caught")
        }
        // That line in another wording, gone, or its file not read.
        for (name, line) in [("another name", #"static let name = "napcat-reply-armed-2""#), ("more on the line", Self.armedLine + " + zz"), ("gone", "")] {
            let mutant = Self.mutate(sources, Self.armedPath) { $0.replacingOccurrences(of: Self.armedLine, with: line) }
            #expect(mutant.map(\.text) != sources.map(\.text), "canary setup '\(name)'")
            #expect(!Self.unwiredFailures(mutant).isEmpty, "the armed line, \(name), must be caught")
        }
        #expect(!Self.unwiredFailures(sources.filter { $0.path != Self.armedPath }).isEmpty, "\(Self.armedPath) gone must be caught")
    }

    // MARK: - The tool, alone, never under test

    static func manifestFailures(_ manifest: String) -> [String] {
        let flat = MenuPanelStructureTests.flat(LidGuardStructureTests.codeOnly(manifest))
        var failures: [String] = []
        let tool = #".executableTarget( name: "NapCatLinkTool", dependencies: ["NapCatLink"] ),"#
        let library = #".target( name: "NapCatLink", dependencies: ["NapCatSeam", "NapCatWire"] ),"#
        let product = #".executable(name: "napcat-link", targets: ["NapCatLinkTool"]),"#
        for (what, text) in [("the tool target", tool), ("the library target", library), ("the product", product)]
        where ApprovalChannelStructureTests.count(text, in: flat) != 1 {
            failures.append("Package.swift must hold \(what) once: \(text)")
        }
        guard let start = flat.range(of: ".testTarget(") else { return failures + ["no test target"] }
        let testTarget = String(flat[start.lowerBound...].prefix { $0 != "]" })
        if testTarget.contains("NapCatLinkTool") || ApprovalChannelStructureTests.count("NapCatLinkTool", in: flat) != 2 {
            failures.append("only the product names the tool target; no test target depends on it: \(testTarget)")
        }
        if !testTarget.contains("\"NapCatLink\"") { failures.append("the test target depends on the library: \(testTarget)") }
        return failures
    }

    @Test func noTestTargetDependsOnTheTool() throws {
        let manifest = try Self.read("Package.swift")
        #expect(Self.manifestFailures(manifest).isEmpty, "\(Self.manifestFailures(manifest))")
        let tools = try Self.files([Self.toolFolder], suffix: "")
        #expect(tools.map(\.path) == [Self.mainPath], "the tool's folder holds main.swift alone: \(tools.map(\.path))")
        let mutants: [(String, String)] = [
            ("the tool under test", manifest.replacingOccurrences(of: #"dependencies: ["NapCat", "NapCatChannel", "NapCatLink","#,
                                                                   with: #"dependencies: ["NapCat", "NapCatChannel", "NapCatLink", "NapCatLinkTool","#)),
            ("the tool with more", manifest.replacingOccurrences(of: #"name: "NapCatLinkTool","# + "\n            dependencies: [\"NapCatLink\"]",
                                                                  with: #"name: "NapCatLinkTool","# + "\n            dependencies: [\"NapCatLink\", \"NapCat\"]")),
            ("a second product", manifest.replacingOccurrences(of: "    products: [\n",
                                                                with: "    products: [\n        .library(name: \"ZZ\", targets: [\"NapCatLinkTool\"]),\n")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant != manifest, "canary setup '\(name)'")
            #expect(!Self.manifestFailures(mutant).isEmpty, "canary '\(name)' must be caught")
        }
    }

    /// The tests that name the helper and hold a process word as text alone,
    /// each with its exact words, in order: two token lists and a
    /// canary's line in the channel's locks, a make variable or a script's first
    /// line in the gate's prompts, and the pinned lines and canaries of the
    /// locks on the reply plugin's scripts.
    static let processWordsAsText: [String: [String]] = [
        "Tests/NapCatTests/ApprovalChannelStructureTests.swift": ["Process(", "posix_spawn", "Process(", "posix_spawn", "NSTask", "Process("],
        "Tests/NapCatTests/ApprovalClassificationTests.swift": ["/bin/sh", "/bin/sh"],
        "Tests/NapCatTests/ApprovalFloorTests.swift": ["/bin/sh", "/bin/sh"],
        "Tests/NapCatTests/ReplyPluginInstallStructureTests.swift": [
            "NSTask", "/bin/bash", "/bin/bash", "/bin/sh", "Process(", "/bin/bash", "Process(", "/bin/bash"],
    ]
    /// The test that runs the plugin's install scripts, each time in a
    /// sandbox of its own: its exact process words, in order, its one process
    /// site, the programs it starts, and the file it calls the helper, which
    /// is the test's own text and which no run may start. A new entry in
    /// either list is a deliberate change.
    static let processWordsThatRun: [String: [String]] = [
        "Tests/NapCatTests/ReplyPluginInstallScriptTests.swift": [
            "/bin/bash", "/bin/bash", "/bin/bash", "/bin/bash", "/bin/sh", "/bin/bash", "/bin/bash", "Process(", "/bin/bash", "/bin/bash"],
    ]

    /// Nothing in the tests, the scripts or the Makefile starts the helper.
    static func runFailures(tests: Sources, scripts: Sources, makefile: String, asText: [String: [String]] = processWordsAsText,
                            thatRun: [String: [String]] = processWordsThatRun) -> [String] {
        var failures: [String] = []
        let names = ["napcat-link", "linkpaths.helper", "link_binary", "napcatlinktool"]
        let starts = #"\bProcess\s*\(|\bposix_spawn|\bNSTask\b|/bin/(ba)?sh\b|(?<![\w.])system\s*\(|\bexecv|\bfork\s*\("#
        for (path, text) in tests where path != thisFile {
            let lowered = text.lowercased()
            let found: [String] = hits(starts, in: text)
            if let words = thatRun[path] {
                if found != words { failures.append("\(path) starts a process by other words: \(found)") }
                failures += ReplyPluginInstallStructureTests.runnerFailures(text).map { "\(path): \($0)" }
            } else if names.contains(where: lowered.contains) && found != asText[path] ?? [] {
                failures.append("\(path) names the helper and starts a process: \(found)")
            }
        }
        for (path, text) in scripts {
            for line in ChannelInstallStructureTests.codeLines(text)
            where line.range(of: #"^(exec\s+|then\s+|do\s+)?("?\$\{?LINK_HELPER\}?"?|\S*/napcat-link)(\s|$)"#, options: .regularExpression) != nil {
                failures.append("\(path) runs the helper: \(line)")
            }
        }
        let uses = ChannelInstallStructureTests.lines(makefile).filter { $0.contains("$(LINK_BINARY)") || $0.contains("$(LINK)") }
        let expected = ["LINK_BINARY     := .build/release/$(LINK)", "\tinstall -m 0755 $(LINK_BINARY) $(APP)/Contents/MacOS/$(LINK)",
                        "\t$(CODESIGN) --identifier $(LINK_IDENTIFIER) $(APP)/Contents/MacOS/$(LINK)"]
        if uses != expected { failures.append("the Makefile names the helper only to build, install and sign it: \(uses)") }
        return failures
    }

    @Test func nothingStartsTheHelper() throws {
        let tests = try Self.files(["Tests/NapCatTests"])
        let scripts = try Self.files(["scripts"], suffix: ".sh")
        let makefile = try Self.read("Makefile")
        #expect(tests.count > 100 && scripts.count > 5, "vacuity")
        #expect(Self.runFailures(tests: tests, scripts: scripts, makefile: makefile).isEmpty,
                "\(Self.runFailures(tests: tests, scripts: scripts, makefile: makefile))")
        let check = ChannelInstallStructureTests.checkPath
        let mutants: [(String, Sources, Sources, String)] = [
            ("a test that runs it", Self.mutate(tests, "Tests/NapCatTests/LinkShellTests.swift") { $0 + "\nlet zz = Process()\n" }, scripts, makefile),
            ("a gate test that starts one", Self.mutate(tests, "Tests/NapCatTests/ApprovalFloorTests.swift") { $0 + "\nlet zz = Process()\n" },
             scripts, makefile),
            ("a gate test that starts a shell", Self.mutate(tests, "Tests/NapCatTests/ApprovalClassificationTests.swift") {
                $0 + "\nlet zz = \"/bin/sh\"\n" }, scripts, makefile),
            ("a script that runs it", tests, Self.mutate(scripts, check) { $0 + "\n\"$LINK_HELPER\" --version\n" }, makefile),
            ("a script that runs it by path", tests, Self.mutate(scripts, check) { $0 + "\n/Applications/NapCat.app/Contents/MacOS/napcat-link\n" }, makefile),
            ("a Makefile line that runs it", tests, scripts, makefile.replacingOccurrences(of: "\nrun: all\n", with: "\nrun: all\n\t$(LINK_BINARY) </dev/null\n")),
        ]
        for (name, mutantTests, mutantScripts, mutantMakefile) in mutants {
            #expect(!Self.runFailures(tests: mutantTests, scripts: mutantScripts, makefile: mutantMakefile).isEmpty, "canary '\(name)' must be caught")
        }
        // The two lists: each file is held to its own entry, word for word,
        // and the test that runs the scripts to its runner's lock too.
        let structure = ReplyPluginInstallStructureTests.structurePath, runner = ReplyPluginInstallStructureTests.scriptTestPath
        let words: [String] = Self.processWordsThatRun[runner] ?? []
        let lists: [(String, [String: [String]], [String: [String]])] = [
            ("the script test off its list", Self.processWordsAsText, [:]),
            ("one word more", Self.processWordsAsText, [runner: words + ["Process("]]),
            ("one word fewer", Self.processWordsAsText, [runner: Array(words.dropLast())]),
            ("the structure suite off the first list", Self.processWordsAsText.filter { $0.key != structure }, Self.processWordsThatRun),
        ]
        #expect(words.count > 1 && Self.processWordsAsText[structure] != nil, "vacuity: both entries are there")
        for (name, asText, thatRun) in lists {
            let failures = Self.runFailures(tests: tests, scripts: scripts, makefile: makefile, asText: asText, thatRun: thatRun)
            #expect(!failures.isEmpty, "canary '\(name)' must be caught")
        }
        let copied = Self.mutate(tests, runner) { $0 + "\nlet zz = \"dist/NapCat.app\"\n" }
        #expect(!Self.runFailures(tests: copied, scripts: scripts, makefile: makefile).isEmpty, "canary 'the packaged app in the script test' must be caught")
    }
}
