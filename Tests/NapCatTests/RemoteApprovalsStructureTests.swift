// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import Testing

/// F4 slice S2: structure locks the behaviour tests cannot prove by example.
/// (The armed-gated lock — the host and the probe only behind the toggle,
/// fail-dark — lives with the S1 locks it replaced, in
/// ApprovalChannelStructureTests.)
struct RemoteApprovalsStructureTests {
    typealias Sources = ApprovalChannelStructureTests.Sources

    // MARK: - The toggle's policy is pure by construction

    static let policyFile = "RemoteApprovalsPolicy.swift"
    /// I/O, clocks, logging and the feature's effectful types: the policy
    /// only ever returns effects for the controller to perform.
    static let bannedTokens = ["UserDefaults", "FileManager", "Logger", "os_log", "DispatchQueue", "DispatchSource",
                               "Date(", "clock_gettime", "Timer", "URLSession", "Process(", "ApprovalSeamHost",
                               "SeamListener", "ChannelPolicyProbe", "NSApp", "print("]

    static func purityFailures(_ source: String) -> [String] {
        let code = LidGuardStructureTests.codeOnly(source)
        var failures = bannedTokens.filter { code.contains($0) }.map { "'\($0)' in \(policyFile) — the policy stays I/O-free" }
        for line in code.split(separator: "\n") {
            let words = line.trimmingCharacters(in: .whitespaces).split(separator: " ")
            guard let index = words.firstIndex(of: "import"), words[..<index].allSatisfy({ $0.hasPrefix("@") }) else { continue }
            if words.joined(separator: " ") != "import NapCatWire" {
                failures.append("'\(line)' — the only import allowed in \(policyFile) is NapCatWire (for the finding)")
            }
        }
        return failures
    }

    @Test func thePolicyIsPure() throws {
        let source = try String(contentsOf: LidGuardStructureTests.sourcesDir().appendingPathComponent(Self.policyFile),
                                encoding: .utf8)
        #expect(source.contains("struct RemoteApprovalsState"), "vacuity: the file is the policy")
        #expect(Self.purityFailures(source).isEmpty, "\(Self.purityFailures(source))")
        for planted in ["import Foundation", "let d = UserDefaults.standard", "let q = DispatchQueue(label: \"x\")",
                        "let h = ApprovalSeamHost(socketPath: p)", "let f = ChannelPolicyProbe.probe()"] {
            #expect(!Self.purityFailures(source + "\n" + planted).isEmpty, "canary '\(planted)' was NOT caught")
        }
        #expect(Self.purityFailures(source + "\n// UserDefaults in a comment is fine").isEmpty)
    }

    // MARK: - The panel row and its switch

    /// The row sits in the Alerts card directly under Session alerts, gated
    /// on the model's one visibility flag, in the alert rows' shape: the
    /// switch, then its caption (non-nominal only). The switch is rendered
    /// once, renders the OBSERVED phase, and only forwards to the model, which
    /// only forwards to the controller.
    static func panelFailures(layout: String, views: String, model: String) -> [String] {
        func flat(_ text: some StringProtocol) -> String { MenuPanelStructureTests.flat(text) }
        var failures: [String] = []
        guard let alerts = MenuPanelStructureTests.cardBlocks(in: layout).last else { return ["no Alerts card"] }
        let card = flat(layout[alerts])
        let row = "if model.remoteApprovalsVisible { PanelFeature { "
            + "PanelRow(symbol: PanelSymbol.remoteApprovals, title: \"Remote approvals\") { "
            + "RemoteApprovalsToggle(model: model) } indentedCaption(model.remoteApprovalsPanelStatus) } }"
        if let session = card.range(of: "indentedCaption(model.finishAlertStatus)"), let mine = card.range(of: row) {
            if session.upperBound > mine.lowerBound || card[session.upperBound..<mine.lowerBound].contains("PanelRow(") {
                failures.append("the Remote approvals row must sit directly under Session alerts")
            }
        } else {
            failures.append("the Alerts card must hold the gated Remote approvals row, in the alert rows' shape")
        }
        if MenuPanelStructureTests.occurrences(of: "RemoteApprovalsToggle(model: model)", in: views) != 1 {
            failures.append("the switch must render exactly once")
        }
        let toggle = flat(MenuPanelStructureTests.structChunk("RemoteApprovalsToggle", in: views) ?? "")
        for token in ["get: { model.remoteApprovalsEnabled }", "set: { model.setRemoteApprovalsEnabled($0) }",
                      ".toggleStyle(.switch)", ".accessibilityLabel(MenuStateModel.remoteApprovalsAccessibilityLabel)"]
        where !toggle.contains(token) {
            failures.append("the switch lost '\(token)'")
        }
        for token in ["cancelTracking", "request", "remoteApprovals?.", ".animation(", "withAnimation"] where toggle.contains(token) {
            failures.append("'\(token)' in the switch — it only forwards to the model, and does not animate")
        }
        let modelFlat = flat(model)
        if !modelFlat.contains("func setRemoteApprovalsEnabled(_ enabled: Bool) { remoteApprovals?.setEnabled(enabled) refresh() }") {
            failures.append("the model's action must only forward to the controller, then refresh")
        }
        if !modelFlat.contains("var remoteApprovalsEnabled: Bool { remoteApprovalsPhase != .off }") {
            failures.append("the switch must render the observed phase")
        }
        return failures
    }

