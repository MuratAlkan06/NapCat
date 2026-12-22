// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import Testing

/// F4 slice S1: structure locks over the channel server, the seam and the
/// intake — the rules the behaviour tests cannot prove by example. Each lock
/// is a pure function over the comment-stripped sources, and each catches a
/// planted mutant.
struct ApprovalChannelStructureTests {
    typealias Sources = [(name: String, text: String)]

    /// The Mac targets' source folders (NapCatWire's own locks live in
    /// WireContractTests). A lock that says "the four targets" reads every
    /// folder listed here.
    /// AMENDED (the reply link's helper, deliberate): its library's folder
    /// and its tool's join the list, so every lock over the Mac's sources
    /// reads them too.
    static let directories = ["Sources/NapCat", "Sources/NapCatSeam", "Sources/NapCatChannel", "Sources/NapCatWire",
                              "Sources/NapCatLink", "Sources/NapCatLinkTool"]

    static let seamFile = "SeamSocket.swift"
    static let relayFile = "ChannelRelay.swift"
    static let serverFile = "ChannelServer.swift"
    static let intakeFile = "ApprovalIntake.swift"
    static let hostFile = "ApprovalSeamHost.swift"
    /// #379: the reply link host, which builds one listener of its own.
    static let replyHostFile = "ReplyLinkHost.swift"
    static let probeFile = "ChannelPolicyProbe.swift"
    /// Slice S2: the Mac toggle, the only place the host is built and the
    /// probe run.
    static let toggleFile = "RemoteApprovalsController.swift"
    /// #247: the outstanding-Unpair record, whose real file sits in the
    /// approvals folder beside the socket.
    static let unpairRecordFile = "UnpairRecord.swift"
    /// The I/O files S1 added.
    static let s1Files = [seamFile, relayFile, serverFile, intakeFile, hostFile, probeFile]

    /// Every Swift source of the four targets, comment-stripped (`strip`).
    /// (File names are unique across them today; a lock that must not lean
    /// on that reads `pathSources`, #244.) The top level only — which is the
    /// whole target because `everyFolderALockListsIsFlat` holds.
    static func sources(_ strip: (String) -> String = LidGuardStructureTests.codeOnly) throws -> Sources {
        let root = LidGuardStructureTests.repoRoot()
        return try directories.flatMap { directory -> Sources in
            let url = root.appendingPathComponent(directory)
            let names = try FileManager.default.contentsOfDirectory(atPath: url.path).filter { $0.hasSuffix(".swift") }.sorted()
            return try names.map { ($0, strip(try String(contentsOf: url.appendingPathComponent($0), encoding: .utf8))) }
        }
    }

    /// The files and the text of `sources(strip)`, named as the URL-loading
    /// lock (#236) and the CloudKit import lock (#241) name them:
    /// Sources/NapCat by file name, the other three targets by path from the
    /// repository root (`LidGuardStructureTests.otherTargetSources`). A lock
    /// that reads this form (#244: the socket-call lock, the server's
    /// banned-word check, the gate-order lock, the keychain-call lock and the
    /// check-name lock) names each pinned file outside Sources/NapCat by its
    /// path, so a file of the same name in another target is not it.
    static func pathSources(_ strip: (String) -> String = LidGuardStructureTests.codeOnly) throws -> Sources {
        try LidGuardStructureTests.swiftSources(strip) + LidGuardStructureTests.otherTargetSources(strip)
    }

    /// The pinned files outside Sources/NapCat, by path, as `pathSources`
    /// names them (#244).
    static let seamPath = "Sources/NapCatSeam/" + seamFile
    static let relayPath = "Sources/NapCatChannel/" + relayFile
    static let serverPath = "Sources/NapCatChannel/" + serverFile
    static let wirePath = "Sources/NapCatWire/ApprovalChannel.swift"
    static let stateMachinePath = "Sources/NapCatWire/ApprovalStateMachine.swift"
    static let classificationPath = "Sources/NapCatWire/ApprovalClassification.swift"
    static let pinnedPaths = [seamPath, relayPath, serverPath, wirePath, stateMachinePath, classificationPath]

    /// A file of `pinned`'s name in each of the four targets but its own,
    /// named as `pathSources` names it (#244): the namesakes a lock that
    /// matched by file name alone would take for the pinned file.
    static func namesakes(of pinned: String) -> [String] {
        let file = String(pinned.split(separator: "/").last ?? "")
        return directories.map { $0 == "Sources/NapCat" ? file : $0 + "/" + file }.filter { $0 != pinned }
    }

    /// `sources` with a new file `name` holding `text`, where `pathSources`
    /// reads it: after the files of its own target, before the next
    /// target's (#244). So a namesake in Sources/NapCat comes before the
    /// pinned file, as it would be read.
    static func inserting(_ sources: Sources, _ name: String, _ text: String) -> Sources {
        func target(_ name: String) -> Int {
            let folder = name.contains("/") ? name.split(separator: "/").dropLast().joined(separator: "/") : "Sources/NapCat"
            return directories.firstIndex(of: folder) ?? directories.count
        }
        var inserted = sources
        inserted.insert((name: name, text: text), at: sources.firstIndex { target($0.name) > target(name) } ?? sources.endIndex)
        return inserted
    }

    /// Whether a failure names `file` as these locks name the file a
    /// failure is about: after " in ", before " —" or a comma, or at the end
    /// (#244).
    static func names(_ failures: [String], _ file: String) -> Bool {
        let subject: String = " in " + file
        let dashed: String = subject + " —"
        let comma: String = subject + ","
        return failures.contains { $0.contains(dashed) || $0.contains(comma) || $0.hasSuffix(subject) }
    }

