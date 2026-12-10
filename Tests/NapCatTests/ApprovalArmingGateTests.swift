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
    /// #339: the slot's live marker's medium.
    let marker = FakeTopicStore()
    let keys: PairedKeyStore

    init(latched: Bool = true, recordPath: Bool = true) {
        self.latched = latched
        path = recordPath
        keys = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: record), liveMarker: PairingLiveMarker(medium: marker))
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
        let reads: Int = facts.items.readCount
        #expect(facts.gate())
        #expect(facts.order == ["latch", "path", "slot", "latch"], "switch, record path, slot, switch again")
        #expect(facts.items.readCount == reads + 1, "one read of the slot's item")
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
        case empty, unreadable, notAPairing, unpairOutstanding, notLive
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
        case .notLive:
            // #339: a stored key no live marker names.
            try facts.pair()
            facts.marker.replaceValue(nil)
            expected = .notLive
        }
        #expect(facts.keys.read() == expected, "vacuity: the slot reads \(expected)")
        facts.clearReads()
        #expect(!facts.gate())
        #expect(facts.order == ["latch", "path", "slot"])
    }

    /// #268: after a relaunch the refused Unpair is held by the record's
    /// second copy alone (its file write was refused too): the check keeps
    /// the prompt. With that copy gone, it would arm.
    @Test func theRecordsSecondCopyAloneKeeps() throws {
        let items = FakeTopicStore()
        let file = FakeTopicStore()
        let copy = FakeTopicStore()
        let marker = FakeTopicStore()
        let first = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: file, preference: copy), liveMarker: PairingLiveMarker(medium: marker))
        #expect(first.commit(try PairedKeyStoreTests.phone()))
        items.setFailDeletes(true)
        file.setFailWrites(true)
        marker.setFailDeletes(true)
        #expect(!first.unpair(), "vacuity: the keychain refused the deletion")
        #expect(file.storedValue == nil && copy.storedValue != nil, "vacuity: the copy alone")
        #expect(marker.storedValue != nil, "vacuity: #339: and the marker's removal refused too")

        let relaunched = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: file, preference: copy),
                                        liveMarker: PairingLiveMarker(medium: marker))
        let gate = RemoteApprovalsController.armingCheck(toggleOn: { @Sendable in true }, recordPath: { @Sendable in true },
                                                         keys: relaunched)
        #expect(relaunched.read() == .unpairOutstanding)
        #expect(!gate(), "the copy alone keeps the prompt")
        copy.replaceValue(nil)
        #expect(gate(), "vacuity: the copy was what held it")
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
    /// #326: every note the channel server logs for a verdict frame,
    /// whatever its answer switch and its marks make of it.
    nonisolated static let verdictNotes: Set<ChannelNote> = [.verdictWithheld, .verdictRelayed, .verdictNotListed, .verdictIgnored]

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
    /// #339: the slot's live marker's medium.
    let marker = FakeTopicStore()
    /// #339: what notes each read of the slot's item in `slotReads`.
    private let observeItem: @Sendable (String) -> Void
    /// #339: the item reads the pairings' own read-backs started (the held
    /// store, in a world built with a read deadline, counts every read).
    private(set) var pairingReads = 0
    /// #316: in a world built with a read deadline, the slot's item as the
    /// deadline wraps it (`items`, behind reads the test can hold); nil in
    /// every other world, whose slot reads `items` directly.
    let held: HeldItemStore?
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
    /// `deadline`: the slot is built over the read deadline, as the app
    /// builds it, with this test deadline, over `held` (nil: over `items`).
    init(recordPath: Bool = true, toggleOn script: ScriptedSwitch? = nil, switchedOn: Bool = true,
         deadline: Double? = nil) throws {
        let path = CountedFact(recordPath)
        self.recordPath = path
        let slotItem: any TopicStore
        if let deadline {
            let wrapped = HeldItemStore(items)
            held = wrapped
            slotItem = KeychainReadDeadline(wrapped, seconds: deadline)
        } else {
            held = nil
            slotItem = items
        }
        let keys = PairedKeyStore(items: slotItem, unpairs: UnpairRecord(medium: record), liveMarker: PairingLiveMarker(medium: marker))
        self.keys = keys
        let latch = RemoteApprovalsLatch()
        let reads = slotReads
        let mark = seamQueue
        let observe: @Sendable (String) -> Void = { call in
            guard call == "read" else { return }
            reads.put(SlotRead(onSeamQueue: mark.isCurrent, latched: latch.isLatchedOn))
        }
        items.setObserver(observe)
        observeItem = observe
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
    /// #339: the commit's own read-back of the key is the pairing's, not a
    /// read of the decision path's, so it is not noted in `slotReads`.
    func pair(_ key: P256.Signing.PrivateKey = ApprovalRecordRoutingTests.phone) throws {
        let phone: PairedPhone = try #require(PairedPhone(publicKey: Array(key.publicKey.x963Representation),
                                                          pairedAt: RoutedIntake.wallClock))
        let started: Int = held?.started ?? 0
        items.setObserver(nil)
        #expect(keys.commit(phone))
        items.setObserver(observeItem)
        pairingReads += (held?.started ?? 0) - started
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
/// iPhone is verified and, for the listed command the channel server
/// marked, passed back to Claude Code once (#326).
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
        case notPaired, unreadable, unpairOutstanding, notLive
    }

    /// No iPhone paired, a slot that cannot be read, an Unpair that has
    /// not gone through, or (#339) a stored key no live marker names: every
    /// listed prompt stays on this Mac.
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
        case .notLive:
            try gated.pair()
            gated.marker.replaceValue(nil)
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
    /// the channel server marked the listed command it relayed, so it
    /// passes the verdict back to Claude Code, once (#326); the
    /// prompt's two records are deleted.
    @Test func aSignedAnswerIsVerifiedAndAnswersItsDialogOnce() throws {
        let gated = try GatedApprovals()
        try gated.pair()
        let (id, prompt) = try gated.forward()
        let fetch: CKFetchRecordsOperation = try #require(gated.database.fetchesHanded.next(), "the poll asks for its decision")
        ArmedApprovals.answer(fetch, [try ApprovalRecordRoutingTests.phoneDecision(for: prompt, .allow)])
        #expect(gated.heard(id, "decided.remote.allow"))
        #expect(gated.world.waitForNote(.verdictRelayed), "the verdict frame reached the channel server, which passed it back")
        #expect(gated.world.emitted.next() == RelayHarness.verdictLine("abcde", .allow), "the dialog's answer reaches Claude Code")
        #expect(gated.world.emitted.next(within: 0.3) == nil, "once, and nothing else")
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

/// #316: the production host factory with the slot built over the read
/// deadline, as the app builds it, over an item whose reads the test holds.
/// A read the keychain has not answered within the deadline counts as
/// unreadable: the prompt stays on the Mac, a decision counts for nothing,
/// and the owner's off, the waiting prompts, the quit, the menu's read and
/// Unpair each return within one deadline.
@MainActor
struct ApprovalArmingDeadlineTests {
    typealias Rows = DeadlineRows

    /// The rows' deadline.
    static let deadline: Double = 1

    /// A pairing controller over the world's own slot (the menu's and
    /// Settings' reads, and Unpair), over fakes.
    static func pairing(over keys: PairedKeyStore, killSwitch: @escaping () -> Void = {}) -> PairingController {
        PairingController(source: ScriptedPairingRecords(), keys: keys, readRemembered: { nil }, writeRemembered: { _ in },
                          makeNonce: { nil }, killSwitch: killSwitch, audit: { _ in },
                          makeTicker: { fire in ManualPairingTicker(fire) {} })
    }

    /// Reads the slot, a bounded time (the ceiling), until it reads paired.
    static func readsPairedAgain(_ keys: PairedKeyStore) -> Bool {
        let start: UInt64 = Rows.now()
        while Rows.since(start) < Rows.nanoseconds(Rows.ceiling) {
            if case .paired = keys.read() { return true }
            usleep(5_000)
        }
        return false
    }

    /// The deadline in place, the item answering: a listed prompt is saved.
    /// The item is read once, with the switch on, on the deadline's queue
    /// (off the seam's queue and off the main thread), before the save.
    @Test func aListedCommandIsSentWithTheDeadlineInPlace() throws {
        let gated = try GatedApprovals(deadline: Self.deadline)
        let held: HeldItemStore = try #require(gated.held)
        try gated.pair()
        gated.promptListed()
        let save: CKModifyRecordsOperation = try #require(gated.database.handed.next(where: HeldApprovalDatabase.saves))
        #expect(gated.slotReads.all == [GatedApprovals.SlotRead(onSeamQueue: false, latched: true)],
                "read once, with the switch on, off the seam's queue, before the save")
        #expect(gated.pairingReads == 1, "vacuity: the pairing read the key back once")
        #expect(held.calls.filter { $0.call == "read" }.dropFirst(gated.pairingReads).map(\.onMain) == [false], "off the main thread")
        let id: PromptID = try #require(HeldApprovalDatabase.prompt(of: save))
        gated.database.answer(save: 0, ArmedApprovals.saved)
        #expect(gated.heard(id, "forwarded"))
        gated.world.controller.setEnabled(false)
    }

    /// The item read unanswered: the listed prompt stays on the Mac — not
    /// saved, remembered or asked of iCloud — and the switch is read once
    /// (the check's last read is not reached).
    @Test func aListedPromptIsKeptWhileTheItemReadIsUnanswered() throws {
        let script = ScriptedSwitch([true])
        let gated = try GatedApprovals(toggleOn: script, deadline: Self.deadline)
        let held: HeldItemStore = try #require(gated.held)
        defer { held.release() }
        try gated.pair()
        held.hold()
        gated.promptListed()
        #expect(gated.world.nextPrompt(endingIn: "suppressed.notArmed") != nil)
        gated.settled()
        #expect(gated.nothingSent)
        #expect(script.reads == 1, "the switch read once")
        #expect(held.started == gated.pairingReads + 1)
        gated.world.controller.setEnabled(false)
    }

    /// The owner's off while the check waits on the item: it returns within
    /// the deadline (and the ceiling); the prompt stays on the Mac.
    @Test func theOwnersOffWhileTheCheckWaitsReturnsWithinTheDeadline() throws {
        let gated = try GatedApprovals(deadline: Self.deadline)
        let held: HeldItemStore = try #require(gated.held)
        defer { held.release() }
        try gated.pair()
        held.hold()
        gated.promptListed()
        #expect(held.waitForStarted(gated.pairingReads + 1, within: Rows.ceiling), "the check waits on the item")
        let start: UInt64 = Rows.now()
        gated.world.controller.setEnabled(false)
        let elapsed: UInt64 = Rows.since(start)
        #expect(elapsed < Rows.nanoseconds(Self.deadline + Rows.ceiling), "\(elapsed) ns")
        #expect(gated.world.nextPrompt(endingIn: "suppressed.notArmed") != nil)
        #expect(gated.database.saves.isEmpty)
    }

    enum MainWait: String, CaseIterable, Sendable {
        case waitingPrompts, shutdown
    }

    /// While the check waits on the item: the waiting prompts' read and, in
    /// a second run, the quit each return within the deadline; the menu's
    /// read of the slot then shows it unreadable, at once.
    @Test(arguments: MainWait.allCases)
    func theMainThreadsWaitsReturnWithinTheDeadline(_ wait: MainWait) throws {
        let gated = try GatedApprovals(deadline: Self.deadline)
        let held: HeldItemStore = try #require(gated.held)
        defer { held.release() }
        try gated.pair()
        let pairing: PairingController = Self.pairing(over: gated.keys)
        held.hold()
        gated.promptListed()
        #expect(held.waitForStarted(gated.pairingReads + 1, within: Rows.ceiling), "the check waits on the item")
        let start: UInt64 = Rows.now()
        switch wait {
        case .waitingPrompts: _ = gated.world.controller.waitingPrompts()
        case .shutdown: gated.world.controller.shutdown()
        }
        let elapsed: UInt64 = Rows.since(start)
        #expect(elapsed < Rows.nanoseconds(Self.deadline + Rows.ceiling), "\(elapsed) ns")
        let refreshed: UInt64 = Rows.now()
        pairing.refreshPaired()
        #expect(Rows.since(refreshed) < Rows.nanoseconds(Rows.ceiling))
        #expect(pairing.paneState == .unreadable)
        if wait == .waitingPrompts { gated.world.controller.setEnabled(false) }
    }

    /// Twenty listed prompts while the item read stays unanswered: each is
    /// kept, one read is started, and the twenty and the off after them
    /// take one deadline, not twenty.
    @Test func twentyPromptsWhileTheItemReadIsUnansweredCostOneDeadline() throws {
        let gated = try GatedApprovals(deadline: Self.deadline)
        let held: HeldItemStore = try #require(gated.held)
        defer { held.release() }
        try gated.pair()
        held.hold()
        let requests: [String] = ApprovalChannel.requestIDAlphabet.prefix(20).map { "aaaa" + String($0) }
        #expect(Set(requests).count == 20 && requests.allSatisfy { ChannelRequestID($0) != nil }, "vacuity: twenty request IDs")
        let start: UInt64 = Rows.now()
        for request in requests { gated.promptListed(request) }
        var kept: Int = 0
        for _ in requests where gated.world.nextPrompt(endingIn: "suppressed.notArmed") != nil { kept += 1 }
        gated.world.controller.setEnabled(false)
        let elapsed: UInt64 = Rows.since(start)
        #expect(kept == 20, "every one kept")
        #expect(elapsed < Rows.nanoseconds(Self.deadline + Rows.ceiling), "\(elapsed) ns for twenty prompts and the off")
        #expect(held.started == gated.pairingReads + 1, "one read started")
        #expect(gated.nothingSent)
    }

    /// A signed Allow from the paired iPhone while the item read is
    /// unanswered (the prompt forwarded while it answered): the verifier
    /// reads the item once more and the decision counts for nothing — no
    /// decided line, no verdict frame, the prompt still forwarded — and the
    /// off returns within the deadline.
    @Test func aDecisionWhileTheItemReadIsUnansweredCountsForNothing() throws {
        let gated = try GatedApprovals(deadline: Self.deadline)
        let held: HeldItemStore = try #require(gated.held)
        defer { held.release() }
        try gated.pair()
        let (id, prompt) = try gated.forward()
        let fetch: CKFetchRecordsOperation = try #require(gated.database.fetchesHanded.next(), "the poll asks for its decision")
        held.hold()
        let before: Int = held.started
        ArmedApprovals.answer(fetch, [try ApprovalRecordRoutingTests.phoneDecision(for: prompt, .allow)])
        #expect(held.waitForStarted(before + 1, within: Rows.ceiling), "the verifier reads the item")
        gated.settled()
        #expect(!gated.world.audits.all.contains { $0.hasPrefix("prompt=\(id.hex) decided.remote") }, "no decision")
        #expect(gated.world.notes.next(within: 0.3, where: { GatedApprovals.verdictNotes.contains($0) }) == nil, "no verdict frame")
        #expect(gated.world.lifecycle(id)?.phase == .forwarded)
        #expect(held.started == before + 1)
        let start: UInt64 = Rows.now()
        gated.world.controller.setEnabled(false)
        #expect(Rows.since(start) < Rows.nanoseconds(Self.deadline + Rows.ceiling))
    }

    /// Once the read returns, its late answer is dropped and the next read
    /// asks again: the slot reads paired, and the next listed prompt is
    /// saved.
    @Test func afterTheReadReturnsTheNextPromptIsSent() throws {
        let gated = try GatedApprovals(deadline: Self.deadline)
        let held: HeldItemStore = try #require(gated.held)
        defer { held.release() }
        try gated.pair()
        held.hold()
        gated.promptListed("abcde")
        #expect(gated.world.nextPrompt(endingIn: "suppressed.notArmed") != nil)
        held.release()
        #expect(Self.readsPairedAgain(gated.keys), "a fresh read")
        let (id, _) = try gated.forward("bcdef")
        gated.settled()
        let saved: [String] = gated.database.saves.flatMap { ($0.recordsToSave ?? []).map(\.recordID.recordName) }
        #expect(saved == [id.hex], "the next listed prompt, saved once")
        gated.world.controller.setEnabled(false)
    }

    /// Unpair while the item read is unanswered, its kill switch the
    /// toggle's off: it returns within the ceiling, and the seam is stopped
    /// before the keychain is asked to delete the item.
    @Test func unpairWhileTheItemReadIsUnansweredStopsTheSeamFirst() throws {
        let gated = try GatedApprovals(deadline: Self.deadline)
        let held: HeldItemStore = try #require(gated.held)
        defer { held.release() }
        try gated.pair()
        let audits: ApprovalsInbox<String> = gated.world.audits
        held.setObserver { @Sendable call in
            if call == "delete" { audits.put("keychain.delete") }
        }
        let controller: RemoteApprovalsController = gated.world.controller
        let pairing: PairingController = Self.pairing(over: gated.keys, killSwitch: { [weak controller] in controller?.setEnabled(false) })
        held.hold()
        gated.promptListed()
        #expect(held.waitForStarted(gated.pairingReads + 1, within: Rows.ceiling), "the check waits on the item")
        let start: UInt64 = Rows.now()
        pairing.unpair()
        #expect(Rows.since(start) < Rows.nanoseconds(Rows.ceiling))
        let lines: [String] = audits.all
        let stopped: Int = try #require(lines.firstIndex(of: "seam.stopped"), "\(lines)")
        let deleted: Int = try #require(lines.firstIndex(of: "keychain.delete"), "\(lines)")
        #expect(stopped < deleted, "the seam stopped before the deletion: \(lines)")
    }
}
