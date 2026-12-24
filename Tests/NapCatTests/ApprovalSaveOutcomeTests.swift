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

/// The record path's database seam, played by a test one operation at a
/// time: it keeps every operation it is handed (each also put in `handed`,
/// so a test can wait for it), and plays CloudKit's part on a save only when
/// the test answers it — or inside `submit`, before it returns, when given
/// `inline`. A deletion is answered at once, deleted. With `checked` it
/// checks first, as the live database does (`ApprovalRecordGuard`), and
/// keeps nothing it refuses; `reshape` changes an operation before that.
/// #308: a decision fetch is held the same way (`reshapeFetch` changes it
/// before the check), each also put in `fetchesHanded`, until the test
/// answers it (`reshapeFetch` changes a decision fetch only). Nothing reaches
/// iCloud. #312: a deletion is answered as
/// `answerDeletions` last said (deleted, by default; a script; or held until
/// the test answers it), and every operation kept is noted in `journal`,
/// the one ordered log a test's remembered list may write to as well. A
/// stop-only read is kept apart (`stopReads`) and answered at once, absent,
/// unless the test says otherwise (`answerStopReads`).
final class HeldApprovalDatabase: ApprovalRecordDatabase, @unchecked Sendable {
    /// How a deletion is answered as it is submitted.
    enum DeletionAnswer: Sendable {
        case deleted
        case script([ModifyOperationScript.Step])
        case held
    }

    private let lock = NSLock()
    private var operations: [CKModifyRecordsOperation] = []
    private var fetchOperations: [CKFetchRecordsOperation] = []
    private var stopOperations: [CKFetchRecordsOperation] = []
    private var stopAnswer = StopReadAnswer.absent
    private var deletionAnswer = DeletionAnswer.deleted
    let journal = ApprovalsInbox<String>()
    private let inline: ModifyOperationScript?
    private let checked: Bool
    private let reshape: (@Sendable (CKModifyRecordsOperation) -> Void)?
    private let reshapeFetch: (@Sendable (CKFetchRecordsOperation) -> Void)?
    let handed = ApprovalsInbox<CKModifyRecordsOperation>()
    let fetchesHanded = ApprovalsInbox<CKFetchRecordsOperation>()
    /// Each stop-only read, as it is handed in (answered as `answerStopReads`
    /// last said: at once, absent, by default).
    let stopReadsHanded = ApprovalsInbox<CKFetchRecordsOperation>()

    init(inline: ModifyOperationScript? = nil, checked: Bool = false,
         reshape: (@Sendable (CKModifyRecordsOperation) -> Void)? = nil,
         reshapeFetch: (@Sendable (CKFetchRecordsOperation) -> Void)? = nil) {
        self.inline = inline
        self.checked = checked
        self.reshape = reshape
        self.reshapeFetch = reshapeFetch
    }

    func submit(_ operation: CKFetchRecordsOperation) {
        if !StopReadAnswer.isStopRead(operation) { reshapeFetch?(operation) }
        if checked {
            guard ApprovalRecordGuard.admits(operation) else { return ApprovalRecordGuard.refuse(operation) }
        }
        guard !StopReadAnswer.isStopRead(operation) else {
            lock.lock()
            stopOperations.append(operation)
            let answer = stopAnswer
            lock.unlock()
            stopReadsHanded.put(operation)
            if case .atOnce(let stop) = answer { DecisionFetchScript([.batchSucceeded], stop: stop).run(on: operation) }
            return
        }
        lock.lock()
        fetchOperations.append(operation)
        lock.unlock()
        fetchesHanded.put(operation)
    }

    /// How the stop-only reads submitted from now on are answered.
    func answerStopReads(_ answer: StopReadAnswer) {
        lock.lock()
        stopAnswer = answer
        lock.unlock()
    }

    /// Every stop-only read kept, in order.
    var stopReads: [CKFetchRecordsOperation] {
        lock.lock()
        defer { lock.unlock() }
        return stopOperations
    }

    /// Every fetch kept, in order.
    var fetches: [CKFetchRecordsOperation] {
        lock.lock()
        defer { lock.unlock() }
        return fetchOperations
    }

    /// What each kept fetch asked for, by decision record name, in order
    /// (the stop's, which each names once, is checked on its own).
    var fetchedNames: [[String]] { fetches.map(DecisionFetchScript.decisionNames) }

    /// CloudKit answers the `index`th fetch.
    func answer(fetch index: Int, _ steps: [DecisionFetchScript.Step]) {
        DecisionFetchScript(steps).run(on: fetches[index])
    }

    func submit(_ operation: CKModifyRecordsOperation) {
        reshape?(operation)
        if checked {
            guard ApprovalRecordGuard.admits(operation) else { return ApprovalRecordGuard.refuse(operation) }
        }
        lock.lock()
        operations.append(operation)
        let answer = deletionAnswer
        lock.unlock()
        journal.put(Self.note(operation))
        handed.put(operation)
        if Self.saves(operation) {
            inline?.run(on: operation)
            return
        }
        switch answer {
        case .deleted:
            let deleted: [ModifyOperationScript.Step] = (operation.recordIDsToDelete ?? []).indices.map { .deleted($0) }
            ModifyOperationScript(deleted + [.batchSucceeded]).run(on: operation)
        case .script(let steps):
            ModifyOperationScript(steps).run(on: operation)
        case .held:
            break
        }
    }

    /// #312: how the deletions submitted from now on are answered.
    func answerDeletions(_ answer: DeletionAnswer) {
        lock.lock()
        deletionAnswer = answer
        lock.unlock()
    }

    /// #312: an operation as the journal notes it.
    static func note(_ operation: CKModifyRecordsOperation) -> String {
        saves(operation) ? "save " + (operation.recordsToSave ?? []).map(\.recordID.recordName).joined(separator: " ")
            : "delete " + (operation.recordIDsToDelete ?? []).map(\.recordName).joined(separator: " ")
    }

    /// #312: every deletion kept, in order.
    var deletionOperations: [CKModifyRecordsOperation] { all.filter { !Self.saves($0) } }

    /// #312: CloudKit answers the `index`th deletion.
    func answer(deletion index: Int, _ steps: [ModifyOperationScript.Step]) {
        ModifyOperationScript(steps).run(on: deletionOperations[index])
    }

    static func saves(_ operation: CKModifyRecordsOperation) -> Bool { !(operation.recordsToSave ?? []).isEmpty }

    var all: [CKModifyRecordsOperation] {
        lock.lock()
        defer { lock.unlock() }
        return operations
    }

    var saves: [CKModifyRecordsOperation] { all.filter(Self.saves) }

    /// What each deletion deleted, by record name, in order.
    var deletions: [[String]] { all.filter { !Self.saves($0) }.map { ($0.recordIDsToDelete ?? []).map(\.recordName) } }

    /// CloudKit answers the `index`th save.
    func answer(save index: Int, _ steps: [ModifyOperationScript.Step]) {
        ModifyOperationScript(steps).run(on: saves[index])
    }

    /// The prompt a save writes.
    static func prompt(of operation: CKModifyRecordsOperation) -> PromptID? {
        (operation.recordsToSave?.first?.recordID.recordName).flatMap { PromptID(hex: $0) }
    }
}

/// Marks a queue, so code running elsewhere can tell whether it runs there
/// (#308: where the slot is read).
final class QueueMark: @unchecked Sendable {
    private let key = DispatchSpecificKey<Bool>()

    func mark(_ queue: DispatchQueue) { queue.setSpecific(key: key, value: true) }

    var isCurrent: Bool { DispatchQueue.getSpecific(key: key) == true }
}

/// The app's wiring (`RemoteApprovalsController.approvalsHost`, the very
/// function its one host is built by), ARMED by the test — the app's host
/// never is — behind the toggle, over a real socket and a real relay, the
/// test's clock and a database the test holds and counts. Claude Code's
/// stdio, CloudKit and the phone are the only things played. #308: the
/// wiring's gate is the world's own latch, its slot is in memory (never the
/// keychain), and every read of the slot's item is recorded.
@MainActor
final class ArmedApprovals {
    let clock = WaitingPromptContextTests.SeamClock()
    let database: HeldApprovalDatabase
    /// Each time the record path asked for its database.
    let asks = ApprovalsInbox<Void>()
    let world: ApprovalsWorld
    /// #308: the paired-key slot handed to the wiring: an in-memory item and
    /// an in-memory outstanding-Unpair record.
    let items: FakeTopicStore
    let keys: PairedKeyStore
    /// #308: each read of the slot's item, as it was made.
    struct SlotRead: Equatable, Sendable {
        /// On the seam's queue (`seamQueue` marks it).
        let onSeamQueue: Bool
        /// On the main thread.
        let onMain: Bool
        /// What the toggle's latch read then.
        let latched: Bool
    }
    let slotReads = ApprovalsInbox<SlotRead>()
    /// #339: what notes each read of the slot's item in `slotReads`.
    private let observeItem: @Sendable (String) -> Void
    let seamQueue = QueueMark()
    /// #312: the wiring's remembered list, in memory: each value it wrote,
    /// in order, also noted in the database's journal.
    let remembered: RememberedPromptList
    let listWrites = ApprovalsInbox<[String: Int]>()
    /// Stop remote control: the stopped fact the world's toggle and the
    /// wiring's record store share.
    let stop: RemoteStopGate

