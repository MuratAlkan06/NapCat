// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import Testing
@testable import NapCat
@testable import NapCatChannel
@testable import NapCatSeam
@testable import NapCatWire

/// Collects values delivered on another queue, with a bounded wait (slice
/// S2's own, so these tests do not lean on the S1 seam files' helpers).
///
/// A wait for something that MUST arrive returns the moment it does, so its
/// deadline is generous (`arrivalSeconds`): on a loaded CI VM a socket's
/// close or a frame can take seconds to reach its read source (#129). Only
/// the waits that prove something does NOT happen are short.
final class ApprovalsInbox<Value>: @unchecked Sendable {
    static var arrivalSeconds: Double { 30 }

    private let lock = NSLock()
    private let arrived = DispatchSemaphore(value: 0)
    private var values: [Value] = []
    private var taken = 0

    func put(_ value: Value) {
        lock.lock()
        values.append(value)
        lock.unlock()
        arrived.signal()
    }

    /// The next value not yet taken, or nil after `seconds`.
    func next(within seconds: Double = arrivalSeconds) -> Value? {
        guard arrived.wait(timeout: .now() + seconds) == .success else { return nil }
        lock.lock()
        defer { lock.unlock() }
        taken += 1
        return values[taken - 1]
    }

    /// Takes values until one satisfies `match`, or nil after `seconds`.
    func next(within seconds: Double = arrivalSeconds, where match: (Value) -> Bool) -> Value? {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            let left = deadline.timeIntervalSinceNow
            guard left > 0, let value = next(within: left) else { return nil }
            if match(value) { return value }
        }
    }

    /// Everything delivered so far, taken or not.
    var all: [Value] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

/// A private scratch directory whose seam socket path fits `sun_path`.
/// Never the real Application Support directory.
final class ApprovalsScratch {
    let root: URL
    let socketPath: String

    init() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("nca-" + UUID().uuidString.prefix(8).lowercased(), isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        socketPath = root.path + "/approvals/seam.sock"
        precondition(socketPath.utf8.count < 104, "the scratch path must fit sun_path: \(socketPath)")
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    var directoryPath: String { root.path + "/approvals" }

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }
}

/// The record sink a test-built ARMED host writes to (never the app's).
final class ApprovalsRecordingSink: ApprovalRecordSink, @unchecked Sendable {
    let saved = ApprovalsInbox<PromptID>()
    let retracted = ApprovalsInbox<PromptID>()
    let superseded = ApprovalsInbox<PromptID>()

    func save(_ id: PromptID, tool: ApprovalTool, inputPreview: String, expiresAt: Int) { saved.put(id) }
    func retract(_ id: PromptID) { retracted.put(id) }
    func supersedeWaitingAlert(_ id: PromptID) { superseded.put(id) }
}

/// The roads to off whose order is proven with the seam's queue held
/// (#213): the owner's off, the quit, and a stored off read at a refresh.
enum ApprovalsOffRoad: String, CaseIterable, Sendable {
    case ownersOff, quit, storedOff
}

/// A record sink for a test-built ARMED host that reads the toggle's latch
/// as each record is withdrawn (#213).
final class ApprovalsLatchSamplingSink: ApprovalRecordSink, @unchecked Sendable {
    let latch: RemoteApprovalsLatch
    let saved = ApprovalsInbox<PromptID>()
    /// What the latch read as each record was withdrawn.
    let latchedAtRetract = ApprovalsInbox<Bool>()

    init(latch: RemoteApprovalsLatch) { self.latch = latch }

    func save(_ id: PromptID, tool: ApprovalTool, inputPreview: String, expiresAt: Int) { saved.put(id) }
    func retract(_ id: PromptID) { latchedAtRetract.put(latch.isLatchedOn) }
    func supersedeWaitingAlert(_ id: PromptID) {}
}

/// The toggle's state a test has applied and holds still, round by round
/// (#213): on or off, or nil while a switch is under way.
final class ApprovalsSwitchWindow: @unchecked Sendable {
    struct Applied: Equatable, Sendable {
        let round: Int
        let on: Bool
    }

    private let lock = NSLock()
    private var applied: Applied?

    var current: Applied? {
        lock.lock()
        defer { lock.unlock() }
        return applied
    }

    func publish(_ value: Applied?) {
        lock.lock()
        applied = value
        lock.unlock()
    }
}

/// Reads the toggle's latch in a loop on a thread of its own, never a
/// shared queue or the cooperative pool, so a loaded runner cannot leave it
/// waiting for one (#213). A read made wholly inside one applied state (the
/// same window before and after it) is reported, once per window; the
/// thread ends once stopped and reports how many reads it made.
final class ApprovalsLatchReader: @unchecked Sendable {
    struct Reading: Equatable, Sendable {
        let window: ApprovalsSwitchWindow.Applied
        let latched: Bool
    }

    let readings = ApprovalsInbox<Reading>()
    let ended = ApprovalsInbox<Int>()
    private let stopping = ApprovalsInbox<Bool>()

    init(window: ApprovalsSwitchWindow, read: @escaping @Sendable () -> Bool) {
        let thread = Thread { [readings, ended, stopping] in
            var count: Int = 0
            var reported: ApprovalsSwitchWindow.Applied?
            while stopping.all.isEmpty {
                let before: ApprovalsSwitchWindow.Applied? = window.current
                let latched: Bool = read()
                let after: ApprovalsSwitchWindow.Applied? = window.current
                count += 1
                if let before, before == after, before != reported {
                    readings.put(Reading(window: before, latched: latched))
                    reported = before
                }
                usleep(50)
            }
            ended.put(count)
        }
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    func stop() { stopping.put(true) }
}

/// The prompt lifetime a test has applied and holds still, round by round
/// (#303): nil while a change is under way.
final class ApprovalsLifetimeWindow: @unchecked Sendable {
    struct Applied: Equatable, Sendable {
        let round: Int
        let seconds: Int
    }

    private let lock = NSLock()
    private var applied: Applied?

    var current: Applied? {
        lock.lock()
        defer { lock.unlock() }
        return applied
    }

    func publish(_ value: Applied?) {
        lock.lock()
        applied = value
        lock.unlock()
    }
}

/// Reads the prompt lifetime in force in a loop on a thread of its own,
/// never a shared queue or the cooperative pool, so a loaded runner cannot
/// leave it waiting for one (#303), as `ApprovalsLatchReader` reads the
/// latch. A read made wholly inside one applied lifetime is reported, once
/// per window; once stopped, the thread reports how many reads it made and
/// every value it read, and ends.
final class ApprovalsLifetimeReader: @unchecked Sendable {
    struct Reading: Equatable, Sendable {
        let window: ApprovalsLifetimeWindow.Applied
        let seconds: Int
    }

    struct Ended: Equatable, Sendable {
        let reads: Int
        let values: Set<Int>
    }

    let readings = ApprovalsInbox<Reading>()
    let ended = ApprovalsInbox<Ended>()
    private let stopping = ApprovalsInbox<Bool>()

