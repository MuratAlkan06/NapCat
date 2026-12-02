// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import CryptoKit
import Testing
@testable import NapCat
@testable import NapCatChannel
@testable import NapCatSeam
@testable import NapCatWire

/// #316: the arming check's facts, played by the test: the switch's latch
/// and the record path as values the test sets, and the paired-key slot
/// over an in-memory item and an in-memory outstanding-Unpair record. Every
/// read is noted, in order ("latch", "path", "slot").
final class ArmingFacts: @unchecked Sendable {
    private let lock = NSLock()
    private var latched: Bool
    private var path: Bool
    private var offAtSlotRead = false
    private var reads: [String] = []
    let items = FakeTopicStore()
    let record = FakeTopicStore()
    let keys: PairedKeyStore

    init(latched: Bool = true, recordPath: Bool = true) {
        self.latched = latched
        path = recordPath
        keys = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: record))
        items.setObserver { @Sendable [weak self] call in
            guard call == "read", let self else { return }
            self.locked {
                self.reads.append("slot")
                if self.offAtSlotRead { self.latched = false }
            }
        }
    }

    func readLatch() -> Bool { locked { reads.append("latch"); return latched } }
    func readPath() -> Bool { locked { reads.append("path"); return path } }
    /// Every read since the last `clearReads()`, in order.
    var order: [String] { locked { reads } }
    func clearReads() { locked { reads.removeAll() } }
    func setLatched(_ on: Bool) { locked { latched = on } }
    func setRecordPath(_ on: Bool) { locked { path = on } }
    /// The switch goes off as the slot's item is read.
    func latchOffAtSlotRead() { locked { offAtSlotRead = true } }

    /// The paired phone, as Codes Match commits it.
    func pair() throws {
        #expect(keys.commit(try PairedKeyStoreTests.phone()))
    }

    /// The production check over these facts.
    var gate: @Sendable () -> Bool {
        RemoteApprovalsController.armingCheck(toggleOn: { @Sendable in self.readLatch() },
                                             recordPath: { @Sendable in self.readPath() }, keys: keys)
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

/// #316: the arming check, pure, over facts the test plays: read in the
/// order switch, record path, slot, switch; off reads nothing more; no
/// record path reads no slot; `.paired` alone arms; the switch going off
/// during the slot's read keeps the prompt; and every call reads every
/// fact again (nothing is cached when the check is built).
struct ApprovalArmingGateTests {
    @Test func everyTermTrueArmsInOrder() throws {
        let facts = ArmingFacts()
        try facts.pair()
        facts.clearReads()
        #expect(facts.gate())
        #expect(facts.order == ["latch", "path", "slot", "latch"], "switch, record path, slot, switch again")
        #expect(facts.items.readCount == 1, "one read of the slot's item")
    }

    @Test func theSwitchOffReadsNothingElse() throws {
        let facts = ArmingFacts(latched: false)
        try facts.pair()
        facts.clearReads()
        let reads: Int = facts.items.readCount
        #expect(!facts.gate())
        #expect(facts.order == ["latch"], "off: no record path, no slot")
        #expect(facts.items.readCount == reads && facts.record.readCount == 0, "the slot is never read for arming")
    }

    @Test func noRecordPathReadsNoSlot() throws {
        let facts = ArmingFacts(recordPath: false)
        try facts.pair()
        facts.clearReads()
        let reads: Int = facts.items.readCount
        #expect(!facts.gate())
        #expect(facts.order == ["latch", "path"])
        #expect(facts.items.readCount == reads && facts.record.readCount == 0, "the slot is never read for arming")
    }

    /// Every slot that is not `.paired` keeps the prompt, and the switch is
    /// not read again.
    enum Slot: String, CaseIterable, Sendable {
        case empty, unreadable, notAPairing, unpairOutstanding
    }

    @Test(arguments: Slot.allCases)
    func anySlotButPairedKeeps(_ slot: Slot) throws {
        let facts = ArmingFacts()
        let expected: PairedPhoneRead
        switch slot {
        case .empty:
            expected = .notPaired
        case .unreadable:
            try facts.pair()
            facts.items.setReadAnswer(.failed(status: -25_293))
            expected = .unreadable
        case .notAPairing:
            facts.items.replaceValue("not a pairing")
            expected = .unreadable
        case .unpairOutstanding:
            try facts.pair()
            facts.items.setFailDeletes(true)
            #expect(!facts.keys.unpair(), "vacuity: the keychain refused the deletion")
            expected = .unpairOutstanding
        }
        #expect(facts.keys.read() == expected, "vacuity: the slot reads \(expected)")
        facts.clearReads()
        #expect(!facts.gate())
        #expect(facts.order == ["latch", "path", "slot"])
    }

    @Test func theSwitchGoingOffDuringTheSlotsReadKeeps() throws {
        let facts = ArmingFacts()
        try facts.pair()
        facts.latchOffAtSlotRead()
        facts.clearReads()
        #expect(!facts.gate(), "the last read of the switch finds it off")
        #expect(facts.order == ["latch", "path", "slot", "latch"])
    }

    /// One check, built once while every fact reads false, then called
    /// again and again: each call reads every fact anew.
    @Test func everyCallReadsEveryFactAgain() throws {
        let facts = ArmingFacts(latched: false, recordPath: false)
        let gate: @Sendable () -> Bool = facts.gate
        #expect(facts.order.isEmpty, "building the check reads nothing")
        try facts.pair()
        facts.setLatched(true)
        facts.setRecordPath(true)
        facts.clearReads()
        #expect(gate(), "facts made true after the check was built")
        #expect(gate())
        #expect(facts.order == ["latch", "path", "slot", "latch", "latch", "path", "slot", "latch"])
        facts.items.replaceValue(nil)
        #expect(!gate(), "the slot emptied between two prompts")
        facts.setRecordPath(false)
        facts.items.replaceValue(PairedKeyStore.text(of: try PairedKeyStoreTests.phone()))
        #expect(!gate(), "the record path gone between two prompts")
        facts.setRecordPath(true)
        #expect(gate())
        facts.setLatched(false)
        #expect(!gate(), "the switch off between two prompts")
    }
}

/// A switch read that answers from a script, one answer a read, the last
/// answer for every later read; every read is counted.
final class ScriptedSwitch: @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [Bool]
    private var count = 0

    init(_ answers: [Bool]) { self.answers = answers }

    func read() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return answers.count > 1 ? answers.removeFirst() : answers.first ?? false
    }

    var reads: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