    /// `live` false: the database closure answers nil, as in a build with no
    /// iCloud entitlement. `lifetime` (#303): what the wiring's host reads
    /// as each prompt opens — the world's cell, which its toggle applies,
    /// and what the world's store holds; the wire's default unless given.
    /// `pollSeconds` (#308): the decision poll's period; by default longer
    /// than any test runs. `withdrawalSeconds` (#312): the deletion timer's
    /// period, the same; `stored`: what the remembered list is read from.
    init(database: HeldApprovalDatabase = HeldApprovalDatabase(), secrets: [String]? = [], live: Bool = true,
         lifetime: Int = ApprovalWire.promptTimeToLiveSeconds, pollSeconds: Double = 3_600,
         withdrawalSeconds: Double = 3_600, stored: Any? = nil, stop: RemoteStopGate = StopGates.inMemory()) throws {
        self.stop = stop
        let clock = self.clock
        let asks = self.asks
        let writes = listWrites
        let journal = database.journal
        let list = RememberedPromptList(stored, write: { @Sendable value in
            writes.put(value)
            journal.put("write " + value.keys.sorted().map { "\($0)=\(value[$0] ?? 0)" }.joined(separator: " "))
        })
        remembered = list
        let cell = PromptLifetimeInForce(lifetime)
        let latch = RemoteApprovalsLatch()
        let items = FakeTopicStore()
        let keys = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: FakeTopicStore()), liveMarker: PairingLiveMarker(medium: FakeTopicStore()))
        let reads = slotReads
        let mark = seamQueue
        let observe: @Sendable (String) -> Void = { call in
            guard call == "read" else { return }
            reads.put(SlotRead(onSeamQueue: mark.isCurrent, onMain: Thread.isMainThread, latched: latch.isLatchedOn))
        }
        items.setObserver(observe)
        observeItem = observe
        self.items = items
        self.keys = keys
        self.database = database
        world = try ApprovalsWorld(latch: latch, lifetime: cell, stop: stop, makeHost: { path, audit in
            RemoteApprovalsController.approvalsHost(socketPath: path, armed: { true }, secrets: { @Sendable in secrets },
                                                    database: { @Sendable in
                                                        asks.put(())
                                                        return live ? database : nil
                                                    }, audit: audit, keys: keys, toggleOn: { @Sendable in latch.isLatchedOn },
                                                    remembered: list, stop: stop,
                                                    promptLifetime: { @Sendable in cell.currentSeconds },
                                                    now: { @Sendable in clock.now }, decisionPollSeconds: pollSeconds,
                                                    withdrawalSeconds: withdrawalSeconds,
                                                    peerReader: SeamSocket.peer(of:))
        })
        world.lifetimeStored = lifetime
        world.controller.setEnabled(true)
        if let host = world.host { mark.mark(host.queue) }
    }

    /// #303: the prompt record a save wrote, and the span it states
    /// (`expiresAt` less `createdAt`, in whole seconds).
    static func statedSpan(of operation: CKModifyRecordsOperation) -> Int? {
        guard let record = operation.recordsToSave?.first,
              let created = record[ApprovalWire.PromptField.createdAt.rawValue] as? Date,
              let expires = record[ApprovalWire.PromptField.expiresAt.rawValue] as? Date else { return nil }
        return Int(expires.timeIntervalSince(created).rounded())
    }

    /// The window `id`'s lifecycle opened with.
    func window(_ id: PromptID) -> Int? { world.window(id) }

    /// The next save the record path submits, and its prompt.
    func nextSave() throws -> PromptID {
        let operation = try #require(database.handed.next(where: HeldApprovalDatabase.saves), "a save is submitted")
        return try #require(HeldApprovalDatabase.prompt(of: operation))
    }

    /// Waits for the next lifecycle line of `id` ending in `code`.
    func heard(_ id: PromptID, _ code: String) -> Bool {
        world.audits.next(where: { $0 == "prompt=\(id.hex) \(code)" }) != nil
    }

    /// Everything queued on the seam's queue so far has run.
    func settled() { _ = world.host?.withIntake { _ in } }

    func phase(_ id: PromptID) -> ApprovalPhase? { world.host?.withIntake { $0.prompts[id]?.lifecycle.phase } ?? nil }

    func lines(endingIn code: String) -> [String] { world.audits.all.filter { $0.hasSuffix(" " + code) } }

    /// #308: what every retraction of `id` deletes, by record name: the
    /// prompt's record and its decision record.
    nonisolated static func retraction(_ id: PromptID) -> [String] { [id.hex, id.hex + "-decision"] }

    /// #308: the phone becomes the paired one, as Codes Match commits it.
    /// #339: the commit's own read-back of the key is the pairing's, not a
    /// read of the decision path's, so it is not noted in `slotReads`.
    func pair(_ key: P256.Signing.PrivateKey = ApprovalRecordRoutingTests.phone) throws {
        let phone: PairedPhone = try #require(PairedPhone(publicKey: Array(key.publicKey.x963Representation),
                                                          pairedAt: RoutedIntake.wallClock))
        items.setObserver(nil)
        #expect(keys.commit(phone))
        items.setObserver(observeItem)
    }

    /// #308: a prompt the wiring forwarded: relayed, saved, confirmed. Its
    /// ID and its record as written.
    func forward(_ request: String = "abcde") throws -> (PromptID, CKRecord) {
        world.prompt(request)
        let operation = try #require(database.handed.next(where: HeldApprovalDatabase.saves), "a save is submitted")
        let id = try #require(HeldApprovalDatabase.prompt(of: operation))
        let record = try #require(operation.recordsToSave?.first)
        let index = try #require(database.saves.firstIndex { $0 === operation })
        database.answer(save: index, Self.saved)
        #expect(heard(id, "forwarded"))
        return (id, record)
    }

    /// #308: the next decision fetch the poll submits, or nil after `seconds`.
    func nextFetch(within seconds: Double = ApprovalsInbox<Void>.arrivalSeconds) -> CKFetchRecordsOperation? {
        database.fetchesHanded.next(within: seconds)
    }

    /// #308: CloudKit answers `fetch` with the record (or nothing) for each
    /// ID, in order, then the batch's success.
    nonisolated static func answer(_ fetch: CKFetchRecordsOperation, _ records: [CKRecord?]) {
        var steps: [DecisionFetchScript.Step] = []
        for (index, record) in records.enumerated() {
            steps.append(record.map { .record(index, $0) } ?? .failed(index, DecisionFetchScript.ck(.unknownItem)))
        }
        DecisionFetchScript(steps + [.batchSucceeded]).run(on: fetch)
    }

    /// #308: waits `periods` poll periods of `seconds` (a bounded wait for
    /// something that must NOT happen).
    nonisolated static func wait(periods: Int, of seconds: Double) {
        usleep(useconds_t(Double(periods) * seconds * 1_000_000))
    }

    nonisolated static let saved: [ModifyOperationScript.Step] = [.saved(0), .batchSucceeded]
    nonisolated static let quotaRefused: [ModifyOperationScript.Step] = [
        .saveFailed(0, ModifyOperationScript.ck(.quotaExceeded)), .batchSucceeded,
    ]
    nonisolated static let timedOut: [ModifyOperationScript.Step] = [
        .batchFailed(ModifyOperationScript.ck(.networkFailure, underlying: CloudKitMessageSenderTests.url(.timedOut))),
    ]
}

/// #299: a save's outcome reaches the prompt's lifecycle — on the seam's
/// queue, after the save call has returned, through the host's door — over
/// the app's own wiring. Confirmed: forwarded. Refused: kept on the Mac,
/// nothing deleted. Not confirmed either way: kept on the Mac, its record
/// deleted once. A decision counts only for a prompt whose save was
/// confirmed.
@MainActor
struct ApprovalSaveOutcomeTests {
    @Test func aConfirmedSaveForwardsThePrompt() throws {
        let armed = try ArmedApprovals()
        armed.world.prompt("abcde")
        let id = try armed.nextSave()
        #expect(armed.database.saves.count == 1, "one save")
        armed.database.answer(save: 0, ArmedApprovals.saved)
        #expect(armed.heard(id, "forwarded"))
        armed.settled()
        #expect(armed.lines(endingIn: "forwarded") == ["prompt=\(id.hex) forwarded"], "exactly one forwarded line")
        #expect(armed.phase(id) == .forwarded)
        #expect(armed.database.deletions.isEmpty)
        #expect(armed.asks.all.count == 1, "the database was asked for once, by the first save")
        armed.world.controller.setEnabled(false)
    }

    @Test func aRefusedSaveStaysOnTheMacAndDeletesNothing() throws {
        let armed = try ArmedApprovals()
        armed.world.prompt("abcde")
        let id = try armed.nextSave()
        armed.database.answer(save: 0, ArmedApprovals.quotaRefused)
        #expect(armed.heard(id, "forwardFailed"))
        armed.settled()
        #expect(armed.phase(id) == .forwardFailed)
        #expect(armed.database.deletions.isEmpty, "nothing was committed, so nothing is deleted")
        armed.world.decide(id)
        #expect(armed.heard(id, "ignored.notForwarded"), "a decision for it counts for nothing")
        #expect(armed.world.emitted.next(within: 0.3) == nil, "no verdict reaches Claude Code")
        #expect(armed.lines(endingIn: "forwarded").isEmpty)
        armed.world.controller.setEnabled(false)
    }

