// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat
import NapCatWire

/// #215: the paired hold (#205) — `RemoteApprovalsHold` and
/// `RemoteApprovalsPolicy.hold` — shapes the Remote approvals row's caption
/// alone. Its type and its call are named at their sites today and nowhere
/// else: the policy declares both, and the model's caption calls the hold
/// and takes its answer. The remote-approvals controller names neither, so
/// the hold decides nothing the toggle does; arming stays the arming check's
/// alone. And a switch-on made after a quit stays stored as chosen: it is
/// what the next launch reads.
struct RemoteApprovalsHoldTests {
    typealias Sources = ApprovalChannelStructureTests.Sources

    // MARK: - The hold's sites

    static let policyFile: String = "RemoteApprovalsPolicy.swift"
    static let modelFile: String = "MenuStateModel.swift"
    static let toggleFile: String = ApprovalChannelStructureTests.toggleFile

    /// The hold's type, by name.
    static let typePattern: String = #"\bRemoteApprovalsHold\b"#
    /// The hold's call: a member named `hold` (a call or an unapplied
    /// reference, however spaced), or `hold(` with no receiver.
    static let callPattern: String = #"\.\s*hold\b|\bhold\s*\("#

    static let typeLine: String = "enum RemoteApprovalsHold: Equatable, Sendable {"
    static let declarationLine: String = "static func hold(enabled: Bool, paired: Bool, recordPath: Bool) -> RemoteApprovalsHold? {"
    static let captionCallLine: String = "Self.remoteApprovalsStatus(phase: remoteApprovalsPhase, hold: RemoteApprovalsPolicy.hold("
    static let captionHead: String =
        "nonisolated static func remoteApprovalsStatus(phase: RemoteApprovalsPhase, hold: RemoteApprovalsHold?) -> PanelLine {"

    /// Every line naming the hold's type: its declaration and the hold's in
    /// the policy, and the caption's parameter in the model.
    static let typeSites: [String: [String: Int]] = [
        policyFile: [typeLine: 1, declarationLine: 1],
        modelFile: [captionHead: 1],
    ]
    /// Every line naming the hold's call: its declaration in the policy, and
    /// the caption's one call in the model.
    static let callSites: [String: [String: Int]] = [
        policyFile: [declarationLine: 1],
        modelFile: [captionCallLine: 1],
    ]