/// A fact the test sets, and how often it was read.
final class CountedFact: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool
    private var count = 0

    init(_ value: Bool) { self.value = value }

    func read() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return value
    }

    var reads: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

/// #316: the app's production host factory (`failDarkHost`, the very
/// function the app's one host is built by, with the arming check inside
/// it) behind the toggle, over a real socket and a real relay, with every
/// fact the production factory reads played by the test: the toggle's own
/// latch (or a scripted switch read), a record-path fact, an in-memory slot
/// and a database the test holds. Claude Code's stdio, CloudKit and the
/// phone are the only things played; no defaults, keychain or home is
/// touched. Every read of the slot's item is recorded.
@MainActor
final class GatedApprovals {
    /// One read of the slot's item, as it was made.
    struct SlotRead: Equatable, Sendable {
        /// On the seam's queue (`seamQueue` marks it).
        let onSeamQueue: Bool
        /// What the toggle's latch read then.
        let latched: Bool
    }

    let database = HeldApprovalDatabase()
    /// Each time the record path asked for its database.
    let asks = ApprovalsInbox<Void>()
    let recordPath: CountedFact
    let items = FakeTopicStore()
    let record = FakeTopicStore()
    let keys: PairedKeyStore
    let slotReads = ApprovalsInbox<SlotRead>()
    let seamQueue = QueueMark()
    /// The remembered list's writes, in order, also noted in the
    /// database's journal.
    let listWrites = ApprovalsInbox<[String: Int]>()
    let world: ApprovalsWorld

