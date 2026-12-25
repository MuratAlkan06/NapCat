// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing

/// The reply link host's locks, each a pure function over the sources'
/// text that catches its canaries and reads its over-match controls as the
/// tree:
/// 1. behind the Replies switch: no source but the host's own file and the
///    switch's two names it, at pinned lines, and one line builds it,
///    however spelled;
/// 2. its imports are exact, and it names nothing of Security, CloudKit,
///    the signer, the enclave, coding, files, preferences, a process, the
///    network, the environment, a home, a token or a code check;
/// 3. it writes to a link at five lines alone, each through the one door
///    that reads the switch;
/// 4. the reply's text has one reader, on the line before its one write;
/// 5. one table: one construction, one stored property, named at pinned
///    lines, and the table's slots read at one line outside its file;
/// 6. its road is pinned whole, and every whole pin reads it;
/// 7. the switch's latch is written at two lines and read at pinned lines,
///    and so is the switch;
/// 8. no field of the peer is read; the peer reader's answer is handed on;
/// 9. a link's handle is built on one line;
/// 10. one logger in the reply path, at one line, logging closed codes;
///     no interpolation off that line; no printer;
/// 10b. the reply offer flow's files (#388), a second list with its own
///     count: they log, print and interpolate nothing; hold no lock and
///     wait on nothing; name neither the main actor nor the main queue,
///     neither the Replies controller nor a door of the host that waits,
///     and no preferences store; code nothing and write no file; the
///     stored names are read at one line, by the launch's sweep; and the
///     number of slots still kept is told at one line;
/// 11. no word of its files says what a peer is;
/// 12. the Replies-off rule is read once, in the executor; its path runs
///     from the executor alone; the trip sink is called on one line, in
///     that path; no `default` arm;
/// 13. the writer's line stands at the five writes and the claim's one
///     line; the claim's text is made at one line and handed to the table
///     on two;
/// 14. the lowest version stands on its one line, as its pin builds it;
/// 15. the host's test files and the slot table's join the lists of test
///     files that touch nothing live;
/// 16. the stops are counted at two lines and read at pinned lines, and
///     their lock is held for one read or one raise;
/// 17. a label and a claim are never compared, merged or ranked, by the
///     host or by the offer flow's files; the label is kept at `hello` and
///     handed on at one line, with the tail; a tail request goes out at one
///     line and is ended at one.
struct ReplyLinkHostStructureTests {
    typealias Sources = ApprovalChannelStructureTests.Sources
    typealias RecordPath = ApprovalRecordPathStructureTests
    typealias WholePin = DecisionSinkStructureTests.WholePin

