// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing

/// The two targets that reach Claude Code's side of the channel, the seam
/// (Sources/NapCatSeam) and the channel server (Sources/NapCatChannel), are
/// fenced as the wire target is (#224), and the code between the socket,
/// standard input and the pinned readers is pinned whole (#225).
///
/// The fence, read by path in each target's folder (each folder is flat:
/// `ApprovalChannelStructureTests.everyFolderALockListsIsFlat`):
/// 1. each folder holds exactly today's entries, so a new file fails;
/// 2. each file imports exactly today's modules, one plain `import` a line,
///    and no other line of it names the `import` keyword;
/// 3. by folder, not by file name, in every scan copy: no process is spawned
///    and no library is loaded by name. `Process`, `NSTask`, the
///    `posix_spawn` family, `fork`, `vfork`, `forkpty`, the `exec` family,
///    `system`, `popen`, `dlopen` and `dlsym` are read as words, applied or
///    not, so an unapplied reference to one fails like a call;
/// 4. by folder, in every scan copy: the standard streams, by their names and
///    by the calls that read or write one without naming it, are named
///    nowhere in the seam's folder, and in the channel's only on today's
///    lines inside the server's bodies its own locks pin whole (its entry
///    point, #221; its stdin reader's type, #212; its stream type, #199).
///
/// The pins, each whole from the brace before it (so no attribute or
/// modifier joins it) to its own closing brace, in every scan copy, as
/// `DecisionSinkStructureTests.wholeFailures` reads a pin: the seam
/// connection's `start`, which stores the line handlers and wires the read
/// source; the seam listener, which accepts a peer, checks it and hands the
/// connection on; the wire's line reader, which splits every line the seam
/// connection and the server's stdin reader read; and the relay, whole. A
/// statement added to any of them fails its pin.
///
/// Each check is a pure function over the sources; each test runs it on
/// today's tree, on copies with a canary added (each must fail) and on
/// over-match controls (each must pass).
struct SeamChannelStructureTests {
    typealias Sources = ApprovalChannelStructureTests.Sources
    typealias RecordPath = ApprovalRecordPathStructureTests
    typealias WholePin = DecisionSinkStructureTests.WholePin

    static let seamFolder: String = "Sources/NapCatSeam"
    static let channelFolder: String = "Sources/NapCatChannel"
    static let seamPath: String = ApprovalChannelStructureTests.seamPath
    static let relayPath: String = ApprovalChannelStructureTests.relayPath
    static let serverPath: String = ApprovalChannelStructureTests.serverPath
    static let wirePath: String = ApprovalChannelStructureTests.wirePath