    @Test func anUnconfirmedSaveStaysOnTheMacAndIsDeletedOnce() throws {
        let armed = try ArmedApprovals()
        armed.world.prompt("abcde")
        let id = try armed.nextSave()
        armed.database.answer(save: 0, ArmedApprovals.timedOut)
        #expect(armed.heard(id, "forwardFailed"))
        armed.settled()
        #expect(armed.phase(id) == .forwardFailed)
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)],
                "exactly one deletion, of that prompt's record and its decision record")
        armed.world.decide(id)
        #expect(armed.heard(id, "ignored.notForwarded"))
        #expect(armed.world.emitted.next(within: 0.3) == nil)
        armed.settled()
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)], "and no other")
        armed.world.controller.setEnabled(false)
    }

    /// A database that answers INSIDE `submit`: the event still reaches the
    /// lifecycle only after the save call returned — it reads `saving`
    /// right after the intake hands the prompt on — and nothing traps.
    @Test func anAnswerInsideTheSaveCallArrivesAfterIt() throws {
        let armed = try ArmedApprovals(database: HeldApprovalDatabase(inline: ModifyOperationScript(ArmedApprovals.saved)))
        let audits = armed.world.audits
        let read = armed.world.host?.withIntake { intake -> (PromptID?, ApprovalPhase?) in
            intake.receive(IntakeHarness.prompt("abcde"), from: 99)
            audits.put("save returned")
            let id = intake.prompts.keys.first
            return (id, id.flatMap { intake.prompts[$0]?.lifecycle.phase })
        }
        let id = try #require(read?.0)
        #expect(read?.1 == .saving, "the save returned before its answer was applied")
        armed.settled()
        #expect(armed.database.saves.count == 1, "the save was answered inside submit")
        #expect(armed.heard(id, "forwarded"))
        let lines = audits.all
        let returned = try #require(lines.firstIndex(of: "save returned"))
        let forwarded = try #require(lines.firstIndex(of: "prompt=\(id.hex) forwarded"))
        #expect(returned < forwarded, "the audit order shows it: \(lines)")
        #expect(armed.phase(id) == .forwarded)
        armed.world.controller.setEnabled(false)
    }

    /// The live database's check refuses an operation off its list: the
    /// writer reads it as refused (`invalidArguments`), the prompt stays on
    /// the Mac, and nothing is deleted.
    @Test func anOperationTheLiveCheckRefusesStaysOnTheMac() throws {
        let armed = try ArmedApprovals(database: HeldApprovalDatabase(checked: true, reshape: { $0.savePolicy = .allKeys }))
        armed.world.prompt("abcde")
        let id = try #require(armed.world.nextPrompt(endingIn: "forwardFailed"))
        armed.settled()
        #expect(armed.phase(id) == .forwardFailed)
        #expect(armed.database.all.isEmpty, "refused, never kept; and nothing deleted")
        #expect(armed.asks.all.count == 1)
        armed.world.controller.setEnabled(false)
    }

    /// Late outcomes: CloudKit confirms a save after the prompt was
    /// withdrawn by the kill switch — the stopped host the toggle keeps
    /// still takes it, and the late record is deleted once more.
    @Test func aConfirmationAfterTheKillSwitchDeletesTheLateRecord() throws {
        let armed = try ArmedApprovals()
        armed.world.prompt("abcde")
        let id = try armed.nextSave()
        armed.world.controller.setEnabled(false)
        #expect(armed.heard(id, "retracted.killSwitch"))
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)], "the kill switch withdraws the record")
        armed.database.answer(save: 0, ArmedApprovals.saved)
        #expect(armed.database.handed.next(where: { !HeldApprovalDatabase.saves($0) }) != nil)
        #expect(armed.database.handed.next(where: { !HeldApprovalDatabase.saves($0) }) != nil, "a second deletion")
        armed.settled()
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id), ArmedApprovals.retraction(id)],
                "the late record is deleted once more")
        #expect(armed.phase(id) == .retracted(.killSwitch))
        #expect(armed.lines(endingIn: "forwarded").isEmpty)
    }

    /// The window ended while the save was in flight: a late confirmation
    /// expires the prompt and deletes its record.
    @Test func aConfirmationAfterTheWindowDeletesTheLateRecord() throws {
        let armed = try ArmedApprovals()
        armed.world.prompt("abcde")
        let id = try armed.nextSave()
        armed.clock.advance(ApprovalWire.promptTimeToLiveSeconds)
        armed.database.answer(save: 0, ArmedApprovals.saved)
        #expect(armed.heard(id, "expired"))
        armed.settled()
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)])
        #expect(armed.phase(id) == .expired)
        #expect(armed.lines(endingIn: "forwarded").isEmpty)
        armed.world.controller.setEnabled(false)
    }

    @Test func aConfirmationTwiceForwardsOnce() throws {
        let armed = try ArmedApprovals()
        armed.world.prompt("abcde")
        let id = try armed.nextSave()
        armed.database.answer(save: 0, ArmedApprovals.saved)
        armed.database.answer(save: 0, ArmedApprovals.saved)
        #expect(armed.heard(id, "forwarded"))
        armed.settled()
        #expect(armed.lines(endingIn: "forwarded") == ["prompt=\(id.hex) forwarded"])
        #expect(armed.database.deletions.isEmpty)
        armed.world.controller.setEnabled(false)
    }

    /// No iCloud entitlement: no database, so each save is refused before
    /// anything is submitted, and the prompt stays on the Mac. The database
    /// is asked for once.
    @Test func noDatabaseKeepsEveryPromptOnTheMac() throws {
        let armed = try ArmedApprovals(live: false)
        armed.world.prompt("abcde")
        let first = try #require(armed.world.nextPrompt(endingIn: "forwardFailed"))
        armed.world.prompt("bcdef")
        let second = try #require(armed.world.nextPrompt(endingIn: "forwardFailed"))
        armed.settled()
        #expect(first != second && armed.phase(first) == .forwardFailed && armed.phase(second) == .forwardFailed)
        #expect(armed.asks.all.count == 1, "asked once")
        #expect(armed.database.all.isEmpty, "nothing submitted")
        armed.world.controller.setEnabled(false)
    }

    /// Armed, with the secrets unreadable: the gate keeps the prompt, so
    /// nothing is saved and the database is never asked for.
    @Test func unreadableSecretsKeepThePromptAndAskForNoDatabase() throws {
        let armed = try ArmedApprovals(secrets: nil)
        armed.world.prompt("abcde")
        let id = try #require(armed.world.nextPrompt(endingIn: "suppressed.gate.floorUnreadable.topic"))
        armed.settled()
        #expect(armed.phase(id) == .suppressed(.gate(.floorUnreadable(.topic))))
        #expect(armed.asks.all.isEmpty, "the database is never asked for")
        #expect(armed.database.all.isEmpty)
        armed.world.controller.setEnabled(false)
    }

    /// Two saves answered in the other order: each lifecycle hears its own.
    @Test func twoPromptsEachTakeTheirOwnOutcome() throws {
        let armed = try ArmedApprovals()
        armed.world.prompt("abcde")
        let first = try armed.nextSave()
        armed.world.prompt("bcdef")
        let second = try armed.nextSave()
        armed.database.answer(save: 1, ArmedApprovals.saved)
        #expect(armed.heard(second, "forwarded"))
        armed.database.answer(save: 0, ArmedApprovals.quotaRefused)
        #expect(armed.heard(first, "forwardFailed"))
        armed.settled()
        #expect(armed.phase(first) == .forwardFailed && armed.phase(second) == .forwarded)
        #expect(armed.lines(endingIn: "forwarded") == ["prompt=\(second.hex) forwarded"])
        armed.world.controller.setEnabled(false)
    }

    // MARK: - The prompt lifetime, through the wiring (#303)

    /// 30 minutes in force: one save, whose record states exactly the
    /// window the lifecycle opened with; confirmed, the prompt is
    /// forwarded.
    @Test func theRecordStatesTheLifecyclesWindow() throws {
        let armed = try ArmedApprovals(lifetime: 1_800)
        armed.world.prompt("abcde")
        let id: PromptID = try armed.nextSave()
        #expect(armed.database.saves.count == 1, "one save")
        let save: CKModifyRecordsOperation = try #require(armed.database.saves.first)
        #expect(ArmedApprovals.statedSpan(of: save) == 1_800)
        #expect(armed.window(id) == 1_800)
        armed.database.answer(save: 0, ArmedApprovals.saved)
        #expect(armed.heard(id, "forwarded"))
        armed.settled()
        #expect(armed.phase(id) == .forwarded)
        armed.world.controller.setEnabled(false)
    }

    /// Each choice: the record states exactly that many seconds.
    @Test(arguments: RemoteApprovalsPolicy.promptLifetimeChoices)
    func eachChoiceIsTheSpanTheRecordStates(_ seconds: Int) throws {
        let armed = try ArmedApprovals(lifetime: seconds)
        armed.world.prompt("abcde")
        let id: PromptID = try armed.nextSave()
        let save: CKModifyRecordsOperation = try #require(armed.database.saves.first)
        #expect(ArmedApprovals.statedSpan(of: save) == seconds)
        #expect(armed.window(id) == seconds)
        armed.world.controller.setEnabled(false)
    }

    /// A lifetime outside the wire's bounds, handed in: the lifecycle keeps
    /// the nearer bound, and the record follows the lifecycle.
    @Test(arguments: [(60, 300), (7_200, 3_600)])
    func theRecordFollowsTheLifecyclesBounds(_ handed: Int, _ window: Int) throws {
        let armed = try ArmedApprovals(lifetime: handed)
        armed.world.prompt("abcde")
        let id: PromptID = try armed.nextSave()
        let save: CKModifyRecordsOperation = try #require(armed.database.saves.first)
        #expect(armed.window(id) == window)
        #expect(ArmedApprovals.statedSpan(of: save) == window)
        armed.world.controller.setEnabled(false)
    }

    /// Forwarded with 30 minutes: one second short of its end nothing
    /// happens; at its end it expires and its record is deleted once.
    @Test func aForwardedPromptExpiresAtItsOwnEnd() throws {
        let armed = try ArmedApprovals(lifetime: 1_800)
        armed.world.prompt("abcde")
        let id: PromptID = try armed.nextSave()
        armed.database.answer(save: 0, ArmedApprovals.saved)
        #expect(armed.heard(id, "forwarded"))
        armed.clock.advance(1_799)
        _ = armed.world.host?.withIntake { $0.tick() }
        armed.settled()
        #expect(armed.phase(id) == .forwarded, "one second short: still open")
        #expect(armed.database.deletions.isEmpty)
        armed.clock.advance(1)
        _ = armed.world.host?.withIntake { $0.tick() }
        #expect(armed.heard(id, "expired"))
        armed.settled()
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)], "one deletion, of that prompt's two records")
        armed.world.controller.setEnabled(false)
    }

    /// Lowered after a prompt opened: that prompt's record is neither
    /// written again nor deleted, and its lifecycle is unchanged; the next
    /// prompt's record states the new lifetime.
    @Test func aLoweredLifetimeLeavesTheOpenPromptsRecordAlone() throws {
        let armed = try ArmedApprovals(lifetime: 1_800)
        armed.world.prompt("abcde")
        let first: PromptID = try armed.nextSave()
        let before: ApprovalLifecycle = try #require(armed.world.lifecycle(first))
        armed.world.controller.setPromptLifetime(300)
        #expect(armed.world.lifetime.currentSeconds == 300, "the wiring's host reads the toggle's cell")
        armed.world.prompt("bcdef")
        let second: PromptID = try armed.nextSave()
        armed.settled()
        #expect(armed.database.saves.count == 2, "the first record is not written again")
        #expect(armed.database.deletions.isEmpty, "nor deleted")
        #expect(armed.world.lifecycle(first) == before)
        let saves: [CKModifyRecordsOperation] = armed.database.saves
        let spans: [Int?] = saves.map { ArmedApprovals.statedSpan(of: $0) }
        #expect(spans == [1_800, 300])
        #expect(armed.window(second) == 300)
        armed.world.controller.setEnabled(false)
    }
}