    @Test func theRowSitsUnderSessionAlertsAndOnlyForwards() throws {
        let layout = try MenuPanelStructureTests.layoutBody()
        let views = try MenuPanelStructureTests.allViewCode()
        let model = try MenuPanelStructureTests.code("MenuStateModel.swift")
        #expect(Self.panelFailures(layout: layout, views: views, model: model).isEmpty,
                "\(Self.panelFailures(layout: layout, views: views, model: model))")
        let mutants: [(String, String, String, String)] = [
            ("ungated", layout.replacingOccurrences(of: "if model.remoteApprovalsVisible {", with: "if true {"), views, model),
            ("no caption", layout.replacingOccurrences(of: "indentedCaption(model.remoteApprovalsPanelStatus)", with: ""), views, model),
            ("the Settings words in the panel",
             layout.replacingOccurrences(of: "model.remoteApprovalsPanelStatus", with: "model.remoteApprovalsStatus"), views, model),
            ("rendered twice", layout, views + "\nlet t = RemoteApprovalsToggle(model: model)", model),
            ("bound to the stored intent", layout,
             views.replacingOccurrences(of: "get: { model.remoteApprovalsEnabled }", with: "get: { storedIntent }"), model),
            ("closes the menu", layout,
             views.replacingOccurrences(of: "set: { model.setRemoteApprovalsEnabled($0) }",
                                        with: "set: { model.setRemoteApprovalsEnabled($0); menu.cancelTracking() }"), model),
            ("the model acts itself", layout, views,
             model.replacingOccurrences(of: "remoteApprovals?.setEnabled(enabled)", with: "remoteApprovals?.shutdown()")),
            ("the switch reads the store", layout, views,
             model.replacingOccurrences(of: "remoteApprovalsPhase != .off }", with: "storedToggle }")),
        ]
        for (name, layout, views, model) in mutants {
            #expect(!Self.panelFailures(layout: layout, views: views, model: model).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - The secrets fail closed

    /// The production host gets the lid guard's fail-closed answer (nil while
    /// the topic could not be read), and the intake folds a nil right on the
    /// gate's answer — before the lifecycle opens: every keep passes with the
    /// gate's own code, a forward is kept with the floor's code, and the
    /// intake writes no family code of its own.
    static func secretsFailures(intake: String, toggle: String) -> [String] {
        func flat(_ text: String) -> String { MenuPanelStructureTests.flat(text) }
        var failures: [String] = []
        // #299: the same call, now also handing the record path its live
        // database's factory (one argument more, the secrets unchanged).
        // #303: and the lifetime in force, read from its cell (one argument
        // more, between the secrets and the database). #308: and the app's
        // one slot and the latch's read, between the lifetime and the
        // database. #312: and the remembered list, between the gate and the
        // database. #316: and the record path's one fact, between the gate
        // and the remembered list (one argument more, the secrets unchanged).
        // Stop remote control: and the stop gate, after the remembered list
        // (one argument more, the secrets unchanged).
        if !flat(toggle).contains("makeHost: { Self.failDarkHost(socketPath: $0, secrets: { @Sendable in lidGuard.approvalSecrets }, "
                                  + "promptLifetime: { @Sendable in lifetime.currentSeconds }, "
                                  + "keys: keys, toggleOn: { @Sendable in latch.isLatchedOn }, recordPath: recordPath, remembered: remembered, "
                                  + "stop: stop, database: { CloudKitMessageSender.makeLiveApprovalsDatabase() }) }") {
            failures.append("the production host must look for the lid guard's fail-closed secrets")
        }
        // #344: the gate's one call also hands back its copy (one argument
        // more, the secrets and the fold unchanged).
        let fold = "let known = secrets() let classification = ApprovalGate.classify(toolName: request.toolName, "
            + "inputPreview: request.inputPreview, copy: &copy, topic: Self.floorTopic(known), policy: .listedOnly)"
            + ".failingClosed(secretsKnown: known != nil)"
        if !flat(intake).contains(fold) {
            failures.append("the intake must fold unknown secrets right on the gate's own answer")
        }
        if MenuPanelStructureTests.occurrences(of: "secrets()", in: intake) != 1 {
            failures.append("the secrets are read once per prompt, in one place")
        }
        if !flat(intake).contains("secretsKnown || forwardedTool == nil ? self : .suppress(.floorUnreadable(.topic))") {
            failures.append("unknown secrets must keep a forward with the floor's code, and every keep with the gate's")
        }
        if intake.contains(".forbidden(") || intake.contains("secretAccess") {
            failures.append("the intake writes no family code of its own: a kept prompt carries the gate's code")
        }
        return failures
    }

    @Test func theSecretsFailClosed() throws {
        let intake = try MenuPanelStructureTests.code("ApprovalIntake.swift")
        let toggle = try MenuPanelStructureTests.code("RemoteApprovalsController.swift")
        #expect(Self.secretsFailures(intake: intake, toggle: toggle).isEmpty, "\(Self.secretsFailures(intake: intake, toggle: toggle))")
        let held = "secretsKnown || forwardedTool == nil ? self : .suppress(.floorUnreadable(.topic))"
        #expect(MenuPanelStructureTests.occurrences(of: held, in: intake) == 1, "vacuity: the fold's body is in the intake once")
        let mutants: [(String, String, String)] = [
            ("the stored topic, unreadable read as none", intake, toggle.replacingOccurrences(
                of: "lidGuard.approvalSecrets", with: "[lidGuard.storedTopic]")),
            ("the fold dropped", intake.replacingOccurrences(of: ".failingClosed(secretsKnown: known != nil)", with: ""), toggle),
            ("unknown read as none", intake.replacingOccurrences(of: held, with: "self"), toggle),
            // #265: the fold as it was, every prompt rewritten to a family
            // code of the intake's own; every keep rewritten to the floor's
            // code; and a family code written elsewhere in the intake.
            ("the old rewrite restored", intake.replacingOccurrences(
                of: held, with: "secretsKnown ? self : .suppress(.forbidden(.secretAccess))"), toggle),
            ("every keep rewritten", intake.replacingOccurrences(
                of: held, with: "secretsKnown ? self : .suppress(.floorUnreadable(.topic))"), toggle),
            ("a family code elsewhere", intake + "\nlet zzKept = ApprovalClassification.suppress(.forbidden(.privilegeEscalation))", toggle),
            // #253: the gate's call as it was before the floor and the
            // policy (the alert topic as a list of secrets, no set).
            ("the gate's call as it was", intake.replacingOccurrences(
                of: "topic: Self.floorTopic(known), policy: .listedOnly).failingClosed(", with: "secrets: known ?? []).failingClosed("), toggle),
        ]
        for (name, intake, toggle) in mutants {
            #expect(!Self.secretsFailures(intake: intake, toggle: toggle).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - The probe checks a document before it reads it

    /// The probe's one read: opened non-blocking, a REGULAR file whose size
    /// is within the cap — all checked on the open file before the first
    /// byte is read — and no whole-file read API anywhere in the probe.
    static func probeReadFailures(_ probe: String) -> [String] {
        var failures: [String] = []
        for token in ["contents(atPath", "Data(contentsOf", "String(contentsOf", "FileHandle", "NSData"]
        where probe.contains(token) {
            failures.append("'\(token)' in the probe — it reads whole files before any size check")
        }
        guard let start = probe.range(of: "static func read(_ path: String) -> String? {") else {
            return failures + ["the probe's read moved (lint would be vacuous)"]
        }
        let body = probe[start.upperBound...]
        if !body.contains("open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)") {
            failures.append("the probe must open non-blocking, so nothing at the path can make it wait")
        }
        guard let firstRead = body.range(of: "Darwin.read(") else { return failures + ["the probe never reads"] }
        for check in ["fstat(descriptor, &info) == 0", "info.st_mode & S_IFMT == S_IFREG", "info.st_size <= maxDocumentBytes"] {
            guard let at = body.range(of: check), at.upperBound < firstRead.lowerBound else {
                failures.append("'\(check)' must come before the first read")
                continue
            }
        }
        return failures
    }

    @Test func theProbeChecksADocumentBeforeReadingIt() throws {
        let probe = try MenuPanelStructureTests.code("ChannelPolicyProbe.swift")
        #expect(Self.probeReadFailures(probe).isEmpty, "\(Self.probeReadFailures(probe))")
        let mutants: [(String, String)] = [
            ("a whole-file read", probe + "\nlet d = FileManager.default.contents(atPath: p)"),
            ("blocking open", probe.replacingOccurrences(of: "O_RDONLY | O_NONBLOCK | O_CLOEXEC", with: "O_RDONLY | O_CLOEXEC")),
            ("no type check", probe.replacingOccurrences(of: "info.st_mode & S_IFMT == S_IFREG", with: "true")),
            ("size checked after reading", probe.replacingOccurrences(of: "info.st_size <= maxDocumentBytes", with: "true")
                .replacingOccurrences(of: "guard bytes.count <= maxDocumentBytes", with: "guard info.st_size <= maxDocumentBytes")),
        ]
        for (name, mutant) in mutants {
            #expect(!Self.probeReadFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
    }

    // MARK: - The host's lifetime

    /// Nothing the host hands out holds it (`[weak self]` only), the calls
    /// that wait on its queue refuse to run ON it (a deadlock otherwise), a
    /// host released without `stop()` cancels its timers, and a listener
    /// released while listening stops. AMENDED (#308): the decision poll is
    /// cancelled by `stop()` and by the release too, and the poll's accessor
    /// waits on the queue only from off it. AMENDED (#312): and so is the
    /// deletion timer, and its accessor.
    static func lifetimeFailures(host: String, toggle: String, seam: String) -> [String] {
        func flat(_ text: String) -> String { MenuPanelStructureTests.flat(text) }
        var failures: [String] = []
        for (name, text) in [("ApprovalSeamHost.swift", host), ("RemoteApprovalsController.swift", toggle)]
        where text.contains("unowned") {
            failures.append("'unowned' in \(name) — a closure that outlives the host would crash")
        }
        for function in ["func start() -> Bool {", "func stop() {", "func withIntake<Result>(_ body: (ApprovalIntake) -> Result) -> Result? {",
                         "var isPollingDecisions: Bool {", "var isWithdrawalTimerScheduled: Bool {"] {
            if !flat(host).contains(function + " dispatchPrecondition(condition: .notOnQueue(queue))") {
                failures.append("'\(function)' must refuse to run on the host's own queue")
            }
        }
        if !flat(host).contains("deinit { for timer in idleTimers.values { timer.cancel() } decisionPoll?.cancel() withdrawalTimer?.cancel() }") {
            failures.append("a released host must cancel its timers")
        }
        if !flat(host).contains("idleTimers.removeAll() decisionPoll?.cancel() decisionPoll = nil withdrawalTimer?.cancel() withdrawalTimer = nil "
                                + "listener.stop() }") {
            failures.append("the kill switch must stop the decision poll and the deletion timer")
        }
        if !flat(seam).contains("public var isListening: Bool { source != nil } deinit { stop() }") {
            failures.append("a released listener must stop")
        }
        return failures
    }

    @Test func theHostLeavesNothingBehind() throws {
        let host = try MenuPanelStructureTests.code("ApprovalSeamHost.swift")
        let toggle = try MenuPanelStructureTests.code("RemoteApprovalsController.swift")
        let seam = LidGuardStructureTests.codeOnly(try String(
            contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent("Sources/NapCatSeam/SeamSocket.swift"),
            encoding: .utf8))
        #expect(Self.lifetimeFailures(host: host, toggle: toggle, seam: seam).isEmpty,
                "\(Self.lifetimeFailures(host: host, toggle: toggle, seam: seam))")
        let mutants: [(String, String, String, String)] = [
            ("an unowned capture", host.replacingOccurrences(of: "{ [weak self] in self?.accept($0) }",
                                                             with: "{ [unowned self] in accept($0) }"), toggle, seam),
            ("start on its own queue", host.replacingOccurrences(of: "func start() -> Bool {\n        dispatchPrecondition(condition: .notOnQueue(queue))",
                                                                 with: "func start() -> Bool {"), toggle, seam),
            ("timers outlive the host", host.replacingOccurrences(
                of: "        for timer in idleTimers.values { timer.cancel() }\n        decisionPoll?.cancel()\n        withdrawalTimer?.cancel()\n    }",
                with: "        decisionPoll?.cancel()\n        withdrawalTimer?.cancel()\n    }"), toggle, seam),
            ("a listener left listening", host, toggle, seam.replacingOccurrences(of: "deinit {\n        stop()\n    }",
                                                                                 with: "deinit {}")),
            // #308: the decision poll.
            ("the poll outlives the host", host.replacingOccurrences(
                of: "        decisionPoll?.cancel()\n        withdrawalTimer?.cancel()\n    }\n",
                with: "        withdrawalTimer?.cancel()\n    }\n"), toggle, seam),
            ("the poll outlives the kill switch", host.replacingOccurrences(
                of: "            decisionPoll?.cancel()\n            decisionPoll = nil\n            withdrawalTimer?.cancel()",
                with: "            withdrawalTimer?.cancel()"), toggle, seam),
            // #312: the deletion timer.
            ("the withdrawal timer outlives the host", host.replacingOccurrences(
                of: "        withdrawalTimer?.cancel()\n    }\n", with: "    }\n"), toggle, seam),
            ("the withdrawal timer outlives the kill switch", host.replacingOccurrences(
                of: "            withdrawalTimer?.cancel()\n            withdrawalTimer = nil\n            listener.stop()",
                with: "            listener.stop()"), toggle, seam),
            ("its accessor on its own queue", host.replacingOccurrences(
                of: "var isWithdrawalTimerScheduled: Bool {\n        dispatchPrecondition(condition: .notOnQueue(queue))\n",
                with: "var isWithdrawalTimerScheduled: Bool {\n"), toggle, seam),
            ("the poll read on its own queue", host.replacingOccurrences(
                of: "var isPollingDecisions: Bool {\n        dispatchPrecondition(condition: .notOnQueue(queue))\n",
                with: "var isPollingDecisions: Bool {\n"), toggle, seam),
        ]
        for (name, mutantHost, mutantToggle, mutantSeam) in mutants {
            #expect(mutantHost != host || mutantToggle != toggle || mutantSeam != seam, "canary '\(name)' did not apply")
            #expect(!Self.lifetimeFailures(host: mutantHost, toggle: mutantToggle, seam: mutantSeam).isEmpty, "canary '\(name)' passed the lock")
        }
    }

    // MARK: - The toggle's latch (#213)

    /// The latch, whole: one Bool under one lock, off at construction, one
    /// read and one main-actor write.
    static let latchHead: String = "final class RemoteApprovalsLatch: Sendable {"
    static let latchBody: String = "private let latched = OSAllocatedUnfairLock(initialState: false)"
        + " var isLatchedOn: Bool { latched.withLock { $0 } }"
        + " @MainActor func setLatched(_ on: Bool) { latched.withLock { $0 = on } }"
    /// The toggle's `run`, whole: the new state, the latch written from it,
    /// then the effects, then the change handler. AMENDED (stop remote
    /// control, deliberate): a stop the gate holds and the state has not
    /// run yet is applied first, in the same run. AMENDED (the Replies
    /// switch, deliberate): once no re-arm is out, who asked for one is
    /// forgotten, before any effect.
    static let runHead: String = "private func run(_ event: RemoteApprovalsEvent) {"
    static let runBody: String = "let before = state"
        + " var effects: [RemoteApprovalsEffect] = stopGate.isStopped && !state.stopped ? state.apply(.remoteStop) : []"
        + " effects += state.apply(event)"
        + " if !state.rearming { askers = [] }"
        + " latch.setLatched(state.phase == .listening)"
        + " for effect in effects { perform(effect) } if state != before { changeHandler?() }"
    /// `setEnabled`, whole: the owner's off applied, then written; the
    /// owner's on written, read back and applied with its read-back, and a
    /// vetoed on written back off. AMENDED (stop remote control,
    /// deliberate): with a stop in force, the owner's on writes nothing and
    /// is applied as it is (the state asks for the re-arm). AMENDED (the
    /// Replies switch, deliberate): the owner's on is noted as this
    /// switch's, for the re-arm it may ask for.
    static let setEnabledHead: String = "func setEnabled(_ enabled: Bool) {"
    static let setEnabledBody: String = "guard enabled else { run(.ownerOff) writeStored(false) return }"
        + " askers.insert(.approvals)"
        + " guard !stopGate.isStopped else { return run(.ownerOn(readStored())) }"
        + " writeStored(true) let readBack = readStored() run(.ownerOn(readBack)) if !readBack { writeStored(false) }"

    static let latchInitLine: String =
        "init(socketPath: String, latch: RemoteApprovalsLatch, readStored: @escaping () -> Bool,"
    static let latchWriteLine: String = "latch.setLatched(state.phase == .listening)"
    /// #308: the production factory's one construction, bound to a local,
    /// and its one gate closure: the latch's read, handed to the wiring.
    static let latchConstruction: String = "let latch = RemoteApprovalsLatch()"
    static let latchGate: String = "toggleOn: { @Sendable in latch.isLatchedOn },"
    /// Where the four targets name the latch: its type at its declaration,
    /// the toggle's member, the init's parameter and its one construction
    /// (the production factory's argument); its write at its declaration and
    /// `run`'s one call; its read at its declaration alone; the toggle's
    /// member where it is kept and written; and the owner's two events at
    /// their declarations, the state machine's two cases, and `setEnabled`.
    /// AMENDED (#308, deliberate): the production factory binds its one
    /// construction to a local, hands that to the toggle, and reads it at
    /// one more site, the gate closure it hands the host's wiring — the
    /// latch's read, never the latch.
    static let latchSites: [(pattern: String, allowed: [String: [String: Int]], rule: String)] = [
        (#"\bRemoteApprovalsLatch\b"#, [ApprovalChannelStructureTests.toggleFile: [
            latchHead: 1, "private let latch: RemoteApprovalsLatch": 1, latchInitLine: 1, latchConstruction: 1]],
         "the latch is declared once, kept by the toggle, and built once, by its production factory"),
        (#"\bsetLatched\b"#, [ApprovalChannelStructureTests.toggleFile: [
            "@MainActor func setLatched(_ on: Bool) {": 1, latchWriteLine: 1]],
         "the latch is written at one site, in the toggle's run"),
        (#"\bisLatchedOn\b"#, [ApprovalChannelStructureTests.toggleFile: [
            "var isLatchedOn: Bool { latched.withLock { $0 } }": 1, latchGate: 1]],
         "the latch's read is at its declaration and the production factory's one gate closure alone"),
        (#"\blatch\b"#, [ApprovalChannelStructureTests.toggleFile: [
            "private let latch: RemoteApprovalsLatch": 1, latchInitLine: 1, "self.latch = latch": 2,
            latchConstruction: 1, "latch: latch,": 2, latchGate: 1, latchWriteLine: 1]],
         "the toggle keeps its latch and hands it to nothing; the host's wiring is handed its read alone"),
        (#"\bowner(?:Off|On)\b"#, [
            "RemoteApprovalsPolicy.swift": ["case ownerOff": 1, "case ownerOn(Bool)": 1, "case (.ownerOff, _):": 1,
                                            "case (.ownerOn(let readBack), _):": 1,
                                            "case (.ownerOn, _) where stopped:": 1, "return apply(.ownerOn(readBack))": 1],
            // AMENDED (the Replies switch, deliberate): and its one on, a
            // `false`, with a stop in force, and its off's dropping of a
            // re-arm that is out, each in a member pinned whole.
            ApprovalChannelStructureTests.toggleFile: ["run(.ownerOff)": 2, "run(.ownerOn(readBack))": 1, "run(.ownerOn(false))": 1,
                                                       "guard !stopGate.isStopped else { return run(.ownerOn(readStored())) }": 1]],
         "the owner's two events are the owner's switch's alone (AMENDED, stop remote control: with a stop in force, its on asks "
             + "for the re-arm, whose confirmed outcome is that on)"),
    ]

    static func latchFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        let toggle: String = ApprovalChannelStructureTests.text(ApprovalChannelStructureTests.toggleFile, in: sources)
        let pinned: [(head: String, body: String, what: String)] = [
            (latchHead, latchBody, "the latch is one Bool under one lock, off at first, with one read and one main-actor write"),
            (runHead, runBody, "run writes the latch from the new state, before any effect, and only there"),
            (setEnabledHead, setEnabledBody, "the owner's off is applied before it is written, and the owner's on carries its read-back"),
        ]
        for (head, body, what) in pinned {
            let found: String? = PhoneTransportStructureTests.body(after: head, in: toggle).map { MenuPanelStructureTests.flat($0) }
            if found != body { failures.append("\(what) — exactly as pinned") }
        }
        for (pattern, allowed, rule) in latchSites {
            failures += PairingStructureTests.appSiteFailures(pattern, in: sources, allowed: allowed, rule: rule)
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theLatchIsWrittenOnceAndReadAtItsDeclarationAndOneGate() throws {
        let sources = try ApprovalChannelStructureTests.pathSources()
        #expect(Self.latchFailures(sources).isEmpty, "\(Self.latchFailures(sources))")
        let toggle: String = ApprovalChannelStructureTests.toggleFile
        let model: String = "MenuStateModel.swift"
        let mutants: [(String, Sources)] = [
            ("the write after the effects", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "        latch.setLatched(state.phase == .listening)\n        for effect in effects {\n"
                                            + "            perform(effect)\n        }\n",
                                        with: "        for effect in effects {\n            perform(effect)\n        }\n"
                                            + "        latch.setLatched(state.phase == .listening)\n") }),
            ("a second write", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "        let started = host.start()\n",
                                        with: "        let started = host.start()\n        latch.setLatched(started)\n") }),
            ("the write from the switch, not the listen", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.latchWriteLine, with: "latch.setLatched(state.enabled)") }),
            ("on at construction", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "OSAllocatedUnfairLock(initialState: false)", with: "OSAllocatedUnfairLock(initialState: true)") }),
            // AMENDED (#316): re-anchored on the arming check's call.
            ("a read in the production call's armed", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "armed: armingCheck(toggleOn: toggleOn, recordPath: recordPath, keys: keys),",
                                        with: "armed: { latch.isLatchedOn },") }),
            ("a read in the host", Self.mutate(sources, ApprovalChannelStructureTests.hostFile) {
                $0 + "\nfunc zz(_ l: RemoteApprovalsLatch) -> Bool { l.isLatchedOn }" }),
            ("a read in the intake", Self.mutate(sources, ApprovalChannelStructureTests.intakeFile) {
                $0 + "\nextension ApprovalIntake { func zz(_ l: RemoteApprovalsLatch) -> Bool { l.isLatchedOn } }" }),
            ("a read in the model", Self.mutate(sources, model) { $0 + "\nlet zz: Bool = zzLatch.isLatchedOn" }),
            ("a read in the toggle", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController { var zz: Bool { latch.isLatchedOn } }" }),
            ("a second construction", Self.mutate(sources, model) { $0 + "\nlet zz = RemoteApprovalsLatch()" }),
            ("a second construction, init-spelled", Self.mutate(sources, toggle) { $0 + "\nlet zz = RemoteApprovalsLatch.init()" }),
            ("the latch handed to the fail-dark factory", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "makeHost: { Self.failDarkHost(socketPath: $0, ",
                                        with: "makeHost: { [latch] in Self.failDarkHost(socketPath: $0, latch: latch, ") }),
            ("the latch handed out", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController { func zz(_ f: (RemoteApprovalsLatch) -> Void) { f(latch) } }" }),
            // #308: the gate is the production factory's one read.
            ("a second read in the production factory", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.latchGate, with: Self.latchGate + "\n            toggleOn: { @Sendable in latch.isLatchedOn },") }),
            ("the read handed as armed", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.latchGate, with: "armed: { @Sendable in latch.isLatchedOn },") }),
            ("the latch object handed to the wiring", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.latchGate, with: "toggleOn: latch,") }),
            ("the latch built a second time for the gate", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.latchGate, with: "toggleOn: { @Sendable in RemoteApprovalsLatch().isLatchedOn },") }),
            ("the off written before it is applied", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "            run(.ownerOff)\n            writeStored(false)\n",
                                        with: "            writeStored(false)\n            run(.ownerOff)\n") }),
            ("the owner's off sent as a stored off", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "run(.ownerOff)", with: "run(.toggle(false))") }),
            ("the owner's on sent as a stored read", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "run(.ownerOn(readBack))", with: "run(.toggle(readBack))") }),
            ("a stored read sent as the owner's on", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "run(.toggle(readStored()))", with: "run(.ownerOn(readStored()))") }),
            ("the owner's off sent from the model", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ s: inout RemoteApprovalsState) { _ = s.apply(.ownerOff) }" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.latchFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Vacuity: the pinned texts are where the lock reads them.
        let text: String = ApprovalChannelStructureTests.text(toggle, in: sources)
        #expect(text.contains(Self.latchHead) && text.contains(Self.runHead) && text.contains(Self.setEnabledHead),
                "vacuity: the latch, run and setEnabled are in the toggle's file")
        // Over-match controls: names that only contain the pinned words, and
        // comments naming the type, its read and its write.
        let words: Sources = Self.mutate(sources, model) {
            $0 + "\nlet remoteApprovalsLatchCount = 1, isLatchedOnce = 2, setLatchedNot = 3, latches = 4, ownerOffset = 5"
                + LidGuardStructureTests.codeOnly("\n// RemoteApprovalsLatch().isLatchedOn, latch.setLatched(true), .ownerOff")
        }
        #expect(words.map { $0.text } != sources.map { $0.text } && Self.latchFailures(words).isEmpty,
                "over-match: \(Self.latchFailures(words))")
    }

    // MARK: - The toggle's state, changed by run alone

    /// `run(_:)` is the state's one mutator: in the toggle's file (the one
    /// file that can write it) every line that names the state is pinned —
    /// its declaration, `run`'s four lines and today's readers — and so is
    /// every line that names `run`: its declaration and today's seven
    /// events. A new line naming either (another apply, an assignment, an
    /// inout or key-path write, another event sent from another member)
    /// fails.
    static let stateSites: [String: Int] = [
        "private(set) var state = RemoteApprovalsState()": 1,
        "let before = state": 1, latchWriteLine: 1,
        // AMENDED (stop remote control, deliberate): run applies a stop the
        // gate holds first; the toggle reads the stop's three facts for the
        // menu, and the re-arm reads whether it is still out.
        "var effects: [RemoteApprovalsEffect] = stopGate.isStopped && !state.stopped ? state.apply(.remoteStop) : []": 2,
        "effects += state.apply(event)": 1,
        // AMENDED (the Replies switch, deliberate): the re-arm shows under
        // the switch that asked, who asked is forgotten once none is out,
        // and the Replies switch's off reads whether one is out.
        "var stopped: Bool { state.stopped }": 1, "var rearming: Bool { state.rearming && askers.contains(.approvals) }": 1,
        "var rearmingReplies: Bool { state.rearming && askers.contains(.replies) }": 1,
        "if !state.rearming { askers = [] }": 1, "didSet { if state.rearming, askers != oldValue { changeHandler?() } }": 1,
        "guard state.rearming else { return }": 1,
        "var rearmFailed: Bool { state.rearmFailed }": 1, "guard number == rearms, state.rearming else { return }": 2,
        "if !readBack || state.stopped { writeStored(false) }": 1,
        "if state != before { changeHandler?() }": 1,
        "var phase: RemoteApprovalsPhase { state.phase }": 1, "var enabled: Bool { state.enabled }": 1,
        "var finding: ChannelPolicyFinding? { state.finding }": 1,
        "guard state.phase == .listening, let host else { return .none }": 1, "guard state.enabled else { return }": 1,
    ]
    static let runSites: [String: Int] = [
        runHead: 1, "run(.toggle(readStored()))": 1, "run(.refresh)": 1, "run(.ownerOff)": 2, "run(.ownerOn(readBack))": 1,
        // AMENDED (the Replies switch, deliberate): its on with a stop in
        // force, and (above) its off while a re-arm is out.
        "run(.ownerOn(false))": 1,
        "run(.shutdown)": 1, "run(.probed(probe()))": 1, "run(.listened(started))": 1,
        // AMENDED (stop remote control, deliberate): the owner's on with a
        // stop in force, the gate's act, and the re-arm's two outcomes.
        "guard !stopGate.isStopped else { return run(.ownerOn(readStored())) }": 1, "run(.remoteStop)": 1,
        "run(.rearmed(readBack))": 1, "run(.rearmFailed)": 1,
    ]
    /// The members that hold `run`'s other events, whole, each declared
    /// once in the toggle's file (`setEnabled`, the owner's two, is pinned
    /// whole with the latch): so each pinned event is sent from the member
    /// it is pinned in, and an event moved into a new member fails.
    static let runMembers: [(head: String, body: String)] = [
        ("func reconcile() {", "applyStoredPromptLifetime() run(.toggle(readStored()))"),
        ("func refresh() {", "reconcile() run(.refresh)"),
        ("func shutdown() {", "run(.shutdown)"),
        ("private func perform(_ effect: RemoteApprovalsEffect) {", "switch effect { case .startListening: listen()"
            + " case .stopListening: host?.stop() audit(.stopped) case .probe: run(.probed(probe())) case .rearm: rearm() }"),
        // AMENDED (the Replies switch, deliberate): the stop's one act ends
        // Replies too; the two members its switch reaches the re-arm by.
        ("func remoteStopFound() {", "run(.remoteStop) replies?.remoteStopArrived()"),
        ("func rearmForReplies() {", "guard stopGate.isStopped else { return } askers.insert(.replies) run(.ownerOn(false))"),
        ("func dropRearm() {", "guard state.rearming else { return } run(.ownerOff)"),
        ("private func listen() {", "guard state.enabled else { return } let host = self.host ?? makeHost(socketPath)"
            + " self.host = host let started = host.start() audit(started ? .listening : .listenFailed) run(.listened(started))"),
    ]

    static func stateWriterFailures(_ sources: Sources) -> [String] {
        let toggle: Sources = sources.filter { $0.name == ApprovalChannelStructureTests.toggleFile }
        var failures: [String] = []
        failures += PairingStructureTests.appSiteFailures(#"\bstate\b"#, in: toggle, allowed: [toggleFile: stateSites],
                                                          rule: "the toggle's state is changed by run alone and read at today's sites")
        failures += PairingStructureTests.appSiteFailures(#"\brun\b"#, in: toggle, allowed: [toggleFile: runSites],
                                                          rule: "run is declared once and called at today's sites alone")
        let text: String = ApprovalChannelStructureTests.text(toggleFile, in: toggle)
        for (head, body) in runMembers {
            let found: String? = PhoneTransportStructureTests.body(after: head, in: text).map { MenuPanelStructureTests.flat($0) }
            if ApprovalChannelStructureTests.count(head, in: text) != 1 || found != body {
                failures.append("'\(head)' sends its events from where they are pinned — declared once, exactly as pinned")
            }
        }
        if toggle.count != 1 {
            failures.append("the toggle's file moved — the state pin would be vacuous")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theStateIsChangedByRunAlone() throws {
        let sources = try ApprovalChannelStructureTests.pathSources()
        #expect(Self.stateWriterFailures(sources).isEmpty, "\(Self.stateWriterFailures(sources))")
        let toggle: String = ApprovalChannelStructureTests.toggleFile
        let member: (String) -> Sources = { line in
            Self.mutate(sources, toggle) { $0.replacingOccurrences(of: "    func shutdown() {\n",
                                                                   with: "    func zz() { " + line + " }\n\n    func shutdown() {\n") }
        }
        let mutants: [(String, Sources)] = [
            ("another apply in a member", member("_ = state.apply(.toggle(false))")),
            ("the state replaced in a member", member("state = RemoteApprovalsState()")),
            ("the state replaced through self", member("self.state = RemoteApprovalsState()")),
            ("the state written through a key path", member("self[keyPath: \\.state] = RemoteApprovalsState()")),
            ("the state handed inout", member("var zz = RemoteApprovalsState(); swap(&state, &zz)")),
            ("a listen outcome sent from another member", member("run(.listened(true))")),
            ("an event the toggle already sends, sent again", member("run(.refresh)")),
            ("another apply in run", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "        effects += state.apply(event)\n",
                                        with: "        effects += state.apply(event)\n        _ = state.apply(.refresh)\n") }),
            ("another apply in an extension in the toggle's file", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController { func zz() { _ = state.apply(.toggle(false)) } }" }),
            ("run taken as a value", member("let f = run; f(.listened(true))")),
            ("a backticked apply", member("_ = `state`.apply(.toggle(false))")),
            // Each event sent from the member it is pinned in.
            ("the stored read's event moved into a new member", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "        applyStoredPromptLifetime()\n        run(.toggle(readStored()))\n    }\n",
                                        with: "        applyStoredPromptLifetime()\n        zz(readStored)\n    }\n\n"
                                            + "    func zz(_ readStored: () -> Bool) {\n        run(.toggle(readStored()))\n    }\n") }),
            ("the listen outcome moved into a new member", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "        run(.listened(started))\n    }\n",
                                        with: "        zz(started)\n    }\n\n"
                                            + "    private func zz(_ started: Bool) {\n        run(.listened(started))\n    }\n") }),
            ("the refresh event moved into a new member", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "        reconcile()\n        run(.refresh)\n    }\n",
                                        with: "        reconcile()\n        zz()\n    }\n\n    func zz() {\n        run(.refresh)\n    }\n") }),
            ("the shutdown event moved into a new member", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "    func shutdown() {\n        run(.shutdown)\n    }\n",
                                        with: "    func shutdown() {\n        zz()\n    }\n\n    func zz() {\n        run(.shutdown)\n    }\n") }),
            ("the probe's event moved into a new member", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "        case .probe:\n            run(.probed(probe()))\n",
                                        with: "        case .probe:\n            zz()\n        }\n    }\n\n"
                                            + "    private func zz() {\n        do {\n            run(.probed(probe()))\n") }),
            ("a pinned member declared a second time in the file", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController {\n    struct ZZ {\n        func reconcile() {\n        }\n    }\n}" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.stateWriterFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Vacuity: today's sites are where the lock reads them.
        let text: String = ApprovalChannelStructureTests.text(toggle, in: sources)
        #expect(ApprovalRecordPathStructureTests.siteTally(#"\bstate\b"#, in: text) == Self.stateSites, "vacuity: the state's sites")
        #expect(ApprovalRecordPathStructureTests.siteTally(#"\brun\b"#, in: text) == Self.runSites, "vacuity: run's sites")
        for (head, _) in Self.runMembers {
            #expect(ApprovalChannelStructureTests.count(head, in: text) == 1, "vacuity: '\(head)' is in the toggle's file once")
        }
        // Over-match controls: names that only contain the pinned words, and
        // comments naming them.
        let words: Sources = Self.mutate(sources, toggle) {
            $0 + "\nlet stateCount = 1, zzState = 2, restate = 3, runner = 4, rerun = 5, runs = 6"
                + LidGuardStructureTests.codeOnly("\n// _ = state.apply(.toggle(false)), state = RemoteApprovalsState(), run(.listened(true))")
        }
        #expect(words.map { $0.text } != sources.map { $0.text } && Self.stateWriterFailures(words).isEmpty,
                "over-match: \(Self.stateWriterFailures(words))")
    }

    // MARK: - The prompt lifetime (#303)

    static let toggleFile: String = ApprovalChannelStructureTests.toggleFile
    static let keysFile: String = "DefaultsKeys.swift"

    /// The lifetime in force, whole: one Int under the lock, its first value
    /// handed in, one read that takes the lock for one load and waits on no
    /// queue, and one write, on the main actor.
    static let lifetimeCellWhole: String = [
        "final class PromptLifetimeInForce: Sendable {", "private let seconds: OSAllocatedUnfairLock<Int>",
        "init(_ initial: Int) {", "seconds = OSAllocatedUnfairLock(initialState: initial)", "}",
        "var currentSeconds: Int { seconds.withLock { $0 } }",
        "@MainActor func adoptSeconds(_ value: Int) {", "seconds.withLock { $0 = value }", "}", "}",
    ].joined(separator: " ")

    /// The stored lifetime's one reader, and the key's one read and one write.
    static let lifetimeReaderHead: String =
        "nonisolated static func storedPromptLifetime(_ defaults: UserDefaults, domain: String) -> Int {"
    static let lifetimeReaderCall: String =
        "readPromptLifetime: { Self.storedPromptLifetime(defaults, domain: Bundle.main.bundleIdentifier ?? \"\") },"
    static let lifetimeKeyWrite: String =
        "writePromptLifetime: { defaults.set($0, forKey: DefaultsKey.remoteApprovalsPromptLifetimeSeconds) },"

    /// Every site, across the four targets, of the cell, its write, its read,
    /// the stored value's reader and its key, and no whole defaults domain
    /// written anywhere.
    static let lifetimeSites: [(pattern: String, allowed: [String: [String: Int]], rule: String)] = [
        (#"\bPromptLifetimeInForce\b"#, [toggleFile: [
            "final class PromptLifetimeInForce: Sendable {": 1, "private let promptLifetime: PromptLifetimeInForce": 1,
            "promptLifetime: PromptLifetimeInForce, readPromptLifetime: @escaping () -> Int,": 1,
            "let lifetime = PromptLifetimeInForce(RemoteApprovalsPolicy.defaultPromptLifetimeSeconds)": 1]],
         "the lifetime in force is declared once, held by the toggle and built once, in its factory"),
        (#"\badoptSeconds\b"#, [toggleFile: ["@MainActor func adoptSeconds(_ value: Int) {": 1,
                                             "promptLifetime.adoptSeconds(readPromptLifetime())": 1]],
         "the lifetime in force is written at one site: the toggle's apply step, from its store"),
        (#"\bcurrentSeconds\b"#, [toggleFile: ["var currentSeconds: Int { seconds.withLock { $0 } }": 1,
                                               "promptLifetime: { @Sendable in lifetime.currentSeconds },": 1,
                                               "var promptLifetimeSeconds: Int { promptLifetime.currentSeconds }": 1]],
         "the lifetime in force is read by the production factory's host and the toggle's getter alone"),
        (#"\bstoredPromptLifetime\b"#, [toggleFile: [lifetimeReaderHead: 1, lifetimeReaderCall: 1]],
         "the stored lifetime has one reader, called by the toggle's factory alone"),
        (#"\bremoteApprovalsPromptLifetimeSeconds\b"#, [
            keysFile: ["static let remoteApprovalsPromptLifetimeSeconds = \"remoteApprovalsPromptLifetimeSeconds\"": 2],
            toggleFile: [PairingStructureTests.lifetimeReadLine: 1, lifetimeKeyWrite: 1]],
         "the lifetime's key is named at its declaration, its one read and its one keyed write"),
        (#"\bset(?:Persistent|Volatile)Domain\b"#, [:], "nothing writes a whole defaults domain"),
    ]

    /// The toggle's lines naming the lifetime it holds and hands on: its
    /// member, the init's parameter and store, the factory's cell and its
    /// read, the host factories' parameter and argument, the getter and the
    /// apply step.
    static let toggleLifetimeLines: [String: Int] = [
        "private let promptLifetime: PromptLifetimeInForce": 1,
        "promptLifetime: PromptLifetimeInForce, readPromptLifetime: @escaping () -> Int,": 1,
        "self.promptLifetime = promptLifetime": 2, "promptLifetime: lifetime,": 1,
        "promptLifetime: { @Sendable in lifetime.currentSeconds },": 1,
        "promptLifetime: @escaping @Sendable () -> Int,": 2,
        "promptLifetime: promptLifetime, peerReader: peerReader)": 2,
        // #308: the host's construction also takes the poll's trigger.
        "now: now, promptLifetime: promptLifetime, pollDecisions: { [weak records] in records?.askForDecisions() },": 2,
        "var promptLifetimeSeconds: Int { promptLifetime.currentSeconds }": 1,
        "promptLifetime.adoptSeconds(readPromptLifetime())": 1,
    ]

    static func lifetimeFailures(_ sources: Sources) -> [String] {
        let toggle: String = ApprovalChannelStructureTests.text(toggleFile, in: sources)
        guard toggle.contains("final class RemoteApprovalsController") else {
            return ["the toggle is missing — the lifetime lock would be vacuous"]
        }
        var failures: [String] = []
        if ApprovalChannelStructureTests.count(lifetimeCellWhole, in: MenuPanelStructureTests.flat(toggle)) != 1 {
            failures.append("the lifetime in force is one Int under a lock, read from any queue and written on the main actor — "
                            + "exactly as pinned")
        }
        for (pattern, allowed, rule) in lifetimeSites {
            failures += PairingStructureTests.appSiteFailures(pattern, in: sources, allowed: allowed, rule: rule)
        }
        failures += ApprovalRecordPathStructureTests.siteFailures(#"\bpromptLifetime\b"#, in: toggle, file: toggleFile,
                                                                  allowed: toggleLifetimeLines,
                                                                  rule: "the toggle holds the lifetime and hands it on at today's lines")
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    /// The lifetime in force is written at one site, from the store through
    /// its one reader on the app's own domain, and read by the production
    /// factory's host and the toggle's getter alone; the key has one read
    /// and one keyed write; nothing writes a whole defaults domain.
    @Test func thePromptLifetimeHasOneWriteAndOneReader() throws {
        let sources: Sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.lifetimeFailures(sources).isEmpty, "\(Self.lifetimeFailures(sources))")
        let toggle: String = Self.toggleFile
        // AMENDED (#316): the production call's armed is the arming check.
        let failDarkCall: String = "approvalsHost(socketPath: socketPath, armed: armingCheck(toggleOn: toggleOn, recordPath: recordPath, keys: keys),"
        let readLine: String = "stored: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsPromptLifetimeSeconds])"
        let toggleText: String = ApprovalChannelStructureTests.text(toggle, in: sources)
        for anchor in [failDarkCall, readLine, Self.lifetimeKeyWrite] {
            #expect(ApprovalChannelStructureTests.count(anchor, in: toggleText) == 1, "vacuity: '\(anchor.prefix(40))' in the toggle once")
        }
        let mutants: [(String, Sources)] = [
            ("a second write", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController { func zz() { promptLifetime.adoptSeconds(3_600) } }" }),
            ("a read in the production call's armed", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: failDarkCall, with: "approvalsHost(socketPath: socketPath, armed: { promptLifetime() > 3_600 },") }),
            ("the reader called from the model", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = RemoteApprovalsController.storedPromptLifetime(.standard, domain: \"x\")" }),
            ("the key read through the search list", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: readLine, with: "stored: defaults.object(forKey: DefaultsKey.remoteApprovalsPromptLifetimeSeconds))") }),
            ("a second key write", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.lifetimeKeyWrite, with: Self.lifetimeKeyWrite
                                            + "\n            zz: { defaults.set(3_600, forKey: DefaultsKey.remoteApprovalsPromptLifetimeSeconds) },") }),
            ("a whole-domain write", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.lifetimeKeyWrite,
                                        with: "writePromptLifetime: { defaults.setPersistentDomain([\"k\": $0], forName: \"x\") },") }),
            ("the cell's read made to wait", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "var currentSeconds: Int { seconds.withLock { $0 } }",
                                        with: "var currentSeconds: Int { DispatchQueue.main.sync { seconds.withLock { $0 } } }") }),
            ("the cell's write off the main actor", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "@MainActor func adoptSeconds(", with: "func adoptSeconds(") }),
            ("a second cell built", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz = PromptLifetimeInForce(3_600)" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.lifetimeFailures(mutant).isEmpty, "canary '\(name)' passed the lifetime lock")
        }
        // Over-match controls: words that only contain the pinned names, and
        // a comment naming them.
        let words: Sources = Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nlet adoptSecondsCount = 0, currentSecondsTotal = 1, storedPromptLifetimes = 2"
                + LidGuardStructureTests.codeOnly("\n// never lifetime.adoptSeconds(3_600), never storedPromptLifetime(d, domain: x)")
        }
        #expect(words.map { $0.text } != sources.map { $0.text } && Self.lifetimeFailures(words).isEmpty,
                "over-match: \(Self.lifetimeFailures(words))")
    }

    // MARK: - The record path's fact and its mirror (#316)

    static let modelFile: String = "MenuStateModel.swift"
    /// The production factory's one record-path fact, its two hand-ons (the
    /// toggle, the host's factory), the parameter that takes it in each of
    /// the toggle's init, the check and the fail-dark factory, the check's
    /// one read, the fail-dark factory's one call of the check, and the
    /// toggle's store and getter.
    static let recordPathFactLine: String = "let recordPath: @Sendable () -> Bool = { CloudKitEntitlementProbe.isEntitled }"
    static let recordPathCheckCall: String =
        "approvalsHost(socketPath: socketPath, armed: armingCheck(toggleOn: toggleOn, recordPath: recordPath, keys: keys),"
    static let recordPathSites: [String: [String: Int]] = [
        toggleFile: [recordPathFactLine: 1, "recordPath: recordPath,": 4, "recordPath: @escaping @Sendable () -> Bool,": 3,
                     "self.recordPathFact = recordPath": 1, "guard toggleOn(), recordPath() else { return false }": 1,
                     recordPathCheckCall: 2, "var recordPath: Bool { recordPathFact() }": 1],
        "RemoteApprovalsPolicy.swift": ["static func hold(enabled: Bool, paired: Bool, recordPath: Bool) -> RemoteApprovalsHold? {": 1,
                                        "guard recordPath else { return .noRecordPath }": 1],
        modelFile: ["remoteApprovalsRecordPath = remoteApprovals?.recordPath ?? false": 1,
                    "enabled: remoteApprovalsEnabled, paired: remoteApprovalsPaired, recordPath: remoteApprovalsRecordPath))": 1],
        // AMENDED (the Replies switch, deliberate): its factory reads the
        // toggle's own fact, once.
        ReplyLinkHostStructureTests.switchFile: ["reachable: remoteApprovals.recordPath,": 1],
    ]
    /// The toggle's stored fact: kept at init, read by the getter alone.
    static let recordPathFactSites: [String: [String: Int]] = [
        toggleFile: ["private let recordPathFact: @Sendable () -> Bool": 1, "self.recordPathFact = recordPath": 1,
                     "var recordPath: Bool { recordPathFact() }": 1],
    ]
    /// The model's mirror: declared, written in `refresh` from the
    /// controller's fact, and read by the caption's hold call alone.
    static let mirrorSites: [String: [String: Int]] = [
        modelFile: ["@Published private(set) var remoteApprovalsRecordPath = false": 1,
                    "remoteApprovalsRecordPath = remoteApprovals?.recordPath ?? false": 1,
                    "enabled: remoteApprovalsEnabled, paired: remoteApprovalsPaired, recordPath: remoteApprovalsRecordPath))": 1],
    ]
    /// A record path stated as a literal (`true`, `false`, or a closure
    /// returning one): none in the model or the toggle.
    static let recordPathLiteral: String = #"\brecordPath\s*:\s*(?:\{\s*(?:@Sendable\s+in\s+)?)?(?:true|false)\b"#

    static func recordPathFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        failures += PairingStructureTests.appSiteFailures(#"\brecordPath\b"#, in: sources, allowed: recordPathSites,
                                                          rule: "the record path's one fact is built once and handed to the check and the caption alone")
        failures += PairingStructureTests.appSiteFailures(#"\brecordPathFact\b"#, in: sources, allowed: recordPathFactSites,
                                                          rule: "the toggle keeps the fact and reads it in its getter alone")
        failures += PairingStructureTests.appSiteFailures(#"\bremoteApprovalsRecordPath\b"#, in: sources, allowed: mirrorSites,
                                                          rule: "the mirror is written in refresh from the controller and read by the caption alone")
        failures += PairingStructureTests.appSiteFailures(recordPathLiteral, in: sources.filter { [toggleFile, modelFile].contains($0.name) },
                                                          allowed: [:], rule: "no record path is stated as a literal in the toggle or the model")
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    /// #316: the record path's fact is built once, in the production
    /// factory, from the process's own entitlement, and handed to the
    /// arming check and to the toggle; the model mirrors the toggle's
    /// reading in `refresh` alone, and the caption's hold reads the mirror
    /// alone. A literal record path in the model or the toggle, the mirror
    /// written elsewhere or from a literal, the fact read elsewhere and a
    /// second fact are each caught; names that only contain the pinned ones,
    /// and a comment naming them, are not.
    @Test func theRecordPathHasOneFactAndOneMirror() throws {
        let sources: Sources = try ApprovalChannelStructureTests.pathSources()
        #expect(Self.recordPathFailures(sources).isEmpty, "\(Self.recordPathFailures(sources))")
        let toggle: String = Self.toggleFile
        let model: String = Self.modelFile
        let written: String = "remoteApprovalsRecordPath = remoteApprovals?.recordPath ?? false"
        let read: String = "recordPath: remoteApprovalsRecordPath))"
        let factHandedToHost: String = "                                          recordPath: recordPath,\n"
        for (file, anchor) in [(toggle, Self.recordPathFactLine), (model, written), (model, read), (toggle, factHandedToHost)] {
            #expect(ApprovalChannelStructureTests.count(anchor, in: ApprovalChannelStructureTests.text(file, in: sources)) == 1,
                    "vacuity: '\(anchor.prefix(50))' is in \(file) once")
        }
        let mutants: [(String, Sources)] = [
            ("the caption's hold reads a literal true", Self.mutate(sources, model) {
                $0.replacingOccurrences(of: read, with: "recordPath: true))") }),
            ("the caption's hold reads a literal false", Self.mutate(sources, model) {
                $0.replacingOccurrences(of: read, with: "recordPath: false))") }),
            ("the mirror written from a literal", Self.mutate(sources, model) {
                $0.replacingOccurrences(of: written, with: "remoteApprovalsRecordPath = true") }),
            ("the mirror written elsewhere", Self.mutate(sources, model) {
                $0 + "\nextension MenuStateModel { func zz() { remoteApprovalsRecordPath = true } }" }),
            ("the mirror read elsewhere", Self.mutate(sources, "SettingsContent.swift") {
                $0 + "\nfunc zz(_ m: MenuStateModel) -> Bool { m.remoteApprovalsRecordPath }" }),
            ("the fact made true in the production factory", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.recordPathFactLine, with: "let recordPath: @Sendable () -> Bool = { true }") }),
            ("the host's factory handed a literal", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: factHandedToHost, with: "                                          recordPath: { @Sendable in true },\n") }),
            ("a second fact read", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.recordPathFactLine,
                                        with: Self.recordPathFactLine + "\n        let zzRecordPath = recordPath()") }),
            ("the toggle's fact read by another member", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController { var zz: Bool { recordPathFact() } }" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.recordPathFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Over-match controls: names that only contain the pinned ones, and a
        // comment naming them.
        let words: Sources = Self.mutate(sources, model) {
            $0 + "\nlet recordPaths = 0, zzRecordPathFact = 1, remoteApprovalsRecordPathCount = 2"
                + LidGuardStructureTests.codeOnly("\n// never recordPath: true, never remoteApprovalsRecordPath = true")
        }
        #expect(words.map { $0.text } != sources.map { $0.text } && Self.recordPathFailures(words).isEmpty,
                "over-match: \(Self.recordPathFailures(words))")
    }

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        ApprovalChannelStructureTests.mutate(sources, name, transform)
    }

    // MARK: - The toggle key's writers (#213)

    /// (a) The toggle's key, named in code (as the key list's member, or as
    /// its text) at its declaration, the toggle's one write and the stored
    /// toggle's two reads; and in the key list's file by its declaration
    /// alone. AMENDED (#316): the switch's own key, at the same sites.
    /// AMENDED (#326): the switch's own key once more, at the same sites.
    static let toggleKeyPattern: String =
        #"\bDefaultsKey\s*\.\s*remoteApprovalsAnswersEnabled\b|"remoteApprovalsAnswersEnabled""#
    static let toggleKeyDeclaration: String = "static let remoteApprovalsAnswersEnabled = \"remoteApprovalsAnswersEnabled\""
    static let toggleKeyWriteLine: String =
        "writeStored: { defaults.set($0, forKey: DefaultsKey.remoteApprovalsAnswersEnabled) },"
    /// AMENDED (stop remote control, deliberate): the stop's handler writes
    /// the key off, at one line of the gate's file (never on).
    static let toggleKeySites: [String: [String: Int]] = [
        "DefaultsKeys.swift": [toggleKeyDeclaration: 1],
        "RemoteStopGate.swift": ["defaults.set(false, forKey: DefaultsKey.remoteApprovalsAnswersEnabled)": 1],
        ApprovalChannelStructureTests.toggleFile: [
            toggleKeyWriteLine: 1,
            "RemoteApprovalsPolicy.enabled(stored: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsAnswersEnabled],": 1,
            "searched: defaults.object(forKey: DefaultsKey.remoteApprovalsAnswersEnabled))": 1],
    ]
    /// The key lists are never extended, aliased or taken as a type, so the
    /// key cannot be renamed (none of these exist). AMENDED (#316): the
    /// retired list (`RetiredDefaultsKey`) too.
    static let keyListReach: String = #"\bextension\s+(?:Retired)?DefaultsKey\b|\btypealias\b[^\n]*\b(?:Retired)?DefaultsKey\b"#
        + #"|\b(?:Retired)?DefaultsKey\s*\.\s*(?:self|Type)\b"#
    /// (b) Whole-domain and keyless defaults writers, and other suites or
    /// property wrappers over the defaults (none exist).
    static let wholeDomainWriters: String =
        #"\b(?:setPersistentDomain|removePersistentDomain|setVolatileDomain|removeVolatileDomain|setValuesForKeys|AppStorage)\b"#
            + #"|\bCFPreferences\w*|\bregister\s*\(\s*defaults\b|\bUserDefaults\s*(?:\.\s*init\s*)?\(\s*suiteName\b"#
    /// (c) A defaults write whose key is not a member of the app's key
    /// lists (`DefaultsKey`, `RetiredDefaultsKey`): today, the four
    /// removals of a retired key held in a local, in the key list's file.
    /// The call's arguments are read over lines and through two levels of
    /// parentheses. The key is read to the argument's end: it is exactly
    /// one member, then the call's close.
    static let unlistedKeyWrite: String = #"\b(?:set|setValue|removeObject)\s*\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*?"#
        + #"\bforKey(?:Path)?\s*:(?!\s*(?:Retired)?DefaultsKey\s*\.\s*[A-Za-z_]\w*\s*\))"#
    static let unlistedKeyWriteSites: [String: [String: Int]] = ["DefaultsKeys.swift": ["defaults.removeObject(forKey: key)": 4]]
    /// (d) Every `forKey:` and `forKeyPath:` label, whatever call it is in
    /// and however deep that call's other arguments nest, is followed by
    /// exactly one member of the app's key lists and the call's close;
    /// today's other sites are the launch's sweep of the retired list and
    /// the four removals of (c), in the key list's file. A dictionary's
    /// `removeValue(forKey:)` is no defaults call.
    static let keyLabel: String = #"(?<!\bremoveValue\()\bforKey(?:Path)?\s*:(?!\s*(?:Retired)?DefaultsKey\s*\.\s*[A-Za-z_]\w*\s*\))"#
    static let keyLabelSites: [String: [String: Int]] = [
        "DefaultsKeys.swift": [retiredListSweep: 1, "defaults.removeObject(forKey: key)": 4]]
    /// (e) No control is bound to the defaults: the defaults controller,
    /// named in code or in text, and a Cocoa binding's key path (none
    /// exist).
    static let defaultsBindings: String = #"\bNSUserDefaultsController\b|\bwithKeyPath\b"#
    /// (f) Each member of the two key lists is declared as its own name,
    /// in one plain literal on one line, so the key a member names is the
    /// text the pins read; the retired list's `all` is the one other line.
    static let keyListLine: String = #"^static let ([A-Za-z_]\w*) = "\1"$"#
    /// (g) A defaults writer's name after a dot (`set`, `setValue`,
    /// `removeObject`) is called where it is named, never taken as a value:
    /// an unapplied one stands at today's sites alone, none of them a
    /// defaults call (the animation's frame set and the lid lock's `.set`
    /// case).
    static let unappliedWriter: String = #"\.\s*(?:set|setValue|removeObject)\b(?![ \t]*\()"#
    static let unappliedWriterSites: [String: [String: Int]] = [
        "AnimationEngine.swift": [
            "old?.set != new?.set || old?.fps != new?.fps": 2, "currentSet = target.set": 1,
            "sequence = target.set.playbackSequence": 1, "onFrame?(target.set, frameIndex)": 1,
            #"Self.logger.notice("animation → \(target.set.rawValue, privacy: .public) @ \(target.fps, privacy: .public) fps, "#
                + #"tickCount=\(self.tickCount)")"#: 1],
        "LidLockPolicy.swift": ["return origin == .lidClose ? .set : .keep": 1],
        "LidLockController.swift": ["case .set:": 1],
    ]
    /// (h) The defaults are never extended (nor `NSObject`, which they
    /// inherit from), subclassed or bound to a generic constraint, and their
    /// writers are never named through the type (none exist).
    static let defaultsReach: String = #"\bextension\s+(?:(?:NS)?UserDefaults|NSObject)\b"#
        + #"|\bclass\s+(?!func\b|var\b|let\b)\w+[^{\n]*:[^{\n]*\b(?:NS)?UserDefaults\b"#
        + #"|<[^>\n]*\b\w+\s*:\s*(?:(?:NS)?UserDefaults|NSObject)\b|\bwhere\b[^{\n]*\b(?:(?:NS)?UserDefaults|NSObject)\b"#
        + #"|\b(?:(?:NS)?UserDefaults|NSObject)\s*\.\s*(?:set|setValue|removeObject)\b"#
    /// (i) The key lists' names stand alone at their two declarations and
    /// nowhere else; everywhere else they are followed by a member, so
    /// `DefaultsKey.x` names the app's own list.
    static let keyListName: String = #"\b(?:Retired)?DefaultsKey\b(?!\s*\.\s*[A-Za-z_])"#
    static let keyListNameSites: [String: [String: Int]] = [
        "DefaultsKeys.swift": ["enum DefaultsKey {": 1, "enum RetiredDefaultsKey {": 1]]

    /// The code lines of the key lists in the key list's file, trimmed, or
    /// nil when the two lists are not where the pin reads them.
    static func keyListLines(_ keyList: String) -> [String]? {
        guard let live = keyList.range(of: "enum DefaultsKey {"), let retired = keyList.range(of: "enum RetiredDefaultsKey {"),
              let sweep = keyList.range(of: "enum DefaultsMigration {"),
              live.upperBound <= retired.lowerBound, retired.upperBound <= sweep.lowerBound else { return nil }
        return keyList[live.lowerBound..<sweep.lowerBound].split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func keyListMemberFailures(_ keyList: String) -> [String] {
        guard let lines = keyListLines(keyList) else { return ["the key lists moved — the member pin would be vacuous"] }
        let frame: Set<String> = ["enum DefaultsKey {", "enum RetiredDefaultsKey {", "}", retiredListLine]
        let off: [String] = lines.filter { line in
            !frame.contains(line) && line.range(of: keyListLine, options: .regularExpression) == nil
        }
        return off.isEmpty ? [] : ["each key-list member is declared as its own name, in one plain literal: off the form \(off)"]
    }

    static func toggleKeyFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        failures += PairingStructureTests.appSiteFailures(toggleKeyPattern, in: sources, allowed: toggleKeySites,
                                                          rule: "the toggle's key is named at its declaration, its one write and its two reads")
        let keyList: Sources = sources.filter { $0.name == "DefaultsKeys.swift" }
        failures += PairingStructureTests.appSiteFailures(#"\bremoteApprovalsAnswersEnabled\b"#, in: keyList,
                                                          allowed: ["DefaultsKeys.swift": [toggleKeyDeclaration: 2]],
                                                          rule: "the key list names the toggle's key at its declaration alone")
        failures += PairingStructureTests.appSiteFailures(keyListReach, in: sources, allowed: [:],
                                                          rule: "the key lists are never extended, aliased or taken as a type")
        failures += PairingStructureTests.appSiteFailures(wholeDomainWriters, in: sources, allowed: [:],
                                                          rule: "no source writes a whole defaults domain or another suite")
        failures += PairingStructureTests.appSiteFailures(unlistedKeyWrite, in: sources, allowed: unlistedKeyWriteSites,
                                                          rule: "every other defaults write names its key from the app's key lists")
        failures += PairingStructureTests.appSiteFailures(keyLabel, in: sources, allowed: keyLabelSites,
                                                          rule: "every key label is followed by exactly one key-list member and the call's close")
        failures += PairingStructureTests.appSiteFailures(defaultsBindings, in: sources, allowed: [:],
                                                          rule: "no control is bound to the defaults")
        failures += PairingStructureTests.appSiteFailures(unappliedWriter, in: sources, allowed: unappliedWriterSites,
                                                          rule: "a defaults writer's name is called where it is named, but at today's sites")
        failures += PairingStructureTests.appSiteFailures(defaultsReach, in: sources, allowed: [:],
                                                          rule: "the defaults are never extended, subclassed or constrained to, "
                                                              + "and their writers are never named through the type")
        failures += PairingStructureTests.appSiteFailures(keyListName, in: sources, allowed: keyListNameSites,
                                                          rule: "the key lists' names stand alone at their two declarations and nowhere else")
        failures += keyListMemberFailures(keyList.first?.text ?? "")
        if keyList.count != 1 || ApprovalChannelStructureTests.count(toggleKeyDeclaration, in: keyList.first?.text ?? "") != 1 {
            failures.append("the key list's file or the toggle's key moved — the key pin would be vacuous")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theToggleKeysWritersArePinned() throws {
        let sources = try ApprovalChannelStructureTests.pathSources()
        #expect(Self.toggleKeyFailures(sources).isEmpty, "\(Self.toggleKeyFailures(sources))")
        let toggle: String = ApprovalChannelStructureTests.toggleFile
        let model: String = "MenuStateModel.swift"
        let mutants: [(String, Sources)] = [
            ("a second write of the key, in another file", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store) { d.set(true, forKey: DefaultsKey.remoteApprovalsAnswersEnabled) }" }),
            ("a second write of the key, in the toggle's file", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController { static func zz(_ d: Store) { d.set(true, forKey: DefaultsKey.remoteApprovalsAnswersEnabled) } }" }),
            ("a removal of the key", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nfunc zz(_ d: Store) { d.removeObject(forKey: DefaultsKey.remoteApprovalsAnswersEnabled) }" }),
            ("the key's text", Self.mutate(sources, "PairingController.swift") { $0 + "\nlet zz = \"remoteApprovalsAnswersEnabled\"" }),
            ("the key's raw text", Self.mutate(sources, "PairingController.swift") { $0 + "\nlet zz = #\"remoteApprovalsAnswersEnabled\"#" }),
            ("an alias of the key", Self.mutate(sources, model) { $0 + "\nlet zzKey = DefaultsKey.remoteApprovalsAnswersEnabled" }),
            ("an alias of the key, spaced", Self.mutate(sources, model) { $0 + "\nlet zzKey = DefaultsKey\n    .remoteApprovalsAnswersEnabled" }),
            ("an alias in the key list", Self.mutate(sources, "DefaultsKeys.swift") {
                $0.replacingOccurrences(of: Self.toggleKeyDeclaration,
                                        with: Self.toggleKeyDeclaration + "\n    static let zz = remoteApprovalsAnswersEnabled") }),
            ("the key list extended", Self.mutate(sources, model) {
                $0 + "\nextension DefaultsKey { static let zz = remoteApprovalsAnswersEnabled }" }),
            ("the key list aliased", Self.mutate(sources, model) { $0 + "\ntypealias ZZKeys = DefaultsKey" }),
            ("the key list as a type", Self.mutate(sources, model) { $0 + "\nlet zz = DefaultsKey.self" }),
            ("a persistent domain written", Self.mutate(sources, model) { $0 + "\nfunc zz(_ d: Store) { d.setPersistentDomain([:], forName: n) }" }),
            ("a persistent domain removed", Self.mutate(sources, model) { $0 + "\nfunc zz(_ d: Store) { d.removePersistentDomain(forName: n) }" }),
            ("a volatile domain written", Self.mutate(sources, model) { $0 + "\nfunc zz(_ d: Store) { d.setVolatileDomain([:], forName: n) }" }),
            ("a volatile domain removed", Self.mutate(sources, model) { $0 + "\nfunc zz(_ d: Store) { d.removeVolatileDomain(forName: n) }" }),
            ("registered defaults", Self.mutate(sources, model) { $0 + "\nfunc zz(_ d: Store) { d.register(defaults: [:]) }" }),
            ("registered defaults, spaced", Self.mutate(sources, model) { $0 + "\nfunc zz(_ d: Store) { d.register( defaults: [:]) }" }),
            ("a CFPreferences write", Self.mutate(sources, model) { $0 + "\nfunc zz() { CFPreferencesSetAppValue(k, v, a) }" }),
            ("an AppStorage property", Self.mutate(sources, model) { $0 + "\nstruct ZZ { @AppStorage(\"x\") var zz = false }" }),
            ("another suite", Self.mutate(sources, model) { $0 + "\nlet zz = UserDefaults(suiteName: \"x\")" }),
            ("another suite, init-spelled", Self.mutate(sources, model) { $0 + "\nlet zz = UserDefaults.init(suiteName: \"x\")" }),
            ("a keyless write", Self.mutate(sources, model) { $0 + "\nfunc zz(_ d: Store) { d.setValuesForKeys([:]) }" }),
            ("a write with a computed key", Self.mutate(sources, "LidGuardController.swift") {
                $0 + "\nfunc zz(_ d: Store) { d.set(true, forKey: \"remote\" + \"ApprovalsAnswersEnabled\") }" }),
            ("a write with a key held in a local", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) { d.set(true, forKey: k) }" }),
            ("a write with a key held in a local, over two lines", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) {\n    d.set(now(),\n          forKey: k)\n}" }),
            ("a KVC write with a computed key", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) { d.setValue(true, forKey: k) }" }),
            ("a fifth removal in the key list's file", Self.mutate(sources, "DefaultsKeys.swift") {
                $0 + "\nfunc zz(_ defaults: Store, key: String) {\n    defaults.removeObject(forKey: key)\n}" }),
            // The key read to the argument's end.
            ("a launch write keyed by a listed member with a string transform", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nfunc zz(_ d: Store) { d.set(true, forKey: DefaultsKey.limitEnabled.replacingOccurrences(of: \"limit\","
                    + " with: \"remoteApprovalsSending\")) }" }),
            ("a write keyed by a ternary that starts with a listed member", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) { d.set(true, forKey: DefaultsKey.limit.isEmpty ? k : k) }" }),
            ("a write keyed by a listed member plus a suffix", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, s: String) { d.set(true, forKey: DefaultsKey.limit + s) }" }),
            ("a write keyed by a listed member, then a comma", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store) { d.setValue(true, forKey: DefaultsKey.limit, zz: 1) }" }),
            // Key labels read whatever the call's other arguments hold.
            ("a write whose value nests three deep, its key in a local", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) { d.set(Int(round(max(1.0, 2.0))), forKey: k) }" }),
            ("a write whose value nests three deep, over lines", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) {\n    d.set(Int(round(max(1.0, 2.0))),\n          forKey: k)\n}" }),
            ("a write whose value holds a parenthesis in a string", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) { d.set(\"(\", forKey: k) }" }),
            ("a write through a selector", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) { _ = d.perform(NSSelectorFromString(\"setBool:forKey:\"), with: true, with: k) }" }),
            ("a key-path write, its key in a local", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) { d.setValue(f(g(h(1))), forKeyPath: k) }" }),
            // No control bound to the defaults.
            ("a control bound to the defaults controller", Self.mutate(sources, "MenuContentView.swift") {
                $0 + "\nfunc zz(_ v: NSButton, k: String) { v.bind(.value, to: NSUserDefaultsController.shared, withKeyPath: \"values.\" + k) }" }),
            ("the defaults controller built", Self.mutate(sources, model) {
                $0 + "\nlet zz = NSUserDefaultsController.init(defaults: nil, initialValues: nil)" }),
            ("the defaults controller named in text", Self.mutate(sources, model) {
                $0 + "\nlet zz: AnyClass? = NSClassFromString(\"NSUserDefaultsController\")" }),
            ("a control bound to the defaults, its key in a local", Self.mutate(sources, "MenuContentView.swift") {
                $0 + "\nfunc zz(_ v: NSButton, k: String) { v.bind(.value, to: UserDefaults.standard, withKeyPath: k) }" }),
            // Each key-list member declared as its own name.
            ("a key-list member declared with a type, in two pieces, then written", Self.mutate(sources, "DefaultsKeys.swift") {
                $0.replacingOccurrences(of: Self.toggleKeyDeclaration, with: Self.toggleKeyDeclaration
                                            + "\n    static let zzPieces: String = \"remoteApprovals\" + \"SendingEnabled\"")
                    + "\nenum ZZPieces { static func zz(_ d: Store) { d.set(true, forKey: DefaultsKey.zzPieces) } }" }),
            ("a key-list member in two pieces", Self.mutate(sources, "DefaultsKeys.swift") {
                $0.replacingOccurrences(of: Self.toggleKeyDeclaration, with: Self.toggleKeyDeclaration
                                            + "\n    static let zzPieces = \"remoteApprovals\" + \"SendingEnabled\"") }),
            ("a key-list member computed", Self.mutate(sources, "DefaultsKeys.swift") {
                $0.replacingOccurrences(of: Self.toggleKeyDeclaration, with: Self.toggleKeyDeclaration
                                            + "\n    static var zzPieces: String { \"remoteApprovals\" + \"SendingEnabled\" }") }),
            ("a key-list member over two lines", Self.mutate(sources, "DefaultsKeys.swift") {
                $0.replacingOccurrences(of: Self.toggleKeyDeclaration, with: Self.toggleKeyDeclaration
                                            + "\n    static let zzPieces =\n        \"zzPieces\"") }),
            ("a retired member that is not its own name", Self.mutate(sources, "DefaultsKeys.swift") {
                $0.replacingOccurrences(of: "static let menuPanelStyle = \"menuPanelStyle\"",
                                        with: "static let menuPanelStyle = \"menuPanel\" + \"Style\"") }),
            ("a nested list in the key list", Self.mutate(sources, "DefaultsKeys.swift") {
                $0.replacingOccurrences(of: Self.toggleKeyDeclaration, with: Self.toggleKeyDeclaration
                                            + "\n    enum ZZ { static let zz = \"zz\" }") }),
            // Each writer called where it is named.
            ("a launch write by the writer taken as a value", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nfunc zz(_ defaults: Store, k: String) { let w: (Bool, String) -> Void = defaults.set; w(true, k) }" }),
            ("the writer taken as a value, called on the next line", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) {\n    let w: (Bool, String) -> Void = d.set\n    (true, k)\n    w(true, k)\n}" }),
            ("the KVC writer taken as a value, spaced", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) { let w: (Any?, String) -> Void = d . setValue; w(true, k) }" }),
            ("the removal taken as a value", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) { let w: (String) -> Void = d.removeObject; w(k) }" }),
            ("the writer taken as a value, backticked", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) { let w: (Bool, String) -> Void = d.`set`; w(true, k) }" }),
            // The defaults reached only as a value.
            ("a write in an extension of the defaults", Self.mutate(sources, model) {
                $0 + "\nextension UserDefaults { func zz(k: String) { let w: (Bool, String) -> Void = set; w(true, k) } }" }),
            ("a write in an extension of NSObject", Self.mutate(sources, model) {
                $0 + "\nextension NSObject { func zz(k: String) { let w: (Any?, String) -> Void = setValue; w(true, k) } }" }),
            ("a write in a subclass of the defaults", Self.mutate(sources, model) {
                $0 + "\nfinal class ZZDefaults: UserDefaults { func zz(k: String) { let w: (Bool, String) -> Void = set; w(true, k) } }" }),
            ("a write in an extension constrained to the defaults", Self.mutate(sources, model) {
                $0 + "\nextension ZZP where Self: UserDefaults { func zz(k: String) { let w: (Bool, String) -> Void = set; w(true, k) } }" }),
            ("a write through a generic bound to the defaults", Self.mutate(sources, model) {
                $0 + "\nfunc zz<D: UserDefaults>(_ d: D, k: String) { let w: (Bool, String) -> Void = D.set(d); w(true, k) }" }),
            ("a write through the writer named on the type", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store, k: String) { let w: (Bool, String) -> Void = UserDefaults.set(d); w(true, k) }" }),
            // The key lists' names followed by a member everywhere else.
            ("a nested type named after the key list", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nextension AppDelegate {\n    enum DefaultsKey { static let limit = \"zz\" }\n"
                    + "    func zz(_ d: Store) { d.set(true, forKey: DefaultsKey.limit) }\n}" }),
            ("a member's parameter named after the key list", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nextension AppDelegate {\n    func zz(_ d: Store, DefaultsKey: ZZKeys) { d.set(true, forKey: DefaultsKey.limit) }\n}" }),
            ("a generic parameter named after the key list", Self.mutate(sources, model) {
                $0 + "\nfunc zz<DefaultsKey: ZZKeys>(_ d: Store) { d.set(true, forKey: DefaultsKey.limit) }" }),
            ("a local type named after the retired list", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store) {\n    enum RetiredDefaultsKey { static let zz = \"zz\" }\n"
                    + "    d.removeObject(forKey: RetiredDefaultsKey.zz)\n}" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.toggleKeyFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Vacuity: the key lists are where the member pin reads them, and
        // each of today's members is in the form it reads.
        let keyListText: String = ApprovalChannelStructureTests.text("DefaultsKeys.swift", in: sources)
        let listed: [String] = Self.keyListLines(keyListText) ?? []
        #expect(listed.contains(Self.toggleKeyDeclaration) && listed.contains(Self.retiredSwitchKeyDeclaration)
                && listed.contains(Self.retiredListLine), "vacuity: the members the pin reads, \(listed.count) lines")
        #expect(Self.keyListMemberFailures(keyListText).isEmpty, "\(Self.keyListMemberFailures(keyListText))")
        // Vacuity: today's unapplied names and the lists' two declarations
        // are where the lock reads them.
        var unapplied: [String: [String: Int]] = [:]
        for (name, text) in sources {
            let tally: [String: Int] = ApprovalRecordPathStructureTests.siteTally(Self.unappliedWriter, in: text)
            if !tally.isEmpty { unapplied[name] = tally }
        }
        #expect(unapplied == Self.unappliedWriterSites, "vacuity: the unapplied names, \(unapplied)")
        let listNames: [String: Int] = ApprovalRecordPathStructureTests.siteTally(Self.keyListName, in: keyListText)
        #expect(listNames == Self.keyListNameSites["DefaultsKeys.swift"], "vacuity: the lists' declarations, \(listNames)")
        // Over-match controls for (g)-(i): writers called where they are
        // named, one spaced; names that only contain a writer's or a list's
        // name; a subclass of NSObject and a parameter of the defaults'
        // type; and comments naming them.
        let reachControls: Sources = Self.mutate(sources, model) {
            $0 + "\nfunc zz(_ d: Store) { d.set(true, forKey: DefaultsKey.limit); d .removeObject (forKey: DefaultsKey.limit) }"
                + "\nlet zz = zzA.settings, zzB = zzC.setValues, zzD = zzE.removeObjects, zzDefaultsKeys = 1, RetiredDefaultsKeyCount = 2"
                + "\nfinal class ZZObject: NSObject { let d: UserDefaults? = nil }"
                + "\nfunc zz(_ d: UserDefaults) -> Any? { d.object(forKey: DefaultsKey.limit) }"
                + LidGuardStructureTests.codeOnly("\n// extension UserDefaults { let w = d.set }, enum DefaultsKey {}")
        }
        #expect(reachControls.map { $0.text } != sources.map { $0.text } && Self.toggleKeyFailures(reachControls).isEmpty,
                "over-match: \(Self.toggleKeyFailures(reachControls))")
        // Over-match controls for the key read to its end, the labels, the
        // bindings and the members: a member's write closed on the next
        // line, a read of a retired member, names that only contain the
        // pinned words, comments naming them, and a new member declared
        // as its own name.
        let keyControls: Sources = Self.mutate(Self.mutate(sources, model) {
            $0 + "\nfunc zz(_ d: Store) { d.set(true, forKey: DefaultsKey.lidGuardEnabled\n) }"
                + "\nfunc zz(_ d: Store) -> Any? { d.object(forKey: RetiredDefaultsKey.menuPanelStyle) }"
                + "\nlet withKeyPaths = 1, zzNSUserDefaultsControllerCount = 2, forKeyed = 3"
                + LidGuardStructureTests.codeOnly("\n// NSUserDefaultsController, bind(withKeyPath:), d.set(true, forKey: DefaultsKey.limit + s)")
        }, "DefaultsKeys.swift") {
            $0.replacingOccurrences(of: Self.toggleKeyDeclaration,
                                    with: Self.toggleKeyDeclaration + "\n\n    static let zzNew = \"zzNew\""
                                        + LidGuardStructureTests.codeOnly("\n    // static let zz: String = \"zz\""))
        }
        #expect(keyControls.map { $0.text } != sources.map { $0.text } && Self.toggleKeyFailures(keyControls).isEmpty,
                "over-match: \(Self.toggleKeyFailures(keyControls))")
        // Over-match controls: the model's own `remoteApprovalsEnabled`
        // property and its uses; a dictionary's `removeValue(forKey:)`; a
        // write of another listed key; a header's `setValue`; and comments
        // naming the key, and (#316, #326) the retired keys' members.
        let controls: Sources = Self.mutate(sources, model) {
            $0 + "\nvar zzEnabled: Bool { remoteApprovalsEnabled }\nfunc zz(_ m: MenuStateModel) -> Bool { m.remoteApprovalsEnabled }"
                + "\nfunc zz(_ t: inout [String: Int]) { _ = t.removeValue(forKey: \"x\") }"
                + "\nfunc zz(_ d: Store) { d.set(true, forKey: DefaultsKey.lidGuardEnabled) }"
                + "\nfunc zz(_ r: inout Request) { r.setValue(\"x\", forHTTPHeaderField: \"y\") }"
                + LidGuardStructureTests.codeOnly("\n// DefaultsKey.remoteApprovalsAnswersEnabled, \"remoteApprovalsAnswersEnabled\", "
                                                  + "d.set(true, forKey: k)")
                + LidGuardStructureTests.codeOnly("\n// RetiredDefaultsKey.remoteApprovalsEnabled")
                + LidGuardStructureTests.codeOnly("\n// RetiredDefaultsKey.remoteApprovalsSendingEnabled")
        }
        #expect(controls.map { $0.text } != sources.map { $0.text } && Self.toggleKeyFailures(controls).isEmpty,
                "over-match: \(Self.toggleKeyFailures(controls))")
    }

    // MARK: - The stored switch's one writer (#316)

    /// The toggle's store write, `writeStored`, is named in the four
    /// targets at its declaration, the init's parameter and assignment, the
    /// production factory's one closure and `setEnabled`'s three calls
    /// alone: the switch is the only writer of its stored value. AMENDED
    /// (stop remote control, deliberate): and the owner's re-arm, its last
    /// step, writes the switch on, then off again if it did not read back
    /// or a stop was found since. AMENDED (the Replies switch, deliberate):
    /// the re-arm writes it on only if this switch asked.
    static let writeStoredSites: [String: [String: Int]] = [
        ApprovalChannelStructureTests.toggleFile: [
            "private let writeStored: (Bool) -> Void": 1,
            "writeStored: @escaping (Bool) -> Void,": 1,
            "self.writeStored = writeStored": 2,
            toggleKeyWriteLine: 1,
            "writeStored(false)": 1,
            "writeStored(true)": 1,
            "if asked.contains(.approvals) { writeStored(true) }": 1,
            "if !readBack { writeStored(false) }": 1,
            "if !readBack || state.stopped { writeStored(false) }": 1],
    ]

    static func writeStoredFailures(_ sources: Sources) -> [String] {
        PairingStructureTests.appSiteFailures(#"\bwriteStored\b"#, in: sources, allowed: writeStoredSites,
                                              rule: "the stored switch is written by setEnabled alone, through the one closure")
    }

    @Test func theStoredSwitchIsWrittenByTheSwitchAlone() throws {
        let sources = try ApprovalChannelStructureTests.pathSources()
        #expect(Self.writeStoredFailures(sources).isEmpty, "\(Self.writeStoredFailures(sources))")
        let toggle: String = ApprovalChannelStructureTests.toggleFile
        let model: String = "MenuStateModel.swift"
        let mutants: [(String, Sources)] = [
            ("a write in the launch read", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "        run(.toggle(readStored()))\n",
                                        with: "        writeStored(true)\n        run(.toggle(readStored()))\n") }),
            ("a write in the refresh", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "        reconcile()\n        run(.refresh)\n",
                                        with: "        reconcile()\n        writeStored(readStored())\n        run(.refresh)\n") }),
            ("the closure taken as a value", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController { func zz() -> (Bool) -> Void { writeStored } }" }),
            ("the closure handed to a second property", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "        self.writeStored = writeStored\n",
                                        with: "        self.writeStored = writeStored\n        self.zzWrite = writeStored\n") }),
            ("a second on in the switch", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: "        writeStored(true)\n", with: "        writeStored(true)\n        writeStored(true)\n") }),
            ("a call in another file", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ t: RemoteApprovalsController) { t.writeStored(true) }" }),
            ("the closure over the retired key", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.toggleKeyWriteLine,
                                        with: "writeStored: { defaults.set($0, forKey: RetiredDefaultsKey.remoteApprovalsEnabled) },") }),
            ("the closure over the key retired last", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.toggleKeyWriteLine,
                                        with: "writeStored: { defaults.set($0, forKey: RetiredDefaultsKey.remoteApprovalsSendingEnabled) },") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.writeStoredFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Vacuity: the pinned sites are in the toggle's file.
        let text: String = ApprovalChannelStructureTests.text(toggle, in: sources)
        let tally: [String: Int] = ApprovalRecordPathStructureTests.siteTally(#"\bwriteStored\b"#, in: text)
        #expect(tally == Self.writeStoredSites[toggle], "vacuity: \(tally)")
        // Over-match controls: names that only contain the pinned word, and
        // comments naming it.
        let words: Sources = Self.mutate(sources, model) {
            $0 + "\nlet writeStoredCount = 1, zzWriteStored = 2, writeStoredLater = 3"
                + LidGuardStructureTests.codeOnly("\n// writeStored(true), self.writeStored = writeStored")
        }
        #expect(words.map { $0.text } != sources.map { $0.text } && Self.writeStoredFailures(words).isEmpty,
                "over-match: \(Self.writeStoredFailures(words))")
    }

    // MARK: - The retired switch keys (#316)

    /// The key the switch used before it could send is retired: named in
    /// code (as a key list's member, or as its text) at its retired
    /// declaration alone, inside `RetiredDefaultsKey`; in the key list's
    /// file at that declaration and on the retired list (`all`) alone; and
    /// the retired list is iterated by the launch's sweep alone, which
    /// deletes each key by name. The key lists are never extended, aliased
    /// or taken as a type (`keyListReach`). AMENDED (#326): so is the
    /// key it used while it could send but no answer could reach a dialog,
    /// at its own retired declaration and on the same retired list.
    static let retiredSwitchKeyPattern: String =
        #"\b(?:Retired)?DefaultsKey\s*\.\s*remoteApprovals(?:Sending)?Enabled\b|"remoteApprovals(?:Sending)?Enabled""#
    static let retiredSwitchKeyDeclaration: String = "static let remoteApprovalsEnabled = \"remoteApprovalsEnabled\""
    static let retiredSendingKeyDeclaration: String = "static let remoteApprovalsSendingEnabled = \"remoteApprovalsSendingEnabled\""
    static let retiredListLine: String =
        "static let all = [lidGuardRecipient, menuPanelStyle, remoteApprovalsEnabled, remoteApprovalsSendingEnabled]"
    static let retiredListSweep: String = "for key in RetiredDefaultsKey.all where defaults.object(forKey: key) != nil {"

    static func retiredSwitchKeyFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        failures += PairingStructureTests.appSiteFailures(retiredSwitchKeyPattern, in: sources,
                                                          allowed: [keysFile: [retiredSwitchKeyDeclaration: 1, retiredSendingKeyDeclaration: 1]],
                                                          rule: "each retired switch key is named at its retired declaration alone")
        let keyList: Sources = sources.filter { $0.name == keysFile }
        failures += PairingStructureTests.appSiteFailures(#"\bremoteApprovals(?:Sending)?Enabled\b"#, in: keyList,
                                                          allowed: [keysFile: [retiredSwitchKeyDeclaration: 2, retiredSendingKeyDeclaration: 2,
                                                                               retiredListLine: 2]],
                                                          rule: "the key list names each retired switch key at its declaration and on the retired list alone")
        failures += PairingStructureTests.appSiteFailures(#"\bRetiredDefaultsKey\s*\.\s*all\b"#, in: sources,
                                                          allowed: [keysFile: [retiredListSweep: 1]],
                                                          rule: "the retired list is iterated by the launch's sweep alone")
        failures += PairingStructureTests.appSiteFailures(keyListReach, in: sources, allowed: [:],
                                                          rule: "the key lists are never extended, aliased or taken as a type")
        let text: String = keyList.first?.text ?? ""
        let retired: Range<String.Index>? = text.range(of: "enum RetiredDefaultsKey {")
        let sweep: Range<String.Index>? = text.range(of: "enum DefaultsMigration {")
        for declaration in [retiredSwitchKeyDeclaration, retiredSendingKeyDeclaration] {
            let declared: Range<String.Index>? = text.range(of: declaration)
            if keyList.count != 1 || ApprovalChannelStructureTests.count(declaration, in: text) != 1 {
                failures.append("the key list's file or a retired switch key moved — the pin would be vacuous")
            } else if let retired, let sweep, let declared,
                      retired.upperBound <= declared.lowerBound && declared.upperBound <= sweep.lowerBound {
                // Declared on the retired list.
            } else {
                failures.append("each retired switch key must be declared in RetiredDefaultsKey")
            }
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theRetiredSwitchKeyIsNeverRead() throws {
        let sources = try ApprovalChannelStructureTests.pathSources()
        #expect(Self.retiredSwitchKeyFailures(sources).isEmpty, "\(Self.retiredSwitchKeyFailures(sources))")
        let toggle: String = ApprovalChannelStructureTests.toggleFile
        let model: String = "MenuStateModel.swift"
        let app: String = "NapCatApp.swift"
        let keysFile: String = Self.keysFile
        var mutants: [(String, Sources)] = [
            ("the retired list extended elsewhere", Self.mutate(sources, model) {
                $0 + "\nextension RetiredDefaultsKey { static let zz = remoteApprovalsEnabled }" }),
            ("the retired list aliased", Self.mutate(sources, model) { $0 + "\ntypealias ZZKeys = RetiredDefaultsKey" }),
            ("the retired list as a type", Self.mutate(sources, model) { $0 + "\nlet zz = RetiredDefaultsKey.self" }),
            ("the retired list read elsewhere", Self.mutate(sources, app) {
                $0 + "\nfunc zz(_ d: UserDefaults) -> Any? { d.object(forKey: RetiredDefaultsKey.all[2]) }" }),
            ("the first key dropped from the retired list", Self.mutate(sources, keysFile) {
                $0.replacingOccurrences(of: Self.retiredListLine,
                                        with: "static let all = [lidGuardRecipient, menuPanelStyle, remoteApprovalsSendingEnabled]") }),
            ("the second key dropped from the retired list", Self.mutate(sources, keysFile) {
                $0.replacingOccurrences(of: Self.retiredListLine,
                                        with: "static let all = [lidGuardRecipient, menuPanelStyle, remoteApprovalsEnabled]") }),
        ]
        // Each retired key, the same plants (AMENDED, #326: for both).
        for (key, declaration) in [("remoteApprovalsEnabled", Self.retiredSwitchKeyDeclaration),
                                   ("remoteApprovalsSendingEnabled", Self.retiredSendingKeyDeclaration)] {
            mutants += [
                ("the own domain's read names \(key)", Self.mutate(sources, toggle) {
                    $0.replacingOccurrences(of: "persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsAnswersEnabled]",
                                            with: "persistentDomain(forName: domain)?[RetiredDefaultsKey.\(key)]") }),
                ("the search list's read names \(key)", Self.mutate(sources, toggle) {
                    $0.replacingOccurrences(of: "searched: defaults.object(forKey: DefaultsKey.remoteApprovalsAnswersEnabled))",
                                            with: "searched: defaults.object(forKey: RetiredDefaultsKey.\(key)))") }),
                ("\(key)'s text in the toggle's file", Self.mutate(sources, toggle) { $0 + "\nlet zz = \"\(key)\"" }),
                ("\(key)'s raw text in the toggle's file", Self.mutate(sources, toggle) { $0 + "\nlet zz = #\"\(key)\"#" }),
                ("a read of \(key) in the app delegate", Self.mutate(sources, app) {
                    $0 + "\nfunc zz(_ d: UserDefaults) -> Any? { d.object(forKey: RetiredDefaultsKey.\(key)) }" }),
                ("a read of \(key) in the app delegate, spaced", Self.mutate(sources, app) {
                    $0 + "\nfunc zz(_ d: UserDefaults) -> Any? { d.object(forKey: RetiredDefaultsKey\n    .\(key)) }" }),
                ("a read of \(key) as a live key", Self.mutate(sources, app) {
                    $0 + "\nfunc zz(_ d: UserDefaults) -> Any? { d.object(forKey: DefaultsKey.\(key)) }" }),
                ("a write of \(key) in the model", Self.mutate(sources, model) {
                    $0 + "\nfunc zz(_ d: Store) { d.set(true, forKey: RetiredDefaultsKey.\(key)) }" }),
                ("an alias of \(key) in the retired list", Self.mutate(sources, keysFile) {
                    $0.replacingOccurrences(of: declaration, with: declaration + "\n    static let zz = \(key)") }),
                ("\(key) declared on the live list", Self.mutate(sources, keysFile) {
                    $0.replacingOccurrences(of: "    " + declaration + "\n", with: "")
                        .replacingOccurrences(of: Self.toggleKeyDeclaration, with: Self.toggleKeyDeclaration + "\n    " + declaration) }),
            ]
        }
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.retiredSwitchKeyFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Over-match controls: the model's own `remoteApprovalsEnabled`
        // property and its uses, and a comment naming the retired keys.
        let controls: Sources = Self.mutate(sources, model) {
            $0 + "\nvar zzEnabled: Bool { remoteApprovalsEnabled }\nfunc zz(_ m: MenuStateModel) -> Bool { m.remoteApprovalsEnabled }"
                + LidGuardStructureTests.codeOnly("\n// RetiredDefaultsKey.remoteApprovalsEnabled, \"remoteApprovalsEnabled\", "
                                                  + "RetiredDefaultsKey.remoteApprovalsSendingEnabled, \"remoteApprovalsSendingEnabled\", "
                                                  + "RetiredDefaultsKey.all")
        }
        #expect(controls.map { $0.text } != sources.map { $0.text } && Self.retiredSwitchKeyFailures(controls).isEmpty,
                "over-match: \(Self.retiredSwitchKeyFailures(controls))")
    }

    // MARK: - Who calls the owner's switch (#213)

    /// The owner's switch is the toggle's `setEnabled`: called by the
    /// model's forwarder and by Unpair's kill switch (off), and the
    /// forwarder by the two switch bindings, the panel's and Settings'. The
    /// name `setEnabled` is shared with three other switches, so each of
    /// its sites in the four targets is pinned, by path and line.
    static let switchCallerSites: [(pattern: String, allowed: [String: [String: Int]], rule: String)] = [
        (#"\bsetEnabled\b"#, [
            ApprovalChannelStructureTests.toggleFile: [setEnabledHead: 1],
            "MenuStateModel.swift": ["remoteApprovals?.setEnabled(enabled)": 1, "loginItem?.setEnabled(enabled)": 1,
                                     "func setLimitEnabled(_ enabled: Bool) { limiter.setEnabled(enabled) }": 1],
            // AMENDED (the Replies switch, deliberate): Unpair's off ends
            // Replies first, on the same line.
            "PairingController.swift": [PairingStructureTests.killSwitchLine: 1],
            "MenuContentView.swift": ["lidGuard.setEnabled(enabled)": 1],
            "ChargeLimiter.swift": ["func setEnabled(_ newValue: Bool) {": 1],
            "LidGuardController.swift": ["func setEnabled(_ enabled: Bool) {": 1],
            "LoginItemController.swift": ["func setEnabled(_ enabled: Bool) {": 1]],
         "the owner's switch is called by the model's forwarder and Unpair's off alone; every other site is another switch's"),
        (#"\bsetRemoteApprovalsEnabled\b"#, [
            "MenuStateModel.swift": ["func setRemoteApprovalsEnabled(_ enabled: Bool) {": 1],
            "MenuPanelView.swift": ["set: { model.setRemoteApprovalsEnabled($0) }": 1],
            "SettingsPanes.swift": ["set: { model.setRemoteApprovalsEnabled($0) }": 1]],
         "the model's forwarder is called by the two switch bindings alone"),
    ]
    /// The two switch bindings, whole: each is built inline as its switch's
    /// argument, bound to no name, once in its file, so nothing but the
    /// switch itself can write it.
    static let switchBindings: [(file: String, whole: String)] = [
        ("MenuPanelView.swift", "Toggle(MenuStateModel.remoteApprovalsToggleTitle, isOn: Binding( get: { model.remoteApprovalsEnabled },"
            + " set: { model.setRemoteApprovalsEnabled($0) } ))"),
        ("SettingsPanes.swift", "Toggle(MenuStateModel.remoteApprovalsSettingsToggleTitle, isOn: Binding( get: { isOn },"
            + " set: { model.setRemoteApprovalsEnabled($0) } ))"),
    ]
    /// The actions of the other switches whose call lines are pinned above,
    /// whole, so each call's receiver is that switch's own controller.
    static let otherSwitchActions: [(file: String, head: String, body: String)] = [
        ("MenuStateModel.swift", "func setLaunchAtLogin(_ enabled: Bool) {", "loginItem?.setEnabled(enabled) refresh()"),
        ("MenuContentView.swift", "private func toggleLidAlert(_ enabled: Bool) {",
         "guard let lidGuard else { return } lidGuard.setEnabled(enabled)"
            + " if enabled, lidGuard.armingState == .needsTestSend { lidGuard.sendTestMessage() } model.refresh()"),
    ]
    /// The receivers the pinned calls name, each declared in its file
    /// exactly as pinned: every line of that file that declares the name
    /// with `let` or `var` is pinned, so a receiver rebound at member
    /// scope, or its declaration renamed away, fails.
    static let switchReceivers: [(file: String, name: String, bindings: [String: Int])] = [
        ("MenuStateModel.swift", "remoteApprovals", ["private let remoteApprovals: RemoteApprovalsController?": 1,
                                                     "static let remoteApprovals = \"checkmark.shield\"": 1]),
        ("MenuStateModel.swift", "loginItem", ["private let loginItem: LoginItemController?": 1]),
        ("MenuStateModel.swift", "limiter", ["private let limiter: ChargeLimiter": 1]),
        ("MenuContentView.swift", "lidGuard", ["private let lidGuard: LidGuardController?": 1, "guard let lidGuard else { return }": 3]),
    ]
    static func receiverBinding(_ name: String) -> String { #"\b(?:let|var)\b[^=\n{]*\b"# + name + #"\b"# }

    static func switchCallerFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (pattern, allowed, rule) in switchCallerSites {
            failures += PairingStructureTests.appSiteFailures(pattern, in: sources, allowed: allowed, rule: rule)
        }
        for (file, whole) in switchBindings {
            let flat: String = MenuPanelStructureTests.flat(ApprovalChannelStructureTests.text(file, in: sources))
            if ApprovalChannelStructureTests.count(whole, in: flat) != 1 {
                failures.append("the switch's binding in \(file) is built inline as the switch's argument, bound to no name — exactly as pinned")
            }
        }
        for (file, head, body) in otherSwitchActions {
            let text: String = ApprovalChannelStructureTests.text(file, in: sources)
            let found: String? = PhoneTransportStructureTests.body(after: head, in: text).map { MenuPanelStructureTests.flat($0) }
            if ApprovalChannelStructureTests.count(head, in: text) != 1 || found != body {
                failures.append("'\(head)' in \(file) calls its own switch's controller alone — exactly as pinned")
            }
        }
        for (file, name, bindings) in switchReceivers {
            let named: Sources = sources.filter { $0.name == file }
            if named.count != 1 { failures.append("\(file) moved — the receiver pin for '\(name)' would be vacuous") }
            failures += PairingStructureTests.appSiteFailures(receiverBinding(name), in: named, allowed: [file: bindings],
                                                              rule: "the receiver '\(name)' is declared as pinned, and declared with let or var nowhere else in its file")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theOwnersSwitchCallersArePinned() throws {
        let sources = try ApprovalChannelStructureTests.pathSources()
        #expect(Self.switchCallerFailures(sources).isEmpty, "\(Self.switchCallerFailures(sources))")
        let toggle: String = ApprovalChannelStructureTests.toggleFile
        let model: String = "MenuStateModel.swift"
        let app: String = "NapCatApp.swift"
        let call: String = "func zz(_ t: RemoteApprovalsController) { t.setEnabled(true) }"
        let mutants: [(String, Sources)] = [
            ("a call in the app delegate after the launch read", Self.mutate(sources, app) {
                $0.replacingOccurrences(of: "approvals?.reconcile()\n", with: "approvals?.reconcile()\n        approvals?.setEnabled(true)\n") }),
            ("the forwarder called in the app delegate", Self.mutate(sources, app) {
                $0.replacingOccurrences(of: "approvals?.reconcile()\n", with: "approvals?.reconcile()\n        zzModel.setRemoteApprovalsEnabled(true)\n") }),
            ("a call in a new file", sources + [("RemoteApprovalsAutoOn.swift", call)]),
            ("a call in a new file of another target", sources + [("Sources/NapCatChannel/ZZ.swift", call)]),
            ("a call through an alias of the toggle", Self.mutate(sources, model) {
                $0 + "\nfunc zz() {\n    let t = remoteApprovals\n    t?.setEnabled(true)\n}" }),
            ("the switch taken as a value", Self.mutate(sources, model) {
                $0 + "\nfunc zz() {\n    let f = remoteApprovals?.setEnabled\n    f?(true)\n}" }),
            ("the forwarder taken as a value", Self.mutate(sources, "PairingController.swift") {
                $0 + "\nfunc zz(_ m: MenuStateModel) {\n    let f = m.setRemoteApprovalsEnabled\n    f(true)\n}" }),
            ("a backticked call", Self.mutate(sources, model) { $0 + "\nfunc zz() { remoteApprovals?.`setEnabled`(true) }" }),
            ("a call inside the toggle", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController { func zz() { setEnabled(true) } }" }),
            ("Unpair's off turned on", Self.mutate(sources, "PairingController.swift") {
                $0.replacingOccurrences(of: "remoteApprovals?.setEnabled(false)", with: "remoteApprovals?.setEnabled(true)") }),
            ("the forwarder's value fixed on", Self.mutate(sources, model) {
                $0.replacingOccurrences(of: "remoteApprovals?.setEnabled(enabled)", with: "remoteApprovals?.setEnabled(true)") }),
            ("a third binding", Self.mutate(sources, "SettingsPanes.swift") {
                $0 + "\nlet zz = Binding(get: { true },\n    set: { model.setRemoteApprovalsEnabled($0) })" }),
            ("another switch's call line, twice", Self.mutate(sources, "MenuContentView.swift") {
                $0 + "\nfunc zz() {\n    lidGuard.setEnabled(enabled)\n}" }),
            // Each binding whole, built inline and bound to no name.
            ("the panel's binding kept in a local and written as the row appears", Self.mutate(sources, "MenuPanelView.swift") {
                $0.replacingOccurrences(of: "        Toggle(MenuStateModel.remoteApprovalsToggleTitle, isOn: Binding(\n"
                                            + "            get: { model.remoteApprovalsEnabled },\n"
                                            + "            set: { model.setRemoteApprovalsEnabled($0) }\n        ))\n",
                                        with: "        let zz = Binding(\n            get: { model.remoteApprovalsEnabled },\n"
                                            + "            set: { model.setRemoteApprovalsEnabled($0) }\n        )\n"
                                            + "        return Toggle(MenuStateModel.remoteApprovalsToggleTitle, isOn: zz)\n"
                                            + "        .onAppear { zz.wrappedValue = true }\n") }),
            ("the panel's binding a member of its switch, written elsewhere", Self.mutate(Self.mutate(sources, "MenuPanelView.swift") {
                $0.replacingOccurrences(of: "    var body: some View {\n        Toggle(MenuStateModel.remoteApprovalsToggleTitle, isOn: Binding(\n"
                                            + "            get: { model.remoteApprovalsEnabled },\n"
                                            + "            set: { model.setRemoteApprovalsEnabled($0) }\n        ))\n",
                                        with: "    var zzSwitch: Binding<Bool> {\n        Binding(\n"
                                            + "            get: { model.remoteApprovalsEnabled },\n"
                                            + "            set: { model.setRemoteApprovalsEnabled($0) }\n        )\n    }\n\n"
                                            + "    var body: some View {\n"
                                            + "        Toggle(MenuStateModel.remoteApprovalsToggleTitle, isOn: zzSwitch)\n") }, "MenuContentView.swift") {
                $0 + "\nfunc zz(_ model: MenuStateModel) { RemoteApprovalsToggle(model: model).zzSwitch.wrappedValue = true }" }),
            ("the Settings binding kept in a local and written as the row appears", Self.mutate(sources, "SettingsPanes.swift") {
                $0.replacingOccurrences(of: "            VStack(alignment: .leading, spacing: PanelMetrics.tight) {\n"
                                            + "                Toggle(MenuStateModel.remoteApprovalsSettingsToggleTitle, isOn: Binding(\n"
                                            + "                    get: { isOn },\n"
                                            + "                    set: { model.setRemoteApprovalsEnabled($0) }\n                ))\n",
                                        with: "            let zz = Binding(\n                    get: { isOn },\n"
                                            + "                    set: { model.setRemoteApprovalsEnabled($0) }\n                )\n"
                                            + "            VStack(alignment: .leading, spacing: PanelMetrics.tight) {\n"
                                            + "                Toggle(MenuStateModel.remoteApprovalsSettingsToggleTitle, isOn: zz)\n"
                                            + "                .onAppear { zz.wrappedValue = true }\n") }),
            // Each other switch's action whole: its receiver is its own.
            ("Launch at Login's receiver renamed onto the switch", Self.mutate(sources, model) {
                $0.replacingOccurrences(of: "    func setLaunchAtLogin(_ enabled: Bool) {\n",
                                        with: "    func setLaunchAtLogin(_ enabled: Bool) {\n        let loginItem = remoteApprovals\n") }),
            ("the lid alert's receiver renamed onto the switch", Self.mutate(sources, "MenuContentView.swift") {
                $0.replacingOccurrences(of: "        guard let lidGuard else { return }\n        lidGuard.setEnabled(enabled)\n"
                                            + "        if enabled, lidGuard.armingState == .needsTestSend {\n"
                                            + "            lidGuard.sendTestMessage()\n        }\n",
                                        with: "        guard let lidGuard = remoteApprovals else { return }\n        lidGuard.setEnabled(enabled)\n") }),
            ("a second Launch at Login action", Self.mutate(sources, model) {
                $0.replacingOccurrences(of: "    func openLoginItemsSettings() {\n",
                                        with: "    func setLaunchAtLogin(_ enabled: Bool) {\n        loginItem?.setEnabled(enabled)\n"
                                            + "        refresh()\n    }\n\n    func openLoginItemsSettings() {\n") }),
            // Each receiver declared as pinned.
            ("Launch at Login's receiver rebound at member scope", Self.mutate(sources, model) {
                $0.replacingOccurrences(of: "    private let loginItem: LoginItemController?\n",
                                        with: "    private let zzLoginItem: LoginItemController?\n"
                                            + "    private var loginItem: RemoteApprovalsController? { remoteApprovals }\n") }),
            ("the limiter's receiver rebound at member scope", Self.mutate(sources, model) {
                $0.replacingOccurrences(of: "    private let limiter: ChargeLimiter\n",
                                        with: "    private let zzLimiter: ChargeLimiter\n"
                                            + "    private lazy var limiter = remoteApprovals!\n") }),
            ("the switch's receiver rebound at member scope", Self.mutate(sources, model) {
                $0.replacingOccurrences(of: "    private let remoteApprovals: RemoteApprovalsController?\n",
                                        with: "    private var remoteApprovals: RemoteApprovalsController? { zzOther }\n") }),
            ("the lid alert's receiver rebound at member scope", Self.mutate(sources, "MenuContentView.swift") {
                $0.replacingOccurrences(of: "    private let lidGuard: LidGuardController?\n",
                                        with: "    private let zzLidGuard: LidGuardController?\n"
                                            + "    private var lidGuard: RemoteApprovalsController? { remoteApprovals }\n") }),
            ("a receiver rebound over two lines, its declaration renamed away", Self.mutate(sources, model) {
                $0.replacingOccurrences(of: "    private let loginItem: LoginItemController?\n",
                                        with: "    private let zzLoginItem: LoginItemController?\n    private var\n"
                                            + "        loginItem: RemoteApprovalsController? { remoteApprovals }\n") }),
            ("a receiver rebound in a tuple", Self.mutate(sources, model) {
                $0.replacingOccurrences(of: "    private let loginItem: LoginItemController?\n",
                                        with: "    private let (zz, loginItem): (Int, RemoteApprovalsController?) = (0, nil)\n") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.switchCallerFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Vacuity: each receiver is declared where the lock reads it.
        for (file, name, bindings) in Self.switchReceivers {
            let tally: [String: Int] = ApprovalRecordPathStructureTests.siteTally(Self.receiverBinding(name),
                                                                                 in: ApprovalChannelStructureTests.text(file, in: sources))
            #expect(tally == bindings, "vacuity: '\(name)' in \(file), \(tally)")
        }
        // Over-match controls: names that only contain a receiver's name, a
        // value read from a receiver, and comments naming a rebinding.
        let receiverWords: Sources = Self.mutate(sources, model) {
            $0 + "\nlet zzLoginItemCount = 1, limiters = 2, isRemoteApprovals = 3\nlet zz = loginItem"
                + LidGuardStructureTests.codeOnly("\n// private var loginItem: RemoteApprovalsController? { remoteApprovals }")
        }
        #expect(receiverWords.map { $0.text } != sources.map { $0.text } && Self.switchCallerFailures(receiverWords).isEmpty,
                "over-match: \(Self.switchCallerFailures(receiverWords))")
        // Vacuity: each binding and each other switch's action is where the
        // lock reads it, once.
        for (file, whole) in Self.switchBindings {
            let flat: String = MenuPanelStructureTests.flat(ApprovalChannelStructureTests.text(file, in: sources))
            #expect(ApprovalChannelStructureTests.count(whole, in: flat) == 1, "vacuity: the switch's binding in \(file)")
        }
        for (file, head, _) in Self.otherSwitchActions {
            #expect(ApprovalChannelStructureTests.count(head, in: ApprovalChannelStructureTests.text(file, in: sources)) == 1,
                    "vacuity: '\(head)' in \(file)")
        }
        // Vacuity: the launch read the first canary follows, and the switch
        // and its forwarder, are where the lock reads them.
        let appText: String = ApprovalChannelStructureTests.text(app, in: sources)
        let toggleText: String = ApprovalChannelStructureTests.text(toggle, in: sources)
        let modelText: String = ApprovalChannelStructureTests.text(model, in: sources)
        let launchRead: Int = ApprovalChannelStructureTests.count("approvals?.reconcile()\n", in: appText)
        #expect(launchRead == 1, "vacuity: the launch read is in the app delegate once")
        #expect(toggleText.contains(Self.setEnabledHead), "vacuity: the switch is in the toggle's file")
        #expect(modelText.contains("func setRemoteApprovalsEnabled(_ enabled: Bool) {"), "vacuity: the forwarder is in the model")
        // Over-match controls: names that only contain the pinned words, and
        // comments naming the calls.
        let words: Sources = Self.mutate(sources, model) {
            $0 + "\nlet setEnabledCount = 1, isSetEnabled = 2, setRemoteApprovalsEnabledLater = 3"
                + LidGuardStructureTests.codeOnly("\n// remoteApprovals?.setEnabled(true), model.setRemoteApprovalsEnabled(true)")
        }
        #expect(words.map { $0.text } != sources.map { $0.text } && Self.switchCallerFailures(words).isEmpty,
                "over-match: \(Self.switchCallerFailures(words))")
    }

    // MARK: - The remembered prompts (#312)

    /// #312: the remembered prompts' key has one reader, on the app's own
    /// domain, and one keyed write, the closure the toggle hands its one
    /// list; the reader is called once, as that list is built; the list is
    /// built once, by `makeIfEnabled`; the launch pass is declared once and
    /// called once, by the app; and no line of the record path, the host or
    /// the intake names a defaults store, so nothing on the seam's queue
    /// reads one.
    static let rememberedReadLine = "defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsRememberedPrompts]"
    static let rememberedWriteLine =
        "write: { @Sendable in UserDefaults.standard.set($0, forKey: DefaultsKey.remoteApprovalsRememberedPrompts) })"
    static let rememberedKeySites: [(pattern: String, allowed: [String: [String: Int]], rule: String)] = [
        (#"\bremoteApprovalsRememberedPrompts\b"#, [
            "DefaultsKeys.swift": ["static let remoteApprovalsRememberedPrompts = \"remoteApprovalsRememberedPrompts\"": 2],
            toggleFile: [rememberedReadLine: 1, rememberedWriteLine: 1]],
         "the remembered prompts' key is read at one line, on the app's own domain, and written at one"),
        (#"\bstoredRememberedPrompts\b"#, [
            toggleFile: ["nonisolated static func storedRememberedPrompts(_ defaults: UserDefaults, domain: String) -> Any? {": 1,
                         ApprovalRecordPathStructureTests.rememberedConstruction: 1]],
         "the reader is declared once and called once, as the one list is built"),
        (#"\bRememberedPromptList\s*(?:\.\s*init\s*)?\("#, [
            toggleFile: [ApprovalRecordPathStructureTests.rememberedConstruction: 1]],
         "the remembered list is built once, by makeIfEnabled"),
        (#"\bwithdrawRememberedPrompts\b"#, [
            toggleFile: ["func withdrawRememberedPrompts() {": 1], "NapCatApp.swift": ["approvals?.withdrawRememberedPrompts()": 1]],
         "the launch pass is declared once and called once, by the app"),
        (#"\b(?:setPersistentDomain|removePersistentDomain)\b"#, [:],
         "no whole domain is written"),
    ]
    static let noDefaultsFiles: [String] = [ApprovalRecordPathStructureTests.recordPathFile, ApprovalChannelStructureTests.hostFile,
                                             ApprovalChannelStructureTests.intakeFile]

    static func rememberedKeyFailures(_ sources: Sources) -> [String] {
        var failures: [String] = ApprovalRecordPathStructureTests.vacuityFailures(sources)
        for (pattern, allowed, rule) in rememberedKeySites {
            failures += PairingStructureTests.appSiteFailures(pattern, in: sources, allowed: allowed, rule: rule)
        }
        for name in noDefaultsFiles {
            if !sources.contains(where: { $0.name == name }) { failures.append("\(name) is not where the defaults ban looks") }
            if ApprovalChannelStructureTests.text(name, in: sources).contains("UserDefaults") {
                failures.append("'UserDefaults' in \(name) — nothing on the seam's queue reads defaults")
            }
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theRememberedPromptsHaveOneReaderAndOneWrite() throws {
        let sources = try ApprovalChannelStructureTests.sources()
        #expect(Self.rememberedKeyFailures(sources).isEmpty, "\(Self.rememberedKeyFailures(sources))")
        let toggle: String = Self.toggleFile
        let model: String = "MenuStateModel.swift"
        let mutants: [(String, Sources)] = [
            ("the key read through the search list", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.rememberedReadLine, with: "defaults.object(forKey: DefaultsKey.remoteApprovalsRememberedPrompts)") }),
            ("a second write", Self.mutate(sources, model) {
                $0 + "\nfunc zz(_ d: Store) { d.set([:], forKey: DefaultsKey.remoteApprovalsRememberedPrompts) }" }),
            ("a whole-domain write", Self.mutate(sources, toggle) {
                $0 + "\nfunc zz(_ d: Store, v: Any) { d.setPersistentDomain([\"x\": v], forName: n) }" }),
            ("a read in the record path", Self.mutate(sources, ApprovalRecordPathStructureTests.recordPathFile) {
                $0 + "\nlet zz = UserDefaults.standard.dictionary(forKey: k)" }),
            ("a read in the host", Self.mutate(sources, ApprovalChannelStructureTests.hostFile) {
                $0 + "\nlet zz = UserDefaults.standard.dictionary(forKey: k)" }),
            ("the launch call from the model", Self.mutate(sources, model) { $0 + "\nfunc zz(_ a: Spare?) { a?.withdrawRememberedPrompts() }" }),
            ("a second launch call", Self.mutate(sources, "NapCatApp.swift") {
                $0.replacingOccurrences(of: "approvals?.withdrawRememberedPrompts()\n",
                                        with: "approvals?.withdrawRememberedPrompts()\n        approvals?.withdrawRememberedPrompts()\n") }),
            ("a second list in the toggle", Self.mutate(sources, toggle) { $0 + "\nlet zz = RememberedPromptList(nil, write: { _ in })" }),
            ("a second list, init-spelled", Self.mutate(sources, model) { $0 + "\nlet zz = RememberedPromptList.init(nil, write: { _ in })" }),
            ("the reader called twice", Self.mutate(sources, toggle) {
                $0 + "\nlet zz = Self.storedRememberedPrompts(d, domain: n)" }),
            ("the key's write on another line", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: Self.rememberedWriteLine,
                                        with: "write: { @Sendable in UserDefaults.standard.set($0, forKey: DefaultsKey.remoteApprovalsPromptLifetimeSeconds) })\n"
                                            + "let zz = DefaultsKey.remoteApprovalsRememberedPrompts") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.rememberedKeyFailures(mutant).isEmpty, "canary '\(name)' passed the lock")
        }
        // Over-match controls: names that only contain the pinned ones, and a
        // comment naming them.
        let controls: Sources = Self.mutate(sources, model) {
            $0 + "\nlet zzRemoteApprovalsRememberedPromptsCount = 0, storedRememberedPromptsSeen = false, rememberedPromptLists = 1"
                + LidGuardStructureTests.codeOnly("\n// DefaultsKey.remoteApprovalsRememberedPrompts, RememberedPromptList(nil), withdrawRememberedPrompts()")
        }
        #expect(controls.map { $0.text } != sources.map { $0.text } && Self.rememberedKeyFailures(controls).isEmpty,
                "over-match: \(Self.rememberedKeyFailures(controls))")
    }

    // MARK: - The remembered reply record names (#388)

    /// #388: the remembered reply names' key is named on its declaration, on
    /// the one line that reads it, from the app's own persistent domain, and
    /// on the one line that writes it, both in the Replies wiring.
    // AMENDED (#388, deliberate): the read and the write join (was: its
    // declaration alone).
    static let rememberedRepliesDeclaration = "static let remoteApprovalsRememberedReplies = \"remoteApprovalsRememberedReplies\""
    static let rememberedRepliesSites: [(pattern: String, allowed: [String: [String: Int]], rule: String)] = [
        (#"\bremoteApprovalsRememberedReplies\b"#, [
            "DefaultsKeys.swift": [rememberedRepliesDeclaration: 2],
            RepliesStructureTests.switchFile: [RepliesStructureTests.namesReadLine: 1, RepliesStructureTests.namesKeepLine: 1]],
         "the remembered reply names' key is named on its declaration, its one read and its one write alone"),
    ]

    static func rememberedRepliesFailures(_ sources: Sources) -> [String] {
        let isDeclared: Bool = ApprovalChannelStructureTests.text("DefaultsKeys.swift", in: sources).contains(rememberedRepliesDeclaration)
        var failures: [String] = isDeclared ? [] : ["the remembered reply names' key is not where the pin looks — it would be vacuous"]
        for (pattern, allowed, rule) in rememberedRepliesSites {
            failures += PairingStructureTests.appSiteFailures(pattern, in: sources, allowed: allowed, rule: rule)
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func theRememberedReplyNamesKeyIsReadOnOneLineAndWrittenOnOne() throws {
        let sources = try ApprovalRecordPathStructureTests.uncutPathSources()
        #expect(Self.rememberedRepliesFailures(sources).isEmpty, "\(Self.rememberedRepliesFailures(sources))")
        let mutants: [(String, Sources)] = [
            ("the key read through the search list", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nfunc zz(_ d: Store) -> Any? { d.object(forKey: DefaultsKey.remoteApprovalsRememberedReplies) }" }),
            ("a second write", Self.mutate(sources, "RepliesController.swift") {
                $0 + "\nfunc zz(_ d: Store) { d.set([], forKey: DefaultsKey.remoteApprovalsRememberedReplies) }" }),
            ("the key by its text", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet zz = \"remoteApprovalsRememberedReplies\"" }),
            ("the key named by the names' store", Self.mutate(sources, "ReplyRecordNames.swift") {
                $0 + "\nlet zz = DefaultsKey.remoteApprovalsRememberedReplies" }),
            ("the read taken from the search list", Self.mutate(sources, RepliesStructureTests.switchFile) {
                $0.replacingOccurrences(of: RepliesStructureTests.namesReadLine, with: "defaults.object(forKey: DefaultsKey.remoteApprovalsRememberedReplies)") }),
            ("the declaration gone", Self.mutate(sources, "DefaultsKeys.swift") {
                $0.replacingOccurrences(of: Self.rememberedRepliesDeclaration, with: "") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.rememberedRepliesFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        // Over-match controls: a name that only contains the key's, and a
        // whole-line comment naming it.
        let controls: Sources = Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nlet zzremoteApprovalsRememberedRepliesCount = 0"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never DefaultsKey.remoteApprovalsRememberedReplies")
        }
        #expect(controls.map { $0.text } != sources.map { $0.text } && Self.rememberedRepliesFailures(controls).isEmpty,
                "over-match: \(Self.rememberedRepliesFailures(controls))")
    }

    // MARK: - The S2 tests touch nothing live

    /// The S2 test files that run anything (this file only reads sources).
    /// AMENDED (#379, deliberate): and the reply link host's two, which bind
    /// and connect under a per-test temporary root alone. AMENDED (the
    /// Replies switch, deliberate): and its six, likewise. AMENDED (#388,
    /// deliberate): and the remembered reply names', the status desk's and the
    /// offer flow's. AMENDED (#395, deliberate): and the reply rounds'
    /// and a reply's delivery's.
    static let s2TestFiles = ["RemoteApprovalsPolicyTests.swift", "RemoteApprovalsControllerTests.swift",
                              "RemoteApprovalsPresentationTests.swift", "WaitingPromptContextTests.swift",
                              "ApprovalSecretsFailClosedTests.swift", "ApprovalSeamLimitsTests.swift",
                              "ApprovalSeamDeadlineTests.swift", "ChannelPolicyProbeBoundsTests.swift",
                              "ApprovalSeamHostLifetimeTests.swift", "ApprovalSeamCloseTests.swift",
                              "ReplyLinkHostTests.swift", "ReplyLinkHostStructureTests.swift",
                              "RepliesPolicyTests.swift", "RepliesControllerTests.swift", "RepliesStructureTests.swift",
                              "RepliesPairingTests.swift", "RepliesStopTests.swift", "RepliesPresentationTests.swift",
                              "ReplyRecordNamesTests.swift", "ReplyStatusDeskTests.swift", "ReplyOfferFlowTests.swift",
                              "ReplyRoundsTests.swift", "ReplyDeliveryStopTests.swift"]

    /// S1's list (it bans any defaults store at all), plus what S2 could
    /// reach: the toggle's production factory (it resolves the real socket
    /// path and reads the real defaults), the real keychain, and the real
    /// Application Support folders.
    static let liveTokens = ApprovalChannelStructureTests.liveTokens
        // The keychain names are split so no test file spells them
        // (KeychainTopicStoreTests.noTestFileCanReachTheRealKeychain).
        + ["makeIfEnabled(", "login" + "Keychain", "Sec" + "Item", "/Library/Application Support", "~/Library"]

    static func liveFailures(_ tests: Sources) -> [String] {
        tests.flatMap { name, text in
            liveTokens.filter { text.contains($0) }.map { "'\($0)' in \(name) — S2 tests touch nothing live" }
        }
    }

    @Test func theS2TestsTouchNothingLive() throws {
        let directory = LidGuardStructureTests.repoRoot().appendingPathComponent("Tests/NapCatTests")
        let tests: Sources = try Self.s2TestFiles.map {
            ($0, LidGuardStructureTests.codeOnly(try String(contentsOf: directory.appendingPathComponent($0), encoding: .utf8)))
        }
        #expect(tests.allSatisfy { !$0.text.isEmpty }, "vacuity: every listed file was read")
        #expect(Self.liveFailures(tests).isEmpty, "\(Self.liveFailures(tests))")
        for planted in ["let c = RemoteApprovalsController.makeIfEnabled(debugBattery: false, lidGuard: l)",
                        "let d = UserDefaults.standard", "let k = KeychainTopicStore." + "login" + "Keychain",
                        "let p = Process()", "let f = ChannelPolicyProbe.probe()",
                        "let s = SeamPaths.socketPath(home: h)"] {
            let mutant = tests.map { $0.name == "RemoteApprovalsControllerTests.swift" ? ($0.name, $0.text + "\n" + planted) : $0 }
            #expect(!Self.liveFailures(mutant).isEmpty, "canary '\(planted)' was NOT caught")
        }
    }
}
