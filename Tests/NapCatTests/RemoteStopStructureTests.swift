// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing

/// Stop remote control, held by its text:
///
/// 1. Persist, then the fact, then act: the gate's handler is pinned whole.
/// 2. The flag is written at one site and read at one, in the gate's file
///    alone (beside its declaration); no other source of the four targets
///    names it.
/// 3. The gate is built at one site (its stored factory, reached by the app
///    once), its act set by the toggle's factory alone, and the handler run
///    by the record store's two stop judgments and handed to the reply
///    offers' round on the toggle's one line alone (AMENDED, #388,
///    deliberate; was: by the two judgments alone); the toggle's kill on
///    a stop is reached by that act alone.
/// 4. One deletion of the stop record: its builder pinned whole, reached by
///    the record writer's one stop deletion alone, which the toggle's
///    factory hands the toggle alone; the re-arm, pinned whole, reached by
///    the toggle's `.rearm` effect alone; the flag and the fact cleared at
///    the gate's one clearing site, reached by the re-arm alone. The stop's
///    ID sits in a deletion list at the builder alone; the stop's name is
///    named by the Mac's sources inside the stop's ID alone; no Mac source
///    names the stop's record type.
///
/// Each lock is a pure function over `uncutPathSources()` and fails on each
/// of its canaries, so none can pass vacuously.
struct RemoteStopStructureTests {
    typealias Sources = ApprovalChannelStructureTests.Sources
    typealias RecordPath = ApprovalRecordPathStructureTests