    /// `recordPath`: the record path's fact. `toggleOn`: a scripted switch
    /// read in place of the toggle's latch (nil: the latch, as the app
    /// hands it). `switchedOn`: the toggle is switched on (#316: false
    /// leaves it as built, with nothing stored, for a launch to read).
    init(recordPath: Bool = true, toggleOn script: ScriptedSwitch? = nil, switchedOn: Bool = true) throws {
        let path = CountedFact(recordPath)
        self.recordPath = path
        let keys = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: record))
        self.keys = keys
        let latch = RemoteApprovalsLatch()
        let reads = slotReads
        let mark = seamQueue
        items.setObserver { @Sendable call in
            guard call == "read" else { return }
            reads.put(SlotRead(onSeamQueue: mark.isCurrent, latched: latch.isLatchedOn))
        }
        let database = self.database
        let asks = self.asks
        let writes = listWrites
        let journal = database.journal
        let list = RememberedPromptList(nil, write: { @Sendable value in
            writes.put(value)
            journal.put("write " + value.keys.sorted().map { "\($0)=\(value[$0] ?? 0)" }.joined(separator: " "))
        })
        let toggleOn: @Sendable () -> Bool
        if let script {
            toggleOn = { @Sendable in script.read() }
        } else {
            toggleOn = { @Sendable in latch.isLatchedOn }
        }
        let cell = PromptLifetimeInForce(RemoteApprovalsPolicy.defaultPromptLifetimeSeconds)
        world = try ApprovalsWorld(latch: latch, lifetime: cell, recordPath: { @Sendable in path.read() }, makeHost: { socket, audit in
            RemoteApprovalsController.failDarkHost(socketPath: socket, secrets: { @Sendable in [] },
                                                   promptLifetime: { @Sendable in cell.currentSeconds },
                                                   keys: keys, toggleOn: toggleOn,
                                                   recordPath: { @Sendable in path.read() },
                                                   remembered: list,
                                                   database: { @Sendable in
                                                       asks.put(())
                                                       return database
                                                   }, audit: audit)
        })
        if switchedOn { switchOn() }
    }

    /// The owner's switch-on, then the seam's queue marked.
    func switchOn() {
        world.controller.setEnabled(true)
        markHostQueue()
    }

    /// The host the toggle built, its queue marked as the seam's.
    func markHostQueue() {
        if let host = world.host { seamQueue.mark(host.queue) }
    }

    /// The phone becomes the paired one, as Codes Match commits it.
    func pair(_ key: P256.Signing.PrivateKey = ApprovalRecordRoutingTests.phone) throws {
        let phone: PairedPhone = try #require(PairedPhone(publicKey: Array(key.publicKey.x963Representation),
                                                          pairedAt: RoutedIntake.wallClock))
        #expect(keys.commit(phone))
    }

    /// A Bash prompt for one of the listed commands.
    func promptListed(_ request: String = "abcde") {
        world.prompt(request, preview: #"{"command":"make test"}"#)
    }

    /// A listed prompt, sent: relayed, saved, confirmed. Its ID and its
    /// record as written.
    func forward(_ request: String = "abcde") throws -> (PromptID, CKRecord) {
        promptListed(request)
        let operation: CKModifyRecordsOperation = try #require(database.handed.next(where: HeldApprovalDatabase.saves), "a save is submitted")
        let id: PromptID = try #require(HeldApprovalDatabase.prompt(of: operation))
        let written: CKRecord = try #require(operation.recordsToSave?.first)
        let index: Int = try #require(database.saves.firstIndex { $0 === operation })
        database.answer(save: index, ArmedApprovals.saved)
        #expect(heard(id, "forwarded"))
        return (id, written)
    }

    /// Waits for the next lifecycle line of `id` ending in `code`.
    func heard(_ id: PromptID, _ code: String) -> Bool {
        world.audits.next(where: { $0 == "prompt=\(id.hex) \(code)" }) != nil
    }

    /// Everything queued on the seam's queue so far has run.
    func settled() { _ = world.host?.withIntake { _ in } }

    /// Nothing was asked of iCloud, saved or remembered.
    var nothingSent: Bool { asks.all.isEmpty && database.all.isEmpty && listWrites.all.isEmpty }

    /// Waits, a bounded time, until the decision poll reads `scheduled`.
    func pollReads(_ scheduled: Bool) -> Bool {
        let deadline = Date().addingTimeInterval(ApprovalsInbox<Void>.arrivalSeconds)
        while Date() < deadline {
            if world.host?.isPollingDecisions == scheduled { return true }
            usleep(5_000)
        }
        return false
    }
}