/// The wiring holds nothing it should not: a host released without
/// `stop()` is gone, and a late answer for one of its saves does nothing.
struct ApprovalSaveOutcomeLifetimeTests {
    /// Waits, a bounded time, until `gone` holds: a step already running on
    /// the host's queue keeps the host until that step has returned.
    static func released(_ gone: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(ApprovalsInbox<Void>.arrivalSeconds)
        while !gone() && Date() < deadline { usleep(5_000) }
        return gone()
    }

    @Test func aReleasedHostDropsALateOutcome() throws {
        let scratch = try ApprovalsScratch()
        let database = HeldApprovalDatabase()
        let audits = ApprovalsInbox<String>()
        var host: ApprovalSeamHost? = RemoteApprovalsController.approvalsHost(
            socketPath: scratch.socketPath, armed: { true }, secrets: { @Sendable in [] }, database: { @Sendable in database },
            audit: { @Sendable in audits.put($0.code) },
            keys: PairedKeyStore(items: FakeTopicStore(), unpairs: UnpairRecord(medium: FakeTopicStore()), liveMarker: PairingLiveMarker(medium: FakeTopicStore())), toggleOn: { @Sendable in true },
            remembered: RememberedPromptList(nil, write: { _ in }), stop: StopGates.inMemory(),
            promptLifetime: { @Sendable in ApprovalWire.promptTimeToLiveSeconds },
            peerReader: SeamSocket.peer(of:))
        weak var watched = host
        _ = host?.withIntake { $0.receive(IntakeHarness.prompt("abcde"), from: 1) }
        let save = try #require(database.handed.next())
        #expect(HeldApprovalDatabase.saves(save), "vacuity: armed, the prompt was saved")
        host = nil
        #expect(Self.released { watched == nil }, "nothing the wiring handed out keeps the host")
        ModifyOperationScript(ArmedApprovals.saved).run(on: save)
        ModifyOperationScript(ArmedApprovals.timedOut).run(on: save)
        #expect(audits.next(within: 0.5, where: { $0.hasPrefix("prompt=") }) == nil, "no lifecycle hears it")
        #expect(database.all.count == 1, "nothing deleted, nothing else submitted")
    }

    /// #308: a host released with its decision poll scheduled is gone, and
    /// nothing is asked for afterwards, even once its round's answer lands.
    @Test func aReleasedHostWithItsPollScheduledIsGone() throws {
        let scratch = try ApprovalsScratch()
        let database = HeldApprovalDatabase()
        let period = 0.02
        var host: ApprovalSeamHost? = RemoteApprovalsController.approvalsHost(
            socketPath: scratch.socketPath, armed: { true }, secrets: { @Sendable in [] }, database: { @Sendable in database },
            audit: { _ in }, keys: PairedKeyStore(items: FakeTopicStore(), unpairs: UnpairRecord(medium: FakeTopicStore()), liveMarker: PairingLiveMarker(medium: FakeTopicStore())),
            toggleOn: { @Sendable in true }, remembered: RememberedPromptList(nil, write: { _ in }), stop: StopGates.inMemory(),
            promptLifetime: { @Sendable in ApprovalWire.promptTimeToLiveSeconds },
            decisionPollSeconds: period, peerReader: SeamSocket.peer(of:))
        weak var watched = host
        _ = host?.withIntake { $0.receive(IntakeHarness.prompt("abcde"), from: 1) }
        let save: CKModifyRecordsOperation = try #require(database.handed.next())
        ModifyOperationScript(ArmedApprovals.saved).run(on: save)
        let fetch: CKFetchRecordsOperation = try #require(database.fetchesHanded.next(), "vacuity: the poll asks")
        #expect(host?.isPollingDecisions == true)
        host = nil
        #expect(Self.released { watched == nil }, "nothing the wiring or the poll holds keeps the host")
        ArmedApprovals.answer(fetch, [nil])
        ArmedApprovals.wait(periods: 20, of: period)
        #expect(database.fetches.count == 1, "nothing is asked for afterwards")
    }

    /// #312: a host released with its deletion timer scheduled is gone, and
    /// no deletion follows, even once one is due.
    @Test func aReleasedHostWithItsDeletionTimerScheduledIsGone() throws {
        let scratch = try ApprovalsScratch()
        let database = HeldApprovalDatabase()
        database.answerDeletions(.script(RoutedIntake.deletionRefused))
        let clock = WaitingPromptContextTests.SeamClock()
        let period = 0.02
        var host: ApprovalSeamHost? = RemoteApprovalsController.approvalsHost(
            socketPath: scratch.socketPath, armed: { true }, secrets: { @Sendable in [] }, database: { @Sendable in database },
            audit: { _ in }, keys: PairedKeyStore(items: FakeTopicStore(), unpairs: UnpairRecord(medium: FakeTopicStore()), liveMarker: PairingLiveMarker(medium: FakeTopicStore())),
            toggleOn: { @Sendable in true }, remembered: RememberedPromptList(nil, write: { _ in }), stop: StopGates.inMemory(),
            promptLifetime: { @Sendable in ApprovalWire.promptTimeToLiveSeconds }, now: { @Sendable in clock.now },
            withdrawalSeconds: period, peerReader: SeamSocket.peer(of:))
        weak var watched = host
        #expect(host?.start() == true, "listening, so the timer may be scheduled")
        _ = host?.withIntake { $0.receive(IntakeHarness.prompt("abcde"), from: 1) }
        let save: CKModifyRecordsOperation = try #require(database.handed.next())
        ModifyOperationScript(ArmedApprovals.saved).run(on: save)
        _ = host?.withIntake { $0.connectionClosed(1) }
        let deadline = Date().addingTimeInterval(ApprovalsInbox<Void>.arrivalSeconds)
        while host?.isWithdrawalTimerScheduled != true && Date() < deadline { usleep(5_000) }
        #expect(host?.isWithdrawalTimerScheduled == true, "vacuity: a refused deletion scheduled the timer")
        let sent: Int = database.deletions.count
        host = nil
        #expect(Self.released { watched == nil }, "nothing the wiring or the timer holds keeps the host")
        clock.advance(3_600)
        ArmedApprovals.wait(periods: 20, of: period)
        #expect(database.deletions.count == sent, "no deletion follows")
    }
}

/// #312: every withdrawal holds, over the app's own wiring, armed by the
/// test: the prompt is remembered before its save is submitted; a deletion
/// that is not confirmed is sent again while the host listens, by a timer
/// the door and a start that listens schedule, which the kill switch and
/// the host's release stop;
/// one deletion of a prompt is out at a time. CloudKit is played; the
/// remembered list is in memory.
@MainActor
struct ApprovalWithdrawalWiringTests {
    static let period = 0.02

    /// Waits, a bounded time, until the deletion timer reads `scheduled`.
    func timerReads(_ armed: ArmedApprovals, _ scheduled: Bool) -> Bool {
        let deadline = Date().addingTimeInterval(ApprovalsInbox<Void>.arrivalSeconds)
        while Date() < deadline {
            if armed.world.host?.isWithdrawalTimerScheduled == scheduled { return true }
            usleep(5_000)
        }
        return false
    }

    /// Waits, a bounded time, until `count` deletions were submitted.
    func deletions(_ armed: ArmedApprovals, reach count: Int) -> Bool {
        let deadline = Date().addingTimeInterval(ApprovalsInbox<Void>.arrivalSeconds)
        while Date() < deadline {
            armed.settled()
            if armed.database.deletions.count >= count { return true }
            usleep(5_000)
        }
        return false
    }

    /// The session of `id` ends.
    func endSession(_ armed: ArmedApprovals, _ id: PromptID) {
        _ = armed.world.host?.withIntake { intake in intake.prompts[id].map { intake.connectionClosed($0.connection) } }
    }

    /// One listed prompt: the remembered value is written once, holding
    /// that prompt and the end its record states, before the save is
    /// submitted.
    @Test func thePromptIsRememberedBeforeItsSaveIsSubmitted() throws {
        let armed = try ArmedApprovals()
        armed.world.prompt("abcde")
        let id: PromptID = try armed.nextSave()
        let save: CKModifyRecordsOperation = try #require(armed.database.saves.first)
        let expires: Date = try #require(save.recordsToSave?.first?[ApprovalWire.PromptField.expiresAt.rawValue] as? Date)
        let end = Int(expires.timeIntervalSince1970.rounded(.up))
        #expect(armed.database.journal.all == ["write \(id.hex)=\(end)", "save \(id.hex)"], "remembered, then submitted")
        #expect(armed.listWrites.all == [[id.hex: end]])
        armed.world.controller.setEnabled(false)
    }