    static let gateFile = "RemoteStopGate.swift"
    static let toggleFile = ApprovalChannelStructureTests.toggleFile

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        RecordPath.mutate(sources, name, transform)
    }

    // MARK: - 1. Persist, then the fact, then act

    static let handlerHead = "func stopFound() {"
    static let handlerBody = "lock.lock() let kept: Bool = persist() stopped = true generation += 1 let action = act lock.unlock() "
        + "audit(kept ? .found : .persistUnconfirmed) action()"

    static func handlerFailures(_ sources: Sources) -> [String] {
        let gate = RecordPath.text(gateFile, in: sources)
        guard let body = PhoneTransportStructureTests.body(after: handlerHead, in: gate) else {
            return ["'\(handlerHead)' not found in \(gateFile) — the handler's pin would be vacuous"]
        }
        var failures: [String] = []
        if MenuPanelStructureTests.flat(body) != handlerBody {
            failures.append("the stop handler persists, then sets the fact, then acts — exactly as pinned: \(MenuPanelStructureTests.flat(body))")
        }
        failures += RecordPath.siteFailures(#"\bstopped\s*="#, in: gate, file: gateFile,
                                            allowed: ["self.stopped = stopped": 1, "stopped = true": 1, "stopped = false": 1],
                                            rule: "the fact is set at construction and by the handler alone, and cleared at its one site")
        return failures
    }

    @Test func theHandlerPersistsThenSetsTheFactThenActs() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.handlerFailures(sources).isEmpty, "\(Self.handlerFailures(sources))")
        let gate = Self.gateFile
        let mutants: [(String, Sources)] = [
            ("the fact before the write", Self.mutate(sources, gate) {
                $0.replacingOccurrences(of: "        let kept: Bool = persist()\n        stopped = true\n",
                                        with: "        stopped = true\n        let kept: Bool = persist()\n") }),
            ("acting before the write", Self.mutate(sources, gate) {
                $0.replacingOccurrences(of: "        lock.lock()\n        let kept: Bool = persist()",
                                        with: "        act()\n        lock.lock()\n        let kept: Bool = persist()") }),
            ("no fact when the write does not read back", Self.mutate(sources, gate) {
                $0.replacingOccurrences(of: "        stopped = true\n        generation += 1", with: "        stopped = kept\n        generation += 1") }),
            ("no act when the write does not read back", Self.mutate(sources, gate) {
                $0.replacingOccurrences(of: "        action()\n", with: "        if kept { action() }\n") }),
            ("the write dropped", Self.mutate(sources, gate) {
                $0.replacingOccurrences(of: "let kept: Bool = persist()", with: "let kept: Bool = true") }),
            ("a second write of the fact", Self.mutate(sources, gate) { $0 + "\nextension RemoteStopGate { func zz() { stopped = false } }" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.handlerFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
    }

    // MARK: - 2. The flag at its sites alone

    static let flagWrite = "defaults.set(true, forKey: DefaultsKey.remoteControlStopped)"
    static let flagSites: [String: [String: Int]] = [
        "DefaultsKeys.swift": ["static let remoteControlStopped = \"remoteControlStopped\"": 2],
        gateFile: [
            "reading(stored: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteControlStopped],": 1,
            "searched: defaults.object(forKey: DefaultsKey.remoteControlStopped))": 1,
            flagWrite: 1,
            "let own: Any? = defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteControlStopped]": 1,
            flagClear: 1,
        ],
    ]
    static let flagClear = "defaults.removeObject(forKey: DefaultsKey.remoteControlStopped)"

    static func flagFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (name, text) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                failures += RecordPath.siteFailures(#"\bremoteControlStopped\b"#, in: copy, file: name, allowed: flagSites[name] ?? [:],
                                                    rule: "the stop's flag is declared once, written at one site and read at one")
            }
        }
        for name in flagSites.keys where !sources.contains(where: { $0.name == name }) {
            failures.append("\(name) is not where the flag's pin looks — it would be vacuous")
        }
        return RecordPath.unique(failures)
    }

    @Test func theFlagIsWrittenAndReadAtItsSitesAlone() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.flagFailures(sources).isEmpty, "\(Self.flagFailures(sources))")
        let mutants: [(String, Sources)] = [
            ("the flag cleared at launch", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nfunc zz(d: UserDefaults) { d.removeObject(forKey: DefaultsKey.remoteControlStopped) }" }),
            ("the flag cleared by the toggle", Self.mutate(sources, Self.toggleFile) {
                $0 + "\nfunc zz(d: UserDefaults) { d.set(false, forKey: DefaultsKey.remoteControlStopped) }" }),
            ("a second write in the gate", Self.mutate(sources, Self.gateFile) {
                $0.replacingOccurrences(of: Self.flagWrite, with: Self.flagWrite + "\n        defaults.set(true, forKey: DefaultsKey.remoteControlStopped)") }),
            ("the flag by a backticked name", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet zz = DefaultsKey.`remoteControlStopped`" }),
            ("the write gone", Self.mutate(sources, Self.gateFile) { $0.replacingOccurrences(of: Self.flagWrite, with: "") }),
            ("a second clearing in the gate", Self.mutate(sources, Self.gateFile) {
                $0.replacingOccurrences(of: Self.flagClear, with: Self.flagClear + "\n        defaults.removeObject(forKey: DefaultsKey.remoteControlStopped)") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.flagFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        #expect(Self.flagFailures(Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet remoteControlStoppedNote = 0" }).isEmpty,
                "over-match control: a name that only contains the key's")
    }

    // MARK: - 3. One gate, one act, two judgments

    static let gateConstruction = "RemoteStopGate(stopped: storedFlag(.standard, domain: domain), persist: { persistStop(.standard, domain: domain) },"
    static let appGate = "stop: RemoteStopGate.stored(domain: Bundle.main.bundleIdentifier ?? \"\"),"
    static let actSite = "stop.setAction { [weak controller] in Task { @MainActor in controller?.remoteStopFound() } }"
    static let wiringSites: [(pattern: String, sites: [String: [String: Int]], rule: String)] = [
        (#"\bRemoteStopGate\s*(?:\.\s*init\b\s*)?\("#, [gateFile: [gateConstruction: 1]],
         "the gate is built by its stored factory alone"),
        (#"\bRemoteStopGate\s*\.\s*stored\b"#, ["NapCatApp.swift": [appGate: 1]], "the app reads the flag into its one gate once"),
        (#"\bsetAction\b"#, [gateFile: ["func setAction(_ action: @escaping @Sendable () -> Void) {": 1], toggleFile: [actSite: 1]],
         "the gate's act is set by the toggle's factory alone"),
        (#"\bremoteStopFound\b"#, [toggleFile: ["func remoteStopFound() {": 1, actSite: 1]],
         "the toggle's kill on a stop is reached by the gate's act alone"),
        (#"\bstopFound\b"#, [gateFile: ["func stopFound() {": 1],
                             RecordPath.recordPathFile: ["if hold == .stopped { stop.stopFound() }": 1,
                                                         "if read.presence == .stopped { stop.stopFound() }": 1],
                             // AMENDED (#388, deliberate): the one line that
                             // hands it to the reply offers (was: none).
                             toggleFile: [offersLine: 1]],
         "the handler runs where the record store judges a stop found and where the reply offers' round does, handed over on one line, alone"),
        (#"\bclear\s*\(\s*ifGeneration\b"#, [gateFile: ["func clear(ifGeneration expected: Int) -> Bool {": 1],
                                               toggleFile: ["guard stopGate.clear(ifGeneration: generation) else { return rearmEnded(.rearmNotCleared) }": 1]],
         "the flag and the fact are cleared by the re-arm alone"),
        (#"\bmakeStopDeletionOperation\b"#,
         [CloudKitReplyRecordStructureTests.file: [deletionHead: 1],
          RecordPath.recordPathFile: ["database.submit(CloudKitReplyRecords.makeStopDeletionOperation(completion: completion))": 1]],
         "the stop's one deletion is reached by the record writer's stop deletion alone"),
        (#"\bdeleteStop\b"#,
         [RecordPath.recordPathFile: ["func deleteStop(completion: @escaping @Sendable (Bool) -> Void) {": 1],
          toggleFile: ["private let deleteStop: (@escaping @Sendable (Bool) -> Void) -> Void": 1,
                       "deleteStop: @escaping (@escaping @Sendable (Bool) -> Void) -> Void,": 1,
                       "self.deleteStop = deleteStop": 2,
                       "deleteStop: { stopRecords.deleteStop(completion: $0) },": 2,
                       rearmDeletes: 1]],
         "the writer's stop deletion is handed to the toggle by its factory, and run by the re-arm alone"),
        (#"\brearm\s*\(\s*\)"#, [toggleFile: ["private func rearm() {": 1, "rearm()": 1]],
         "the re-arm is reached by the toggle's .rearm effect alone"),
    ]
    /// #388: the stopped fact's read and the handler, handed to the reply
    /// offers together.
    static let offersLine = "({ [stopGate] in stopGate.isStopped }, { [stopGate] in stopGate.stopFound() })"
    static let deletionHead =
        "static func makeStopDeletionOperation(completion: @escaping @Sendable (Bool) -> Void) -> CKModifyRecordsOperation {"
    static let rearmDeletes =
        "deleteStop { gone in Task { @MainActor [weak self] in self?.rearmDeleted(gone, number: number, generation: generation) } }"

    static func wiringFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (pattern, sites, rule) in wiringSites {
            for (name, text) in sources {
                for copy in LidGuardStructureTests.constructorScanCopies(text) {
                    failures += RecordPath.siteFailures(pattern, in: copy, file: name, allowed: sites[name] ?? [:], rule: rule)
                }
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func oneGateOneActTwoJudgments() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.wiringFailures(sources).isEmpty, "\(Self.wiringFailures(sources))")
        let mutants: [(String, Sources)] = [
            ("a second gate in the toggle", Self.mutate(sources, Self.toggleFile) { $0 + "\nlet zz = RemoteStopGate(stopped: false, persist: { true })" }),
            ("an init-spelled gate", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nlet zz = RemoteStopGate.init(stopped: false, persist: { true })" }),
            ("the flag read twice", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nlet zz = RemoteStopGate.stored(domain: \"\")" }),
            ("a second act", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nfunc zz(g: RemoteStopGate) { g.setAction {} }" }),
            ("the kill reached elsewhere", Self.mutate(sources, "PairingController.swift") { $0 + "\nfunc zz(c: C) { c.remoteStopFound() }" }),
            ("the handler run at launch", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nfunc zz(g: RemoteStopGate) { g.stopFound() }" }),
            ("the handler run on unreached", Self.mutate(sources, RecordPath.recordPathFile) {
                $0.replacingOccurrences(of: "if hold == .stopped { stop.stopFound() }", with: "if hold != nil { stop.stopFound() }") }),
            // #388: the toggle's one line.
            ("the handler run by the toggle itself", Self.mutate(sources, Self.toggleFile) { $0 + "\nfunc zz(g: RemoteStopGate) { g.stopFound() }" }),
            ("the handler run by the Replies wiring", Self.mutate(sources, "RepliesController.swift") { $0 + "\nfunc zz(g: RemoteStopGate) { g.stopFound() }" }),
            ("the flag cleared by an absent round", Self.mutate(sources, RecordPath.recordPathFile) {
                $0 + "\nfunc zz(g: RemoteStopGate) { _ = g.clear(ifGeneration: 0) }" }),
            ("a second deletion site", Self.mutate(sources, "PairingController.swift") {
                $0 + "\nlet zz = CloudKitReplyRecords.makeStopDeletionOperation { _ in }" }),
            ("the deletion reached at launch", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nfunc zz(w: W) { w.deleteStop { _ in } }" }),
            ("the re-arm reached by the stored switch", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "    func reconcile() {\n", with: "    func reconcile() {\n        rearm()\n") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.wiringFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
    }

    // MARK: - 4. One deletion, one re-arm, one clearing

    /// The builder, whole: the stop's one ID, nothing saved, the record
    /// path's configuration, its own result read by its ID.
    static let deletionBody: String = [
        "let deletion = CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: [stopRecordID])",
        "let configuration = CKOperation.Configuration()",
        "configuration.qualityOfService = .userInitiated", "configuration.isLongLived = false",
        "configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout",
        "configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout",
        "deletion.configuration = configuration", "let deleted = StopDeletion()",
        "deletion.perRecordDeleteBlock = { id, result in deleted.note(id, result) }",
        "deletion.modifyRecordsResultBlock = { _ in", "guard let gone = deleted.finish() else { return }", "completion(gone)", "}",
        "return deletion",
    ].joined(separator: " ")

    /// The clearing site, whole.
    static let clearHead = "func clear(ifGeneration expected: Int) -> Bool {"
    static let clearBody = "lock.lock() defer { lock.unlock() } guard stopped, generation == expected, clearFlag() else { return false } "
        + "stopped = false return true"

    /// The re-arm, whole: its three steps and its one ending.
    static let rearmParts: [(head: String, body: String)] = [
        ("private func rearm() {",
         "rearms += 1 let number = rearms let generation = stopGate.currentGeneration "
            + "guard stopGate.isStopped else { return rearmEnded(.rearmNotCleared) } " + rearmDeletes),
        ("private func rearmDeleted(_ gone: Bool, number: Int, generation: Int) {",
         "guard number == rearms, state.rearming else { return } guard gone else { return rearmEnded(.rearmNotDeleted) } "
            + "readStop { presence in Task { @MainActor [weak self] in self?.rearmRead(presence, number: number, generation: generation) } }"),
        ("private func rearmRead(_ presence: StopPresence, number: Int, generation: Int) {",
         "guard number == rearms, state.rearming else { return } "
            + "guard presence == .absent else { return rearmEnded(presence == .stopped ? .rearmStillThere : .rearmUnreached) } "
            + "guard stopGate.clear(ifGeneration: generation) else { return rearmEnded(.rearmNotCleared) } "
            // AMENDED (the Replies switch, deliberate): each switch that
            // asked is turned on, and no other.
            + "stopGate.log(.rearmed) let asked = askers if asked.contains(.approvals) { writeStored(true) } "
            + "let readBack = asked.contains(.approvals) && readStored() run(.rearmed(readBack)) "
            + "if !readBack || state.stopped { writeStored(false) } replies?.stopCleared(asked: asked.contains(.replies))"),
        ("private func rearmEnded(_ code: RemoteStopAudit) {", "stopGate.log(code) run(.rearmFailed)"),
    ]

    static func deletionFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        let pinned: [(file: String, head: String, body: String, rule: String)] = [
            (CloudKitReplyRecordStructureTests.file, deletionHead, deletionBody, "the stop's one deletion is built exactly as pinned"),
            (gateFile, clearHead, clearBody, "the flag, read back clear, then the fact, only with no stop found since — exactly as pinned"),
        ] + rearmParts.map { (toggleFile, $0.head, $0.body, "the re-arm runs exactly as pinned") }
        for (file, head, body, rule) in pinned {
            guard let found = PhoneTransportStructureTests.body(after: head, in: RecordPath.text(file, in: sources)) else {
                failures.append("'\(head)' not found in \(file) — \(rule)")
                continue
            }
            if MenuPanelStructureTests.flat(found) != body { failures.append("\(rule): \(MenuPanelStructureTests.flat(found))") }
        }
        for (name, text) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                failures += RecordPath.siteFailures(#"recordIDsToDelete\s*:\s*\[[^\]\n]*\bstopRecordID\b"#, in: copy, file: name,
                                                    allowed: name == CloudKitReplyRecordStructureTests.file
                                                        ? ["let deletion = CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: [stopRecordID])": 1]
                                                        : [:],
                                                    rule: "the stop's ID sits in a deletion list at the one builder alone")
                if !name.hasPrefix("Sources/NapCatWire/") {
                    failures += RecordPath.siteFailures(#"\bremoteStopName\b"#, in: copy, file: name,
                                                        allowed: name == CloudKitReplyRecordStructureTests.file
                                                            ? ["CKRecord.ID(recordName: ReplyWire.remoteStopName, zoneID: zoneID)": 1] : [:],
                                                        rule: "the Mac names the stop's name inside the stop's ID alone")
                    failures += RecordPath.siteFailures(#"\bRecordType\s*\.\s*remoteStop\b"#, in: copy, file: name, allowed: [:],
                                                        rule: "no Mac source names the stop's record type: it never builds one")
                }
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func oneDeletionOneRearmOneClearing() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.deletionFailures(sources).isEmpty, "\(Self.deletionFailures(sources))")
        #expect(sources.contains { $0.name.hasPrefix("Sources/NapCatWire/") && $0.text.contains("remoteStopName") },
                "vacuity: the wire's own spelling is read and set aside by path")
        let reply = CloudKitReplyRecordStructureTests.file
        let mutants: [(String, Sources)] = [
            ("the builder takes an ID", Self.mutate(sources, reply) {
                $0.replacingOccurrences(of: "recordIDsToDelete: [stopRecordID])", with: "recordIDsToDelete: [stopRecordID, zz])") }),
            ("the builder saves", Self.mutate(sources, reply) {
                $0.replacingOccurrences(of: "CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: [stopRecordID])",
                                        with: "CKModifyRecordsOperation(recordsToSave: [zz], recordIDsToDelete: [stopRecordID])") }),
            ("the builder long-lived", Self.mutate(sources, reply) {
                $0.replacingOccurrences(of: "        configuration.isLongLived = false\n        configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout\n        configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout\n        deletion.configuration",
                                        with: "        configuration.isLongLived = true\n        configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout\n        configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout\n        deletion.configuration") }),
            ("the stop in a second deletion list", Self.mutate(sources, RecordPath.recordPathFile) {
                $0 + "\nlet zz = CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: [CloudKitReplyRecords.stopRecordID])" }),
            ("the stop's name spelled outside its ID", Self.mutate(sources, "CloudKitMessageSender.swift") {
                $0 + "\nlet zz = ReplyWire.remoteStopName" }),
            ("the stop's type named by the Mac", Self.mutate(sources, reply) { $0 + "\nlet zz = ReplyWire.RecordType.remoteStop" }),
            ("the fact cleared before the flag", Self.mutate(sources, Self.gateFile) {
                $0.replacingOccurrences(of: "guard stopped, generation == expected, clearFlag() else { return false }\n        stopped = false",
                                        with: "stopped = false\n        guard generation == expected, clearFlag() else { return false }") }),
            ("the clearing reads no generation", Self.mutate(sources, Self.gateFile) {
                $0.replacingOccurrences(of: "guard stopped, generation == expected, clearFlag()", with: "guard stopped, clearFlag()") }),
            ("the read begun before the deletion's result", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "        guard stopGate.isStopped else { return rearmEnded(.rearmNotCleared) }\n",
                                        with: "        guard stopGate.isStopped else { return rearmEnded(.rearmNotCleared) }\n        readStop { _ in }\n") }),
            ("going on after a failed deletion", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "guard gone else { return rearmEnded(.rearmNotDeleted) }", with: "") }),
            ("going on after unreached", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "guard presence == .absent else", with: "guard presence != .stopped else") }),
            ("the switch written before the read", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "        let generation = stopGate.currentGeneration\n",
                                        with: "        let generation = stopGate.currentGeneration\n        writeStored(true)\n") }),
            ("a late step not dropped", Self.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "    private func rearmRead(_ presence: StopPresence, number: Int, generation: Int) {\n        guard number == rearms, state.rearming else { return }\n",
                                        with: "    private func rearmRead(_ presence: StopPresence, number: Int, generation: Int) {\n") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.deletionFailures(mutant).isEmpty || !Self.wiringFailures(mutant).isEmpty, "canary '\(name)' must fail a lock")
        }
    }
}