    static let hostFile = "ReplyLinkHost.swift"
    static let testFiles = ["ReplyLinkHostTests.swift", "ReplyLinkHostStructureTests.swift"]

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        RecordPath.mutate(sources, name, transform)
    }

    /// `sources` with `old` in the host replaced by `new`, once.
    static func host(_ sources: Sources, _ old: String, _ new: String) -> Sources {
        mutate(sources, hostFile) { $0.replacingOccurrences(of: old, with: new) }
    }

    /// `sources` with `text` added at the end of `name`.
    static func appended(_ sources: Sources, _ name: String, _ text: String) -> Sources { mutate(sources, name) { $0 + text } }

    /// Every lock's failures for `sources` (`uncutPathSources`), by lock.
    static func failures(_ sources: Sources, _ check: (Sources) -> [String]) -> [String] { check(sources) }

    /// Runs `check` over each canary (it must fail) and each control (it
    /// must pass), after the tree (it must pass).
    static func expectCanaries(_ sources: Sources, _ check: (Sources) -> [String], canaries: [(String, Sources)], controls: [(String, Sources)]) {
        #expect(check(sources).isEmpty, "\(check(sources))")
        for (name, mutant) in canaries {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!check(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        for (name, control) in controls {
            #expect(control.map { $0.text } != sources.map { $0.text }, "control '\(name)' did not apply")
            #expect(check(control).isEmpty, "over-match, '\(name)': \(check(control))")
        }
    }

    /// The host's sites of `pattern`, in every scan copy, against `allowed`.
    static func hostSites(_ sources: Sources, _ pattern: String, _ allowed: [String: Int], _ rule: String) -> [String] {
        guard let host = sources.first(where: { $0.name == hostFile }) else { return ["\(hostFile) is not read — the lock would be vacuous"] }
        var failures: [String] = []
        for copy in LidGuardStructureTests.constructorScanCopies(host.text) {
            failures += RecordPath.siteFailures(pattern, in: copy, file: hostFile, allowed: allowed, rule: rule)
        }
        return RecordPath.unique(failures)
    }

    /// `pattern`'s sites in every source of the four targets, in every scan
    /// copy: the host's `allowed`, and none elsewhere.
    static func everywhereSites(_ sources: Sources, _ pattern: String, host allowed: [String: Int], _ rule: String) -> [String] {
        var failures: [String] = sources.contains(where: { $0.name == hostFile }) ? [] : ["\(hostFile) is not read — the lock would be vacuous"]
        for (name, text) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                failures += RecordPath.siteFailures(pattern, in: copy, file: name, allowed: name == hostFile ? allowed : [:], rule: rule)
            }
        }
        return RecordPath.unique(failures)
    }

    /// `pattern`'s sites in every source of the four targets, in every scan
    /// copy, against `allowed`, by file; a file it lists is there.
    static func sites(_ sources: Sources, _ pattern: String, _ allowed: [String: [String: Int]], _ rule: String) -> [String] {
        var failures: [String] = allowed.keys.filter { name in !sources.contains(where: { $0.name == name }) }
            .map { "\($0) is not read — the lock would be vacuous" }
        for (name, text) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                failures += RecordPath.siteFailures(pattern, in: copy, file: name, allowed: allowed[name] ?? [:], rule: rule)
            }
        }
        return RecordPath.unique(failures)
    }

    // MARK: - 1. Behind the Replies switch

    static let policyFile = "RepliesPolicy.swift"
    static let switchFile = "RepliesController.swift"
    /// The host's one construction: the app's slot, the table's own cap as
    /// the lifetime, which reads nothing, the offers' three sinks and the
    /// trip sink.
    // AMENDED (#388, deliberate): it hands the host its idle, tail and
    // status sinks (was: "It hands the host no `idle` and no `status` sink.").
    static let construction =
        "let host = ReplyLinkHost(socketPath: socketPath, keys: keys, lifetime: { ReplySlotTable.lifetimeCapSeconds }, idle: idleSink(flow, on: queue),"
        + " tail: tailSink(flow, on: queue), status: statusSink(flow, on: queue), halted: halted)"
    /// The controller's factory type and the end of `liveHost`'s head.
    // AMENDED (#388, deliberate): the factory takes the closure that tells
    // the policy of no pairing beside the trip sink (was: the trip sink
    // alone).
    // AMENDED (#425, deliberate): and between the two the closure that tells
    // it what became of an offer (was: the two alone).
    static let factoryLine = "typealias HostFactory = (_ unpaired: @escaping @Sendable () -> Void, _ offered: @escaping @Sendable (RepliesOfferReport) -> Void, "
        + "_ halted: @escaping @Sendable (ReplyLinkHost.Halt) -> Void) -> ReplyLinkHost"
    /// The host's name in its own file (its declaration and its audit's
    /// default) and in the Replies switch's two: the policy's two readings
    /// of what the host told; the controller's factory type, its one stored
    /// host, the one construction with its signature, the trip sink's type
    /// and the main actor's step. AMENDED (the Replies switch, deliberate):
    /// the switch's lines were none.
    // AMENDED (#388, deliberate): and the offer flow's one line, the host as
    // it reaches it, held weakly (was: the host's own file and the Replies
    // switch's two alone).
    static let hostNameSites: [String: [String: Int]] = [
        hostFile: [
            "final class ReplyLinkHost: @unchecked Sendable {": 1,
            "halted: @escaping (Halt) -> Void = { _ in }, audit: @escaping (Audit) -> Void = ReplyLinkHost.log,": 1,
        ],
        policyFile: ["init(_ halt: ReplyLinkHost.Halt) {": 1, "case halted(ReplyLinkHost.Halt)": 1],
        switchFile: [
            factoryLine: 2,
            "private var host: ReplyLinkHost?": 1, "halted: @escaping @Sendable (ReplyLinkHost.Halt) -> Void) -> ReplyLinkHost {": 2,
            construction: 1,
            "nonisolated static func haltSink(armedFile: String, controller: RepliesController) -> @Sendable (ReplyLinkHost.Halt) -> Void {": 1,
            "private func hostEnded(_ halt: ReplyLinkHost.Halt) {": 1,
        ],
        offerFlowFile: ["weak var host: ReplyLinkHost?": 1],
    ]
    /// #388: the offer flow's file, the one other source that names the host.
    static let offerFlowFile = "ReplyOfferFlow.swift"
    /// The controller's factory type names the host as its result: the one
    /// line but the construction the pattern of an alias reads.
    static let buildSites: [String: [String: Int]] = [switchFile: [
        construction: 1, factoryLine: 1]]

    /// `sources`: `uncutPathSources()` (Sources/NapCat by file name, the
    /// other three targets by path, so a namesake elsewhere is not the host).
    static func darkFailures(_ sources: Sources) -> [String] {
        sites(sources, #"\bReplyLinkHost\b"#, hostNameSites, "no source but the host's own file, the Replies switch's two and the offer flow's one line names the host")
            + sites(sources, RecordPath.constructionPattern("ReplyLinkHost") + "|" + RecordPath.indirectConstructionPattern("ReplyLinkHost"),
                    buildSites, "one line builds the host, the Replies controller's, however spelled")
    }

    @Test func theHostIsBuiltOnOneLineBehindTheSwitch() throws {
        let sources = try RecordPath.uncutPathSources()
        let app = "NapCatApp.swift"
        let canaries: [(String, Sources)] = [
            ("the app builds a host", Self.appended(sources, app, "\nlet zz = ReplyLinkHost(socketPath: p, keys: k, lifetime: { 600 })")),
            ("an initializer named", Self.appended(sources, app, "\nlet zz = ReplyLinkHost.init(socketPath: p, keys: k, lifetime: { 600 })")),
            ("an alias", Self.appended(sources, "MenuStateModel.swift", "\ntypealias ZZ = ReplyLinkHost")),
            ("an extension", Self.appended(sources, app, "\nextension ReplyLinkHost { static func zz() {} }")),
            ("its metatype", Self.appended(sources, app, "\nlet zz = ReplyLinkHost.self")),
            ("a backticked name", Self.appended(sources, app, "\nlet zz = `ReplyLinkHost`.lowestVersion")),
            ("named in a seam source", Self.appended(sources, "Sources/NapCatSeam/SeamSocket.swift", "\nlet zz: ReplyLinkHost? = nil")),
            ("a namesake in the wire's target", ApprovalChannelStructureTests.inserting(sources, "Sources/NapCatWire/" + Self.hostFile,
                                                                                         RecordPath.text(Self.hostFile, in: sources))),
            ("a second mention in its own file", Self.appended(sources, Self.hostFile, "\nenum ZZ { static let zz = ReplyLinkHost.Limits.standard }")),
            ("a host built in its own file", Self.appended(sources, Self.hostFile, "\nenum ZZ { static func zz(_ k: PairedKeyStore) -> Any { "
                                                     + "ReplyLinkHost(socketPath: \"zz\", keys: k, lifetime: { 600 }) } }")),
            // The Replies switch's own file: its one line, as it is.
            ("a second host in the switch's file", Self.appended(sources, Self.switchFile, "\nextension RepliesController { nonisolated static func zz("
                + "_ p: String, _ k: PairedKeyStore) -> Any { ReplyLinkHost(socketPath: p, keys: k, lifetime: { 600 }) } }")),
            // AMENDED (#388, deliberate): each of the three sinks left out
            // (was: an idle and a status sink handed over).
            ("the idle sink left out", Self.mutate(sources, Self.switchFile) { $0.replacingOccurrences(of: " idle: idleSink(flow, on: queue),", with: "") }),
            ("the tail sink left out", Self.mutate(sources, Self.switchFile) { $0.replacingOccurrences(of: " tail: tailSink(flow, on: queue),", with: "") }),
            ("the status sink left out", Self.mutate(sources, Self.switchFile) { $0.replacingOccurrences(of: " status: statusSink(flow, on: queue),", with: "") }),
            ("a lifetime that reads a store", Self.mutate(sources, Self.switchFile) {
                $0.replacingOccurrences(of: "lifetime: { ReplySlotTable.lifetimeCapSeconds }", with: "lifetime: { zzStoredSeconds() }") }),
            ("the host named in the offer flow again", Self.appended(sources, Self.offerFlowFile, "\nlet zz: ReplyLinkHost? = nil")),
            ("the host named in the policy again", Self.appended(sources, Self.policyFile, "\nlet zz: ReplyLinkHost? = nil")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain it", Self.appended(sources, "MenuStateModel.swift", "\nlet replyLinkHostCount = 0, ZZReplyLinkHost = 1, ReplyLinkHosts = 2"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never ReplyLinkHost(socketPath:), never typealias ZZ = ReplyLinkHost"))),
        ]
        Self.expectCanaries(sources, Self.darkFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 2. Imports and names

    static let imports: [String] = ["import Dispatch", "import NapCatSeam", "import NapCatWire", "import os"]

    /// What the host names nothing of, by kind (split where a list of live
    /// names would read a whole one).
    static let bannedNames: [(kind: String, pattern: String)] = [
        ("Security", #"\bSecurity\b|\bSec[A-Z]\w*|\bkSec\w*"#),
        ("CloudKit", #"\bCloudKit\b|\bCK[A-Z]\w*"#),
        ("the signer or the enclave", #"\b(?:MacSigner|MacEnclaveSigner|MacKey\w*|SecureEnclave|LAContext|LocalAuthentication)\b"#),
        ("coding, files or preferences", ReplySlotTableTests.persistencePattern),
        ("a process", #"\b(?:Pro"# + #"cess|NS"# + #"Task|posix"# + #"_spawn\w*|fork|execv\w*|system)\b"#),
        ("the network", #"\b(?:URLSession\w*|URLRequest|NWConnection|NWListener|NWEndpoint|Network|CFSocket\w*|CFStream\w*|getaddrinfo|connect)\b"#),
        ("the environment", #"\b(?:ProcessInfo|getenv|setenv|unsetenv|environ)\b"#),
        ("a home", #"\b(?:NSHome"# + #"Directory|homeDirectory\w*|getpw\w*|SeamPaths|NSSearchPathForDirectoriesInDomains|applicationSupportDirectory)\b"#),
        ("a token or a code check", #"\b(?:audit_token\w*|SecCode\w*|SecStaticCode\w*|SecTask\w*|csops\w*|LOCAL_PEER\w*|proc_pidpath|getsockopt|codeSigning\w*)\b"#),
    ]

    /// The host's import lines, as written.
    static func importLines(_ text: String) -> [String] {
        RecordPath.matches(#"(?m)^[ \t]*(?:@\w+[ \t]+)?import\b[^\n]*"#, in: text).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// `sources`: `uncutPathSources()`.
    static func nameFailures(_ sources: Sources) -> [String] {
        let text: String = RecordPath.text(hostFile, in: sources)
        guard text.contains("final class ReplyLinkHost") else { return ["\(hostFile) is not read — the lock would be vacuous"] }
        var failures: [String] = []
        if importLines(text) != imports { failures.append("the host imports exactly \(imports): read \(importLines(text))") }
        for copy in LidGuardStructureTests.constructorScanCopies(LidGuardStructureTests.codeOnly(text)) {
            for banned in bannedNames where RecordPath.hits(banned.pattern, in: copy) {
                failures.append("the host names \(banned.kind): \(RecordPath.matches(banned.pattern, in: copy))")
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func theHostsImportsAreExactAndItNamesNoLiveDoor() throws {
        let sources = try RecordPath.uncutPathSources()
        let head: String = "final class ReplyLinkHost: @unchecked Sendable {\n"
        #expect(RecordPath.text(Self.hostFile, in: sources).contains(head), "vacuity: the canaries' anchor")
        let inside: (String) -> Sources = { line in Self.host(sources, head, head + "    " + line + "\n") }
        let canaries: [(String, Sources)] = [
            ("Security imported", Self.host(sources, "import Dispatch\n", "import Dispatch\nimport Security\n")),
            ("Foundation imported", Self.host(sources, "import Dispatch\n", "import Dispatch\nimport Foundation\n")),
            ("CloudKit imported, with an attribute", Self.host(sources, "import os\n", "import os\n@preconcurrency import CloudKit\n")),
            ("a keychain call", inside("static let zz = SecKeyCreateRandomKey")),
            ("a record", inside("static let zz: CKRecord? = nil")),
            ("the signer", inside("static let zz = MacSigner.self")),
            ("the enclave", inside("static let zz = SecureEnclave.isAvailable")),
            ("a preference", inside("static let zz = CFPreferencesCopyAppValue")),
            ("a file", inside("static let zz = FileManager.default")),
            ("a coder", inside("static let zz = JSONEncoder()")),
            ("a process", inside("static let zz = Pro" + "cess()")),
            ("the network", inside("static let zz = URLSession.shared")),
            ("the environment", inside("static let zz = ProcessInfo.processInfo.environment")),
            ("a home", inside("static let zz = SeamPaths.directoryRelativePath")),
            ("a token read", inside("static let zz = LOCAL_PEER" + "TOKEN")),
            ("a code check", inside("static let zz = SecStaticCodeCreateWithPath")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain them", inside("static let processedCount = 0, networked = false, homely = 1, systematic = 2, connected = 3")),
            ("a whole-line comment", Self.host(sources, head, head
                + LidGuardStructureTests.wholeLineCommentsRemoved("    /// never import Security, never FileManager, never URLSession\n"))),
        ]
        Self.expectCanaries(sources, Self.nameFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 3. Five write sites

    static let byeLine = "writable(id)?.send(ReplyFrames.line(.bye, form: .link))"
    static let prepareLine = "writable(id)?.send(ReplyFrames.line(.prepare(slot: slot, digest: sum), form: .link))"
    static let textLine = "writable(payload.link)?.send(ReplyFrames.line(.replyText(slot: slot, text: text), form: .link))"
    static let cancelLine = "writable(id)?.send(ReplyFrames.line(.cancel(slot: slot), form: .link))"
    static let requestLine = "writable(id)?.send(ReplyFrames.line(.tailRequest, form: .link))"
    // AMENDED (#388, deliberate): the tail request's line joins (was: four).
    static let writeSites: [String: Int] = [requestLine: 1, byeLine: 1, prepareLine: 1, textLine: 1, cancelLine: 1]
    static let writableSites: [String: Int] = writeSites.merging(["private func writable(_ id: ReplyLinkID) -> SeamConnection? {": 1]) { $1 }

    /// `sources`: `uncutPathSources()`.
    static func writeFailures(_ sources: Sources) -> [String] {
        hostSites(sources, #"\bsend\b"#, writeSites, "the host writes to a link at five lines alone: the tail request, prepare, the reply's text, cancel and bye")
            + hostSites(sources, #"\bwritable\b"#, writableSites, "every write goes through the one door that reads the switch")
    }

    @Test func theHostWritesAtFiveLinesAlone() throws {
        let sources = try RecordPath.uncutPathSources()
        let closeHandler: String = "        close(id, at: now())\n"
        let stopTail: String = "        listener?.stop()\n"
        let accepted: String = "        timer.resume()\n"
        for anchor in [closeHandler, stopTail, accepted] {
            #expect(RecordPath.text(Self.hostFile, in: sources).contains(anchor), "vacuity: '\(anchor)' is in the host")
        }
        let canaries: [(String, Sources)] = [
            ("a write in the close handler", Self.host(sources, closeHandler, "        links[id]?.connection.send(\"{}\")\n" + closeHandler)),
            ("a write in the stop", Self.host(sources, stopTail, stopTail
                + "        for link in links.values { link.connection.send(ReplyFrames.line(.bye, form: .link)) }\n")),
            ("a write at accept", Self.host(sources, accepted, accepted + "        connection.send(ReplyFrames.line(.bye, form: .link))\n")),
            // AMENDED (#388, deliberate): the request has its own line now
            // (was: a frame the host never writes).
            ("the tail request written at a second place", Self.host(sources, "            audit(.helloRefused)\n",
                                                         "            audit(.helloRefused)\n            writable(id)?.send(ReplyFrames.line(.tailRequest, form: .link))\n")),
            ("a sixth write through the door", Self.host(sources, accepted, accepted + "        writable(id)?.send(ReplyFrames.line(.stop, form: .link))\n")),
            ("the send backticked", Self.host(sources, Self.byeLine, "writable(id)?.`send`(ReplyFrames.line(.bye, form: .link))")),
            ("the send taken unapplied", Self.appended(sources, Self.hostFile, "\nenum ZZ { static let zz = SeamConnection.send }")),
            ("a write around the door", Self.host(sources, Self.byeLine, "links[id]?.connection.send(ReplyFrames.line(.bye, form: .link))")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.appended(sources, Self.hostFile, "\nenum ZZ { static let sendCount = 0, resend = 1, isSendable = true, writableCount = 2 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never connection.send(frame), never writable(id)"))),
        ]
        Self.expectCanaries(sources, Self.writeFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 4. The reply's text has one reader

    static let textReader = "guard let slot = ReplyFrames.Slot(payload.slot.bytes), let text = ReplyFrames.ReplyText(payload.text) else {"
    static let payloadSites: [String: Int] = [
        "case .commitText(let payload):": 1, textReader: 2, "unwritable(payload.link, at: reading)": 1, textLine: 1,
    ]
    /// The text's arm, whole, as the executor's pin holds it too.
    static let textArm: String = "case .commitText(let payload): " + textReader + " unwritable(payload.link, at: reading) continue } " + textLine

    /// `sources`: `uncutPathSources()`.
    static func textFailures(_ sources: Sources) -> [String] {
        var failures: [String] = hostSites(sources, #"\bpayload\b"#, payloadSites, "the payload of the text is read in its one arm")
            + hostSites(sources, #"\.\s*text\b"#, [textReader: 1], "the reply's text has one reader: the line before its one write")
            + hostSites(sources, #"\.\s*replyText\s*\("#, [textLine: 1], "the text's frame is built on its write line alone")
        let flat: String = MenuPanelStructureTests.flat(LidGuardStructureTests.codeOnly(RecordPath.text(hostFile, in: sources)))
        if ApprovalChannelStructureTests.count(textArm, in: flat) != 1 { failures.append("the text's arm is the host's, once, whole") }
        return failures
    }

    @Test func theReplysTextHasOneReader() throws {
        let sources = try RecordPath.uncutPathSources()
        let canaries: [(String, Sources)] = [
            ("the text kept in a property", Self.host(sources, "            case .commitText(let payload):\n",
                                                      "            case .commitText(let payload):\n                zzKept = payload.text\n")),
            ("a second reader", Self.host(sources, "                    unwritable(payload.link, at: reading)\n",
                                          "                    audit(.unwritable)\n                    _ = payload.text.count\n                    unwritable(payload.link, at: reading)\n")),
            ("the text on the prepare line", Self.host(sources, Self.prepareLine,
                                                       "writable(id)?.send(ReplyFrames.line(.replyText(slot: slot, text: ReplyFrames.ReplyText([1])!), form: .link))")),
            ("written twice", Self.host(sources, "                " + Self.textLine + "\n", "                " + Self.textLine + "\n                " + Self.textLine + "\n")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.appended(sources, Self.hostFile, "\nenum ZZ { static let payloadCount = 0, textCount = 1 }")),
        ]
        Self.expectCanaries(sources, Self.textFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 5. One table

    // AMENDED (#388, deliberate): the table reads the switch (was: the
    // latch).
    static let tableLine: String =
        "private lazy var table: ReplySlotTable = ReplySlotTable(repliesOn: { [weak self] in self?.isOn == true }, lifetime: lifetime)"
    static let slotsLine = "let holding: Bool = !table.slots.isEmpty"
    /// The audit's line for an event with no live slot: its code alone.
    static let noSlotLine = "case .table(.ignored(_, .noSlot)): ReplySlotAudit.ignored(nil, .noSlot).code"
    static let tableSites: [String: Int] = [
        tableLine: 1, slotsLine: 1, "case table(ReplySlotAudit)": 1, "case .table(let line): line.code": 1, noSlotLine: 1,
        "let (answer, step) = table.mint(on: binding, sessionID: Self.claimText(claim), shown: shown, now: reading)": 1,
        "let step = table.apply(event, now: reading)": 1, "for line in step.audit { audit(.table(line)) }": 1,
        "let slot = ReplySlotID(hex: evidence.slot).flatMap { table.openSlot($0) }": 1,
    ]
    static let slotsFile = ReplySlotTableTests.slotsFile

    /// `sources`: `uncutPathSources()`.
    static func tableFailures(_ sources: Sources) -> [String] {
        var failures: [String] = everywhereSites(sources, RecordPath.constructionPattern("ReplySlotTable") + "|"
                                                 + RecordPath.indirectConstructionPattern("ReplySlotTable"), host: [tableLine: 1],
                                                 "the one table is built once, by the host's one stored property")
        failures += hostSites(sources, #"\bReplySlotTable\b"#, [tableLine: 2], "the host keeps the table in one stored property")
        failures += hostSites(sources, #"\btable\b"#, tableSites, "the table's property is named at its pinned lines alone: never copied or handed out")
        for (name, text) in sources where name != slotsFile {
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                failures += RecordPath.siteFailures(#"\.\s*slots\b"#, in: copy, file: name, allowed: name == hostFile ? [slotsLine: 1] : [:],
                                                    rule: "the table's slots are read outside its file at the tick's one check")
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func theHostHoldsOneTable() throws {
        let sources = try RecordPath.uncutPathSources()
        let tick: String = "    private func ticked() {\n"
        #expect(RecordPath.text(Self.hostFile, in: sources).contains(tick), "vacuity: the canaries' anchor")
        let canaries: [(String, Sources)] = [
            ("a second table", Self.host(sources, tick, "    private var zzTable = ReplySlotTable(repliesOn: { true }, lifetime: { 600 })\n" + tick)),
            ("the table copied", Self.host(sources, tick, tick + "        let zz = table\n")),
            ("the table handed out", Self.host(sources, tick, "    var zzTable: ReplySlotTable { table }\n" + tick)),
            ("slots read again", Self.host(sources, tick, tick + "        guard table.slots.count < 9 else { return }\n")),
            ("slots read in the app", Self.appended(sources, "MenuStateModel.swift", "\nfunc zz(_ t: ReplySlotTable) -> Int { t.slots.count }")),
            ("a table built in the app", Self.appended(sources, "NapCatApp.swift", "\nlet zz = ReplySlotTable.init(repliesOn: { true }, lifetime: { 600 })")),
            ("the line for no live slot given its slot", Self.host(sources, "            " + Self.noSlotLine + "\n", "")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.appended(sources, Self.hostFile, "\nenum ZZ { static let tableCount = 0, slotsSeen = 1, zzReplySlotTable = 2 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never let copy = table, never table.slots"))),
        ]
        Self.expectCanaries(sources, Self.tableFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 6. The road, whole

    static let heardWhole: String = [
        "mismatch static func heard(_ code: ReplyFrames.TripCode) -> Halt { switch code { case .command: .command",
        "case .kept: .kept case .late: .late case .mismatch: .mismatch } }",
    ].joined(separator: " ")
    // AMENDED (#388, deliberate): the stops are read as the latch goes on
    // (was: the latch alone).
    static let startWhole: String = [
        "} func start() -> Bool { dispatchPrecondition(condition: .notOnQueue(queue)) return queue.sync { guard",
        "listener?.start(onConnection: { [weak self] in self?.accept($0) }, onRefused: { [weak self] in",
        "self?.peerRefused() }) == true else { return false } startedAt = stops.all running = true return true } }",
    ].joined(separator: " ")
    // AMENDED (#388, deliberate): the stop is counted on the caller's thread
    // before the wait (was: the wait alone).
    static let killWhole: String = [
        "} func kill(_ cause: ReplyKillCause) { dispatchPrecondition(condition: .notOnQueue(queue)) let silent: Int =",
        "cause.asksForStatus ? 0 : 1 stopCounts.withLock { $0.all += 1; $0.withNoStatus += silent } queue.sync {",
        "stopAll(cause) } }",
    ].joined(separator: " ")
    // AMENDED (#388, deliberate): the door reads the standing and the episode
    // it is called for (was: the standing alone); and its first guard reads
    // the switch (was: the latch).
    static let mintWhole: String = [
        "} func mint(on id: ReplyLinkID, episode: Int, shown: [UInt8]) -> ReplyMint? {",
        "dispatchPrecondition(condition: .notOnQueue(queue)) return queue.sync { guard isOn else { return",
        "refuseDoor(.notRunning) } guard let link = links[id] else { return refuseDoor(.noLink) } guard",
        "link.admitted, let claim = link.claim else { return refuseDoor(.noHello) } guard link.idle, link.episode",
        "== episode else { return refuseDoor(.notIdle) } let reading = now()",
        "let binding = ReplyLinkBinding(link: id, conversation: link.conversation, episode: link.episode) let",
        "(answer, step) = table.mint(on: binding, sessionID: Self.claimText(claim), shown: shown, now: reading)",
        "if case .minted = answer { links[id]?.stray = 0 } execute(step, at: reading) return answer } }",
    ].joined(separator: " ")
    static let askTailWhole: String = [
        "} func askTail(on id: ReplyLinkID, episode: Int) { queue.async { [weak self] in self?.requestTail(on: id,",
        "episode: episode) } }",
    ].joined(separator: " ")
    static let receiveWhole: String = [
        "} func receive(_ evidence: ReplyEvidence) { queue.async { [weak self] in self?.hand(evidence) } }",
    ].joined(separator: " ")
    static let screenedWhole: String = [
        "} private func screened(_ descriptor: Int32) -> SeamPeer? { let at = now().continuous accepts.removeAll",
        "{ $0.duration(to: at) >= .seconds(1) } guard accepts.allSatisfy({ $0.duration(to: at) >= .zero }),",
        "accepts.count < limits.acceptsPerSecond else { atLimit = true return nil } accepts.append(at) return",
        "peerReader(descriptor) }",
    ].joined(separator: " ")
    static let peerRefusedWhole: String = [
        "} private func peerRefused() { audit(atLimit ? .acceptLimit : .peerRefused) atLimit = false }",
    ].joined(separator: " ")
    static let acceptWhole: String = [
        "} private func accept(_ connection: SeamConnection) { guard links.count < limits.maxLinks else {",
        "connection.close() return audit(.linkLimit) } lastLink += 1 let id = ReplyLinkID(value: lastLink) let",
        "timer = DispatchSource.makeTimerSource(queue: queue) timer.setEventHandler { [weak self] in",
        "self?.helloLate(id) } timer.schedule(deadline: .now() + limits.helloSeconds) links[id] =",
        "Link(connection: connection, helloTimer: timer) connection.start(onLine: { [weak self] in self?.take($0,",
        "on: id) }, onClose: { [weak self] in self?.ended(id) }) timer.resume() }",
    ].joined(separator: " ")
    static let helloLateWhole: String = [
        "} private func helloLate(_ id: ReplyLinkID) { guard let link = links[id], !link.admitted else { return }",
        "audit(.helloLate) badFrame(id, at: now()) }",
    ].joined(separator: " ")
    static let takeWhole: String = [
        "} private func take(_ line: [UInt8], on id: ReplyLinkID) { guard let link = links[id] else { return }",
        "let reading = now() let read = ReplyFrames.read(line, form: .link, sentBy: .session) guard link.admitted",
        "else { return greet(read, on: id, at: reading) } switch read { case .frame(let frame): handle(frame, on:",
        "id, at: reading) case .anotherVersion: audit(.badFrame) badFrame(id, at: reading) case .refused(let",
        "reason): audit(.lineRefused(reason)) badFrame(id, at: reading) } }",
    ].joined(separator: " ")
    // AMENDED (#388, deliberate): the label of an admitted `hello` is kept
    // (was: its session ID alone).
    static let greetWhole: String = [
        "} private func greet(_ read: ReplyFrames.Reading, on id: ReplyLinkID, at reading: ReplyClockReading) {",
        "switch read { case .frame(.hello(let hello)) where Self.admits(hello, lowest: Self.lowestVersion,",
        "refused: Self.refusedVersions): links[id]?.helloTimer?.cancel() links[id]?.helloTimer = nil",
        "links[id]?.admitted = true links[id]?.claim = hello.session links[id]?.label = hello.label audit(.admitted) case .frame(.hello),",
        ".anotherVersion: audit(.helloRefused) writable(id)?.send(ReplyFrames.line(.bye, form: .link))",
        "badFrame(id, at: reading) case .frame: audit(.beforeHello) badFrame(id, at: reading) case .refused(let",
        "reason): audit(.lineRefused(reason)) badFrame(id, at: reading) } }",
    ].joined(separator: " ")
    // AMENDED (#388, deliberate): the idle sink gets the handle and the
    // episode the report just raised (was: the handle alone); and a `tail`
    // has its own arm (was: a bad frame, which it still is with no request
    // out).
    // AMENDED (#429, deliberate): the tail's arm hands the sink nil beside
    // the label and the tail (was: the two alone).
    static let handleWhole: String = [
        "} private func handle(_ frame: ReplyFrame, on id: ReplyLinkID, at reading: ReplyClockReading) { switch",
        "frame { case .hello, .tailRequest, .prepare, .replyText, .cancel, .bye: audit(.badFrame)",
        "badFrame(id, at: reading) case .tail(let end): guard let link = links[id], let asked = link.asked else {",
        "audit(.badFrame) return badFrame(id, at: reading) } links[id]?.asked = nil guard link.idle, link.episode",
        "== asked else { return audit(.tailDropped) } tail(id, asked, nil, link.label, end.bytes)",
        "case .turnEnd(let session): links[id]?.episode += 1 links[id]?.claim = session",
        "links[id]?.idle = true if let link = links[id] { idle(id, link.episode) }",
        "case .state: links[id]?.idle = false apply(.withdrawal(id, .leftIdle),",
        "at: reading) case .busy: links[id]?.idle = false apply(.withdrawal(id, .turnStarted), at: reading) case",
        ".local: links[id]?.idle = false apply(.local(id, .prompt), at: reading) case .command: links[id]?.idle",
        "= false apply(.local(id, .command), at: reading) case .stop: links[id]?.idle = false apply(.local(id,",
        ".stop), at: reading) case .conversationSwap: links[id]?.conversation += 1 links[id]?.idle = false",
        "apply(.withdrawal(id, .conversationSwapped), at: reading) case .receive: links[id]?.idle = false",
        "apply(.withdrawal(id, .deliveryReceived), at: reading) case .end: links[id]?.conversation += 1",
        "links[id]?.idle = false apply(.withdrawal(id, .sessionEnded), at: reading) case",
        ".ready(let slot, let session): guard let slotID = Self.slotID(slot), let link = links[id] else { return",
        "badFrame(id, at: reading) } let binding = ReplyLinkBinding(link: id, conversation: link.conversation,",
        "episode: link.episode) answered(.ready(slotID, binding, sessionID: Self.claimText(session)), on: id, at:",
        "reading) case .notReady(let slot): guard let slotID = Self.slotID(slot) else { return badFrame(id, at:",
        "reading) } answered(.notReady(slotID, link: id), on: id, at: reading) case .result(let slot, let",
        "dropped): guard let slotID = Self.slotID(slot) else { return badFrame(id, at: reading) } if let dropped",
        "{ audit(.dropped(dropped)) } answered(.result(slotID, link: id, dropped == nil ? .started : .dropped),",
        "on: id, at: reading) case .trip(let code): apply(.trip(id), at: reading, heard: code) } }",
    ].joined(separator: " ")
    static let offerEndedWhole: String = [
        "} func offerEnded(_ slot: ReplySlotID, _ how: ReplyOfferEnd) { queue.async { [weak self] in",
        "self?.endOffer(slot, how) } }",
    ].joined(separator: " ")
    static let endOfferWhole: String = [
        "} private func endOffer(_ slot: ReplySlotID, _ how: ReplyOfferEnd) { guard isOn else { return",
        "audit(.offerIdle) } apply(.offerEnded(slot, how), at: now()) }",
    ].joined(separator: " ")
    static let recordRefusedWhole: String =
        "} func recordRefused(_ slot: ReplySlotID) { queue.async { [weak self] in self?.refuseRecord(slot) } }"
    static let refuseRecordWhole: String = [
        "} private func refuseRecord(_ slot: ReplySlotID) { guard isOn else { return audit(.recordIdle) }",
        "apply(.unverified(slot), at: now()) }",
    ].joined(separator: " ")
    // AMENDED (#429, deliberate): each refusal goes to the one line that
    // writes its code and tells the tail sink why (was: its code alone).
    static let requestTailWhole: String = [
        "} private func requestTail(on id: ReplyLinkID, episode: Int) { guard isOn else { return",
        "refuseTail(.notRunning, on: id, episode: episode) } guard let link = links[id] else { return refuseTail(.noLink, on: id, episode: episode)",
        "} guard link.admitted else { return refuseTail(.noHello, on: id, episode: episode) } guard link.idle, link.episode ==",
        "episode else { return refuseTail(.notIdle, on: id, episode: episode) } guard link.asked == nil else { return",
        "refuseTail(.requestOut, on: id, episode: episode) } links[id]?.asked = episode",
        "writable(id)?.send(ReplyFrames.line(.tailRequest, form: .link)) }",
    ].joined(separator: " ")
    static let answeredWhole: String = [
        "} private func answered(_ event: ReplySlotEvent, on id: ReplyLinkID, at reading: ReplyClockReading) {",
        "let step = apply(event, at: reading) guard step.audit.contains(where: { if case .ignored(_, .noSlot) =",
        "$0 { true } else { false } }), links[id] != nil else { return } links[id]?.stray += 1 guard let stray =",
        "links[id]?.stray, stray > limits.strayFrames else { return } audit(.strayFrames) badFrame(id, at:",
        "reading) }",
    ].joined(separator: " ")
    static let claimTextWhole: String = [
        "} private static func claimText(_ claim: ReplyFrames.SessionID) -> String {",
        "ReplyFrames.line(.turnEnd(session: claim), form: .link) }",
    ].joined(separator: " ")
    static let applyWhole: String = [
        "} @discardableResult private func apply(_ event: ReplySlotEvent, at reading: ReplyClockReading, heard",
        "code: ReplyFrames.TripCode? = nil) -> ReplySlotStep { let step = table.apply(event, now: reading)",
        "execute(step, at: reading, heard: code) return step }",
    ].joined(separator: " ")
    static let repliesOffRuleWhole: String = [
        "} static func repliesOffRule(_ step: ReplySlotStep, heard code: ReplyFrames.TripCode?) -> Halt? { if",
        "step.effects.contains(.killPath) { return code.map(Halt.heard) ?? .noWord } let unconfirmed: Bool =",
        "step.audit.contains { line in guard case .ended(_, .unconfirmed, let cause) = line else { return false }",
        "if case .kill = cause { return false } return true } return unconfirmed ? .noWord : nil }",
    ].joined(separator: " ")
    static let executeWhole: String = [
        "} private func execute(_ step: ReplySlotStep, at reading: ReplyClockReading, heard code:",
        "ReplyFrames.TripCode? = nil) { let halt: Halt? = Self.repliesOffRule(step, heard: code) for line in",
        "step.audit { audit(.table(line)) } for effect in step.effects { switch effect { case .prepare(let",
        "slotID, let id, let digest): guard let slot = ReplyFrames.Slot(slotID.bytes), let sum =",
        "ReplyFrames.Digest(digest) else { unwritable(id, at: reading); continue }",
        "writable(id)?.send(ReplyFrames.line(.prepare(slot: slot, digest: sum), form: .link)) case",
        ".commitText(let payload): guard let slot = ReplyFrames.Slot(payload.slot.bytes), let text =",
        "ReplyFrames.ReplyText(payload.text) else { unwritable(payload.link, at: reading) continue }",
        "writable(payload.link)?.send(ReplyFrames.line(.replyText(slot: slot, text: text), form: .link)) case",
        ".cancel(let slotID, let id): guard let slot = ReplyFrames.Slot(slotID.bytes) else { unwritable(id, at:",
        "reading); continue } writable(id)?.send(ReplyFrames.line(.cancel(slot: slot), form: .link)) case",
        ".closeLink(let id): close(id, at: reading) case .status(let slotID, let statusCode, let reply):",
        "status(slotID, statusCode, reply) case .killPath: if let halt { repliesOff(halt) } } } if let halt {",
        "repliesOff(halt) } tickWhileHolding() }",
    ].joined(separator: " ")
    static let repliesOffWhole: String = [
        "} private func repliesOff(_ halt: Halt) { guard running else { return } stopAll(.repliesOff)",
        "audit(.halted(halt)) halted(halt) }",
    ].joined(separator: " ")
    // AMENDED (#388, deliberate): the write door reads the switch (was: the
    // latch).
    static let writableWhole: String = [
        "} private func writable(_ id: ReplyLinkID) -> SeamConnection? { guard isOn else { return nil } return",
        "links[id]?.connection }",
    ].joined(separator: " ")
    static let badFrameWhole: String = [
        "} private func badFrame(_ id: ReplyLinkID, at reading: ReplyClockReading) { guard links[id] != nil else",
        "{ return } links[id]?.told = true apply(.linkEnded(id, .badFrame), at: reading) }",
    ].joined(separator: " ")
    static let closeWhole: String = [
        "} private func close(_ id: ReplyLinkID, at reading: ReplyClockReading) { guard let link =",
        "links.removeValue(forKey: id) else { return } link.helloTimer?.cancel() link.connection.close() if",
        "!link.told { apply(.linkEnded(id, .closed), at: reading) } }",
    ].joined(separator: " ")
    static let endedWhole: String = [
        "} private func ended(_ id: ReplyLinkID) { close(id, at: now()) }",
    ].joined(separator: " ")
    // AMENDED (#388, deliberate): the stop is counted right after the latch
    // goes off, before the table's kill (was: not counted).
    static let stopAllWhole: String = [
        "} private func stopAll(_ cause: ReplyKillCause) { running = false stopCounts.withLock { $0.all += 1 } let reading = now()",
        "apply(.kill(cause), at: reading) for id in links.keys.sorted(by: { $0.value < $1.value }) { close(id,",
        "at: reading) } tickTimer?.cancel() tickTimer = nil listener?.stop() }",
    ].joined(separator: " ")
    static let tickWhileHoldingWhole: String = [
        "} private func tickWhileHolding() { let holding: Bool = !table.slots.isEmpty if holding, tickTimer ==",
        "nil { let timer = DispatchSource.makeTimerSource(queue: queue) timer.setEventHandler { [weak self] in",
        "self?.ticked() } timer.schedule(deadline: .now() + limits.tickInterval, repeating: limits.tickInterval)",
        "tickTimer = timer timer.resume() } else if !holding, let timer = tickTimer { timer.cancel() tickTimer =",
        "nil } }",
    ].joined(separator: " ")
    // AMENDED (#388, deliberate): the evidence door's first step reads the
    // switch (was: the latch).
    static let handWhole: String = [
        "} private func hand(_ evidence: ReplyEvidence) { guard isOn else { return audit(.evidenceIdle) }",
        "guard verifying < limits.maxEvidences else { return audit(.evidenceFull) } verifying += 1 let slot =",
        "ReplySlotID(hex: evidence.slot).flatMap { table.openSlot($0) } let keys = self.keys verifyQueue.async {",
        "[weak self] in var lines: [ReplyVerifierAudit] = [] let result = ReplyVerifier.verify(evidence, slot:",
        "slot, keys: keys) { lines.append($0) } let refusals = lines self?.queue.async { [weak self] in",
        "self?.settle(result, refusals, named: evidence.slot) } } }",
    ].joined(separator: " ")
    static let settleWhole: String = [
        "} private func settle(_ result: ReplyVerification, _ refusals: [ReplyVerifierAudit], named slot: String)",
        "{ verifying -= 1 for line in refusals { audit(.verifier(line)) } let reading = now() switch result {",
        "case .accepted(let reply): apply(.reply(reply), at: reading) case .refused: if let id = ReplySlotID(hex:",
        "slot) { apply(.unverified(id), at: reading) } } }",
    ].joined(separator: " ")

    /// The host's road, whole (each from the token before it): the trip
    /// code's map, the doors (start, the stop, the mint, the evidence), the
    /// peer reader's wrapper and its refusal, the accept and the `hello`
    /// limit, the frame's reading, `hello`, the frame switch and a slot's
    /// answer, the claim's text, an event applied, the Replies-off rule, the
    /// executor and the Replies-off path, the write door, a bad frame, a
    /// close, a link's own end, part 1, the tick, and the verify hop's two
    /// steps on the host's queue. AMENDED (#388, deliberate): the tail
    /// door and its step join, then the offer door and its step.
    // AMENDED (#395, deliberate): the door for a record that does not read
    // as a reply and its step join, thirty-two pins (was: thirty).
    static let pins: [WholePin] = [
        (hostFile, #"\bfunc\s+heard\b"#, heardWhole), (hostFile, #"\bfunc\s+start\b"#, startWhole),
        (hostFile, #"\bfunc\s+kill\b"#, killWhole), (hostFile, #"\bfunc\s+mint\b"#, mintWhole),
        (hostFile, #"\bfunc\s+receive\b"#, receiveWhole), (hostFile, #"\bfunc\s+screened\b"#, screenedWhole),
        (hostFile, #"\bfunc\s+peerRefused\b"#, peerRefusedWhole), (hostFile, #"\bfunc\s+accept\b"#, acceptWhole),
        (hostFile, #"\bfunc\s+helloLate\b"#, helloLateWhole), (hostFile, #"\bfunc\s+take\b"#, takeWhole),
        (hostFile, #"\bfunc\s+greet\b"#, greetWhole), (hostFile, #"\bfunc\s+handle\b"#, handleWhole),
        (hostFile, #"\bfunc\s+answered\b"#, answeredWhole), (hostFile, #"\bfunc\s+claimText\b"#, claimTextWhole),
        (hostFile, #"\bfunc\s+apply\b"#, applyWhole), (hostFile, #"\bfunc\s+repliesOffRule\b"#, repliesOffRuleWhole),
        (hostFile, #"\bfunc\s+execute\b"#, executeWhole), (hostFile, #"\bfunc\s+repliesOff\b"#, repliesOffWhole),
        (hostFile, #"\bfunc\s+writable\b"#, writableWhole), (hostFile, #"\bfunc\s+badFrame\b"#, badFrameWhole),
        (hostFile, #"\bfunc\s+close\b"#, closeWhole), (hostFile, #"\bfunc\s+ended\b"#, endedWhole),
        (hostFile, #"\bfunc\s+stopAll\b"#, stopAllWhole), (hostFile, #"\bfunc\s+tickWhileHolding\b"#, tickWhileHoldingWhole),
        (hostFile, #"\bfunc\s+hand\b"#, handWhole), (hostFile, #"\bfunc\s+settle\b"#, settleWhole),
        (hostFile, #"\bfunc\s+askTail\b"#, askTailWhole), (hostFile, #"\bfunc\s+requestTail\b"#, requestTailWhole),
        (hostFile, #"\bfunc\s+offerEnded\b"#, offerEndedWhole), (hostFile, #"\bfunc\s+endOffer\b"#, endOfferWhole),
        (hostFile, #"\bfunc\s+recordRefused\b"#, recordRefusedWhole), (hostFile, #"\bfunc\s+refuseRecord\b"#, refuseRecordWhole),
    ]

    /// A canary per pin, each caught by its own pin alone among the host's:
    /// (the pin's declaration, its name, the old text, the new).
    static let pinCanaries: [(declared: String, name: String, old: String, new: String)] = [
        ("heard", "a trip code told as another", "            case .late: .late\n", "            case .late: .kept\n"),
        ("start", "the switch on whatever the listener answers", "}) == true else { return false }", "}) != nil else { return false }"),
        ("kill", "the stop's cause replaced", "        queue.sync { stopAll(cause) }\n", "        queue.sync { stopAll(.quit) }\n"),
        // AMENDED (#388, deliberate): the plant takes out the guard as it now
        // stands (was: the guard of the standing alone).
        ("mint", "a mint for a link that has not reported idle",
         "            guard link.idle, link.episode == episode else { return refuseDoor(.notIdle) }\n", ""),
        ("receive", "the hop's first step taken on the caller's queue", "        queue.async { [weak self] in self?.hand(evidence) }\n",
         "        queue.sync { hand(evidence) }\n"),
        ("screened", "an accept not counted", "        accepts.append(at)\n", ""),
        ("peerRefused", "the limit's mark kept", "        atLimit = false\n", ""),
        ("accept", "a link past the cap", "        guard links.count < limits.maxLinks else {\n", "        guard links.count <= limits.maxLinks else {\n"),
        ("helloLate", "an admitted link closed by the hello limit", "        guard let link = links[id], !link.admitted else { return }\n",
         "        guard links[id] != nil else { return }\n"),
        ("take", "a hello of another version after hello kept", "        case .anotherVersion:\n            audit(.badFrame)\n            badFrame(id, at: reading)\n",
         "        case .anotherVersion:\n            audit(.badFrame)\n"),
        ("greet", "an idle report taken from hello", "            links[id]?.admitted = true\n",
         "            links[id]?.admitted = true\n            links[id]?.idle = true\n"),
        ("handle", "the episode not raised at an idle report", "            links[id]?.episode += 1\n", ""),
        ("answered", "one more frame for no slot kept", "stray > limits.strayFrames else { return }", "stray > limits.strayFrames + 1 else { return }"),
        ("claimText", "every claim given one text", "        ReplyFrames.line(.turnEnd(session: claim), form: .link)\n", "        \"zz\"\n"),
        ("apply", "the trip's code dropped", "        execute(step, at: reading, heard: code)\n", "        execute(step, at: reading)\n"),
        ("repliesOffRule", "a stop's own end counted", "            if case .kill = cause { return false }\n", ""),
        ("execute", "the table's lines not logged", "        for line in step.audit { audit(.table(line)) }\n", ""),
        ("repliesOff", "the path with no read of the latch", "        guard running else { return }\n        stopAll(.repliesOff)\n",
         "        stopAll(.repliesOff)\n"),
        // AMENDED (#388, deliberate): the plant takes out the guard as it now
        // stands (was: the guard of the latch).
        ("writable", "a write once a stop is asked", "        guard isOn else { return nil }\n", ""),
        ("badFrame", "a bad frame told twice", "        links[id]?.told = true\n", ""),
        ("close", "a closed link not told", "        if !link.told { apply(.linkEnded(id, .closed), at: reading) }\n", ""),
        ("ended", "a link's own end dropped", "        close(id, at: now())\n", "        links[id] = nil\n"),
        ("stopAll", "the stop leaves the socket listening", "        listener?.stop()\n", ""),
        ("tickWhileHolding", "the tick never stopped", "        } else if !holding, let timer = tickTimer {\n", "        } else if false, let timer = tickTimer {\n"),
        ("hand", "a ninth evidence queued", "        guard verifying < limits.maxEvidences else { return audit(.evidenceFull) }\n",
         "        guard verifying <= limits.maxEvidences else { return audit(.evidenceFull) }\n"),
        ("settle", "a refusal not counted", "            if let id = ReplySlotID(hex: slot) { apply(.unverified(id), at: reading) }\n", "            break\n"),
        ("askTail", "a request made on the caller's queue", "        queue.async { [weak self] in self?.requestTail(on: id, episode: episode) }\n",
         "        queue.sync { requestTail(on: id, episode: episode) }\n"),
        ("offerEnded", "an offer's end taken on the caller's queue", "        queue.async { [weak self] in self?.endOffer(slot, how) }\n",
         "        queue.sync { endOffer(slot, how) }\n"),
        ("endOffer", "one end of an offer told as the other", "        apply(.offerEnded(slot, how), at: now())\n",
         "        apply(.offerEnded(slot, .notSaved), at: now())\n"),
        // #395: the door for a record that does not read as a reply.
        ("recordRefused", "a record's door that waits", "        queue.async { [weak self] in self?.refuseRecord(slot) }\n",
         "        queue.sync { refuseRecord(slot) }\n"),
        ("refuseRecord", "the latch read in place of the switch", "        guard isOn else { return audit(.recordIdle) }\n",
         "        guard running else { return audit(.recordIdle) }\n"),
        // AMENDED (#429, deliberate): the plant takes out the guard as it now
        // stands (was: the guard that wrote its code alone).
        ("requestTail", "a second request while one is out",
         "        guard link.asked == nil else { return refuseTail(.requestOut, on: id, episode: episode) }\n", ""),
    ]

    @Test func theHostsRoadIsPinnedWhole() throws {
        let sources = try RecordPath.uncutSources()
        #expect(DecisionSinkStructureTests.wholeFailures(sources, Self.pins).isEmpty, "\(DecisionSinkStructureTests.wholeFailures(sources, Self.pins))")
        #expect(Self.pins.count == Self.pinCanaries.count, "a canary per pin")
        for pin in Self.pins {
            #expect(DecisionSinkStructureTests.allWholePins.contains { $0.file == pin.file && $0.declared == pin.declared && $0.whole == pin.whole },
                    "'\(pin.declared)' is read with every whole pin")
        }
        let text: String = RecordPath.text(Self.hostFile, in: sources)
        for canary in Self.pinCanaries {
            #expect(ApprovalChannelStructureTests.count(canary.old, in: text) == 1, "vacuity: '\(canary.old.prefix(60))' is in the host once")
            let index: Int = try #require(Self.pins.firstIndex { $0.declared == #"\bfunc\s+"# + canary.declared + #"\b"# }, "\(canary.declared) is pinned")
            let mutant: Sources = Self.host(sources, canary.old, canary.new)
            let others: [WholePin] = Self.pins.enumerated().filter { $0.offset != index }.map(\.element)
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(canary.name)' did not apply")
            #expect(!DecisionSinkStructureTests.wholeFailures(mutant, [Self.pins[index]]).isEmpty, "its own pin must catch '\(canary.name)'")
            #expect(DecisionSinkStructureTests.wholeFailures(mutant, others).isEmpty, "'\(canary.name)' is its own pin's to catch")
        }
        // Over-match controls: whitespace only and comments only, inside the
        // bodies, and bodies outside every pin: free for these pins, and
        // every whole pin reads each as the tree.
        let reflowed: Sources = Self.host(Self.host(sources, "        accepts.append(at)\n", "\t\taccepts.append(at)\n\n"),
                                          "            links[id]?.episode += 1\n", "            links[id]?.episode  +=  1\n")
        let commented: Sources = Self.host(Self.host(sources, "        accepts.append(at)\n", "        accepts.append(at) // counted\n        // then read\n"),
                                           "        listener?.stop()\n", "        // the socket goes\n        listener?.stop()\n")
        let outside: Sources = Self.host(Self.host(sources, "        apply(.tick, at: now())\n", "        self.apply(.tick, at: now())\n"),
                                         "        audit(.doorRefused(reason))\n", "        self.audit(.doorRefused(reason))\n")
        let tree: [String] = DecisionSinkStructureTests.wholeFailures(sources, DecisionSinkStructureTests.allWholePins)
        for (name, control) in [("whitespace only", reflowed), ("comments only", commented), ("bodies outside the pins", outside)] {
            #expect(control.map { $0.text } != sources.map { $0.text }, "control '\(name)' did not apply")
            #expect(DecisionSinkStructureTests.wholeFailures(control, Self.pins).isEmpty
                        && DecisionSinkStructureTests.wholeFailures(control, DecisionSinkStructureTests.allWholePins) == tree,
                    "control '\(name)': \(DecisionSinkStructureTests.wholeFailures(control, DecisionSinkStructureTests.allWholePins))")
        }
    }

    // MARK: - 7. The switch

    // AMENDED (#388, deliberate): the latch is named at five lines: its
    // declaration, its two writes, the switch's one line and the Replies-off
    // path's own read (was: eight, the table's, the mint door's, the write
    // door's and the evidence door's among them, which now read the switch).
    static let runningSites: [String: Int] = [
        "private var running = false": 1, "running = true": 1, "running = false": 1, switchLine: 1, "guard running else { return }": 1,
    ]
    /// THE switch's one line.
    static let switchLine = "private var isOn: Bool { running && stops.all == startedAt }"
    /// The lines that read the switch, beside its own: the table's, the mint
    /// door's, the write door's, the evidence door's first step, the tail
    /// door's, the offer door's and the step of the door for a record that
    /// does not read as a reply.
    // AMENDED (#395, deliberate): that step's guard joins, eight lines (was:
    // seven).
    // AMENDED (#429, deliberate): the tail door's guard tells its refusal
    // (was: writes its code alone).
    static let switchSites: [String: Int] = [
        switchLine: 1, tableLine: 1, "guard isOn else { return refuseDoor(.notRunning) }": 1, "guard isOn else { return nil }": 1,
        "guard isOn else { return audit(.evidenceIdle) }": 1, "guard isOn else { return refuseTail(.notRunning, on: id, episode: episode) }": 1,
        "guard isOn else { return audit(.offerIdle) }": 1, "guard isOn else { return audit(.recordIdle) }": 1,
    ]
    /// Its two writes (beside its declaration): on in `start()`, off in part 1.
    static let runningWrites: [String: Int] = ["private var running = false": 1, "running = true": 1, "running = false": 1]

    /// `sources`: `uncutPathSources()`.
    static func switchFailures(_ sources: Sources) -> [String] {
        hostSites(sources, #"\brunning\b"#, runningSites, "the latch is read at its pinned lines alone")
            + hostSites(sources, #"\brunning\s*=(?!=)"#, runningWrites, "the latch is written at two lines: on in start(), off in part 1")
            + hostSites(sources, #"\bisOn\b"#, switchSites, "the switch is read at its pinned lines alone")
    }

    @Test func theSwitchIsWrittenAtTwoLines() throws {
        let sources = try RecordPath.uncutPathSources()
        let canaries: [(String, Sources)] = [
            ("a third write", Self.host(sources, "        lastLink += 1\n", "        running = true\n        lastLink += 1\n")),
            ("a read in the frame switch", Self.host(sources, "        case .trip(let code):\n", "        case .trip(let code) where running:\n")),
            ("on before the listener", Self.host(sources, "        return queue.sync {\n            guard listener?.start(",
                                                 "        return queue.sync {\n            running = true\n            guard listener?.start(")),
            ("the switch read in the frame switch", Self.host(sources, "        case .trip(let code):\n", "        case .trip(let code) where isOn:\n")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the word", Self.appended(sources, Self.hostFile, "\nenum ZZ { static let runningCount = 0, isRunning = false }")),
        ]
        Self.expectCanaries(sources, Self.switchFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 8. The peer

    static let defaultReader = "peerReader: @escaping (Int32) -> SeamPeer? = SeamSocket.peer(of:), limits: Limits = .standard) {"
    static let peerSites: [String: Int] = [
        "private let peerReader: (Int32) -> SeamPeer?": 1,
        "peerReader: @escaping (Int32) -> SeamPeer? = SeamSocket.peer(of:), limits: Limits = .standard) {": 1,
        "private func screened(_ descriptor: Int32) -> SeamPeer? {": 1,
    ]
    static let readerSites: [String: Int] = [
        "private let peerReader: (Int32) -> SeamPeer?": 1,
        "peerReader: @escaping (Int32) -> SeamPeer? = SeamSocket.peer(of:), limits: Limits = .standard) {": 1,
        "self.peerReader = peerReader": 2,
        "listener = SeamListener(socketPath: socketPath, queue: queue, peerReader: { [weak self] in self?.screened($0) })": 1,
        "return peerReader(descriptor)": 1,
    ]

    /// `sources`: `uncutPathSources()`.
    static func peerFailures(_ sources: Sources) -> [String] {
        hostSites(sources, #"\.\s*peer\b|\b(?:uid|tokenUID|pid|getuid|geteuid|ownUID)\b"#, [defaultReader: 1],
                  "no field of the peer is read in the host: the seam's own reader is its default, by name")
            + hostSites(sources, #"\bSeamPeer\b"#, peerSites, "the peer's type is named at the reader's lines alone")
            + hostSites(sources, #"\bpeerReader\b"#, readerSites, "the injected reader is kept, wrapped once and its answer handed on")
    }

    @Test func noFieldOfThePeerIsRead() throws {
        let sources = try RecordPath.uncutPathSources()
        let handed: String = "        return peerReader(descriptor)\n"
        let canaries: [(String, Sources)] = [
            ("the peer's user read", Self.host(sources, handed, "        guard peerReader(descriptor)?.uid == 501 else { return nil }\n" + handed)),
            ("the connection's peer read", Self.host(sources, "        lastLink += 1\n", "        _ = connection.peer\n        lastLink += 1\n")),
            ("the answer replaced", Self.host(sources, handed, "        return peerReader(descriptor).map { SeamPeer(uid: $0.uid, tokenUID: $0.uid, pid: 0) }\n")),
            ("the reader called twice", Self.host(sources, handed, "        _ = peerReader(descriptor)\n" + handed)),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.appended(sources, Self.hostFile, "\nenum ZZ { static let peerCount = 0, pidFile = 1, uids = 2 }")),
        ]
        Self.expectCanaries(sources, Self.peerFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 9. A link's handle

    static let handleLine = "let id = ReplyLinkID(value: lastLink)"

    /// `sources`: `uncutPathSources()`.
    static func handleFailures(_ sources: Sources) -> [String] {
        everywhereSites(sources, RecordPath.constructionPattern("ReplyLinkID") + "|" + RecordPath.indirectConstructionPattern("ReplyLinkID"),
                        host: [handleLine: 1], "a link's handle is built on one line, the host's, never from a peer's value")
            + hostSites(sources, #"\blastLink\b"#, ["private var lastLink: UInt64 = 0": 1, "lastLink += 1": 1, handleLine: 1],
                        "the handles count up, and never repeat")
    }

    @Test func aLinksHandleIsBuiltOnOneLine() throws {
        let sources = try RecordPath.uncutPathSources()
        let canaries: [(String, Sources)] = [
            ("a handle from a frame", Self.host(sources, "        case .trip(let code):\n",
                                                "        case .trip(let code):\n            _ = ReplyLinkID(value: UInt64(code.token.count))\n")),
            ("a handle built in the app", Self.appended(sources, "NapCatApp.swift", "\nlet zz = ReplyLinkID.init(value: 1)")),
            ("the count set back", Self.host(sources, "        lastLink += 1\n", "        lastLink = 1\n")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.appended(sources, Self.hostFile, "\nenum ZZ { static let lastLinkCount = 0, zzReplyLinkID = 1 }")),
        ]
        Self.expectCanaries(sources, Self.handleFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 10. One logger, closed codes

    static let loggerLine = #"private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "replies")"#
    static let logLine = #"logger.notice("\(line.code, privacy: .public)")"#
    /// The reply files' interpolations, each into a closed code: the slot's
    /// random ID, a count, a status code and a cause's code.
    static let replyInterpolations: [String: [String: Int]] = [
        ReplySlotTableTests.slotsFile: [
            #"case .minted(let slot): "slot=\(slot.hex) reply.slot.minted""#: 1,
            #"case .prepared(let slot): "slot=\(slot.hex) reply.slot.prepared""#: 1,
            #"case .committed(let slot): "slot=\(slot.hex) reply.slot.committed""#: 1,
            #"case .ended(let slot, let code, let cause): "slot=\(slot.hex) reply.slot.ended.\(code.rawValue).\(cause.code)""#: 3,
            #"case .unverifiedCounted(let slot, let count): "slot=\(slot.hex) reply.slot.unverified count=\(count)""#: 2,
            #"case .ignored(let slot, let reason): (slot.map { "slot=\($0.hex) " } ?? "") + "reply.slot.ignored." + reason.rawValue"#: 1,
            #"case .lateStart(let slot): "slot=\(slot.hex) reply.lateStart""#: 1,
        ],
        ReplyVerifierTests.verifierFile: [#"var code: String { (slot.map { "slot=\($0.hex) " } ?? "") + "reply.unverified." + reason.rawValue }"#: 1],
    ]
    /// A printer, a system log call, a description of a value, or a log
    /// level's call.
    static let printerPattern: String = #"\b(?:print|dump|debugPrint|os_log|NSLog)\s*\(|\bString\s*\(\s*(?:describing|reflecting)\s*:"#
        + #"|\.\s*(?:notice|debug|info|error|fault|warning|critical|trace|log)\s*\("#

    /// `sources`: `uncutPathSources()`.
    static func logFailures(_ sources: Sources) -> [String] {
        var failures: [String] = hostSites(sources, #"\bLogger\b"#, [loggerLine: 1], "the reply path has one logger, the host's")
            + hostSites(sources, printerPattern, [logLine: 1], "the host logs at one line, through its audit's default, and prints nothing")
            + hostSites(sources, #"\\\("#, [logLine: 1], "the host interpolates on its one log line alone, and that line logs a closed code")
        let files: [String] = ReplyVerifierTests.replyFiles.filter { $0 != hostFile }
        if files.count != 4 { failures.append("the reply files are \(files): four besides the host — the lock would be vacuous") }
        for file in files {
            guard let source = sources.first(where: { $0.name == file }) else {
                failures.append("\(file) is not read — the lock would be vacuous")
                continue
            }
            for copy in LidGuardStructureTests.constructorScanCopies(source.text) {
                failures += RecordPath.siteFailures(#"\bLogger\b|\bos_log\b"# + "|" + printerPattern, in: copy, file: file, allowed: [:],
                                                    rule: "the reply files log nothing and print nothing")
                failures += RecordPath.siteFailures(#"\\\("#, in: copy, file: file, allowed: replyInterpolations[file] ?? [:],
                                                    rule: "the reply files interpolate a closed code's parts at today's lines alone")
            }
        }
        // #388: the offer flow's files, a second list (10b.).
        failures += flowLogFailures(sources)
        return RecordPath.unique(failures)
    }

    @Test func theReplyPathHasOneLoggerAndLogsClosedCodes() throws {
        let sources = try RecordPath.uncutPathSources()
        let greeted: String = "            audit(.admitted)\n"
        let canaries: [(String, Sources)] = [
            ("the claim's text taken by a log call", Self.host(sources, greeted,
                greeted + "            Self.logger.notice(\"\\(Self.claimText(hello.session), privacy: .public)\")\n")),
            ("a frame described", Self.host(sources, "        case .trip(let code):\n",
                "        case .trip(let code):\n            Self.logger.notice(\"\\(String(describing: frame), privacy: .public)\")\n")),
            ("a second logger", Self.host(sources, Self.loggerLine, Self.loggerLine + "\n    private static let zzLog = Logger(subsystem: \"zz\", category: \"zz\")")),
            ("a system log call", Self.host(sources, greeted, greeted + "            os_log(\"zz\")\n")),
            ("a print in the table", Self.appended(sources, ReplySlotTableTests.slotsFile, "\nfunc zz() { print(1) }")),
            ("an evidence interpolated in the verifier", Self.appended(sources, ReplyVerifierTests.verifierFile,
                                                                 "\nfunc zz(_ e: ReplyEvidence) -> String { \"\\(e.text)\" }")),
            ("an audit line given a text", Self.host(sources, "            case .halted(let halt): \"reply.link.halted.\" + halt.token\n",
                                                     "            case .halted(let halt): \"reply.link.halted.\\(halt)\"\n")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.appended(sources, Self.hostFile, "\nenum ZZ { static let noticeCount = 0, printed = 1, loggerName = \"zz\" }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never print(frame), never \\(text)"))),
        ]
        Self.expectCanaries(sources, Self.logFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 10b. The reply offer flow's files

    /// The offer flow's files (#388), each from the commit that adds it, and
    /// their exact count.
    // AMENDED (#388, deliberate): three, the offer flow's own file among
    // them (was: the names' store's and the status desk's).
    // AMENDED (#395, deliberate): four, the reply rounds' file among them
    // (was: three).
    static let flowFiles = ["ReplyRecordNames.swift", "ReplyStatusDesk.swift", offerFlowFile, roundsFile]
    static let flowFileCount = 4
    static let roundsFile = "ReplyRounds.swift"

    /// `patterns`' sites in the flow's files, in every scan copy, strings
    /// cut or not: none.
    static func flowSites(_ sources: Sources, _ patterns: [(pattern: String, rule: String)]) -> [String] {
        var failures: [String] = Set(flowFiles).count == flowFileCount ? [] : ["the flow's files are \(flowFiles): \(flowFileCount) — the lock would be vacuous"]
        for file in flowFiles {
            guard let source = sources.first(where: { $0.name == file }), source.text.count > 1_000 else {
                failures.append("\(file) is not read — the lock would be vacuous")
                continue
            }
            for copy in LidGuardStructureTests.constructorScanCopies(source.text) {
                for (pattern, rule) in patterns { failures += RecordPath.siteFailures(pattern, in: copy, file: file, allowed: [:], rule: rule) }
            }
        }
        return RecordPath.unique(failures)
    }

    /// Lock 10's two rules over the flow's files, with no line listed.
    static func flowLogFailures(_ sources: Sources) -> [String] {
        flowSites(sources, [
            (#"\bLogger\b|\bos_log\b"# + "|" + printerPattern, "the flow's files log nothing and print nothing"),
            (#"\\\("#, "the flow's files interpolate nothing"),
        ])
    }

    /// What the flow's files never name.
    static let flowBans: [(pattern: String, rule: String)] = [
        (#"\b\w*Lock\b|\bos_unfair_lock\w*|\bNSCondition\b|\bMutex\b|\bpthread_\w+|\b\w*Semaphore\b|\bsemaphore_\w+|\bDispatchGroup\b|\bsync\b|\bwait\b"#,
         "the flow's files hold no lock and wait on nothing"),
        (RepliesStructureTests.mainPattern, "the flow's files name neither the main actor nor the main queue"),
        (#"\bRepliesController\b|\b(?:kill|start)\b|\bhost\s*[?!]?\s*\.\s*queue\b"#,
         "the flow's files name neither the Replies controller nor a door of the host that waits"),
        (#"\b(?:User"# + #"Defaults|NSUser"# + #"Defaults|CFPreferences\w*)\b"#, "the flow's files name no preferences store"),
        (ReplySlotTableTests.persistencePattern, "the flow's files code nothing and write no file"),
    ]
    /// The stored names' reading: declared once, and called once, by the
    /// launch's sweep; every line of the names' file naming the stored value.
    static let namesFile = "ReplyRecordNames.swift"
    static let storedSites: [String: Int] = [
        "private var stored: Any?": 1,
        "init(stored: Any?, database: any ReplyRecordDatabase, queue: DispatchQueue, clock: @escaping @Sendable () -> ReplyClockReading,": 1,
        "self.stored = stored": 2,
        "static func reading(_ stored: Any?) -> (named: [ReplySlotID], isExact: Bool) {": 1,
        "guard let stored else { return ([], true) }": 1,
        "guard let entries = stored as? [String] else { return ([], false) }": 1,
        "let found = Self.reading(stored)": 1,
        "stored = nil": 1,
    ]
    static let readingSites: [String: Int] = [
        "static func reading(_ stored: Any?) -> (named: [ReplySlotID], isExact: Bool) {": 1, "let found = Self.reading(stored)": 1,
    ]
    /// Every line of the names' file naming the closure told how many slots
    /// are still kept: it is held, handed in, and called on one line.
    static let toldCall = "stillKept(slots.count)"
    static let toldSites: [String: Int] = [
        "private let stillKept: @Sendable (Int) -> Void": 1, "stillKept: @escaping @Sendable (Int) -> Void) {": 1,
        "self.stillKept = stillKept": 2, toldCall: 1,
    ]

    /// `sources`: `uncutPathSources()`.
    static func flowFailures(_ sources: Sources) -> [String] {
        var failures: [String] = flowSites(sources, flowBans)
        guard let names = sources.first(where: { $0.name == namesFile }) else { return failures + ["\(namesFile) is not read — the lock would be vacuous"] }
        for copy in LidGuardStructureTests.constructorScanCopies(names.text) {
            failures += RecordPath.siteFailures(#"\bstored\b"#, in: copy, file: namesFile, allowed: storedSites,
                                                rule: "the stored value is handed in once and taken by the launch's sweep alone")
            failures += RecordPath.siteFailures(#"\breading\s*\("#, in: copy, file: namesFile, allowed: readingSites,
                                                rule: "the stored value's reading has one call site, in the launch's sweep")
            failures += RecordPath.siteFailures(#"\bstillKept\b"#, in: copy, file: namesFile, allowed: toldSites,
                                                rule: "how many slots are still kept is told on one line, as a number alone")
        }
        return RecordPath.unique(failures)
    }

    @Test func theFlowsFilesLogNothingAndHoldNoLock() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.flowLogFailures(sources).isEmpty, "\(Self.flowLogFailures(sources))")
        for file in Self.flowFiles {
            let canaries: [(String, String)] = [
                ("a lock", "\nlet zz = NSLock()"), ("an unfair lock", "\nlet zz = OSAllocatedUnfairLock(initialState: 0)"),
                ("a condition", "\nlet zz = NSCondition()"), ("a semaphore", "\nlet zz = DispatchSemaphore(value: 0)"),
                ("a group", "\nlet zz = DispatchGroup()"), ("a queue waited on", "\nfunc zz(_ q: DispatchQueue) { q.sync {} }"),
                ("a wait", "\nfunc zz(_ g: G) { g.wait() }"),
                ("the main queue", "\nfunc zz() { DispatchQueue.main.async {} }"), ("the main actor", "\n@MainActor func zz() {}"),
                ("a task", "\nfunc zz() { Task { } }"),
                ("the Replies controller", "\nfunc zz(_ c: RepliesController) {}"), ("the host stopped", "\nfunc zz(_ h: H) { h.kill(.off) }"),
                ("the host started", "\nfunc zz(_ h: H) { h.start() }"), ("the host's queue", "\nfunc zz(_ host: H) { host.queue.async {} }"),
                ("the preferences", "\nlet zz = User" + "Defaults.standard"), ("the preferences, older", "\nlet zz = NSUser" + "Defaults()"),
                ("the preferences, by their C name", "\nlet zz = CFPreferencesCopyAppValue(k, a)"),
                ("a coded type", "\nstruct ZZ: Codable {}"), ("a file written", "\nfunc zz(_ d: Data, _ u: U) throws { try d.write(to: u) }"),
            ]
            for (name, text) in canaries {
                #expect(!Self.flowFailures(Self.appended(sources, file, text)).isEmpty, "canary '\(name)' in \(file) must fail the lock")
            }
            for (name, text) in [("a logger", "\nlet zz = Logger(subsystem: \"zz\", category: \"zz\")"), ("a print", "\nfunc zz() { print(1) }"),
                                 ("a system log call", "\nfunc zz() { os_log(\"zz\") }"), ("a value described", "\nlet zz = String(describing: 1)"),
                                 ("an interpolation", "\nfunc zz(_ s: S) -> String { \"slot=\\(s.hex)\" }")] {
                #expect(!Self.logFailures(Self.appended(sources, file, text)).isEmpty, "canary '\(name)' in \(file) must fail lock 10")
            }
            // A control: names that only contain the words, and a comment.
            let control: Sources = Self.appended(sources, file,
                "\nenum ZZ { static let waitCount = 0, started = 1, killed = 2, synced = 3, locked = 4, mainly = 5, printed = 6, writer = 7 }"
                    + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never NSLock, never q.sync, never DispatchQueue.main, never print(\"\\(zz)\")"))
            #expect(Self.flowFailures(control).isEmpty && Self.logFailures(control).isEmpty,
                    "over-match: \(Self.flowFailures(control) + Self.logFailures(control))")
        }
    }

    @Test func theStoredNamesAreReadByTheLaunchsSweepAlone() throws {
        let sources = try RecordPath.uncutPathSources()
        let mark: String = "        guard slots.contains(slot) else { return }\n"
        #expect(RecordPath.text(Self.namesFile, in: sources).contains(mark), "vacuity: the canaries' anchor")
        func changed(_ old: String, _ new: String) -> Sources { Self.mutate(sources, Self.namesFile) { $0.replacingOccurrences(of: old, with: new) } }
        let canaries: [(String, Sources)] = [
            ("an end mark reads the stored value", changed(mark, "        guard slots.contains(slot) || Self.reading(stored).named.contains(slot) else { return }\n")),
            ("the reading called again", changed(mark, mark + "        _ = Self.reading(nil)\n")),
            ("the stored value read past the reading", changed(mark, mark + "        _ = stored as? [Int]\n")),
            ("the stored value kept after the sweep", changed("        stored = nil\n", "")),
            ("the sweep reads nothing", changed("let found = Self.reading(stored)", "let found = (named: [ReplySlotID](), isExact: true)")),
            ("the number still kept told a second time", changed(mark, mark + "        \(Self.toldCall)\n")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.appended(sources, Self.namesFile, "\nenum ZZ { static let storedCount = 0, readings = 1, stillKeptOnes = 2 }")),
        ]
        Self.expectCanaries(sources, Self.flowFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 11. Words

    /// Words for what a peer is, split so this file holds none of them.
    static let peerWords: [String] = [
        "veri" + "fied", "trus" + "ted", "authenti" + "cated", "genu" + "ine", "iden" + "tity", "iden" + "tities", "hel" + "per",
        "plug" + "in", "imperson" + "ate", "imperson" + "ating", "spo" + "of", "mali" + "cious", "attack" + "er", "legiti" + "mate",
        "impos" + "tor", "rog" + "ue", "napcat" + "-link", "napcat" + "-app",
    ]

    /// Each of `peerWords` in `text` as a word or a camel-case part, in any
    /// case, plurals and past forms included.
    static func wordHits(_ text: String) -> [String] {
        let split: String = text.replacingOccurrences(of: #"(?<=[a-z0-9])(?=[A-Z])"#, with: " ", options: .regularExpression)
        let words: String = peerWords.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        return RecordPath.matches(#"(?i)(?<![a-z])(?:"# + words + #")(?:s|d|ed)?(?![a-z])"#, in: split)
    }

    /// The design doc's section on the host, whole.
    static func designSection() throws -> String {
        let doc: String = try String(contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent("design/remote-approvals.md"), encoding: .utf8)
        guard let start = doc.range(of: "## Replies: the Mac's link host") else { return "" }
        let rest: Substring = doc[start.upperBound...]
        return String(doc[start.lowerBound..<(rest.range(of: "\n## ")?.lowerBound ?? doc.endIndex)])
    }

    @Test func noWordOfTheHostsFilesSaysWhatAPeerIs() throws {
        let root = LidGuardStructureTests.repoRoot()
        let paths: [String] = ["Sources/NapCat/" + Self.hostFile] + Self.testFiles.map { "Tests/NapCatTests/" + $0 }
        for path in paths {
            let text: String = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            #expect(text.count > 1_000, "vacuity: \(path) is read")
            #expect(Self.wordHits(text).isEmpty, "\(path): \(Self.wordHits(text))")
        }
        let section: String = try Self.designSection()
        #expect(section.count > 500, "vacuity: the design doc's section is read")
        #expect(Self.wordHits(section).isEmpty, "the design doc's section: \(Self.wordHits(section))")
        for word in Self.peerWords {
            let capital: String = word.prefix(1).uppercased() + word.dropFirst()
            for line in ["// a " + word + " peer", "let is" + capital + " = true", "@Test func a" + capital + "Link() {}", word.uppercased(), word + "s"] {
                #expect(!Self.wordHits(line).isEmpty, "'\(line)' must be seen")
            }
            // Over-match controls: words that only contain one.
            #expect(Self.wordHits("zz" + word + "zz z").isEmpty, "\(word)")
        }
    }

    // MARK: - 12. The Replies-off rule, its path, the trip sink

    static let ruleSites: [String: Int] = [
        "static func repliesOffRule(_ step: ReplySlotStep, heard code: ReplyFrames.TripCode?) -> Halt? {": 1,
        "let halt: Halt? = Self.repliesOffRule(step, heard: code)": 1,
    ]
    static let pathSites: [String: Int] = ["private func repliesOff(_ halt: Halt) {": 1, "if let halt { repliesOff(halt) }": 2, "stopAll(.repliesOff)": 1]
    static let sinkSites: [String: Int] = [
        "case halted(Halt)": 1, #"case .halted(let halt): "reply.link.halted." + halt.token"#: 2, "private let halted: (Halt) -> Void": 1,
        "halted: @escaping (Halt) -> Void = { _ in }, audit: @escaping (Audit) -> Void = ReplyLinkHost.log,": 1,
        "self.halted = halted": 2, "audit(.halted(halt))": 1, "halted(halt)": 1,
    ]

    /// `sources`: `uncutPathSources()`. With the pins of the executor and
    /// the path (6.), the rule is read on one line, in the executor; the
    /// path is called from the executor alone; the trip sink on one line,
    /// in the path; and no `switch` of the host has a `default` arm.
    static func ruleFailures(_ sources: Sources) -> [String] {
        hostSites(sources, #"\brepliesOffRule\b"#, ruleSites, "the Replies-off rule is read once, in the executor")
            + hostSites(sources, #"\brepliesOff\b"#, pathSites, "the Replies-off path is called from the executor alone")
            + hostSites(sources, #"\bhalted\b"#, sinkSites, "the trip sink is called on one line, inside the Replies-off path")
            + hostSites(sources, #"\bdefault\s*:"#, [:], "no switch of the host has a default arm: a new code or kind is a reviewed change")
    }

    @Test func theRuleAndTheTripSinkAreCalledAtOneSite() throws {
        let sources = try RecordPath.uncutPathSources()
        let tripArm: String = "            apply(.trip(id), at: reading, heard: code)\n"
        let canaries: [(String, Sources)] = [
            ("the sink called from the frame switch", Self.host(sources, tripArm, tripArm + "            halted(.noWord)\n")),
            ("a default arm", Self.host(sources, "            case .mismatch: .mismatch\n            }\n", "            case .mismatch: .mismatch\n            default: .noWord\n            }\n")),
            ("the rule read again", Self.host(sources, "        let step = table.apply(event, now: reading)\n",
                                              "        let step = table.apply(event, now: reading)\n        _ = Self.repliesOffRule(step, heard: nil)\n")),
            ("the path called from a tick", Self.host(sources, "        apply(.tick, at: now())\n", "        apply(.tick, at: now())\n        repliesOff(.noWord)\n")),
        ]
        let controls: [(String, Sources)] = [
            ("the status sink's line, and names that only contain the words", Self.appended(sources, Self.hostFile,
                "\nenum ZZ { static let haltedCount = 0, repliesOffRules = 1, defaults = 2 }")),
        ]
        Self.expectCanaries(sources, Self.ruleFailures, canaries: canaries, controls: controls)
        #expect(RecordPath.text(Self.hostFile, in: sources).contains("        status(slotID, statusCode, reply)\n"), "vacuity: the status sink's line")
    }

    // MARK: - 13. The writer's line and the claim's text

    static let claimLine = "ReplyFrames.line(.turnEnd(session: claim), form: .link)"
    static let lineSites: [String: Int] = writeSites.merging([claimLine: 1]) { $1 }
    static let claimTextSites: [String: Int] = [
        "private static func claimText(_ claim: ReplyFrames.SessionID) -> String {": 1,
        "let (answer, step) = table.mint(on: binding, sessionID: Self.claimText(claim), shown: shown, now: reading)": 1,
        "answered(.ready(slotID, binding, sessionID: Self.claimText(session)), on: id, at: reading)": 1,
    ]

    /// `sources`: `uncutPathSources()`.
    static func lineFailures(_ sources: Sources) -> [String] {
        hostSites(sources, #"ReplyFrames\s*\.\s*line\s*\("#, lineSites, "the writer's line stands at the five writes and the claim's one line")
            + hostSites(sources, #"\.\s*turnEnd\s*\(\s*session\s*:"#, [claimLine: 1], "an idle report is built as a value on the claim's line alone")
            + hostSites(sources, #"\bclaimText\b"#, claimTextSites, "the claim's text is handed to the table at the mint and at ready alone")
    }

    @Test func theClaimsTextGoesToTheTableAlone() throws {
        let sources = try RecordPath.uncutPathSources()
        let greeted: String = "            audit(.admitted)\n"
        let canaries: [(String, Sources)] = [
            ("the claim's text on the audit path", Self.host(sources, greeted, greeted + "            Self.log(.badFrame); _ = Self.claimText(hello.session)\n")),
            // AMENDED (#388, deliberate): at the idle sink's line with the
            // episode (was: at its line with the handle alone).
            ("an idle report written", Self.host(sources, "            if let link = links[id] { idle(id, link.episode) }\n",
                                                 "            if let link = links[id] { idle(id, link.episode) }\n            writable(id)?.send(ReplyFrames.line(.turnEnd(session: session), form: .link))\n")),
            ("the claim's text kept", Self.host(sources, "            links[id]?.claim = session\n",
                                                "            links[id]?.claim = session\n            zzText = Self.claimText(session)\n")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.appended(sources, Self.hostFile, "\nenum ZZ { static let claimTextCount = 0, lines = 1 }")),
        ]
        Self.expectCanaries(sources, Self.lineFailures, canaries: canaries, controls: controls)
        #expect(RecordPath.text(Self.hostFile, in: sources).contains("                " + Self.textLine + "\n"), "vacuity: the text's write line")
    }

    // MARK: - 14. The lowest version

    /// The lowest version's line, as its pin's numbers build it.
    static var lowestLine: String {
        "static let lowestVersion: [Int] = [" + ReplyLinkHostTests.lowestVersionPin.map { String($0) }.joined(separator: ", ") + "]"
    }
    static let refusedLine = "static let refusedVersions: [[Int]] = []"
    static let handOver = "case .frame(.hello(let hello)) where Self.admits(hello, lowest: Self.lowestVersion, refused: Self.refusedVersions):"

    /// `sources`: `uncutPathSources()`.
    static func lowestFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        let code: [String] = LidGuardStructureTests.codeOnly(RecordPath.text(hostFile, in: sources)).split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        for line in [lowestLine, refusedLine] where code.filter({ $0 == line }).count != 1 {
            failures.append("'\(line)' stands once among the host's lines")
        }
        failures += everywhereSites(sources, #"\blowestVersion\b"#, host: [lowestLine: 1, handOver: 1],
                                    "the lowest version is declared and handed to the hello rule, in the host alone")
        failures += everywhereSites(sources, #"\brefusedVersions\b"#, host: [refusedLine: 1, handOver: 1],
                                    "the refused versions are declared and handed to the hello rule, in the host alone")
        return RecordPath.unique(failures)
    }

    @Test func theLowestVersionStandsOnItsOneLine() throws {
        let sources = try RecordPath.uncutPathSources()
        let other: [Int] = ReplyLinkWorld.stepAbove(ReplyLinkHostTests.lowestVersionPin)
        let otherLine: String = "static let lowestVersion: [Int] = [" + other.map { String($0) }.joined(separator: ", ") + "]"
        let broken: String = Self.lowestLine.replacingOccurrences(of: "[Int] = [", with: "[Int] =\n        [")
        let canaries: [(String, Sources)] = [
            ("a second declaration with another number", Self.appended(sources, Self.hostFile, "\nenum ZZ { " + otherLine + " }")),
            ("the version read on a third line", Self.host(sources, "        lastLink += 1\n", "        _ = Self.lowestVersion\n        lastLink += 1\n")),
            ("the declaration broken over two lines", Self.host(sources, Self.lowestLine, broken)),
            ("the name in another source", Self.appended(sources, "MenuStateModel.swift", "\nlet zz = ReplyLinkHost.lowestVersion")),
            ("the list given an entry", Self.host(sources, Self.refusedLine, "static let refusedVersions: [[Int]] = [[0, 0, 1]]")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.appended(sources, Self.hostFile, "\nenum ZZ { static let lowestVersionCount = 0, refusedVersionsSeen = 1 }")),
        ]
        Self.expectCanaries(sources, Self.lowestFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 15. The test files that touch nothing live

    @Test func theHostsTestFilesJoinTheNothingLiveLists() {
        for file in Self.testFiles {
            #expect(RemoteApprovalsStructureTests.s2TestFiles.contains(file), "\(file) is read by the approvals toggle's list")
        }
        for file in ["ReplySlotTableTests.swift", "ReplyVerifierTests.swift", "DecisionVerifierDifferentialTests.swift"] {
            #expect(ApprovalRecordPathStructureTests.s3TestFiles.contains(file), "\(file) is read by the record path's list")
        }
    }

    // MARK: - 16. The stops, counted

    static let countLine = "private let stopCounts = OSAllocatedUnfairLock(initialState: Stops())"
    static let stopsLine = "var stops: Stops { stopCounts.withLock { $0 } }"
    static let doorRaise = "stopCounts.withLock { $0.all += 1; $0.withNoStatus += silent }"
    static let stopRaise = "stopCounts.withLock { $0.all += 1 }"
    static let startRead = "startedAt = stops.all"
    /// The lock's lines: its declaration, the one read and the two raises,
    /// each hold on its one line with no call inside.
    static let countSites: [String: Int] = [countLine: 1, stopsLine: 1, doorRaise: 1, stopRaise: 1]
    static let holdSites: [String: Int] = [stopsLine: 1, doorRaise: 1, stopRaise: 1]

    /// `sources`: `uncutPathSources()`. With the pins of `start`, `kill` and
    /// `stopAll` (6.), which hold the order of each line.
    static func countFailures(_ sources: Sources) -> [String] {
        hostSites(sources, #"\bstopCounts\b"#, countSites, "the stops are counted under one lock, taken at three lines")
            + hostSites(sources, #"\bOSAllocatedUnfairLock\b|\bNS\w*Lock\b|\bos_unfair_lock\w*|\bpthread_\w+|\bDispatchSemaphore\b|\bDispatchGroup\b|\.\s*wait\b"#,
                        [countLine: 1], "the host has one lock, the stops', and waits on nothing else")
            + hostSites(sources, #"\.\s*(?:withLock\w*|lock\w*|unlock\w*|tryLock)\b"#, holdSites, "each hold is one read or one raise, with no call inside")
            + hostSites(sources, #"\bstops\b"#, [stopsLine: 1, switchLine: 1, startRead: 1], "the host reads the stops at the switch and in start() alone")
            + hostSites(sources, #"\bstartedAt\b"#, ["private var startedAt = 0": 1, startRead: 1, switchLine: 1],
                        "what start() read of the stops is written there and read at the switch alone")
    }

    @Test func theStopsAreCountedAtTwoLinesUnderAShortHold() throws {
        let sources = try RecordPath.uncutPathSources()
        let raise: String = "        " + Self.doorRaise + "\n"
        let again: String = "        " + Self.stopRaise + "\n"
        for anchor in [raise, again] {
            #expect(ApprovalChannelStructureTests.count(anchor, in: RecordPath.text(Self.hostFile, in: sources)) == 1, "vacuity: '\(anchor)' is in the host once")
        }
        let canaries: [(String, Sources)] = [
            ("the hold kept over the door's wait", Self.host(sources, raise + "        queue.sync { stopAll(cause) }\n",
                "        stopCounts.withLock {\n            $0.all += 1\n            $0.withNoStatus += silent\n            queue.sync { stopAll(cause) }\n        }\n")),
            ("a call inside the hold", Self.host(sources, again, "        stopCounts.withLock { $0.all += 1; audit(.evidenceIdle) }\n")),
            ("a third raise", Self.host(sources, "        lastLink += 1\n", again + "        lastLink += 1\n")),
            ("the cause read inside the hold", Self.host(sources, raise, "        stopCounts.withLock { $0.all += 1; $0.withNoStatus += cause.asksForStatus ? 0 : 1 }\n")),
            ("the count set back", Self.host(sources, "            " + Self.startRead + "\n", "            stopCounts.withLock { $0 = Stops() }\n            " + Self.startRead + "\n")),
            ("a second lock", Self.host(sources, "    " + Self.countLine + "\n", "    " + Self.countLine + "\n    private let zzLock = OSAllocatedUnfairLock(initialState: 0)\n")),
            ("the stops read in the frame switch", Self.host(sources, "        case .trip(let code):\n", "        case .trip(let code) where stops.all == 0:\n")),
            ("the mark moved at an accept", Self.host(sources, "        lastLink += 1\n", "        startedAt = 0\n        lastLink += 1\n")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.appended(sources, Self.hostFile, "\nenum ZZ { static let stopCountsSeen = 0, restarted = 1, nonstops = 2, locked = 3 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never stopCounts.withLock { audit($0) }, never DispatchSemaphore"))),
        ]
        Self.expectCanaries(sources, Self.countFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 17. Labels, claims and the tail

    /// The files in which a label and a claim are never compared, merged or
    /// ranked.
    // AMENDED (#388, deliberate): and the offer flow's files, each from the
    // commit that adds it (was: the host's alone).
    static let claimFiles: [String] = [hostFile] + flowFiles

    /// A comparison, a key, a set, a search or an order over a value named
    /// for a label, a claim or a context, on one line.
    static let claimComparisons: String = {
        let name: String = #"\b\w*(?:[lL]abel|[cC]laim|[cC]ontext)s?\b"#
        let chain: String = #"[\w.?!() \[\]$]*"#
        let compares: String = #"(?:[=!]==?|~=|<=|>=|(?<![-=<])>(?!>)|<(?!<))"#
        let calls: String = #"\.\s*(?:elementsEqual|contains|starts|hasPrefix|hasSuffix|first|last|firstIndex|lastIndex|filter|allSatisfy|removeAll"#
            + #"|sorted|sort|min|max|lexicographicallyPrecedes|compare|caseInsensitiveCompare|localized\w*Compare|hash|hashValue|combine|insert|update"#
            + #"|union|formUnion|intersection|subtracting|merge|merging|removeValue|index)\b"#
        return [name + chain + compares, compares + chain + name, name + chain + calls, calls + #"[^\n]*"# + name,
                #"[\w\])?!]\[[\w.?!() ]*"# + name + #"[\w.?!() ]*\]"#, #"\b(?:Set|Dictionary|NSCountedSet)\b[^\n]*"# + name, #"\b(?:switch|case)\b[^\n:]*"# + name,
                #"\\\s*\w*\.[\w.?]*"# + name].joined(separator: "|")
    }()

    static let labelSites: [String: Int] = [
        #"let queue = DispatchQueue(label: "com.muratalkan.napcat.replies.link")"#: 1,
        #"private let verifyQueue = DispatchQueue(label: "com.muratalkan.napcat.replies.verify")"#: 1,
        #"var label = """#: 1, "links[id]?.label = hello.label": 2, tailCall: 1,
    ]
    static let tailCall = "tail(id, asked, nil, link.label, end.bytes)"
    // AMENDED (#429, deliberate): the sink takes a tail or why there is none,
    // and is called on two lines: the tail's arm, and the door's one line for
    // a refusal (was: a tail alone, on one line).
    static let tailSites: [String: Int] = [
        "private let tail: (ReplyLinkID, Int, ReplyNoTail?, String, [UInt8]) -> Void": 1,
        "tail: @escaping (ReplyLinkID, Int, ReplyNoTail?, String, [UInt8]) -> Void = { _, _, _, _, _ in },": 1, "self.tail = tail": 2,
        "case .tail(let end):": 1, tailCall: 1, noTailCall: 1,
        #"case .tailRefused(let reason): "reply.tail.door." + reason.rawValue"#: 1, #"case .tailDropped: "reply.tail.dropped""#: 1,
    ]

    static let noTailCall = #"tail(id, episode, reason.told, "", [])"#

    /// `sources`: `uncutPathSources()`. With the pins of `greet`, `handle`
    /// and `requestTail` (6.), which hold the order of each line.
    static func labelFailures(_ sources: Sources) -> [String] {
        hostSites(sources, #"\blabel\b"#, labelSites, "a link's label is kept at its hello and handed on at one line alone")
            + hostSites(sources, #"\btail\b"#, tailSites, "the tail sink is called on two lines: the tail's arm, and the door's refusal")
            + hostSites(sources, #"\.\s*asked\s*=(?!=)"#, ["links[id]?.asked = nil": 1, "links[id]?.asked = episode": 1],
                        "a tail request goes out at one line and is ended at one, the tail's arm")
    }

    /// `sources`: `uncutPathSources()`. No source of `claimFiles` compares,
    /// merges or ranks by a label, a claim or a context.
    static func claimFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for file in claimFiles {
            guard let source = sources.first(where: { $0.name == file }) else {
                failures.append("\(file) is not read — the lock would be vacuous")
                continue
            }
            for copy in LidGuardStructureTests.constructorScanCopies(source.text) {
                failures += RecordPath.siteFailures(claimComparisons, in: copy, file: file, allowed: [:],
                                                    rule: "no label, claim or context is compared, merged or ranked")
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func noLabelOrClaimIsComparedMergedOrRanked() throws {
        let sources = try RecordPath.uncutPathSources()
        let greeted: String = "            links[id]?.label = hello.label\n"
        let after: (String) -> Sources = { line in Self.host(sources, greeted, greeted + "            " + line + "\n") }
        let canaries: [(String, Sources)] = [
            ("two labels compared", after("let zz = links.values.contains { $0.label == hello.label }")),
            ("a label compared the other way", after("let zz = zzName != link.label")),
            ("two claims compared", after("if let claim = links[id]?.claim, claim == hello.session { return }")),
            ("two claims compared by their bytes", after("let zz = link.claim?.bytes.elementsEqual(zzBytes)")),
            ("a link looked up by its label", after("zzByName[link.label] = id")),
            ("links ranked by their labels", after("let zz = links.values.sorted { $0.label < $1.label }")),
            ("links ranked by a key path", after("let zz = zzLinks.map(\\.label)")),
            ("labels gathered in a set", after("let zz = Set(zzLinks.map { $0.label })")),
            ("links grouped by claim", after("let zz = Dictionary(grouping: links.values) { zzText($0.claim) }")),
            ("a switch on a label", after("switch link.label { case \"\": return }")),
            ("a context searched", after("let zz = zzOffers.first { $0.context.isEmpty }")),
        ]
        // #388: one for each of the flow's files.
        let inTheFlow: [(String, Sources)] = Self.flowFiles.map { file in
            ("two labels compared in \(file)", Self.appended(sources, file, "\nfunc zz(_ a: Z, _ b: Z) -> Bool { a.label == b.label }"))
        }
        let sites: [(String, Sources)] = [
            ("the label taken from a later frame", Self.host(sources, "            links[id]?.claim = session\n",
                                                            "            links[id]?.claim = session\n            links[id]?.label = zzLabelOf(session)\n")),
            ("the tail handed on at a second line", Self.host(sources, "            links[id]?.idle = true\n",
                                                             "            links[id]?.idle = true\n            tail(id, 0, nil, \"\", [])\n")),
            // #429: the refusal's own line.
            ("a refusal told with a label", Self.host(sources, "        \(Self.noTailCall)\n", "        tail(id, episode, .linkGone, link.label, [])\n")),
            ("a refusal told twice", Self.host(sources, "        \(Self.noTailCall)\n", "        \(Self.noTailCall)\n        \(Self.noTailCall)\n")),
            ("a request ended by a new report", Self.host(sources, "            links[id]?.idle = true\n",
                                                         "            links[id]?.idle = true\n            links[id]?.asked = nil\n")),
        ]
        let controls: [(String, Sources)] = [
            ("a claim replaced, handed on and tested for being there", after("links[id]?.claim = hello.session; if links[id]?.idle == true { zzHand(link.claim) }")),
            ("names that only contain the words", after("let zz = zzLabels2 == 3 && zzClaimant != 4 && contextStates > 5")),
            ("a whole-line comment", Self.host(sources, greeted, greeted
                + LidGuardStructureTests.wholeLineCommentsRemoved("            // never link.label == other, never a claim ranked\n") + "\n")),
        ]
        Self.expectCanaries(sources, Self.claimFailures, canaries: canaries + inTheFlow, controls: controls)
        Self.expectCanaries(sources, Self.labelFailures, canaries: sites, controls: [
            ("names that only contain the words", after("let labels = 0, tails = 1, tailCount = 2, askedAt = 3")),
        ])
    }
}