    /// A save not confirmed either way: kept on the Mac, one deletion of
    /// its two records, each on its own result, and the prompt still
    /// remembered.
    @Test func anUnconfirmedSaveStaysRemembered() throws {
        let armed = try ArmedApprovals()
        armed.world.prompt("abcde")
        let id: PromptID = try armed.nextSave()
        armed.database.answer(save: 0, ArmedApprovals.timedOut)
        #expect(armed.heard(id, "forwardFailed"))
        armed.settled()
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)])
        #expect(armed.database.deletionOperations.allSatisfy { !$0.isAtomic })
        #expect(armed.remembered.ends[id] != nil, "still remembered")
        armed.world.controller.setEnabled(false)
    }

    /// A withdrawal while a deletion of the same prompt is out: no second
    /// deletion until the first's outcome; then exactly one more.
    @Test func oneDeletionOfAPromptIsOutAtATime() throws {
        let armed = try ArmedApprovals()
        armed.database.answerDeletions(.held)
        let (id, _) = try armed.forward()
        endSession(armed, id)
        #expect(armed.heard(id, "retracted.sessionEnded"))
        armed.database.answer(save: 0, ArmedApprovals.saved)
        armed.settled()
        armed.settled()
        #expect(armed.database.deletions.count == 1, "none while the first is out")
        armed.database.answer(deletion: 0, RoutedIntake.deleted)
        #expect(deletions(armed, reach: 2), "one more once it returned")
        armed.database.answer(deletion: 1, RoutedIntake.deleted)
        armed.settled()
        armed.settled()
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id), ArmedApprovals.retraction(id)], "exactly one more")
        armed.world.controller.setEnabled(false)
    }

    /// A deletion refused while listening schedules the timer; the owner's
    /// off stops it at once; the kill switch's own deletions, refused after
    /// the stop, schedule nothing and send nothing more, even once due; and
    /// the prompts stay remembered for the next launch.
    @Test func theOwnersOffStopsTheDeletionTimer() throws {
        let armed = try ArmedApprovals(lifetime: 300, withdrawalSeconds: Self.period)
        armed.database.answerDeletions(.script(RoutedIntake.deletionRefused))
        let (first, _) = try armed.forward("abcde")
        armed.clock.advance(300)
        let (second, _) = try armed.forward("bcdef")
        _ = armed.world.host?.withIntake { $0.tick() }
        #expect(armed.heard(first, "expired"))
        #expect(timerReads(armed, true), "a refused deletion, while listening, schedules the timer")
        armed.world.controller.setEnabled(false)
        #expect(armed.world.host?.isWithdrawalTimerScheduled == false, "stopped at once")
        #expect(armed.heard(second, "retracted.killSwitch"))
        armed.settled()
        let sent: Int = armed.database.deletions.count
        #expect(sent == 2, "vacuity: the kill switch's own deletion was sent")
        armed.clock.advance(3_600)
        for _ in 0..<20 {
            ArmedApprovals.wait(periods: 1, of: Self.period)
            #expect(armed.world.host?.isWithdrawalTimerScheduled == false)
        }
        #expect(armed.database.deletions.count == sent, "nothing more")
        #expect(Set(armed.remembered.ends.keys) == [first, second], "kept for the next launch")
    }

    /// Off with a deletion owed, then on again and a new prompt forwarded:
    /// the owed deletion is sent.
    @Test func onAgainTheOwedDeletionIsSent() throws {
        let armed = try ArmedApprovals(withdrawalSeconds: Self.period)
        armed.database.answerDeletions(.script(RoutedIntake.deletionRefused))
        let (id, _) = try armed.forward("abcde")
        armed.world.controller.setEnabled(false)
        #expect(armed.world.waitForNote(.seamClosed), "the off disconnects the server; the next prompt connects anew")
        #expect(armed.heard(id, "retracted.killSwitch"))
        armed.settled()
        #expect(armed.database.deletions.count == 1 && armed.world.host?.isWithdrawalTimerScheduled == false)
        armed.database.answerDeletions(.deleted)
        armed.clock.advance(CloudKitApprovalRecords.retryDelays[0])
        armed.world.controller.setEnabled(true)
        _ = try armed.forward("bcdef")
        #expect(deletions(armed, reach: 2), "the owed deletion is sent")
        #expect(armed.database.deletions.prefix(2) == [ArmedApprovals.retraction(id), ArmedApprovals.retraction(id)])
        armed.world.controller.setEnabled(false)
    }

    /// Off with a deletion owed, then on again with no new prompt: the
    /// timer is scheduled as the host starts listening, so the deletion
    /// whose time has come is sent with nothing passing the door, and
    /// nothing is saved again.
    @Test func aDueDeletionResumesAtSwitchOn() throws {
        let armed = try ArmedApprovals(withdrawalSeconds: Self.period)
        armed.database.answerDeletions(.script(RoutedIntake.deletionRefused))
        let (id, _) = try armed.forward("abcde")
        armed.world.controller.setEnabled(false)
        #expect(armed.heard(id, "retracted.killSwitch"))
        armed.settled()
        #expect(armed.database.deletions.count == 1 && armed.world.host?.isWithdrawalTimerScheduled == false)
        armed.database.answerDeletions(.deleted)
        armed.clock.advance(CloudKitApprovalRecords.retryDelays[0])
        armed.world.controller.setEnabled(true)
        #expect(deletions(armed, reach: 2), "the due deletion is sent at switch-on")
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id), ArmedApprovals.retraction(id)])
        #expect(armed.database.saves.count == 1, "nothing is saved again")
        armed.world.controller.setEnabled(false)
    }

    /// Off with a deletion owed, then on again where nothing can listen (a
    /// file at the socket path): the deletion timer is not scheduled and
    /// nothing more is sent.
    @Test func aStartThatDoesNotListenSchedulesNoDeletion() throws {
        let armed = try ArmedApprovals(withdrawalSeconds: Self.period)
        armed.database.answerDeletions(.script(RoutedIntake.deletionRefused))
        let (id, _) = try armed.forward("abcde")
        armed.world.controller.setEnabled(false)
        #expect(armed.heard(id, "retracted.killSwitch"))
        armed.settled()
        #expect(armed.database.deletions.count == 1)
        armed.database.answerDeletions(.deleted)
        armed.clock.advance(CloudKitApprovalRecords.retryDelays[0])
        let path: String = armed.world.scratch.socketPath
        #expect(FileManager.default.createFile(atPath: path, contents: Data("keep".utf8)))
        armed.world.controller.setEnabled(true)
        #expect(armed.world.audits.next(where: { $0 == "seam.listenFailed" }) != nil, "vacuity: nothing listens")
        #expect(armed.world.host?.isWithdrawalTimerScheduled == false, "nothing scheduled")
        ArmedApprovals.wait(periods: 20, of: Self.period)
        armed.settled()
        #expect(armed.world.host?.isWithdrawalTimerScheduled == false)
        #expect(armed.database.deletions.count == 1, "nothing more is sent")
        try FileManager.default.removeItem(atPath: path)
        armed.world.controller.setEnabled(false)
    }

    /// Answered from the iPhone, the prompt's deletion after its window is
    /// sent by the timer, which then stops itself; confirmed, the prompt is
    /// forgotten. Armed with nothing withdrawn, the timer is never
    /// scheduled.
    @Test func theTimerStopsItselfOnceNothingIsOwed() throws {
        let armed = try ArmedApprovals(lifetime: 300, pollSeconds: Self.period, withdrawalSeconds: Self.period)
        try armed.pair()
        let (id, prompt) = try armed.forward()
        let fetch: CKFetchRecordsOperation = try #require(armed.nextFetch())
        ArmedApprovals.answer(fetch, [try ApprovalRecordRoutingTests.phoneDecision(for: prompt)])
        #expect(armed.heard(id, "decided.remote.allow"))
        #expect(timerReads(armed, true), "the deletion after the window is owed")
        armed.clock.advance(300 + RememberedPromptList.graceSeconds)
        #expect(deletions(armed, reach: 2), "sent two minutes after the end")
        #expect(timerReads(armed, false), "nothing owed: the timer stopped itself")
        armed.settled()
        #expect(armed.remembered.ends.isEmpty && armed.listWrites.all.last == [:], "forgotten")
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id), ArmedApprovals.retraction(id)])
        armed.world.controller.setEnabled(false)

        let quiet = try ArmedApprovals(withdrawalSeconds: Self.period)
        _ = try quiet.forward()
        ArmedApprovals.wait(periods: 20, of: Self.period)
        #expect(quiet.world.host?.isWithdrawalTimerScheduled == false, "never scheduled")
        quiet.world.controller.setEnabled(false)
    }
}

/// The store's own step for a save's outcome (#299), on its own: whether
/// the record was accepted, what the store keeps, what it deletes.
struct ApprovalRecordStoreSettleTests {
    struct Row: CustomTestStringConvertible, Sendable {
        let name: String
        let outcome: ApprovalRecordOutcome
        let accepted: Bool
        let deletesOnce: Bool
        var testDescription: String { name }
    }

    static let rows: [Row] = [
        Row(name: "confirmed", outcome: .confirmed, accepted: true, deletesOnce: false),
        Row(name: "refused", outcome: .refused("quotaExceeded (25)"), accepted: false, deletesOnce: false),
        Row(name: "not fit to write", outcome: .rejected, accepted: false, deletesOnce: false),
        Row(name: "not confirmed either way", outcome: .unconfirmed, accepted: false, deletesOnce: true),
    ]

    @Test(arguments: rows)
    func theStoreSettlesEachOutcome(_ row: Row) throws {
        let database = HeldApprovalDatabase()
        let reported = ApprovalsInbox<ApprovalRecordOutcome>()
        let ids = ApprovalsInbox<PromptID>()
        let road = StopReadRoad()
        let store = CloudKitApprovalRecords(writer: ApprovalRecordWriter(database: { database }, audit: { _ in }),
                                            ticks: { 0 },
                                            remembered: RememberedPromptList(nil, write: { _ in }), stop: StopGates.inMemory(),
                                            onStopRead: road.road,
                                            onDecisions: { _ in },
                                            onWithdrawal: { _, _ in },
                                            onSaveOutcome: { id, outcome in
                                                ids.put(id)
                                                reported.put(outcome)
                                            })
        road.deliver(to: store)
        let id = try #require(PromptID(high: 0xC0, low: 1))
        store.save(id, tool: .bash, inputPreview: #"{"command":"git status"}"#, expiresAt: ApprovalWire.promptTimeToLiveSeconds)
        database.answer(save: 0, [.saved(0), .batchSucceeded])
        #expect(ids.all == [id] && reported.all == [.confirmed], "the handler hears the prompt's ID and its outcome")
        #expect(store.settle(row.outcome, for: id) == row.accepted)
        #expect(database.deletions == (row.deletesOnce ? [[id.hex, id.hex + "-decision"]] : []))
        // #308: only an accepted record's decision is asked for.
        store.askForDecisions()
        #expect(database.fetchedNames == (row.accepted ? [[id.hex + "-decision"]] : []))
        // What the store still holds of the prompt: its copy, kept only for
        // an accepted record.
        let claim = DecisionRecordReaderTests.phoneRecord(name: id.hex + "-decision", promptID: id.hex as NSString)
        let read = try #require(store.read(claim, audit: { _ in }))
        #expect((read.copy != nil) == row.accepted)
    }
}

/// #308: a forwarded prompt's decision, read on the Mac over the app's own
/// wiring, armed by the test: the host's poll asks for the decision record
/// by its ID while the prompt is forwarded and never otherwise; the record
/// store reads each answer once; on the seam's queue the toggle's latch is
/// read first, and only while it reads on does the reading reach the
/// verifier, which reads the slot there, and read once more after it
/// (#326). The channel server passes the answer back to Claude Code
/// for the listed command it marked, once. CloudKit and the phone are
/// played; the slot is in memory.
@MainActor
struct ApprovalDecisionReadTests {
    /// A short poll period, so a test sees many fires.
    static let period = 0.02
    typealias Routing = ApprovalRecordRoutingTests

