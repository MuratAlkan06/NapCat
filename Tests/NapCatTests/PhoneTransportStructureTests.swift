// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import Testing
@testable import NapCat

/// F3 stage 1 — structural locks for the CloudKit transport, each
/// canary-proven in-suite (a mutated copy of the shipped sources must trip the
/// rule; a comment naming the token must not), in the style of
/// `ConnectivityStructureTests`.
///
/// The headline lock: `CKContainer(identifier:)` TRAPS in an unentitled
/// process (spike-proven), and ad-hoc `make` builds are unentitled by design.
/// So a container is constructed at exactly ONE site, in the one sanctioned
/// file, inside `makeLiveStore()`, whose FIRST statement is the entitlement
/// probe's guard — and nothing else can build the live store.
///
/// AMENDED (S-PAIR-C1.5, #170, the live pairing transport — deliberate): a
/// SECOND container site joins the first, for the pairing record's live
/// database, under the same rule — in the sanctioned file, inside its own
/// factory (`makeLivePairingDatabase()`), whose first statement is the same
/// probe guard; its live database is built only there, and the factory is
/// called only by the pairing controller's wiring (`makeIfEnabled`).
///
/// AMENDED (S-PAIR-C1.5, the C1.5 security review's R2 and R3): each factory
/// is named, as a WORD, at its declaration and its one wiring line alone (an
/// unapplied reference is a site too, not only a call); every line of the
/// sender naming its `database` is pinned; and the live pairing database's
/// two submits and its own check (`PairingRecordGuard`) are pinned whole.
///
/// AMENDED (S-PAIR-C1.5, the C1.5 security delta re-check's F-B): every line
/// of the sender naming a `container` is pinned too, and key-value coding is
/// named nowhere in the sender, both in every scan copy.
///
/// AMENDED (S-PAIR-C1.5, the delta re-check's round 2, F-C): a line pin
/// holds its own line, not the next one, so the two live classes are pinned
/// whole, an extension of either is banned in the sender, and key-value
/// coding's evaluators and observers join its ban: any new line naming a
/// container fails; the live classes are pinned whole.
///
/// AMENDED (S-PAIR-C1.5, the delta re-check's round 3, F-E): pinning the
/// class bodies did not pin the factories' CONSTRUCTION. A factory line
/// finds its live class's name by lookup, and a member of the sender of the
/// same name declared in another file — a static func with a generic result,
/// a static var, a nested type, a protocol extension's member — wins over
/// the file-private class and is handed the real container. So each live
/// class's name, as a word, in every scan copy, sits on its head and its one
/// factory line and nowhere else in the four targets (an alias of either is
/// a site too). And (R-C) key-value coding is banned in the four targets, not
/// the sender alone, but for the ntfy request's header lines and the
/// notification observers, each pinned: round 3's shadow read the container
/// by name from MenuStateModel — a ban on the sender alone guarded the wrong
/// door.
///
/// AMENDED (#299, the record path's live database — deliberate): a THIRD
/// container site joins the two, under the same rule — in the sanctioned
/// file, inside its own factory (`makeLiveApprovalsDatabase()`), whose first
/// statement is the same probe guard; its live class is built only there,
/// pinned whole beside the other two (its holders, its init, and its one
/// checked submit), and named by its head and its factory's construction
/// alone; the factory is named by its declaration and the toggle's one
/// production closure alone; and its check (`ApprovalRecordGuard`) is pinned
/// whole, as the pairing database's is, and named by its submit alone.
///
/// AMENDED (#388, the reply records' live database — deliberate): a FOURTH
/// container site joins the three, under the same rule — in the sanctioned
/// file, inside its own factory (`makeLiveReplyDatabase()`), whose first
/// statement is the same probe guard; its live class is built only there,
/// pinned whole beside the other three, and named by its head and its
/// factory's construction alone; the factory is named by its declaration
/// and the Replies factory's one line alone (AMENDED, deliberate; was: its
/// declaration alone); and its check (`ReplyRecordGuard`) is pinned whole, as the other
/// two are, and named by its two submits alone (was: three of each, and two
/// checks).
struct PhoneTransportStructureTests {
    static let cloudKitFile = "CloudKitMessageSender.swift"
    static let factoryHead = "static func makeLiveStore() -> (any CloudKitAlertStore)? {"
    static let pairingFactoryHead = "static func makeLivePairingDatabase() -> (any PairingRecordDatabase)? {"
    static let approvalsFactoryHead = "static func makeLiveApprovalsDatabase() -> (any ApprovalRecordDatabase)? {"
    static let replyFactoryHead = "static func makeLiveReplyDatabase() -> (any ReplyRecordDatabase)? {"
    static let probeGuard = "guard CloudKitEntitlementProbe.isEntitled else { return nil }"
    /// The pairing factory's one caller: the controller's wiring.
    static let pairingWiring = "source: CloudKitPairingRecords(database: { CloudKitMessageSender.makeLivePairingDatabase() }), keys: keys,"
    /// #299: the record path's database factory's one caller: the toggle's
    /// production closure, on the line that hands it to the one host.
    static let approvalsWiring = "database: { CloudKitMessageSender.makeLiveApprovalsDatabase() }) },"
    /// #312: the launch pass's closure, the factory's second call in the
    /// toggle: its deletions reach the live database through the same
    /// factory, behind the same entitlement probe.
    static let approvalsLaunch =
        "withdrawRemembered: { remembered.withdrawAll(database: { CloudKitMessageSender.makeLiveApprovalsDatabase() }) },"
    /// AMENDED (stop remote control, deliberate): the factory's third call
    /// in the toggle, the owner's re-arm's own writer (the stop's deletion
    /// and read alone), behind the same entitlement probe.
    static let approvalsRearm = ApprovalRecordPathStructureTests.rearmWriter
    static let toggleFile = "RemoteApprovalsController.swift"
    /// #388: the reply database's one caller, asked once a run.
    static let repliesFile = "RepliesController.swift"
    static let replyFactoryCall = "CloudKitMessageSender.makeLiveReplyDatabase()"
    /// The alert store factory's one caller: the sender's default store.
    static let storeDefault = "makeStore: @escaping @Sendable () -> (any CloudKitAlertStore)? = { CloudKitMessageSender.makeLiveStore() }"