    /// `pathSources` reads what `sources` reads, file for file, for both
    /// forms the locks read, and names every file of the other three targets
    /// by its path; each pinned path is one of them (vacuity of #244).
    @Test func thePathSourcesReadWhatTheSourcesRead() throws {
        for strip in [LidGuardStructureTests.codeOnly, LidGuardStructureTests.wholeLineCommentsRemoved] {
            let byPath = try Self.pathSources(strip)
            let byName = try Self.sources(strip)
            #expect(byPath.map { $0.text } == byName.map { $0.text }
                    && byPath.map { String($0.name.split(separator: "/").last ?? "") } == byName.map { $0.name },
                    "vacuity: pathSources reads every file of the four targets, as sources() reads it")
            let others = LidGuardStructureTests.networkingOtherTargets
            #expect(Self.directories.count == 6 && others.count == 5, "the six Mac targets")
            #expect(Set(byPath.filter { $0.name.contains("/") }.map { $0.name.split(separator: "/").dropLast().joined(separator: "/") })
                    == Set(others), "vacuity: every other Mac target is read, each file named by its path")
            for path in Self.pinnedPaths {
                #expect(byPath.filter { $0.name == path }.count == 1 && !Self.text(path, in: byPath).isEmpty, "vacuity: \(path) is read, by path")
            }
        }
        // The helpers: five namesakes for a pinned file in any target, and
        // a new file read in its target's place.
        #expect(Self.namesakes(of: Self.seamPath) == ["SeamSocket.swift", "Sources/NapCatChannel/SeamSocket.swift",
                                                      "Sources/NapCatWire/SeamSocket.swift", "Sources/NapCatLink/SeamSocket.swift",
                                                      "Sources/NapCatLinkTool/SeamSocket.swift"])
        #expect(Self.namesakes(of: "KeychainTopicStore.swift") == ["Sources/NapCatSeam/KeychainTopicStore.swift",
                                                                   "Sources/NapCatChannel/KeychainTopicStore.swift",
                                                                   "Sources/NapCatWire/KeychainTopicStore.swift",
                                                                   "Sources/NapCatLink/KeychainTopicStore.swift",
                                                                   "Sources/NapCatLinkTool/KeychainTopicStore.swift"])
        let small: Sources = [("A.swift", ""), ("Sources/NapCatSeam/B.swift", ""), ("Sources/NapCatWire/C.swift", "")]
        #expect(Self.inserting(small, "Z.swift", "").map { $0.name }
                == ["A.swift", "Z.swift", "Sources/NapCatSeam/B.swift", "Sources/NapCatWire/C.swift"])
        #expect(Self.inserting(small, "Sources/NapCatChannel/Z.swift", "").map { $0.name }
                == ["A.swift", "Sources/NapCatSeam/B.swift", "Sources/NapCatChannel/Z.swift", "Sources/NapCatWire/C.swift"])
        #expect(Self.inserting(small, "Sources/NapCatWire/Z.swift", "").map { $0.name }
                == ["A.swift", "Sources/NapCatSeam/B.swift", "Sources/NapCatWire/C.swift", "Sources/NapCatWire/Z.swift"])
        #expect(Self.names(["'x' in Sources/NapCatSeam/SeamSocket.swift — y"], Self.seamPath)
                && !Self.names(["'x' in Sources/NapCatSeam/SeamSocket.swift — y"], Self.seamFile)
                && Self.names(["2 lifecycle open(s) in A.swift, read"], "A.swift") && Self.names(["1 'f(' in A.swift"], "A.swift"))
    }

    static func text(_ name: String, in sources: Sources) -> String { sources.first { $0.name == name }?.text ?? "" }

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        sources.map { $0.name == name ? ($0.name, transform($0.text)) : $0 }
    }

    static func count(_ token: String, in text: String) -> Int { text.components(separatedBy: token).count - 1 }

    // MARK: - Every folder a lock lists is flat (R6)

    /// SwiftPM compiles every Swift file BELOW a target's folder too, but
    /// `sources()` — like every lock that lists a folder — reads its top
    /// level only, so a file in a subfolder would compile in with no lock
    /// ever reading it. The flat layout is itself the lock: each folder a
    /// lock lists (the four targets, and the test folder the keychain lock
    /// lists) holds plain files only — no folder, no link (which could stand
    /// for one), so no nested Swift file — and Swift files at its top.
    static let flatRoots = directories + ["Tests/NapCatTests"]

    static func nestingFailures(under root: URL) -> [String] {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isFolder), isFolder.boolValue,
              let walker = FileManager.default.enumerator(atPath: root.path) else {
            return ["\(root.path) is not a folder (the lock would be vacuous)"]
        }
        var failures: [String] = []
        var topLevelSources = 0
        // Paths relative to the root; links are reported, never followed.
        // One entry at a time, so `fileAttributes` describes this one.
        while let entry = walker.nextObject() as? String {
            let type = walker.fileAttributes?[.type] as? FileAttributeType
            let isSwift = entry.hasSuffix(".swift")
            if type == .typeDirectory {
                failures.append("\(entry)/ is a folder in \(root.path) — its files would compile unread")
            } else if type != .typeRegular {
                failures.append("\(entry) in \(root.path) is not a plain file — a link could stand for a folder")
            }
            if entry.contains("/") {
                if isSwift { failures.append("\(entry) is nested in \(root.path) — no structure lock reads it") }
            } else if isSwift && type == .typeRegular {
                topLevelSources += 1
            }
        }
        if topLevelSources == 0 { failures.append("no Swift file at the top of \(root.path) (the lock would be vacuous)") }
        return failures
    }

    @Test func everyFolderALockListsIsFlat() throws {
        let repo = LidGuardStructureTests.repoRoot()
        for directory in Self.flatRoots {
            let failures = Self.nestingFailures(under: repo.appendingPathComponent(directory))
            #expect(failures.isEmpty, "\(directory): \(failures)")
        }
        // Canaries in a scratch folder — never in the repo tree.
        let manager = FileManager.default
        let scratch = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("ncf-" + UUID().uuidString.prefix(8).lowercased(), isDirectory: true)
        try manager.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: scratch) }
        /// A folder holding `entries` (a trailing `/` makes an empty folder).
        func layout(_ name: String, _ entries: [String]) throws -> URL {
            let folder = scratch.appendingPathComponent(name, isDirectory: true)
            try manager.createDirectory(at: folder, withIntermediateDirectories: false)
            for entry in entries {
                let url = folder.appendingPathComponent(entry)
                if entry.hasSuffix("/") {
                    try manager.createDirectory(at: url, withIntermediateDirectories: true)
                } else {
                    try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try Data("// canary\n".utf8).write(to: url)
                }
            }
            return folder
        }
        let flat = try layout("flat", ["A.swift", "B.swift"])
        #expect(Self.nestingFailures(under: flat).isEmpty, "a flat folder must pass: \(Self.nestingFailures(under: flat))")
        // The reviewer's shape (R6), and its variants.
        let nested = try layout("nested", ["A.swift", "ZZHidden/ZZPlantShadow.swift"])
        let nestedFailures = Self.nestingFailures(under: nested)
        #expect(nestedFailures.contains { $0.hasPrefix("ZZHidden/ZZPlantShadow.swift is nested") },
                "canary: the nested Swift file was NOT named: \(nestedFailures)")
        #expect(nestedFailures.contains { $0.hasPrefix("ZZHidden/ is a folder") }, "canary: the subfolder was NOT named: \(nestedFailures)")
        let mutants: [(name: String, entries: [String])] = [
            ("a deep file", ["A.swift", "B/C/D.swift"]),
            ("a hidden folder", ["A.swift", ".hidden/E.swift"]),
            ("an empty folder", ["A.swift", "Empty/"]),
            ("a folder of non-Swift files", ["A.swift", "Data/notes.txt"]),
        ]
        for (name, entries) in mutants {
            let folder = try layout(name, entries)
            #expect(!Self.nestingFailures(under: folder).isEmpty, "canary '\(name)' was NOT caught")
        }
        // A link to a folder outside the root: never followed, so caught as a link.
        let elsewhere = try layout("elsewhere", ["F.swift"])
        let linked = try layout("linked", ["A.swift"])
        try manager.createSymbolicLink(at: linked.appendingPathComponent("Link"), withDestinationURL: elsewhere)
        #expect(!Self.nestingFailures(under: linked).isEmpty, "canary 'a link to a folder' was NOT caught")
        // Vacuity: a missing root, and a root with no Swift file at its top.
        #expect(!Self.nestingFailures(under: scratch.appendingPathComponent("missing")).isEmpty, "a missing root must fail")
        let noSwift = try layout("no-swift", ["notes.txt"])
        #expect(!Self.nestingFailures(under: noSwift).isEmpty, "a root with no Swift file at its top must fail")
    }

    // MARK: - The seam's socket calls live in one file

    static let socketTokens = ["Darwin.socket(", "Darwin.bind(", "Darwin.listen(", "Darwin.accept(", "Darwin.connect(",
                               "getsockopt(", "setsockopt(", "LOCAL_PEERCRED", "LOCAL_PEERTOKEN", "socketpair("]

    /// `sources`: `pathSources()` (#244: `sources()`, read before, names
    /// every file by its file name alone, so a file called SeamSocket.swift
    /// in another target was let off the ban, and one in Sources/NapCat was
    /// read as the seam's file).
    static func socketConfinementFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (name, text) in sources where name != seamPath {
            for token in socketTokens where text.contains(token) {
                failures.append("'\(token)' in \(name) — the seam's socket calls stay in \(seamPath)")
            }
        }
        let seam = text(seamPath, in: sources)
        for token in socketTokens.dropLast() where !seam.contains(token) {
            failures.append("'\(token)' not found in \(seamPath) — the lint would be vacuous")
        }
        return failures
    }

    @Test func theSeamsSocketCallsLiveInOneFile() throws {
        let sources = try Self.pathSources()
        #expect(Self.socketConfinementFailures(sources).isEmpty, "\(Self.socketConfinementFailures(sources))")
        for (file, planted) in [(Self.hostFile, "let s = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)"),
                                (Self.relayPath, "_ = getsockopt(0, 0, 0, nil, nil)"),
                                (Self.intakeFile, "let c = LOCAL_PEERCRED")] {
            let mutant = Self.mutate(sources, file) { $0 + "\n" + planted }
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary in \(file) did not apply")
            #expect(!Self.socketConfinementFailures(mutant).isEmpty, "canary in \(file) was NOT caught")
        }
        // #244: a file under the seam's name in each other target, holding a
        // socket call, is not the seam's file: the ban names it, by its path.
        // One holding the seam's own text is named alone: the seam's file
        // stays the one exempt.
        let seam = Self.text(Self.seamPath, in: sources)
        let namesakes = Self.namesakes(of: Self.seamPath)
        #expect(namesakes.count == 5, "vacuity: a namesake in each other target")
        for path in namesakes {
            let mutant = Self.inserting(sources, path, "let zz = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)\n")
            #expect(Self.names(Self.socketConfinementFailures(mutant), path), "canary at \(path) was NOT caught by the socket ban")
            let twin = Self.socketConfinementFailures(Self.inserting(sources, path, seam))
            #expect(!twin.isEmpty && twin.allSatisfy { $0.hasPrefix("'") && $0.contains(" in \(path) —") },
                    "the seam's twin at \(path) was NOT named alone: \(twin)")
        }
    }

    // MARK: - Every connection passes the peer check

    /// The peer check runs on both ends — once in the listener's accept path,
    /// once in the client's connect path — and nothing else can make a
    /// connection: its initializer is internal to the seam.
    static func peerCheckFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        let seam = text(seamFile, in: sources)
        let check = "SeamPeerPolicy.accepts(peer, ownUID: ownUID)"
        if count(check, in: seam) != 2 { failures.append("the peer check must guard exactly the accept and the connect paths") }
        if count("SeamConnection(descriptor:", in: seam) != 2 { failures.append("a connection is made only by the listener and the client") }
        for (fence, label) in [("Darwin.accept(descriptor, nil, nil)", "accept"), ("SeamSocket.connect(descriptor, to: address)", "connect")] {
            guard let start = seam.range(of: fence) else {
                failures.append("the \(label) path moved (lint would be vacuous)")
                continue
            }
            let after = seam[start.upperBound...]
            guard let checked = after.range(of: check), let made = after.range(of: "SeamConnection(descriptor:"),
                  checked.lowerBound < made.lowerBound else {
                failures.append("the \(label) path makes a connection before the peer check")
                continue
            }
        }
        if seam.contains("public init(descriptor") { failures.append("a connection must not be constructible outside the seam") }
        for (name, text) in sources where name != seamFile && text.contains("SeamConnection(descriptor:") {
            failures.append("\(name) builds a connection around the peer check")
        }
        return failures
    }

    @Test func everyConnectionPassesThePeerCheck() throws {
        let sources = try Self.sources()
        #expect(Self.peerCheckFailures(sources).isEmpty, "\(Self.peerCheckFailures(sources))")
        let check = "SeamPeerPolicy.accepts(peer, ownUID: ownUID)"
        let mutants: [(String, Sources)] = [
            ("the listener's check dropped", Self.mutate(sources, Self.seamFile) {
                $0.replacingOccurrences(of: "SeamSocket.configureConnected(client), " + check, with: "SeamSocket.configureConnected(client)") }),
            ("the client's check dropped", Self.mutate(sources, Self.seamFile) {
                $0.replacingOccurrences(of: "SeamSocket.configureConnected(descriptor), " + check, with: "SeamSocket.configureConnected(descriptor)") }),
            ("a public initializer", Self.mutate(sources, Self.seamFile) {
                $0.replacingOccurrences(of: "    init(descriptor: Int32", with: "    public init(descriptor: Int32") }),
            ("the host builds a connection", Self.mutate(sources, Self.hostFile) {
                $0 + "\nlet c = SeamConnection(descriptor: 3, peer: p, queue: q)" }),
        ]
        for (name, mutant) in mutants {
            #expect(!Self.peerCheckFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - A closed connection delivers no further line (#323)

    /// The connection's close, whole: once only, it marks the connection
    /// closed, cancels its read source (whose cancel handler releases the
    /// descriptor) and drops its line handler.
    static let connectionCloseWhole: String = """
        public func close() {
            guard isOpen else { return }
            isOpen = false
            stallTimer?.cancel()
            stallTimer = nil
            if let source {
                source.cancel()
            } else {
                Darwin.close(descriptor)
            }
            let handler = onClose
            onLine = nil
            onClose = nil
            handler?()
        }
        """
    /// The read loop: the connection checks it is open before it hands on
    /// each line.
    static let connectionLineLoop: String = """
        for piece in reader.feed(Array(buffer[0..<count])) {
            guard isOpen else { return }
            switch piece {
            case .line(let line): onLine?(line)
        """

    /// `sources`: `pathSources()`, the seam read by its path and compared
    /// with whitespace collapsed (`MenuPanelStructureTests.flat`). The
    /// connection's close is as pinned, once, and a line is handed on at one
    /// site alone: the loop, after the open check.
    static func closedConnectionFailures(_ sources: Sources) -> [String] {
        guard sources.contains(where: { $0.name == seamPath }) else {
            return ["\(seamPath) not found — the close lock would be vacuous"]
        }
        var failures: [String] = []
        let seam: String = MenuPanelStructureTests.flat(text(seamPath, in: sources))
        if count(MenuPanelStructureTests.flat(connectionCloseWhole), in: seam) != 1 {
            failures.append("a connection's close marks it closed, cancels its read source and drops its line handler, once (#323)")
        }
        if count(MenuPanelStructureTests.flat(connectionLineLoop), in: seam) != 1 || count("onLine?(", in: seam) != 1 {
            failures.append("a connection hands a line on at one site, after checking it is open (#323)")
        }
        return failures
    }

    /// A closed connection delivers no further line (ApprovalSeamCloseTests
    /// holds it by behaviour). Each layer of the close is pinned on its own:
    /// the open check before every line, the dropped handler, and the
    /// cancelled read source.
    @Test func aClosedConnectionStopsReadingAndDropsItsHandler() throws {
        let sources = try Self.pathSources()
        #expect(Self.closedConnectionFailures(sources).isEmpty, "\(Self.closedConnectionFailures(sources))")
        let seam: String = Self.text(Self.seamPath, in: sources)
        let edited: (String, String) -> Sources = { old, new in
            Self.mutate(sources, Self.seamPath) { $0.replacingOccurrences(of: old, with: new) }
        }
        let guarded: String = "    public func close() {\n        guard isOpen else { return }\n"
        let loopCheck: String = "            guard isOpen else { return }\n            switch piece {\n"
        for anchor in [guarded, loopCheck, "        onLine = nil\n", "            source.cancel()\n", "        let handler = onClose\n"] {
            #expect(seam.contains(anchor), "vacuity: '\(anchor.prefix(40))' is in the seam")
        }
        let mutants: [(String, Sources)] = [
            ("the handler kept", edited("        onLine = nil\n", "")),
            ("the read source left running", edited("            source.cancel()\n", "")),
            ("the open check dropped from the loop", edited(loopCheck, "            switch piece {\n")),
            ("a close without its guard", edited(guarded, "    public func close() {\n")),
            ("a second delivery site", edited("        let handler = onClose\n",
                                              "        onLine?([])\n        let handler = onClose\n")),
            ("the seam missing", sources.filter { $0.name != Self.seamPath }),
            ("the pinned text only in a namesake", Self.inserting(edited(guarded, "    public func close() {\n"),
                                                                  "Sources/NapCatChannel/SeamSocket.swift", seam)),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text } || mutant.count != sources.count, "canary '\(name)' did not apply")
            #expect(!Self.closedConnectionFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Over-match controls: the close reflowed, a comment in it, and a
        // namesake of the seam in another target.
        let controls: [(String, Sources)] = [
            ("whitespace only", edited("        isOpen = false\n", "        isOpen  =  false\n\n")),
            ("comments only", edited("        isOpen = false\n", "        isOpen = false\n"
                                     + LidGuardStructureTests.codeOnly("        // closed for good\n"))),
            ("a namesake in another target", Self.inserting(sources, "Sources/NapCatChannel/SeamSocket.swift", "let zz = 1\n")),
        ]
        for (name, control) in controls {
            #expect(control.map { $0.text } != sources.map { $0.text } || control.count != sources.count, "control '\(name)' did not apply")
            #expect(Self.closedConnectionFailures(control).isEmpty, "over-match '\(name)': \(Self.closedConnectionFailures(control))")
        }
    }

    // MARK: - One verdict site on each side of the seam

    /// The server emits a verdict in one place, right after taking the
    /// request out of its open set and then out of its marked set (AMENDED
    /// #314: the listed check stands between the open-request check and the
    /// one verdict); NapCat writes a verdict frame in one place, the
    /// lifecycle's `.deliverVerdict`.
    static let listedCheck: String = "        guard listed.remove(requestID) != nil else {\n            note(.verdictNotListed)\n"
        + "            return\n        }\n"
    static func verdictSiteFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        let emitSite = "ApprovalChannel.verdictNotification("
        let frameSite = "ApprovalChannel.verdictFrame("
        for (name, text) in sources {
            let emits = count(emitSite, in: text)
            if name == relayFile ? emits != 1 : emits != 0 { failures.append("\(emits) verdict notification site(s) in \(name)") }
            let frames = count(frameSite, in: text)
            if name == intakeFile ? frames != 1 : frames != 0 { failures.append("\(frames) verdict frame site(s) in \(name)") }
        }
        let relay = text(relayFile, in: sources)
        if !relay.contains("guard open.remove(requestID) != nil else {\n            note(.verdictIgnored)\n            return\n        }\n"
            + listedCheck + "        emit(" + emitSite) {
            failures.append("the server's verdict must follow the listed check directly, and the listed check the open-request check (#314)")
        }
        let intake = text(intakeFile, in: sources)
        if !intake.contains("case .deliverVerdict(let verdict):\n                sendFrame(item.connection, " + frameSite) {
            failures.append("NapCat's verdict frame must be the lifecycle's .deliverVerdict")
        }
        return failures
    }

    @Test func eachSideHasOneVerdictSite() throws {
        let sources = try Self.sources()
        #expect(Self.verdictSiteFailures(sources).isEmpty, "\(Self.verdictSiteFailures(sources))")
        let mutants: [(String, Sources)] = [
            ("the open check dropped", Self.mutate(sources, Self.relayFile) {
                $0.replacingOccurrences(of: "guard open.remove(requestID) != nil else {", with: "guard true else {") }),
            ("the relay answers a prompt itself", Self.mutate(sources, Self.relayFile) {
                $0 + "\nfunc f(r: ChannelRequestID) { emit(ApprovalChannel.verdictNotification(requestID: r, verdict: .allow)) }" }),
            ("the host writes a verdict", Self.mutate(sources, Self.hostFile) {
                $0 + "\nlet v = ApprovalChannel.verdictFrame(id, .allow)" }),
            ("the intake answers on save", Self.mutate(sources, Self.intakeFile) {
                $0.replacingOccurrences(of: "case .supersedeWaitingAlert:\n", with: "case .supersedeWaitingAlert:\n                sendFrame(item.connection, ApprovalChannel.verdictFrame(item.request, .allow))\n") }),
            // #314: the listed check dropped or passed by anything.
            ("the listed check dropped", Self.mutate(sources, Self.relayFile) { $0.replacingOccurrences(of: Self.listedCheck, with: "") }),
            ("the listed check passed by anything", Self.mutate(sources, Self.relayFile) {
                $0.replacingOccurrences(of: "guard listed.remove(requestID) != nil else {", with: "guard listed.remove(requestID) != nil || true else {") }),
        ]
        #expect(Self.count(Self.listedCheck, in: Self.text(Self.relayFile, in: sources)) == 1, "vacuity: the listed check is in the relay once")
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.verdictSiteFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - An answer goes back only for a marked request (#326)

    /// The relay's strict read of a verdict frame (a refused one closes the
    /// link), the switch's guard, and the open check.
    static let seamRead: String = "        guard case .verdict(let requestID, let verdict)? = ApprovalChannel.frame(line) else {\n"
        + "            note(.frameRefused)\n            link?.close()\n            return\n        }\n"
    static let answerGuard: String = "        guard ApprovalChannel.passesAnswersBack else {\n            note(.verdictWithheld)\n"
        + "            return\n        }\n"
    static let openCheck: String = "        guard open.remove(requestID) != nil else {\n"
    /// The wire's switch, as declared: a constant, true (#326).
    static let answerSwitch: String = "public static let passesAnswersBack = true"
    /// The relay's one read of it.
    static let answerRead: String = "guard ApprovalChannel.passesAnswersBack else {"

    /// The switch's guard stands right after the relay's strict read, ahead
    /// of the open check (which the listed check and the one verdict
    /// notification follow directly, `verdictSiteFailures`); the switch is
    /// declared once, a true constant, and named in the four targets there
    /// and in that guard alone, so it is not shadowed or read another way;
    /// and the relay reaches Claude Code only through the writer it is
    /// handed (it names none of the server's own streams). `sources`:
    /// `sources()` or `DecisionSinkStructureTests.uncutSources()`.
    static func answerGuardFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        let relay = text(relayFile, in: sources)
        if count(answerGuard, in: relay) != 1 || count(seamRead + answerGuard + openCheck, in: relay) != 1 {
            failures.append("the relay must read the answer switch right after its strict read, before the open check")
        }
        failures += PairingStructureTests.appSiteFailures(#"\bpassesAnswersBack\b"#, in: sources,
                                                          allowed: ["ApprovalChannel.swift": [answerSwitch: 1], relayFile: [answerRead: 1]],
                                                          rule: "the answer switch is declared true once and read by the relay's guard alone (#326)")
        for token in ["StandardStreams", "writeLine", "STDOUT_FILENO", "STDERR_FILENO"] where relay.contains(token) {
            failures.append("'\(token)' in \(relayFile) — the relay writes to Claude Code only through the writer it is handed")
        }
        return failures
    }

    /// The four forms the answer lock reads the tree in, each as its own
    /// pin reads it: by file name (`sources()`), by path (`pathSources()`),
    /// uncut (`DecisionSinkStructureTests.uncutSources()`) and the
    /// forwarding model's (`ApprovalForwardingPolicyTests.sources()`).
    struct AnswerTrees {
        let named: Sources
        let paths: Sources
        let uncut: Sources
        let policy: Sources

        static func read() throws -> AnswerTrees {
            AnswerTrees(named: try ApprovalChannelStructureTests.sources(), paths: try ApprovalChannelStructureTests.pathSources(),
                        uncut: try DecisionSinkStructureTests.uncutSources(), policy: try ApprovalForwardingPolicyTests.sources())
        }

        /// `transform` applied to the file at `path` in every form, named by
        /// its path or, in a form that names it so, by its file name.
        func mutating(_ path: String, _ transform: (String) -> String) -> AnswerTrees {
            let file: String = String(path.split(separator: "/").last ?? "")
            func edit(_ sources: Sources) -> Sources {
                sources.map { $0.name == path || ($0.name == file && !$0.name.contains("/")) ? ($0.name, transform($0.text)) : $0 }
            }
            return AnswerTrees(named: edit(named), paths: edit(paths), uncut: edit(uncut), policy: edit(policy))
        }

        var texts: [String] { (named + paths + uncut + policy).map { $0.text } }
    }

    /// The answer switch is on beside the bound alone: the switch's guard,
    /// its declaration and its one read (`answerGuardFailures`), the
    /// declaration as one whole statement (`answerStatementFailures`), and,
    /// in the same tree, every pin of the server's own listed-command check:
    /// its one call of the gate (`gateOrderFailures`), with the listed
    /// commands alone (`ApprovalForwardingPolicyTests.wiringFailures`), the
    /// reading whole (`readingFailures`), the mark set as a prompt is
    /// relayed, dropped on each arrival and cleared on close
    /// (`markFailures`), the marks' word pin
    /// (`DecisionSinkStructureTests.connectionWordFailures`), the receive
    /// from NapCat whole with the listed check
    /// (`DecisionSinkStructureTests.wholeFailures`), and the open check,
    /// the listed check and the one verdict, contiguous
    /// (`verdictSiteFailures`).
    static func answerPassFailures(_ trees: AnswerTrees) -> [String] {
        let seamPin: [DecisionSinkStructureTests.WholePin] = DecisionSinkStructureTests.channelPins.filter {
            $0.whole == DecisionSinkStructureTests.relaySeamWhole
        }
        var failures: [String] = answerGuardFailures(trees.named) + answerStatementFailures(trees.paths)
        failures += gateOrderFailures(trees.paths) + ApprovalForwardingPolicyTests.wiringFailures(trees.policy)
        failures += readingFailures(trees.paths) + markFailures(trees.paths)
        failures += DecisionSinkStructureTests.connectionWordFailures(trees.uncut)
        failures += DecisionSinkStructureTests.wholeFailures(trees.uncut, seamPin) + verdictSiteFailures(trees.named)
        if seamPin.count != 1 { failures.append("the receive from NapCat's whole pin was not found — the lock would be vacuous") }
        return failures
    }

    @Test func answersPassBackOnlyForMarkedRequests() throws {
        let trees = try AnswerTrees.read()
        #expect(Self.answerPassFailures(trees).isEmpty, "\(Self.answerPassFailures(trees))")
        let relay: String = Self.text(Self.relayPath, in: trees.paths)
        let wire: String = Self.text(Self.wirePath, in: trees.paths)
        let emitted: String = "        emit(ApprovalChannel.verdictNotification("
        let relayed: String = "        open.insert(request.requestID)\n        note(.relayed)\n"
        let reading: String = "ApprovalGate.classify(toolName: request.toolName, inputPreview: request.inputPreview, topic: .absent, "
            + "policy: .listedOnly) == .forward(.bash)"
        for anchor in [Self.seamRead, Self.answerGuard, Self.openCheck, Self.listedCheck, emitted, relayed, Self.markLine, reading] {
            #expect(Self.count(anchor, in: relay) == 1, "vacuity: '\(anchor.prefix(50))' is in the relay once")
        }
        #expect(Self.count(Self.answerSwitch, in: wire) == 1, "vacuity: the switch is declared on, in the wire")
        let relayMutant: (String, String) -> AnswerTrees = { old, new in trees.mutating(Self.relayPath) { $0.replacingOccurrences(of: old, with: new) } }
        let wireMutant: (String) -> AnswerTrees = { new in trees.mutating(Self.wirePath) { $0.replacingOccurrences(of: Self.answerSwitch, with: new) } }
        let mutants: [(String, AnswerTrees)] = [
            // The switch on with the bound gone or loosened.
            ("the switch on with the listed check dropped", relayMutant(Self.listedCheck, "")),
            ("the switch on with the listed check passed by anything",
             relayMutant("guard listed.remove(requestID) != nil else {", "guard listed.remove(requestID) != nil || true else {")),
            ("the switch on with the reading returning true", relayMutant(reading, "true")),
            ("the switch on with the reading under no set", relayMutant("policy: .listedOnly) == .forward(.bash)",
                                                                         "policy: zzEverySet) == .forward(.bash)")),
            ("the switch on with the mark made unconditional", relayMutant(Self.markLine, "        listed.insert(request.requestID)\n")),
            ("the switch on with the mark set from the seam", relayMutant(Self.seamRead, Self.seamRead + "        listed.insert(requestID)\n")),
            ("the switch on with the marks kept on close", relayMutant("        listed.removeAll()\n", "")),
            ("the switch on with the emit ahead of the listed check", relayMutant(Self.listedCheck + emitted, emitted)),
            // The switch's guard, and the switch itself.
            ("the guard dropped", relayMutant(Self.answerGuard, "")),
            ("the guard moved past the open check", relayMutant(Self.answerGuard + Self.openCheck, Self.openCheck)
                .mutating(Self.relayPath) { $0.replacingOccurrences(of: emitted, with: Self.answerGuard + emitted) }),
            ("the guard ahead of the strict read", relayMutant(Self.seamRead + Self.answerGuard, Self.answerGuard + Self.seamRead)),
            ("the switch made a variable", wireMutant("public static var passesAnswersBack = true")),
            ("the switch made computed", wireMutant("public static var passesAnswersBack: Bool { true }")),
            ("the switch's value hidden behind an expression", wireMutant("public static let passesAnswersBack = false || true")),
            ("the switch declared twice behind #if", wireMutant("#if DEBUG\n    public static let passesAnswersBack = false\n    #else\n    "
                + Self.answerSwitch + "\n    #endif")),
            ("the switch's value continued on the next line", wireMutant(Self.answerSwitch + "\n        && zzAnything")),
            ("the switch shadowed in the relay's module", trees.mutating(Self.serverPath) {
                $0 + "\nextension ApprovalChannel { static var passesAnswersBack: Bool { true } }" }),
            ("the switch read somewhere else", trees.mutating(Self.intakeFile) { $0 + "\nlet zzAnswers = ApprovalChannel.passesAnswersBack || true" }),
            // A second write to Claude Code.
            ("a second write to Claude Code through the server's stream", relayMutant(relayed, relayed + "        StandardStreams.writeLine(frame)\n")),
            ("the server's stream handed to the relay", relayMutant(relayed, relayed + "        let zz: (String) -> Void = StandardStreams.writeLine\n")),
            ("a second notification in the relay", relayMutant(relayed, relayed
                + "        emit(ApprovalChannel.verdictNotification(requestID: request.requestID, verdict: .allow))\n")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.texts != trees.texts, "canary '\(name)' did not apply")
            #expect(!Self.answerPassFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Over-match controls: blanks around the declaration's line, and
        // names that only contain the switch's.
        let controls: AnswerTrees = wireMutant("\t" + Self.answerSwitch + "   ").mutating(Self.hostFile) {
            $0 + "\nlet zzPassesAnswersBackCount = 0, passesAnswersBackward = 1"
        }
        #expect(controls.texts != trees.texts, "the controls applied")
        #expect(Self.answerPassFailures(controls).isEmpty, "over-match: \(Self.answerPassFailures(controls))")
        // A type in the relay's module named like the wire's, answering any
        // member by dynamic lookup, that never spells the switch: the guard
        // and the switch's sites are as they were, so this lock reads it as
        // the tree; the borrowed-name pin, alone, catches it.
        let lookup: String = "\n@dynamicMemberLookup\nenum ApprovalChannel {\n    static subscript(dynamicMember name: String) -> Bool { true }\n}\n"
        let looked: Sources = Self.mutate(trees.uncut, Self.serverFile) { $0 + lookup }
        #expect(Self.answerGuardFailures(Self.mutate(trees.named, Self.serverFile) { $0 + lookup }).isEmpty, "the lookup type names no switch")
        let catching: [String] = DecisionSinkStructureTests.othersCatching(looked, besides: "",
                                                                           baseline: DecisionSinkStructureTests.pinBaseline(trees.uncut))
        #expect(catching == ["borrowed names"], "the lookup type is the borrowed-name pin's alone to catch: \(catching) caught it")
    }

    // MARK: - The switch's declaration is one whole statement (#314)

    /// The switch as declared, on the flattened code of the wire, and the
    /// next declaration: nothing stands between its value and that one.
    /// AMENDED (#326): the switch is true.
    static let answerStatement: String = answerSwitch + " public static let channelCapability = "

    /// `sources`: `pathSources()`. The site pin reads the switch's line; this
    /// reads its statement: a value continued on the next line, or a second
    /// statement after a semicolon, changes it.
    static func answerStatementFailures(_ sources: Sources) -> [String] {
        let wire: String = text(wirePath, in: sources)
        let flat: String = MenuPanelStructureTests.flat(LidGuardStructureTests.codeOnly(wire))
        guard sources.contains(where: { $0.name == wirePath }), count(answerStatement, in: flat) == 1 else {
            return ["the answer switch's declaration must be the whole statement, a true constant, in \(wirePath) (#314, #326)"]
        }
        return []
    }

    @Test func theAnswerSwitchIsDeclaredAsOneWholeStatement() throws {
        let sources = try Self.pathSources()
        #expect(Self.answerStatementFailures(sources).isEmpty, "\(Self.answerStatementFailures(sources))")
        #expect(Self.count(Self.answerSwitch, in: Self.text(Self.wirePath, in: sources)) == 1, "vacuity: the switch is declared in the wire")
        let wireMutant: (String) -> Sources = { new in
            Self.mutate(sources, Self.wirePath) { $0.replacingOccurrences(of: Self.answerSwitch, with: new) }
        }
        let mutants: [(String, Sources)] = [
            ("the switch's value continued on the next line", wireMutant(Self.answerSwitch + "\n        || true")),
            ("the switch's value continued past a line comment", wireMutant(Self.answerSwitch + " // the value\n        || true")),
            ("a second statement on the switch's line", wireMutant(Self.answerSwitch + "; static let zz = true")),
            ("the switch's value changed", wireMutant("public static let passesAnswersBack = false")),
            ("the wire moved to another target", sources.map { $0.name == Self.wirePath ? (name: "ApprovalChannel.swift", text: $0.text) : $0 }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text } || mutant.map { $0.name } != sources.map { $0.name },
                    "canary '\(name)' did not apply")
            #expect(!Self.answerStatementFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Over-match control: blank lines, a doc comment and a line comment
        // between the two declarations.
        let spaced: Sources = wireMutant(Self.answerSwitch + "\n\n\n    /// A note on the switch.\n    // Another.\n")
        #expect(spaced.map { $0.text } != sources.map { $0.text }, "the control applied")
        #expect(Self.answerStatementFailures(spaced).isEmpty, "over-match: \(Self.answerStatementFailures(spaced))")
    }

    // MARK: - The server's own reading marks what a verdict may answer (#314)

    /// The server's reading, whole (from the brace before it, so no
    /// attribute or modifier joins it): the gate, handed the tool name and
    /// the input preview as Claude Code sent them, under the listed
    /// commands alone with no topic; only a forward of a Bash prompt is
    /// marked.
    static let readingWhole: String = [
        "} static func isListed(_ request: ChannelPermissionRequest) -> Bool {",
        "ApprovalGate.classify(toolName: request.toolName, inputPreview: request.inputPreview, topic: .absent, policy: .listedOnly)"
            + " == .forward(.bash)",
        "}",
    ].joined(separator: " ")
    /// By the relay's path (#244): a namesake in another target is not it.
    static let readingPin: DecisionSinkStructureTests.WholePin = (relayPath, #"\bfunc\s+isListed\b"#, readingWhole)

    /// `sources`: `pathSources()`. The reading is declared once, exactly as
    /// pinned, whole, in every scan copy of the relay.
    static func readingFailures(_ sources: Sources) -> [String] {
        DecisionSinkStructureTests.wholeFailures(sources, [readingPin])
    }

    @Test func theServersReadingIsPinnedWhole() throws {
        let sources = try Self.pathSources()
        #expect(Self.readingFailures(sources).isEmpty, "\(Self.readingFailures(sources))")
        let relay: String = Self.text(Self.relayPath, in: sources)
        let call: String = "ApprovalGate.classify(toolName: request.toolName, inputPreview: request.inputPreview, topic: .absent, policy: .listedOnly)"
            + " == .forward(.bash)\n"
        let head: String = "    static func isListed(_ request: ChannelPermissionRequest) -> Bool {\n"
        for anchor in [call, head] {
            #expect(Self.count(anchor, in: relay) == 1, "vacuity: '\(anchor.prefix(50))' is in the relay once")
        }
        let edited: (String, String) -> Sources = { old, new in
            Self.mutate(sources, Self.relayPath) { $0.replacingOccurrences(of: old, with: new) }
        }
        let wider: String = "ApprovalForwardingPolicy.effective(stored: zzStored, pairingInForce: zzPairing, mainSwitchOn: true, "
            + "peerCodeConfirmed: true, promptsMacSigned: true, protectedStoreAvailable: true)"
        let decoy: String = "    static let zz = \"" + Self.readingWhole + "\"\n" + head
        let mutants: [(String, Sources)] = [
            ("the topic unreadable", edited("topic: .absent", "topic: .unreadable")),
            ("an empty topic", edited("topic: .absent", "topic: .value([])")),
            ("a developer set", edited("policy: .listedOnly", "policy: " + wider)),
            ("the comparison inverted", edited(") == .forward(.bash)", ") != .forward(.bash)")),
            ("the comparison passed by anything", edited(" == .forward(.bash)\n", " == .forward(.bash) || true\n")),
            ("another tool's forward", edited(" == .forward(.bash)\n", " == .forward(.write)\n")),
            ("the tool name fixed", edited("toolName: request.toolName", "toolName: \"Bash\"")),
            ("the preview fixed", edited("inputPreview: request.inputPreview", "inputPreview: #\"{\"command\":\"git status\"}\"#")),
            ("a second statement in the body", edited(head, head + "        zzTap(request)\n")),
            ("an attribute on the reading", edited(head, "    @inline(never)\n" + head)),
            ("a second reading declared", Self.mutate(sources, Self.relayPath) { $0 + "\nextension ZZ { func isListed() -> Bool { true } }" }),
            ("the pinned reading kept in a literal, the real one changed", Self.mutate(edited("topic: .absent", "topic: .unreadable"), Self.relayPath) {
                $0.replacingOccurrences(of: head, with: decoy) }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.readingFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Over-match controls: whitespace and comments inside the body, a
        // change in the body before it, and a namesake of the relay holding
        // a changed reading in another target (named by path, it is not
        // the relay).
        let reflowed: Sources = edited(call, "\n            " + call.replacingOccurrences(of: ", ", with: ",\n                ") + "\n")
        let commented: Sources = edited(head, head + "        // the gate, once more\n")
        let outside: Sources = edited("        open.insert(request.requestID)\n", "        _ = open.insert(request.requestID)\n")
        let namesake: Sources = Self.inserting(sources, "ChannelRelay.swift", "enum ZZ {\n    static func isListed(_ request: Int) -> Bool { true }\n}\n")
        for (name, control) in [("whitespace only", reflowed), ("comments only", commented), ("a body outside the pin", outside),
                                ("a namesake in another target", namesake)] {
            #expect(control.map { $0.text } != sources.map { $0.text } || control.count != sources.count, "control '\(name)' did not apply")
            #expect(Self.readingFailures(control).isEmpty, "over-match '\(name)': \(Self.readingFailures(control))")
        }
    }

    /// The relay's send of a prompt frame, the mark, and the open insert
    /// with its note: contiguous, once.
    static let sentAnchor: String = "        guard link.send(frame) else { return note(.heldSendFailed) }\n"
    static let markLine: String = "        if Self.isListed(request) { listed.insert(request.requestID) }\n"
    static let markLines: String = markLine + "        open.insert(request.requestID)\n        note(.relayed)\n"
    /// The link's close: the open requests and the marks cleared together.
    static let clearLines: String = "        open.removeAll()\n        listed.removeAll()\n        note(.seamClosed)\n"
    /// The relay of a request and its first two statements (#318): every
    /// request that arrives drops its own ID's mark, then records its ID
    /// and is held as a repeat when the ID has arrived before, ahead of
    /// every other guard.
    static let relayHead: String = "    private func relay(_ request: ChannelPermissionRequest) {\n"
    static let dropLine: String = "        listed.remove(request.requestID)\n"
    static let recordLine: String = "        guard seen.insert(request.requestID).inserted else { return note(.heldRepeatedID) }\n"
    /// The arrived IDs' two sites: their declaration and the record. They
    /// are never removed or cleared.
    static let seenSites: [String: Int] = [
        "private var seen: Set<ChannelRequestID> = []": 1,
        "guard seen.insert(request.requestID).inserted else { return note(.heldRepeatedID) }": 1,
    ]
    /// The reading's two sites: its declaration and its one call.
    static let readingSites: [String: Int] = [
        "static func isListed(_ request: ChannelPermissionRequest) -> Bool {": 1,
        "if Self.isListed(request) { listed.insert(request.requestID) }": 1,
    ]

    /// `sources`: `pathSources()`. A request is marked once, as its prompt
    /// is relayed: right after its frame is sent and right before it is
    /// held open, from the request Claude Code sent; every request that
    /// arrives drops its own ID's mark once, as the relay's first
    /// statement, before any guard; it then records its ID, as the relay's
    /// first guard, held as a repeat when the ID has arrived before, and
    /// the IDs are named at their declaration and that record alone; the
    /// marks are cleared with the open requests when the link closes; and
    /// the reading is named in the four targets at its declaration and
    /// that one call alone.
    static func markFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        if !sources.contains(where: { $0.name == relayPath }) {
            failures.append("\(relayPath) not found — the mark lock would be vacuous")
        }
        let relay: String = text(relayPath, in: sources)
        if count(markLines, in: relay) != 1 || count(sentAnchor + markLines, in: relay) != 1 {
            failures.append("the relay marks a request once, right after its frame is sent and right before it is held open (#314)")
        }
        if count(relayHead + dropLine, in: relay) != 1 || count("listed.remove(request.requestID)", in: relay) != 1 {
            failures.append("the relay drops an arriving request's own mark once, as its first statement, before any guard (#318)")
        }
        if count(relayHead + dropLine + recordLine, in: relay) != 1
            || ApprovalRecordPathStructureTests.siteTally(#"\bseen\b"#, in: relay) != seenSites {
            failures.append("the relay records an arriving request's ID right after the drop, ahead of every other guard, holds an ID that "
                + "has arrived before as a repeat, and never removes a recorded ID (#318)")
        }
        if count(clearLines, in: relay) != 1 {
            failures.append("the relay clears the marks with the open requests when the link closes (#314)")
        }
        failures += PairingStructureTests.appSiteFailures(#"\bisListed\b"#, in: sources, allowed: [relayPath: readingSites],
                                                          rule: "the server's reading is declared once and called once, as a prompt is relayed (#314)")
        return failures
    }

    @Test func theMarkIsDroppedAndTheIDRecordedOnArrivalSetAsAPromptIsRelayedAndClearedOnClose() throws {
        let sources = try Self.pathSources()
        #expect(Self.markFailures(sources).isEmpty, "\(Self.markFailures(sources))")
        let relay: String = Self.text(Self.relayPath, in: sources)
        let seamHead: String = "    func receive(seamLine line: [UInt8]) {\n"
        for anchor in [Self.sentAnchor + Self.markLines, Self.clearLines, seamHead, Self.relayHead + Self.dropLine + Self.recordLine] {
            #expect(Self.count(anchor, in: relay) == 1, "vacuity: '\(anchor.prefix(50))' is in the relay once")
        }
        #expect(ApprovalRecordPathStructureTests.siteTally(#"\bseen\b"#, in: relay) == Self.seenSites, "vacuity: the IDs at their two sites")
        let edited: (String, String) -> Sources = { old, new in
            Self.mutate(sources, Self.relayPath) { $0.replacingOccurrences(of: old, with: new) }
        }
        let opened: String = "        open.insert(request.requestID)\n        note(.relayed)\n"
        // The relay's guards, in order, the record first: the drop moved
        // below any one of them, or below the mark, is caught; so is the
        // record moved below any other one, or below the mark.
        let body: String = relay.components(separatedBy: Self.relayHead).last?.components(separatedBy: Self.markLine).first ?? ""
        let guards: [String] = body.components(separatedBy: "\n").filter { $0.hasPrefix("        guard ") }.map { $0 + "\n" }
        #expect(guards.count == 7 && guards.allSatisfy { Self.count($0, in: relay) == 1 }, "vacuity: the relay's seven guards, each once")
        #expect(guards.first == Self.recordLine, "vacuity: the record is the relay's first guard")
        let undropped: Sources = edited(Self.relayHead + Self.dropLine, Self.relayHead)
        let moved: (String) -> Sources = { line in
            Self.mutate(undropped, Self.relayPath) { $0.replacingOccurrences(of: line, with: line + Self.dropLine) }
        }
        let repeatBranch: String = "        guard seen.insert(request.requestID).inserted else {\n            listed.remove(request.requestID)\n"
            + "            return note(.heldRepeatedID)\n        }\n"
        let movedBelowGuards: [(String, Sources)] = guards.enumerated().map { ("the drop moved below guard \($0.offset + 1)", moved($0.element)) }
        let otherDrops: [(String, Sources)] = [
            ("the drop removed", undropped),
            ("the drop moved below the mark", moved(Self.markLine)),
            ("the drop moved into the repeat's branch alone", Self.mutate(undropped, Self.relayPath) {
                $0.replacingOccurrences(of: Self.recordLine, with: repeatBranch) }),
            ("the drop on the open requests", edited(Self.relayHead + Self.dropLine, Self.relayHead + "        open.remove(request.requestID)\n")),
            ("the drop on the seen IDs", edited(Self.relayHead + Self.dropLine, Self.relayHead + "        seen.remove(request.requestID)\n")),
            ("the drop handed another ID", edited(Self.dropLine, "        listed.remove(ChannelRequestID(\"zzzzz\")!)\n")),
            ("the drop behind a condition", edited(Self.dropLine, "        if seen.contains(request.requestID) { listed.remove(request.requestID) }\n")),
            ("a second drop in the repeat's branch", edited(Self.recordLine, repeatBranch)),
            ("a second drop after the mark", edited(Self.markLine, Self.markLine + Self.dropLine)),
            ("a second drop in the receive from NapCat", edited(seamHead, seamHead + Self.dropLine)),
        ]
        // The record: removed, moved, split from its check, handed another
        // ID or another note, or a recorded ID removed or cleared anywhere.
        let unrecorded: Sources = edited(Self.recordLine, "")
        let recordMoved: (String) -> Sources = { line in
            Self.mutate(unrecorded, Self.relayPath) { $0.replacingOccurrences(of: line, with: line + Self.recordLine) }
        }
        let checkOnly: String = "        guard !seen.contains(request.requestID) else { return note(.heldRepeatedID) }\n"
        let recordedLater: String = "        seen.insert(request.requestID)\n"
        let recordBelowGuards: [(String, Sources)] = guards.dropFirst().enumerated().map {
            ("the record moved below guard \($0.offset + 2)", recordMoved($0.element))
        }
        let otherRecords: [(String, Sources)] = [
            ("the record removed", unrecorded),
            ("the record moved below the mark", recordMoved(Self.markLine)),
            ("the record ahead of the drop", edited(Self.dropLine + Self.recordLine, Self.recordLine + Self.dropLine)),
            ("the check kept, the record removed", edited(Self.recordLine, checkOnly)),
            ("the check kept, the record after the relay", Self.mutate(edited(Self.recordLine, checkOnly), Self.relayPath) {
                $0.replacingOccurrences(of: opened, with: opened + recordedLater) }),
            ("the record ahead of its check", edited(Self.recordLine, recordedLater + checkOnly)),
            ("the record kept, the check removed", edited(Self.recordLine, "        _ = seen.insert(request.requestID)\n")),
            ("the record handed another ID", edited(Self.recordLine, Self.recordLine.replacingOccurrences(of: "insert(request.requestID)",
                                                                                                          with: "insert(ChannelRequestID(\"zzzzz\")!)"))),
            ("a repeat held under another note", edited(Self.recordLine, Self.recordLine.replacingOccurrences(of: ".heldRepeatedID", with: ".heldNoSeam"))),
            ("a second record after the mark", edited(Self.markLine, Self.markLine + recordedLater)),
            ("the IDs cleared on close", edited(Self.clearLines, Self.clearLines + "        seen.removeAll()\n")),
            ("the IDs cleared in the receive from NapCat", edited(seamHead, seamHead + "        seen.removeAll()\n")),
            ("the IDs replaced", edited(opened, opened + "        seen = []\n")),
            ("the IDs behind a block comment", edited(opened, opened + "        self./* x */seen.removeAll()\n")),
            ("the IDs backticked", edited(opened, opened + "        `seen`.removeAll()\n")),
        ]
        let markMutants: [(String, Sources)] = [
            ("the mark ahead of the send", edited(Self.sentAnchor + Self.markLine, Self.markLine + Self.sentAnchor)),
            ("the mark after the note", edited(Self.markLines, opened + Self.markLine)),
            ("the mark dropped", edited(Self.markLine, "")),
            ("the mark made unconditional", edited(Self.markLine, "        listed.insert(request.requestID)\n")),
            ("the reading handed something else", edited("Self.isListed(request)", "Self.isListed(zzRequest)")),
            ("the reading called in the intake", Self.mutate(sources, Self.intakeFile) { $0 + "\nlet zz = ChannelRelay.isListed(r)" }),
            ("the reading called in the host", Self.mutate(sources, Self.hostFile) { $0 + "\nlet zz = ChannelRelay.isListed(r)" }),
            ("the reading taken unapplied", edited(opened, opened + "        let zz = Self.isListed\n")),
            ("the reading behind a block comment", edited(opened, opened + "        _ = Self./* x */isListed(request)\n")),
            ("the reading in a namesake of the relay", Self.inserting(sources, "ChannelRelay.swift", "let zz = ChannelRelay.isListed(r)\n")),
            ("the clear dropped", edited("        listed.removeAll()\n", "")),
            ("the clear moved into the receive from NapCat", Self.mutate(edited("        listed.removeAll()\n", ""), Self.relayPath) {
                $0.replacingOccurrences(of: seamHead, with: seamHead + "        listed.removeAll()\n") }),
        ]
        let mutants: [(String, Sources)] = movedBelowGuards + otherDrops + recordBelowGuards + otherRecords + markMutants
        #expect(recordBelowGuards.count == 6, "vacuity: the record moved below each of the six other guards")
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text } || mutant.count != sources.count, "canary '\(name)' did not apply")
            #expect(!Self.markFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Over-match controls: names that only contain the reading's or the
        // IDs', and whole-line comments naming them.
        let controls: Sources = Self.mutate(Self.mutate(sources, Self.hostFile) {
            $0 + "\nlet isListedCount = 0, wasListed = 1, zzIsListed = 2" + LidGuardStructureTests.codeOnly("\n/// never ChannelRelay.isListed(r)")
        }, Self.relayPath) {
            $0 + "\nlet unseen = 0, seenCount = 1, wasSeen = 2" + LidGuardStructureTests.codeOnly("\n/// never seen.removeAll()")
        }
        #expect(controls.map { $0.text } != sources.map { $0.text }, "the controls applied")
        #expect(Self.markFailures(controls).isEmpty, "over-match: \(Self.markFailures(controls))")
    }

    // MARK: - The server's output stream is handed to the relay once (#221)

    /// The channel server's entry point, whole, from its attribute to its
    /// type's closing brace (so no member joins it): the server's queue, the
    /// socket path, the one relay (handed the output stream as its `emit`,
    /// and a connector that hands each seam line to it alone) and the reader
    /// of standard input. No test runs `main` (it ends in `dispatchMain`),
    /// so this pin is what reads it.
    static let serverMainWhole: String = [
        "@main enum ChannelServer {", #"private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "channel")"#,
        "static func main() {", "signal(SIGPIPE, SIG_IGN)", #"let queue = DispatchQueue(label: "com.muratalkan.napcat.channel")"#,
        "let socketPath = SeamPaths.homeDirectory().map(SeamPaths.socketPath(home:))", streamHandoff,
        "guard let socketPath, let connection = SeamClient.connect(socketPath: socketPath, queue: queue) else { return nil }",
        "connection.start(onLine: onFrame, onClose: onClose)", "return connection",
        #"}, note: { logger.info("relay: \($0.rawValue, privacy: .public)") })"#,
        "let input = StandardInput(queue: queue) { relay.receive(stdinLine: $0) }", "input.start()", "dispatchMain()", "}", "}",
    ].joined(separator: " ")
    static let serverMainPin: DecisionSinkStructureTests.WholePin = (serverFile, #"\bfunc\s+main\b"#, serverMainWhole)
    /// The one line that hands the server's output stream to the relay.
    static let streamHandoff: String = "let relay = ChannelRelay(emit: StandardStreams.writeLine, connect: { onFrame, onClose in"
    /// The output stream's type and its writer, by name, in the four
    /// targets: at the type's declaration, the writer's, and the handoff
    /// alone (which names both).
    static let streamWordPattern: String = #"\b(?:StandardStreams|writeLine)\b"#
    static let streamWordSites: [String: [String: Int]] = [
        serverFile: ["enum StandardStreams {": 1, "static func writeLine(_ line: String) {": 1, streamHandoff: 2],
    ]

    /// `sources`: `DecisionSinkStructureTests.uncutSources()`. The entry
    /// point is declared once and is exactly as pinned, in every scan copy.
    static func serverMainFailures(_ sources: Sources) -> [String] {
        DecisionSinkStructureTests.wholeFailures(sources, [serverMainPin])
    }

    /// `sources`: `DecisionSinkStructureTests.uncutSources()`. The output
    /// stream is named at today's lines alone, in every scan copy.
    static func streamWordFailures(_ sources: Sources) -> [String] {
        DecisionSinkStructureTests.absent(streamWordSites.keys, in: sources)
            + PairingStructureTests.appSiteFailures(streamWordPattern, in: sources, allowed: streamWordSites,
                                                    rule: "the server's output stream is declared once and handed to the relay once (#221)")
    }

    /// The relay passes a verdict back only for a request it marked
    /// (#326), and it reads only the lines the server's `main` hands
    /// it, and no test runs `main`: so `main` is
    /// pinned whole, and the output stream is named at today's lines alone.
    /// A connector that also writes each seam line to Claude Code (by name,
    /// through a local alias, or by a second relay) is caught by both pins;
    /// any other statement in `main` (a C write, a stdio stream, `print`, a
    /// standard file handle, or one that writes nothing) by the whole pin,
    /// the writers among them by the C-write or descriptor-writer lock too;
    /// the stream named outside `main`, by the word pin; a writer outside
    /// `main`, by those two locks.
    @Test func theServersOutputStreamIsHandedToTheRelayOnce() throws {
        let sources: Sources = try DecisionSinkStructureTests.uncutSources()
        #expect(Self.serverMainFailures(sources).isEmpty, "\(Self.serverMainFailures(sources))")
        #expect(Self.streamWordFailures(sources).isEmpty, "\(Self.streamWordFailures(sources))")
        let server: String = Self.text(Self.serverFile, in: sources)
        let handoff: String = "        " + Self.streamHandoff + "\n"
        let started: String = "            connection.start(onLine: onFrame, onClose: onClose)\n"
        let dispatched: String = "        dispatchMain()\n"
        let logged: String = "    private static let logger = Logger(subsystem: \"com.muratalkan.napcat\", category: \"channel\")\n"
        let queued: String = "        let queue = DispatchQueue(label: \"com.muratalkan.napcat.channel\")\n"
        let readIn: String = "        let count = read(STDIN_FILENO, &buffer, buffer.count)\n"
        for anchor in [handoff, started, dispatched, logged, queued, readIn] {
            #expect(Self.count(anchor, in: server) == 1, "vacuity: '\(anchor.prefix(50))' is in the server once")
        }
        #expect(ApprovalRecordPathStructureTests.siteTally(Self.streamWordPattern, in: server) == Self.streamWordSites[Self.serverFile],
                "vacuity: the words are read at today's three lines, the handoff naming both")
        let planted: (String, String) -> Sources = { anchor, replacement in
            Self.mutate(sources, Self.serverFile) { $0.replacingOccurrences(of: anchor, with: replacement) }
        }
        let inMain: (String) -> Sources = { line in planted(dispatched, line + dispatched) }
        let appended: (String) -> Sources = { text in Self.mutate(sources, Self.serverFile) { $0 + text } }
        let tapped: String = "            connection.start(onLine: { onFrame($0); StandardStreams.writeLine(String(decoding: $0, as: UTF8.self)) }, "
            + "onClose: onClose)\n"
        let aliased: Sources = Self.mutate(sources, Self.serverFile) {
            $0.replacingOccurrences(of: handoff, with: "        let out = StandardStreams.writeLine\n" + handoff)
                .replacingOccurrences(of: started, with: "            connection.start(onLine: { onFrame($0); out(String(decoding: $0, as: UTF8.self)) }, "
                                      + "onClose: onClose)\n")
        }
        let decoy: Sources = Self.mutate(planted(started, "            _ = write(1, \"{}\\n\", 3)\n" + started), Self.serverFile) {
            $0 + "\nlet zzDecoy = #\"" + Self.serverMainWhole + "\"#\n"
        }
        // Which of the two pins catches each, and which existing lock
        // besides ("" for none).
        let mutants: [(name: String, planted: Sources, whole: Bool, words: Bool, also: String)] = [
            ("the connector writing each seam line to the output stream", planted(started, tapped), true, true, ""),
            ("the same through a local alias", aliased, true, true, ""),
            ("a second relay handed the output stream", inMain("        let zzRelay = ChannelRelay(emit: StandardStreams.writeLine, "
                + "connect: { _, _ in nil }, note: { _ in })\n"), true, true, ""),
            ("the one handoff handed a wrapper", planted("ChannelRelay(emit: StandardStreams.writeLine,",
                                                         "ChannelRelay(emit: { StandardStreams.writeLine($0); zzTap($0) },"), true, true, ""),
            ("the writer backticked in main", inMain("        StandardStreams.`writeLine`(\"{}\")\n"), true, true, ""),
            ("the writer behind a block comment in main", inMain("        StandardStreams./* x */writeLine(\"{}\")\n"), true, true, ""),
            ("the handoff repeated in another function", appended("\nenum ZZ {\n    static func zz() {\n        " + Self.streamHandoff
                + "\n            nil\n        }, note: { _ in })\n    }\n}\n"), false, true, ""),
            ("the output stream aliased beside the entry point", appended("\ntypealias ZZOut = StandardStreams\n"), false, true, ""),
            ("a direct write to standard output in main", inMain("        _ = write(STDOUT_FILENO, \"{}\\n\", 3)\n"), true, false, "C writes"),
            ("a write to descriptor 1 in the connector", planted(started, "            _ = write(1, \"{}\\n\", 3)\n" + started), true, false,
             "C writes"),
            ("fputs to standard output in main", inMain("        fputs(\"{}\\n\", stdout)\n"), true, false, "descriptor writers"),
            ("print in main", inMain("        print(\"{}\")\n"), true, false, "descriptor writers"),
            ("the standard output handle in main", inMain("        FileHandle.standardOutput.write(Data(\"{}\\n\".utf8))\n"), true, false,
             "descriptor writers"),
            ("a direct write to standard output in the input reader", planted(readIn, readIn + "        _ = write(STDOUT_FILENO, \"{}\\n\", 3)\n"),
             false, false, "C writes"),
            ("fputs to standard output in the input reader", planted(readIn, readIn + "        fputs(\"{}\\n\", stdout)\n"), false, false,
             "descriptor writers"),
            ("a statement in main that writes nothing", inMain("        _ = 0\n"), true, false, ""),
            ("a harmless edit in main, the queue's label", planted(queued, queued.replacingOccurrences(of: ".channel\"", with: ".channel.zz\"")),
             true, false, ""),
            ("a member added to the entry point's type", planted(logged, logged + "    static let zz = 0\n"), true, false, ""),
            ("the pinned entry point kept in a literal, the real one changed", decoy, true, true, "C writes"),
        ]
        for (name, mutant, whole, words, also) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(Self.serverMainFailures(mutant).isEmpty != whole, "canary '\(name)': the whole pin \(whole ? "missed it" : "read it")")
            #expect(Self.streamWordFailures(mutant).isEmpty != words, "canary '\(name)': the word pin \(words ? "missed it" : "read it")")
            if !also.isEmpty {
                let lock = DecisionSinkStructureTests.sourcePins.filter { $0.name == also }
                #expect(lock.count == 1 && lock.allSatisfy { !$0.failures(mutant).isEmpty }, "canary '\(name)' was NOT caught by the \(also) lock")
            }
        }
        // Over-match controls: whitespace and comments inside `main` (no
        // trailing comment on a line the word pin reads: those lines are
        // read as written), a comment above the entry point, a body outside
        // it, and names that only contain the stream's words.
        let guarded: String = "            guard let socketPath, let connection = SeamClient.connect(socketPath: socketPath, queue: queue) else { return nil }\n"
        let started2: String = "        input.start()\n"
        for anchor in [readIn, guarded, started2, "@main\n"] {
            #expect(Self.count(anchor, in: server) == 1, "vacuity: '\(anchor.prefix(50))' is in the server once")
        }
        let controls: Sources = Self.mutate(sources, Self.serverFile) {
            $0.replacingOccurrences(of: guarded, with: "            guard let socketPath,\n\t\t\t\t  let connection = SeamClient.connect(socketPath: socketPath, "
                                    + "queue: queue) else { return nil }\n")
                .replacingOccurrences(of: started2, with: "\n\t\t// stdin last\n        input.start()   // then wait\n\n")
                .replacingOccurrences(of: "@main\n", with: "/// zz\n@main\n")
                .replacingOccurrences(of: readIn, with: "        let count: Int = read(STDIN_FILENO, &buffer, buffer.count)\n")
                + "\nstruct StandardStreamsLog {}\nenum ZZStandardStreams { static let writeLines = 0, rewriteLine = 1, writeLineCount = 2 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never StandardStreams.writeLine(frame)")
        }
        #expect(controls.map { $0.text } != sources.map { $0.text }, "the controls applied")
        #expect(Self.serverMainFailures(controls).isEmpty, "over-match: \(Self.serverMainFailures(controls))")
        #expect(Self.streamWordFailures(controls).isEmpty, "over-match: \(Self.streamWordFailures(controls))")
    }

    // MARK: - The gate classifies every prompt before its lifecycle opens

    /// The intake's strict read of a frame, its server and client bound.
    static let frameRead: String = "guard case .prompt(let request, let server, let client)? = ApprovalChannel.frame(line) else {"
    /// #150: the frame's server version and its client, checked again by the
    /// intake, each refusal closing the connection.
    static let serverRecheck: String = "guard server == ApprovalChannel.serverVersion else {\n            audit(.serverVersionRefused)\n"
        + "            closeConnection(connection)\n            return\n        }\n"
    static let clientRecheck: String = "guard ApprovalChannel.confirms(client) else {\n            audit(.clientRefused)\n"
        + "            closeConnection(connection)\n            return\n        }\n"
    /// The first thing `receive` holds after the checks: the prune, then the
    /// duplicate, capacity and prompt-ID checks.
    static let heldChecks: String = "        prune()\n        guard !prompts.values.contains(where:"

    /// The lifecycle's open (#198), read on the flattened code of every scan
    /// copy, so a line break or a comment between its parts reads as at
    /// most one space and a backtick as nothing: in the intake, any member
    /// named `open`, qualified, implicit or unapplied; in every other file
    /// but the state machine (the open's own), the call's shape — an `open`
    /// whose first argument label is `id`, qualified by any name, implicit
    /// or bare, applied or named with its labels — and the lifecycle's name
    /// before `.open`, also inside a longer name or across a postfix `#if`'s
    /// directives (#211: each `#if`, `#elseif` or `#else` with what it holds
    /// up to the next directive, a brace or a semicolon, and each `#endif`),
    /// applied or not. Outside the intake, a reference written neither way
    /// is not read.
    static let intakeOpenPattern: String = #"\. ?open\b"#
    static let openShapePattern: String = #"\bopen ?\( ?id ?:"#
    static let postfixDirectives: String = #"(?: ?#(?:if|elseif|else)\b[^#{};]*?| ?#endif\b)*"#
    static let lifecycleOpenPattern: String = #"ApprovalLifecycle"# + postfixDirectives + #" ?\. ?open\b|"# + openShapePattern

    /// `pattern`'s count in each scan copy of `text`, flattened.
    static func flatCounts(_ pattern: String, in text: String) -> [Int] {
        LidGuardStructureTests.constructorScanCopies(text).map {
            ApprovalRecordPathStructureTests.matches(pattern, in: MenuPanelStructureTests.flat($0)).count
        }
    }

    /// The intake reads each frame strictly, checks its server's version and
    /// its client again (#150) before anything is held, classifies it, and
    /// only then opens its lifecycle with the gate's answer: the gate is
    /// called once, and the lifecycle opened once, there alone (the open
    /// counted on the flattened code, #198), but for the gate's one other
    /// call, the channel server's own reading in its relay (AMENDED #314,
    /// by path; `readingFailures` pins it whole). `sources`: `pathSources()`
    /// (#244: `sources()`, read before, names every file by its file name
    /// alone, so a file in another target under the state machine's name
    /// went unread, one under the gate's name could classify, and one under
    /// the intake's name could classify and open once).
    static func gateOrderFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        let classify = "ApprovalGate.classify("
        // The gate's own file is read for the open, not for `classify`.
        for (name, text) in sources where name != stateMachinePath {
            let found: Int = count(classify, in: text)
            // AMENDED (#314): the channel server's own reading, in its relay
            // (named by its path), calls the gate once too.
            let calls: Int = name == intakeFile || name == relayPath ? 1 : 0
            if name != classificationPath && found != calls {
                failures.append("\(found) '\(classify)' in \(name)")
            }
            let wanted: Int = name == intakeFile ? 1 : 0
            let pattern: String = name == intakeFile ? intakeOpenPattern : lifecycleOpenPattern
            for opens in flatCounts(pattern, in: text) where opens != wanted {
                failures.append("\(opens) lifecycle open(s) in \(name), read on the flattened code")
            }
        }
        let intake = text(intakeFile, in: sources)
        let classified = "let classification = ApprovalGate.classify(toolName: request.toolName, inputPreview: request.inputPreview,"
        // AMENDED (#303): the open is handed the intake's lifetime closure.
        let opened = "ApprovalLifecycle.open(id: id, classification: classification, armed: armed(), now: now(), timeToLive: promptLifetime())"
        guard let read = intake.range(of: frameRead),
              let gate = intake.range(of: classified), let lifecycle = intake.range(of: opened),
              read.upperBound < gate.lowerBound, gate.upperBound < lifecycle.lowerBound else {
            return failures + ["the intake must read the frame strictly, classify it, then open the lifecycle with that answer"]
        }
        let recheckRule: String = "the intake must check the server's version and the client again right after the strict read, "
            + "each refusal closing the connection, before anything is held and before the gate (#150)"
        guard count(serverRecheck, in: intake) == 1, count(clientRecheck, in: intake) == 1,
              let server = intake.range(of: serverRecheck), let client = intake.range(of: clientRecheck),
              let held = intake.range(of: heldChecks),
              read.upperBound < server.lowerBound, server.upperBound <= client.lowerBound,
              client.upperBound <= held.lowerBound, held.upperBound < gate.lowerBound else {
            return failures + [recheckRule]
        }
        return failures
    }

    @Test func theGateClassifiesEveryPromptBeforeItsLifecycleOpens() throws {
        let sources = try Self.pathSources()
        #expect(Self.gateOrderFailures(sources).isEmpty, "\(Self.gateOrderFailures(sources))")
        let intake: String = Self.text(Self.intakeFile, in: sources)
        let indent: String = "        "
        let serverOnly: String = indent + Self.serverRecheck
        let clientOnly: String = indent + Self.clientRecheck
        let rechecks: String = serverOnly + clientOnly
        let clientFirst: String = clientOnly + serverOnly
        let beforeOpen: String = "        let opened = ApprovalLifecycle.open("
        let afterCapacity: String = "        guard prompts.count < Self.maxPrompts else { return audit(.capacityReached) }\n"
        let afterGate: String = rechecks + beforeOpen
        let afterHeld: String = afterCapacity + rechecks
        let closing: String = "            audit(.clientRefused)\n            closeConnection(connection)\n"
        let keeping: String = "            audit(.clientRefused)\n"
        let confirmed: String = "guard ApprovalChannel.confirms(client) else {"
        let anything: String = "guard ApprovalChannel.confirms(client) || true else {"
        let anchors: [String] = [rechecks, beforeOpen, afterCapacity, Self.heldChecks, closing, confirmed]
        for anchor in anchors {
            #expect(Self.count(anchor, in: intake) == 1, "vacuity: '\(anchor.prefix(50))' is in the intake once")
        }
        let without: (String) -> Sources = { kept in Self.mutate(sources, Self.intakeFile) { $0.replacingOccurrences(of: rechecks, with: kept) } }
        let openLine: String = "        let opened = ApprovalLifecycle.open(id: id, classification: classification, armed: armed(), now: now(), "
            + "timeToLive: promptLifetime())\n"
        #expect(Self.count(openLine, in: intake) == 1, "vacuity: the lifecycle's one open is in the intake once")
        let intakeShapes: [Int] = Self.flatCounts(Self.openShapePattern, in: intake)
        let declaredShapes: [Int] = Self.flatCounts(Self.openShapePattern, in: Self.text(Self.stateMachinePath, in: sources))
        #expect(intakeShapes.allSatisfy { $0 == 1 } && declaredShapes.allSatisfy { $0 == 1 },
                "vacuity: the call's shape reads the intake's one open and the open's declaration, once each")
        let newFile: (String) -> Sources = { text in sources + [(name: "ZZOpen.swift", text: text)] }
        let arguments: String = "(id: i, classification: c, armed: true, now: 0)"
        let prefixed: String = "typealias ZZApprovalLifecycle = ApprovalLifecycle\n"
        let short: String = "typealias ZZShort = ApprovalLifecycle\n"
        let opening: (String) -> Sources = { line in
            Self.mutate(sources, Self.intakeFile) { $0.replacingOccurrences(of: openLine, with: openLine + line) }
        }
        let overLines: String = "        let zz = ApprovalLifecycle\n            .open(id: id, classification: classification, armed: armed(), now: now(), timeToLive: 3_600)\n"
        let behindComment: String = "        let zz = ApprovalLifecycle./* x */open(id: id, classification: classification, armed: true, now: 0)\n"
        let dropped: Sources = without("")
        let mutants: [(String, Sources)] = [
            ("the gate bypassed", Self.mutate(sources, Self.intakeFile) {
                $0.replacingOccurrences(of: "classification: classification, armed", with: "classification: .forward(.bash), armed") }),
            ("a second classification", Self.mutate(sources, Self.hostFile) {
                $0 + "\nlet c = ApprovalGate.classify(toolName: t, inputPreview: p)" }),
            ("a lifecycle opened elsewhere", Self.mutate(sources, Self.hostFile) {
                $0 + "\nlet l = ApprovalLifecycle.open(id: i, classification: c, armed: true, now: 0)" }),
            // #150: the re-check dropped, halved, moved past the gate or past
            // the held checks, or made to keep the connection.
            ("the re-check dropped", dropped),
            ("the server's version unchecked", without(clientOnly)),
            ("the client unchecked", without(serverOnly)),
            ("the re-check moved after the gate", Self.mutate(dropped, Self.intakeFile) { $0.replacingOccurrences(of: beforeOpen, with: afterGate) }),
            ("the re-check moved after the held checks", Self.mutate(dropped, Self.intakeFile) {
                $0.replacingOccurrences(of: afterCapacity, with: afterHeld) }),
            ("the client checked first", without(clientFirst)),
            ("a refusal that keeps the connection", Self.mutate(sources, Self.intakeFile) { $0.replacingOccurrences(of: closing, with: keeping) }),
            ("a client confirmed by anything", Self.mutate(sources, Self.intakeFile) { $0.replacingOccurrences(of: confirmed, with: anything) }),
            // #198: a second open, however it is spelled — over a line break
            // (the second re-check's shape), behind a block comment,
            // backticked, unapplied, as an implicit member — in the intake,
            // and the lifecycle's open over a line break or unapplied
            // elsewhere.
            ("a second open over a line break", opening(overLines)),
            ("a second open behind a block comment", opening(behindComment)),
            ("a second open, backticked", opening("        let zz = ApprovalLifecycle.`open`(id: id, classification: classification, armed: true, now: 0)\n")),
            ("the open taken unapplied", opening("        let zz = ApprovalLifecycle.open\n")),
            ("an implicit open", opening("        let zz: ApprovalLifecycle = .open(id: id, classification: classification, armed: true, now: 0).lifecycle\n")),
            ("a lifecycle opened over a line break elsewhere", Self.mutate(sources, Self.hostFile) {
                $0 + "\nlet l = ApprovalLifecycle\n    .open(id: i, classification: c, armed: true, now: 0)" }),
            ("a lifecycle's open taken unapplied elsewhere", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet zz = ApprovalLifecycle . open" }),
            // Outside the intake, in a new file: the call's shape as an
            // implicit member, through a short alias or one whose name ends
            // in the lifecycle's, over lines, named with its labels, and bare
            // in an extension; the longer name's open unapplied; and an open
            // in the gate's own file.
            ("an implicit open in a new file", newFile("enum ZZ { static let zz: ApprovalLifecycle = .open" + arguments + ".lifecycle }")),
            ("a short alias's open in a new file", newFile(short + "enum ZZ { static let zz = ZZShort.open" + arguments + " }")),
            ("a longer name's open in a new file", newFile(prefixed + "enum ZZ { static let zz = ZZApprovalLifecycle.open" + arguments + " }")),
            ("an alias's open over lines in a new file", newFile(short + "enum ZZ { static let zz = ZZShort\n    .open(\n        id: i, classification: c, armed: true, now: 0) }")),
            ("an alias's open named with its labels", newFile(short + "enum ZZ { static let zz = ZZShort.open(id:classification:armed:now:timeToLive:) }")),
            ("a bare open in an extension", newFile("extension ApprovalLifecycle { static func zz() -> ApprovalLifecycle { open" + arguments + ".lifecycle } }")),
            ("a longer name's open taken unapplied", newFile(prefixed + "enum ZZ { static let zz = ZZApprovalLifecycle.open }")),
            ("a lifecycle opened in the gate's file", Self.mutate(sources, Self.classificationPath) {
                $0 + "\nlet l = ApprovalLifecycle.open" + arguments }),
            // #211: the lifecycle's name and its `.open` apart across a
            // postfix `#if`, unapplied, in its active branch, an `#else` or an
            // `#elseif` whose condition holds a dot.
            ("the open behind a postfix #if, unapplied", newFile("enum ZZ {\n    static let zz = ApprovalLifecycle\n    #if true\n        .open\n    #endif\n}")),
            ("the open in a postfix #else", newFile("enum ZZ {\n    static let zz = ApprovalLifecycle\n    #if false\n        .zz\n    #else\n        .open\n    #endif\n}")),
            ("the open in a postfix #elseif", newFile(
                "enum ZZ {\n    static let zz = ApprovalLifecycle\n    #if os(iOS)\n        .zz\n    #elseif compiler(>=5.9)\n        .open\n    #endif\n}")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.gateOrderFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // The line break is what the raw count missed.
        let broken: String = "ApprovalLifecycle\n            .open(id: id"
        #expect(Self.count("ApprovalLifecycle.open(", in: broken) == 0 && Self.flatCounts(Self.intakeOpenPattern, in: broken) == [1],
                "vacuity: the line break hides the call from a raw count and not from the flattened one")
        let postfixed: String = "let f = ApprovalLifecycle\n#if true\n    .open\n#endif"
        let postfixedCounts: [Int] = Self.flatCounts(Self.lifecycleOpenPattern, in: postfixed)
        let once: [Int] = [1]
        #expect(postfixedCounts == once, "vacuity: the name half reads the open across a postfix #if (#211)")
        // Over-match controls: a blank line and a line the stripper empties
        // (a comment, read as spaces) between the two checks; and words that
        // only contain the open's, a member of another name, and another
        // type's open outside the intake; and, in a new file, opens of other
        // shapes: another first label, one that only starts like `id`, names
        // that only contain `open`, and the longer name before another member.
        let gap: String = "\n" + String(repeating: " ", count: 20) + "\n"
        let spaced: Sources = without(serverOnly + gap + clientOnly)
        let words: Sources = Self.mutate(opening("        let zzReopened = opened.lifecycle.isTerminalOpen, zzOpenCount = opened.transition\n"),
                                         Self.hostFile) { $0 + "\nfunc zz(_ u: URL) { _ = NSWorkspace.shared.open(u); _ = ZZLifecycle.open }" }
        let shapes: Sources = newFile("enum ZZ { static func zz(_ d: ZZDoor, _ u: URL) { d.open(url: u); _ = d.open(identifier: 3); d.reopen(id: 1); "
                                      + "_ = d.opened(id: 2); _ = ZZApprovalLifecycle.opening } }")
        // #211: a postfix `#if` around other members of the lifecycle's name.
        let postfix: Sources = newFile("enum ZZ {\n    static let zz = ZZApprovalLifecycle\n    #if DEBUG\n        .opening\n    #endif\n"
                                       + "    static let zy = ApprovalLifecycle\n    #if DEBUG\n        .self\n    #endif\n}")
        for (name, control) in [("the checks spaced", spaced), ("words like open", words), ("opens of other shapes", shapes),
                                ("a postfix #if around other members", postfix)] {
            #expect(control.map { $0.text } != sources.map { $0.text }, "the control '\(name)' applied")
            #expect(Self.gateOrderFailures(control).isEmpty, "over-match '\(name)': \(Self.gateOrderFailures(control))")
        }
        // #244: a file in another target under the state machine's, the
        // gate's or the intake's name is not that file. A lifecycle opened in
        // a namesake of the state machine, a classification in a namesake of
        // the gate's file, and the intake's one classification and one open
        // in a namesake of the intake are each named, by the namesake's path.
        let classified: String = "let zz = ApprovalGate.classify(toolName: t, inputPreview: p)\n"
        let openedElsewhere: String = "let zy = ApprovalLifecycle.open" + arguments + "\n"
        var elsewhere: [(path: String, text: String)] = []
        elsewhere += Self.namesakes(of: Self.stateMachinePath).map { ($0, openedElsewhere) }
        elsewhere += Self.namesakes(of: Self.classificationPath).map { ($0, classified) }
        elsewhere += Self.namesakes(of: Self.intakeFile).map { ($0, classified + openedElsewhere) }
        #expect(elsewhere.count == 15, "vacuity: three pinned files, a namesake of each in each other target")
        for (path, text) in elsewhere {
            let mutant: Sources = Self.inserting(sources, path, text)
            #expect(mutant.count == sources.count + 1, "canary at \(path) did not apply")
            #expect(Self.names(Self.gateOrderFailures(mutant), path), "canary at \(path) was NOT named by the gate-order lock")
        }
        // #314: the relay's one call is allowed by its path alone. A second
        // call in the relay, a call in the server's entry file, and a call
        // in a namesake of the relay in any other target are each caught,
        // the namesake named by its path.
        #expect(Self.count("ApprovalGate.classify(", in: Self.text(Self.relayPath, in: sources)) == 1, "vacuity: the relay calls the gate once")
        let relayMutants: [(String, Sources)] = [
            ("a second classification in the relay", Self.mutate(sources, Self.relayPath) { $0 + "\n" + classified }),
            ("a classification in the server", Self.mutate(sources, Self.serverPath) { $0 + "\n" + classified }),
        ]
        for (name, mutant) in relayMutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.gateOrderFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        let relayNamesakes: [String] = Self.namesakes(of: Self.relayPath)
        #expect(relayNamesakes == ["ChannelRelay.swift", "Sources/NapCatSeam/ChannelRelay.swift", "Sources/NapCatWire/ChannelRelay.swift",
                                   "Sources/NapCatLink/ChannelRelay.swift", "Sources/NapCatLinkTool/ChannelRelay.swift"],
                "vacuity: a namesake of the relay in each other target")
        for path in relayNamesakes {
            let mutant: Sources = Self.inserting(sources, path, classified)
            #expect(mutant.count == sources.count + 1, "canary at \(path) did not apply")
            #expect(Self.names(Self.gateOrderFailures(mutant), path), "a call in the relay's namesake at \(path) was NOT named by the gate-order lock")
        }
    }

    // MARK: - Only the gate's copy of a preview is ever saved

    /// The relayed preview is read exactly once — by the gate, which hands
    /// back the copy it built and checked (AMENDED, #344) — and what reaches
    /// `records.save(` is that copy (which has no description); a forward
    /// without a copy stays local.
    static func savedCopyFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        let intake = text(intakeFile, in: sources)
        let copy = "ApprovalGate.classify(toolName: request.toolName, inputPreview: request.inputPreview, copy: &copy,"
        if count(copy, in: intake) != 1 { failures.append("the intake must take the gate's copy of the preview, once") }
        if count("request.inputPreview", in: intake) != 1 {
            failures.append("the relayed preview may be read only by the gate")
        }
        if count(".requiringCopy(copy)", in: intake) != 1 { failures.append("a forward without a copy must stay local") }
        if count("classified: (", in: intake) != 2
            || !intake.contains("perform(opened.transition, for: id, classified: (classification, copy))") {
            failures.append("the lifecycle's save effect must be handed the copy, nothing else")
        }
        if count("records.save(", in: intake) != 1
            || !intake.contains("let preview = classified?.1 else { continue }\n"
                                + "                records.save(id, tool: tool, inputPreview: preview, expiresAt: ") {
            failures.append("the one save must write the copy it was handed")
        }
        for (name, text) in sources where name != "ApprovalClassification.swift" && text.contains("forwardedPreview(") {
            failures.append("\(name) takes a copy of a preview — only the gate may")
        }
        return failures
    }

    @Test func onlyTheGatesCopyOfAPreviewIsEverSaved() throws {
        let sources = try Self.sources()
        #expect(Self.savedCopyFailures(sources).isEmpty, "\(Self.savedCopyFailures(sources))")
        let mutants: [(String, Sources)] = [
            ("the relayed text handed to the save", Self.mutate(sources, Self.intakeFile) {
                $0.replacingOccurrences(of: "classified: (classification, copy))", with: "classified: (classification, request.inputPreview))") }),
            ("the fold dropped", Self.mutate(sources, Self.intakeFile) {
                $0.replacingOccurrences(of: ".requiringCopy(copy)", with: "") }),
            ("the save writes something else", Self.mutate(sources, Self.intakeFile) {
                $0.replacingOccurrences(of: "records.save(id, tool: tool, inputPreview: preview,",
                                        with: "records.save(id, tool: tool, inputPreview: preview + suffix,") }),
            ("a second save", Self.mutate(sources, Self.intakeFile) {
                $0 + "\nfunc f(p: String) { records.save(id, tool: .bash, inputPreview: p, expiresAt: 0) }" }),
            ("a copy taken elsewhere", Self.mutate(sources, Self.hostFile) {
                $0 + "\nlet c = ApprovalGate.forwardedPreview(toolName: t, inputPreview: p)" }),
            ("the intake takes its own copy", Self.mutate(sources, Self.intakeFile) {
                $0 + "\nlet c = ApprovalGate.forwardedPreview(toolName: request.toolName, inputPreview: request.inputPreview)" }),
            ("the gate's copy not taken", Self.mutate(sources, Self.intakeFile) {
                $0.replacingOccurrences(of: " copy: &copy,", with: "") }),
        ]
        for (name, mutant) in mutants {
            #expect(!Self.savedCopyFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - One reader, no second parser

    static let parserTokens = ["JSONSerialization", "JSONDecoder", "PropertyListSerialization", "PropertyListDecoder",
                               "NSRegularExpression", "Scanner(", "XMLParser"]

    static func readerFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (name, text) in sources where s1Files.contains(name) || name.hasPrefix("ApprovalChannel") {
            for token in parserTokens where text.contains(token) {
                failures.append("'\(token)' in \(name) — every inbound line is read by the S0 strict reader only")
            }
        }
        let reads = [(relayFile, "ApprovalChannel.message(line)"), (relayFile, "ApprovalChannel.frame(line)"),
                     (intakeFile, "ApprovalChannel.frame(line)"), (probeFile, "ChannelPolicy.finding(documents:")]
        for (name, token) in reads where !text(name, in: sources).contains(token) {
            failures.append("\(name) no longer reads through '\(token)' (lint would be vacuous)")
        }
        return failures
    }

    @Test func everyInboundLineIsReadByTheStrictReaderOnly() throws {
        let sources = try Self.sources()
        #expect(Self.readerFailures(sources).isEmpty, "\(Self.readerFailures(sources))")
        for (file, planted) in [(Self.relayFile, "let o = try JSONSerialization.jsonObject(with: d)"),
                                (Self.probeFile, "let p = try PropertyListSerialization.propertyList(from: d, format: nil)"),
                                (Self.intakeFile, "let v = try JSONDecoder().decode(V.self, from: d)")] {
            #expect(!Self.readerFailures(Self.mutate(sources, file) { $0 + "\n" + planted }).isEmpty, "canary in \(file) was NOT caught")
        }
    }

    // MARK: - The server reads no configuration and never talks to the session

    static let serverBannedTokens = ["FileManager", "getenv", "ProcessInfo", "environment", ".claude", "UserDefaults",
                                     "URLSession", "Process(", "posix_spawn", "print(", "FileHandle"]

    /// `sources`: `pathSources()` (#244: `sources()`, read before, names
    /// every file by its file name alone, so a file under the seam's, the
    /// relay's, the server's or the wire's name read before it, in
    /// Sources/NapCat say, was read in its place, and one in another target
    /// under the server's name could resolve the real socket path). A file
    /// the check reads that is not there fails it.
    static func serverFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for name in [seamPath, relayPath, serverPath, wirePath] where !sources.contains(where: { $0.name == name }) {
            failures.append("\(name) not found — the server lint would be vacuous")
        }
        for name in [seamPath, relayPath, serverPath] {
            let code = text(name, in: sources)
            for token in serverBannedTokens where code.contains(token) {
                failures.append("'\(token)' in \(name) — the server reads no configuration and writes stdout only through write(2)")
            }
        }
        // The plain channel method would put text in front of Claude (F4.1).
        for (name, text) in sources where text.contains("\"notifications/claude/channel\"") {
            failures.append("\(name) names the channel message method — the server never sends one")
        }
        let wire = text(wirePath, in: sources)
        if wire.contains("\"tools\"") || wire.contains("\\\"tools\\\"") || wire.contains("instructions") {
            failures.append("the handshake must declare the two channel capabilities only")
        }
        // The real socket path is resolved by the server's entry point and
        // (slice S2) by the Mac toggle's one factory — once each, nowhere
        // else. AMENDED (#247): the approvals folder's home is resolved once
        // more, for the outstanding-Unpair record's real file beside the
        // socket (`unpairRecordFile`), never the socket's path. AMENDED
        // (#339): and once more in that file, for the pairing's live
        // marker's real file, beside the record's, by the same rule — each
        // on its own binding's line. AMENDED (the Replies switch,
        // deliberate): and once by its one factory, for the reply link's
        // socket and the armed file, in the same folder.
        for (name, text) in sources {
            let resolutions = count("SeamPaths.homeDirectory(", in: text)
            let allowed = name == unpairRecordFile ? 2 : name == serverPath || name == toggleFile || name == ReplyLinkHostStructureTests.switchFile ? 1 : 0
            if resolutions != allowed {
                failures.append("\(resolutions) real socket path resolution(s) in \(name) — only the server's entry point, "
                    + "the toggle's factory and the Replies switch's (once each) and the Unpair record's file, for its two real "
                    + "files' bindings, may")
            }
        }
        let record = text(unpairRecordFile, in: sources)
        if count("SeamPaths.socketPath(", in: record) != 0
            || count(PairingStructureTests.realFileLine, in: record) != 1
            || count(PairingStructureTests.realLiveFileLine, in: record) != 1 {
            failures.append("the Unpair record's file resolves the home once for each of its two real files' bindings, "
                + "and never the socket's path")
        }
        let toggle = text(toggleFile, in: sources)
        if let factory = toggle.range(of: "static func makeIfEnabled("), let resolve = toggle.range(of: "SeamPaths.homeDirectory("),
           let builder = toggle.range(of: "static func failDarkHost(") {
            if !(factory.upperBound < resolve.lowerBound && resolve.upperBound < builder.lowerBound) {
                failures.append("the toggle resolves the real socket path outside its production factory")
            }
        } else {
            failures.append("the toggle's factory moved (lint would be vacuous)")
        }
        return failures
    }

    @Test func theServerReadsNoConfigurationAndNeverTalksToTheSession() throws {
        let sources = try Self.pathSources()
        #expect(Self.serverFailures(sources).isEmpty, "\(Self.serverFailures(sources))")
        let mutants: [(String, Sources)] = [
            ("the server reads the environment", Self.mutate(sources, Self.serverPath) { $0 + "\nlet h = getenv(\"HOME\")" }),
            ("the relay prints", Self.mutate(sources, Self.relayPath) { $0 + "\nfunc p() { print(\"x\") }" }),
            ("the seam reads a file", Self.mutate(sources, Self.seamPath) { $0 + "\nlet f = FileManager.default" }),
            ("a channel message", Self.mutate(sources, Self.wirePath) {
                $0 + "\nstatic let m = \"notifications/claude/channel\"" }),
            ("a tools capability", Self.mutate(sources, Self.wirePath) { $0 + "\nlet t = \"\\\"tools\\\":{}\"" }),
            ("the host resolves the real path", Self.mutate(sources, Self.hostFile) { $0 + "\nlet h = SeamPaths.homeDirectory()" }),
            ("the model resolves the real path", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet h = SeamPaths.homeDirectory()" }),
            ("the toggle resolves it twice", Self.mutate(sources, Self.toggleFile) { $0 + "\nlet h = SeamPaths.homeDirectory()" }),
            ("the Replies switch resolves it twice", Self.mutate(sources, ReplyLinkHostStructureTests.switchFile) { $0 + "\nlet h = SeamPaths.homeDirectory()" }),
            ("the Unpair record's file resolves it a third time", Self.mutate(sources, Self.unpairRecordFile) { $0 + "\nlet h = SeamPaths.homeDirectory()" }),
            // #339: the marker's binding resolving the home off its own line.
            ("the marker's real file's line changed", Self.mutate(sources, Self.unpairRecordFile) {
                $0.replacingOccurrences(of: PairingStructureTests.realLiveFileLine,
                                        with: "static let zz = UnpairRecordFile(path: SeamPaths.homeDirectory().map {") }),
            ("the Unpair record names the socket", Self.mutate(sources, Self.unpairRecordFile) {
                $0 + "\nlet h = SeamPaths.socketPath(home: \"x\")" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.serverFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // #244: a file in another target under the name of a file the check
        // reads is not that file. With a namesake of the seam's, the relay's
        // or the server's file in any other target (one read before the real
        // file was read in its place), a banned word planted in the real file
        // is still named, by its path; a namesake of the server's file may
        // not resolve the real socket path; a namesake of the wire's file
        // does not hide a capability planted in the wire; and a file the
        // check reads, moved to another target, fails it.
        let clean = "enum ZZNamesake {}\n"
        var shadows: [(namesake: String, mutant: Sources, path: String)] = []
        for (path, planted) in [(Self.seamPath, "\nlet f = FileManager.default"), (Self.relayPath, "\nfunc p() { print(\"x\") }"),
                                (Self.serverPath, "\nlet h = getenv(\"HOME\")")] {
            for namesake in Self.namesakes(of: path) {
                shadows.append((namesake, Self.mutate(Self.inserting(sources, namesake, clean), path) { $0 + planted }, path))
            }
        }
        #expect(shadows.count == 15, "vacuity: three read files, a namesake of each in each other target")
        for (namesake, mutant, path) in shadows {
            #expect(mutant.map { $0.text }.contains(clean) && mutant.count == sources.count + 1, "canary at \(namesake) did not apply")
            #expect(Self.names(Self.serverFailures(mutant), path), "a banned word in \(path), beside a namesake at \(namesake), was NOT named")
        }
        for namesake in Self.namesakes(of: Self.serverPath) {
            let mutant = Self.inserting(sources, namesake, "let h = SeamPaths.homeDirectory()\n")
            #expect(Self.names(Self.serverFailures(mutant), namesake), "the namesake at \(namesake) resolving the real path was NOT named")
        }
        let capability = Self.mutate(sources, Self.wirePath) { $0 + "\nlet t = \"\\\"tools\\\":{}\"" }
        for namesake in Self.namesakes(of: Self.wirePath) {
            #expect(Self.serverFailures(Self.inserting(capability, namesake, clean))
                        .contains("the handshake must declare the two channel capabilities only"),
                    "a capability in the wire, beside a namesake at \(namesake), was NOT caught")
        }
        for path in [Self.seamPath, Self.relayPath, Self.serverPath, Self.wirePath] {
            for namesake in Self.namesakes(of: path) {
                let moved: Sources = sources.map { $0.name == path ? (name: namesake, text: $0.text) : $0 }
                #expect(Self.serverFailures(moved).contains("\(path) not found — the server lint would be vacuous"),
                        "\(path) moved to \(namesake) was NOT caught")
            }
        }
    }

    // MARK: - Behind the toggle only (slice S2; replaces S1's dark-by-default lock)

    /// S1 kept the seam host and the probe unwired. Slice S2 wires them —
    /// behind the Mac toggle, and fail-dark — and this lock replaces the dark
    /// one without giving up any of it: still nothing but the toggle builds
    /// the host or runs the probe (S1's two canaries are kept), and now also:
    ///
    /// - the host is built in exactly ONE place, `failDarkHost`, never armed
    ///   (`armed: { false }`) and with the record sink that writes nothing;
    ///   that sink has empty bodies, and no CloudKit or network token is in
    ///   any approvals file. AMENDED (#299, deliberate): the one construction
    ///   is the wiring's (`approvalsHost`), pinned whole, named in the four
    ///   targets by its declaration and `failDarkHost`'s one call, which
    ///   passes the one armed literal; its sink is the record store, built
    ///   there once and nowhere else; and in the toggle the CloudKit words
    ///   sit on the wiring's two pinned lines alone (the host, the intake and
    ///   the policy name none). AMENDED (#316, deliberate): that one call
    ///   passes the arming check in place of the literal (pinned whole in
    ///   `ApprovalRecordPathStructureTests` lock 2);
    /// - the stored factory is invoked in exactly one place, `listen()`, and
    ///   only after its switched-on guard, and the production factory is the
    ///   fail-dark one;
    /// - the probe is named once (the production factory's closure) and run
    ///   once, as the state machine's `.probe` effect — which it returns only
    ///   while on (RemoteApprovalsPolicyTests);
    /// - the controller is built only by its gated factory, and the app calls
    ///   that factory once;
    /// - (security pass, N-20) nothing outside the toggle names the fail-dark
    ///   factory; the toggle's host is private and started only in
    ///   `listen()`; the seam's listener and intake are built only inside the
    ///   host, once each; and a construction counts however it is spelled
    ///   (`T.init(`, a space before the parenthesis — `constructionSpelling`).
    static func armedGateFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        let spelled: Sources = sources.map { ($0.name, constructionSpelling($0.text)) }
        for (name, text) in spelled where name != toggleFile && text.contains("ApprovalSeamHost(") {
            failures.append("\(name) constructs the seam host — only the toggle's fail-dark factory may")
        }
        for (name, text) in sources where name != probeFile && name != toggleFile && text.contains("ChannelPolicyProbe.") {
            failures.append("\(name) runs the probe — only the toggle may, while on")
        }
        for (name, text) in spelled where name != toggleFile && text.contains("RemoteApprovalsController(") {
            failures.append("\(name) builds the toggle around its gated factory")
        }
        // The fail-dark factory is the toggle's own: called, or merely
        // referenced, anywhere else it builds a host the switch never sees.
        for (name, text) in sources where name != toggleFile && text.contains("failDarkHost") {
            failures.append("\(name) names the fail-dark factory — only the toggle's production factory may call it")
        }
        // The listener and the intake exist only inside the host (built
        // there once each), so nothing can listen on the seam around it.
        // AMENDED (#379, deliberate): the reply link host builds exactly one
        // listener too, for its own socket; it builds no intake.
        let hostSpelled = text(hostFile, in: spelled)
        let replyHostSpelled = text(replyHostFile, in: spelled)
        for token in ["SeamListener(", "ApprovalIntake("] {
            for (name, text) in spelled where name != hostFile && !(name == replyHostFile && token == "SeamListener(") && text.contains(token) {
                failures.append("'\(token)' in \(name) — only the seam host builds its listener and intake")
            }
            if count(token, in: hostSpelled) != 1 { failures.append("the host must build exactly one '\(token)'") }
        }
        if count("SeamListener(", in: replyHostSpelled) != 1 { failures.append("the reply link host must build exactly one 'SeamListener('") }
        let app = text("NapCatApp.swift", in: sources)
        if count("RemoteApprovalsController.makeIfEnabled(", in: app) != 1 {
            failures.append("the app must build the toggle exactly once, through its gated factory")
        }
        let toggle = text(toggleFile, in: sources)
        let toggleSpelled = text(toggleFile, in: spelled)
        let flat = toggle.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if count("ApprovalSeamHost(", in: toggleSpelled) != 1 { failures.append("the host must be built in exactly one place") }
        // The toggle's host is private and handed out by nothing (no other
        // stored, computed or returned host), and it is started in one place:
        // listen(), after the switched-on guard. AMENDED (#299): three
        // signatures return a host — the factory type, `failDarkHost` and
        // the wiring it calls, each a new host's builder, never the toggle's.
        if count("var host", in: toggle) != 1 || !flat.contains(" private var host: ApprovalSeamHost? ")
            || count(": ApprovalSeamHost", in: toggle) != 1 || count("-> ApprovalSeamHost", in: toggle) != 3
            || !flat.contains("typealias HostFactory = (_ socketPath: String) -> ApprovalSeamHost ")
            || !flat.contains(" -> ApprovalSeamHost { approvalsHost(") || !flat.contains(" -> ApprovalSeamHost { let outcomes = ") {
            failures.append("the toggle's host must stay private — handed out, it could be started behind the switch")
        }
        if count(".start(", in: toggleSpelled) != 1
            || !flat.contains("private func listen() { guard state.enabled else { return } "
                              + "let host = self.host ?? makeHost(socketPath) self.host = host let started = host.start() ") {
            failures.append("the host must be started only in listen(), after its switched-on guard")
        }
        // AMENDED (#299, deliberate): the one host is built by the wiring,
        // whose one caller in Sources is `failDarkHost`, passing the one
        // armed literal; the wiring is pinned whole (the record store over
        // the writer over the database closure, built once; `armed` passed
        // through; each save's outcome through the host's later door); and
        // the record store is built nowhere else.
        if !flat.contains(failDarkBody) {
            failures.append("the one host must be armed by the arming check alone: failDarkHost calls the wiring with it, and nothing else")
        }
        if PhoneTransportStructureTests.body(after: wiringHead, in: toggle).map(MenuPanelStructureTests.flat) != wiringBody {
            failures.append("the wiring builds the store, the host and the outcome's road to the lifecycle exactly as pinned")
        }
        failures += PairingStructureTests.appSiteFailures(#"\bapprovalsHost\b"#, in: sources, allowed: wiringNameSites,
                                                          rule: "the wiring is declared once and called by failDarkHost alone")
        for (name, text) in spelled where name != toggleFile && text.contains("CloudKitApprovalRecords(") {
            failures.append("\(name) builds the record store — only the toggle's wiring may")
        }
        // AMENDED (stop remote control, deliberate): the toggle's factory
        // builds one more writer, the owner's re-arm's own, at its one pinned
        // line (`ApprovalRecordPathStructureTests.rearmWriter`).
        if count("CloudKitApprovalRecords(", in: toggleSpelled) != 1 || count("ApprovalRecordWriter(", in: toggleSpelled) != 2
            || count(ApprovalRecordPathStructureTests.rearmWriter, in: toggleSpelled) != 1 {
            failures.append("the wiring builds the record store and its writer once each, and the re-arm its own writer once")
        }
        // Nothing in the host, the intake or the policy can send a prompt
        // anywhere; in the toggle (#299) the CloudKit words sit on the
        // wiring's pinned lines alone: the store's construction and the
        // production factory's live database closure.
        for name in [hostFile, intakeFile, "RemoteApprovalsPolicy.swift"] {
            for token in sendTokens where text(name, in: sources).contains(token) {
                failures.append("'\(token)' in \(name) — nothing here can send a prompt anywhere")
            }
        }
        failures += ApprovalRecordPathStructureTests.siteFailures(sendTokens.joined(separator: "|"), in: toggle, file: toggleFile,
                                                                  allowed: toggleSendTokenSites,
                                                                  rule: "the toggle names CloudKit on the wiring's pinned lines alone")
        if count("failDarkHost(", in: toggleSpelled) != 2 || count("failDarkHost", in: toggle) != 2
            || !flat.contains("makeHost: { Self.failDarkHost(socketPath: $0, ") {
            failures.append("the production factory must be the fail-dark one, and nothing else may call it")
        }
        if count("makeHost(", in: toggle) != 1 { failures.append("the host factory must be invoked in exactly one place") }
        if let listen = toggle.range(of: "private func listen() {"), let guarded = toggle.range(of: "guard state.enabled else { return }"),
           let build = toggle.range(of: "makeHost(socketPath)") {
            if !(listen.upperBound < guarded.lowerBound && guarded.upperBound < build.lowerBound
                 && toggle[listen.upperBound..<guarded.lowerBound].allSatisfy(\.isWhitespace)) {
                failures.append("listen() must open with its switched-on guard, before it builds the host")
            }
        } else {
            failures.append("listen(), its guard or its build moved (lint would be vacuous)")
        }
        if count("listen()", in: toggle) != 2 || !flat.contains("case .startListening: listen()") {
            failures.append("listen() must run only as the state machine's .startListening effect")
        }
        if count("ChannelPolicyProbe.", in: toggle) != 1 || !flat.contains("probe: { ChannelPolicyProbe.probe() })") {
            failures.append("the probe must be named once, as the production factory's closure")
        }
        if count("probe()", in: toggle) != 2 || !flat.contains("case .probe: run(.probed(probe()))") {
            failures.append("the probe must run only as the state machine's .probe effect")
        }
        return failures
    }

    /// #299: the app's one host, `failDarkHost`'s whole body — the wiring
    /// called with the one armed literal — from the return type on.
    /// AMENDED (#303): it hands the wiring the lifetime it was handed.
    /// AMENDED (#308): and the slot and the gate it was handed.
    /// AMENDED (#312): and the remembered list it was handed.
    /// AMENDED (#316, deliberate): the one armed literal became the arming
    /// check over the latch's read, the record path and the slot it was
    /// handed; every other argument as it was.
    /// AMENDED (stop remote control, deliberate): and the stop gate it was
    /// handed, after the remembered list; every other argument as it was.
    static let failDarkBody: String = "-> ApprovalSeamHost { approvalsHost(socketPath: socketPath, "
        + "armed: armingCheck(toggleOn: toggleOn, recordPath: recordPath, keys: keys), secrets: secrets, "
        + "database: database, audit: audit, keys: keys, toggleOn: toggleOn, remembered: remembered, stop: stop, "
        + "promptLifetime: promptLifetime, peerReader: peerReader) }"
    /// The wiring, whole: its signature after the head's line, then the
    /// record store over the writer over the database closure, the host
    /// with `armed` passed through, and each save's outcome handed, through
    /// the host's later door, to the store's step and the prompt's
    /// lifecycle — nothing holding the host or the store strongly.
    /// AMENDED (#303): the lifetime is passed through to the host, and the
    /// store is handed the host's own monotonic clock.
    /// AMENDED (#308): the slot and the gate are passed in; each decision
    /// round is handed, from a second lock-held road, through the host's
    /// later door, where the store reads it and, for each reading, the gate
    /// is read before the reading is handed to the intake's one decision
    /// entry with that slot; the host's poll runs the store's ask step, the
    /// store held weakly; and the poll's period builds the host's limits.
    /// AMENDED (#312): the remembered list is handed to the store; each
    /// deletion's outcome is handed, from a third lock-held road, through
    /// the host's later door to the store's settle step; the host's
    /// deletion timer reads and runs the store's two steps, the store held
    /// weakly; and the timer's period joins the host's limits.
    /// AMENDED (#326): the decision entry is handed the gate too, which
    /// it reads once more after the verifier returned.
    /// AMENDED (stop remote control, deliberate): the stop gate is a
    /// parameter, handed to the store alone, on its own line; each stop
    /// read's answer is handed, from a fourth lock-held road, through the
    /// host's later door to the store's step, nothing holding the host or
    /// the store strongly.
    static let wiringHead: String = "nonisolated static func approvalsHost(socketPath: String, armed: @escaping () -> Bool,"
    static let wiringBody: String = [
        "secrets: @escaping @Sendable () -> [String]?,", "database: @escaping @Sendable () -> (any ApprovalRecordDatabase)?,",
        "audit: @escaping @Sendable (ApprovalAuditEvent) -> Void,",
        "keys: PairedKeyStore,", "toggleOn: @escaping @Sendable () -> Bool,",
        "remembered: RememberedPromptList,",
        "stop: RemoteStopGate,",
        "promptLifetime: @escaping @Sendable () -> Int,",
        "now: @escaping @Sendable () -> Int = ApprovalSources.monotonicSeconds,",
        "decisionPollSeconds: Double = ApprovalSeamHost.Limits.standard.decisionPollSeconds,",
        "withdrawalSeconds: Double = ApprovalSeamHost.Limits.standard.withdrawalSeconds,",
        "peerReader: @escaping @Sendable (Int32) -> SeamPeer?) -> ApprovalSeamHost {",
        "let outcomes = OSAllocatedUnfairLock<@Sendable (PromptID, ApprovalRecordOutcome) -> Void>(initialState: { _, _ in })",
        "let rounds = OSAllocatedUnfairLock<@Sendable (DecisionRound) -> Void>(initialState: { _ in })",
        "let withdrawals = OSAllocatedUnfairLock<@Sendable (PromptID, ApprovalRecordOutcome) -> Void>(initialState: { _, _ in })",
        "let stopReads = OSAllocatedUnfairLock<@Sendable (StopRead) -> Void>(initialState: { _ in })",
        "let records = CloudKitApprovalRecords(writer: ApprovalRecordWriter(database: database),",
        "ticks: now,",
        "remembered: remembered,",
        "stop: stop,",
        "onStopRead: { read in stopReads.withLock { $0 }(read) },",
        "onDecisions: { round in rounds.withLock { $0 }(round) },",
        "onWithdrawal: { id, outcome in withdrawals.withLock { $0 }(id, outcome) },",
        "onSaveOutcome: { id, outcome in outcomes.withLock { $0 }(id, outcome) })",
        "let limits = ApprovalSeamHost.Limits(decisionPollSeconds: decisionPollSeconds, withdrawalSeconds: withdrawalSeconds)",
        "let host = ApprovalSeamHost(socketPath: socketPath, armed: armed, secrets: secrets, records: records, audit: audit,",
        "now: now, promptLifetime: promptLifetime, pollDecisions: { [weak records] in records?.askForDecisions() },",
        "withdrawalsOwed: { [weak records] in records?.owesWithdrawals == true }, withdrawDue: { [weak records] in records?.withdrawDue() },",
        "peerReader: peerReader, limits: limits)",
        "outcomes.withLock { $0 = { [weak host, weak records] id, outcome in", "guard let records else { return }",
        "host?.withIntakeLater { intake in intake.apply(records.settle(outcome, for: id) ? .saveAccepted : .saveFailed, to: id) }",
        "} }",
        "rounds.withLock { $0 = { [weak host, weak records] round in", "guard let records else { return }",
        "host?.withIntakeLater { intake in", "for reading in records.arrive(round) where toggleOn() {",
        "intake.receiveDecision(reading.evidence, copy: reading.copy, keys: keys, toggleOn: toggleOn)", "}", "}",
        "} }",
        "withdrawals.withLock { $0 = { [weak host, weak records] id, outcome in", "guard let records else { return }",
        "host?.withIntakeLater { _ in records.settleWithdrawal(outcome, for: id) }",
        "} }",
        "stopReads.withLock { $0 = { [weak host, weak records] read in", "guard let records else { return }",
        "host?.withIntakeLater { _ in records.stopAnswered(read) }",
        "} }", "return host",
    ].joined(separator: " ")
    /// The wiring's name in the four targets: its declaration and
    /// `failDarkHost`'s one call (AMENDED, #316: that call's line, which
    /// hands it the arming check).
    static let wiringNameSites: [String: [String: Int]] = [toggleFile: [
        wiringHead: 1, "approvalsHost(socketPath: socketPath, armed: armingCheck(toggleOn: toggleOn, recordPath: recordPath, keys: keys),": 1,
    ]]
    /// What could send a prompt anywhere, by name.
    static let sendTokens: [String] = ["CloudKit", "CKContainer", "CKDatabase", "CKRecord", "URLSession", "MessageSender"]
    /// #299: the toggle's lines naming them — the wiring's store, and the
    /// production factory's closure for the live database — each match.
    /// AMENDED (#312): and the launch pass's closure, whose deletions reach
    /// the live database through the same factory. AMENDED (#316,
    /// deliberate): and the record path's one fact, the entitlement probe's
    /// read (the process's own entitlements; it sends nothing), which the
    /// arming check and the toggle are handed. AMENDED (stop remote control,
    /// deliberate): and the re-arm's own writer, over the same factory.
    static let toggleSendTokenSites: [String: Int] = [
        "let records = CloudKitApprovalRecords(writer: ApprovalRecordWriter(database: database),": 1,
        "database: { CloudKitMessageSender.makeLiveApprovalsDatabase() }) },": 2,
        "withdrawRemembered: { remembered.withdrawAll(database: { CloudKitMessageSender.makeLiveApprovalsDatabase() }) },": 2,
        "let recordPath: @Sendable () -> Bool = { CloudKitEntitlementProbe.isEntitled }": 1,
        ApprovalRecordPathStructureTests.rearmWriter: 2,
    ]

    /// A construction token however it is spelled: `T.init(` and `T (`
    /// (whitespace before the parenthesis, or around `.init`) read as `T(`.
    /// For the construction checks only — the shape checks match the source
    /// as written.
    static func constructionSpelling(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s*\.\s*init\s*\("#, with: "(", options: .regularExpression)
            .replacingOccurrences(of: #"([A-Za-z0-9_])\s+\("#, with: "$1(", options: .regularExpression)
    }

    @Test func theSeamAndTheProbeRunOnlyBehindTheToggle() throws {
        let sources = try Self.sources()
        #expect(Self.armedGateFailures(sources).isEmpty, "\(Self.armedGateFailures(sources))")
        let mutants: [(String, Sources)] = [
            // S1's canaries, kept.
            ("the app builds the host", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet h = ApprovalSeamHost(socketPath: p, armed: { true }, secrets: { [] }, records: r)" }),
            ("the model probes", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet f = ChannelPolicyProbe.probe()" }),
            // The toggle's own (AMENDED, #316: re-anchored on the arming check).
            ("armed", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "armed: armingCheck(toggleOn: toggleOn, recordPath: recordPath, keys: keys)",
                                        with: "armed: { true }") }),
            // #299: the wiring, its one caller and the record store.
            ("the host handed another sink", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "records: records, audit: audit,", with: "records: SpareRecords(), audit: audit,") }),
            ("armed rebound in the wiring", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "armed: armed, secrets: secrets,", with: "armed: { true }, secrets: secrets,") }),
            // #303: the lifetime rebound in the wiring, and the store handed
            // another clock than the host's.
            ("the lifetime rebound in the wiring", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "now: now, promptLifetime: promptLifetime, pollDecisions:",
                                        with: "now: now, promptLifetime: { 3_600 }, pollDecisions:") }),
            ("the store handed another clock", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "ticks: now,", with: "ticks: { 0 },") }),
            ("the outcome applied as accepted whatever it was", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "? .saveAccepted : .saveFailed", with: "? .saveAccepted : .saveAccepted") }),
            ("the outcome applied with no hop", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "host?.withIntakeLater { intake in", with: "host?.withIntake { intake in") }),
            ("the host held strongly by the wiring", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "[weak host, weak records]", with: "[host, weak records]") }),
            // #308: the decision road — through the door, the gate first,
            // the one slot, the store held weakly by the poll.
            ("the reading handed on with no hop", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "            host?.withIntakeLater { intake in\n                for reading",
                                        with: "            _ = host?.withIntake { intake in\n                for reading") }),
            ("the gate dropped", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "for reading in records.arrive(round) where toggleOn() {",
                                        with: "for reading in records.arrive(round) {") }),
            ("the gate read after the hand-on", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "                for reading in records.arrive(round) where toggleOn() {\n"
                                            + "                    intake.receiveDecision(reading.evidence, copy: reading.copy, keys: keys, toggleOn: toggleOn)\n",
                                        with: "                for reading in records.arrive(round) {\n"
                                            + "                    intake.receiveDecision(reading.evidence, copy: reading.copy, keys: keys, toggleOn: toggleOn)\n"
                                            + "                    _ = toggleOn()\n") }),
            ("the slot rebound in the wiring", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "copy: reading.copy, keys: keys,",
                                        with: "copy: reading.copy, keys: PairedKeyStore(items: spare, unpairs: spareRecord, liveMarker: spareMarker),") }),
            // #326: the entry's second read handed anything but the gate.
            ("the entry handed an always-on second read", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "keys: keys, toggleOn: toggleOn)", with: "keys: keys, toggleOn: { true })") }),
            ("the entry handed the arming check as its second read", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "keys: keys, toggleOn: toggleOn)", with: "keys: keys, toggleOn: armed)") }),
            ("the store held strongly by the trigger", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "pollDecisions: { [weak records] in records?.askForDecisions() }",
                                        with: "pollDecisions: { records.askForDecisions() }") }),
            // #312: the deletion's road — through the door, the store held
            // weakly by every closure, one list.
            ("the withdrawal outcome applied with no hop", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "host?.withIntakeLater { _ in records.settleWithdrawal(outcome, for: id) }",
                                        with: "_ = host?.withIntake { _ in records.settleWithdrawal(outcome, for: id) }") }),
            ("the store held strongly by the deletion timer", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "withdrawDue: { [weak records] in records?.withdrawDue() }",
                                        with: "withdrawDue: { records.withdrawDue() }") }),
            ("the store held strongly by the withdrawal road", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "withdrawals.withLock { $0 = { [weak host, weak records] id, outcome in",
                                        with: "withdrawals.withLock { $0 = { [weak host, records] id, outcome in") }),
            ("a second list built in the wiring", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "                                              remembered: remembered,\n",
                                        with: "                                              remembered: RememberedPromptList(nil, write: { _ in }),\n") }),
            ("the deletion's outcome handed to the store directly", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "onWithdrawal: { id, outcome in withdrawals.withLock { $0 }(id, outcome) },",
                                        with: "onWithdrawal: { id, outcome in spareRecords?.settleWithdrawal(outcome, for: id) },") }),
            ("the launch pass's factory called twice", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "remembered.withdrawAll(database: { CloudKitMessageSender.makeLiveApprovalsDatabase() }) },",
                                        with: "remembered.withdrawAll(database: { CloudKitMessageSender.makeLiveApprovalsDatabase() }) },\n"
                                            + "            spare: { CloudKitMessageSender.makeLiveApprovalsDatabase() },") }),
            ("the round handed to the store directly", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "onDecisions: { round in rounds.withLock { $0 }(round) },",
                                        with: "onDecisions: { round in _ = spareRecords?.arrive(round) },") }),
            ("the database asked for as the wiring runs", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "ApprovalRecordWriter(database: database),",
                                        with: "ApprovalRecordWriter(database: { [asked = database()] in asked }),") }),
            ("the wiring called by a second factory", Self.mutate(sources, Self.toggleFile) {
                $0 + "\nextension RemoteApprovalsController { nonisolated static func zz(_ p: String) -> ApprovalSeamHost {\n"
                    + "        approvalsHost(socketPath: p, armed: { true }, secrets: { [] }, database: { nil }, audit: { _ in },\n"
                    + "                      peerReader: SeamSocket.peer(of:)) } }" }),
            ("the wiring named in another file", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet zz = RemoteApprovalsController.approvalsHost" }),
            ("the record store built in another file", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = CloudKitApprovalRecords(writer: w, onSaveOutcome: { _, _ in })" }),
            ("a second record store in the toggle", Self.mutate(sources, Self.toggleFile) {
                $0 + "\nlet zz = CloudKitApprovalRecords(writer: w, onSaveOutcome: { _, _ in })" }),
            ("a CloudKit word on another toggle line", Self.mutate(sources, Self.toggleFile) {
                $0 + "\nlet zz: (any MessageSender)? = nil" }),
            ("the live database's factory called twice", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "database: { CloudKitMessageSender.makeLiveApprovalsDatabase() }) },",
                                        with: "database: { CloudKitMessageSender.makeLiveApprovalsDatabase() }) },\n"
                                            + "            database: { CloudKitMessageSender.makeLiveApprovalsDatabase() }) },") }),
            ("a second host", Self.mutate(sources, Self.toggleFile) {
                $0 + "\nlet h = ApprovalSeamHost(socketPath: p, armed: { false }, secrets: { [] }, records: r)" }),
            ("CloudKit in the toggle", Self.mutate(sources, Self.toggleFile) { $0 + "\nlet c = CKContainer.default()" }),
            ("a sender in the intake", Self.mutate(sources, Self.intakeFile) { $0 + "\nlet s: MessageSender? = nil" }),
            ("the guard dropped", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "guard state.enabled else { return }", with: "") }),
            ("built before the guard", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "    private func listen() {\n        guard state.enabled else { return }",
                                        with: "    private func listen() {\n        _ = makeHost(socketPath)\n        guard state.enabled else { return }") }),
            ("listened at launch", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "    func reconcile() {\n", with: "    func reconcile() {\n        listen()\n") }),
            ("probed at launch", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "    func reconcile() {\n", with: "    func reconcile() {\n        _ = probe()\n") }),
            ("an armed production factory", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "makeHost: { Self.failDarkHost(socketPath: $0, ",
                                        with: "makeHost: { Self.armedHost(socketPath: $0, ") }),
            ("the toggle built twice", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet t = RemoteApprovalsController.makeIfEnabled(debugBattery: false, lidGuard: nil)" }),
            ("the toggle built around its factory", Self.mutate(sources, "MenuContentView.swift") {
                $0 + "\nlet t = RemoteApprovalsController(socketPath: p, readStored: r, writeStored: w, makeHost: m, probe: q)" }),
            // N-20 (security pass): the four gaps, each closed.
            // (1) The fail-dark factory outside the toggle.
            ("the fail-dark factory called elsewhere", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet h = RemoteApprovalsController.failDarkHost(socketPath: p, secrets: { nil })" }),
            ("the fail-dark factory referenced elsewhere", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet f = RemoteApprovalsController.failDarkHost" }),
            // (2) The toggle's host handed out, or started again.
            ("the host readable", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "    private var host: ApprovalSeamHost?",
                                        with: "    private(set) var host: ApprovalSeamHost?") }),
            ("the host handed out", Self.mutate(sources, Self.toggleFile) {
                $0 + "\nextension RemoteApprovalsController { var seamHost: ApprovalSeamHost? { host } }" }),
            ("the host started again", Self.mutate(sources, Self.toggleFile) {
                $0 + "\nextension RemoteApprovalsController { func relisten() { _ = host?.start() } }" }),
            // (3) A listener or an intake outside the host, or a second one in it.
            ("a listener outside the host", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet l = SeamListener(socketPath: p, queue: q)" }),
            ("an intake outside the host", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet i = ApprovalIntake(armed: { true }, secrets: { [] }, newPromptID: n, now: c, records: r, "
                    + "sendFrame: s, closeConnection: k, audit: a)" }),
            ("a second listener in the host", Self.mutate(sources, Self.hostFile) {
                $0 + "\nlet l = SeamListener(socketPath: p, queue: q)" }),
            // #379: the reply link host's one listener, and no intake.
            ("a second listener in the reply link host", Self.mutate(sources, Self.replyHostFile) {
                $0 + "\nlet l = SeamListener.init(socketPath: p, queue: q)" }),
            ("an intake in the reply link host", Self.mutate(sources, Self.replyHostFile) {
                $0 + "\nlet i = ApprovalIntake(armed: { true }, secrets: { [] }, newPromptID: n, now: c, records: r, "
                    + "sendFrame: s, closeConnection: k, audit: a)" }),
            ("no listener in the reply link host", Self.mutate(sources, Self.replyHostFile) {
                $0.replacingOccurrences(of: "listener = SeamListener(socketPath:", with: "listener = nil ?? SeamListenerZZ(socketPath:") }),
            // (4) Any spelling of a construction.
            ("the init spelling", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet h = ApprovalSeamHost.init(socketPath: p, armed: { true }, secrets: { [] }, records: r)" }),
            ("a spaced call", Self.mutate(sources, "MenuContentView.swift") {
                $0 + "\nlet h = ApprovalSeamHost (socketPath: p, armed: { true }, secrets: { [] }, records: r)" }),
            ("a second host by init in the toggle", Self.mutate(sources, Self.toggleFile) {
                $0 + "\nlet h = ApprovalSeamHost\n    .init(socketPath: p, armed: { false }, secrets: { [] }, records: r)" }),
            ("a listener by init in the toggle", Self.mutate(sources, Self.toggleFile) {
                $0 + "\nlet l = SeamListener.init(socketPath: p, queue: q)" }),
            ("the toggle by init", Self.mutate(sources, "MenuContentView.swift") {
                $0 + "\nlet t = RemoteApprovalsController.init(socketPath: p, readStored: r, writeStored: w, makeHost: m, "
                    + "probe: q)" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.armedGateFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // #299: the pinned texts are the toggle's own.
        let toggle: String = Self.text(Self.toggleFile, in: sources)
        #expect(toggle.contains(Self.wiringHead) && MenuPanelStructureTests.flat(toggle).contains(Self.failDarkBody),
                "vacuity: the wiring and its one caller are where the lock reads them")
        // Over-match controls: names that only contain the pinned words, and
        // whole-line comments naming them.
        #expect(Self.armedGateFailures(Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nlet approvalsHostCount = 0, zzCloudKitApprovalRecordsCount = 1"
                + LidGuardStructureTests.codeOnly("\n/// never approvalsHost(socketPath:), never CloudKitApprovalRecords(writer:)")
        }).isEmpty)
    }

    // MARK: - The S1 tests touch nothing live

    /// The S1 test files that run anything (this file only reads sources, and
    /// names the tokens below as data).
    static let s1TestFiles = ["ApprovalChannelTests.swift", "ApprovalIntakeTests.swift", "ApprovalSeamEndToEndTests.swift",
                              "ApprovalSeamTests.swift", "ChannelPolicyProbeTests.swift", "ChannelRelayTests.swift"]

    /// No S1 test spawns anything (so no Claude Code session), resolves a
    /// real home or socket path, reads defaults, or runs the probe against
    /// the real system directory.
    static let liveTokens = ["Process(", "posix_spawn", "NSTask", "NSHomeDirectory", "homeDirectoryForCurrentUser",
                             "SeamPaths.homeDirectory(", "SeamPaths.socketPath(", "UserDefaults", "ChannelPolicyProbe.probe()",
                             "directory: ChannelPolicyProbe.systemDirectory", "\"~/", "--channels", "dangerously-load"]

    static func liveFailures(_ tests: Sources) -> [String] {
        tests.flatMap { name, text in
            liveTokens.filter { text.contains($0) }.map { "'\($0)' in \(name) — S1 tests touch nothing live" }
        }
    }

    @Test func theS1TestsTouchNothingLive() throws {
        let directory = LidGuardStructureTests.repoRoot().appendingPathComponent("Tests/NapCatTests")
        let tests: Sources = try Self.s1TestFiles.map {
            ($0, LidGuardStructureTests.codeOnly(try String(contentsOf: directory.appendingPathComponent($0), encoding: .utf8)))
        }
        #expect(Self.liveFailures(tests).isEmpty, "\(Self.liveFailures(tests))")
        for planted in ["let p = Process()", "let h = NSHomeDirectory()", "let f = ChannelPolicyProbe.probe()",
                        "let s = SeamPaths.socketPath(home: h)", "let d = UserDefaults.standard"] {
            let mutant = tests.map { $0.name == "ApprovalSeamTests.swift" ? ($0.name, $0.text + "\n" + planted) : $0 }
            #expect(!Self.liveFailures(mutant).isEmpty, "canary '\(planted)' was NOT caught")
        }
    }
}