    static func text(_ name: String, in sources: Sources) -> String { ApprovalChannelStructureTests.text(name, in: sources) }

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        ApprovalChannelStructureTests.mutate(sources, name, transform)
    }

    /// `sources` with `name` holding `text` after its last line.
    static func appending(_ sources: Sources, _ name: String, _ text: String) -> Sources {
        mutate(sources, name) { $0 + "\n" + text + "\n" }
    }

    /// `sources` with `old` replaced by `new` in `name`.
    static func replacing(_ sources: Sources, _ name: String, _ old: String, _ new: String) -> Sources {
        mutate(sources, name) { $0.replacingOccurrences(of: old, with: new) }
    }

    /// The files a check names that `sources` lacks: the check would read
    /// nothing there.
    static func absent(_ files: [String], in sources: Sources) -> [String] {
        files.filter { file in !sources.contains { $0.name == file } }.map { "\($0) is not where the fence looks — it would be vacuous" }
    }

    static func differs(_ changed: Sources, from sources: Sources) -> Bool {
        changed.count != sources.count || changed.map(\.name) != sources.map(\.name) || changed.map(\.text) != sources.map(\.text)
    }

    // MARK: - 1. Each fenced folder holds exactly today's files

    /// Each fenced folder's entries, exactly, hidden ones included.
    static let fencedEntries: [String: [String]] = [
        seamFolder: ["SeamSocket.swift"],
        channelFolder: ["ChannelRelay.swift", "ChannelServer.swift"],
    ]

    static func isFenced(_ name: String) -> Bool {
        fencedEntries.keys.contains { name.hasPrefix($0 + "/") }
    }

    /// The fenced folders' files among `sources` (named by path).
    static func fenced(_ sources: Sources) -> Sources { sources.filter { isFenced($0.name) } }

    /// What each fenced folder holds on disk, every entry by name.
    static func listings() throws -> [String: [String]] {
        let root: URL = LidGuardStructureTests.repoRoot()
        var listings: [String: [String]] = [:]
        for folder in fencedEntries.keys {
            listings[folder] = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(folder).path)
        }
        return listings
    }

    /// Each fenced folder holds exactly its pinned entries.
    static func listingFailures(_ listings: [String: [String]]) -> [String] {
        var failures: [String] = []
        for (folder, pinned) in fencedEntries.sorted(by: { $0.key < $1.key }) {
            guard let entries = listings[folder] else {
                failures.append("\(folder) was not listed — the fence would be vacuous")
                continue
            }
            if entries.sorted() != pinned.sorted() {
                failures.append("\(folder) holds \(entries.sorted()), not exactly \(pinned.sorted()) — a new file joins this fence and its locks first")
            }
        }
        return failures
    }

    @Test func eachFencedFolderHoldsExactlyTodaysFiles() throws {
        let listings: [String: [String]] = try Self.listings()
        #expect(Self.listingFailures(listings).isEmpty, "\(Self.listingFailures(listings))")
        let added: (String, String) -> [String: [String]] = { folder, entry in
            var changed: [String: [String]] = listings
            changed[folder, default: []].append(entry)
            return changed
        }
        var renamed: [String: [String]] = listings
        renamed[Self.channelFolder] = (listings[Self.channelFolder] ?? []).map { $0 == "ChannelRelay.swift" ? "ChannelRelays.swift" : $0 }
        var removed: [String: [String]] = listings
        removed[Self.channelFolder] = (listings[Self.channelFolder] ?? []).filter { $0 != "ChannelServer.swift" }
        let canaries: [(String, [String: [String]])] = [
            ("an empty Swift file in the seam's folder", added(Self.seamFolder, "ZZSeam.swift")),
            ("an empty Swift file in the channel's folder", added(Self.channelFolder, "ZZChannel.swift")),
            ("a hidden Swift file in the seam's folder", added(Self.seamFolder, ".ZZ.swift")),
            ("a C file in the channel's folder", added(Self.channelFolder, "zz.c")),
            ("a subfolder in the seam's folder", added(Self.seamFolder, "ZZ")),
            ("a file renamed", renamed),
            ("a file gone", removed),
            ("a folder not listed", listings.filter { $0.key != Self.channelFolder }),
        ]
        for (name, canary) in canaries {
            #expect(canary != listings, "canary '\(name)' did not apply")
            #expect(!Self.listingFailures(canary).isEmpty, "canary '\(name)' must fail the fence")
        }
        // Over-match control: the same entries, listed in another order.
        let reordered: [String: [String]] = listings.mapValues { Array($0.reversed()) }
        #expect(reordered != listings, "control: the channel's two entries listed in another order")
        #expect(Self.listingFailures(reordered).isEmpty, "over-match: \(Self.listingFailures(reordered))")
    }

    // MARK: - 2. Each fenced file imports exactly today's modules

    /// Each fenced file's imports, exactly, in order.
    static let pinnedImports: [String: [String]] = [
        seamPath: ["import Darwin", "import Dispatch", "import NapCatWire"],
        relayPath: ["import NapCatWire"],
        serverPath: ["import Darwin", "import Dispatch", "import NapCatSeam", "import NapCatWire", "import os"],
    ]

    /// The import keyword, as a whole word.
    static let importWord: String = #"\bimport\b"#

    /// Every line of `code` that names the import keyword, its whitespace
    /// flattened.
    static func importLines(_ code: String) -> [String] {
        code.split(whereSeparator: \.isNewline).map { MenuPanelStructureTests.flat($0) }.filter { RecordPath.hits(Self.importWord, in: $0) }
    }

    /// `sources`: `ApprovalChannelStructureTests.pathSources()` (comments
    /// stripped, the fenced files by path). Every fenced file is a pinned
    /// one, and in every scan copy of it the lines naming the import keyword
    /// are exactly its pinned imports.
    static func importFailures(_ sources: Sources) -> [String] {
        var failures: [String] = absent(pinnedImports.keys.sorted(), in: sources)
        for (name, text) in fenced(sources) {
            guard let pinned = pinnedImports[name] else {
                failures.append("\(name) is not a fenced file — a new file joins this fence and its locks first")
                continue
            }
            for copy in LidGuardStructureTests.constructorScanCopies(text) where importLines(copy) != pinned {
                failures.append("\(name) imports \(importLines(copy)), not exactly \(pinned) — a new import joins this fence first")
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func eachFencedFileImportsExactlyTodaysModules() throws {
        let sources: Sources = try ApprovalChannelStructureTests.pathSources()
        #expect(Self.importFailures(sources).isEmpty, "\(Self.importFailures(sources))")
        #expect(Self.fenced(sources).map(\.name).sorted() == Self.pinnedImports.keys.sorted(), "vacuity: the fence reads its three files, by path")
        for (path, imports) in Self.pinnedImports {
            #expect(Self.importLines(Self.text(path, in: sources)) == imports, "vacuity: \(path) imports \(imports) today")
        }
        let atTop: (String, String) -> Sources = { path, line in Self.mutate(sources, path) { line + "\n" + $0 } }
        let newSeamFile: String = Self.seamFolder + "/ZZSeam.swift"
        let newChannelFile: String = Self.channelFolder + "/ZZChannel.swift"
        let canaries: [(name: String, sources: Sources, file: String)] = [
            ("a module added to the seam", atTop(Self.seamPath, "import Foundation"), Self.seamPath),
            ("a module added to the relay", atTop(Self.relayPath, "import Darwin"), Self.relayPath),
            ("a module added to the server", atTop(Self.serverPath, "import Foundation"), Self.serverPath),
            ("a pinned import re-exported", Self.replacing(sources, Self.seamPath, "import NapCatWire\n", "@_exported import NapCatWire\n"),
             Self.seamPath),
            ("a pinned import given an attribute", Self.replacing(sources, Self.serverPath, "import Dispatch\n", "@preconcurrency import Dispatch\n"),
             Self.serverPath),
            ("a pinned import given an access level", Self.replacing(sources, Self.relayPath, "import NapCatWire\n", "public import NapCatWire\n"),
             Self.relayPath),
            ("one declaration imported", atTop(Self.serverPath, "import struct Foundation.URL"), Self.serverPath),
            ("a submodule imported", atTop(Self.seamPath, "import Darwin.C"), Self.seamPath),
            ("an import across two lines", atTop(Self.relayPath, "import\n    Foundation"), Self.relayPath),
            ("an import behind a condition", atTop(Self.seamPath, "#if canImport(Foundation)\nimport Foundation\n#endif"), Self.seamPath),
            ("a module name backticked", atTop(Self.relayPath, "import `Foundation`"), Self.relayPath),
            ("a module name behind a block comment", atTop(Self.serverPath, "import /* x */ Foundation"), Self.serverPath),
            ("two imports on one line", Self.replacing(sources, Self.seamPath, "import Darwin\n", "import Darwin; import Foundation\n"), Self.seamPath),
            ("a pinned import dropped", Self.replacing(sources, Self.serverPath, "import os\n", ""), Self.serverPath),
            ("a pinned import twice", Self.replacing(sources, Self.relayPath, "import NapCatWire\n", "import NapCatWire\nimport NapCatWire\n"),
             Self.relayPath),
            ("an import in a new seam file", ApprovalChannelStructureTests.inserting(sources, newSeamFile, "import Foundation\n"), newSeamFile),
            ("a new channel file with no import", ApprovalChannelStructureTests.inserting(sources, newChannelFile, "enum ZZ {}\n"), newChannelFile),
            ("a fenced file gone", sources.filter { $0.name != Self.relayPath }, Self.relayPath),
        ]
        for (name, canary, file) in canaries {
            #expect(Self.differs(canary, from: sources), "canary '\(name)' did not apply")
            let failures: [String] = Self.importFailures(canary)
            #expect(failures.contains { $0.contains(file) }, "canary '\(name)' must fail the fence, naming \(file): \(failures)")
        }
        // Over-match controls: whitespace inside a pinned import, a trailing
        // comment on one (stripped, as the sources are), and names that only
        // contain the keyword.
        let controls: [(String, Sources)] = [
            ("whitespace only", Self.replacing(sources, Self.seamPath, "import Dispatch\n", "import\tDispatch  \n")),
            ("a trailing comment", Self.replacing(sources, Self.serverPath, "import os\n", LidGuardStructureTests.codeOnly("import os // the log\n"))),
            ("names that only contain the keyword", Self.mutate(sources, Self.relayPath) {
                $0 + "\nlet important = 1, reimport = 2, importer = 3, imports = 4\n#if canImport(Darwin)\n#endif\n"
                    + LidGuardStructureTests.codeOnly("/// never import Foundation\n")
            }),
        ]
        for (name, control) in controls {
            #expect(Self.differs(control, from: sources), "control '\(name)' did not apply")
            #expect(Self.importFailures(control).isEmpty, "over-match '\(name)': \(Self.importFailures(control))")
        }
    }

    // MARK: - 3. No process spawned, no library loaded, by folder

    /// Spawning a process or loading a library by name. Read as words,
    /// applied or not (with the whole `posix_spawn` family).
    static let spawnWords: [String] = ["Process", "NSTask", "fork", "vfork", "forkpty", "execl", "execle", "execlp", "execv", "execve",
                                       "execvp", "execvP", "fexecve", "system", "popen", "dlopen", "dlsym"]
    static let spawnPattern: String = #"\b(?:posix_spawn\w*|"# + spawnWords.joined(separator: "|") + #")\b"#

    /// `pattern`'s sites in the fenced folders' files, in every scan copy,
    /// are exactly `allowed` (file → line → matches on it). Every fenced
    /// file is read, a new one included; the pinned files must be there.
    static func folderSiteFailures(_ pattern: String, in sources: Sources, allowed: [String: [String: Int]], rule: String) -> [String] {
        var failures: [String] = absent(pinnedImports.keys.sorted(), in: sources)
        for (name, text) in fenced(sources) {
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                failures += RecordPath.siteFailures(pattern, in: copy, file: name, allowed: allowed[name] ?? [:], rule: rule)
            }
        }
        return RecordPath.unique(failures)
    }

    /// `sources`: `ApprovalRecordPathStructureTests.uncutPathSources()`.
    static func spawnFailures(_ sources: Sources) -> [String] {
        folderSiteFailures(spawnPattern, in: sources, allowed: [:],
                           rule: "the seam and the channel server spawn no process and load no library by name")
    }

    @Test func noFencedFileSpawnsAProcessOrLoadsALibrary() throws {
        let sources: Sources = try RecordPath.uncutPathSources()
        #expect(Self.spawnFailures(sources).isEmpty, "\(Self.spawnFailures(sources))")
        #expect(Self.fenced(sources).map(\.name).sorted() == Self.pinnedImports.keys.sorted(), "vacuity: the fence reads its three files, by path")
        let call: (String, String) -> Sources = { path, body in Self.appending(sources, path, "enum ZZ {\n    static func zz() {\n        " + body + "\n    }\n}") }
        let newSeamFile: String = Self.seamFolder + "/ZZSpawn.swift"
        let newChannelFile: String = Self.channelFolder + "/ZZSpawn.swift"
        let canaries: [(name: String, sources: Sources, file: String)] = [
            ("a process run in the seam", call(Self.seamPath, "_ = Process()"), Self.seamPath),
            ("a process run in the relay, module-qualified", call(Self.relayPath, "_ = Foundation.Process()"), Self.relayPath),
            ("a process run in the server, by its old name", call(Self.serverPath, "_ = NSTask()"), Self.serverPath),
            ("posix_spawn called in the seam", call(Self.seamPath, "var pid: pid_t = 0\n        _ = posix_spawn(&pid, \"zz\", nil, nil, nil, nil)"),
             Self.seamPath),
            ("posix_spawn taken unapplied in the seam", call(Self.seamPath, "let spawn = posix_spawn\n        _ = spawn"), Self.seamPath),
            ("its path-searching kin taken unapplied in the server", call(Self.serverPath, "let spawn = posix_spawnp\n        _ = spawn"),
             Self.serverPath),
            ("its file actions in the relay", call(Self.relayPath, "_ = posix_spawn_file_actions_init"), Self.relayPath),
            ("an exec taken unapplied in the server", call(Self.serverPath, "let exec = execv\n        _ = exec"), Self.serverPath),
            ("an exec module-qualified in the seam", call(Self.seamPath, "let exec = Darwin.execve\n        _ = exec"), Self.seamPath),
            ("fork backticked in the server", call(Self.serverPath, "let split = `fork`\n        _ = split"), Self.serverPath),
            ("system behind a block comment in the relay", call(Self.relayPath, "let run = Darwin./* x */system\n        _ = run"), Self.relayPath),
            ("popen in the seam", call(Self.seamPath, "_ = popen(\"zz\", \"r\")"), Self.seamPath),
            ("vfork in the relay", call(Self.relayPath, "_ = vfork()"), Self.relayPath),
            ("a library loaded in the server", call(Self.serverPath, "_ = dlopen(nil, 0)"), Self.serverPath),
            ("a symbol looked up unapplied in the seam", call(Self.seamPath, "let look = dlsym\n        _ = look"), Self.seamPath),
            ("a spawn in a new seam file", ApprovalChannelStructureTests.inserting(sources, newSeamFile,
                "import Darwin\n\nenum ZZSpawn {\n    static func zz() {\n        let spawn = posix_spawn\n        _ = spawn\n    }\n}\n"), newSeamFile),
            ("a spawn in a new channel file", ApprovalChannelStructureTests.inserting(sources, newChannelFile,
                "import Darwin\n\nenum ZZSpawn {\n    static func zz() {\n        let exec = execvp\n        _ = exec\n    }\n}\n"), newChannelFile),
        ]
        for (name, canary, file) in canaries {
            #expect(Self.differs(canary, from: sources), "canary '\(name)' did not apply")
            #expect(ApprovalChannelStructureTests.names(Self.spawnFailures(canary), file),
                    "canary '\(name)' must fail the fence, naming \(file): \(Self.spawnFailures(canary))")
        }
        // Over-match controls: names that only contain a banned word (the
        // server's own `Logger(subsystem:` among them already), and a
        // whole-line comment naming them.
        let controls: Sources = Self.mutate(Self.mutate(sources, Self.seamPath) {
            $0 + "\nlet processed = 0, subsystem = 1, systems = 2, forked = 3, execute = 4, popenCount = 5, dlopened = 6, NSTasks = 7, posix = 8"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never Process(), never posix_spawn, never fork()")
        }, Self.relayPath) { $0 + "\nenum ZZ { static let ProcessInfoCount = 0, isSystem = true, execution = 1, dlsymbols = 2 }" }
        #expect(Self.differs(controls, from: sources), "the controls applied")
        #expect(Self.spawnFailures(controls).isEmpty, "over-match: \(Self.spawnFailures(controls))")
    }

    // MARK: - 4. The standard streams, on the server's pinned lines alone

    /// The standard streams by name: the C streams and their descriptors,
    /// the standard file handles, and the server's own stream types.
    static let streamNames: [String] = ["stdin", "stdout", "stderr", "__stdinp", "__stdoutp", "__stderrp", "STDIN_FILENO", "STDOUT_FILENO",
                                        "STDERR_FILENO", "standardInput", "standardOutput", "standardError", "StandardInput", "StandardStreams"]
    /// The calls that read or write a standard stream without naming it.
    static let streamCalls: [String] = ["readLine", "getchar", "getchar_unlocked", "gets", "scanf", "vscanf", "getwchar", "wscanf", "vwscanf",
                                        "print", "debugPrint", "dump", "putchar", "putchar_unlocked", "puts", "printf", "vprintf", "putwchar",
                                        "wprintf", "vwprintf", "perror", "psignal", "err", "errx", "verr", "verrx", "warn", "warnx", "vwarn",
                                        "vwarnx"]
    static let streamPattern: String = #"\b(?:"# + (streamNames + streamCalls).joined(separator: "|") + #")\b"#

    /// The one fenced file that names a standard stream, on these lines
    /// alone, each once: the relay handed the stream writer and the stdin
    /// reader built (the entry point), the stdin reader's head, its read
    /// source and its one read, and the stream type's head and its one write.
    static let streamSites: [String: [String: Int]] = [
        serverPath: [
            ApprovalChannelStructureTests.streamHandoff: 1,
            "let input = StandardInput(queue: queue) { relay.receive(stdinLine: $0) }": 1,
            "final class StandardInput: @unchecked Sendable {": 1,
            "source = DispatchSource.makeReadSource(fileDescriptor: STDIN_FILENO, queue: queue)": 1,
            "let count = read(STDIN_FILENO, &buffer, buffer.count)": 1,
            "enum StandardStreams {": 1,
            "let written = bytes[offset...].withUnsafeBytes { write(STDOUT_FILENO, $0.baseAddress, $0.count) }": 1,
        ],
    ]

    /// The bodies those lines stand in, each pinned whole by its own lock:
    /// the server's entry point (#221), its stdin reader's type (#212) and
    /// its stream type (#199).
    static let streamBodyPins: [WholePin] = [ApprovalChannelStructureTests.serverMainPin, DecisionSinkStructureTests.stdinPin]
        + DecisionSinkStructureTests.channelPins.filter { $0.whole == DecisionSinkStructureTests.streamsWhole }

    /// `sources`: `ApprovalRecordPathStructureTests.uncutPathSources()`.
    static func streamFailures(_ sources: Sources) -> [String] {
        folderSiteFailures(streamPattern, in: sources, allowed: streamSites,
                           rule: "the standard streams are named on the server's pinned lines alone, and nowhere in the seam")
    }

    @Test func theStandardStreamsAreNamedOnlyOnTheServersPinnedLines() throws {
        let sources: Sources = try RecordPath.uncutPathSources()
        #expect(Self.streamFailures(sources).isEmpty, "\(Self.streamFailures(sources))")
        let server: String = Self.text(Self.serverPath, in: sources)
        #expect(RecordPath.siteTally(Self.streamPattern, in: server) == Self.streamSites[Self.serverPath],
                "vacuity: the server names the streams on today's seven lines")
        // Each allowed line stands in exactly one body its own lock pins
        // whole, and those pins hold on the tree.
        let bodyPins: [WholePin] = Self.streamBodyPins
        #expect(bodyPins.count == 3, "vacuity: the entry point, the stdin reader's type and the stream type")
        let named: Sources = try DecisionSinkStructureTests.uncutSources()
        #expect(DecisionSinkStructureTests.wholeFailures(named, bodyPins).isEmpty, "\(DecisionSinkStructureTests.wholeFailures(named, bodyPins))")
        for line in (Self.streamSites[Self.serverPath] ?? [:]).keys.sorted() {
            let flat: String = MenuPanelStructureTests.flat(line)
            let bodies: Int = bodyPins.filter { $0.whole.contains(flat) }.count
            #expect(bodies == 1, "'\(line)' stands in one pinned body (\(bodies))")
        }
        let call: (String, String) -> Sources = { path, body in Self.appending(sources, path, "enum ZZ {\n    static func zz() {\n        " + body + "\n    }\n}") }
        let readIn: String = "        let count = read(STDIN_FILENO, &buffer, buffer.count)\n"
        let dispatched: String = "        dispatchMain()\n"
        for anchor in [readIn, dispatched] {
            #expect(ApprovalChannelStructureTests.count(anchor, in: server) == 1, "vacuity: '\(anchor.prefix(50))' is in the server once")
        }
        let newSeamFile: String = Self.seamFolder + "/ZZStreams.swift"
        let newChannelFile: String = Self.channelFolder + "/ZZStreams.swift"
        let canaries: [(name: String, sources: Sources, file: String)] = [
            ("standard output flushed in the seam", call(Self.seamPath, "_ = fflush(stdout)"), Self.seamPath),
            ("standard error's descriptor in the seam", call(Self.seamPath, "_ = write(STDERR_FILENO, nil, 0)"), Self.seamPath),
            ("standard input's descriptor in the seam", call(Self.seamPath, "_ = read(STDIN_FILENO, nil, 0)"), Self.seamPath),
            ("a line read from standard input in the seam", call(Self.seamPath, "_ = readLine()"), Self.seamPath),
            ("a printer in the seam", call(Self.seamPath, "print(\"zz\")"), Self.seamPath),
            ("an error printer in the seam", call(Self.seamPath, "perror(\"zz\")"), Self.seamPath),
            ("the C stream's own name in the seam", call(Self.seamPath, "_ = fflush(__stdoutp)"), Self.seamPath),
            ("a stream taken as a value in the seam", call(Self.seamPath, "let out = stdout\n        _ = out"), Self.seamPath),
            ("a stream backticked in the seam", call(Self.seamPath, "_ = fflush(`stdin`)"), Self.seamPath),
            ("a stream behind a block comment in the seam", call(Self.seamPath, "_ = fflush(Darwin./* x */stderr)"), Self.seamPath),
            ("standard output's descriptor in the relay", call(Self.relayPath, "_ = STDOUT_FILENO"), Self.relayPath),
            ("a second stdin reader taken in the relay", call(Self.relayPath, "_ = StandardInput.self"), Self.relayPath),
            ("a second read of standard input in the server's main", Self.replacing(sources, Self.serverPath, dispatched,
                "        _ = read(STDIN_FILENO, nil, 0)\n" + dispatched), Self.serverPath),
            ("the pinned read repeated outside its body", Self.appending(sources, Self.serverPath,
                "enum ZZ {\n    static func zz(_ buffer: inout [UInt8]) -> Int {\n" + readIn + "        return count\n    }\n}"), Self.serverPath),
            ("standard error in the server", call(Self.serverPath, "fputs(\"zz\", stderr)"), Self.serverPath),
            ("a warning printed by the server", call(Self.serverPath, "warnx(\"zz\")"), Self.serverPath),
            ("a stream in a new seam file", ApprovalChannelStructureTests.inserting(sources, newSeamFile,
                "import Darwin\n\nenum ZZStreams {\n    static func zz() {\n        _ = fflush(stdout)\n    }\n}\n"), newSeamFile),
            ("a stream in a new channel file", ApprovalChannelStructureTests.inserting(sources, newChannelFile,
                "import Darwin\n\nenum ZZStreams {\n    static func zz() {\n        _ = read(STDIN_FILENO, nil, 0)\n    }\n}\n"), newChannelFile),
        ]
        for (name, canary, file) in canaries {
            #expect(Self.differs(canary, from: sources), "canary '\(name)' did not apply")
            #expect(ApprovalChannelStructureTests.names(Self.streamFailures(canary), file),
                    "canary '\(name)' must fail the fence, naming \(file): \(Self.streamFailures(canary))")
        }
        // Over-match controls: a pinned line re-indented (a line is read
        // trimmed), names that only contain a stream word (the relay's own
        // `stdinLine` among them already), and a whole-line comment naming
        // them.
        let reindented: Sources = Self.replacing(sources, Self.serverPath, readIn, "\t\tlet count = read(STDIN_FILENO, &buffer, buffer.count)\n")
        let wordControls: Sources = Self.mutate(reindented, Self.seamPath) {
            $0 + "\nlet stdinLine = 0, stdoutBytes = 1, standardized = 2, printer = 3, fingerprint = 4, dumpster = 5, warning = 6, inputs = 7"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never stdout, never print(x), never STDIN_FILENO")
        }
        let controls: Sources = Self.mutate(wordControls, Self.relayPath) {
            $0 + "\nenum ZZ { static let isStandardStreams = false, readLines = 0, errors = 1, getsockopt2 = 2, StandardInputs = 3 }"
        }
        #expect(Self.differs(controls, from: sources), "the controls applied")
        #expect(Self.streamFailures(controls).isEmpty, "over-match: \(Self.streamFailures(controls))")
    }

    // MARK: - 5. The pins, whole

    /// In every scan copy of the pin's file: how often its declaration is
    /// declared, and how often its pinned text appears. A pin's matcher
    /// finds exactly one site: one and one.
    static func sites(_ pin: WholePin, in sources: Sources) -> [String] {
        LidGuardStructureTests.constructorScanCopies(text(pin.file, in: sources)).map { copy in
            let code: String = LidGuardStructureTests.codeOnly(copy)
            let declared: Int = RecordPath.matches(pin.declared, in: code).count
            let found: Int = ApprovalChannelStructureTests.count(pin.whole, in: MenuPanelStructureTests.flat(code))
            return "declared \(declared)×, found \(found)×"
        }
    }

    /// What a pin's test reads beyond the tree: each anchor its canaries and
    /// controls edit is in the pin's file once; each canary applies and
    /// fails the pin; each control applies and passes it.
    static func pinCheckFailures(_ pin: WholePin, _ sources: Sources, anchors: [String], canaries: [(String, Sources)],
                                 controls: [(String, Sources)]) -> [String] {
        var failures: [String] = []
        let file: String = text(pin.file, in: sources)
        for anchor in anchors where ApprovalChannelStructureTests.count(anchor, in: file) != 1 {
            failures.append("vacuity: '\(anchor.prefix(60))' is not in \(pin.file) once")
        }
        for (name, canary) in canaries {
            if !differs(canary, from: sources) {
                failures.append("canary '\(name)' did not apply")
            } else if DecisionSinkStructureTests.wholeFailures(canary, [pin]).isEmpty {
                failures.append("canary '\(name)' must fail the pin")
            }
        }
        for (name, control) in controls {
            if !differs(control, from: sources) {
                failures.append("control '\(name)' did not apply")
            } else if !DecisionSinkStructureTests.wholeFailures(control, [pin]).isEmpty {
                failures.append("over-match '\(name)': \(DecisionSinkStructureTests.wholeFailures(control, [pin]))")
            }
        }
        return failures
    }

    /// A copy of the pinned text kept in a literal at the end of `name`.
    static func decoy(_ sources: Sources, _ name: String, _ whole: String) -> Sources {
        appending(sources, name, "enum ZZDecoy { static let zz = \"" + whole + "\" }")
    }

    // MARK: 5a. The seam connection's start

    /// The seam connection's `start`, whole: once only, it stores the two
    /// handlers as they are handed in, makes the read source on the
    /// connection's own descriptor, wires its reader (`drain`, pinned whole)
    /// and its cancel (which closes the descriptor), and starts it.
    static let startWhole: String = [
        "} public func start(onLine: @escaping ([UInt8]) -> Void, onClose: @escaping () -> Void) {",
        "guard isOpen, source == nil else { return }", "self.onLine = onLine", "self.onClose = onClose",
        "let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)", "let descriptor = self.descriptor",
        "source.setEventHandler { [weak self] in self?.drain() }", "source.setCancelHandler { Darwin.close(descriptor) }", "self.source = source",
        "source.resume()", "}",
    ].joined(separator: " ")
    static let startPin: WholePin = (seamPath, #"\bfunc\s+start\s*\(\s*onLine\b"#, startWhole)

    @Test func theSeamConnectionsStartIsPinnedWhole() throws {
        let sources: Sources = try RecordPath.uncutPathSources()
        let pin: WholePin = Self.startPin
        #expect(DecisionSinkStructureTests.wholeFailures(sources, [pin]).isEmpty, "\(DecisionSinkStructureTests.wholeFailures(sources, [pin]))")
        #expect(Self.sites(pin, in: sources).allSatisfy { $0 == "declared 1×, found 1×" }, "the matcher finds one site: \(Self.sites(pin, in: sources))")
        let seam: String = Self.seamPath
        let head: String = "    public func start(onLine: @escaping ([UInt8]) -> Void, onClose: @escaping () -> Void) {\n"
        let guarded: String = "        guard isOpen, source == nil else { return }\n"
        let lineStored: String = "        self.onLine = onLine\n"
        let closeStored: String = "        self.onClose = onClose\n"
        let wired: String = "        source.setEventHandler { [weak self] in self?.drain() }\n"
        let resumed: String = "        source.resume()\n    }\n\n    private func drain() {\n"
        let copied: String = "        let descriptor = self.descriptor\n"
        let gone: String = "    deinit {\n        stallTimer?.cancel()\n"
        let read: String = "        let count = read(descriptor, &buffer, buffer.count)\n"
        // `func start` is declared twice in the file (the listener's too);
        // the pin's matcher reads the connection's alone.
        let seamCode: String = LidGuardStructureTests.codeOnly(Self.text(seam, in: sources))
        #expect(RecordPath.matches(#"\bfunc\s+start\b"#, in: seamCode).count == 2, "vacuity: the seam file declares two starts")
        let added: Sources = Self.replacing(sources, seam, closeStored, closeStored + "        _ = peer\n")
        let canaries: [(String, Sources)] = [
            ("a statement added after the handlers are stored", added),
            ("the line handler wrapped", Self.replacing(sources, seam, lineStored, "        self.onLine = { onLine($0); onLine($0) }\n")),
            ("a second call in the event handler", Self.replacing(sources, seam, wired,
                "        source.setEventHandler { [weak self] in self?.drain(); self?.drain() }\n")),
            ("the once-only guard dropped", Self.replacing(sources, seam, guarded, "")),
            ("a statement at the end", Self.replacing(sources, seam, resumed,
                "        source.resume()\n        zzStarted()\n    }\n\n    private func drain() {\n")),
            ("an attribute on the line above", Self.replacing(sources, seam, head, "    @inline(never)\n" + head)),
            ("a modifier", Self.replacing(sources, seam, head, head.replacingOccurrences(of: "public func", with: "public nonisolated func"))),
            ("a second start declared", Self.replacing(sources, seam, head, "    public func start(onLine: @escaping ([UInt8]) -> Void) {}\n\n" + head)),
            ("the pinned start kept in a literal, the real one changed", Self.decoy(added, seam, Self.startWhole)),
        ]
        let controls: [(String, Sources)] = [
            ("whitespace only", Self.mutate(sources, seam) {
                $0.replacingOccurrences(of: head, with: "    public func start(onLine: @escaping ([UInt8]) -> Void,\n\t\t\t\t\t  onClose: @escaping () -> Void) {\n")
                    .replacingOccurrences(of: copied, with: "\n        let descriptor  =\n            self.descriptor\n\n")
            }),
            ("comments only", Self.replacing(sources, seam, closeStored, "        // the close handler, once\n        self.onClose = onClose // stored\n")),
            ("bodies outside the pin", Self.mutate(sources, seam) {
                $0.replacingOccurrences(of: gone, with: "    deinit {\n        zzGone()\n        stallTimer?.cancel()\n")
                    .replacingOccurrences(of: read, with: "        let count: Int = read(descriptor, &buffer, buffer.count)\n")
            }),
        ]
        let anchors: [String] = [head, guarded, lineStored, closeStored, wired, resumed, copied, gone, read]
        let failures: [String] = Self.pinCheckFailures(pin, sources, anchors: anchors, canaries: canaries, controls: controls)
        #expect(failures.isEmpty, "\(failures)")
    }

    // MARK: 5b. The seam listener

    /// The seam listener, whole: its stored members, its initializer (the
    /// peer reader and the user ID, injectable for tests, stored as handed
    /// in), its release (which stops it), `start` (the socket prepared,
    /// bound with mode 0600 and listened on; each accepted peer read, put
    /// through the peer check, and either closed and refused or handed on as
    /// a connection) and `stop` (which removes only its own socket).
    static let listenerWhole: String = [
        "} public final class SeamListener: @unchecked Sendable {", "private let path: String", "private let queue: DispatchQueue",
        "private let peerReader: (Int32) -> SeamPeer?", "private let ownUID: uid_t", "private let stallTimeout: Double",
        "private var source: DispatchSourceRead?",
        "public init(socketPath: String, queue: DispatchQueue, peerReader: @escaping (Int32) -> SeamPeer? = SeamSocket.peer(of:),",
        "ownUID: uid_t = geteuid(), stallTimeout: Double = SeamSocket.stallTimeoutSeconds) {", "self.path = socketPath", "self.queue = queue",
        "self.peerReader = peerReader", "self.ownUID = ownUID", "self.stallTimeout = stallTimeout", "}",
        "public var isListening: Bool { source != nil }", "deinit {", "stop()", "}",
        "public func start(onConnection: @escaping (SeamConnection) -> Void, onRefused: @escaping () -> Void = {}) -> Bool {",
        "guard source == nil else { return true }", "guard let address = SeamSocket.address(path),",
        "SeamSocket.prepareDirectory(SeamSocket.directory(of: path), ownUID: ownUID),",
        "SeamSocket.clearStaleSocket(path, address: address, ownUID: ownUID),", "let descriptor = SeamSocket.makeSocket() else { return false }",
        "let flags = fcntl(descriptor, F_GETFL)", "guard flags >= 0, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) == 0,",
        "SeamSocket.bind(descriptor, to: address), chmod(path, 0o600) == 0,", "Darwin.listen(descriptor, SeamSocket.listenBacklog) == 0 else {",
        "Darwin.close(descriptor)", "return false", "}", "let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)",
        "let peerReader = self.peerReader", "let ownUID = self.ownUID", "let queue = self.queue", "let stallTimeout = self.stallTimeout",
        "source.setEventHandler {", "let client = Darwin.accept(descriptor, nil, nil)", "guard client >= 0 else { return }",
        "let peer = peerReader(client)",
        "guard SeamSocket.configureConnected(client), SeamPeerPolicy.accepts(peer, ownUID: ownUID), let peer else {", "Darwin.close(client)",
        "onRefused()", "return", "}", "onConnection(SeamConnection(descriptor: client, peer: peer, queue: queue, stallTimeout: stallTimeout))", "}",
        "source.setCancelHandler { Darwin.close(descriptor) }", "self.source = source", "source.resume()", "return true", "}",
        "public func stop() {", "guard let source else { return }", "self.source = nil", "source.cancel()",
        "if let info = SeamSocket.lstatInfo(path), SeamSocket.isSocket(info), info.st_uid == ownUID {", "unlink(path)", "}", "}", "}",
    ].joined(separator: " ")
    static let listenerPin: WholePin = (seamPath, #"\bclass\s+SeamListener\b"#, listenerWhole)

    @Test func theSeamListenerIsPinnedWhole() throws {
        let sources: Sources = try RecordPath.uncutPathSources()
        let pin: WholePin = Self.listenerPin
        #expect(DecisionSinkStructureTests.wholeFailures(sources, [pin]).isEmpty, "\(DecisionSinkStructureTests.wholeFailures(sources, [pin]))")
        #expect(Self.sites(pin, in: sources).allSatisfy { $0 == "declared 1×, found 1×" }, "the matcher finds one site: \(Self.sites(pin, in: sources))")
        let seam: String = Self.seamPath
        let head: String = "public final class SeamListener: @unchecked Sendable {\n"
        let readerStored: String = "        self.peerReader = peerReader\n"
        let listening: String = "    public var isListening: Bool { source != nil }\n"
        let released: String = "        stop()\n"
        let accepted: String = "            let peer = peerReader(client)\n"
        let refused: String = "                Darwin.close(client)\n                onRefused()\n"
        let removed: String = "            unlink(path)\n"
        let mode: String = "chmod(path, 0o600)"
        let held: String = "        let stallTimeout = self.stallTimeout\n"
        let joined: String = "SeamSocket.peer(of:),\n                ownUID: uid_t = geteuid()"
        let handed: String = "        let handler = onClose\n"
        let added: Sources = Self.replacing(sources, seam, accepted, accepted + "            _ = ownUID\n")
        let canaries: [(String, Sources)] = [
            ("a statement added where a peer is accepted", added),
            ("a refused peer's close dropped", Self.replacing(sources, seam, refused, "                onRefused()\n")),
            ("a statement in the initializer", Self.replacing(sources, seam, readerStored, readerStored + "        _ = path\n")),
            ("a statement in its release", Self.replacing(sources, seam, released, released + "        _ = path\n")),
            ("a statement in stop", Self.replacing(sources, seam, removed, removed + "            _ = path\n")),
            ("a member added", Self.replacing(sources, seam, listening, listening + "    public var zz: Int { 0 }\n")),
            ("a conformance added", Self.replacing(sources, seam, head, "public final class SeamListener: @unchecked Sendable, Equatable {\n")),
            ("the socket's mode widened", Self.replacing(sources, seam, mode, "chmod(path, 0o666)")),
            ("an attribute on the line above", Self.replacing(sources, seam, head, "@objcMembers\n" + head)),
            ("a second listener declared", Self.appending(sources, seam, "enum ZZ { final class SeamListener {} }")),
            ("the pinned listener kept in a literal, the real one changed", Self.decoy(added, seam, Self.listenerWhole)),
        ]
        let controls: [(String, Sources)] = [
            ("whitespace only", Self.mutate(sources, seam) {
                $0.replacingOccurrences(of: joined, with: "SeamSocket.peer(of:), ownUID: uid_t = geteuid()")
                    .replacingOccurrences(of: held, with: "\n\t\tlet stallTimeout  =  self.stallTimeout\n\n")
            }),
            ("comments only", Self.replacing(sources, seam, accepted, "            // the credentials, once\n            let peer = peerReader(client) // or nil\n")),
            ("a body outside the pin", Self.replacing(sources, seam, handed, "        let handler: (() -> Void)? = onClose\n")),
        ]
        let anchors: [String] = [head, readerStored, listening, released, accepted, refused, removed, mode, held, joined, handed]
        let failures: [String] = Self.pinCheckFailures(pin, sources, anchors: anchors, canaries: canaries, controls: controls)
        #expect(failures.isEmpty, "\(failures)")
    }

    // MARK: 5c. The wire's line reader

    /// The wire's line reader, whole: the one splitter of every line the
    /// seam connection and the server's stdin reader read. Its limit is
    /// fixed when it is made; bytes after the last newline wait; a line past
    /// the limit is reported once as over-long and dropped through its
    /// newline; each complete line is handed on once.
    static let readerWhole: String = [
        "} public struct ChannelLineReader: Sendable {", "public let limit: Int", "private var pending: [UInt8] = []",
        "private var discarding = false", "public init(limit: Int) {", "self.limit = limit", "}",
        "public var hasPartialLine: Bool { !pending.isEmpty }", "public mutating func feed(_ bytes: [UInt8]) -> [ChannelLine] {",
        "var lines: [ChannelLine] = []", "var start = bytes.startIndex", "while start < bytes.endIndex {",
        "let newline = bytes[start...].firstIndex(of: 0x0A)", "let end = newline ?? bytes.endIndex", "if !discarding {",
        "pending += bytes[start..<end]", "if pending.count > limit {", "pending.removeAll()", "discarding = true", "lines.append(.overlong)", "}",
        "}", "guard let newline else { break }", "if !discarding { lines.append(.line(pending)) }", "pending.removeAll(keepingCapacity: true)",
        "discarding = false", "start = newline + 1", "}", "return lines", "}", "}",
    ].joined(separator: " ")
    static let readerPin: WholePin = (wirePath, #"\bstruct\s+ChannelLineReader\b"#, readerWhole)

    @Test func theWiresLineReaderIsPinnedWhole() throws {
        let sources: Sources = try RecordPath.uncutPathSources()
        let pin: WholePin = Self.readerPin
        #expect(DecisionSinkStructureTests.wholeFailures(sources, [pin]).isEmpty, "\(DecisionSinkStructureTests.wholeFailures(sources, [pin]))")
        #expect(Self.sites(pin, in: sources).allSatisfy { $0 == "declared 1×, found 1×" }, "the matcher finds one site: \(Self.sites(pin, in: sources))")
        let wire: String = Self.wirePath
        let head: String = "public struct ChannelLineReader: Sendable {\n"
        let limitDeclared: String = "    public let limit: Int\n"
        let limitStored: String = "        self.limit = limit\n"
        let partial: String = "    public var hasPartialLine: Bool { !pending.isEmpty }\n"
        let handedOn: String = "            if !discarding { lines.append(.line(pending)) }\n"
        let overLimit: String = "                if pending.count > limit {\n"
        let fresh: String = "            discarding = false\n"
        let ended: String = "            let end = newline ?? bytes.endIndex\n"
        let digits: String = "                let digits = Array(\"0123456789abcdef\")\n"
        let added: Sources = Self.replacing(sources, wire, handedOn, handedOn + "            _ = limit\n")
        let canaries: [(String, Sources)] = [
            ("a statement added where a line is handed on", added),
            ("each line handed on twice", Self.replacing(sources, wire, handedOn,
                "            if !discarding { lines.append(.line(pending)); lines.append(.line(pending)) }\n")),
            ("the limit loosened", Self.replacing(sources, wire, overLimit, "                if pending.count > limit * 2 {\n")),
            ("a statement in the initializer", Self.replacing(sources, wire, limitStored, limitStored + "        _ = 0\n")),
            ("a member added", Self.replacing(sources, wire, partial, partial + "    public var zz: Int { 0 }\n")),
            ("the limit made settable", Self.replacing(sources, wire, limitDeclared, "    public var limit: Int\n")),
            ("a conformance added", Self.replacing(sources, wire, head, "public struct ChannelLineReader: Sendable, Hashable {\n")),
            ("an attribute on the line above", Self.replacing(sources, wire, head, "@frozen\n" + head)),
            ("a second reader declared", Self.appending(sources, wire, "enum ZZ { struct ChannelLineReader {} }")),
            ("the pinned reader kept in a literal, the real one changed", Self.decoy(added, wire, Self.readerWhole)),
        ]
        let controls: [(String, Sources)] = [
            ("whitespace only", Self.replacing(sources, wire, ended, "\n\t\t\tlet end  =  newline\n                ?? bytes.endIndex\n\n")),
            ("comments only", Self.replacing(sources, wire, fresh, "            // a fresh line\n            discarding = false // again\n")),
            ("a body outside the pin", Self.replacing(sources, wire, digits, "                let digits: [Character] = Array(\"0123456789abcdef\")\n")),
        ]
        let anchors: [String] = [head, limitDeclared, limitStored, partial, handedOn, overLimit, fresh, ended, digits]
        let failures: [String] = Self.pinCheckFailures(pin, sources, anchors: anchors, canaries: canaries, controls: controls)
        #expect(failures.isEmpty, "\(failures)")
        // The server's stdin reader's own type (`StandardInput`), which
        // feeds this reader, is pinned whole by its own lock (#212): a
        // statement added to it fails that pin.
        let named: Sources = try DecisionSinkStructureTests.uncutSources()
        let stdin: [WholePin] = [DecisionSinkStructureTests.stdinPin]
        let line: String = DecisionSinkStructureTests.inputLine
        let fed: Sources = ApprovalChannelStructureTests.mutate(named, ApprovalChannelStructureTests.serverFile) {
            $0.replacingOccurrences(of: line, with: line + "            _ = piece\n")
        }
        #expect(DecisionSinkStructureTests.wholeFailures(named, stdin).isEmpty, "\(DecisionSinkStructureTests.wholeFailures(named, stdin))")
        #expect(Self.differs(fed, from: named) && !DecisionSinkStructureTests.wholeFailures(fed, stdin).isEmpty,
                "a statement added to the stdin reader's type must fail its pin")
    }

    // MARK: 5d. The relay

    /// The relay, whole: its stored members (the writer to Claude Code, the
    /// connector and the note, stored as handed in; the session's client and
    /// its confirmation; the requests seen, open and marked; the link and
    /// its generation), its initializer, both receives, `relay` (each guard
    /// in its order, a request marked only as it is relayed), the server's
    /// own reading (`isListed`), and the link's opening and closing.
    static let relayWhole: String = [
        "} final class ChannelRelay: @unchecked Sendable {",
        "typealias Connector = (_ onFrame: @escaping ([UInt8]) -> Void, _ onClose: @escaping () -> Void) -> ChannelLink?",
        "private let emit: (String) -> Void", "private let connect: Connector", "private let note: (ChannelNote) -> Void",
        "private var clientConfirmed: Bool?", "private var client: ChannelClient?", "private var seen: Set<ChannelRequestID> = []",
        "private var open: Set<ChannelRequestID> = []", "private(set) var listed: Set<ChannelRequestID> = []", "private var link: ChannelLink?",
        "private var linkGeneration = 0",
        "init(emit: @escaping (String) -> Void, connect: @escaping Connector, note: @escaping (ChannelNote) -> Void = { _ in }) {",
        "self.emit = emit", "self.connect = connect", "self.note = note", "}", "func receive(stdinLine line: [UInt8]) {",
        "switch ApprovalChannel.message(line) {", "case .initialize(let id, let version, let client):",
        "clientConfirmed = (clientConfirmed ?? true) && ApprovalChannel.confirms(client)", "self.client = client",
        "emit(ApprovalChannel.initializeResult(id: id, requestedVersion: version))", "case .ping(let id):",
        "emit(ApprovalChannel.pingResult(id: id))", "case .refused(let id, let code):", "emit(ApprovalChannel.errorResponse(id: id, code: code))",
        "case .permissionRequest(let request):", "relay(request)", "case .ignored, .malformed:", "break", "}", "}",
        "func receive(seamLine line: [UInt8]) {", "guard case .verdict(let requestID, let verdict)? = ApprovalChannel.frame(line) else {",
        "note(.frameRefused)", "link?.close()", "return", "}", "guard ApprovalChannel.passesAnswersBack else {", "note(.verdictWithheld)", "return",
        "}", "guard open.remove(requestID) != nil else {", "note(.verdictIgnored)", "return", "}", "guard listed.remove(requestID) != nil else {",
        "note(.verdictNotListed)", "return", "}", "emit(ApprovalChannel.verdictNotification(requestID: requestID, verdict: verdict))",
        "note(.verdictRelayed)", "}", "private func relay(_ request: ChannelPermissionRequest) {", "listed.remove(request.requestID)",
        "guard seen.insert(request.requestID).inserted else { return note(.heldRepeatedID) }",
        "guard let confirmed = clientConfirmed else { return note(.heldBeforeInitialize) }",
        "guard confirmed, let client else { return note(.heldUnconfirmedClient) }",
        "guard open.count < ApprovalChannel.maxOpenRequests else { return note(.heldTooManyOpen) }",
        "guard let frame = ApprovalChannel.promptFrame(request, client: client) else { return note(.heldTooLarge) }",
        "guard let link = link ?? openLink() else { return note(.heldNoSeam) }", "guard link.send(frame) else { return note(.heldSendFailed) }",
        "if Self.isListed(request) { listed.insert(request.requestID) }", "open.insert(request.requestID)", "note(.relayed)", "}",
        "static func isListed(_ request: ChannelPermissionRequest) -> Bool {",
        "ApprovalGate.classify(toolName: request.toolName, inputPreview: request.inputPreview, topic: .absent, policy: .listedOnly) == .forward(.bash)",
        "}", "private func openLink() -> ChannelLink? {", "linkGeneration += 1", "let generation = linkGeneration",
        "link = connect({ [weak self] in self?.receive(seamLine: $0) },", "{ [weak self] in self?.linkClosed(generation) })", "return link", "}",
        "private func linkClosed(_ generation: Int) {", "guard generation == linkGeneration, link != nil else { return }", "link = nil",
        "open.removeAll()", "listed.removeAll()", "note(.seamClosed)", "}", "}",
    ].joined(separator: " ")
    static let relayPin: WholePin = (relayPath, #"\bclass\s+ChannelRelay\b"#, relayWhole)

    @Test func theRelayIsPinnedWhole() throws {
        let sources: Sources = try RecordPath.uncutPathSources()
        let pin: WholePin = Self.relayPin
        #expect(DecisionSinkStructureTests.wholeFailures(sources, [pin]).isEmpty, "\(DecisionSinkStructureTests.wholeFailures(sources, [pin]))")
        #expect(Self.sites(pin, in: sources).allSatisfy { $0 == "declared 1×, found 1×" }, "the matcher finds one site: \(Self.sites(pin, in: sources))")
        let relay: String = Self.relayPath
        let head: String = "final class ChannelRelay: @unchecked Sendable {\n"
        let generation: String = "        let generation = linkGeneration\n"
        let relayed: String = "        open.insert(request.requestID)\n        note(.relayed)\n"
        let unlinked: String = "        link = nil\n"
        let noted: String = "        self.note = note\n"
        let counted: String = "    private var linkGeneration = 0\n"
        let marks: String = "    private(set) var listed: Set<ChannelRequestID> = []\n"
        let repeated: String = "        guard seen.insert(request.requestID).inserted else { return note(.heldRepeatedID) }\n"
        let initHead: String = "    init(emit: @escaping (String) -> Void, connect: @escaping Connector, note: @escaping (ChannelNote) -> Void = { _ in }) {\n"
        let bumped: String = "        linkGeneration += 1\n"
        let noteCase: String = "    case relayed\n"
        let added: Sources = Self.replacing(sources, relay, generation, generation + "        _ = generation\n")
        let canaries: [(String, Sources)] = [
            ("a statement added where a link opens", added),
            ("a statement after a prompt is relayed", Self.replacing(sources, relay, relayed, relayed + "        _ = request\n")),
            ("a statement where a link closes", Self.replacing(sources, relay, unlinked, unlinked + "        _ = open\n")),
            ("a statement in the initializer", Self.replacing(sources, relay, noted, noted + "        _ = 0\n")),
            ("a member added", Self.replacing(sources, relay, counted, counted + "    private var zz = 0\n")),
            ("the marks made settable from outside", Self.replacing(sources, relay, marks, "    var listed: Set<ChannelRequestID> = []\n")),
            ("the repeat check dropped", Self.replacing(sources, relay, repeated, "")),
            ("a conformance added", Self.replacing(sources, relay, head, "final class ChannelRelay: @unchecked Sendable, ChannelLink {\n")),
            ("a modifier on the type", Self.replacing(sources, relay, head, "public " + head)),
            ("a second relay declared", Self.appending(sources, relay, "enum ZZ { final class ChannelRelay {} }")),
            ("the pinned relay kept in a literal, the real one changed", Self.decoy(added, relay, Self.relayWhole)),
        ]
        let controls: [(String, Sources)] = [
            ("whitespace only", Self.replacing(sources, relay, initHead,
                "    init(emit: @escaping (String) -> Void,\n         connect: @escaping Connector,\n         note: @escaping (ChannelNote) -> Void = { _ in }) {\n")),
            ("comments only", Self.replacing(sources, relay, bumped, "        // a new link\n        linkGeneration += 1 // its own\n")),
            ("a body outside the pin", Self.replacing(sources, relay, noteCase, "    case relayed, zzRelayed\n")),
        ]
        let anchors: [String] = [head, generation, relayed, unlinked, noted, counted, marks, repeated, initHead, bumped, noteCase]
        let failures: [String] = Self.pinCheckFailures(pin, sources, anchors: anchors, canaries: canaries, controls: controls)
        #expect(failures.isEmpty, "\(failures)")
    }
}