    static func holdFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        failures += PairingStructureTests.appSiteFailures(typePattern, in: sources, allowed: typeSites,
                                                          rule: "the hold's type is declared in the policy and taken by the caption alone")
        failures += PairingStructureTests.appSiteFailures(callPattern, in: sources, allowed: callSites,
                                                          rule: "the hold is declared in the policy and called by the caption alone")
        let toggle: Sources = sources.filter { $0.name == toggleFile }
        if toggle.count != 1 || !toggle[0].text.contains("final class RemoteApprovalsController {") {
            failures.append("the controller's file is read once, by its name in Sources/NapCat")
        }
        failures += PairingStructureTests.appSiteFailures(typePattern + "|" + callPattern, in: toggle, allowed: [:],
                                                          rule: "the remote-approvals controller names neither the hold's type nor its call")
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    /// The hold's type and its call are named at their sites alone (read
    /// by path: a file of a pinned name in another target is not the
    /// pinned one), and the controller names neither. Each canary is
    /// caught: the type or the call in the controller, however spelled,
    /// the caption's call moved into it, a wrapper or a second call
    /// elsewhere, a renamed declaration, and a namesake in another target.
    /// Over-match controls: a comment naming the hold, names that only
    /// contain its names, and re-indented sites.
    @Test func thePairedHoldStaysOutOfTheController() throws {
        let sources: Sources = try ApprovalChannelStructureTests.pathSources()
        #expect(Self.holdFailures(sources).isEmpty, "\(Self.holdFailures(sources))")
        let toggle: String = Self.toggleFile
        let model: String = Self.modelFile
        let policy: String = Self.policyFile
        let listenGuard: String = "        guard state.enabled else { return }\n"
        let captionCall: String = "        " + Self.captionCallLine + "\n"
        let declaration: String = "    " + Self.declarationLine + "\n"
        for (file, anchor) in [(toggle, listenGuard), (model, captionCall), (policy, declaration)] {
            #expect(ApprovalChannelStructureTests.count(anchor, in: ApprovalChannelStructureTests.text(file, in: sources)) == 1,
                    "vacuity: '\(anchor.prefix(50))' is in \(file) once")
        }
        #expect(sources.contains { $0.name == ApprovalChannelStructureTests.stateMachinePath },
                "vacuity: the other targets are read, by path")
        let call: String = "RemoteApprovalsPolicy.hold(enabled: true, paired: true, recordPath: true)"
        let inController: [(String, Sources)] = [
            ("the type held by the controller", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsController { var zzHeld: RemoteApprovalsHold? { nil } }" }),
            ("the type behind backticks", Self.mutate(sources, toggle) { $0 + "\nlet zz: `RemoteApprovalsHold`? = nil" }),
            ("the type under an alias", Self.mutate(sources, toggle) { $0 + "\ntypealias ZZHold = RemoteApprovalsHold" }),
            ("the hold gating the listen", Self.mutate(sources, toggle) {
                $0.replacingOccurrences(of: listenGuard, with: "        guard state.enabled, RemoteApprovalsPolicy.hold("
                                            + "enabled: true, paired: true, recordPath: recordPathFact()) == nil else { return }\n") }),
            ("the hold called, spaced", Self.mutate(sources, toggle) {
                $0 + "\nlet zz = RemoteApprovalsPolicy . hold (enabled: true, paired: true, recordPath: true)" }),
            ("the hold unapplied", Self.mutate(sources, toggle) { $0 + "\nlet zz = RemoteApprovalsPolicy.hold" }),
            ("the hold behind backticks", Self.mutate(sources, toggle) {
                $0 + "\nlet zz = RemoteApprovalsPolicy.`hold`(enabled: true, paired: true, recordPath: true)" }),
            ("the hold behind a block comment", Self.mutate(sources, toggle) {
                $0 + "\nlet zz = RemoteApprovalsPolicy./* x */hold(enabled: true, paired: true, recordPath: true)" }),
            ("the hold called bare, in an extension of the policy", Self.mutate(sources, toggle) {
                $0 + "\nextension RemoteApprovalsPolicy { static func zz() -> Bool { hold(enabled: true, paired: true, recordPath: true) == nil } }" }),
            ("the caption's call moved into the controller", Self.mutate(Self.mutate(sources, model) {
                $0.replacingOccurrences(of: "hold: RemoteApprovalsPolicy.hold(", with: "hold: RemoteApprovalsController.zzHold(")
            }, toggle) {
                $0 + "\nextension RemoteApprovalsController { nonisolated static func zzHold(enabled: Bool, paired: Bool, "
                    + "recordPath: Bool) -> Bool { RemoteApprovalsPolicy.hold(enabled: enabled, paired: paired, recordPath: recordPath) == nil } }" }),
        ]
        for (name, mutant) in inController {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(ApprovalChannelStructureTests.names(Self.holdFailures(mutant), toggle),
                    "canary '\(name)' left no failure naming the controller")
        }
        let elsewhere: [(String, String, Sources)] = [
            ("a wrapper the controller could call", "SettingsContent.swift", Self.mutate(sources, "SettingsContent.swift") {
                $0 + "\nenum ZZ { static func zz() -> Bool { " + call + " == nil } }" }),
            ("the type named in the app", "NapCatApp.swift", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet zz: RemoteApprovalsHold? = .notPaired" }),
            ("a second call in the model", model, Self.mutate(sources, model) {
                $0 + "\nextension MenuStateModel { var zzHeld: Bool { " + call + " != nil } }" }),
            ("a second hold in the policy", policy, Self.mutate(sources, policy) {
                $0 + "\nextension RemoteApprovalsPolicy { static func zz() -> Bool { Self.hold(enabled: true, paired: true, recordPath: true) == nil } }" }),
            ("the hold's declaration gone", policy, Self.mutate(sources, policy) {
                $0.replacingOccurrences(of: "static func hold(", with: "static func zzHold(") }),
            ("a namesake of the policy in another target", "Sources/NapCatSeam/" + policy,
             ApprovalChannelStructureTests.inserting(sources, "Sources/NapCatSeam/" + policy, Self.typeLine + "\n" + Self.declarationLine + "\n")),
            ("a namesake of the controller in another target", "Sources/NapCatWire/" + toggle,
             ApprovalChannelStructureTests.inserting(sources, "Sources/NapCatWire/" + toggle, "let zz = " + call + "\n")),
        ]
        for (name, file, mutant) in elsewhere {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(ApprovalChannelStructureTests.names(Self.holdFailures(mutant), file),
                    "canary '\(name)' left no failure naming \(file)")
        }
        // Over-match controls: a comment naming the hold, stripped as the
        // sources are; names that only contain its names; and re-indented
        // sites, with blanks around them.
        let comment: String = LidGuardStructureTests.codeOnly(
            "\n// never RemoteApprovalsHold, never " + call + "\nlet zz = 1 // RemoteApprovalsPolicy.hold(\n")
        let controls: Sources = Self.mutate(Self.mutate(Self.mutate(sources, toggle) {
            $0 + comment + "\nlet remoteApprovalsHoldCount = 0, zzRemoteApprovalsHolds = 1, zzHolder = Holder.holder"
                + "\nfunc zzWithhold() -> Int { withhold(threshold(holdForRateLimit(1))) }"
        }, model) {
            $0.replacingOccurrences(of: captionCall, with: "\n            " + Self.captionCallLine + " \t\n\n")
        }, policy) {
            $0.replacingOccurrences(of: declaration, with: "\n\t" + Self.declarationLine + "\n")
        }
        #expect(controls.map { $0.text } != sources.map { $0.text } && Self.holdFailures(controls).isEmpty,
                "over-match: \(Self.holdFailures(controls))")
    }

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        ApprovalChannelStructureTests.mutate(sources, name, transform)
    }

    // MARK: - A switch-on after a quit

    /// The toggle as it stood when NapCat quit.
    enum BeforeTheQuit: String, CaseIterable, Sendable {
        /// Off since launch: nothing stored.
        case offSinceLaunch
        /// On at launch, then the owner's off (kept).
        case ownersOff
        /// On: its socket could not be opened, so nothing listens (the
        /// test host's path is one no socket can take: nothing is made).
        case switchedOn
    }

    /// A quit is final: a switch-on made after it starts nothing, and is
    /// written once, as chosen, and never written back. It stays stored
    /// through what NapCat still does after the quit (a refresh, a
    /// reconcile, a second quit), and the next launch reads it as on.
    @Test(arguments: BeforeTheQuit.allCases)
    @MainActor func aSwitchOnAfterAQuitStaysStoredAsChosen(_ before: BeforeTheQuit) {
        let world = RemoteApprovalsQuitWorld(stored: before == .offSinceLaunch ? nil : true)
        let latch = RemoteApprovalsLatch()
        let controller = world.launch(latch: latch)
        controller.reconcile()
        if before == .ownersOff { controller.setEnabled(false) }
        #expect(controller.enabled == (before == .switchedOn), "vacuity: \(before) before the quit")
        #expect(controller.state.offKept == (before == .ownersOff))
        #expect(world.hostsBuilt == (before == .offSinceLaunch ? 0 : 1))
        controller.shutdown()
        #expect(controller.phase == .off && controller.state.shutDown && !latch.isLatchedOn)
        let writesAtQuit: Int = world.writes.count
        let hostsAtQuit: Int = world.hostsBuilt
        let probesAtQuit: Int = world.probes
        let auditsAtQuit: Int = world.audits.count

        controller.setEnabled(true)
        #expect(Array(world.writes.dropFirst(writesAtQuit)) == [true], "written once, as chosen, never written back")
        #expect(world.stored as? Bool == true, "a switch-on after the quit is stored as chosen")
        #expect(controller.phase == .off && !latch.isLatchedOn, "nothing starts after the quit")
        #expect(world.hostsBuilt == hostsAtQuit, "no host is built after the quit")
        #expect(world.probes == probesAtQuit, "no probe runs after the quit")
        #expect(world.audits.count == auditsAtQuit, "nothing is audited after the quit")

        controller.refresh()
        controller.reconcile()
        controller.shutdown()
        #expect(Array(world.writes.dropFirst(writesAtQuit)) == [true], "nothing after the quit writes it again")
        #expect(world.stored as? Bool == true, "it stays stored as chosen")
        #expect(controller.phase == .off && !latch.isLatchedOn)
        #expect(world.hostsBuilt == hostsAtQuit)
        #expect(world.probes == probesAtQuit)
        #expect(world.audits.count == auditsAtQuit)

        // The next launch reads it as on.
        let nextLatch = RemoteApprovalsLatch()
        let next = world.launch(latch: nextLatch)
        next.reconcile()
        #expect(next.enabled, "the next launch reads the switch-on")
        #expect(world.hostsBuilt == hostsAtQuit + 1)
        #expect(world.writes.count == writesAtQuit + 1, "the launch's read writes nothing")
        next.shutdown()
        #expect(next.phase == .off && !nextLatch.isLatchedOn)
    }

    // MARK: - These tests touch nothing live

    /// This file runs the toggle, so it keeps to the approval tests' rule
    /// (no defaults, keychain, home, process, probe, CloudKit or production
    /// factory), as their own lists keep them to it.
    @Test func theseTestsTouchNothingLive() throws {
        let path: String = "Tests/NapCatTests/RemoteApprovalsHoldTests.swift"
        let text: String = LidGuardStructureTests.codeOnly(
            try String(contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent(path), encoding: .utf8))
        #expect(text.contains("struct RemoteApprovalsHoldTests {"), "vacuity: this file is read")
        #expect(ApprovalRecordPathStructureTests.liveFailures([(path, text)]).isEmpty,
                "\(ApprovalRecordPathStructureTests.liveFailures([(path, text)]))")
        let canary: String = "\nlet d = User" + "Defaults.standard"
        #expect(!ApprovalRecordPathStructureTests.liveFailures([(path, text + canary)]).isEmpty, "the canary left no failure")
    }
}