/// #316: through the production host factory with the arming check inside
/// it: a listed command is sent to the paired iPhone only while the switch
/// is on, an iPhone is paired and the build can reach iCloud; every other
/// kind of prompt, and every prompt while any term reads false, stays on
/// this Mac and sends nothing; the owner's off, a session's end and a
/// relaunch withdraw what was sent; and a signed answer from the paired
/// iPhone is verified and withheld from Claude Code.
@MainActor
struct ApprovalArmingFactoryTests {
    @Test func aListedCommandIsSentWhenEveryTermHolds() throws {
        let gated = try GatedApprovals()
        try gated.pair()
        gated.promptListed()
        let save: CKModifyRecordsOperation = try #require(gated.database.handed.next(where: HeldApprovalDatabase.saves))
        let id: PromptID = try #require(HeldApprovalDatabase.prompt(of: save))
        let records: [CKRecord] = save.recordsToSave ?? []
        #expect(records.count == 1 && records.first?.recordType == ApprovalWire.RecordType.prompt.rawValue, "one prompt record")
        #expect(save.savePolicy == .ifServerRecordUnchanged && (save.recordIDsToDelete ?? []).isEmpty, "saved create-only")
        #expect(ArmedApprovals.statedSpan(of: save) == RemoteApprovalsPolicy.defaultPromptLifetimeSeconds, "the lifetime in force")
        let journal: [String] = gated.database.journal.all
        #expect(journal.count == 2 && journal.first?.hasPrefix("write \(id.hex)=") == true && journal.last == "save \(id.hex)",
                "remembered, then submitted: \(journal)")
        gated.database.answer(save: 0, ArmedApprovals.saved)
        #expect(gated.heard(id, "forwarded"))
        #expect(gated.pollReads(true), "the decision poll runs while it is forwarded")
        #expect(gated.slotReads.all == [GatedApprovals.SlotRead(onSeamQueue: true, latched: true)],
                "the slot read once, on the seam's queue, as the prompt opened")
        #expect(gated.recordPath.reads == 1 && gated.asks.all.count == 1)
        gated.world.controller.setEnabled(false)
    }

    struct KeptKind: Sendable, CustomTestStringConvertible {
        let name: String
        let tool: String
        let preview: String
        var testDescription: String { name }
    }

    nonisolated static let keptKinds: [KeptKind] = [
        KeptKind(name: "a privileged command", tool: "Bash", preview: #"{"command":"sudo -n true"}"#),
        KeptKind(name: "a secrets location", tool: "Bash", preview: #"{"command":"cat /Users/someone/.ssh/id_ed25519"}"#),
        KeptKind(name: "a Read", tool: "Read", preview: #"{"file_path":"/Users/someone/notes.txt"}"#),
        KeptKind(name: "a command off the list", tool: "Bash", preview: #"{"command":"ls -la"}"#),
        KeptKind(name: "two commands joined", tool: "Bash", preview: #"{"command":"make test && git status"}"#),
        KeptKind(name: "a command holding a dollar sign", tool: "Bash", preview: #"{"command":"make test $HOME"}"#),
    ]

    /// Every term true, every other kind stays on this Mac with the gate's
    /// own code: nothing saved, remembered or asked of iCloud.
    @Test(arguments: keptKinds)
    func everyOtherKindStaysOnTheMac(_ kind: KeptKind) throws {
        let classified = ApprovalGate.classify(toolName: kind.tool, inputPreview: kind.preview, topic: .absent, policy: .listedOnly)
        guard case .suppress(let kept) = classified else {
            Issue.record("vacuity: the gate keeps \(kind.name), got \(classified)")
            return
        }
        let gated = try GatedApprovals()
        try gated.pair()
        gated.world.stdin(RelayHarness.permissionRequest("abcde", tool: kind.tool, preview: kind.preview))
        let code: String = ApprovalAuditEvent.code(.suppressed(.gate(kept)))
        #expect(gated.world.audits.next(where: { $0.hasPrefix("prompt=") && $0.hasSuffix(" " + code) }) != nil,
                "kept with the gate's own code, \(code)")
        gated.settled()
        #expect(gated.nothingSent)
        #expect(!gated.world.audits.all.contains { $0.hasSuffix(" forwarded") })
        gated.world.controller.setEnabled(false)
    }

    /// A build that cannot reach iCloud: every listed prompt stays on this
    /// Mac, the slot is never read for arming and iCloud is never asked.
    @Test func noRecordPathKeepsEveryPromptAndReadsNoSlot() throws {
        let gated = try GatedApprovals(recordPath: false)
        try gated.pair()
        for request in ["abcde", "bcdef", "cdefg"] {
            gated.promptListed(request)
            #expect(gated.world.nextPrompt(endingIn: "suppressed.notArmed") != nil)
        }
        gated.settled()
        #expect(gated.slotReads.all.isEmpty, "the slot is never read for arming")
        #expect(gated.recordPath.reads == 3, "the record path read once a prompt")
        #expect(gated.nothingSent)
        gated.world.controller.setEnabled(false)
    }

    enum NoPairing: String, CaseIterable, Sendable {
        case notPaired, unreadable, unpairOutstanding
    }

    /// No iPhone paired, a slot that cannot be read, or an Unpair that has
    /// not gone through: every listed prompt stays on this Mac.
    @Test(arguments: NoPairing.allCases)
    func noPairingKeepsEveryPrompt(_ slot: NoPairing) throws {
        let gated = try GatedApprovals()
        switch slot {
        case .notPaired:
            break
        case .unreadable:
            try gated.pair()
            gated.items.setReadAnswer(.failed(status: -25_293))
        case .unpairOutstanding:
            try gated.pair()
            gated.items.setFailDeletes(true)
            #expect(!gated.keys.unpair(), "vacuity: the keychain refused the deletion")
        }
        let before: Int = gated.slotReads.all.count
        gated.promptListed()
        #expect(gated.world.nextPrompt(endingIn: "suppressed.notArmed") != nil)
        gated.settled()
        #expect(gated.nothingSent)
        #expect(gated.slotReads.all.dropFirst(before).map(\.onSeamQueue) == [true], "the slot read once, on the seam's queue")
        gated.world.controller.setEnabled(false)
    }

    /// The switch reads on as the check starts and off after the slot's
    /// read: the prompt stays on this Mac.
    @Test func theSwitchGoingOffDuringTheCheckKeepsThePrompt() throws {
        let script = ScriptedSwitch([true, false])
        let gated = try GatedApprovals(toggleOn: script)
        try gated.pair()
        gated.promptListed()
        #expect(gated.world.nextPrompt(endingIn: "suppressed.notArmed") != nil)
        gated.settled()
        #expect(script.reads == 2, "the switch read before and after the slot")
        #expect(gated.slotReads.all.count == 1)
        #expect(gated.nothingSent)
        gated.world.controller.setEnabled(false)
    }

    /// The owner's off: a sent prompt is withdrawn (its record and its
    /// decision record, one deletion), the poll stops at once, and a
    /// decision that arrives afterwards is ignored.
    @Test func theOwnersOffWithdrawsASentPromptAndIgnoresItsDecision() throws {
        let gated = try GatedApprovals()
        try gated.pair()
        let (id, _) = try gated.forward()
        gated.world.controller.setEnabled(false)
        #expect(gated.heard(id, "retracted.killSwitch"))
        let deletion: CKModifyRecordsOperation = try #require(gated.database.handed.next(where: { !HeldApprovalDatabase.saves($0) }))
        #expect((deletion.recordIDsToDelete ?? []).map(\.recordName) == ArmedApprovals.retraction(id))
        #expect(gated.world.host?.isPollingDecisions == false, "stopped at once")
        gated.world.decide(id, .allow)
        #expect(gated.heard(id, "ignored.retracted"))
        #expect(gated.world.emitted.next(within: 0.3) == nil, "no verdict reaches Claude Code")
    }

    /// The paired iPhone's signed answer is fetched by the poll, verified
    /// against the paired key on the seam's queue and decides the prompt;
    /// the channel server withholds the verdict, so nothing reaches Claude
    /// Code; the prompt's two records are deleted.
    @Test func aSignedAnswerIsVerifiedAndWithheld() throws {
        let gated = try GatedApprovals()
        try gated.pair()
        let (id, prompt) = try gated.forward()
        let fetch: CKFetchRecordsOperation = try #require(gated.database.fetchesHanded.next(), "the poll asks for its decision")
        ArmedApprovals.answer(fetch, [try ApprovalRecordRoutingTests.phoneDecision(for: prompt, .allow)])
        #expect(gated.heard(id, "decided.remote.allow"))
        #expect(gated.world.waitForNote(.verdictWithheld), "the verdict frame reached the channel server")
        #expect(gated.world.emitted.next(within: 0.3) == nil, "nothing reaches Claude Code")
        let deletion: CKModifyRecordsOperation = try #require(gated.database.handed.next(where: { !HeldApprovalDatabase.saves($0) }))
        #expect((deletion.recordIDsToDelete ?? []).map(\.recordName) == ArmedApprovals.retraction(id))
        let read = GatedApprovals.SlotRead(onSeamQueue: true, latched: true)
        #expect(gated.slotReads.all == [read, read], "read by the check as it opened and by the verifier")
        gated.world.controller.setEnabled(false)
    }

    /// A session's end withdraws its sent prompt; a relaunch's launch pass
    /// deletes the prompt this run remembered, by its two names.
    @Test func aSessionsEndAndARelaunchWithdrawWhatWasSent() throws {
        let gated = try GatedApprovals()
        try gated.pair()
        let (id, _) = try gated.forward()
        _ = gated.world.host?.withIntake { intake in intake.prompts[id].map { intake.connectionClosed($0.connection) } }
        #expect(gated.heard(id, "retracted.sessionEnded"))
        let deletion: CKModifyRecordsOperation = try #require(gated.database.handed.next(where: { !HeldApprovalDatabase.saves($0) }))
        #expect((deletion.recordIDsToDelete ?? []).map(\.recordName) == ArmedApprovals.retraction(id))
        gated.world.controller.setEnabled(false)
        gated.settled()
        let stored: [String: Int] = try #require(gated.listWrites.all.first)
        #expect(stored.keys.sorted() == [id.hex], "vacuity: the run remembered its prompt")
        let database = ScriptedApprovalDatabase(deletions: ModifyOperationScript(RoutedIntake.deleted))
        RememberedPromptList(stored, write: { _ in }).withdrawAll(database: { database }, audit: { _ in })
        #expect(database.submitted.map { ($0.recordIDsToDelete ?? []).map(\.recordName) } == [ArmedApprovals.retraction(id)])
    }

    /// #316: the first launch of a build that can send, paired and able to
    /// reach iCloud. The switch's key holds no on (the key it used before
    /// is never read: PersistenceTests), so the launch read finds the
    /// switch off: no host is built, a listed prompt stays in the terminal,
    /// and nothing is read for arming, remembered or sent. The owner's
    /// switch-on then stores true, and one listed prompt is saved once.
    @Test func theFirstLaunchSendsNothingUntilTheSwitchIsTurnedOn() throws {
        let gated = try GatedApprovals(switchedOn: false)
        try gated.pair()
        gated.world.controller.reconcile()
        #expect(gated.world.controller.phase == .off, "the launch read finds the switch off")
        #expect(gated.world.builtHosts.isEmpty, "no host is built")
        gated.promptListed("abcde")
        #expect(gated.world.waitForNote(.heldNoSeam), "nothing listens: the prompt stays in the terminal")
        #expect(gated.nothingSent)
        #expect(gated.slotReads.all.isEmpty, "the slot is never read for arming")
        #expect(gated.recordPath.reads == 0, "the record path is never read")
        #expect(gated.world.writes.isEmpty, "the launch writes nothing")

        gated.switchOn()
        let stored: Bool? = gated.world.stored as? Bool
        #expect(gated.world.writes == [true] && stored == true, "the owner's switch-on is stored")
        #expect(gated.world.controller.phase == .listening)
        let (id, _) = try gated.forward("bcdef")
        gated.settled()
        let saved: [String] = gated.database.saves.flatMap { ($0.recordsToSave ?? []).map(\.recordID.recordName) }
        #expect(saved == [id.hex], "one listed prompt, saved once")
        #expect(gated.slotReads.all == [GatedApprovals.SlotRead(onSeamQueue: true, latched: true)])
        #expect(gated.recordPath.reads == 1 && gated.asks.all.count == 1)
        gated.world.controller.setEnabled(false)
    }

    /// #316: a later launch, with the switch's own key holding the on the
    /// owner gave: the launch read finds it on, and a listed prompt is
    /// saved once.
    @Test func aLaterLaunchWithTheSwitchStoredOnSendsAListedPrompt() throws {
        let gated = try GatedApprovals(switchedOn: false)
        try gated.pair()
        gated.world.stored = true
        gated.world.controller.reconcile()
        #expect(gated.world.controller.phase == .listening, "the launch read finds the switch on")
        gated.markHostQueue()
        #expect(gated.world.writes.isEmpty, "the launch writes nothing")
        let (id, _) = try gated.forward()
        gated.settled()
        let saved: [String] = gated.database.saves.flatMap { ($0.recordsToSave ?? []).map(\.recordID.recordName) }
        #expect(saved == [id.hex], "one listed prompt, saved once")
        #expect(gated.slotReads.all == [GatedApprovals.SlotRead(onSeamQueue: true, latched: true)])
        gated.world.controller.setEnabled(false)
    }
}