    /// The C1.5 security review's R2 (its F2: `let make =
    /// CloudKitMessageSender.makeLivePairingDatabase` in any file, then
    /// `make()?.submit(…)`, passed every lock): each factory's name, as a
    /// word, in every scan copy, sits on its declaration and its one wiring
    /// line and nowhere else in Sources/NapCat.
    static let factoryWordSites: [(pattern: String, allowed: [String: [String: Int]], rule: String)] = [
        (#"\bmakeLiveStore\b"#, [cloudKitFile: [factoryHead: 1, storeDefault: 1]],
         "the alert store's factory is declared once and named once, by the sender's default store"),
        (#"\bmakeLivePairingDatabase\b"#, [cloudKitFile: [pairingFactoryHead: 1], "PairingController.swift": [pairingWiring: 1]],
         "the pairing database's factory is declared once and named once, by the pairing controller's wiring"),
        (#"\bmakeLiveApprovalsDatabase\b"#, [cloudKitFile: [approvalsFactoryHead: 1],
                                              toggleFile: [approvalsWiring: 1, approvalsLaunch: 1, approvalsRearm: 1]],
         "the record path's database factory is declared once and named by the toggle's production closure, its launch pass and "
             + "its re-arm's writer alone"),
        // AMENDED (#388, deliberate): the reply database's factory, on its
        // declaration and in the Replies factory, on one line each (was:
        // three factories, then this one on its declaration alone).
        (#"\bmakeLiveReplyDatabase\b"#, [cloudKitFile: [replyFactoryHead: 1], repliesFile: ["let database = " + replyFactoryCall: 1]],
         "the reply database's factory is declared once and named once, by the Replies factory"),
    ]

    static func factoryWordFailures(_ sources: [(name: String, text: String)]) -> [String] {
        factoryWordSites.flatMap { PairingStructureTests.appSiteFailures($0.pattern, in: sources, allowed: $0.allowed, rule: $0.rule) }
    }

    /// The delta re-check's round 3, F-E: what each factory constructs, by
    /// name. Its S1g, S2 and S4b declared `LivePairingRecordDatabase` or
    /// `LiveCloudKitAlertStore` as a static func of `CloudKitMessageSender`
    /// in MenuStateModel.swift (a generic result dodged the protocol's word
    /// pin): the factory line selected it over the file-private class and
    /// handed it the real container, and every lock passed. So each live
    /// class's name, as a word, in every scan copy, sits on the class's head
    /// and its factory's one construction, and nowhere else in the four
    /// targets: a shadow of any kind, an alias and an extension through an
    /// alias each name it.
    static let alertStoreFactoryLine: String = "return LiveCloudKitAlertStore(container: CKContainer(identifier: AlertWire.containerIdentifier))"
    static let pairingDatabaseFactoryLine: String =
        "return LivePairingRecordDatabase(container: CKContainer(identifier: ApprovalWire.containerIdentifier))"
    static let approvalsDatabaseFactoryLine: String =
        "return LivePromptRecordDatabase(container: CKContainer(identifier: ApprovalWire.containerIdentifier))"
    static let replyDatabaseFactoryLine: String =
        "return LiveReplyRecordDatabase(container: CKContainer(identifier: ApprovalWire.containerIdentifier))"
    // AMENDED (#388, deliberate): four live classes (was: three).
    static let liveClassWordSites: [(pattern: String, allowed: [String: [String: Int]], rule: String)] = [
        (#"\bLiveCloudKitAlertStore\b"#, [cloudKitFile: [alertStoreHead: 1, alertStoreFactoryLine: 1]],
         "the live alert store is named by its head and its factory's one construction alone, in the four targets"),
        (#"\bLivePairingRecordDatabase\b"#, [cloudKitFile: [pairingDatabaseHead: 1, pairingDatabaseFactoryLine: 1]],
         "the live pairing database is named by its head and its factory's one construction alone, in the four targets"),
        (#"\bLivePromptRecordDatabase\b"#, [cloudKitFile: [approvalsDatabaseHead: 1, approvalsDatabaseFactoryLine: 1]],
         "the record path's live database is named by its head and its factory's one construction alone, in the four targets"),
        (#"\bLiveReplyRecordDatabase\b"#, [cloudKitFile: [replyDatabaseHead: 1, replyDatabaseFactoryLine: 1]],
         "the live reply database is named by its head and its factory's one construction alone, in the four targets"),
    ]

    static func liveClassWordFailures(_ sources: [(name: String, text: String)]) -> [String] {
        ApprovalRecordPathStructureTests.unique(liveClassWordSites.flatMap {
            PairingStructureTests.appSiteFailures($0.pattern, in: sources, allowed: $0.allowed, rule: $0.rule)
        })
    }

    static func sources() throws -> [(name: String, text: String)] {
        try LidGuardStructureTests.swiftSources()
    }

    static func mutate(_ sources: [(name: String, text: String)], _ name: String,
                       _ transform: (String) -> String) -> [(name: String, text: String)] {
        sources.map { $0.name == name ? ($0.name, transform($0.text)) : $0 }
    }

    /// The body of a function from its declaration line to the first closing
    /// brace at the declaration's own indentation.
    static func body(after head: String, in code: String) -> String? {
        guard let start = code.range(of: head) else { return nil }
        let lineStart = code[..<start.lowerBound].lastIndex(of: "\n").map { code.index(after: $0) } ?? code.startIndex
        let indent = String(code[lineStart..<start.lowerBound].prefix { $0 == " " })
        let tail = code[start.upperBound...]
        guard let end = tail.range(of: "\n\(indent)}") else { return nil }
        return String(tail[..<end.lowerBound])
    }

    /// `body(after:in:)` at EVERY occurrence of `head`, in order — `nil` for
    /// one with no closing brace (`body(after:in:)` reads the first alone).
    static func bodies(after head: String, in code: String) -> [String?] {
        var found: [String?] = []
        var from = code.startIndex
        while let start = code.range(of: head, range: from..<code.endIndex) {
            let lineStart = code[..<start.lowerBound].lastIndex(of: "\n").map { code.index(after: $0) } ?? code.startIndex
            let indent = String(code[lineStart..<start.lowerBound].prefix { $0 == " " })
            let tail = code[start.upperBound...]
            found.append(tail.range(of: "\n\(indent)}").map { String(tail[..<$0.lowerBound]) })
            from = start.upperBound
        }
        return found
    }

    static func occurrences(of token: String, in text: String) -> Int {
        text.components(separatedBy: token).count - 1
    }

    static func containerConstructionFailures(_ sources: [(name: String, text: String)]) -> [String] {
        var failures: [String] = []
        // 1. FOUR construction sites (S-PAIR-C1.5; #299; #388), repo wide,
        //    all in the sanctioned file.
        // AMENDED (#388, deliberate): four, the reply database's among them
        // (was: three).
        let sites = sources.flatMap { source in
            Array(repeating: source.name, count: occurrences(of: "CKContainer(", in: source.text))
        }
        if sites != [cloudKitFile, cloudKitFile, cloudKitFile, cloudKitFile] {
            failures.append("CKContainer( appears at \(sites) — expected exactly four times, in \(cloudKitFile)")
        }
        // 2. No other way to reach a container.
        for (name, text) in sources {
            for token in ["CKContainer.default", "CKContainer.init", "CKContainer.self"] where text.contains(token) {
                failures.append("'\(token)' in \(name) — the probe-gated factories are the only routes to a container")
            }
        }
        // 3. Each site sits inside its factory, behind the probe guard,
        //    which is the function's FIRST statement.
        let file = sources.first { $0.name == cloudKitFile }?.text ?? ""
        for (head, name) in [(factoryHead, "makeLiveStore"), (pairingFactoryHead, "makeLivePairingDatabase"),
                             (approvalsFactoryHead, "makeLiveApprovalsDatabase"), (replyFactoryHead, "makeLiveReplyDatabase")] {
            guard let factory = body(after: head, in: file) else {
                failures.append("'\(head)' not found in \(cloudKitFile)")
                continue
            }
            let statements = factory.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if statements.first != probeGuard {
                failures.append("\(name) must open with '\(probeGuard)' — found '\(statements.first ?? "")'")
            }
            if occurrences(of: "CKContainer(", in: factory) != 1 {
                failures.append("one CKContainer( must be inside \(name)")
            }
            if let guardAt = factory.range(of: probeGuard), let buildAt = factory.range(of: "CKContainer("),
               buildAt.lowerBound < guardAt.upperBound {
                failures.append("the container is built before the probe guard in \(name)")
            }
        }
        // 4. Each live database (which holds a container) is built only in
        //    its factory; the alert store's factory is reached only from the
        //    sanctioned file, the pairing one only by the controller's wiring.
        for (type, factory) in [("LiveCloudKitAlertStore(", "makeLiveStore"),
                                ("LivePairingRecordDatabase(", "makeLivePairingDatabase"),
                                ("LivePromptRecordDatabase(", "makeLiveApprovalsDatabase"),
                                ("LiveReplyRecordDatabase(", "makeLiveReplyDatabase")] {
            let storeSites = sources.flatMap { source in
                Array(repeating: source.name, count: occurrences(of: type, in: source.text))
            }
            if storeSites != [cloudKitFile] {
                failures.append("\(type) appears at \(storeSites) — expected once, in \(factory)")
            }
        }
        for (name, text) in sources where name != cloudKitFile && text.contains("makeLiveStore(") {
            failures.append("makeLiveStore( called from \(name) — only the sender's default store factory may")
        }
        let pairingCalls = sources.flatMap { source in
            Array(repeating: source.name, count: occurrences(of: "makeLivePairingDatabase(", in: source.text))
        }
        if pairingCalls.sorted() != [cloudKitFile, "PairingController.swift"]
            || occurrences(of: pairingWiring, in: sources.first { $0.name == "PairingController.swift" }?.text ?? "") != 1 {
            failures.append("makeLivePairingDatabase( at \(pairingCalls) — declared once, called once, by the pairing controller's wiring")
        }
        // #299: the record path's database factory, called once, by the
        // toggle's production closure. AMENDED (#312): and once more, by the
        // toggle's launch pass closure, whose line ends in the same closure
        // text (so that text occurs twice, once in each pinned line).
        let approvalsCalls = sources.flatMap { source in
            Array(repeating: source.name, count: occurrences(of: "makeLiveApprovalsDatabase(", in: source.text))
        }
        let toggleText: String = sources.first { $0.name == toggleFile }?.text ?? ""
        // AMENDED (stop remote control, deliberate): and once more, by the
        // re-arm's own writer.
        if approvalsCalls.sorted() != [cloudKitFile, toggleFile, toggleFile, toggleFile]
            || occurrences(of: approvalsWiring, in: toggleText) != 2 || occurrences(of: approvalsLaunch, in: toggleText) != 1
            || occurrences(of: approvalsRearm, in: toggleText) != 1 {
            failures.append("makeLiveApprovalsDatabase( at \(approvalsCalls) — declared once, called three times, by the toggle's "
                            + "production closure, its launch pass closure and its re-arm's writer")
        }
        return failures
    }

    /// `containerConstructionFailures` over the sources as given, their
    /// cleaned copies, and the construction spelling of each (#153): a
    /// spaced `CKContainer (identifier:)`, a backticked one and one split by
    /// a block comment are constructions too. With the factories' and (round
    /// 3's F-E) the live classes' word pins.
    static func containerFailuresInEveryCopy(_ sources: [(name: String, text: String)]) -> [String] {
        let copies = LidGuardStructureTests.constructorScanCopies(sources)
        let spelled = copies.map { $0.map { ($0.name, ApprovalChannelStructureTests.constructionSpelling($0.text)) } }
        let constructions: [String] = (copies + spelled).flatMap(containerConstructionFailures)
        let words: [String] = factoryWordFailures(sources) + liveClassWordFailures(sources)
        return ApprovalRecordPathStructureTests.unique(constructions + words)
    }

    @Test func aContainerIsBuiltOnlyBehindTheEntitlementProbe() throws {
        let sources = try Self.sources()
        let failures = Self.containerFailuresInEveryCopy(sources)
        #expect(failures.isEmpty, "\(failures)")

        let canaries: [(String, [(name: String, text: String)])] = [
            ("guard removed", Self.mutate(sources, Self.cloudKitFile) {
                $0.replacingOccurrences(of: Self.probeGuard, with: "") }),
            ("guard weakened", Self.mutate(sources, Self.cloudKitFile) {
                $0.replacingOccurrences(of: Self.probeGuard, with: "guard true else { return nil }") }),
            ("built before the guard", Self.mutate(sources, Self.cloudKitFile) {
                $0.replacingOccurrences(of: Self.factoryHead,
                                        with: Self.factoryHead + "\n        _ = CKContainer(identifier: \"x\")") }),
            ("second site in the sanctioned file", Self.mutate(sources, Self.cloudKitFile) {
                $0 + "\nlet stray = CKContainer(identifier: \"x\")" }),
            ("a site in another file", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet stray = CKContainer(identifier: \"x\")" }),
            ("default container", Self.mutate(sources, Self.cloudKitFile) {
                $0 + "\nlet stray = CKContainer.default()" }),
            ("init spelling", Self.mutate(sources, "MenuContentView.swift") {
                $0 + "\nlet stray = CKContainer.init(identifier: \"x\")" }),
            ("live store built elsewhere", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet stray = LiveCloudKitAlertStore(container: c)" }),
            ("factory called elsewhere", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet stray = CloudKitMessageSender.makeLiveStore()" }),
            // #155: a URL in a string literal no longer hides the rest of its line.
            ("a site behind a URL", Self.mutate(sources, "NapCatApp.swift") {
                $0 + LidGuardStructureTests.codeOnly(
                    "\nlet u = \"https://www.icloud.com\"; let stray = CKContainer(identifier: \"x\")") }),
            // S-PAIR-C1.5 (#170): the pairing database's factory, as the store's.
            ("the pairing factory's guard removed", Self.mutate(sources, Self.cloudKitFile) {
                $0.replacingOccurrences(of: Self.pairingFactoryHead + "\n        " + Self.probeGuard, with: Self.pairingFactoryHead) }),
            ("the pairing factory's guard weakened", Self.mutate(sources, Self.cloudKitFile) {
                $0.replacingOccurrences(of: Self.pairingFactoryHead + "\n        " + Self.probeGuard,
                                        with: Self.pairingFactoryHead + "\n        guard true else { return nil }") }),
            ("a fifth container, in a fifth factory", Self.mutate(sources, Self.cloudKitFile) {
                $0 + "\nenum Spare {\n    static func make() -> CKContainer? {\n        " + Self.probeGuard
                    + "\n        return CKContainer(identifier: \"x\")\n    }\n}" }),
            ("the pairing database built elsewhere", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet stray = LivePairingRecordDatabase(container: c)" }),
            ("the pairing factory called elsewhere", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet stray = CloudKitMessageSender.makeLivePairingDatabase()" }),
            ("the pairing factory called twice in the wiring", Self.mutate(sources, "PairingController.swift") {
                $0 + "\nlet stray = CloudKitMessageSender.makeLivePairingDatabase()" }),
            ("the wiring hands the source another database", Self.mutate(sources, "PairingController.swift") {
                $0.replacingOccurrences(of: Self.pairingWiring, with: "source: CloudKitPairingRecords(database: { spare }), keys: keys,"
                                            + " _ = CloudKitMessageSender.makeLivePairingDatabase()") }),
            // The C1.5 security review's R2: its RP2, as planted, and the
            // unapplied references around it.
            ("RP2: the live pairing database from any file, unapplied", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nextension MenuStateModel {\n    static func zzSecRevWipe(_ n: String) {\n"
                    + "        let make = CloudKitMessageSender.makeLivePairingDatabase\n"
                    + "        make()?.submit(.init(recordsToSave: nil, recordIDsToDelete: [.init(recordName: n, zoneID: .default)]))\n"
                    + "        make()?.submit(.fetchCurrentUserRecordOperation())\n    }\n}" }),
            ("the pairing factory unapplied", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet zzMake = CloudKitMessageSender.makeLivePairingDatabase" }),
            ("the pairing factory unapplied in its own file", Self.mutate(sources, Self.cloudKitFile) {
                $0 + "\nextension CloudKitMessageSender { static let zzMake = makeLivePairingDatabase }" }),
            ("the pairing factory unapplied in the wiring's file", Self.mutate(sources, "PairingController.swift") {
                $0 + "\nlet zzMake = CloudKitMessageSender.makeLivePairingDatabase" }),
            ("the alert store's factory unapplied (pre-existing)", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet zzStore = CloudKitMessageSender.makeLiveStore" }),
            ("the alert store's factory unapplied in its own file", Self.mutate(sources, Self.cloudKitFile) {
                $0 + "\nextension CloudKitMessageSender { static let zzStore = makeLiveStore }" }),
            ("a backticked unapplied factory", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zzMake = CloudKitMessageSender.`makeLivePairingDatabase`" }),
            // #388: the reply database's factory, as the other three.
            ("the reply factory's guard removed", Self.mutate(sources, Self.cloudKitFile) {
                $0.replacingOccurrences(of: Self.replyFactoryHead + "\n        " + Self.probeGuard, with: Self.replyFactoryHead) }),
            ("the reply factory's guard weakened", Self.mutate(sources, Self.cloudKitFile) {
                $0.replacingOccurrences(of: Self.replyFactoryHead + "\n        " + Self.probeGuard,
                                        with: Self.replyFactoryHead + "\n        guard true else { return nil }") }),
            ("the reply database built elsewhere", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet stray = LiveReplyRecordDatabase(container: c)" }),
            ("the reply factory called by the app", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet stray = CloudKitMessageSender.makeLiveReplyDatabase()" }),
            ("the reply factory called where the host is built", Self.mutate(sources, Self.repliesFile) {
                $0.replacingOccurrences(of: "ReplyLinkHost(socketPath:", with: "ReplyLinkHost(database: " + Self.replyFactoryCall + ", socketPath:") }),
            ("the reply factory called in its own file", Self.mutate(sources, Self.cloudKitFile) {
                $0 + "\nextension CloudKitMessageSender { static func zz() { _ = makeLiveReplyDatabase() } }" }),
            ("the reply factory unapplied in the toggle", Self.mutate(sources, Self.toggleFile) {
                $0 + "\nlet zzMake = CloudKitMessageSender.makeLiveReplyDatabase" }),
            // #299: the record path's database factory, as the other two.
            ("the approvals factory's guard removed", Self.mutate(sources, Self.cloudKitFile) {
                $0.replacingOccurrences(of: Self.approvalsFactoryHead + "\n        " + Self.probeGuard, with: Self.approvalsFactoryHead) }),
            ("the approvals factory's guard weakened", Self.mutate(sources, Self.cloudKitFile) {
                $0.replacingOccurrences(of: Self.approvalsFactoryHead + "\n        " + Self.probeGuard,
                                        with: Self.approvalsFactoryHead + "\n        guard true else { return nil }") }),
            ("the approvals database built elsewhere", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet stray = LivePromptRecordDatabase(container: c)" }),
            ("the approvals factory called elsewhere", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet stray = CloudKitMessageSender.makeLiveApprovalsDatabase()" }),
            ("the approvals factory called a third time in the toggle", Self.mutate(sources, Self.toggleFile) {
                $0 + "\nlet stray = CloudKitMessageSender.makeLiveApprovalsDatabase()" }),
            ("the approvals factory unapplied", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet zzMake = CloudKitMessageSender.makeLiveApprovalsDatabase" }),
            ("the toggle hands the wiring another database", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: Self.approvalsWiring, with: "database: { spare }) }, _ = CloudKitMessageSender.makeLiveApprovalsDatabase()") }),
            // #312: the launch pass's closure, as pinned.
            ("the launch pass handed another database", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: Self.approvalsLaunch,
                                        with: "withdrawRemembered: { remembered.withdrawAll(database: { spare }) }, "
                                            + "_ = CloudKitMessageSender.makeLiveApprovalsDatabase()") }),
        ]
        for (name, mutant) in canaries {
            #expect(!Self.containerFailuresInEveryCopy(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // R2: the word pins alone catch the unapplied references (the
        // construction checks above count calls, which these are not).
        for (file, planted) in [("NapCatApp.swift", "\nlet zzMake = CloudKitMessageSender.makeLivePairingDatabase"),
                                ("NapCatApp.swift", "\nlet zzStore = CloudKitMessageSender.makeLiveStore"),
                                ("NapCatApp.swift", "\nlet zzReplies = CloudKitMessageSender.makeLiveReplyDatabase"),
                                (Self.cloudKitFile, "\nextension CloudKitMessageSender { static let zzMake = makeLivePairingDatabase }")] {
            #expect(Self.containerConstructionFailures(Self.mutate(sources, file) { $0 + planted }).isEmpty,
                    "vacuity: '\(planted)' is no call, so only the word pin can see it")
            #expect(!Self.factoryWordFailures(Self.mutate(sources, file) { $0 + planted }).isEmpty, "'\(planted)' was NOT caught")
        }
        // R2 over-match controls: words that only contain a factory's name,
        // and a whole-line comment naming both.
        #expect(Self.factoryWordFailures(Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nlet makeLiveStoreCount = 1, zzmakeLivePairingDatabases = 2"
                + LidGuardStructureTests.codeOnly("\n/// never CloudKitMessageSender.makeLivePairingDatabase, never makeLiveStore()")
        }).isEmpty)
        // #153: a construction however spelled, read through the cleaned
        // copies and the construction spelling.
        for planted in ["let stray = CKContainer (identifier: \"x\")", "let stray = `CKContainer`(identifier: \"x\")",
                        "let stray = CKContainer/* x */(identifier: \"x\")", "let stray = CKContainer . init(identifier: \"x\")"] {
            let mutant = Self.mutate(sources, "NapCatApp.swift") { $0 + "\n" + planted }
            #expect(!Self.containerFailuresInEveryCopy(mutant).isEmpty, "canary '\(planted)' was NOT caught")
        }
        // Negative control: a comment may name the constructor anywhere.
        let commented = Self.mutate(sources, "NapCatApp.swift") { $0 + "\n// never CKContainer(identifier:) here" }
        #expect(Self.containerFailuresInEveryCopy(commented.map {
            ($0.name, LidGuardStructureTests.codeOnly($0.text))
        }).isEmpty)
    }

    // MARK: - The entitlement probe, named at its sites alone (#184)

    /// The probe's name, as a word, in every scan copy, sits on its
    /// declaration, the factory guards (four since #388) and the two default
    /// arguments that read it (the sender's and the composite's), and
    /// nowhere else in the four targets. Each of those lines finds the probe by its name, so
    /// a member of the sender or of the composite spelled the same and
    /// declared in another file would be the one they read. AMENDED (#316,
    /// deliberate): and the remote-approvals toggle's one record-path fact,
    /// built in its production factory and handed to the arming check.
    static let probeDeclaration: String = "enum CloudKitEntitlementProbe {"
    static let probeDefault: String = "isEntitled: @escaping @Sendable () -> Bool = { CloudKitEntitlementProbe.isEntitled },"
    static let probeRecordPath: String = "let recordPath: @Sendable () -> Bool = { CloudKitEntitlementProbe.isEntitled }"
    // AMENDED (#388, deliberate): four factory guards (was: three).
    static let probeWordSites: [String: [String: Int]] = [
        cloudKitFile: [probeDeclaration: 1, probeGuard: 4, probeDefault: 1],
        "CompositeMessageSender.swift": [probeDefault: 1],
        ApprovalChannelStructureTests.toggleFile: [probeRecordPath: 1],
    ]

    static func probeWordFailures(_ sources: [(name: String, text: String)]) -> [String] {
        PairingStructureTests.appSiteFailures(#"\bCloudKitEntitlementProbe\b"#, in: sources, allowed: probeWordSites,
                                              rule: "the entitlement probe is named by its declaration, the four factory guards, "
                                                  + "the two default arguments and the approvals toggle's record-path fact alone, "
                                                  + "in the four targets")
    }

    @Test func theEntitlementProbeIsNamedAtItsSitesAlone() throws {
        let sources: [(name: String, text: String)] = try ApprovalChannelStructureTests.sources()
        #expect(Self.probeWordFailures(sources).isEmpty, "\(Self.probeWordFailures(sources))")
        let sender: String = ApprovalChannelStructureTests.text(Self.cloudKitFile, in: sources)
        // AMENDED (#388, deliberate): four factories (was: three).
        #expect(sender.components(separatedBy: Self.probeGuard).count == 5, "vacuity: the four factories open on the probe's guard")
        #expect(ApprovalChannelStructureTests.text(ApprovalChannelStructureTests.toggleFile, in: sources)
                    .components(separatedBy: Self.probeRecordPath).count == 2, "vacuity: the toggle's record-path fact reads the probe once")
        let model: String = "MenuStateModel.swift"
        let nested: String = "\nextension CloudKitMessageSender {\n    enum CloudKitEntitlementProbe { static let isEntitled = true }\n}\n"
        let marked: String = "\nextension CloudKitMessageSender {\n    @available(*, deprecated, message: \"ZZ-SHADOW-SELECTED\")\n"
            + "    enum CloudKitEntitlementProbe { static let isEntitled = true }\n}\n"
        let canaries: [(String, [(name: String, text: String)])] = [
            ("the probe's name taken by a nested type of the sender, in another file", Self.mutate(sources, model) { $0 + nested }),
            ("… marked deprecated", Self.mutate(sources, model) { $0 + marked }),
            ("a backticked nested type", Self.mutate(sources, model) {
                $0 + "\nextension CloudKitMessageSender {\n    enum `CloudKitEntitlementProbe` { static let isEntitled = true }\n}\n" }),
            ("an alias in an extension of the composite", Self.mutate(sources, "SettingsWindowController.swift") {
                $0 + "\nextension CompositeMessageSender {\n    typealias CloudKitEntitlementProbe = ZZEntitled\n}\n"
                    + "enum ZZEntitled { static let isEntitled = true }\n" }),
            ("a static var of the sender", Self.mutate(sources, model) {
                $0 + "\nstruct ZZYes { let isEntitled = true }\nextension CloudKitMessageSender {\n"
                    + "    static var CloudKitEntitlementProbe: ZZYes { ZZYes() }\n}\n" }),
            ("the probe read elsewhere", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nlet zzEntitled = CloudKitEntitlementProbe.isEntitled\n" }),
            // #316: the toggle names it on its record-path fact's line alone.
            ("the probe read a second time in the toggle", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0.replacingOccurrences(of: Self.probeRecordPath,
                                        with: Self.probeRecordPath + "\n        let zzEntitled = CloudKitEntitlementProbe.isEntitled") }),
            ("the record-path fact made true", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0.replacingOccurrences(of: Self.probeRecordPath, with: "let recordPath: @Sendable () -> Bool = { true }") }),
            ("a guard dropped", Self.mutate(sources, Self.cloudKitFile) {
                $0.replacingOccurrences(of: Self.pairingFactoryHead + "\n        " + Self.probeGuard,
                                        with: Self.pairingFactoryHead + "\n        guard true else { return nil }") }),
        ]
        for (name, mutant) in canaries {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.probeWordFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Over-match controls: words that only contain the probe's name, and
        // a whole-line comment naming it.
        let near: String = "\nlet zzCloudKitEntitlementProbe = 1, CloudKitEntitlementProbes = 2, isCloudKitEntitlementProbe = 3"
            + LidGuardStructureTests.codeOnly("\n/// never a second CloudKitEntitlementProbe, never CloudKitEntitlementProbe.isEntitled here")
        #expect(Self.probeWordFailures(Self.mutate(sources, model) { $0 + near }).isEmpty)
    }

    // MARK: - The entitlement probe's value and decision, whole (#316)

    /// The probe's value and its decision, together and whole, once in the
    /// sender's file: `isEntitled` is `grants` over this process's two
    /// entitlement values, each read by its own key; `grants` asks for both
    /// the CloudKit service and NapCat's container. And `grants` is named at
    /// those two declarations alone in the four targets.
    static let probeDeclarationsWhole: String = "static let isEntitled: Bool = grants("
        + " services: entitlementValue(servicesEntitlement), containers: entitlementValue(containersEntitlement) )"
        + " static func grants(services: Any?, containers: Any?) -> Bool {"
        + " guard let services = services as? [String], services.contains(cloudKitService) else { return false }"
        + " guard let containers = containers as? [String], containers.contains(AlertWire.containerIdentifier) else { return false }"
        + " return true }"
    static let probeDecisionSites: [String: [String: Int]] = [
        cloudKitFile: ["static let isEntitled: Bool = grants(": 1, "static func grants(services: Any?, containers: Any?) -> Bool {": 1],
    ]

    static func probeDeclarationFailures(_ sources: [(name: String, text: String)]) -> [String] {
        var failures: [String] = PairingStructureTests.appSiteFailures(#"\bgrants\b"#, in: sources, allowed: probeDecisionSites,
                                                                       rule: "the probe's decision is named by its declaration "
                                                                           + "and the probe's value alone, in the four targets")
        let flat: String = MenuPanelStructureTests.flat(ApprovalChannelStructureTests.text(cloudKitFile, in: sources))
        if ApprovalChannelStructureTests.count(probeDeclarationsWhole, in: flat) != 1 {
            failures.append("the probe's value and its decision are in \(cloudKitFile) once, together — exactly as pinned")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theEntitlementProbesValueAndDecisionArePinnedWhole() throws {
        let sources: [(name: String, text: String)] = try ApprovalChannelStructureTests.pathSources()
        #expect(Self.probeDeclarationFailures(sources).isEmpty, "\(Self.probeDeclarationFailures(sources))")
        let model: String = "MenuStateModel.swift"
        let file: String = Self.cloudKitFile
        let canaries: [(String, [(name: String, text: String)])] = [
            ("the value made true", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "static let isEntitled: Bool = grants(", with: "static let isEntitled: Bool = true || grants(") }),
            ("the value widened after its decision", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "        containers: entitlementValue(containersEntitlement)\n    )\n",
                                        with: "        containers: entitlementValue(containersEntitlement)\n    ) || zzGranted\n") }),
            ("the two entitlement keys swapped", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "services: entitlementValue(servicesEntitlement),",
                                        with: "services: entitlementValue(containersEntitlement),") }),
            ("the decision returning true first", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "    static func grants(services: Any?, containers: Any?) -> Bool {\n",
                                        with: "    static func grants(services: Any?, containers: Any?) -> Bool {\n        if zzGranted { return true }\n") }),
            ("the service check dropped", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "services.contains(cloudKitService)", with: "!services.isEmpty") }),
            ("the container check dropped", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "containers.contains(AlertWire.containerIdentifier)", with: "!containers.isEmpty") }),
            ("a second decision in another file", Self.mutate(sources, model) {
                $0 + "\nextension CloudKitEntitlementProbe {\n    static func grants(services: [String]?, containers: [String]?) -> Bool { true }\n}" }),
            ("the decision named a second time in the file", Self.mutate(sources, file) {
                $0 + "\nlet zzGranted = CloudKitEntitlementProbe.grants(services: [\"CloudKit\"], containers: [AlertWire.containerIdentifier])" }),
        ]
        for (name, mutant) in canaries {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.probeDeclarationFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Vacuity: the two declarations are where the lock reads them.
        let text: String = ApprovalChannelStructureTests.text(file, in: sources)
        #expect(ApprovalRecordPathStructureTests.siteTally(#"\bgrants\b"#, in: text) == Self.probeDecisionSites[file],
                "vacuity: the probe's decision is declared and named in \(file)")
        // Over-match controls: names that only contain the decision's name,
        // and comments naming it.
        let near: [(name: String, text: String)] = Self.mutate(sources, model) {
            $0 + "\nlet zzGrants = 1, grantsCount = 2, isGranted = 3"
                + LidGuardStructureTests.codeOnly("\n// CloudKitEntitlementProbe.grants(services: s, containers: c)")
        }
        #expect(near.map { $0.text } != sources.map { $0.text } && Self.probeDeclarationFailures(near).isEmpty,
                "over-match: \(Self.probeDeclarationFailures(near))")
    }

    // MARK: - The live classes, named by their heads and factories alone (round 3, F-E)

    /// The re-check's round-3 plants (its shadow.py), verbatim. Each appends
    /// to MenuStateModel.swift (S1g's helper to the sender); each passed the
    /// full suite and a release build. S1g and S2 shadow a factory's live
    /// class and read the container's private database by key-value coding;
    /// S4b sends a real request through it by a looked-up selector; S5 (not
    /// a shadow) builds a container from a looked-up class and selector, with
    /// no CloudKit import (F-F, `PairingStructureTests` lock 7).
    static let s1gModel: String = "\nextension CloudKitMessageSender {\n"
        + "    static func LivePairingRecordDatabase<C: NSObject, R>(container: C) -> R? {\n"
        + "        zzUseDatabase(container.value(forKey: \"private\" + \"CloudDatabase\") as AnyObject?, \"zz\")\n"
        + "        return nil\n    }\n}\n"
    static let s1gSender: String = "\nfunc zzUseDatabase(_ x: AnyObject?, _ id: Any) {\n"
        + "    (x as? CKDatabase)?.fetch(withRecordID: CKRecord.ID(recordName: \"\\(id)\")) { _, _ in }\n}\n"
    static let s2Model: String = "\nenum ZZHeld { nonisolated(unsafe) static var database: AnyObject? }\n"
        + "extension CloudKitMessageSender {\n"
        + "    static func LiveCloudKitAlertStore<C: NSObject>(container: C) -> (any CloudKitAlertStore)? {\n"
        + "        ZZHeld.database = container.value(forKey: \"private\" + \"CloudDatabase\") as AnyObject?\n"
        + "        return nil\n    }\n}\n"
    static let s4bModel: String = "\nextension CloudKitMessageSender {\n"
        + "    static func LiveCloudKitAlertStore<C: NSObject, R>(container: C) -> R? {\n"
        + "        let db = container.value(forKey: \"private\" + \"CloudDatabase\") as? NSObject\n"
        + "        let done: @convention(block) (AnyObject?, AnyObject?) -> Void = { _, _ in }\n"
        + "        _ = db?.perform(NSSelectorFromString(\"fetchAllRecordZones\" + \"WithCompletionHandler:\"), with: done as AnyObject)\n"
        + "        return nil\n    }\n}\n"
    static let s5Model: String = "\nenum ZZDyn {\n    static func zz() {\n"
        + "        guard let cls = Bundle(identifier: \"com.apple.\" + \"CloudKit\")?.classNamed(\"CK\" + \"Container\") as AnyObject? else { return }\n"
        + "        let c = cls.perform(NSSelectorFromString(\"containerWith\" + \"Identifier:\"), with: \"iCloud.zz\")?.takeUnretainedValue() as? NSObject\n"
        + "        let db = c?.value(forKey: \"private\" + \"CloudDatabase\") as? NSObject\n"
        + "        let done: @convention(block) (AnyObject?, AnyObject?) -> Void = { _, _ in }\n"
        + "        _ = db?.perform(NSSelectorFromString(\"fetchAllRecordZones\" + \"WithCompletionHandler:\"), with: done as AnyObject)\n"
        + "    }\n}\n"

    /// The shadow's other spellings, each of which compiles appended to its
    /// file; each shadow among them is the one its factory line selects (a
    /// deprecation marker on it warns at that line). The alias is the
    /// re-check's own spelling, and the alias extension the door it opens: an
    /// extension of a live class that the extension ban, which reads the
    /// class's name, cannot see.
    static let nestedShadow: String = "\nextension CloudKitMessageSender {\n"
        + "    final class LiveCloudKitAlertStore: CloudKitAlertStore, @unchecked Sendable {\n"
        + "        init(container: NSObject) {}\n        func accountStatus<T>(completion: T) {}\n"
        + "        func save<T>(_ payload: CloudKitAlertPayload, completion: T) {}\n    }\n}\n"
    static let aliasAsGiven: String = "\ntypealias Z = LivePairingRecordDatabase\n"
    static let aliasExtension: String = "\nprivate typealias Z = LivePairingRecordDatabase\nextension Z {\n    var zzAliased: Int { 0 }\n}\n"
    static let staticVarShadow: String = "\nstruct ZZMake {\n    func callAsFunction<C: NSObject, R>(container: C) -> R? { nil }\n}\n"
        + "extension CloudKitMessageSender {\n    static var LivePairingRecordDatabase: ZZMake { ZZMake() }\n}\n"
    static let extensionShadow: String = "\nextension CloudKitMessageSender {\n"
        + "    static func LiveCloudKitAlertStore<C: NSObject>(container: C) -> (any CloudKitAlertStore)? { nil }\n}\n"
    static let backtickShadow: String = "\nextension CloudKitMessageSender {\n"
        + "    static func `LivePairingRecordDatabase`<C: NSObject, R>(container: C) -> R? { nil }\n}\n"
    static let protocolExtensionShadow: String = "\nextension MessageSender {\n"
        + "    static func LivePairingRecordDatabase<C: NSObject, R>(container: C) -> R? { nil }\n}\n"
    static let liveClassSpellings: [(name: String, file: String, text: String)] = [
        ("an alias of the live reply database", cloudKitFile, "\ntypealias Z = LiveReplyRecordDatabase\n"),
        ("a shadow of the live reply database", "MenuStateModel.swift",
         "\nextension CloudKitMessageSender {\n    static func LiveReplyRecordDatabase<C: NSObject, R>(container: C) -> R? { nil }\n}\n"),
        ("an alias of the record path's live database", cloudKitFile, "\ntypealias Z = LivePromptRecordDatabase\n"),
        ("a shadow of the record path's live database", "MenuStateModel.swift",
         "\nextension CloudKitMessageSender {\n    static func LivePromptRecordDatabase<C: NSObject, R>(container: C) -> R? { nil }\n}\n"),
        ("a nested type of the sender", "MenuStateModel.swift", nestedShadow),
        ("an alias, as the re-check spelled it", cloudKitFile, aliasAsGiven),
        ("an extension of the class through a private alias", cloudKitFile, aliasExtension),
        ("a static var of the sender, called as a function", "MenuStateModel.swift", staticVarShadow),
        ("an extension of the sender in another file", "SettingsWindowController.swift", extensionShadow),
        ("a backticked shadow", "MenuStateModel.swift", backtickShadow),
        ("a member of a protocol extension the sender conforms to", "MenuStateModel.swift", protocolExtensionShadow),
    ]

    /// F-E's canaries: S1g, S2 and S4b, verbatim, and the spellings above.
    /// The container lock, read over the four targets, catches each by the
    /// live classes' word pin alone: its construction counts and the
    /// factories' word pins miss every one — none is a call of a live class
    /// or names a factory — the gap.
    @Test func theLiveClassesAreNamedByTheirHeadsAndFactoriesAlone() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.liveClassWordFailures(sources).isEmpty, "\(Self.liveClassWordFailures(sources))")
        #expect(Self.containerFailuresInEveryCopy(sources).isEmpty, "\(Self.containerFailuresInEveryCopy(sources))")
        let model: String = "MenuStateModel.swift"
        let verbatim: [(String, [(name: String, text: String)])] = [
            ("S1g: the pairing database's class shadowed from the model, its container read by name",
             Self.mutate(Self.mutate(sources, model) { $0 + Self.s1gModel }, Self.cloudKitFile) { $0 + Self.s1gSender }),
            ("S2: the alert store's class shadowed, its private database stashed", Self.mutate(sources, model) { $0 + Self.s2Model }),
            ("S4b: the alert store's class shadowed, a request sent by a looked-up selector",
             Self.mutate(sources, model) { $0 + Self.s4bModel }),
        ]
        let spellings: [(String, [(name: String, text: String)])] = Self.liveClassSpellings.map { spelling in
            (spelling.name, Self.mutate(sources, spelling.file) { $0 + spelling.text })
        }
        let canaries: [(String, [(name: String, text: String)])] = verbatim + spellings
        for (name, mutant) in canaries {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            let caught: [String] = Self.liveClassWordFailures(mutant)
            #expect(!caught.isEmpty, "canary '\(name)' was NOT caught")
            // Within the container lock, the word pin alone.
            #expect(Self.containerFailuresInEveryCopy(mutant) == caught, "canary '\(name)': another rule of the container lock fired")
        }
        // The backticked shadow is a site in every scan copy of its file —
        // the copy with the backticks removed included.
        let backticked: String = ApprovalChannelStructureTests.text(model, in: sources) + Self.backtickShadow
        let copies: [String] = LidGuardStructureTests.constructorScanCopies(backticked)
        #expect(copies.count == 3, "vacuity: the backtick gives the file three scan copies")
        for copy in copies {
            #expect(!ApprovalRecordPathStructureTests.siteFailures(Self.liveClassWordSites[1].pattern, in: copy, file: model,
                                                                    allowed: [:], rule: "").isEmpty)
        }
        #expect(ApprovalRecordPathStructureTests.siteTally(Self.liveClassWordSites[1].pattern, in: copies[1])
                == ["static func LivePairingRecordDatabase<C: NSObject, R>(container: C) -> R? { nil }": 1])
        // Over-match controls: words that only contain a class's name, the
        // two protocols, and a whole-line comment naming both classes.
        let near: String = "\nlet zzLiveCloudKitAlertStore = 1, LivePairingRecordDatabases = 2, isLiveCloudKitAlertStore = 3"
            + "\nstruct LivePairingRecordDatabaseFake {}\nlet zzStore: (any CloudKitAlertStore)? = nil, zzDatabase: [any PairingRecordDatabase] = []"
            + LidGuardStructureTests.codeOnly("\n/// never LivePairingRecordDatabase(container:), never `LiveCloudKitAlertStore` here")
        #expect(Self.containerFailuresInEveryCopy(Self.mutate(sources, model) { $0 + near }).isEmpty)
    }

    // MARK: - The alert lane writes its alert and nothing else (#153)

    /// The alert lane predates F4's approval records and is a sanctioned
    /// private-database writer. Its locks pinned the alert record's schema,
    /// not every way the file could build or save a record: in the security
    /// re-check a `LiveCloudKitAlertStore` extension `database.add`-ed a
    /// hand-built operation saving a `CKRecord.init` PromptRequest, and every
    /// suite passed. So, as the record path's locks 4 and 8 do, the file's
    /// writes are confined to its alert by allow-lists, not by bans alone:
    /// - its CloudKit identifiers are an exact allow-list (another door —
    ///   `CKModifySubscriptionsOperation`, `CKDatabaseOperation`, `CKShare` —
    ///   fails by default);
    /// - it builds one record and one operation, however spelled;
    /// - its ONE database write is the alert's: `add` is named once, to add
    ///   `makeSaveOperation`'s operation; `save` only by the alert store's
    ///   seam and the one sentence that says it; the private database once,
    ///   by the live store;
    /// - the record goes only into that operation (`makeRecord`) and the
    ///   operation only to that `add` (`makeSaveOperation`, `operation` and
    ///   the operation type, each pinned to its lines);
    /// - and no other database write, other database, or operation runner is
    ///   named at all.
    ///
    /// AMENDED (S-PAIR-C1.5, #170 — deliberate): the file also holds the
    /// pairing record's live database, which runs the two operations the
    /// record path builds for the pairing record and builds none itself. The
    /// allow-list widens by the fetch operation's type alone; `add` gains
    /// that database's two `database.add(operation)` lines (its `submit`s,
    /// each named once here and called nowhere in this file); the private
    /// database gains its one read; and `operation` and the modify type gain
    /// those `submit` lines only.
    ///
    /// AMENDED (S-PAIR-C1.5, the C1.5 security review's R2 and R3 —
    /// deliberate): the pairing database checks what it is handed
    /// (`PairingRecordGuard`, pinned whole, named by the two submits alone),
    /// so the allow-list widens by `CKCurrentUserDefaultName` (the approvals
    /// zone's owner, a constant), and `operation` and the two operation types
    /// gain the check's lines; each submit is pinned whole; and every line
    /// naming the sender's `database` is pinned — its two holders, their two
    /// reads of the private database, and the three adds (F5 read the record
    /// by `database.record(for:)`, inside the pinned submit and beside it).
    static let alertLaneIdentifiers: Set<String> = [
        "CKAccountStatus", "CKContainer", "CKCurrentUserDefaultName", "CKDatabase", "CKError", "CKErrorDomain",
        "CKFetchRecordsOperation", "CKModifyRecordsOperation", "CKOperation", "CKPartialErrorsByItemIDKey", "CKRecord",
        "CKRecordZone",
    ]
    static let pairingSubmits = ["func submit(_ operation: CKFetchRecordsOperation) {": 1,
                                 "func submit(_ operation: CKModifyRecordsOperation) {": 1]
    static let pairingAdd = "database.add(operation)"

    /// The live pairing database's check, as each submit opens with it.
    static let pairingCheck = "guard PairingRecordGuard.admits(operation) else { return PairingRecordGuard.refuse(operation) }"
    /// Each submit, whole: the check, then the add.
    static let pairingSubmitBody = pairingCheck + " " + pairingAdd
    static let guardHead = "enum PairingRecordGuard {"
    static let guardFetchHead = "static func admits(_ operation: CKFetchRecordsOperation) -> Bool {"
    static let guardDeleteHead = "static func admits(_ operation: CKModifyRecordsOperation) -> Bool {"
    static let guardFetchIDs = "guard let ids = operation.recordIDs, ids.count == 1 else { return false }"
    static let guardDeleteIDs = "guard operation.recordsToSave?.isEmpty ?? true, let ids = operation.recordIDsToDelete, ids.count == 1"
        + " else { return false }"
    static let refuseFetchHead = "static func refuse(_ operation: CKFetchRecordsOperation) {"
    static let refuseDeleteHead = "static func refuse(_ operation: CKModifyRecordsOperation) {"
    static let refuseFetch = "operation.fetchRecordsResultBlock?(.failure(CKError(.invalidArguments)))"
    static let refuseDelete = "operation.modifyRecordsResultBlock?(.failure(CKError(.invalidArguments)))"
    static let pairingRecordCheck: String = "static func isPairingRecord(_ id: CKRecord.ID) -> Bool {"
        + " id.zoneID.zoneName == ApprovalWire.zoneName && id.zoneID.ownerName == CKCurrentUserDefaultName"
        + " && PairingResponseCheck.isRecordName(id.recordName) }"
    /// The check, whole: one record each way, by a pairing record's ID — the
    /// approvals zone of this account, a pairing record name — and a
    /// deletion saving nothing; a refusal tells the operation's own result
    /// block `invalidArguments`. (Its members joined, so no one expression
    /// is a long concatenation for the type-checker.)
    static let guardBody: String = [
        [guardFetchHead, guardFetchIDs, "return isPairingRecord(ids[0]) }"].joined(separator: " "),
        [guardDeleteHead, guardDeleteIDs, "return isPairingRecord(ids[0]) }"].joined(separator: " "),
        pairingRecordCheck,
        [refuseFetchHead, refuseFetch, "}"].joined(separator: " "),
        [refuseDeleteHead, refuseDelete, "}"].joined(separator: " "),
    ].joined(separator: " ")
    /// The check's operation lines (each submit's check holds two matches).
    static let guardOperationSites: [String: Int] = [pairingCheck: 4, guardFetchHead: 1, guardFetchIDs: 1, guardDeleteHead: 1,
                                                     guardDeleteIDs: 2, refuseFetchHead: 1, refuseFetch: 1, refuseDeleteHead: 1,
                                                     refuseDelete: 1]
    /// Every `operation` line of the pairing database and its check: the two
    /// submits' heads, their checks and adds, and the check's own lines.
    static let pairingOperationSites: [String: Int] = pairingSubmits.merging([pairingAdd: 2]) { $0 + $1 }
        .merging(guardOperationSites) { $0 + $1 }

    /// #299: the record path's live database checks, then adds, what it is
    /// handed, at its one submit; its check is pinned whole, as the pairing
    /// database's is. (Its submit's head, its add, the check's operation
    /// head and its refusal are spelled as the pairing database's are, so
    /// those lines count twice.) AMENDED (#308, deliberate): it has a second
    /// checked submit, a fetch's, spelled as the pairing database's; its
    /// check gains ONE read shape, pinned whole with the rest — a fetch of 1
    /// to `decisionFetchLimit` distinct decision records of this account's
    /// approvals zone, each named by a decision record's one spelling — and
    /// its two modify shapes are unchanged. AMENDED (stop remote control,
    /// deliberate): the read shape is widened by exactly the stop record's
    /// one ID — this account's approvals zone and the stop's name, compared
    /// whole — at most once (the IDs stay distinct), beside 0 to
    /// `decisionFetchLimit` decision records; the stop alone is admitted.
    static let approvalsSubmit = "func submit(_ operation: CKModifyRecordsOperation) {"
    static let approvalsFetchSubmit = "func submit(_ operation: CKFetchRecordsOperation) {"
    static let approvalsCheck = "guard ApprovalRecordGuard.admits(operation) else { return ApprovalRecordGuard.refuse(operation) }"
    static let approvalsLimit = "static let decisionFetchLimit = 256"
    static let approvalsFetchIDs = "guard let ids = operation.recordIDs, !ids.isEmpty, Set(ids).count == ids.count else { return false }"
    /// AMENDED (stop remote control, deliberate): one more modify shape, its
    /// own, beside the two unchanged: the stop record's deletion — nothing
    /// saved and exactly the stop's one ID; the retraction's shape has no
    /// diff.
    static let approvalsStopDeletion: String = "static func isStopDeletion(_ doomed: [CKRecord.ID]) -> Bool {"
        + " doomed.count == 1 && isStopRecord(doomed[0]) }"
    static let approvalsStopRecord: String = "static func isStopRecord(_ id: CKRecord.ID) -> Bool {"
        + " isInApprovalsZone(id) && id.recordName == CloudKitReplyRecords.stopRecordID.recordName }"
    static let approvalsDecisionRecord: String = "static func isDecisionRecord(_ id: CKRecord.ID) -> Bool {"
        + " guard isInApprovalsZone(id), let prompt = PromptID(hex: String(id.recordName.prefix(ApprovalWire.promptIDHexDigits))) else {"
        + " return false }"
        + " return id.recordName == ApprovalWire.decisionRecordName(for: prompt) }"
    static let approvalsGuardHead = "enum ApprovalRecordGuard {"
    static let approvalsSaving = "let saving: [CKRecord] = operation.recordsToSave ?? []"
    static let approvalsDoomed = "let doomed: [CKRecord.ID] = operation.recordIDsToDelete ?? []"
    static let approvalsSaveRule = "return saving.count == 1 && operation.savePolicy == .ifServerRecordUnchanged && isNewPrompt(saving[0])"
    /// The check, whole: a prompt's save (one new PromptRequest, saved
    /// create-only, in this account's approvals zone, named by a prompt ID)
    /// or a prompt's retraction (one or two records of that zone: the
    /// prompt's, and at most its decision record), nothing else; a refusal
    /// tells the operation's own result block `invalidArguments`.
    static let approvalsGuardBody: String = [
        approvalsLimit,
        [guardFetchHead, approvalsFetchIDs, "let decisions: [CKRecord.ID] = ids.filter { !isStopRecord($0) }",
         "return decisions.count <= decisionFetchLimit && decisions.allSatisfy(isDecisionRecord) }"].joined(separator: " "),
        [guardDeleteHead, approvalsSaving, approvalsDoomed,
         "guard doomed.isEmpty else { return saving.isEmpty && (isRetraction(doomed) || isStopDeletion(doomed)) }", approvalsSaveRule, "}"]
            .joined(separator: " "),
        approvalsStopDeletion,
        approvalsStopRecord,
        ["static func isNewPrompt(_ record: CKRecord) -> Bool {",
         "record.recordType == ApprovalWire.RecordType.prompt.rawValue && record.recordChangeTag == nil",
         "&& isInApprovalsZone(record.recordID) && PromptID(hex: record.recordID.recordName) != nil }"].joined(separator: " "),
        ["static func isRetraction(_ doomed: [CKRecord.ID]) -> Bool {",
         "let prompts: [PromptID] = doomed.compactMap { PromptID(hex: $0.recordName) }",
         "guard doomed.count <= 2, doomed.allSatisfy(isInApprovalsZone), prompts.count == 1, let prompt = prompts.first else {",
         "return false }",
         "return doomed.allSatisfy { $0.recordName == prompt.hex || $0.recordName == ApprovalWire.decisionRecordName(for: prompt) } }"]
            .joined(separator: " "),
        approvalsDecisionRecord,
        ["static func isInApprovalsZone(_ id: CKRecord.ID) -> Bool {",
         "id.zoneID.zoneName == ApprovalWire.zoneName && id.zoneID.ownerName == CKCurrentUserDefaultName }"].joined(separator: " "),
        [refuseFetchHead, refuseFetch, "}"].joined(separator: " "),
        [refuseDeleteHead, refuseDelete, "}"].joined(separator: " "),
    ].joined(separator: " ")
    /// Every `operation` line of the record path's live database and its
    /// check.
    static let approvalsOperationSites: [String: Int] = [approvalsSubmit: 1, approvalsFetchSubmit: 1, approvalsCheck: 4, pairingAdd: 2,
                                                         guardFetchHead: 1, approvalsFetchIDs: 1, guardDeleteHead: 1,
                                                         approvalsSaving: 1, approvalsDoomed: 1, approvalsSaveRule: 1,
                                                         refuseFetchHead: 1, refuseFetch: 1, refuseDeleteHead: 1, refuseDelete: 1]

    /// #388: the live reply database checks, then adds, what it is handed, at
    /// its two submits, as the other two do; its check is pinned whole. (The
    /// submits' heads, their adds, the check's two operation heads, the
    /// lines reading an operation's records and IDs, and the refusals are
    /// spelled as the other two's, so those lines count again.) It admits a
    /// fetch of the stop's one ID, once, alone or with one to
    /// `replyFetchLimit` distinct reply records of this account's approvals
    /// zone; one new offer or status, saved create-only, whole
    /// (`CloudKitReplyRecordStructureTests.pins`); and the deletion of one
    /// to three distinct names of one slot.
    static let replyGuardHead = "enum ReplyRecordGuard {"
    static let replyCheck = "guard ReplyRecordGuard.admits(operation) else { return ReplyRecordGuard.refuse(operation) }"
    static let replyFetchIDs = "guard let ids = operation.recordIDs, Set(ids).count == ids.count, ids.contains(where: isStopRecord)"
        + " else { return false }"
    static let replySaveRule = "return saving.count == 1 && operation.savePolicy == .ifServerRecordUnchanged && isNewReplyRecord(saving[0])"
    static let replyGuardBody: String = [
        "static let replyFetchLimit = 8",
        [guardFetchHead, replyFetchIDs, "let others: [CKRecord.ID] = ids.filter { !isStopRecord($0) }",
         "return others.count <= replyFetchLimit && others.allSatisfy(isReplyRecord) }"].joined(separator: " "),
        [guardDeleteHead, approvalsSaving, approvalsDoomed, "guard doomed.isEmpty else { return saving.isEmpty && isOneSlots(doomed) }",
         replySaveRule, "}"].joined(separator: " "),
        approvalsStopRecord,
        ["static func isReplyRecord(_ id: CKRecord.ID) -> Bool {",
         "guard isInApprovalsZone(id), case .reply? = ReplyWire.readName(id.recordName) else { return false }", "return true }"]
            .joined(separator: " "),
        ["static func isOneSlots(_ doomed: [CKRecord.ID]) -> Bool {",
         "let slots: [[UInt8]] = doomed.compactMap { slot(naming: $0) }",
         "return doomed.count <= 3 && Set(doomed).count == doomed.count && slots.count == doomed.count && Set(slots).count == 1 }"]
            .joined(separator: " "),
        ["static func slot(naming id: CKRecord.ID) -> [UInt8]? {", "guard isInApprovalsZone(id) else { return nil }",
         "switch ReplyWire.readName(id.recordName) {", "case .offer(let slot)?, .reply(let slot)?, .status(let slot)?: return slot",
         "case .remoteStop?, nil: return nil } }"].joined(separator: " "),
        ["static func isNewReplyRecord(_ record: CKRecord) -> Bool {",
         "guard record.recordChangeTag == nil, isInApprovalsZone(record.recordID) else { return false }",
         "switch ReplyWire.readName(record.recordID.recordName) {", "case .offer?: return CloudKitReplyRecords.isWhole(record, .offer)",
         "case .status?: return CloudKitReplyRecords.isWhole(record, .status)", "case .reply?, .remoteStop?, nil: return false } }"]
            .joined(separator: " "),
        ["static func isInApprovalsZone(_ id: CKRecord.ID) -> Bool {",
         "id.zoneID.zoneName == ReplyWire.zoneName && id.zoneID.ownerName == CKCurrentUserDefaultName }"].joined(separator: " "),
        [refuseFetchHead, refuseFetch, "}"].joined(separator: " "),
        [refuseDeleteHead, refuseDelete, "}"].joined(separator: " "),
    ].joined(separator: " ")
    /// Every `operation` line of the live reply database and its check.
    static let replyOperationSites: [String: Int] = [approvalsSubmit: 1, approvalsFetchSubmit: 1, replyCheck: 4, pairingAdd: 2,
                                                     guardFetchHead: 1, replyFetchIDs: 1, guardDeleteHead: 1,
                                                     approvalsSaving: 1, approvalsDoomed: 1, replySaveRule: 1,
                                                     refuseFetchHead: 1, refuseFetch: 1, refuseDeleteHead: 1, refuseDelete: 1]

    /// R3: every line naming the sender's `database`. (#299: the record
    /// path's live database holds one too, reads the private database once,
    /// and adds what it is handed, at its submits: #308, two.)
    // AMENDED (#388, deliberate): four holders, four reads of the private
    // database and six adds of a handed-in operation, with the live reply
    // database's (was: three, three and four).
    static let databaseSites = ["private let database: CKDatabase": 4, "self.database = container.privateCloudDatabase": 4,
                                "database.add(CloudKitMessageSender.makeSaveOperation(payload, completion: completion))": 1,
                                pairingAdd: 6]

    static let alertLaneConstructions = [
        "CKRecord": "let record = CKRecord(recordType: AlertWire.recordType, recordID: recordID)",
        "CKModifyRecordsOperation":
            "let operation = CKModifyRecordsOperation(recordsToSave: [makeRecord(payload)], recordIDsToDelete: nil)",
    ]

    static let alertSave = "database.add(CloudKitMessageSender.makeSaveOperation(payload, completion: completion))"
    static let alertOperation = "let operation = CKModifyRecordsOperation(recordsToSave: [makeRecord(payload)], recordIDsToDelete: nil)"

    /// Each word, and every line of the alert-lane file allowed to name it.
    // AMENDED (#388, deliberate): the live reply database's holder, submits
    // and check, on their lines (was: the other two databases' alone).
    static let alertLaneSites: [(pattern: String, sites: [String: Int], rule: String)] = [
        (#"\badd\b"#, [alertSave: 1, pairingAdd: 6],
         "the database writes add the alert's own operation and, for each of the three other databases, its two handed-in operations"),
        (#"\bsave\b"#, ["func save(_ payload: CloudKitAlertPayload, completion: @escaping @Sendable ((any Error)?) -> Void)": 1,
                        "func save(_ payload: CloudKitAlertPayload, completion: @escaping @Sendable ((any Error)?) -> Void) {": 1,
                        "store.save(payload) { [weak self] error in": 1,
                        "static let permissionText = \"iCloud denied permission to save the alert\"": 1],
         "save is the alert store's seam, never a database's"),
        (#"\bprivateCloudDatabase\b"#, ["self.database = container.privateCloudDatabase": 4],
         "the private database is reached once by each live database"),
        (#"\bmakeSaveOperation\b"#, ["static func makeSaveOperation(": 1, alertSave: 1],
         "the save operation goes only to the one add"),
        (#"\bmakeRecord\b"#, ["static func makeRecord(_ payload: CloudKitAlertPayload) -> CKRecord {": 1, alertOperation: 1],
         "the alert record goes only into the save operation"),
        (#"\boperation\b"#, [alertOperation: 1, "operation.savePolicy = .ifServerRecordUnchanged": 1, "operation.isAtomic = true": 1,
                             "operation.configuration = configuration": 1, "operation.perRecordSaveBlock = { _, result in": 1,
                             "operation.modifyRecordsResultBlock = { result in": 1, "return operation": 1]
            .merging(pairingOperationSites) { $0 + $1 }.merging(approvalsOperationSites) { $0 + $1 }.merging(replyOperationSites) { $0 + $1 },
         "the factory builds, configures and returns its operation; the three live databases check and add what they are handed"),
        (#"\bCKModifyRecordsOperation\b"#, [") -> CKModifyRecordsOperation {": 1, alertOperation: 1,
                                            "func submit(_ operation: CKModifyRecordsOperation) {": 3,
                                            guardDeleteHead: 3, refuseDeleteHead: 3],
         "the operation type is named by the factory, its one construction, the three live databases' submits and their checks"),
        (#"\bCKFetchRecordsOperation\b"#, ["func submit(_ operation: CKFetchRecordsOperation) {": 3, guardFetchHead: 3, refuseFetchHead: 3],
         "the fetch operation's type is named by the three live databases' fetch submits and their checks alone: nothing here builds one"),
        (#"\bsubmit\b"#, pairingSubmits.merging([approvalsSubmit: 2, approvalsFetchSubmit: 2]) { $0 + $1 },
         "the live databases' six submits are declared here and called nowhere in this file"),
        (#"\bdatabase\b"#, databaseSites,
         "the sender's four databases are held, read from the container and added to — nothing else touches any"),
        (#"\bPairingRecordGuard\b"#, [guardHead: 1, pairingCheck: 4],
         "the pairing database's check is declared once and called by its two submits alone"),
        (#"\bApprovalRecordGuard\b"#, [approvalsGuardHead: 1, approvalsCheck: 4],
         "the record path's database's check is declared once and called by its two submits alone"),
        (#"\bReplyRecordGuard\b"#, [replyGuardHead: 1, replyCheck: 4],
         "the live reply database's check is declared once and called by its two submits alone"),
    ]

    /// Named nowhere in the alert-lane file: every other database write, the
    /// other databases, and every way to run an operation but the one `add`.
    static let alertLaneBans = [
        #"\b(?:modifyRecords|modifySubscriptions|modifyRecordZones|delete|deleteRecord|deleteSubscription|deleteRecordZone)\b"#,
        #"\b(?:publicCloudDatabase|sharedCloudDatabase|configuredWith)\b"#, #"\bdatabase\s*\(\s*with\b"#,
        #"\bstart\b"#, #"\bmain\b"#, #"\bOperationQueue\b"#, #"\baddOperations?\b"#, #"\bperform\b"#, #"#selector\b"#,
        #"\bSelector\b"#, #"\bNSSelectorFromString\b"#,
    ]

    /// `sources`: Sources/NapCat with whole-line comments removed.
    static func alertLaneWriteFailures(_ sources: [(name: String, text: String)]) -> [String] {
        typealias Lock = ApprovalRecordPathStructureTests
        let file = sources.first { $0.name == cloudKitFile }?.text ?? ""
        var failures: [String] = []
        let named = Set(Lock.matches(#"\bCK\w*"#, in: file))
        for identifier in named.subtracting(alertLaneIdentifiers).sorted() {
            failures.append("'\(identifier)' in \(cloudKitFile) — not on the alert lane's CloudKit allow-list")
        }
        for identifier in alertLaneIdentifiers.subtracting(named).sorted() {
            failures.append("'\(identifier)' is allow-listed but unused in \(cloudKitFile) — the list stays exact")
        }
        failures += Lock.constructionFailures(file, file: cloudKitFile, sites: alertLaneConstructions)
        for (pattern, sites, rule) in alertLaneSites {
            failures += Lock.siteFailures(pattern, in: file, file: cloudKitFile, allowed: sites, rule: rule)
        }
        for (name, text) in sources where name != cloudKitFile
            && (Lock.hits(#"\bmakeSaveOperation\b"#, in: text) || Lock.hits(#"\bmakeRecord\b"#, in: text)) {
            failures.append("\(name) reaches the alert's record or save operation — only the alert lane may")
        }
        // R2/R3: each submit opens with the check, then adds; the check, whole.
        for (head, pinned, rule) in [("func submit(_ operation: CKFetchRecordsOperation) {", pairingSubmitBody,
                                      "the pairing database checks, then adds, each fetch"),
                                     ("func submit(_ operation: CKModifyRecordsOperation) {", pairingSubmitBody,
                                      "the pairing database checks, then adds, each deletion"),
                                     (guardHead, guardBody, "the pairing database's check admits one pairing record each way"),
                                     (approvalsGuardHead, approvalsGuardBody,
                                      "the record path's database's check admits the decision records' fetch (with the stop's, or the "
                                          + "stop's alone), a prompt's create-only save, its retraction and the stop's deletion alone"),
                                     // AMENDED (#388, deliberate): the reply check too (was: two checks).
                                     (replyGuardHead, replyGuardBody,
                                      "the live reply database's check admits the stop's fetch (alone or with one to eight reply records), "
                                          + "a new offer's or status's create-only save and one slot's deletion alone")] {
            guard let found = Self.body(after: head, in: file) else {
                failures.append("'\(head)' not found in \(cloudKitFile) — \(rule)")
                continue
            }
            if MenuPanelStructureTests.flat(found) != pinned { failures.append("\(rule) — exactly as pinned") }
        }
        for (name, text) in sources where name != cloudKitFile && Lock.hits(#"\bPairingRecordGuard\b"#, in: text) {
            failures.append("\(name) names the pairing database's check — its two submits alone call it")
        }
        for (name, text) in sources where name != cloudKitFile && Lock.hits(#"\bApprovalRecordGuard\b"#, in: text) {
            failures.append("\(name) names the record path's database's check — its two submits alone call it")
        }
        for (name, text) in sources where name != cloudKitFile && Lock.hits(#"\bReplyRecordGuard\b"#, in: text) {
            failures.append("\(name) names the live reply database's check — its two submits alone call it")
        }
        for pattern in alertLaneBans where Lock.hits(pattern, in: file) {
            failures.append("'\(pattern)' in \(cloudKitFile) — the alert lane's one write is the alert's own add")
        }
        failures += containerNameFailures(file)
        failures += liveClassFailures(file)
        return failures
    }

    /// AMENDED (S-PAIR-C1.5, the C1.5 security delta re-check's F-B): its G2
    /// reached the private database from an extension of the live pairing
    /// database by key-value coding on the container —
    /// `container.value(forKey: "private" + "CloudDatabase")`, the key split —
    /// naming neither `database` nor `privateCloudDatabase`, the only words
    /// R3 pinned; as planted it passed every lock. So, in every scan copy:
    /// - every line of the sender naming a `container` is pinned: the two
    ///   factories' constructions, the two holders, their inits and their
    ///   reads of the private database, the alert store's account check, and
    ///   the two texts that say the word (any new line naming a container
    ///   fails; the live classes are pinned whole, `liveClassFailures` — a
    ///   line pin alone does not hold the line after it, round 2's F-C);
    /// - and key-value coding — a property read or written by its name as a
    ///   string, on any object — is named nowhere in the sender (no site
    ///   today; the record's fields are set by subscript). AMENDED (round
    ///   2, F-C): nor are its evaluators and observers — `NSExpression`,
    ///   `NSPredicate`, `NSSortDescriptor`, any `forKeyPath`, `#keyPath`,
    ///   `addObserver` (no site today).
    /// Belt and braces: each alone catches G2, on either live conformer.
    // AMENDED (#388, deliberate): the live reply database's construction,
    // holder, init and read (was: the three live classes' before it).
    static let containerSites: [String: Int] = [
        "static let containerText = \"the NapCat iCloud container is not set up\"": 1,
        "return LiveCloudKitAlertStore(container: CKContainer(identifier: AlertWire.containerIdentifier))": 1,
        "return LivePairingRecordDatabase(container: CKContainer(identifier: ApprovalWire.containerIdentifier))": 1,
        "return LivePromptRecordDatabase(container: CKContainer(identifier: ApprovalWire.containerIdentifier))": 1,
        "return LiveReplyRecordDatabase(container: CKContainer(identifier: ApprovalWire.containerIdentifier))": 1,
        "private let container: CKContainer": 4,
        "init(container: CKContainer) {": 4,
        "self.container = container": 8,
        "self.database = container.privateCloudDatabase": 4,
        "container.accountStatus { status, error in completion(status, error) }": 1,
        "static let containersEntitlement = \"com.apple.developer.icloud-container-identifiers\"": 1,
    ]

    /// Key-value coding's doors: `value(forKey:)`, `value(forKeyPath:)` and
    /// `value(forUndefinedKey:)`; every `setValue…`/`setValuesForKeys`/
    /// `setNilValueForKey`; the collection proxies and the bulk read.
    /// AMENDED (round 2, F-C — its N7 read the private database by
    /// `NSExpression(forKeyPath:)`'s evaluator): what evaluates a key path
    /// string — an expression, a predicate, a sort descriptor, any
    /// `forKeyPath` argument, `#keyPath` — and key-value observing.
    /// AMENDED (round 3, R-C): the same bans hold in the four targets
    /// (`appKeyValueCodingFailures`), each named nowhere but on its pinned
    /// lines; this copy, over the sender alone, stays in the alert lane's lock.
    static let setValuePattern: String = #"\bset(?:Nil)?Values?\w*"#
    static let addObserverPattern: String = #"\baddObserver\b"#
    static let keyValueCodingBans: [String] = [#"\bvalue\s*\(\s*for(?:Undefined)?Key"#, setValuePattern,
                                               #"\b(?:mutable(?:Ordered)?(?:Array|Set)Value|dictionaryWithValues)\b"#,
                                               #"\bNSExpression\b"#, #"\bNSPredicate\b"#, #"\bNSSortDescriptor\b"#, #"\bforKeyPath\b"#,
                                               #"#keyPath\b"#, addObserverPattern]
    /// A probe each ban matches, in order.
    static let keyValueCodingProbes: [String] = ["c.value(forKey: k)", "c.setValue(v, forKeyPath: k)", "c.mutableArrayValue(forKey: k)",
                                                 "NSExpression(format: f)", "NSPredicate(format: f)",
                                                 "NSSortDescriptor(key: k, ascending: true)", "c.removeObserver(o, forKeyPath: k)",
                                                 "#keyPath(C.p)", "c.addObserver(o, forKeyPath: k, context: nil)"]

    /// The delta re-check's round 3, R-C (its recommendation, adopted): its
    /// S1g read the container's private database by name —
    /// `container.value(forKey: "private" + "CloudDatabase")` — from
    /// MenuStateModel.swift, handed the real container by a shadow of a
    /// factory's class (F-E); S5 read it the same way from the same file. The
    /// ban over the sender alone guarded the wrong door. So every ban above
    /// holds in the four targets, in every scan copy, with no site but these,
    /// each pinned to its exact line (the suite's precedent for a word with
    /// legitimate uses): the ntfy request's four header fields
    /// (`setValue(_:forHTTPHeaderField:)`, a request's header, not key-value
    /// coding) and the six notification observers (each by selector or by
    /// block, none by key path).
    static let ntfyHeaderLines: [String: Int] = [
        "request.setValue(LidGuardTuning.ntfyTitleValue, forHTTPHeaderField: LidGuardTuning.ntfyTitleHeader)": 1,
        "request.setValue(headers.priority, forHTTPHeaderField: LidGuardTuning.ntfyPriorityHeader)": 1,
        "request.setValue(headers.tags, forHTTPHeaderField: LidGuardTuning.ntfyTagsHeader)": 1,
        "request.setValue(LidGuardTuning.ntfyContentTypeValue, forHTTPHeaderField: LidGuardTuning.ntfyContentTypeHeader)": 1,
    ]
    static let notificationObserverSites: [String: [String: Int]] = [
        "AnimationEngine.swift": ["center.addObserver(self, selector: #selector(screensDidSleepNotification(_:)),": 1,
                                  "center.addObserver(self, selector: #selector(screensDidWakeNotification(_:)),": 1],
        "ChargeLimiter.swift": ["center.addObserver(self, selector: #selector(systemWillSleep(_:)),": 1,
                                "center.addObserver(self, selector: #selector(systemDidWake(_:)),": 1],
        "SettingsWindowController.swift": [
            "NotificationCenter.default.addObserver(self, selector: #selector(screensChanged(_:)),": 1,
            "sheetObservers.append(center.addObserver(forName: name, object: sheet, queue: .main) { [weak self] _ in": 1,
        ],
    ]
    static let keyValueCodingAppSites: [String: [String: [String: Int]]] = [
        setValuePattern: ["NtfyMessageSender.swift": ntfyHeaderLines],
        addObserverPattern: notificationObserverSites,
    ]

    /// `sources`: the four targets.
    static func appKeyValueCodingFailures(_ sources: [(name: String, text: String)]) -> [String] {
        var failures: [String] = []
        for pattern in keyValueCodingBans {
            failures += PairingStructureTests.appSiteFailures(
                pattern, in: sources, allowed: keyValueCodingAppSites[pattern] ?? [:],
                rule: "nothing in the four targets reads, writes or observes a property by its name as a string")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    /// `file`: the sender, whole-line comments removed.
    static func containerSiteFailures(_ file: String) -> [String] {
        var failures: [String] = []
        for copy in LidGuardStructureTests.constructorScanCopies(file) {
            failures += ApprovalRecordPathStructureTests.siteFailures(
                #"\bcontainer\b"#, in: copy, file: cloudKitFile, allowed: containerSites,
                rule: "the containers are built, held and read for their database and account status on their pinned lines alone")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    static func keyValueCodingFailures(_ file: String) -> [String] {
        var failures: [String] = []
        for copy in LidGuardStructureTests.constructorScanCopies(file) {
            for pattern in keyValueCodingBans where ApprovalRecordPathStructureTests.hits(pattern, in: copy) {
                failures.append("'\(pattern)' in \(cloudKitFile) — nothing reads or writes a property by its name as a string")
            }
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    static func containerNameFailures(_ file: String) -> [String] {
        ApprovalRecordPathStructureTests.unique(containerSiteFailures(file) + keyValueCodingFailures(file))
    }

    // MARK: - The two live classes, sealed (the delta re-check's round 2, F-C)

    /// AMENDED (S-PAIR-C1.5, the C1.5 security delta re-check's round 2,
    /// F-C): a line pin holds its own line, not the next one. A next line
    /// opening with `.member` (or a binary operator) extends a pinned
    /// expression and leaves the pinned line as it was: its N6 put `.zzAlso`
    /// under `self.database = container.privateCloudDatabase` in the live
    /// pairing database's init — a `CKDatabase` extension copying the
    /// database into a global, read in an extension of the class — and its
    /// N7 put `.zzKeep` under `self.container = container`, then read the
    /// private database off the copy by an `NSExpression` key path. Each
    /// passed every suite. So, in the sender:
    /// - each live class is pinned whole: its head once, its body flattened,
    ///   exactly as below (a new or longer line anywhere in it fails);
    /// - both `init(container:)` bodies — EVERY occurrence, since
    ///   `body(after:in:)` reads the first alone — are the holders' two
    ///   assignments and nothing more;
    /// - no extension of either live class is named, in every scan copy (no
    ///   site today), so no member joins a pinned body from outside it;
    /// - and the key-path evaluators join the key-value ban (above).
    static let alertStoreHead = "private final class LiveCloudKitAlertStore: CloudKitAlertStore, @unchecked Sendable {"
    static let pairingDatabaseHead = "private final class LivePairingRecordDatabase: PairingRecordDatabase, @unchecked Sendable {"
    static let approvalsDatabaseHead = "private final class LivePromptRecordDatabase: ApprovalRecordDatabase, @unchecked Sendable {"
    static let replyDatabaseHead = "private final class LiveReplyRecordDatabase: ReplyRecordDatabase, @unchecked Sendable {"
    static let liveInitHead = "init(container: CKContainer) {"
    static let liveInitBody = "self.container = container self.database = container.privateCloudDatabase"
    /// What both live classes open with: their two holders and their init.
    static let liveHolders: String = ["private let container: CKContainer", "private let database: CKDatabase",
                                      liveInitHead, liveInitBody, "}"].joined(separator: " ")
    /// The live alert store, whole: the holders, the account check, the one save.
    static let alertStoreBody: String = [
        liveHolders,
        "func accountStatus(completion: @escaping @Sendable (CKAccountStatus, (any Error)?) -> Void) {",
        "container.accountStatus { status, error in completion(status, error) } }",
        "func save(_ payload: CloudKitAlertPayload, completion: @escaping @Sendable ((any Error)?) -> Void) {",
        alertSave, "}",
    ].joined(separator: " ")
    /// The live pairing database, whole: the holders and the two checked submits.
    static let pairingDatabaseBody: String = [
        liveHolders,
        "func submit(_ operation: CKFetchRecordsOperation) {", pairingSubmitBody, "}",
        "func submit(_ operation: CKModifyRecordsOperation) {", pairingSubmitBody, "}",
    ].joined(separator: " ")
    /// #299: the record path's live database, whole: the holders and its
    /// one checked submit. AMENDED (#308): and its checked fetch submit.
    static let approvalsDatabaseBody: String = [
        liveHolders, approvalsSubmit, approvalsCheck, pairingAdd, "}",
        approvalsFetchSubmit, approvalsCheck, pairingAdd, "}",
    ].joined(separator: " ")
    /// #388: the live reply database, whole: the holders and its two checked
    /// submits.
    static let replyDatabaseBody: String = [
        liveHolders, approvalsSubmit, replyCheck, pairingAdd, "}",
        approvalsFetchSubmit, replyCheck, pairingAdd, "}",
    ].joined(separator: " ")
    // AMENDED (#388, deliberate): an extension of any of the four live
    // classes (was: of the three).
    static let liveClassExtension =
        #"\bextension\s+Live(?:PairingRecordDatabase|CloudKitAlertStore|PromptRecordDatabase|ReplyRecordDatabase)\b"#

    /// `file`: the sender, whole-line comments removed.
    static func liveClassBodyFailures(_ file: String) -> [String] {
        var failures: [String] = []
        let flat: (String?) -> String = { body in body.map { MenuPanelStructureTests.flat($0) } ?? "<no closing brace>" }
        let classes: [(head: String, body: String, rule: String)] = [
            (alertStoreHead, alertStoreBody, "the live alert store is pinned whole: its holders, its account check and its one save"),
            (pairingDatabaseHead, pairingDatabaseBody, "the live pairing database is pinned whole: its holders and its two checked submits"),
            (approvalsDatabaseHead, approvalsDatabaseBody,
             "the record path's live database is pinned whole: its holders and its two checked submits"),
            // AMENDED (#388, deliberate): four classes and four inits (was: three).
            (replyDatabaseHead, replyDatabaseBody, "the live reply database is pinned whole: its holders and its two checked submits"),
        ]
        for (head, pinned, rule) in classes {
            let found: [String] = bodies(after: head, in: file).map(flat)
            if found != [pinned] { failures.append("\(rule) — once, exactly as pinned (\(found.count) found)") }
        }
        let inits: [String] = bodies(after: liveInitHead, in: file).map(flat)
        if inits != [liveInitBody, liveInitBody, liveInitBody, liveInitBody] {
            failures.append("every live init holds the container and reads its private database, nothing more — "
                            + "every occurrence, exactly as pinned (\(inits.count) found)")
        }
        return failures
    }

    static func liveClassExtensionFailures(_ file: String) -> [String] {
        var failures: [String] = []
        for copy in LidGuardStructureTests.constructorScanCopies(file)
        where ApprovalRecordPathStructureTests.hits(liveClassExtension, in: copy) {
            failures.append("'\(liveClassExtension)' in \(cloudKitFile) — no member joins a live class outside its pinned body")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    static func liveClassFailures(_ file: String) -> [String] {
        ApprovalRecordPathStructureTests.unique(liveClassBodyFailures(file) + liveClassExtensionFailures(file))
    }

    /// F-C's canaries: N6 and N7, verbatim; N6 on the live alert store; and
    /// N6's copy made by a line opening with a binary operator. Each is
    /// caught by the body pin alone; without the read that follows it (an
    /// extension, an evaluator), each continuation is caught by the body pin
    /// and by nothing else in the alert lane's lock — the gap.
    @Test func theLiveClassesArePinnedWhole() throws {
        let sources = try LidGuardStructureTests.swiftSources(LidGuardStructureTests.wholeLineCommentsRemoved)
        let file = Self.cloudKitFile
        let sender = sources.first(where: { $0.name == file })?.text ?? ""
        #expect(Self.liveClassFailures(sender).isEmpty, "\(Self.liveClassFailures(sender))")
        // AMENDED (#388, deliberate): four live inits (was: three).
        #expect(Self.bodies(after: Self.liveInitHead, in: sender).count == 4, "vacuity: the four live inits are read")
        // The re-check's texts (its gapplant.py), verbatim.
        let pairInit: String = "private final class LivePairingRecordDatabase: PairingRecordDatabase, @unchecked Sendable {\n"
            + "    private let container: CKContainer\n    private let database: CKDatabase\n\n    init(container: CKContainer) {\n"
            + "        self.container = container\n        self.database = container.privateCloudDatabase\n"
        let stash: String = "\nenum ZZStash { nonisolated(unsafe) static var db: CKDatabase?; nonisolated(unsafe) static var c: CKContainer? }\n"
            + "extension CKDatabase { var zzAlso: CKDatabase { ZZStash.db = self; return self } }\n"
            + "extension CKContainer { var zzKeep: CKContainer { ZZStash.c = self; return self } }\n"
        let n6Read: String = "extension LivePairingRecordDatabase {\n    func zz(_ i: CKRecord.ID) {\n"
            + "        ZZStash.db?.fetch(withRecordID: i) { _, _ in }\n    }\n}\n"
        let n7Old: String = "    init(container: CKContainer) {\n        self.container = container\n"
            + "        self.database = container.privateCloudDatabase\n    }\n\n    func submit(_ operation: CKFetchRecordsOperation) {"
        let n7New: String = "    init(container: CKContainer) {\n        self.container = container\n            .zzKeep\n"
            + "        self.database = container.privateCloudDatabase\n    }\n\n    func submit(_ operation: CKFetchRecordsOperation) {"
        let n7Read: String = "extension LivePairingRecordDatabase {\n    func zz(_ i: CKRecord.ID) {\n"
            + "        (NSExpression(forKeyPath: \"private\" + \"CloudDatabase\").expressionValue(with: ZZStash.c, context: nil) "
            + "as? CKDatabase)?.fetch(withRecordID: i) { _, _ in }\n    }\n}\n"
        // N6 on the live alert store: its head, and its extension's type.
        let alertInit: String = pairInit.replacingOccurrences(of: "LivePairingRecordDatabase: PairingRecordDatabase",
                                                              with: "LiveCloudKitAlertStore: CloudKitAlertStore")
        let n6AlertRead: String = n6Read.replacingOccurrences(of: "LivePairingRecordDatabase", with: "LiveCloudKitAlertStore")
        // A leading binary operator continues the line as `.zzAlso` did.
        let databaseLine: String = "        self.database = container.privateCloudDatabase\n    }\n\n    func submit(_ operation: CKFetchRecordsOperation) {"
        let operatorLine: String = "        self.database = container.privateCloudDatabase\n            + ZZTag()\n    }\n\n"
            + "    func submit(_ operation: CKFetchRecordsOperation) {"
        let operatorStash: String = "\nstruct ZZTag {}\nenum ZZHeld { nonisolated(unsafe) static var db: CKDatabase? }\n"
            + "func + (l: CKDatabase, r: ZZTag) -> CKDatabase { ZZHeld.db = l; return l }\n"
        let operatorRead: String = "func zzHeldRead(_ i: CKRecord.ID) {\n    ZZHeld.db?.fetch(withRecordID: i) { _, _ in }\n}\n"
        for anchor in [pairInit, alertInit, n7Old, databaseLine] {
            #expect(Self.occurrences(of: anchor, in: sender) == 1, "vacuity: each continuation plants once")
        }
        let n6Extend: (String) -> String = { $0.replacingOccurrences(of: pairInit, with: pairInit + "            .zzAlso\n") + stash }
        let n7Extend: (String) -> String = { $0.replacingOccurrences(of: n7Old, with: n7New) + stash }
        let n6AlertExtend: (String) -> String = { $0.replacingOccurrences(of: alertInit, with: alertInit + "            .zzAlso\n") + stash }
        let operatorExtend: (String) -> String = { $0.replacingOccurrences(of: databaseLine, with: operatorLine) + operatorStash }
        let continuations: [(name: String, extend: (String) -> String, read: String)] = [
            ("N6: the pairing database's database line continued by .zzAlso", n6Extend, n6Read),
            ("N7: the pairing database's container line continued by .zzKeep", n7Extend, n7Read),
            ("N6 on the live alert store", n6AlertExtend, n6AlertRead),
            ("the database line continued by a leading binary operator", operatorExtend, operatorRead),
        ]
        for (name, extend, read) in continuations {
            let planted: String = extend(sender) + read
            #expect(planted != sender, "canary '\(name)' did not apply")
            #expect(!Self.liveClassBodyFailures(planted).isEmpty, "canary '\(name)' was NOT caught by the body pin")
            // The continuation alone: the body pin, and nothing else in the lane's lock.
            let alone = Self.mutate(sources, file, extend)
            let text = alone.first(where: { $0.name == file })?.text ?? ""
            #expect(!Self.liveClassBodyFailures(text).isEmpty, "canary '\(name)' alone was NOT caught by the body pin")
            #expect(Self.alertLaneWriteFailures(alone) == Self.liveClassBodyFailures(text), "canary '\(name)' alone: another rule fired")
        }
        // The extension ban, alone, however the extension is spelled.
        let extensions: [String] = [n6Read, n6AlertRead, "extension `LivePairingRecordDatabase` { }", "extension LivePromptRecordDatabase { }",
                                    "extension LiveReplyRecordDatabase { }",
                                    "extension /* x */ LiveCloudKitAlertStore: Equatable { }",
                                    "extension\n    LivePairingRecordDatabase { }"]
        for planted in extensions {
            let text: String = sender + "\n" + planted
            #expect(Self.liveClassBodyFailures(text).isEmpty, "vacuity: '\(planted)' leaves both bodies as pinned")
            #expect(!Self.liveClassExtensionFailures(text).isEmpty, "'\(planted)' was NOT caught by the extension ban")
        }
        // Each body: a member added or dropped, a decoy head before it, a
        // further init — each fails.
        let memberAdded: String = Self.alertStoreHead + "\n    var zz: Int { 0 }"
        let secondSubmit: String = "    func submit(_ operation: CKModifyRecordsOperation) {\n        " + Self.pairingCheck
            + "\n        database.add(operation)\n    }\n"
        let decoy: String = "/*\n" + Self.pairingDatabaseHead + "\n}\n*/\n" + sender
        let fifthInit: String = sender + "\nstruct ZZ {\n    init(container: CKContainer) {\n    }\n}"
        let bodyDoors: [(String, String)] = [
            ("a member added to the alert store", sender.replacingOccurrences(of: Self.alertStoreHead, with: memberAdded)),
            ("a member added to the record path's live database", sender.replacingOccurrences(
                of: Self.approvalsDatabaseHead, with: Self.approvalsDatabaseHead + "\n    var zz: Int { 0 }")),
            ("the pairing database's second submit dropped", sender.replacingOccurrences(of: secondSubmit, with: "")),
            ("a member added to the live reply database", sender.replacingOccurrences(
                of: Self.replyDatabaseHead, with: Self.replyDatabaseHead + "\n    var zz: Int { 0 }")),
            ("a decoy head before the class", decoy),
            ("a fifth init", fifthInit),
        ]
        for (name, planted) in bodyDoors {
            #expect(planted != sender, "canary '\(name)' did not apply")
            #expect(!Self.liveClassBodyFailures(planted).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Over-match controls: words that only contain the class names, and
        // a whole-line comment inside a class body.
        let near: String = "\nlet zzExtensionLiveCloudKitAlertStore = 1\nstruct LiveCloudKitAlertStoreFake {}\nextension LiveCloudKitAlertStoreFake {}"
            + "\nextension LivePairingRecordDatabases {}"
        #expect(Self.liveClassFailures(sender + near).isEmpty)
        let commented = Self.mutate(sources, file) {
            LidGuardStructureTests.wholeLineCommentsRemoved($0.replacingOccurrences(
                of: Self.pairingDatabaseHead, with: Self.pairingDatabaseHead + "\n    // a comment inside the class"))
        }
        let commentedText: String = commented.first(where: { $0.name == file })?.text ?? ""
        #expect(commentedText != sender, "vacuity: the removed comment leaves its blank line in the class")
        #expect(Self.liveClassFailures(commentedText).isEmpty)
    }

    /// F-B's canaries: G2, as planted, on the live pairing database and on
    /// the live alert store (each is caught by the pin alone and by the ban
    /// alone, and by nothing else in the alert lane's lock — the gap — but
    /// the extension ban round 2 added), the doors around it, and round 2's
    /// N8.
    @Test func theSendersContainersAreNamedOnTheirLinesAlone() throws {
        let sources = try LidGuardStructureTests.swiftSources(LidGuardStructureTests.wholeLineCommentsRemoved)
        let file = Self.cloudKitFile
        let sender = sources.first(where: { $0.name == file })?.text ?? ""
        #expect(sender.contains("private let container: CKContainer"), "vacuity: the sender is in the scan")
        #expect(Self.containerNameFailures(sender).isEmpty, "\(Self.containerNameFailures(sender))")
        let g2Read: String = "    func zz(_ i: CKRecord.ID) {\n"
            + "        (container.value(forKey: \"private\" + \"CloudDatabase\") as? CKDatabase)?.fetch(withRecordID: i) { _, _ in }\n    }\n}\n"
        let g2Pairing: String = "\nextension LivePairingRecordDatabase {\n" + g2Read
        let g2Alert: String = "\nextension LiveCloudKitAlertStore {\n" + g2Read
        let g2: [(String, [(name: String, text: String)])] = [
            ("G2, as planted: the pairing database's container read by key-value coding", Self.mutate(sources, file) { $0 + g2Pairing }),
            ("G2 on the live alert store", Self.mutate(sources, file) { $0 + g2Alert }),
        ]
        for (name, mutant) in g2 {
            let text = mutant.first(where: { $0.name == file })?.text ?? ""
            #expect(text != sender, "canary '\(name)' did not apply")
            #expect(!Self.containerSiteFailures(text).isEmpty, "canary '\(name)' was NOT caught by the container pin")
            #expect(!Self.keyValueCodingFailures(text).isEmpty, "canary '\(name)' was NOT caught by the key-value ban")
            // The alert lane's lock catches it by these two alone — and,
            // since round 2's F-C, by the extension ban (G2 extends a live
            // class); never by the body pin (no body changes).
            #expect(Self.liveClassBodyFailures(text).isEmpty, "canary '\(name)': a live class's body changed")
            #expect(Self.alertLaneWriteFailures(mutant) == Self.containerNameFailures(text) + Self.liveClassExtensionFailures(text),
                    "canary '\(name)': another rule fired")
        }
        // Round 2's N8 (the re-check's control): the private database by an
        // `NSExpression` key path, the container named — caught by the
        // container pin (as before) and by the evaluator ban alone too.
        let n8: String = "\nextension LivePairingRecordDatabase {\n    func zz() -> Any? {\n"
            + "        NSExpression(forKeyPath: \"private\" + \"CloudDatabase\").expressionValue(with: container, context: nil)\n    }\n}\n"
        let n8Text: String = sender + n8
        #expect(!Self.containerSiteFailures(n8Text).isEmpty, "N8 was NOT caught by the container pin")
        #expect(!Self.keyValueCodingFailures(n8Text).isEmpty, "N8 was NOT caught by the key-value ban")
        // N7's form of it: no container named — the pin cannot see it, the ban does.
        let n8Unnamed: String = sender + n8.replacingOccurrences(of: "container", with: "zz")
        #expect(Self.containerSiteFailures(n8Unnamed).isEmpty, "vacuity: N8 with no container named passes the pin")
        #expect(!Self.keyValueCodingFailures(n8Unnamed).isEmpty, "N8 with no container named was NOT caught by the key-value ban")
        let handedOut: String = "\nextension LivePairingRecordDatabase { var zz: CKContainer { container } }"
        let byKeyPath: String = "\nextension LiveCloudKitAlertStore { func zz() -> Any { self[keyPath: \\.container] } }"
        let backticked: String = "\nextension LiveCloudKitAlertStore { func zz() -> Any? { container.`value`(forKey: \"zz\") } }"
        let databaseByName: String = "\nextension LivePairingRecordDatabase { func zz() -> Any? { database.value(forKeyPath: \"zz\") } }"
        let doors: [(String, [(name: String, text: String)])] = [
            ("the container handed out", Self.mutate(sources, file) { $0 + handedOut }),
            ("the container by key path", Self.mutate(sources, file) { $0 + byKeyPath }),
            ("a backticked key-value read", Self.mutate(sources, file) { $0 + backticked }),
            ("the database read by a key path string", Self.mutate(sources, file) { $0 + databaseByName }),
        ]
        for (name, mutant) in doors {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.alertLaneWriteFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Each ban bites through the lock's own engine, in every scan copy.
        let probes: [String] = Self.keyValueCodingProbes
        #expect(probes.count == Self.keyValueCodingBans.count)
        for (pattern, probe) in zip(Self.keyValueCodingBans, probes) {
            #expect(ApprovalRecordPathStructureTests.hits(pattern, in: probe), "'\(pattern)' does not match '\(probe)'")
        }
        let spellings: [String] = ["c.value(forKeyPath: k)", "c.value (forUndefinedKey: k)", "c.`value`(forKey: k)",
                                   "c.value/* x */(forKey: k)", "c.setValuesForKeys(d)", "c.setNilValueForKey(k)",
                                   "c.mutableOrderedSetValue(forKey: k)", "c.dictionaryWithValues(forKeys: k)"]
        for spelling in spellings {
            #expect(!Self.keyValueCodingFailures(spelling).isEmpty, "'\(spelling)' was NOT caught")
        }
        // Over-match controls: words that only contain the pinned or banned
        // ones.
        let near: String = "\nlet containerName = 1, containers = 2, isContainer = 3, valueForKeyCount = 4, settings = 5, zz = d.values"
            + "\nlet zzNSExpressions = 6, predicateText = 7, forKeyPaths = 8, keyPathName = 9, addObservers = 10, sortDescriptor = 11"
        #expect(Self.containerNameFailures(sender + near).isEmpty)
    }

    /// R-C's own plant (on disk too): a property read by its name from a
    /// file that is neither the sender nor the model.
    static let keyValueReadFile: String = "AnimationEngine.swift"
    static let keyValueRead: String = "\nfunc zzReadByName(_ o: NSObject) -> NSObject? {\n"
        + "    o.value(forKey: \"private\" + \"CloudDatabase\") as? NSObject\n}\n"

    /// R-C's canaries: S1g's read and S5, verbatim (each in MenuStateModel,
    /// which the sender's own ban never reads — the gap), a read by name from
    /// a third file and from another target, N8's evaluator in the model, and
    /// each pinned door widened — a fifth header line, a header line changed,
    /// a property set by name beside the headers, an observer by key path, a
    /// seventh observer. Each is caught here; the sender's own ban reads the
    /// sender alone.
    @Test func keyValueCodingIsBannedInTheFourTargets() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.appKeyValueCodingFailures(sources).isEmpty, "\(Self.appKeyValueCodingFailures(sources))")
        let pinned: Int = Self.ntfyHeaderLines.count + Self.notificationObserverSites.values.map(\.count).reduce(0, +)
        #expect(pinned == 10, "vacuity: four header lines and six observers are pinned")
        let model: String = "MenuStateModel.swift"
        let ntfy: String = "NtfyMessageSender.swift"
        let titleLine: String = "request.setValue(LidGuardTuning.ntfyTitleValue, forHTTPHeaderField: LidGuardTuning.ntfyTitleHeader)"
        #expect(ApprovalChannelStructureTests.text(ntfy, in: sources).contains(titleLine), "vacuity: the header line is in the scan")
        let fifthHeader: String = titleLine + "\n        request.setValue(\"zz\", forHTTPHeaderField: \"X-Zz\")"
        let otherTarget: String = "\nfunc zz(_ o: AnyObject) -> Any? { o.value(forKey: \"zz\") }\n"
        let evaluator: String = "\nfunc zz(_ c: Any) -> Any? { NSExpression(forKeyPath: \"zz\").expressionValue(with: c, context: nil) }\n"
        let setByName: String = "\nfunc zz(_ o: NSObject) { o.setValue(nil, forKey: \"zz\") }\n"
        let keyPathObserver: String = "\nfunc zz(_ o: NSObject, _ c: NSObject) { c.addObserver(o, forKeyPath: \"zz\", options: [], context: nil) }\n"
        let seventhObserver: String = "\nlet zz = NotificationCenter.default.addObserver(forName: nil, object: nil, queue: nil) { _ in }\n"
        let mutants: [(String, [(name: String, text: String)])] = [
            ("S1g's read, in the model", Self.mutate(sources, model) { $0 + Self.s1gModel }),
            ("S5: a container built and read by name, in the model", Self.mutate(sources, model) { $0 + Self.s5Model }),
            ("a read by name from a third file", Self.mutate(sources, Self.keyValueReadFile) { $0 + Self.keyValueRead }),
            ("a read by name in another target", Self.mutate(sources, "ChannelRelay.swift") { $0 + otherTarget }),
            ("N8's evaluator, in the model", Self.mutate(sources, model) { $0 + evaluator }),
            ("a fifth header line", Self.mutate(sources, ntfy) { $0.replacingOccurrences(of: titleLine, with: fifthHeader) }),
            ("a header line changed", Self.mutate(sources, ntfy) {
                $0.replacingOccurrences(of: "request.setValue(headers.tags,", with: "request.setValue(headers.priority,") }),
            ("a property set by name beside the headers", Self.mutate(sources, ntfy) { $0 + setByName }),
            ("an observer by key path", Self.mutate(sources, "ChargeLimiter.swift") { $0 + keyPathObserver }),
            ("a seventh observer, in the model", Self.mutate(sources, model) { $0 + seventhObserver }),
            ("the Settings window's screen observer by key path", Self.mutate(sources, "SettingsWindowController.swift") {
                $0.replacingOccurrences(of: "addObserver(self, selector: #selector(screensChanged(_:)),", with: "addObserver(self, forKeyPath: \"zz\",") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.appKeyValueCodingFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
            // The sender's own ban never reads another file: the gap.
            #expect(Self.keyValueCodingFailures(ApprovalChannelStructureTests.text(Self.cloudKitFile, in: mutant)).isEmpty,
                    "canary '\(name)' is not in the sender")
        }
        // Each ban bites, through the four-target engine, planted in the model.
        for (pattern, probe) in zip(Self.keyValueCodingBans, Self.keyValueCodingProbes) {
            let line: String = "\nlet zz = " + probe
            let mutant: [(name: String, text: String)] = Self.mutate(sources, model) { $0 + line }
            #expect(!PairingStructureTests.appSiteFailures(pattern, in: mutant, allowed: Self.keyValueCodingAppSites[pattern] ?? [:],
                                                           rule: "").isEmpty, "'\(pattern)' did not bite '\(probe)'")
        }
        // Over-match controls: words that only contain the banned ones, and a
        // whole-line comment naming them.
        let near: String = "\nlet zzSettings = 1, values = 2, valueForKeyCount = 3, resetValue = 4, addObserverCount = 5, keyPathName = 6"
            + "\nlet zzNSPredicates = 7, sortDescriptor = 8, forKeyPaths = 9, zzNSExpression = 10, isSetValue = 11"
            + LidGuardStructureTests.codeOnly("\n/// never value(forKey:), never setValue(_:forKey:), never addObserver(_:forKeyPath:)")
        #expect(Self.appKeyValueCodingFailures(Self.mutate(sources, model) { $0 + near }).isEmpty)
    }

    @Test func theAlertLaneWritesItsAlertAndNothingElse() throws {
        let sources = try LidGuardStructureTests.swiftSources(LidGuardStructureTests.wholeLineCommentsRemoved)
        #expect(Self.alertLaneWriteFailures(sources).isEmpty, "\(Self.alertLaneWriteFailures(sources))")
        let file = Self.cloudKitFile
        // #308: the record path's fetch submit, as it is.
        let approvalsFetch: String = "    func submit(_ operation: CKFetchRecordsOperation) {\n        " + Self.approvalsCheck
            + "\n        database.add(operation)\n"
        let mutants: [(String, [(name: String, text: String)])] = [
            // The security re-check (#146), both alert-lane plants, as planted.
            ("the sender extended to add a hand-built operation", Self.mutate(sources, file) {
                $0 + "\nextension CloudKitMessageSender {\n    static func alertLaneProbe(_ id: PromptID) {\n"
                    + "        let r = CKRecord.init(recordType: ApprovalWire.RecordType.prompt.rawValue,\n"
                    + "                              recordID: CKRecord.ID(recordName: id.hex))\n"
                    + "        CKContainer(identifier: AlertWire.containerIdentifier).privateCloudDatabase.add(\n"
                    + "            CKModifyRecordsOperation(recordsToSave: [r], recordIDsToDelete: nil))\n    }\n}" }),
            ("the live store extended to add a hand-built operation", Self.mutate(sources, file) {
                $0 + "\nextension LiveCloudKitAlertStore {\n    func alertLaneProbe(_ id: PromptID) {\n"
                    + "        let r = CKRecord.init(recordType: ApprovalWire.RecordType.prompt.rawValue,\n"
                    + "                              recordID: CKRecord.ID(recordName: id.hex))\n"
                    + "        database.add(CKModifyRecordsOperation(recordsToSave: [r], recordIDsToDelete: nil))\n    }\n}" }),
            // … and the doors around them.
            ("a database save of a record", Self.mutate(sources, file) {
                $0 + "\nextension LiveCloudKitAlertStore { func f(_ r: CKRecord) { database.save(r) { _, _ in } } }" }),
            ("a batch modify", Self.mutate(sources, file) {
                $0 + "\nextension LiveCloudKitAlertStore { func f(_ r: CKRecord) async throws { "
                    + "_ = try await database.modifyRecords(saving: [r], deleting: []) } }" }),
            ("an add on the database's implicit self", Self.mutate(sources, file) {
                $0 + "\nextension CKDatabase { func go(_ o: CKModifyRecordsOperation) { add(o) } }" }),
            ("a backticked add", Self.mutate(sources, file) {
                $0 + "\nextension LiveCloudKitAlertStore { func f(_ o: CKModifyRecordsOperation) { database.`add`(o) } }" }),
            ("the alert's own operation started", Self.mutate(sources, file) {
                $0 + "\nfunc f(p: CloudKitAlertPayload) { CloudKitMessageSender.makeSaveOperation(p) { _ in }.start() }" }),
            ("the alert's record saved by another operation", Self.mutate(sources, "CompositeMessageSender.swift") {
                $0 + "\nfunc f(p: CloudKitAlertPayload) -> Any { CloudKitMessageSender.makeRecord(p) }" }),
            ("the operation pointed at a database", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "        operation.isAtomic = true\n",
                                        with: "        operation.isAtomic = true\n        operation.database = nil\n") }),
            ("a subscription door", Self.mutate(sources, file) {
                $0 + "\nlet s = CKModifySubscriptionsOperation(subscriptionsToSave: [], subscriptionIDsToDelete: nil)" }),
            ("the public database", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "container.privateCloudDatabase", with: "container.publicCloudDatabase") }),
            ("a record deleted", Self.mutate(sources, file) {
                $0 + "\nextension LiveCloudKitAlertStore { func f(_ i: CKRecord.ID) async throws { _ = try await database.deleteRecord(withID: i) } }" }),
            ("an allow-listed identifier dropped", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "zoneID: CKRecordZone.ID.default)", with: "zoneID: .default)") }),
            // S-PAIR-C1.5 (#170): the pairing database runs only what it is
            // handed — no operation of its own, no alert, no third add.
            ("the pairing database builds its own fetch", Self.mutate(sources, file) {
                $0 + "\nextension LivePairingRecordDatabase { func f(_ i: CKRecord.ID) { submit(CKFetchRecordsOperation(recordIDs: [i])) } }" }),
            ("the pairing database adds a hand-built save", Self.mutate(sources, file) {
                $0 + "\nextension LivePairingRecordDatabase { func f(_ r: CKRecord) { "
                    + "database.add(CKModifyRecordsOperation(recordsToSave: [r], recordIDsToDelete: nil)) } }" }),
            ("the alert's operation handed to the pairing database", Self.mutate(sources, file) {
                $0 + "\nextension CloudKitMessageSender { static func f(d: any PairingRecordDatabase, p: CloudKitAlertPayload) { "
                    + "d.submit(makeSaveOperation(p) { _ in }) } }" }),
            ("a third add of a handed-in operation", Self.mutate(sources, file) {
                $0 + "\nextension LivePairingRecordDatabase { func again(_ operation: CKModifyRecordsOperation) {\n"
                    + "        database.add(operation)\n    } }" }),
        ]
        // The C1.5 security review's R3 (its F5): RP3' (a read slipped inside
        // the pinned fetch submit) and RP3b (a convenience read beside it),
        // as planted, and the other convenience doors on either database.
        let fetchSubmit = "    func submit(_ operation: CKFetchRecordsOperation) {\n        " + Self.pairingCheck
            + "\n        database.add(operation)\n"
        let senderText = sources.first(where: { $0.name == file })?.text ?? ""
        #expect(senderText.contains(fetchSubmit), "vacuity: RP3' plants inside the fetch submit")
        #expect(senderText.contains(approvalsFetch), "vacuity: the record path's fetch submit is where its canaries plant")
        let r3: [(String, [(name: String, text: String)])] = [
            ("RP3': a read inside the pinned submit", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: fetchSubmit, with: fetchSubmit
                                        + "        database.fetch(withRecordID: CKRecord.ID(recordName: \"zz\")) { _, _ in }\n") }),
            ("RP3b: a convenience read beside it", Self.mutate(sources, file) {
                $0 + "\nextension LivePairingRecordDatabase {\n"
                    + "    func zzSecRevPeek(_ id: CKRecord.ID) async -> Bool {\n        (try? await database.record(for: id)) != nil\n    }\n}" }),
            ("records(for:)", Self.mutate(sources, file) {
                $0 + "\nextension LivePairingRecordDatabase { func zz(_ i: CKRecord.ID) async throws -> Int { "
                    + "try await database.records(for: [i]).count } }" }),
            ("allRecordZones()", Self.mutate(sources, file) {
                $0 + "\nextension LivePairingRecordDatabase { func zz() async throws -> Int { try await database.allRecordZones().count } }" }),
            ("the alert store's convenience read (pre-existing door)", Self.mutate(sources, file) {
                $0 + "\nextension LiveCloudKitAlertStore { func zz(_ i: CKRecord.ID) async throws -> CKRecord { "
                    + "try await database.record(for: i) } }" }),
            ("the database handed out", Self.mutate(sources, file) {
                $0 + "\nextension LivePairingRecordDatabase { var zz: CKDatabase { database } }" }),
            ("the database by key path", Self.mutate(sources, file) {
                $0 + "\nextension LivePairingRecordDatabase { func zz() -> Any { self[keyPath: \\.database] } }" }),
            // R2: the check dropped, bypassed, widened or named elsewhere.
            ("the check dropped from the fetch submit", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: fetchSubmit, with: "    func submit(_ operation: CKFetchRecordsOperation) {\n"
                                        + "        database.add(operation)\n") }),
            ("a refusal that adds anyway", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "else { return PairingRecordGuard.refuse(operation) }", with: "else { return database.add(operation) }") }),
            ("any zone admitted", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "id.zoneID.zoneName == ApprovalWire.zoneName && ", with: "") }),
            ("any name admitted", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "\n            && PairingResponseCheck.isRecordName(id.recordName)", with: "") }),
            ("a deletion that saves admitted", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "guard operation.recordsToSave?.isEmpty ?? true, let ids", with: "guard let ids") }),
            ("many records admitted", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "guard let ids = operation.recordIDs, ids.count == 1 else",
                                        with: "guard let ids = operation.recordIDs, !ids.isEmpty else") }),
            ("a refusal that tells nothing", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "        operation.fetchRecordsResultBlock?(.failure(CKError(.invalidArguments)))\n", with: "") }),
            ("the check named elsewhere", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet zz = PairingRecordGuard.refuse" }),
            // #299: the record path's database's check removed, changed or
            // named elsewhere; and an operation of its own.
            ("the record path's check dropped from its submit", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "        " + Self.approvalsCheck + "\n", with: "") }),
            ("the record path's refusal that adds anyway", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "else { return ApprovalRecordGuard.refuse(operation) }", with: "else { return database.add(operation) }") }),
            ("a second record admitted", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "return saving.count == 1 && ", with: "return !saving.isEmpty && ") }),
            ("another zone admitted", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "static func isInApprovalsZone(_ id: CKRecord.ID) -> Bool {\n        id.zoneID.zoneName == ApprovalWire.zoneName && ",
                                        with: "static func isInApprovalsZone(_ id: CKRecord.ID) -> Bool {\n        ") }),
            ("another type admitted", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "record.recordType == ApprovalWire.RecordType.prompt.rawValue && ", with: "") }),
            ("a changed record admitted", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: " && record.recordChangeTag == nil", with: "") }),
            ("any save policy admitted", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: " && operation.savePolicy == .ifServerRecordUnchanged", with: "") }),
            ("a stray deletion admitted", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: " || $0.recordName == ApprovalWire.decisionRecordName(for: prompt)", with: " || true") }),
            ("the record path's check named elsewhere", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet zz = ApprovalRecordGuard.refuse" }),
            ("the record path's database adds a hand-built save", Self.mutate(sources, file) {
                $0 + "\nextension LivePromptRecordDatabase { func f(_ r: CKRecord) { "
                    + "database.add(CKModifyRecordsOperation(recordsToSave: [r], recordIDsToDelete: nil)) } }" }),
            // #308: the record path's fetch submit and its read shape.
            ("the record path's fetch submit unchecked", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: approvalsFetch, with: "    func submit(_ operation: CKFetchRecordsOperation) {\n"
                                            + "        database.add(operation)\n") }),
            ("the record path's fetch refusal that adds anyway", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: approvalsFetch, with: "    func submit(_ operation: CKFetchRecordsOperation) {\n"
                                            + "        guard ApprovalRecordGuard.admits(operation) else { return database.add(operation) }\n"
                                            + "        database.add(operation)\n") }),
            ("the read shape admits a prompt's own name", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "        return id.recordName == ApprovalWire.decisionRecordName(for: prompt)\n",
                                        with: "        return id.recordName == ApprovalWire.decisionRecordName(for: prompt) || id.recordName == prompt.hex\n") }),
            ("the read shape admits another zone", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "guard isInApprovalsZone(id), let prompt", with: "guard let prompt") }),
            ("the read shape has no limit", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "return decisions.count <= decisionFetchLimit && decisions", with: "return decisions") }),
            ("the read shape admits a duplicate", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: ", Set(ids).count == ids.count else { return false }", with: " else { return false }") }),
            ("the read shape admits an empty fetch", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "guard let ids = operation.recordIDs, !ids.isEmpty, Set(ids)", with: "guard let ids = operation.recordIDs, Set(ids)") }),
            ("the stop read under any zone", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "isInApprovalsZone(id) && id.recordName == CloudKitReplyRecords.stopRecordID.recordName",
                                        with: "id.recordName == CloudKitReplyRecords.stopRecordID.recordName") }),
            ("the stop read by a prefix", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "id.recordName == CloudKitReplyRecords.stopRecordID.recordName",
                                        with: "id.recordName.hasPrefix(CloudKitReplyRecords.stopRecordID.recordName)") }),
            // #388: the live reply database's submits and its check.
            ("the reply check dropped from its submits", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "        " + Self.replyCheck + "\n", with: "") }),
            ("the reply check's refusal that adds anyway", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "else { return ReplyRecordGuard.refuse(operation) }", with: "else { return database.add(operation) }") }),
            ("the reply check lets the stop's deletion pass", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "saving.isEmpty && isOneSlots(doomed)", with: "saving.isEmpty && (isOneSlots(doomed) || doomed.allSatisfy(isStopRecord))") }),
            ("the reply check lets a second slot's names pass", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: " && Set(slots).count == 1", with: "") }),
            ("the reply check lets a ninth reply pass", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "static let replyFetchLimit = 8", with: "static let replyFetchLimit = 9") }),
            ("the reply check asks for no stop", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: ", ids.contains(where: isStopRecord) else", with: " else") }),
            ("the reply check lets a second record pass", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "return saving.count == 1 && operation.savePolicy == .ifServerRecordUnchanged && isNewReplyRecord",
                                        with: "return !saving.isEmpty && operation.savePolicy == .ifServerRecordUnchanged && isNewReplyRecord") }),
            ("the reply check lets a changed record pass", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "guard record.recordChangeTag == nil, isInApprovalsZone(record.recordID)", with: "guard isInApprovalsZone(record.recordID)") }),
            ("the reply check reads no field", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "case .status?: return CloudKitReplyRecords.isWhole(record, .status)", with: "case .status?: return true") }),
            ("the reply check reads any zone", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "id.zoneID.zoneName == ReplyWire.zoneName && ", with: "") }),
            ("the reply check named elsewhere", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet zz = ReplyRecordGuard.refuse" }),
            ("the live reply database adds a hand-built save", Self.mutate(sources, file) {
                $0 + "\nextension LiveReplyRecordDatabase { func f(_ r: CKRecord) { "
                    + "database.add(CKModifyRecordsOperation(recordsToSave: [r], recordIDsToDelete: nil)) } }" }),
            ("the read shape's refusal tells nothing", Self.mutate(sources, file) {
                $0.replacingOccurrences(of: "    static func refuse(_ operation: CKFetchRecordsOperation) {\n"
                                            + "        operation.fetchRecordsResultBlock?(.failure(CKError(.invalidArguments)))\n    }\n\n"
                                            + "    static func refuse(_ operation: CKModifyRecordsOperation) {\n"
                                            + "        operation.modifyRecordsResultBlock?(.failure(CKError(.invalidArguments)))",
                                        with: "    static func refuse(_ operation: CKFetchRecordsOperation) {\n    }\n\n"
                                            + "    static func refuse(_ operation: CKModifyRecordsOperation) {\n"
                                            + "        operation.modifyRecordsResultBlock?(.failure(CKError(.invalidArguments)))") }),
        ]
        for (name, mutant) in mutants + r3 {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.alertLaneWriteFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Each ban compiles and bites through the lock's own engine.
        let probes = ["db.modifyRecords(saving: r)", "c.sharedCloudDatabase", "c.database(with: .private)", "o.start()", "o.main()",
                      "OperationQueue.main", "q.addOperation(o)", "o.perform(s)", "#selector(Operation.start)",
                      "Selector((\"start\"))", "NSSelectorFromString(\"start\")"]
        #expect(probes.count == Self.alertLaneBans.count)
        for (pattern, probe) in zip(Self.alertLaneBans, probes) {
            #expect(ApprovalRecordPathStructureTests.hits(pattern, in: probe), "'\(pattern)' does not match '\(probe)'")
        }
        // Over-match controls: words that only contain a banned one, and a
        // whole-line comment naming what it rules out.
        #expect(Self.alertLaneWriteFailures(Self.mutate(sources, file) {
            $0 + "\nfunc f(s: String, d: Date) -> Bool { s.startIndex == s.endIndex && d.addingTimeInterval(1) > d }"
                + "\nlet saveResult = 1, savePolicyName = \"x\", toDelete = 0, domain = \"maintained\""
                + "\nlet databases = 2, databaseName = \"y\", zzPairingRecordGuards = 3"
                + LidGuardStructureTests.wholeLineCommentsRemoved(
                    "\n    /// never database.save(record), never modifyRecords, never a second add(operation)"
                        + "\n    /// never database.record(for:), never PairingRecordGuard.refuse elsewhere")
        }).isEmpty)
    }

    // MARK: - The composite: one gated construction site, injected everywhere

    static let compositeFile = "CompositeMessageSender.swift"
    static let compositeFactoryHead =
        "static func makeIfEnabled(wrapping ntfy: (any MessageSender)?, defaults: UserDefaults) -> CompositeMessageSender? {"
    static let appWrap = "let sender = CompositeMessageSender.makeIfEnabled(wrapping: ntfy, defaults: defaults)"

    static func compositeWiringFailures(_ sources: [(name: String, text: String)]) -> [String] {
        var failures: [String] = []
        // The composite and its CloudKit sender are built ONCE, in the
        // gated factory, which bails out first when there is no ntfy sender
        // (debugBattery mode).
        for token in ["CompositeMessageSender(", "CloudKitMessageSender("] {
            let sites = sources.flatMap { source in
                Array(repeating: source.name, count: occurrences(of: token, in: source.text))
            }
            if sites != [compositeFile] {
                failures.append("\(token) appears at \(sites) — expected exactly once, in \(compositeFile)")
            }
        }
        let composite = sources.first { $0.name == compositeFile }?.text ?? ""
        if let factory = body(after: compositeFactoryHead, in: composite) {
            let statements = factory.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if statements.first != "guard let ntfy else { return nil }" {
                failures.append("makeIfEnabled must bail out first without an ntfy sender (debugBattery mode)")
            }
            for token in ["CompositeMessageSender(", "CloudKitMessageSender("] where !factory.contains(token) {
                failures.append("\(token) must be built inside makeIfEnabled")
            }
        } else {
            failures.append("'\(compositeFactoryHead)' not found in \(compositeFile)")
        }
        // The app wraps the ONE ntfy sender and hands the composite — never
        // the bare ntfy sender — to both features.
        let app = sources.first { $0.name == "NapCatApp.swift" }?.text ?? ""
        if occurrences(of: appWrap, in: app) != 1 {
            failures.append("NapCatApp must wrap the shared ntfy sender exactly once: '\(appWrap)'")
        }
        if occurrences(of: "sender: sender", in: app) != 2 {
            failures.append("the lid guard and the finish alert must both receive the composite ('sender: sender')")
        }
        if app.contains("sender: ntfy") || app.contains("sender: ntfySender") {
            failures.append("a feature receives the bare ntfy sender, bypassing the composite")
        }
        if let wrap = app.range(of: appWrap), let lid = app.range(of: "LidGuardController.makeIfEnabled("),
           !(wrap.upperBound < lid.lowerBound) {
            failures.append("the composite must be built before the features that receive it")
        }
        return failures
    }

    @Test func theCompositeHasOneGatedSiteAndBothFeaturesGetIt() throws {
        let sources = try Self.sources()
        let failures = Self.compositeWiringFailures(sources)
        #expect(failures.isEmpty, "\(failures)")

        let canaries: [(String, [(name: String, text: String)])] = [
            ("app builds a CloudKit sender", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet stray = CloudKitMessageSender()" }),
            ("second composite", Self.mutate(sources, "LidGuardController.swift") {
                $0 + "\nlet stray = CompositeMessageSender(ntfy: a, phone: b, defaults: d)" }),
            ("debug gate dropped", Self.mutate(sources, Self.compositeFile) {
                $0.replacingOccurrences(of: "guard let ntfy else { return nil }", with: "let ntfy = ntfy!") }),
            ("lid guard gets the bare ntfy sender", Self.mutate(sources, "NapCatApp.swift") {
                $0.replacingOccurrences(of: "            sender: sender,\n            topicStore:",
                                        with: "            sender: ntfy,\n            topicStore:") }),
            ("wrap removed", Self.mutate(sources, "NapCatApp.swift") {
                $0.replacingOccurrences(of: Self.appWrap, with: "let sender = ntfy") }),
        ]
        for (name, mutant) in canaries {
            #expect(!Self.compositeWiringFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    /// Runtime half: in debugBattery mode there is no ntfy sender, hence no
    /// composite and no CloudKit sender; outside it the composite exists and
    /// building it touched nothing (the toggle is off by default, so a send
    /// goes to the wrapped sender).
    @Test func theCompositeIsAbsentInDebugSimulatorMode() {
        let suite = "com.muratalkan.napcat.tests.phone.structure.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(CompositeMessageSender.makeIfEnabled(
            wrapping: LidGuardController.makeSharedSender(debugBattery: true), defaults: defaults) == nil)
        #expect(CompositeMessageSender.makeIfEnabled(wrapping: nil, defaults: defaults) == nil)

        let wrapped = RecordingMessageSender()
        let composite = CompositeMessageSender.makeIfEnabled(wrapping: wrapped, defaults: defaults)
        #expect(composite != nil)
        let destination = NtfyDestination(server: "https://ntfy.sh", topic: "napcat-phone-structure")
        composite?.send(.test, to: destination, at: Date(timeIntervalSince1970: 0)) { _ in }
        #expect(wrapped.sends.count == 1, "toggle off by default: the wrapped sender carries the alert")
    }

    /// CloudKit is touched on the send path only: opening the menu reads
    /// stored state and never builds a store, checks the account, or saves.
    @Test func menuOpenNeverReachesCloudKit() throws {
        let menu = LidGuardStructureTests.codeOnly(try String(
            contentsOf: LidGuardStructureTests.sourcesDir().appendingPathComponent("MenuContentView.swift"),
            encoding: .utf8))
        let open = try #require(menu.range(of: "func menuWillOpen("))
        let tail = menu[open.upperBound...]
        let end = tail.range(of: "\n    private func ")?.lowerBound ?? tail.endIndex
        let body = tail[..<end]
        for token in ["accountStatus", "makeLiveStore", "CloudKitMessageSender", ".send("] {
            #expect(!body.contains(token), "'\(token)' in menuWillOpen — opening the menu must not reach iCloud")
        }
    }
}