/// The toggle's world for the quit tests: the stored toggle in memory (what
/// the app's own domain holds; with nothing outside it, the search list
/// reads the same value), every value written, and counts of the hosts
/// built, the probes run and the audit events. No defaults are touched.
final class RemoteApprovalsQuitWorld {
    var stored: Any?
    private(set) var writes: [Bool] = []
    var hostsBuilt = 0
    var probes = 0
    var audits: [ApprovalAuditEvent] = []

    init(stored: Any?) { self.stored = stored }

    /// One launch's toggle over this world. Its host factory builds a test
    /// host on an empty socket path, which no socket can take: it never
    /// listens and makes nothing.
    @MainActor func launch(latch: RemoteApprovalsLatch) -> RemoteApprovalsController {
        RemoteApprovalsController(
            socketPath: "",
            latch: latch,
            readStored: { [self] in RemoteApprovalsPolicy.enabled(stored: stored, searched: stored) },
            writeStored: { [self] in
                writes.append($0)
                stored = $0
            },
            promptLifetime: PromptLifetimeInForce(RemoteApprovalsPolicy.defaultPromptLifetimeSeconds),
            readPromptLifetime: { RemoteApprovalsPolicy.defaultPromptLifetimeSeconds },
            writePromptLifetime: { _ in },
            withdrawRemembered: {},
            recordPath: { false },
            stopGate: StopGates.inMemory(),
            deleteStop: { $0(false) },
            readStop: { $0(.unreached) },
            makeHost: { [self] path in
                hostsBuilt += 1
                return ApprovalSeamHost(socketPath: path, armed: { false }, secrets: { nil },
                                        records: RemoteApprovalsQuitSink(), audit: { _ in })
            },
            probe: { [self] in
                probes += 1
                return .noFilePolicy
            },
            audit: { [self] in audits.append($0) })
    }
}

/// A record sink no prompt reaches: the test host is never armed and never
/// listens.
final class RemoteApprovalsQuitSink: ApprovalRecordSink {
    func save(_ id: PromptID, tool: ApprovalTool, inputPreview: String, expiresAt: Int) {}
    func retract(_ id: PromptID) {}
    func supersedeWaitingAlert(_ id: PromptID) {}
}