    init(window: ApprovalsLifetimeWindow, read: @escaping @Sendable () -> Int) {
        let thread = Thread { [readings, ended, stopping] in
            var count: Int = 0
            var values: Set<Int> = []
            var reported: ApprovalsLifetimeWindow.Applied?
            while stopping.all.isEmpty {
                let before: ApprovalsLifetimeWindow.Applied? = window.current
                let seconds: Int = read()
                let after: ApprovalsLifetimeWindow.Applied? = window.current
                count += 1
                values.insert(seconds)
                if let before, before == after, before != reported {
                    readings.put(Reading(window: before, seconds: seconds))
                    reported = before
                }
                usleep(50)
            }
            ended.put(Ended(reads: count, values: values))
        }
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    func stop() { stopping.put(true) }
}

/// The toggle over a scratch socket, an in-memory stored value and a counted
/// probe, plus a real channel relay (`napcat-channel`'s logic) that reaches
/// the toggle's host over the real seam. Claude Code's stdio, CloudKit and the
/// phone are the only things faked; no defaults, keychain or home is touched.
@MainActor
final class ApprovalsWorld {
    let scratch: ApprovalsScratch
    /// What the app's own domain holds (the toggle writes here).
    var stored: Any?
    /// What the defaults search list holds above the app's own domain (a
    /// launch argument, a managed setting, a per-host value) and below it
    /// (the global domain, a registered default); nil: nothing there (#205).
    var outranking: Any?
    var below: Any?
    /// What the search list reads: the first of the three that holds a value.
    var searched: Any? { outranking ?? stored ?? below }
    /// Every value the toggle wrote, in order.
    private(set) var writes: [Bool] = []
    /// What a write found as it was made: the value, the toggle's phase and
    /// what its latch read (#213).
    struct WriteMoment: Equatable {
        let value: Bool
        let phase: RemoteApprovalsPhase
        let latched: Bool
    }
    private(set) var writeMoments: [WriteMoment] = []
    /// The toggle's latch (#213), handed in at construction.
    let latch: RemoteApprovalsLatch
    /// While true the store keeps reading what it held: a write it does not
    /// take (#205).
    var readIgnoresWrites = false
    /// #303: what the app's own domain holds for the prompt lifetime, every
    /// value the toggle wrote there, and the lifetime in force — the cell
    /// handed to the toggle and read by its production factory's host.
    var lifetimeStored: Any?
    private(set) var lifetimeWrites: [Int] = []
    let lifetime: PromptLifetimeInForce
    var probes = 0
    var finding = ChannelPolicyFinding.noFilePolicy
    let audits = ApprovalsInbox<String>()
    /// Each time the production factory's record path asked for its
    /// database, and the scripted one it is handed (no test builds the live
    /// one): with no record path or no iPhone paired, the arming check
    /// keeps every prompt, and the host never asks.
    let databaseAsks = ApprovalsInbox<Void>()
    let database = ScriptedApprovalDatabase()
    /// #312: the production factory's remembered list, in memory (never the
    /// defaults), each value it wrote, and each launch pass the toggle ran.
    let listWrites = ApprovalsInbox<[String: Int]>()
    let remembered: RememberedPromptList
    private(set) var launchPasses = 0
    let emitted = ApprovalsInbox<String>()
    let notes = ApprovalsInbox<ChannelNote>()
    let serverQueue = DispatchQueue(label: "test.approvals.server")
    private(set) var controller: RemoteApprovalsController!
    private(set) var relay: ChannelRelay!
    /// Stop remote control: the stopped fact the toggle and (with the
    /// production factory) its host's record store share.
    let stop: RemoteStopGate
    private(set) var changes = 0
    /// Every host the toggle had its factory build (its own `host` is
    /// private), oldest first.
    private(set) var builtHosts: [ApprovalSeamHost] = []
    /// The host the toggle holds: the one its factory built last.
    var host: ApprovalSeamHost? { builtHosts.last }

    /// `makeHost` nil ⇒ the production fail-dark factory, over the scratch
    /// socket, a recording audit, a counted, scripted database, an empty
    /// in-memory slot and `recordPath` (#316: no record path by default, as
    /// in a build that cannot reach iCloud, so its arming check keeps every
    /// prompt on the Mac). `lifetime`: the cell the toggle applies (#303; a
    /// test-built host may read it too); the default starts at the policy's
    /// default. `recordPath` is also the toggle's fact, which the model's
    /// caption mirrors.
    init(latch: RemoteApprovalsLatch = RemoteApprovalsLatch(),
         lifetime: PromptLifetimeInForce = PromptLifetimeInForce(RemoteApprovalsPolicy.defaultPromptLifetimeSeconds),
         recordPath: @escaping @Sendable () -> Bool = { false },
         stop: RemoteStopGate = StopGates.inMemory(),
         makeHost: ((String, @escaping @Sendable (ApprovalAuditEvent) -> Void) -> ApprovalSeamHost)? = nil) throws {
        scratch = try ApprovalsScratch()
        self.latch = latch
        self.lifetime = lifetime
        self.stop = stop
        let held = database
        let stopRecords = ApprovalRecordWriter(database: { held }, audit: { _ in })
        let audits = self.audits
        let record: @Sendable (ApprovalAuditEvent) -> Void = { audits.put($0.code) }
        let asks = databaseAsks
        let scripted = database
        let listed = listWrites
        let list = RememberedPromptList(nil, write: { @Sendable in listed.put($0) })
        remembered = list
        let factory: RemoteApprovalsController.HostFactory = { [unowned self] path in
            let host = makeHost?(path, record)
                ?? RemoteApprovalsController.failDarkHost(socketPath: path, secrets: { @Sendable in [] },
                                                          promptLifetime: { @Sendable in lifetime.currentSeconds },
                                                          keys: PairedKeyStore(items: FakeTopicStore(),
                                                                               unpairs: UnpairRecord(medium: FakeTopicStore()),
                                                                               liveMarker: PairingLiveMarker(medium: FakeTopicStore())),
                                                          toggleOn: { @Sendable in latch.isLatchedOn },
                                                          recordPath: recordPath,
                                                          remembered: list, stop: stop,
                                                          database: { @Sendable in
                                                              asks.put(())
                                                              return scripted
                                                          }, audit: record)
            builtHosts.append(host)
            return host
        }
        controller = RemoteApprovalsController(
            socketPath: scratch.socketPath,
            latch: latch,
            readStored: { [unowned self] in RemoteApprovalsPolicy.enabled(stored: stored, searched: searched) },
            writeStored: { [unowned self] in
                writes.append($0)
                writeMoments.append(WriteMoment(value: $0, phase: controller.phase, latched: latch.isLatchedOn))
                if !readIgnoresWrites { stored = $0 }
            },
            promptLifetime: lifetime,
            readPromptLifetime: { [unowned self] in RemoteApprovalsPolicy.promptLifetimeSeconds(stored: lifetimeStored) },
            writePromptLifetime: { [unowned self] in
                lifetimeWrites.append($0)
                lifetimeStored = $0
            },
            withdrawRemembered: { [unowned self] in launchPasses += 1 },
            recordPath: recordPath,
            stopGate: stop,
            deleteStop: { [stopRecords] in stopRecords.deleteStop(completion: $0) },
            readStop: { [stopRecords] in stopRecords.readStop(completion: $0) },
            makeHost: factory,
            probe: { [unowned self] in
                probes += 1
                return finding
            },
            audit: record)
        controller.setChangeHandler { [unowned self] in changes += 1 }
        let socketPath = scratch.socketPath
        let queue = serverQueue
        let emitted = self.emitted
        let notes = self.notes
        // The relay runs on the server's queue: its closures are @Sendable,
        // so none of them is isolated to the main actor.
        relay = ChannelRelay(emit: { @Sendable in emitted.put($0) }, connect: { @Sendable onFrame, onClose in
            guard let connection = SeamClient.connect(socketPath: socketPath, queue: queue) else { return nil }
            connection.start(onLine: onFrame, onClose: onClose)
            return connection
        }, note: { @Sendable in notes.put($0) })
        stdin(RelayHarness.initializeLine)
        _ = emitted.next()
    }

    /// Claude Code writes one line to the channel server.
    func stdin(_ line: String) {
        let relay = self.relay!
        serverQueue.sync { relay.receive(stdinLine: Array(line.utf8)) }
    }

    /// A permission dialog opens in the wired session.
    func prompt(_ request: String, preview: String = #"{"command":"git status"}"#) {
        stdin(RelayHarness.permissionRequest(request, tool: "Bash", preview: preview))
    }

