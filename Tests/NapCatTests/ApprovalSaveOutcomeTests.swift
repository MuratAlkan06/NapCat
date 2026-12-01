// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import Testing
@testable import NapCat
@testable import NapCatSeam
@testable import NapCatWire

/// The record path's database seam, played by a test one operation at a
/// time: it keeps every operation it is handed (each also put in `handed`,
/// so a test can wait for it), and plays CloudKit's part on a save only when
/// the test answers it — or inside `submit`, before it returns, when given
/// `inline`. A deletion is answered at once, deleted. With `checked` it
/// checks first, as the live database does (`ApprovalRecordGuard`), and
/// keeps nothing it refuses; `reshape` changes an operation before that.
/// Nothing reaches iCloud.
final class HeldApprovalDatabase: ApprovalRecordDatabase, @unchecked Sendable {
    private let lock = NSLock()
    private var operations: [CKModifyRecordsOperation] = []
    private let inline: ModifyOperationScript?
    private let checked: Bool
    private let reshape: (@Sendable (CKModifyRecordsOperation) -> Void)?
    let handed = ApprovalsInbox<CKModifyRecordsOperation>()

    init(inline: ModifyOperationScript? = nil, checked: Bool = false,
         reshape: (@Sendable (CKModifyRecordsOperation) -> Void)? = nil) {
        self.inline = inline
        self.checked = checked
        self.reshape = reshape
    }

    func submit(_ operation: CKModifyRecordsOperation) {
        reshape?(operation)
        if checked {
            guard ApprovalRecordGuard.admits(operation) else { return ApprovalRecordGuard.refuse(operation) }
        }
        lock.lock()
        operations.append(operation)
        lock.unlock()
        handed.put(operation)
        if Self.saves(operation) {
            inline?.run(on: operation)
        } else {
            let deleted: [ModifyOperationScript.Step] = (operation.recordIDsToDelete ?? []).indices.map { .deleted($0) }
            ModifyOperationScript(deleted + [.batchSucceeded]).run(on: operation)
        }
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

/// The app's wiring (`RemoteApprovalsController.approvalsHost`, the very
/// function its one host is built by), ARMED by the test — the app's host
/// never is — behind the toggle, over a real socket and a real relay, the
/// test's clock and a database the test holds and counts. Claude Code's
/// stdio, CloudKit and the phone are the only things played.
@MainActor
final class ArmedApprovals {
    let clock = WaitingPromptContextTests.SeamClock()
    let database: HeldApprovalDatabase
    /// Each time the record path asked for its database.
    let asks = ApprovalsInbox<Void>()
    let world: ApprovalsWorld

    /// `live` false: the database closure answers nil, as in a build with no
    /// iCloud entitlement. `lifetime` (#303): what the wiring's host reads
    /// as each prompt opens — the world's cell, which its toggle applies,
    /// and what the world's store holds; the wire's default unless given.
    init(database: HeldApprovalDatabase = HeldApprovalDatabase(), secrets: [String]? = [], live: Bool = true,
         lifetime: Int = ApprovalWire.promptTimeToLiveSeconds) throws {
        let clock = self.clock
        let asks = self.asks
        let cell = PromptLifetimeInForce(lifetime)
        self.database = database
        world = try ApprovalsWorld(lifetime: cell, makeHost: { path, audit in
            RemoteApprovalsController.approvalsHost(socketPath: path, armed: { true }, secrets: { @Sendable in secrets },
                                                    database: { @Sendable in
                                                        asks.put(())
                                                        return live ? database : nil
                                                    }, audit: audit, promptLifetime: { @Sendable in cell.currentSeconds },
                                                    now: { @Sendable in clock.now },
                                                    peerReader: SeamSocket.peer(of:))
        })
        world.lifetimeStored = lifetime
        world.controller.setEnabled(true)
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
        #expect(armed.database.deletions == [[id.hex]], "exactly one deletion, of that prompt's record alone")
        armed.world.decide(id)
        #expect(armed.heard(id, "ignored.notForwarded"))
        #expect(armed.world.emitted.next(within: 0.3) == nil)
        armed.settled()
        #expect(armed.database.deletions == [[id.hex]], "and no other")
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
        #expect(armed.database.deletions == [[id.hex]], "the kill switch withdraws the record")
        armed.database.answer(save: 0, ArmedApprovals.saved)
        #expect(armed.database.handed.next(where: { !HeldApprovalDatabase.saves($0) }) != nil)
        #expect(armed.database.handed.next(where: { !HeldApprovalDatabase.saves($0) }) != nil, "a second deletion")
        armed.settled()
        #expect(armed.database.deletions == [[id.hex], [id.hex]], "the late record is deleted once more")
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
        #expect(armed.database.deletions == [[id.hex]])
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
        #expect(armed.database.deletions == [[id.hex]], "one deletion, of that prompt's record")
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
    @Test func aReleasedHostDropsALateOutcome() throws {
        let scratch = try ApprovalsScratch()
        let database = HeldApprovalDatabase()
        let audits = ApprovalsInbox<String>()
        var host: ApprovalSeamHost? = RemoteApprovalsController.approvalsHost(
            socketPath: scratch.socketPath, armed: { true }, secrets: { @Sendable in [] }, database: { @Sendable in database },
            audit: { @Sendable in audits.put($0.code) }, promptLifetime: { @Sendable in ApprovalWire.promptTimeToLiveSeconds },
            peerReader: SeamSocket.peer(of:))
        weak var watched = host
        _ = host?.withIntake { $0.receive(IntakeHarness.prompt("abcde"), from: 1) }
        let save = try #require(database.handed.next())
        #expect(HeldApprovalDatabase.saves(save), "vacuity: armed, the prompt was saved")
        host = nil
        #expect(watched == nil, "nothing the wiring handed out keeps the host")
        ModifyOperationScript(ArmedApprovals.saved).run(on: save)
        ModifyOperationScript(ArmedApprovals.timedOut).run(on: save)
        #expect(audits.next(within: 0.5, where: { $0.hasPrefix("prompt=") }) == nil, "no lifecycle hears it")
        #expect(database.all.count == 1, "nothing deleted, nothing else submitted")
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
        let store = CloudKitApprovalRecords(writer: ApprovalRecordWriter(database: { database }, audit: { _ in }),
                                            ticks: { 0 },
                                            onSaveOutcome: { id, outcome in
                                                ids.put(id)
                                                reported.put(outcome)
                                            })
        let id = try #require(PromptID(high: 0xC0, low: 1))
        store.save(id, tool: .bash, inputPreview: #"{"command":"git status"}"#, expiresAt: ApprovalWire.promptTimeToLiveSeconds)
        database.answer(save: 0, [.saved(0), .batchSucceeded])
        #expect(ids.all == [id] && reported.all == [.confirmed], "the handler hears the prompt's ID and its outcome")
        #expect(store.settle(row.outcome, for: id) == row.accepted)
        #expect(database.deletions == (row.deletesOnce ? [[id.hex]] : []))
        // What the store still holds of the prompt: its copy, kept only for
        // an accepted record.
        let claim = DecisionRecordReaderTests.phoneRecord(name: id.hex + "-decision", promptID: id.hex as NSString)
        let read = try #require(store.read(claim, audit: { _ in }))
        #expect((read.copy != nil) == row.accepted)
    }
}
