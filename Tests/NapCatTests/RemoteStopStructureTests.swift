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
///    by the record store's two stop judgments alone; the toggle's kill on
///    a stop is reached by that act alone.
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
    static let handlerBody = "lock.lock() let kept: Bool = persist() stopped = true let action = act lock.unlock() "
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
                                            allowed: ["self.stopped = stopped": 1, "stopped = true": 1],
                                            rule: "the fact is set at construction and by the handler alone")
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
                $0.replacingOccurrences(of: "        stopped = true\n        let action = act", with: "        stopped = kept\n        let action = act") }),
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
        ],
    ]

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
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.flagFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        #expect(Self.flagFailures(Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet remoteControlStoppedNote = 0" }).isEmpty,
                "over-match control: a name that only contains the key's")
    }

    // MARK: - 3. One gate, one act, two judgments

    static let gateConstruction = "RemoteStopGate(stopped: storedFlag(.standard, domain: domain), persist: { persistStop(.standard, domain: domain) })"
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
                                                         "if read.presence == .stopped { stop.stopFound() }": 1]],
         "the handler runs where the record store judges a stop found, alone"),
    ]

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
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.wiringFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
    }
}