    /// The relay's notes up to and including `wanted`.
    func waitForNote(_ wanted: ChannelNote) -> Bool { notes.next(where: { $0 == wanted }) != nil }

    /// The prompt ID in the next lifecycle audit line ending in `code`.
    func nextPrompt(endingIn code: String) -> PromptID? {
        guard let line = audits.next(where: { $0.hasPrefix("prompt=") && $0.hasSuffix(" " + code) }) else { return nil }
        return PromptID(hex: String(line.dropFirst("prompt=".count).prefix(ApprovalWire.promptIDHexDigits)))
    }

    /// A phone decision reaching the toggle's host as the verifier's result
    /// (S-PAIR-C2), as a later slice will deliver one.
    func decide(_ id: PromptID, _ verdict: ApprovalWire.Verdict = .allow) {
        host?.withIntake {
            $0.decide(.verified(ApprovalDecision(promptID: id, verdict: verdict, wireVersion: ApprovalWire.wireVersion,
                                                 signatureVerified: true)))
        }
    }

    var socketExists: Bool { scratch.exists(scratch.socketPath) }

    /// #303: `id`'s held lifecycle, read through the host's door.
    func lifecycle(_ id: PromptID) -> ApprovalLifecycle? {
        host?.withIntake { $0.prompts[id]?.lifecycle } ?? nil
    }

    /// The window `id`'s lifecycle opened with: its end less its start.
    func window(_ id: PromptID) -> Int? {
        lifecycle(id).map { $0.expiresAt - $0.createdAt }
    }
}

/// F4 slice S2: the Mac toggle drives the seam host and the policy probe.
/// Off — the default — leaves zero footprint; on listens, fail-dark; off
/// again is the kill switch, including while a prompt is pending; a quit is a
/// hard stop.
@MainActor
struct RemoteApprovalsControllerTests {
    // MARK: - Off: zero footprint

    /// The default (nothing stored) and any junk value: no host, no socket —
    /// not even the socket's directory — no probe, however often the menu
    /// and Settings refresh. A wired session finds nothing to connect to.
    @Test(arguments: [nil, "YES", 2] as [(any Sendable)?])
    func offLeavesZeroFootprint(_ stored: (any Sendable)?) throws {
        let world = try ApprovalsWorld()
        world.stored = stored
        world.controller.reconcile()
        world.controller.refresh()
        world.controller.refresh()
        #expect(world.controller.phase == .off)
        #expect(world.builtHosts.isEmpty, "the host is never built while off")
        #expect(world.probes == 0, "the probe never runs while off")
        #expect(!world.scratch.exists(world.scratch.directoryPath), "not even the socket's directory exists")
        #expect(world.controller.finding == nil)
        world.prompt("abcde")
        #expect(world.waitForNote(.heldNoSeam), "the session's prompt stays local")
        #expect(world.audits.all.isEmpty, "nothing was heard, so nothing was logged")
        #expect(world.changes == 0)
    }

    // MARK: - On: listening, fail-dark

    @Test func onListensAndProbesAndOffIsTheKillSwitch() throws {
        let world = try ApprovalsWorld()
        world.finding = .defaultAllowlist
        world.controller.setEnabled(true)
        #expect(world.stored as? Bool == true, "the choice is stored")
        #expect(world.controller.phase == .listening)
        #expect(world.socketExists)
        #expect(world.probes == 1)
        #expect(world.controller.finding == .defaultAllowlist)
        #expect(world.audits.next() == "seam.listening")
        world.controller.refresh()
        #expect(world.probes == 2, "every menu or Settings open re-reads the policy while on")
        #expect(world.controller.phase == .listening)

        world.controller.setEnabled(false)
        #expect(world.stored as? Bool == false)
        #expect(world.controller.phase == .off)
        #expect(!world.socketExists, "the kill switch removes the socket")
        #expect(world.controller.finding == nil)
        #expect(world.audits.next() == "seam.stopped")
        world.controller.refresh()
        #expect(world.probes == 2, "off: no probe")
        #expect(world.changes > 0)
    }

    /// Toggling ON with no record path and no iPhone paired forwards
    /// nothing: the production host hears the wired session's forwardable
    /// prompt and its arming check keeps it on this Mac (no record is asked
    /// for), and even a decision for it answers nothing.
    @Test func onForwardsNothingEvenAForwardablePrompt() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        #expect(world.audits.next() == "seam.listening")
        world.prompt("abcde", preview: #"{"command":"git status"}"#)
        let id = try #require(world.nextPrompt(endingIn: "suppressed.notArmed"),
                              "the gate would forward it; the arming check keeps it local")
        #expect(ApprovalGate.classify(toolName: "Bash", inputPreview: #"{"command":"git status"}"#, topic: .absent, policy: .listedOnly) == .forward(.bash),
                "vacuity: the prompt is one the gate forwards")
        world.decide(id)
        #expect(world.audits.next() == "prompt=\(id.hex) ignored.notForwarded")
        #expect(world.emitted.next(within: 0.3) == nil, "no verdict reaches Claude Code")
        #expect(!world.audits.all.contains { $0.hasSuffix(" forwarded") }, "nothing was forwarded")
        world.controller.setEnabled(false)
    }

    /// #308: the production host, switched on, off and on, hears twenty
    /// listed prompts and keeps every one on this Mac: no decision poll is
    /// ever scheduled, nothing is fetched or saved, and the database is never
    /// asked for.
    @Test func theProductionHostNeverPollsForADecision() throws {
        let world = try ApprovalsWorld()
        let letters: [Character] = Array(ApprovalChannel.requestIDAlphabet)
        var kept: [PromptID] = []
        for (round, requests) in [(0, 0..<10), (1, 10..<20)] {
            world.controller.setEnabled(true)
            for request in requests {
                world.prompt(String(["r", "q", "s", letters[request / letters.count], letters[request % letters.count]]))
                kept.append(try #require(world.nextPrompt(endingIn: "suppressed.notArmed")))
                #expect(world.host?.isPollingDecisions == false)
            }
            usleep(200_000)
            #expect(world.host?.isPollingDecisions == false)
            if round == 0 {
                world.controller.setEnabled(false)
                #expect(world.waitForNote(.seamClosed), "the off disconnects the server; the next prompt connects anew")
            }
        }
        #expect(Set(kept).count == 20, "twenty prompts, each kept")
        #expect(!world.audits.all.contains { $0.hasSuffix(" forwarded") }, "nothing was forwarded")
        #expect(world.database.fetched.isEmpty && world.database.submitted.isEmpty, "nothing fetched or saved")
        #expect(world.databaseAsks.all.isEmpty, "the database is never asked for")
        world.controller.setEnabled(false)
    }

    // MARK: - The kill switch while a prompt is pending

    /// The S2 posture end to end: a wired session's prompt is open at the
    /// terminal (the channel server holds it, waiting for a verdict that
    /// never comes). Off: the server is disconnected — the prompt stays local
    /// — the socket is gone, and a later decision answers nothing and is
    /// logged as ignored.
    @Test func theKillSwitchWhileASessionsPromptIsOpen() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        world.prompt("abcde")
        let id = try #require(world.nextPrompt(endingIn: "suppressed.notArmed"))
        #expect(world.waitForNote(.relayed), "the server holds the prompt open")

        world.controller.setEnabled(false)
        #expect(world.waitForNote(.seamClosed), "the kill switch disconnects the server")
        #expect(!world.socketExists)
        #expect(world.audits.next(where: { $0 == "seam.stopped" }) != nil)
        world.decide(id, .allow)
        #expect(world.audits.next() == "prompt=\(id.hex) ignored.notForwarded", "a late decision is logged as ignored")
        #expect(world.emitted.next(within: 0.3) == nil, "and answers nothing")

        world.prompt("bcdef")
        #expect(world.waitForNote(.heldNoSeam), "after the kill switch, a new prompt finds nothing to connect to")
    }