    func lifecycleLines(_ armed: ArmedApprovals, _ id: PromptID) -> [String] {
        armed.world.audits.all.filter { $0.hasPrefix("prompt=\(id.hex) ") }
    }

    func decidedLines(_ armed: ArmedApprovals) -> [String] {
        armed.world.audits.all.filter { $0.contains(" decided.remote.") }
    }

    /// Waits, a bounded time, until the poll reads `scheduled`.
    func pollReads(_ armed: ArmedApprovals, _ scheduled: Bool) -> Bool {
        let deadline = Date().addingTimeInterval(ApprovalsInbox<Void>.arrivalSeconds)
        while Date() < deadline {
            if armed.world.host?.isPollingDecisions == scheduled { return true }
            usleep(5_000)
        }
        return false
    }

    /// One poll fire asks for exactly the forwarded prompt's decision record,
    /// by its ID, and the stop record by its one ID; the paired phone's signed answer decides the prompt,
    /// verified on the seam's queue (the slot read there, once, the latch
    /// on); the channel server passes the verdict back to Claude Code, once,
    /// for the listed command it marked (#326); the prompt's two records
    /// are deleted once, each on its own result; and the poll stops.
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func aForwardedPromptsDecisionIsReadVerifiedAndAnswersItsDialogOnce(_ verdict: ApprovalWire.Verdict) throws {
        let armed = try ArmedApprovals(pollSeconds: Self.period)
        try armed.pair()
        let (id, prompt) = try armed.forward()
        let fetch: CKFetchRecordsOperation = try #require(armed.nextFetch())
        #expect(fetch.recordIDs == [CKRecord.ID(recordName: id.hex + "-decision", zoneID: ApprovalRecordWriter.zoneID),
                                    CloudKitReplyRecords.stopRecordID])
        #expect(fetch.recordIDs?.first?.zoneID.ownerName == CKCurrentUserDefaultName)
        #expect(fetch.desiredKeys == nil && fetch.configuration.qualityOfService == .userInitiated && !fetch.configuration.isLongLived)
        ArmedApprovals.answer(fetch, [try Routing.phoneDecision(for: prompt, verdict)])
        #expect(armed.heard(id, "decided.remote.\(verdict.rawValue)"))
        #expect(armed.world.waitForNote(.verdictRelayed), "the verdict frame reached the channel server, which passed it back")
        #expect(armed.world.emitted.next() == RelayHarness.verdictLine("abcde", verdict), "the dialog's answer reaches Claude Code")
        #expect(armed.world.emitted.next(within: 0.3) == nil, "once, and nothing else")
        let deletion: CKModifyRecordsOperation = try #require(armed.database.handed.next(where: { !HeldApprovalDatabase.saves($0) }))
        #expect((deletion.recordIDsToDelete ?? []).map(\.recordName) == ArmedApprovals.retraction(id))
        #expect(!deletion.isAtomic)
        armed.settled()
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)], "deleted once")
        #expect(decidedLines(armed) == ["prompt=\(id.hex) decided.remote.\(verdict.rawValue)"])
        let relayedNotes: Int = armed.world.notes.all.filter { $0 == .verdictRelayed }.count
        let otherVerdictNotes: [ChannelNote] = armed.world.notes.all.filter { GatedApprovals.verdictNotes.contains($0) && $0 != .verdictRelayed }
        #expect(relayedNotes == 1)
        #expect(otherVerdictNotes.isEmpty, "\(otherVerdictNotes)")
        #expect(armed.slotReads.all == [ArmedApprovals.SlotRead(onSeamQueue: true, onMain: false, latched: true)],
                "the slot is read once, on the seam's queue, the latch on")
        #expect(pollReads(armed, false), "answered, nothing is forwarded: the poll stops")
        #expect(armed.database.fetches.count == 1)
        armed.world.controller.setEnabled(false)
    }

    /// No record yet: nothing happens, and the next fire asks again; while a
    /// round is out, a fire submits nothing.
    @Test func noRecordYetIsAskedForAgainOneRoundAtATime() throws {
        let armed = try ArmedApprovals(pollSeconds: Self.period)
        try armed.pair()
        let (id, _) = try armed.forward()
        let first: CKFetchRecordsOperation = try #require(armed.nextFetch())
        ArmedApprovals.wait(periods: 10, of: Self.period)
        #expect(armed.database.fetches.count == 1, "a fire while a round is out submits nothing")
        ArmedApprovals.answer(first, [nil])
        let second: CKFetchRecordsOperation = try #require(armed.nextFetch(), "asked for again")
        #expect(second.recordIDs == first.recordIDs)
        armed.settled()
        #expect(armed.phase(id) == .forwarded)
        #expect(lifecycleLines(armed, id) == ["prompt=\(id.hex) forwarded"], "no lifecycle line")
        #expect(armed.slotReads.all.isEmpty)
        armed.world.controller.setEnabled(false)
    }

    /// One reading per prompt: a decision the verifier refuses counts for
    /// nothing, the slot is read once, the prompt stays forwarded and is never
    /// asked for again — until its own window withdraws it.
    @Test func aRefusedDecisionIsReadOnceAndTheWindowStillEnds() throws {
        let armed = try ArmedApprovals(lifetime: 300, pollSeconds: Self.period)
        try armed.pair()
        let (id, prompt) = try armed.forward()
        let fetch: CKFetchRecordsOperation = try #require(armed.nextFetch())
        ArmedApprovals.answer(fetch, [try Routing.phoneDecision(for: prompt, by: P256.Signing.PrivateKey())])
        ArmedApprovals.wait(periods: 20, of: Self.period)
        armed.settled()
        #expect(armed.database.fetches.count == 1, "never asked for again")
        #expect(armed.slotReads.all.count == 1, "read once")
        #expect(armed.phase(id) == .forwarded && decidedLines(armed).isEmpty)
        armed.clock.advance(300)
        #expect(armed.heard(id, "expired"))
        armed.settled()
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)])
        #expect(armed.database.fetches.count == 1)
        armed.world.controller.setEnabled(false)
    }

    /// The live database's own check refuses the fetch (one ID off the read
    /// shape): it is never kept, the prompt is not asked for again across
    /// twenty fires, nothing is logged for it, and the prompt stays forwarded
    /// until its own window ends.
    @Test func aFetchTheLiveCheckRefusesIsNotAskedForAgain() throws {
        let attempts = ApprovalsInbox<Void>()
        let database = HeldApprovalDatabase(checked: true, reshapeFetch: { operation in
            attempts.put(())
            let stray = CKRecord.ID(recordName: String(repeating: "ab", count: 16), zoneID: ApprovalRecordWriter.zoneID)
            operation.recordIDs = (operation.recordIDs ?? []) + [stray]
        })
        let armed = try ArmedApprovals(database: database, lifetime: 300, pollSeconds: Self.period)
        try armed.pair()
        let (id, _) = try armed.forward()
        #expect(attempts.next() != nil, "a fetch was submitted")
        ArmedApprovals.wait(periods: 20, of: Self.period)
        armed.settled()
        #expect(attempts.all.count == 1, "never asked for again")
        #expect(database.fetches.isEmpty, "refused, never kept")
        #expect(lifecycleLines(armed, id) == ["prompt=\(id.hex) forwarded"] && armed.phase(id) == .forwarded)
        armed.clock.advance(300)
        #expect(armed.heard(id, "expired"))
        armed.settled()
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)])
        armed.world.controller.setEnabled(false)
    }

    /// A transient failure is asked for again at the next fire; iCloud's
    /// pause keeps the next round back until the store's clock has moved that
    /// far, at most a minute.
    @Test(arguments: [(10.0, 10), (600.0, 60)])
    func iCloudsPauseIsKeptUpToAMinute(_ retryAfter: Double, _ seconds: Int) throws {
        let armed = try ArmedApprovals(lifetime: 3_600, pollSeconds: Self.period)
        try armed.pair()
        _ = try armed.forward()
        let first: CKFetchRecordsOperation = try #require(armed.nextFetch())
        DecisionFetchScript([.batchFailed(DecisionFetchScript.ck(.networkFailure))]).run(on: first)
        let second: CKFetchRecordsOperation = try #require(armed.nextFetch(), "asked for again")
        DecisionFetchScript([.batchFailed(DecisionFetchScript.ck(.requestRateLimited, retryAfter: retryAfter))]).run(on: second)
        ArmedApprovals.wait(periods: 20, of: Self.period)
        armed.clock.advance(seconds - 1)
        ArmedApprovals.wait(periods: 10, of: Self.period)
        #expect(armed.database.fetches.count == 2, "paused")
        armed.clock.advance(1)
        #expect(armed.nextFetch() != nil, "the pause is over")
        armed.world.controller.setEnabled(false)
    }

    /// Two forwarded prompts are asked for in one round, in prompt order; an
    /// answer for one decides that prompt alone; the other is asked for
    /// again, and counts once.
    @Test func twoForwardedPromptsShareARound() throws {
        let armed = try ArmedApprovals(pollSeconds: Self.period)
        try armed.pair()
        let (first, firstPrompt) = try armed.forward("abcde")
        let (second, secondPrompt) = try armed.forward("bcdef")
        let both: [String] = [first.hex + "-decision", second.hex + "-decision"].sorted()
        var round: CKFetchRecordsOperation? = armed.nextFetch()
        while let fetch = round, DecisionFetchScript.decisionNames(fetch) != both {
            ArmedApprovals.answer(fetch, Array(repeating: nil, count: fetch.recordIDs?.count ?? 0))
            round = armed.nextFetch()
        }
        let shared: CKFetchRecordsOperation = try #require(round, "one round names both")
        let answers: [CKRecord?] = try both.map { $0 == second.hex + "-decision" ? try Routing.phoneDecision(for: secondPrompt, .deny) : nil }
        ArmedApprovals.answer(shared, answers)
        #expect(armed.heard(second, "decided.remote.deny"))
        #expect(armed.world.waitForNote(.verdictRelayed), "one verdict frame, passed back")
        #expect(armed.world.emitted.next() == RelayHarness.verdictLine("bcdef", .deny), "the second prompt's dialog is answered")
        var next: CKFetchRecordsOperation? = armed.nextFetch()
        while let fetch = next, DecisionFetchScript.decisionNames(fetch) != [first.hex + "-decision"] {
            ArmedApprovals.answer(fetch, Array(repeating: nil, count: fetch.recordIDs?.count ?? 0))
            next = armed.nextFetch()
        }
        let alone: CKFetchRecordsOperation = try #require(next, "the other is asked for alone")
        ArmedApprovals.answer(alone, [try Routing.phoneDecision(for: firstPrompt)])
        #expect(armed.heard(first, "decided.remote.allow"))
        #expect(armed.world.waitForNote(.verdictRelayed), "a second verdict frame, passed back")
        #expect(armed.world.emitted.next() == RelayHarness.verdictLine("abcde", .allow), "the first prompt's dialog is answered")
        armed.settled()
        #expect(decidedLines(armed).count == 2, "each counts once")
        armed.world.controller.setEnabled(false)
    }

    // MARK: - The kill switch, the latch, Unpair and the slot

    /// The owner's off lands while a round's answer is queued behind work on
    /// the seam's queue: the latch is off before that queue reads it, so the
    /// signed Allow reaches no verifier — no slot read, no decision, no
    /// verdict frame — and the kill switch withdraws the prompt.
    @Test func anAllowQueuedBehindTheOffIsNotHandedOn() throws {
        let armed = try ArmedApprovals(pollSeconds: Self.period)
        try armed.pair()
        let (id, prompt) = try armed.forward()
        let fetch: CKFetchRecordsOperation = try #require(armed.nextFetch())
        let host: ApprovalSeamHost = try #require(armed.world.host)
        let latch = armed.world.latch
        let waited = ApprovalsInbox<Bool>()
        host.queue.async {
            let deadline = Date().addingTimeInterval(5)
            while latch.isLatchedOn && Date() < deadline { usleep(1_000) }
            waited.put(!latch.isLatchedOn)
        }
        ArmedApprovals.answer(fetch, [try Routing.phoneDecision(for: prompt)])
        armed.world.controller.setEnabled(false)
        #expect(waited.next() == true, "the queue saw the off")
        #expect(armed.heard(id, "retracted.killSwitch"))
        armed.settled()
        #expect(decidedLines(armed).isEmpty)
        #expect(armed.world.notes.next(within: 0.3, where: { GatedApprovals.verdictNotes.contains($0) }) == nil, "no verdict frame")
        #expect(armed.slotReads.all.isEmpty, "the slot is not read once the latch is off")
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)])
    }

    /// The latch is read for each reading of a round. Two forwarded prompts
    /// are answered in one round, and the owner's off lands while the
    /// round's first reading has the slot read: the later reading meets the
    /// latch off and reaches no verifier (the slot is read once), and the
    /// kill switch withdraws its prompt, undecided.
    @Test func theLatchIsReadForEachReadingOfARound() throws {
        let armed = try ArmedApprovals(pollSeconds: Self.period)
        try armed.pair()
        let (first, firstPrompt) = try armed.forward("abcde")
        let (second, secondPrompt) = try armed.forward("bcdef")
        let both: [String] = [first.hex + "-decision", second.hex + "-decision"].sorted()
        let later: PromptID = first.hex < second.hex ? second : first
        let latch = armed.world.latch
        let entered = ApprovalsInbox<Void>()
        let reads = ApprovalsInbox<Bool>()
        armed.items.setObserver { @Sendable call in
            guard call == "read" else { return }
            reads.put(latch.isLatchedOn)
            entered.put(())
            let deadline = Date().addingTimeInterval(5)
            while latch.isLatchedOn && Date() < deadline { usleep(1_000) }
        }
        var round: CKFetchRecordsOperation? = armed.nextFetch()
        while let fetch = round, DecisionFetchScript.decisionNames(fetch) != both {
            ArmedApprovals.answer(fetch, Array(repeating: nil, count: fetch.recordIDs?.count ?? 0))
            round = armed.nextFetch()
        }
        let shared: CKFetchRecordsOperation = try #require(round, "one round names both")
        let byName: [String: CKRecord] = [first.hex + "-decision": try Routing.phoneDecision(for: firstPrompt),
                                          second.hex + "-decision": try Routing.phoneDecision(for: secondPrompt)]
        ArmedApprovals.answer(shared, both.map { byName[$0] })
        #expect(entered.next() != nil, "the round's first reading has the slot read")
        armed.world.controller.setEnabled(false)
        #expect(armed.heard(later, "retracted.killSwitch"), "the kill switch withdraws the later reading's prompt")
        armed.settled()
        #expect(reads.all == [true], "the slot is read once: the later reading met the latch off and reached no verifier")
        #expect(!lifecycleLines(armed, later).contains { $0.hasSuffix(" decided.remote.allow") }, "the later prompt is not decided")
    }

    /// #326: the owner's off lands WHILE the verifier reads the slot for
    /// a signed Allow the gate already handed on (the latch read on before
    /// it). The intake reads the latch once more after the verifier
    /// returned: the decision is dropped (`seam.decisionAfterOff`), no
    /// `decided.remote.*` line, no verdict frame, nothing to Claude Code,
    /// and the kill switch withdraws the prompt.
    @Test func anOffDuringTheSlotReadDropsTheVerifiedDecision() throws {
        let armed = try ArmedApprovals(pollSeconds: Self.period)
        try armed.pair()
        let (id, prompt) = try armed.forward()
        let fetch: CKFetchRecordsOperation = try #require(armed.nextFetch())
        let latch = armed.world.latch
        let entered = ApprovalsInbox<Bool>()
        let left = ApprovalsInbox<Bool>()
        armed.items.setObserver { call in
            guard call == "read" else { return }
            entered.put(latch.isLatchedOn)
            let deadline = Date().addingTimeInterval(5)
            while latch.isLatchedOn && Date() < deadline { usleep(1_000) }
            left.put(latch.isLatchedOn)
        }
        ArmedApprovals.answer(fetch, [try Routing.phoneDecision(for: prompt)])
        #expect(entered.next() == true, "the slot read began with the latch on")
        armed.world.controller.setEnabled(false)
        #expect(left.next() == false, "the latch read off before the slot read returned")
        #expect(armed.heard(id, "retracted.killSwitch"))
        armed.settled()
        #expect(decidedLines(armed).isEmpty, "the verified decision was dropped")
        let lines: [String] = armed.world.audits.all
        let dropped: Int = try #require(lines.firstIndex(of: "seam.decisionAfterOff"), "\(lines)")
        let withdrawn: Int = try #require(lines.firstIndex(of: "prompt=\(id.hex) retracted.killSwitch"), "\(lines)")
        #expect(dropped < withdrawn, "dropped, then withdrawn: \(lines)")
        let verdictNotes: Set<ChannelNote> = [.verdictWithheld, .verdictRelayed, .verdictNotListed, .verdictIgnored]
        #expect(armed.world.notes.next(within: 0.3, where: { verdictNotes.contains($0) }) == nil, "no verdict frame")
        #expect(armed.world.emitted.all.allSatisfy { !$0.contains(ApprovalChannel.verdictMethod) }, "nothing answers Claude Code")
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)])
    }

    /// A round still out when the kill switch ran lands with a signed Allow:
    /// nothing happens.
    @Test func aRoundLandingAfterTheKillSwitchChangesNothing() throws {
        let armed = try ArmedApprovals(pollSeconds: Self.period)
        try armed.pair()
        let (id, prompt) = try armed.forward()
        let fetch: CKFetchRecordsOperation = try #require(armed.nextFetch())
        armed.world.controller.setEnabled(false)
        #expect(armed.heard(id, "retracted.killSwitch"))
        let lines: [String] = lifecycleLines(armed, id)
        ArmedApprovals.answer(fetch, [try Routing.phoneDecision(for: prompt)])
        ArmedApprovals.wait(periods: 10, of: Self.period)
        armed.settled()
        #expect(lifecycleLines(armed, id) == lines, "no lifecycle line")
        #expect(armed.world.notes.next(within: 0.3, where: { GatedApprovals.verdictNotes.contains($0) }) == nil, "no verdict frame")
        #expect(armed.slotReads.all.isEmpty, "no slot read")
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)])
    }

    /// Unpair in its order — the toggle off, then the slot's Unpair on the
    /// same slot value — with a prompt forwarded: a signed decision delivered
    /// then answers nothing.
    @Test func aDecisionAfterUnpairAnswersNothing() throws {
        let armed = try ArmedApprovals(pollSeconds: Self.period)
        try armed.pair()
        let (id, prompt) = try armed.forward()
        let fetch: CKFetchRecordsOperation = try #require(armed.nextFetch())
        armed.world.controller.setEnabled(false)
        #expect(armed.keys.unpair())
        ArmedApprovals.answer(fetch, [try Routing.phoneDecision(for: prompt)])
        ArmedApprovals.wait(periods: 10, of: Self.period)
        armed.settled()
        #expect(decidedLines(armed).isEmpty && armed.phase(id) == .retracted(.killSwitch))
        #expect(armed.world.notes.next(within: 0.3, where: { GatedApprovals.verdictNotes.contains($0) }) == nil, "no verdict frame")
    }

    /// The slot reads no pairing — an outstanding Unpair holding the stored
    /// item, or an item that cannot be read — with the toggle on: the signed
    /// decision does not verify, answers nothing and is not asked for again.
    @Test(arguments: ["unpairOutstanding", "unreadable"])
    func aSlotWithNoPairingAnswersNothing(_ state: String) throws {
        let armed = try ArmedApprovals(pollSeconds: Self.period)
        try armed.pair()
        if state == "unpairOutstanding" {
            armed.items.setFailDeletes(true)
            #expect(!armed.keys.unpair())
            #expect(armed.keys.read() == .unpairOutstanding)
        } else {
            armed.items.setReadAnswer(.failed(status: -25_293))
        }
        let before: Int = armed.slotReads.all.count
        let (id, prompt) = try armed.forward()
        let fetch: CKFetchRecordsOperation = try #require(armed.nextFetch())
        ArmedApprovals.answer(fetch, [try Routing.phoneDecision(for: prompt)])
        #expect(armed.slotReads.next(within: ApprovalsInbox<Void>.arrivalSeconds, where: { $0.onSeamQueue }) != nil)
        ArmedApprovals.wait(periods: 20, of: Self.period)
        armed.settled()
        #expect(armed.slotReads.all.count == before + 1, "read once, at its verification")
        #expect(decidedLines(armed).isEmpty && armed.phase(id) == .forwarded)
        #expect(armed.world.notes.next(within: 0.3, where: { GatedApprovals.verdictNotes.contains($0) }) == nil)
        #expect(armed.database.fetches.count == 1, "not asked for again")
        armed.world.controller.setEnabled(false)
    }

    // MARK: - Each prompt's own window (#303)

    /// Answered one second before its end the decision counts; delivered at
    /// its end, before any fire let the window run out, it is ignored, the
    /// prompt expires and its two records are deleted once.
    @Test(arguments: [1_800, 3_600])
    func aDecisionCountsOnlyInsideItsPromptsWindow(_ window: Int) throws {
        let inside = try ArmedApprovals(lifetime: window, pollSeconds: 1)
        try inside.pair()
        let (id, prompt) = try inside.forward()
        let fetch: CKFetchRecordsOperation = try #require(inside.nextFetch())
        inside.clock.advance(window - 1)
        ArmedApprovals.answer(fetch, [try Routing.phoneDecision(for: prompt)])
        #expect(inside.heard(id, "decided.remote.allow"))
        inside.world.controller.setEnabled(false)

        let atEnd = try ArmedApprovals(lifetime: window, pollSeconds: 1)
        try atEnd.pair()
        let (late, latePrompt) = try atEnd.forward()
        let lateFetch: CKFetchRecordsOperation = try #require(atEnd.nextFetch())
        atEnd.clock.advance(window)
        ArmedApprovals.answer(lateFetch, [try Routing.phoneDecision(for: latePrompt)])
        #expect(atEnd.heard(late, "expired"))
        #expect(atEnd.heard(late, "ignored.expired"))
        atEnd.settled()
        let lines: [String] = lifecycleLines(atEnd, late)
        #expect(lines == ["prompt=\(late.hex) forwarded", "prompt=\(late.hex) expired", "prompt=\(late.hex) ignored.expired"])
        #expect(decidedLines(atEnd).isEmpty)
        #expect(atEnd.world.notes.next(within: 0.3, where: { GatedApprovals.verdictNotes.contains($0) }) == nil, "no verdict frame")
        #expect(atEnd.database.deletions == [ArmedApprovals.retraction(late)])
        atEnd.world.controller.setEnabled(false)
    }

    /// The setting lowered after a prompt opened: that prompt keeps its own
    /// end, so its decision still counts past the new lifetime; a prompt
    /// opened after the change ends at the new lifetime, by the poll alone.
    @Test func aLoweredSettingMovesNoOpenPromptsEnd() throws {
        let armed = try ArmedApprovals(lifetime: 1_800, pollSeconds: Self.period)
        try armed.pair()
        let (first, firstPrompt) = try armed.forward("abcde")
        let fetch: CKFetchRecordsOperation = try #require(armed.nextFetch())
        armed.world.controller.setPromptLifetime(300)
        armed.clock.advance(301)
        ArmedApprovals.wait(periods: 5, of: Self.period)
        ArmedApprovals.answer(fetch, [try Routing.phoneDecision(for: firstPrompt)])
        #expect(armed.heard(first, "decided.remote.allow"), "the first prompt keeps its own end")
        let (second, _) = try armed.forward("bcdef")
        #expect(armed.window(second) == 300)
        armed.clock.advance(299)
        ArmedApprovals.wait(periods: 5, of: Self.period)
        armed.settled()
        #expect(armed.phase(second) == .forwarded, "one second short")
        armed.clock.advance(1)
        #expect(armed.heard(second, "expired"), "the poll lets its window run out")
        armed.world.controller.setEnabled(false)
    }

    /// The poll alone lets a forwarded prompt's window run out: the next fire
    /// expires it, its two records are deleted once, and with nothing else
    /// forwarded the poll stops; no later fetch names it.
    @Test func thePollAloneExpiresAForwardedPrompt() throws {
        let armed = try ArmedApprovals(lifetime: 300, pollSeconds: Self.period)
        try armed.pair()
        let (id, _) = try armed.forward()
        let fetch: CKFetchRecordsOperation = try #require(armed.nextFetch())
        armed.clock.advance(300)
        #expect(armed.heard(id, "expired"))
        #expect(pollReads(armed, false), "nothing forwarded: the poll stops")
        ArmedApprovals.answer(fetch, [nil])
        ArmedApprovals.wait(periods: 20, of: Self.period)
        armed.settled()
        #expect(armed.database.fetches.count == 1, "no later fetch")
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)])
        #expect(armed.world.host?.isPollingDecisions == false)
        armed.world.controller.setEnabled(false)
    }

    /// A round out across the prompt's end, answered after the clock passed
    /// it: no verdict, the prompt expired, its two records deleted once.
    @Test func aRoundOutAcrossTheEndResolvesNothing() throws {
        let armed = try ArmedApprovals(lifetime: 300, pollSeconds: Self.period)
        try armed.pair()
        let (id, prompt) = try armed.forward()
        let fetch: CKFetchRecordsOperation = try #require(armed.nextFetch())
        armed.clock.advance(300)
        ArmedApprovals.answer(fetch, [try Routing.phoneDecision(for: prompt)])
        #expect(armed.heard(id, "expired"))
        ArmedApprovals.wait(periods: 5, of: Self.period)
        armed.settled()
        // Whichever ran first — a fire, or the round's answer — the prompt
        // expired; past its end, a later fire forgets it.
        let lines: [String] = lifecycleLines(armed, id)
        #expect(lines.prefix(2) == ["prompt=\(id.hex) forwarded", "prompt=\(id.hex) expired"]
                && lines.dropFirst(2).allSatisfy { $0 == "prompt=\(id.hex) ignored.expired" }, "\(lines)")
        #expect([ApprovalPhase.expired, nil].contains(armed.phase(id)) && decidedLines(armed).isEmpty)
        #expect(armed.world.notes.next(within: 0.3, where: { GatedApprovals.verdictNotes.contains($0) }) == nil, "no verdict frame")
        #expect(armed.database.deletions == [ArmedApprovals.retraction(id)])
        armed.world.controller.setEnabled(false)
    }

    // MARK: - The poll runs while a prompt is forwarded, and never otherwise

    /// Armed, with nothing forwarded — a save refused, one not confirmed,
    /// one still unanswered — no poll is scheduled across twenty periods, and
    /// nothing is fetched.
    @Test func nothingForwardedSchedulesNoPoll() throws {
        let armed = try ArmedApprovals(pollSeconds: Self.period)
        armed.world.prompt("abcde")
        let saving: PromptID = try armed.nextSave()
        armed.world.prompt("bcdef")
        let refused: PromptID = try armed.nextSave()
        armed.world.prompt("cdefg")
        let unconfirmed: PromptID = try armed.nextSave()
        armed.database.answer(save: 1, ArmedApprovals.quotaRefused)
        armed.database.answer(save: 2, ArmedApprovals.timedOut)
        #expect(armed.heard(refused, "forwardFailed") && armed.heard(unconfirmed, "forwardFailed"))
        ArmedApprovals.wait(periods: 20, of: Self.period)
        armed.settled()
        #expect(armed.phase(saving) == .saving)
        #expect(armed.world.host?.isPollingDecisions == false)
        #expect(armed.database.fetches.isEmpty)
        armed.world.controller.setEnabled(false)
    }

    /// The last forwarded prompt's session ends: the next fire stops the
    /// poll.
    @Test func theSessionsEndStopsThePoll() throws {
        let armed = try ArmedApprovals(pollSeconds: Self.period)
        let (id, _) = try armed.forward()
        #expect(pollReads(armed, true))
        _ = armed.world.host?.withIntake { intake in intake.prompts[id].map { intake.connectionClosed($0.connection) } }
        #expect(armed.heard(id, "retracted.sessionEnded"))
        #expect(pollReads(armed, false))
        armed.world.controller.setEnabled(false)
    }

    /// The kill switch stops the poll at once: no fetch afterwards.
    @Test func theKillSwitchStopsThePollAtOnce() throws {
        let armed = try ArmedApprovals(pollSeconds: Self.period)
        _ = try armed.forward()
        #expect(pollReads(armed, true))
        armed.world.controller.setEnabled(false)
        #expect(armed.world.host?.isPollingDecisions == false, "stopped at once")
        let fetches: Int = armed.database.fetches.count
        ArmedApprovals.wait(periods: 20, of: Self.period)
        #expect(armed.database.fetches.count == fetches)
        #expect(armed.world.host?.isPollingDecisions == false)
    }
}