    /// #205: off is the kill switch in process, at once, with no read-back —
    /// proven over a store whose read ignores writes: it still reads on
    /// after the off is written. Before, off wrote the store and read it
    /// back, and that read kept everything running. Now the switch goes
    /// off, the session's server is disconnected, the socket goes, the
    /// stop is audited once; the off is still written, and a late decision
    /// is ignored and logged. Since #213 the owner's off is kept: however
    /// often the store is read again, nothing listens, the latch reads off
    /// and no host is built, until the owner switches it on again.
    @Test func offAppliesInProcessEvenWhenTheStoreReadIgnoresWrites() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .listening)
        world.prompt("abcde")
        let id = try #require(world.nextPrompt(endingIn: "suppressed.notArmed"))
        #expect(world.waitForNote(.relayed), "the server holds the prompt open")

        world.readIgnoresWrites = true
        let changes: Int = world.changes
        world.controller.setEnabled(false)
        #expect(world.stored as? Bool == true, "vacuity: the store still reads on")
        #expect(world.writes == [true, false], "the off is written all the same")
        #expect(world.controller.phase == .off, "the kill switch applied")
        #expect(world.changes > changes, "and the menu was told")
        #expect(world.waitForNote(.seamClosed), "the session's server is disconnected")
        #expect(!world.socketExists)
        #expect(world.audits.next(where: { $0 == "seam.stopped" }) != nil)
        #expect(world.controller.phase == .off, "it did not snap back")
        let all: [String] = world.audits.all
        #expect(all.filter { $0 == "seam.listening" }.count == 1 && all.filter { $0 == "seam.stopped" }.count == 1,
                "one listen, one stop: \(all)")
        world.decide(id, .allow)
        #expect(world.audits.next() == "prompt=\(id.hex) ignored.notForwarded", "a late decision is logged as ignored")
        #expect(world.emitted.next(within: 0.3) == nil, "and answers nothing")

        // #213: the store still reads on; the owner's off is kept.
        for _ in 0..<3 {
            world.controller.refresh()
            #expect(world.controller.phase == .off, "a refresh does not turn the kept off on")
        }
        world.controller.reconcile()
        #expect(world.controller.phase == .off, "nor does a read of the store")
        #expect(!world.latch.isLatchedOn)
        #expect(world.builtHosts.count == 1, "no host is built again")
        #expect(!world.socketExists)
        #expect(world.stored as? Bool == true, "vacuity: the store still reads on")
        let kept: [String] = world.audits.all
        let listens: Int = kept.filter { $0 == "seam.listening" }.count
        let stops: Int = kept.filter { $0 == "seam.stopped" }.count
        #expect(listens == 1, "one listen in all: \(kept)")
        #expect(stops == 1, "one stop in all: \(kept)")

        // Only the owner's own switch-on releases it.
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .listening)
        #expect(world.latch.isLatchedOn)
        world.controller.setEnabled(false)
    }

    /// The same with a FORWARDED prompt (a test-built armed host): off
    /// withdraws its record, disconnects the server, and the phone's later
    /// decision is ignored and logged.
    @Test func theKillSwitchWithdrawsAForwardedPromptAndIgnoresItsDecision() throws {
        let sink = ApprovalsRecordingSink()
        let world = try ApprovalsWorld(makeHost: { path, audit in
            ApprovalSeamHost(socketPath: path, armed: { @Sendable in true }, secrets: { @Sendable in [] }, records: sink,
                             audit: audit)
        })
        world.controller.setEnabled(true)
        world.prompt("abcde")
        let id = try #require(sink.saved.next(), "armed, the forwardable prompt is saved")
        world.host?.withIntake { $0.apply(.saveAccepted, to: id) }
        #expect(world.host?.withIntake { $0.prompts[id]?.lifecycle.phase } == .forwarded, "pending on the phone")

        world.controller.setEnabled(false)
        #expect(sink.retracted.next() == id, "the kill switch retracts the pending record")
        #expect(world.audits.next(where: { $0 == "prompt=\(id.hex) retracted.killSwitch" }) != nil)
        #expect(world.audits.next(where: { $0 == "seam.stopped" }) != nil)
        #expect(world.waitForNote(.seamClosed))
        #expect(!world.socketExists)

        world.decide(id, .allow)
        #expect(world.audits.next() == "prompt=\(id.hex) ignored.retracted", "the in-flight decision is ignored, and logged")
        #expect(world.emitted.next(within: 0.3) == nil, "no verdict reaches Claude Code")
    }

    /// Off then on again: the same host listens again (kept, so a decision
    /// for a withdrawn prompt is still answered by that prompt's lifecycle),
    /// and a new prompt is heard.
    @Test func onAgainListensWithTheSameHost() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        let first = try #require(world.host)
        world.controller.setEnabled(false)
        world.controller.setEnabled(true)
        #expect(world.builtHosts.count == 1 && world.host === first, "built once, and listening again")
        #expect(world.controller.phase == .listening)
        #expect(world.socketExists)
        world.prompt("abcde")
        #expect(world.nextPrompt(endingIn: "suppressed.notArmed") != nil)
        world.controller.setEnabled(false)
    }

    // MARK: - Quit, an unusable socket, an outside write

    /// Quitting is a hard stop: the socket goes, and nothing starts again.
    /// A switch-on after the quit is still stored as chosen (it is what the
    /// next launch reads), and so is a switch-off.
    @Test func aQuitIsAHardStop() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        #expect(world.socketExists)
        world.controller.shutdown()
        #expect(!world.socketExists)
        #expect(world.controller.phase == .off)
        #expect(world.audits.next(where: { $0 == "seam.stopped" }) != nil)
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .off)
        #expect(!world.latch.isLatchedOn)
        #expect(world.stored as? Bool == true, "a switch-on after the quit is stored as chosen")
        world.controller.refresh()
        #expect(world.controller.phase == .off, "after the quit nothing listens again")
        #expect(!world.socketExists)
        world.controller.setEnabled(false)
        #expect(world.stored as? Bool == false, "and so is a switch-off")
    }

    /// Something other than a stale socket of its own at the path: nothing
    /// listens, the panel can say so, and a refresh retries once it is gone.
    @Test func anUnusableSocketIsUnavailableAndRetriedOnRefresh() throws {
        let world = try ApprovalsWorld()
        try FileManager.default.createDirectory(atPath: world.scratch.directoryPath, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        #expect(FileManager.default.createFile(atPath: world.scratch.socketPath, contents: Data("keep".utf8)))
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .unavailable)
        #expect(world.audits.next() == "seam.listenFailed")
        #expect(FileManager.default.contents(atPath: world.scratch.socketPath) == Data("keep".utf8), "left untouched")
        #expect(world.probes == 1, "the policy is read even so")
        try FileManager.default.removeItem(atPath: world.scratch.socketPath)
        world.controller.refresh()
        #expect(world.controller.phase == .listening)
        #expect(world.audits.next() == "seam.listening")
        world.controller.setEnabled(false)
    }

    /// A value written outside NapCat (`defaults write`) into NapCat's own
    /// domain takes effect at the next menu or Settings open.
    @Test func anOutsideWriteTakesEffectOnTheNextRefresh() throws {
        let world = try ApprovalsWorld()
        world.stored = true
        #expect(world.controller.phase == .off, "nothing happens until NapCat looks")
        world.controller.refresh()
        #expect(world.controller.phase == .listening)
        world.stored = "junk"
        world.controller.refresh()
        #expect(world.controller.phase == .off, "junk reads as off: the kill switch")
        #expect(!world.socketExists)
    }

    /// #205: a `true` anywhere but the app's own domain — above it (a launch
    /// argument, a managed setting, a per-host value) or below it (the
    /// global domain, a registered default) — never turns the toggle on,
    /// however often the menu opens: zero footprint.
    @Test(arguments: [true, false])
    func anOutsideTrueNeverTurnsItOn(_ outranks: Bool) throws {
        let world = try ApprovalsWorld()
        if outranks { world.outranking = true } else { world.below = true }
        #expect(world.searched as? Bool == true, "vacuity: the search list reads on")
        world.controller.reconcile()
        world.controller.refresh()
        world.controller.refresh()
        #expect(world.controller.phase == .off)
        #expect(world.builtHosts.isEmpty && world.probes == 0, "no host, no probe")
        #expect(!world.scratch.exists(world.scratch.directoryPath), "not even the socket's directory exists")
        #expect(world.changes == 0)
    }

    /// #205: a value that outranks the app's own and disagrees is the kill
    /// switch at the next refresh, and keeps a switch-on off (written, read
    /// back, vetoed, and written back off). With an outranking `true` the
    /// owner's own on and off both hold, and an off stays off across
    /// refreshes: it was written to the app's own domain, which is read for
    /// on.
    @Test func anOutrankingValueVetoesAndTheOwnersOffStaysOff() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .listening)
        world.outranking = false
        world.controller.refresh()
        #expect(world.controller.phase == .off, "an outranking false is the kill switch")
        #expect(!world.socketExists)
        world.controller.setEnabled(true)
        #expect(world.stored as? Bool == false && world.controller.phase == .off,
                "a switch-on is written, vetoed, then written back off")
        #expect(world.writes == [true, true, false])

        world.outranking = true
        world.controller.refresh()
        #expect(world.controller.phase == .off, "the vetoed switch-on was not left stored")
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .listening, "the owner's own true, and nothing disagrees")
        world.controller.setEnabled(false)
        world.controller.refresh()
        world.controller.refresh()
        #expect(world.controller.phase == .off, "the owner's off stays off: the outranking true cannot turn it back on")
        #expect(world.stored as? Bool == false && !world.socketExists)
    }

    /// #205: a switch-on that an outranking value vetoes is written back
    /// off, so the app's own domain holds what the switch shows. Before, the
    /// stored `true` stayed: the switch read off and could not clear it, and
    /// once the outranking value was gone the next refresh (or launch) came
    /// up on with no gesture. Now it stays off, with zero footprint.
    @Test func aVetoedSwitchOnIsWrittenBackOff() throws {
        let world = try ApprovalsWorld()
        world.outranking = "YES"
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .off)
        #expect(world.writes == [true, false], "the switch-on is written, then written back off")
        #expect(world.stored as? Bool == false, "what is stored matches what the switch shows")
        world.outranking = nil
        world.controller.refresh()
        #expect(world.controller.phase == .off)
        #expect(world.builtHosts.isEmpty && world.probes == 0, "no host, no probe")
        #expect(!world.scratch.exists(world.scratch.directoryPath), "not even the socket's directory exists")
        world.controller.setEnabled(false)
        #expect(world.writes == [true, false, false], "the off is written as ever")
    }

    /// The toggle's own audit lines join the S1 vocabulary: closed codes, a
    /// random prompt ID at most — never prompt text, a request ID or a path.
    static let toggleCodes: Set<String> = ["seam.listening", "seam.listenFailed", "seam.stopped", "seam.connectionLimit"]

    @Test func everyAuditLineIsAClosedCode() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        world.prompt("abcde", preview: #"{"command":"sudo ls"}"#)
        world.prompt("bcdef")
        // Both prompts are kept with this code, logged in the order they were
        // sent: one wait for each, so both lines are in before the off.
        #expect(world.nextPrompt(endingIn: "suppressed.notArmed") != nil, "the first prompt's own line")
        let id = try #require(world.nextPrompt(endingIn: "suppressed.notArmed"))
        world.decide(id)
        #expect(world.audits.next(where: { $0.hasSuffix("ignored.notForwarded") }) != nil)
        world.controller.setEnabled(false)
        #expect(world.audits.next(where: { $0 == "seam.stopped" }) != nil)
        let vocabulary = ApprovalIntakeTests.vocabulary.union(Self.toggleCodes)
        let lines = world.audits.all
        #expect(lines.count >= 5, "vacuity: \(lines)")
        for line in lines {
            var words = Substring(line)
            if words.hasPrefix("prompt=") {
                #expect(PromptID(hex: String(words.dropFirst("prompt=".count).prefix(ApprovalWire.promptIDHexDigits))) != nil)
                words = words.dropFirst("prompt=".count + ApprovalWire.promptIDHexDigits + 1)
            }
            #expect(vocabulary.contains(String(words)), "'\(line)' is outside the audit vocabulary")
            #expect(!line.contains("sudo") && !line.contains("abcde") && !line.contains("/"), "'\(line)' carries prompt data")
        }
        #expect(Set([ApprovalAuditEvent.listening, .listenFailed, .stopped, .connectionLimit].map(\.code)) == Self.toggleCodes)
    }

    /// The production call (#299): the record store over a counted
    /// database, behind the never-armed host. Twenty forwardable prompts
    /// over the real socket, across a stop and a start, are each kept on the
    /// Mac, and the record path never asks for its database, so nothing is
    /// submitted and nothing of iCloud is built.
    @Test func theProductionHostAsksForNoDatabase() throws {
        let world = try ApprovalsWorld()
        let letters: [Character] = Array("abcdefghij")
        var kept: Set<PromptID> = []
        for (round, stem) in ["aaaa", "bbbb"].enumerated() {
            world.controller.setEnabled(true)
            for letter in letters { world.prompt(stem + String(letter)) }
            for _ in letters {
                kept.insert(try #require(world.nextPrompt(endingIn: "suppressed.notArmed"), "every prompt is kept, unarmed"))
            }
            if round == 0 {
                world.controller.setEnabled(false)
                #expect(world.waitForNote(.seamClosed), "the stop disconnects the server")
            }
        }
        #expect(kept.count == 20)
        _ = world.host?.withIntake { _ in }
        #expect(world.databaseAsks.all.isEmpty, "the database is never asked for")
        #expect(world.database.submitted.isEmpty, "nothing is submitted")
        #expect(!world.audits.all.contains { $0.hasSuffix(" forwarded") || $0.hasSuffix(" forwardFailed") })
        world.controller.setEnabled(false)
    }

    // MARK: - The latch (#213)

    /// The latch reads on only while the toggle is on and listening: off
    /// for a new toggle (no host built), on once it listens, off again after
    /// the owner's off, with one stop.
    @Test func theLatchReadsOnOnlyWhileListening() throws {
        let world = try ApprovalsWorld()
        #expect(!world.latch.isLatchedOn, "off at construction")
        #expect(world.builtHosts.isEmpty)
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .listening)
        #expect(world.latch.isLatchedOn, "on while listening")
        world.controller.setEnabled(false)
        #expect(world.controller.phase == .off)
        #expect(!world.latch.isLatchedOn, "off after the owner's off")
        let stops: Int = world.audits.all.filter { $0 == "seam.stopped" }.count
        #expect(stops == 1)
    }

    /// Switched on but with nothing listening (the socket's path is not
    /// usable), the latch reads off; once a refresh listens, on.
    @Test func theLatchReadsOffWhileUnavailable() throws {
        let world = try ApprovalsWorld()
        try FileManager.default.createDirectory(atPath: world.scratch.directoryPath, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        #expect(FileManager.default.createFile(atPath: world.scratch.socketPath, contents: Data("keep".utf8)))
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .unavailable)
        #expect(!world.latch.isLatchedOn, "switched on, but not listening")
        try FileManager.default.removeItem(atPath: world.scratch.socketPath)
        world.controller.refresh()
        #expect(world.controller.phase == .listening)
        #expect(world.latch.isLatchedOn)
        world.controller.setEnabled(false)
    }

    /// The latch reads off before the host stops, on every road to off: a
    /// block holds the seam's queue and reads the latch until it reads off.
    /// The stop waits on that queue, so the block reads off while it still
    /// holds it, before the stop's body can run; then the stop completes
    /// and the socket is gone.
    @Test(arguments: ApprovalsOffRoad.allCases)
    func theLatchReadsOffBeforeTheHostStops(_ road: ApprovalsOffRoad) throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        let queue: DispatchQueue = try #require(world.host).queue
        #expect(world.latch.isLatchedOn, "vacuity: on while listening")
        let sawOff: ApprovalsInbox<Bool> = try #require(Self.holdQueue(queue, readingUntilOff: world.latch),
                                                        "the block holds the seam's queue")
        switch road {
        case .ownersOff:
            world.controller.setEnabled(false)
        case .quit:
            world.controller.shutdown()
        case .storedOff:
            world.stored = false
            world.controller.refresh()
        }
        #expect(sawOff.next() == true, "the held queue read off before the stop could run")
        #expect(world.controller.phase == .off)
        #expect(!world.socketExists, "then the stop completed")
        #expect(!world.latch.isLatchedOn)
    }

    /// Holds `queue` with a block that reads `latch` until it reads off, and
    /// reports whether it read off; returns once the block holds the queue,
    /// or nil if it does not within the arrival deadline. The off must reach
    /// the block, so the block's own bound is that generous deadline too: a
    /// slow main actor cannot make it give up early, and a latch that never
    /// reads off still frees the queue.
    nonisolated static func holdQueue(_ queue: DispatchQueue, readingUntilOff latch: RemoteApprovalsLatch) -> ApprovalsInbox<Bool>? {
        let sawOff = ApprovalsInbox<Bool>()
        let holding = DispatchSemaphore(value: 0)
        let seconds: Double = ApprovalsInbox<Bool>.arrivalSeconds
        queue.async {
            holding.signal()
            let deadline: Date = Date().addingTimeInterval(seconds)
            var off: Bool = !latch.isLatchedOn
            while !off, Date() < deadline {
                usleep(200)
                off = !latch.isLatchedOn
            }
            sawOff.put(off)
        }
        guard holding.wait(timeout: .now() + seconds) == .success else { return nil }
        return sawOff
    }

    /// A FORWARDED prompt (a test-built armed host, its sink reading the
    /// latch as each record is withdrawn): the kill switch withdraws it with
    /// the latch already off.
    @Test func aForwardedPromptIsWithdrawnWithTheLatchOff() throws {
        let latch = RemoteApprovalsLatch()
        let sink = ApprovalsLatchSamplingSink(latch: latch)
        let world = try ApprovalsWorld(latch: latch, makeHost: { path, audit in
            ApprovalSeamHost(socketPath: path, armed: { @Sendable in true }, secrets: { @Sendable in [] }, records: sink,
                             audit: audit)
        })
        world.controller.setEnabled(true)
        world.prompt("abcde")
        let id = try #require(sink.saved.next(), "armed, the forwardable prompt is saved")
        world.host?.withIntake { $0.apply(.saveAccepted, to: id) }
        #expect(world.host?.withIntake { $0.prompts[id]?.lifecycle.phase } == .forwarded, "pending on the phone")
        #expect(world.latch.isLatchedOn, "vacuity: on while it is pending")
        world.controller.setEnabled(false)
        #expect(sink.latchedAtRetract.next() == false, "withdrawn with the latch already off")
    }

    /// The owner's off is applied in process before it is written: as the
    /// off is written, the phase is off and the latch reads off.
    @Test func theOffIsAppliedBeforeItIsWritten() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        world.controller.setEnabled(false)
        let moments: [ApprovalsWorld.WriteMoment] = world.writeMoments
        let off = ApprovalsWorld.WriteMoment(value: false, phase: .off, latched: false)
        #expect(moments.count == 2)
        #expect(moments.last == off, "\(moments)")
    }

    /// #213: the owner's off, written; a stored `true` written later from
    /// outside NapCat does not turn it on.
    @Test func aKeptOffIgnoresALaterStoredOn() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        world.controller.setEnabled(false)
        #expect(world.stored as? Bool == false, "the off is written")
        world.stored = true
        world.controller.refresh()
        #expect(world.controller.phase == .off, "a later stored on is not read as on")
        #expect(!world.latch.isLatchedOn)
        #expect(world.probes == 1, "no probe while off")
        #expect(!world.socketExists)
    }

    /// A stored off is the kill switch, as ever; only the owner's off is
    /// kept, and the stored toggle read after it applies as before.
    @Test func onlyTheOwnersOffIsKept() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        world.stored = false
        world.controller.refresh()
        #expect(world.controller.phase == .off, "a stored off is the kill switch")
        #expect(!world.latch.isLatchedOn)
        world.stored = true
        world.controller.refresh()
        #expect(world.controller.phase == .listening, "only the owner's off is kept")
        #expect(world.latch.isLatchedOn)
        world.controller.setEnabled(false)
    }

    /// #213: a switch-on the store vetoes releases nothing: written, vetoed
    /// and written back off, and once nothing outranks the app's own
    /// value, a stored `true` still does not turn the kept off on.
    @Test func aVetoedSwitchOnReleasesNoKeptOff() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        world.controller.setEnabled(false)
        world.outranking = false
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .off, "vetoed")
        let tail: [Bool] = Array(world.writes.suffix(2))
        #expect(tail == [true, false], "written, then written back off")
        world.outranking = nil
        world.stored = true
        world.controller.refresh()
        #expect(world.controller.phase == .off, "the owner's off is still kept")
        #expect(!world.latch.isLatchedOn)
    }

    /// #213: an off while already off (Unpair with the toggle off) is the
    /// owner's off too: it is written and kept, and no host is ever built.
    @Test func anOffWhileOffIsKeptToo() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(false)
        #expect(world.writes == [false])
        world.stored = true
        world.controller.refresh()
        #expect(world.controller.phase == .off)
        #expect(world.builtHosts.isEmpty, "no host")
        #expect(world.probes == 0, "no probe")
        #expect(!world.scratch.exists(world.scratch.directoryPath), "not even the socket's directory exists")
    }

    /// The latch on arms nothing by itself: with no record path and no
    /// iPhone paired, the app's own fail-dark host keeps a forwardable
    /// prompt on this Mac, saves nothing and never asks for its database.
    @Test func theLatchOnArmsNothing() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        #expect(world.latch.isLatchedOn, "vacuity: the latch reads on")
        #expect(world.audits.next() == "seam.listening")
        world.prompt("abcde", preview: #"{"command":"git status"}"#)
        #expect(world.nextPrompt(endingIn: "suppressed.notArmed") != nil, "kept on the Mac, unarmed")
        _ = world.host?.withIntake { _ in }
        #expect(world.databaseAsks.all.isEmpty, "the database is never asked for")
        #expect(world.database.submitted.isEmpty, "nothing is saved")
        world.controller.setEnabled(false)
    }

    /// While the main actor switches the toggle off and on 50 times, two
    /// readers on threads of their own read the latch throughout: one on
    /// the host's queue, one on no queue at all. Each reads on before the
    /// switching starts; after each switch the toggle is held still until
    /// each reader has read inside that state. No reader reads on after an
    /// applied off, each reads on after an applied on, and both threads end
    /// before the test does.
    @Test func theLatchIsReadFromOtherQueuesWhileTheToggleSwitches() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        let queue: DispatchQueue = try #require(world.host).queue
        let latch: RemoteApprovalsLatch = world.latch
        let window = ApprovalsSwitchWindow()
        let onHostQueue: @Sendable () -> Bool = { queue.sync { latch.isLatchedOn } }
        let anywhere: @Sendable () -> Bool = { latch.isLatchedOn }
        let readers: [ApprovalsLatchReader] = [onHostQueue, anywhere].map { ApprovalsLatchReader(window: window, read: $0) }
        defer {
            for reader in readers { reader.stop() }
            let ends: [Int?] = readers.map { $0.ended.next() }
            #expect(ends.allSatisfy { ($0 ?? 0) > 0 }, "every reader read, and its thread ended: \(ends)")
        }
        try Self.hold(ApprovalsSwitchWindow.Applied(round: 0, on: true), in: window, for: readers)
        for round in 1...50 {
            window.publish(nil)
            world.controller.setEnabled(false)
            try Self.hold(ApprovalsSwitchWindow.Applied(round: round, on: false), in: window, for: readers)
            window.publish(nil)
            world.controller.setEnabled(true)
            try Self.hold(ApprovalsSwitchWindow.Applied(round: round, on: true), in: window, for: readers)
        }
        #expect(world.controller.phase == .listening)
        for reader in readers {
            let readings: [ApprovalsLatchReader.Reading] = reader.readings.all
            let wrong: [ApprovalsLatchReader.Reading] = readings.filter { $0.latched != $0.window.on }
            #expect(readings.count == 101, "one read inside each applied state")
            #expect(wrong.isEmpty, "\(wrong)")
        }
        window.publish(nil)
        world.controller.setEnabled(false)
        #expect(!latch.isLatchedOn)
    }

    /// Publishes `applied` and holds the toggle there until each reader has
    /// read the latch inside it (within the arrival deadline), then checks
    /// what each read.
    static func hold(_ applied: ApprovalsSwitchWindow.Applied, in window: ApprovalsSwitchWindow,
                     for readers: [ApprovalsLatchReader]) throws {
        window.publish(applied)
        let state: String = "round \(applied.round), \(applied.on ? "on" : "off")"
        for (index, reader) in readers.enumerated() {
            let reading: ApprovalsLatchReader.Reading = try #require(reader.readings.next(where: { $0.window == applied }),
                                                                     "reader \(index) read inside \(state)")
            #expect(reading.latched == applied.on, "reader \(index) read \(reading.latched) inside \(state)")
        }
    }

    // MARK: - The prompt lifetime (#303)

    /// Nothing stored: the store is read at the launch's reconcile, and a
    /// prompt opens with 30 minutes.
    @Test func aPromptOpensWithThirtyMinutesWhenNothingIsStored() throws {
        let world = try ApprovalsWorld()
        world.controller.reconcile()
        #expect(world.controller.promptLifetimeSeconds == 1_800)
        world.controller.setEnabled(true)
        world.prompt("abcde")
        let id: PromptID = try #require(world.nextPrompt(endingIn: "suppressed.notArmed"))
        #expect(world.window(id) == 1_800)
        world.controller.setEnabled(false)
    }

    /// A stored choice is read before the toggle is applied, and the next
    /// prompt opens with it.
    @Test func aStoredLifetimeIsReadAtReconcile() throws {
        let world = try ApprovalsWorld()
        world.lifetimeStored = 600
        #expect(world.controller.promptLifetimeSeconds == 1_800, "nothing is read until NapCat looks")
        world.controller.reconcile()
        #expect(world.controller.promptLifetimeSeconds == 600)
        world.controller.setEnabled(true)
        world.prompt("abcde")
        let id: PromptID = try #require(world.nextPrompt(endingIn: "suppressed.notArmed"))
        #expect(world.window(id) == 600)
        world.controller.setEnabled(false)
    }

    /// A change while listening: written as handed, applied at once, and
    /// taken by the next prompt. The prompt already open keeps its own
    /// lifecycle and stays held; nothing is stopped, withdrawn or rebuilt,
    /// and the menu is not told (the model refreshes after its own action).
    @Test func aChangeAppliesToTheNextPromptAndLeavesTheOpenOneAlone() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        #expect(world.audits.next() == "seam.listening")
        world.prompt("abcde")
        let first: PromptID = try #require(world.nextPrompt(endingIn: "suppressed.notArmed"))
        let before: ApprovalLifecycle = try #require(world.lifecycle(first))
        #expect(world.window(first) == 1_800)
        let changes: Int = world.changes
        world.controller.setPromptLifetime(900)
        #expect(world.lifetimeWrites == [900])
        #expect(world.controller.promptLifetimeSeconds == 900)
        world.prompt("bcdef")
        let second: PromptID = try #require(world.nextPrompt(endingIn: "suppressed.notArmed"))
        #expect(world.window(second) == 900)
        #expect(world.lifecycle(first) == before, "the open prompt keeps its lifecycle, and is still held")
        let stopped: Bool = world.audits.all.contains("seam.stopped")
        #expect(!stopped, "no kill switch")
        #expect(world.socketExists && world.controller.phase == .listening)
        #expect(world.builtHosts.count == 1, "no new host")
        #expect(world.changes == changes)
        world.controller.setEnabled(false)
    }

    /// A value written outside NapCat takes effect at the next menu or
    /// Settings open, never before.
    @Test func anOutsideLifetimeAppliesAtTheNextRefresh() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        world.lifetimeStored = 2_700
        world.prompt("abcde")
        let first: PromptID = try #require(world.nextPrompt(endingIn: "suppressed.notArmed"))
        #expect(world.window(first) == 1_800, "not read yet")
        world.controller.refresh()
        #expect(world.controller.promptLifetimeSeconds == 2_700)
        world.prompt("bcdef")
        let second: PromptID = try #require(world.nextPrompt(endingIn: "suppressed.notArmed"))
        #expect(world.window(second) == 2_700)
        #expect(world.lifetimeWrites.isEmpty, "reading never writes")
        world.controller.setEnabled(false)
    }

    /// A stored value off the list reads as 30 minutes at the next refresh;
    /// a value written as handed off the list too.
    @Test func aValueOffTheListReadsAsThirtyMinutes() throws {
        let world = try ApprovalsWorld()
        world.lifetimeStored = 600
        world.controller.refresh()
        #expect(world.controller.promptLifetimeSeconds == 600)
        world.lifetimeStored = "600"
        world.controller.refresh()
        #expect(world.controller.promptLifetimeSeconds == 1_800, "text")
        world.controller.setPromptLifetime(1_234)
        #expect(world.lifetimeWrites == [1_234], "written as handed")
        #expect(world.lifetimeStored as? Int == 1_234)
        #expect(world.controller.promptLifetimeSeconds == 1_800, "and read as 30 minutes")
    }

    /// Off: a change is stored and applied, and nothing is built, probed or
    /// listened for; switched on, the first prompt takes it.
    @Test func aChangeWhileOffIsStoredAndBuildsNothing() throws {
        let world = try ApprovalsWorld()
        world.controller.setPromptLifetime(300)
        #expect(world.lifetimeWrites == [300])
        #expect(world.controller.promptLifetimeSeconds == 300)
        #expect(world.builtHosts.isEmpty && world.probes == 0, "no host, no probe")
        #expect(!world.scratch.exists(world.scratch.directoryPath), "not even the socket's directory exists")
        #expect(world.controller.phase == .off && world.audits.all.isEmpty)
        world.controller.setEnabled(true)
        world.prompt("abcde")
        let id: PromptID = try #require(world.nextPrompt(endingIn: "suppressed.notArmed"))
        #expect(world.window(id) == 300)
        world.controller.setEnabled(false)
    }

    /// After the quit: a change is still stored, and nothing starts.
    @Test func aChangeAfterTheQuitStartsNothing() throws {
        let world = try ApprovalsWorld()
        world.controller.shutdown()
        world.controller.setPromptLifetime(600)
        #expect(world.lifetimeWrites == [600])
        #expect(world.controller.promptLifetimeSeconds == 600)
        #expect(world.builtHosts.isEmpty && world.probes == 0, "nothing built")
        #expect(world.controller.phase == .off && !world.socketExists)
        #expect(world.audits.all.isEmpty, "nothing started or stopped")
    }

    /// Fifty changes on the main actor while two readers on threads of
    /// their own read the cell throughout: one on the host's queue, one on
    /// no queue at all. Each reads before the changes start; after each
    /// change the lifetime is held still until each reader has read inside
    /// it. Nothing traps, every value either reader read is a choice, each
    /// reads the applied value inside every applied lifetime, the last one
    /// included, and both threads end before the test does.
    @Test func theLifetimeIsReadFromAnyQueueWhileItChanges() throws {
        let world = try ApprovalsWorld()
        world.controller.setEnabled(true)
        let host: ApprovalSeamHost = try #require(world.host)
        let queue: DispatchQueue = host.queue
        let cell: PromptLifetimeInForce = world.lifetime
        let choices: [Int] = RemoteApprovalsPolicy.promptLifetimeChoices
        let window = ApprovalsLifetimeWindow()
        let onHostQueue: @Sendable () -> Int = { queue.sync { cell.currentSeconds } }
        let anywhere: @Sendable () -> Int = { cell.currentSeconds }
        let readers: [ApprovalsLifetimeReader] = [onHostQueue, anywhere].map { ApprovalsLifetimeReader(window: window, read: $0) }
        defer {
            for reader in readers { reader.stop() }
            let ends: [ApprovalsLifetimeReader.Ended?] = readers.map { $0.ended.next() }
            #expect(ends.allSatisfy { ($0?.reads ?? 0) > 0 }, "every reader read, and its thread ended: \(ends)")
            let read: Set<Int> = ends.reduce(into: []) { $0.formUnion($1?.values ?? []) }
            #expect(!read.isEmpty && read.isSubset(of: Set(choices)), "every value read is a choice: \(read.sorted())")
        }
        var last: Int = world.controller.promptLifetimeSeconds
        try Self.waitForEachReader(inside: ApprovalsLifetimeWindow.Applied(round: 0, seconds: last), of: window, readers)
        for round in 1...50 {
            last = choices[(round - 1) % choices.count]
            window.publish(nil)
            world.controller.setPromptLifetime(last)
            try Self.waitForEachReader(inside: ApprovalsLifetimeWindow.Applied(round: round, seconds: last), of: window, readers)
        }
        let onHost: Int? = host.withIntake { _ in cell.currentSeconds }
        #expect(onHost == last && world.controller.promptLifetimeSeconds == last)
        for reader in readers {
            #expect(reader.readings.all.count == 51, "one read inside each applied lifetime")
        }
        window.publish(nil)
        world.controller.setEnabled(false)
    }

    /// Publishes `applied` and holds the lifetime there until each reader
    /// has read the cell inside it (within the arrival deadline), then
    /// checks what each read.
    static func waitForEachReader(inside applied: ApprovalsLifetimeWindow.Applied, of window: ApprovalsLifetimeWindow,
                                  _ readers: [ApprovalsLifetimeReader]) throws {
        window.publish(applied)
        let state: String = "round \(applied.round), \(applied.seconds) s"
        for (index, reader) in readers.enumerated() {
            let reading: ApprovalsLifetimeReader.Reading = try #require(
                reader.readings.next(where: { $0.window == applied }), "reader \(index) read inside \(state)")
            #expect(reading.seconds == applied.seconds, "reader \(index) read \(reading.seconds) inside \(state)")
        }
    }

    /// The production factory with the longest lifetime in force: twenty
    /// forwardable prompts over the real socket, each kept on the Mac with
    /// that window, and the record path never asks for its database.
    @Test func theLongestLifetimeStillForwardsNothing() throws {
        let world = try ApprovalsWorld()
        world.lifetimeStored = 3_600
        world.controller.reconcile()
        #expect(world.controller.promptLifetimeSeconds == 3_600)
        world.controller.setEnabled(true)
        let letters: [Character] = Array("abcdefghij")
        for stem in ["aaaa", "bbbb"] {
            for letter in letters { world.prompt(stem + String(letter)) }
        }
        var kept: [PromptID] = []
        for _ in 0..<20 {
            kept.append(try #require(world.nextPrompt(endingIn: "suppressed.notArmed"), "every prompt is kept, unarmed"))
        }
        #expect(Set(kept).count == 20)
        for id in kept { #expect(world.window(id) == 3_600) }
        #expect(world.databaseAsks.all.isEmpty, "the database is never asked for")
        #expect(world.database.submitted.isEmpty, "nothing is submitted")
        #expect(!world.audits.all.contains { $0.hasSuffix(" forwarded") || $0.hasSuffix(" forwardFailed") })
        world.controller.setEnabled(false)
    }
}

/// #312: through the production fail-dark factory with no record path (as
/// in a build that cannot reach iCloud), the remembered prompts stay
/// untouched — no prompt is saved, so nothing is remembered, no deletion is
/// sent and no deletion timer is ever scheduled — and the launch pass runs
/// only when the app calls it.
@MainActor
struct RemoteApprovalsWithdrawalTests {
    /// Twenty listed prompts, the toggle on, off and on: each kept on the
    /// Mac unarmed; no remembered value written, no deletion timer, no
    /// deletion, and the database never asked for.
    @Test func theUnarmedHostRemembersAndDeletesNothing() throws {
        let world = try ApprovalsWorld()
        let letters: [Character] = Array("abcdefghijkmnopqrstu")
        world.controller.setEnabled(true)
        for letter in letters.prefix(10) {
            world.prompt(String(repeating: letter, count: 5))
            #expect(world.nextPrompt(endingIn: "suppressed.notArmed") != nil)
        }
        #expect(world.host?.isWithdrawalTimerScheduled == false)
        world.controller.setEnabled(false)
        #expect(world.waitForNote(.seamClosed), "the off disconnects the server; the next prompt connects anew")
        #expect(world.host?.isWithdrawalTimerScheduled == false)
        world.controller.setEnabled(true)
        for letter in letters.dropFirst(10) {
            world.prompt(String(repeating: letter, count: 5))
            #expect(world.nextPrompt(endingIn: "suppressed.notArmed") != nil)
        }
        _ = world.host?.withIntake { _ in }
        #expect(world.host?.isWithdrawalTimerScheduled == false)
        #expect(world.listWrites.all.isEmpty, "nothing remembered")
        #expect(world.remembered.ends.isEmpty)
        #expect(world.database.submitted.isEmpty, "nothing saved or deleted")
        #expect(world.databaseAsks.all.isEmpty, "the database is never asked for")
        world.controller.setEnabled(false)
    }

    /// Building the toggle runs no launch pass; each call of the launch
    /// method runs it once, whatever the toggle says.
    @Test func theLaunchPassRunsOncePerCallAndNeverByItself() throws {
        let world = try ApprovalsWorld()
        #expect(world.launchPasses == 0, "building the toggle runs none")
        world.controller.reconcile()
        world.controller.setEnabled(true)
        world.controller.setEnabled(false)
        #expect(world.launchPasses == 0, "nor does the toggle")
        world.controller.withdrawRememberedPrompts()
        #expect(world.launchPasses == 1)
        world.controller.withdrawRememberedPrompts()
        #expect(world.launchPasses == 2)
    }
}
