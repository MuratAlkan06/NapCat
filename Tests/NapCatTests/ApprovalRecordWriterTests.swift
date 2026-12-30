// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import CloudKit
import NapCatWire
import Testing
@testable import NapCat

/// A prompt the gate forwarded, as a test states it.
struct TestPrompt: GateApprovedPrompt {
    var promptID = PromptID(high: 0x0123_4567_89ab_cdef, low: 0x0fed_cba9_8765_4321)!
    var toolName = "Bash"
    var inputPreview = #"{"command":"git status --short"}"#
    var projectLabel = "napcat"
    var createdAt = Date(timeIntervalSince1970: 1_800_000_000)
    var expiresAt = Date(timeIntervalSince1970: 1_800_000_000 + Double(ApprovalWire.promptTimeToLiveSeconds))
}

/// The record path's database seam, played by a test: it keeps every
/// operation it is handed and, when given a script, plays CloudKit's part on
/// it at once (#308: a fetch too, by its own script). A stop-only read is
/// kept apart (`stopReads`) and answered as `stopAnswer` says: at once,
/// absent, unless the test says otherwise. Nothing reaches iCloud.
final class ScriptedApprovalDatabase: ApprovalRecordDatabase, @unchecked Sendable {
    private let lock = NSLock()
    private let script: ModifyOperationScript?
    private let fetchScript: DecisionFetchScript?
    private var operations: [CKModifyRecordsOperation] = []
    private var fetches: [CKFetchRecordsOperation] = []
    private var stops: [CKFetchRecordsOperation] = []
    /// #312: how a deletion (an operation that saves nothing) is answered as
    /// it is submitted, after `script`; nil: it is not.
    private var deletions: ModifyOperationScript?
    /// How each stop-only read is answered as it is submitted.
    private var stopAnswer: StopReadAnswer

    init(_ script: ModifyOperationScript? = nil, fetch fetchScript: DecisionFetchScript? = nil,
         deletions: ModifyOperationScript? = nil, stop stopAnswer: StopReadAnswer = .absent) {
        self.script = script
        self.fetchScript = fetchScript
        self.deletions = deletions
        self.stopAnswer = stopAnswer
    }

    /// How the stop-only reads submitted from now on are answered.
    func answerStopReads(_ answer: StopReadAnswer) {
        lock.lock()
        stopAnswer = answer
        lock.unlock()
    }

    /// Every stop-only read handed in, in order.
    var stopReads: [CKFetchRecordsOperation] {
        lock.lock()
        defer { lock.unlock() }
        return stops
    }

    func submit(_ operation: CKModifyRecordsOperation) {
        lock.lock()
        operations.append(operation)
        let deletions = (operation.recordsToSave ?? []).isEmpty ? self.deletions : nil
        lock.unlock()
        script?.run(on: operation)
        deletions?.run(on: operation)
    }

    /// #312: how the deletions submitted from now on are answered (nil:
    /// held, until the test answers them).
    func answerDeletions(_ steps: [ModifyOperationScript.Step]?) {
        lock.lock()
        deletions = steps.map { ModifyOperationScript($0) }
        lock.unlock()
    }

    func submit(_ operation: CKFetchRecordsOperation) {
        guard !StopReadAnswer.isStopRead(operation) else {
            lock.lock()
            stops.append(operation)
            let answer = stopAnswer
            lock.unlock()
            if case .atOnce(let stop) = answer { DecisionFetchScript([.batchSucceeded], stop: stop).run(on: operation) }
            return
        }
        lock.lock()
        fetches.append(operation)
        lock.unlock()
        fetchScript?.run(on: operation)
    }

    var submitted: [CKModifyRecordsOperation] {
        lock.lock()
        defer { lock.unlock() }
        return operations
    }

    /// #308: every fetch handed in, in order.
    var fetched: [CKFetchRecordsOperation] {
        lock.lock()
        defer { lock.unlock() }
        return fetches
    }
}

/// Collects what a completion and the audit trail received.
final class RecordPathLog: @unchecked Sendable {
    private let lock = NSLock()
    private var outcomes: [ApprovalRecordOutcome] = []
    private var lines: [String] = []

    func note(_ outcome: ApprovalRecordOutcome) { lock.lock(); outcomes.append(outcome); lock.unlock() }
    func audit(_ event: ApprovalRecordAudit) { lock.lock(); lines.append(event.code); lock.unlock() }
    var all: [ApprovalRecordOutcome] { lock.lock(); defer { lock.unlock() }; return outcomes }
    var audits: [String] { lock.lock(); defer { lock.unlock() }; return lines }
}

/// F4 slice S3: the Mac's PromptRequest writer, against a scripted database.
struct ApprovalRecordWriterTests {
    static func ck(_ code: CKError.Code, _ underlying: NSError?) -> NSError {
        ModifyOperationScript.ck(code, underlying: underlying)
    }

    static func writer(_ database: ScriptedApprovalDatabase, _ log: RecordPathLog) -> ApprovalRecordWriter {
        ApprovalRecordWriter(database: { database }, audit: { log.audit($0) })
    }

    // MARK: - The record

    /// Type, zone, name, and every wire field, encrypted exactly where the
    /// wire says: what the phone reads.
    @Test func theRecordIsTheWiresPromptRequest() throws {
        let prompt = TestPrompt()
        let record = try #require(ApprovalRecordWriter.makePromptRecord(prompt))
        #expect(record.recordType == ApprovalWire.RecordType.prompt.rawValue)
        #expect(record.recordID.recordName == prompt.promptID.hex)
        #expect(record.recordID.recordName.count == ApprovalWire.promptIDHexDigits)
        #expect(record.recordID.zoneID.zoneName == ApprovalWire.zoneName)
        #expect(record.recordID.zoneID.ownerName == CKCurrentUserDefaultName)
        let encrypted = Set(record.encryptedValues.allKeys())
        let plain = Set(record.allKeys()).subtracting(encrypted)
        #expect(encrypted == Set(ApprovalWire.encryptedPromptFields.map(\.rawValue)))
        #expect(plain.union(encrypted) == Set(ApprovalWire.PromptField.allCases.map(\.rawValue)))
        typealias Field = ApprovalWire.PromptField
        #expect(record[Field.wireVersion.rawValue] as? Int == ApprovalWire.wireVersion)
        #expect(record.encryptedValues[Field.toolName.rawValue] as? String == prompt.toolName)
        #expect(record.encryptedValues[Field.inputPreview.rawValue] as? String == prompt.inputPreview)
        #expect(record.encryptedValues[Field.projectLabel.rawValue] as? String == prompt.projectLabel)
        #expect(record[Field.createdAt.rawValue] as? Date == prompt.createdAt)
        #expect(record[Field.expiresAt.rawValue] as? Date == prompt.expiresAt)
        // Nothing readable in the clear.
        for field in ApprovalWire.encryptedPromptFields {
            #expect(record[field.rawValue] == nil, "\(field) in the clear")
        }
    }

    struct UnfitRow: CustomTestStringConvertible, Sendable {
        let name: String
        let prompt: TestPrompt
        var testDescription: String { name }
    }

    static let unfitRows: [UnfitRow] = {
        var noTool = TestPrompt(); noTool.toolName = ""
        var instant = TestPrompt(); instant.expiresAt = instant.createdAt
        var backwards = TestPrompt(); backwards.expiresAt = backwards.createdAt.addingTimeInterval(-1)
        var tooLong = TestPrompt(); tooLong.expiresAt = tooLong.createdAt.addingTimeInterval(Double(ApprovalWire.maxPromptTimeToLiveSeconds + 1))
        return [UnfitRow(name: "no tool name", prompt: noTool), UnfitRow(name: "an empty window", prompt: instant),
                UnfitRow(name: "a window that ends first", prompt: backwards),
                UnfitRow(name: "a window past the wire's longest", prompt: tooLong)]
    }()

    /// An unfit prompt is never submitted, and says so.
    @Test(arguments: unfitRows)
    func anUnfitPromptIsRejectedBeforeAnythingIsSubmitted(_ row: UnfitRow) {
        #expect(ApprovalRecordWriter.makePromptRecord(row.prompt) == nil)
        let database = ScriptedApprovalDatabase()
        let log = RecordPathLog()
        Self.writer(database, log).write(row.prompt) { log.note($0) }
        #expect(database.submitted.isEmpty)
        #expect(log.all == [.rejected])
        #expect(log.audits == ["prompt=\(row.prompt.promptID.hex) record.write.rejected"])
    }

    /// A shorter window than the TTL is still fit (the TTL is a ceiling).
    @Test func aShorterWindowIsFit() {
        var prompt = TestPrompt()
        prompt.expiresAt = prompt.createdAt.addingTimeInterval(60)
        #expect(ApprovalRecordWriter.makePromptRecord(prompt) != nil)
    }

    /// #303: a window past the wire's default, up to the wire's longest, is
    /// fit: the record states the window its lifecycle opened with.
    @Test(arguments: [601, 1_800, ApprovalWire.maxPromptTimeToLiveSeconds])
    func aWindowUpToTheWiresLongestIsFit(_ seconds: Int) {
        var prompt = TestPrompt()
        prompt.expiresAt = prompt.createdAt.addingTimeInterval(Double(seconds))
        #expect(ApprovalRecordWriter.makePromptRecord(prompt) != nil)
    }

    /// The operation: a new record only, atomic, the alert lane's ceiling,
    /// user-initiated.
    @Test func theOperationSavesANewRecordOnly() throws {
        let database = ScriptedApprovalDatabase()
        let log = RecordPathLog()
        Self.writer(database, log).write(TestPrompt()) { log.note($0) }
        let operation = try #require(database.submitted.first)
        #expect(database.submitted.count == 1)
        #expect(operation.recordsToSave?.count == 1)
        #expect(operation.recordIDsToDelete?.isEmpty ?? true)
        #expect(operation.savePolicy == .ifServerRecordUnchanged)
        #expect(operation.isAtomic)
        #expect(operation.configuration.qualityOfService == .userInitiated)
        #expect(!operation.configuration.isLongLived)
        #expect(operation.configuration.timeoutIntervalForRequest == LidGuardTuning.requestTimeout)
        #expect(operation.configuration.timeoutIntervalForResource == LidGuardTuning.requestTimeout)
        #expect(log.all.isEmpty, "nothing is decided before CloudKit answers")
    }

    // MARK: - Each record's own result counts (issue #139)

    struct OutcomeRow: CustomTestStringConvertible, Sendable {
        let name: String
        let steps: [ModifyOperationScript.Step]
        let expected: ApprovalRecordOutcome
        var testDescription: String { name }
    }

    static let writeRows: [OutcomeRow] = [
        OutcomeRow(name: "saved + batch success", steps: [.saved(0), .batchSucceeded], expected: .confirmed),
        // The live #139 shape: a refused record inside a successful batch.
        OutcomeRow(name: "refused (quotaExceeded) + batch success",
                   steps: [.saveFailed(0, ck(.quotaExceeded, nil)), .batchSucceeded], expected: .refused("quotaExceeded (25)")),
        // AMENDED (#454, deliberate): a record's own failure says that nothing
        // was saved only by a refusal, with no transport error under it.
        OutcomeRow(name: "refused (internalError, unlisted) + batch success",
                   steps: [.saveFailed(0, ck(.internalError, nil)), .batchSucceeded], expected: .unconfirmed),
        OutcomeRow(name: "refused (an unknown code) + batch success",
                   steps: [.saveFailed(0, NSError(domain: CKErrorDomain, code: 9_999)), .batchSucceeded],
                   expected: .unconfirmed),
        OutcomeRow(name: "refused over a timed-out connection + batch success",
                   steps: [.saveFailed(0, ck(.networkFailure, CloudKitMessageSenderTests.url(.timedOut))), .batchSucceeded],
                   expected: .unconfirmed),
        // #454: and only where the batch does not leave it open. A record
        // there already under the name is not confirmed as this Mac's.
        OutcomeRow(name: "refused (quotaExceeded) + batch failure (networkFailure over a timeout)",
                   steps: [.saveFailed(0, ck(.quotaExceeded, nil)),
                           .batchFailed(ck(.networkFailure, CloudKitMessageSenderTests.url(.timedOut)))], expected: .unconfirmed),
        OutcomeRow(name: "refused (quotaExceeded) + batch failure (notAuthenticated)",
                   steps: [.saveFailed(0, ck(.quotaExceeded, nil)), .batchFailed(ck(.notAuthenticated, nil))],
                   expected: .refused("quotaExceeded (25)")),
        OutcomeRow(name: "refused (serverRecordChanged) + batch success",
                   steps: [.saveFailed(0, ck(.serverRecordChanged, nil)), .batchSucceeded], expected: .unconfirmed),
        OutcomeRow(name: "batch success with no per-record result", steps: [.batchSucceeded], expected: .unconfirmed),
        OutcomeRow(name: "batch failure (serverResponseLost)", steps: [.batchFailed(ck(.serverResponseLost, nil))],
                   expected: .unconfirmed),
        // AMENDED (#454, deliberate): on the Mac a network answer never reads
        // as not saved.
        OutcomeRow(name: "batch failure (networkUnavailable)", steps: [.batchFailed(ck(.networkUnavailable, nil))],
                   expected: .unconfirmed),
        OutcomeRow(name: "batch failure (networkUnavailable over notConnectedToInternet)",
                   steps: [.batchFailed(ck(.networkUnavailable, CloudKitMessageSenderTests.url(.notConnectedToInternet)))],
                   expected: .unconfirmed),
        OutcomeRow(name: "batch failure (serviceUnavailable)", steps: [.batchFailed(ck(.serviceUnavailable, nil))],
                   expected: .unconfirmed),
        OutcomeRow(name: "batch failure (zoneNotFound)", steps: [.batchFailed(ck(.zoneNotFound, nil))],
                   expected: .refused("zoneNotFound (26)")),
        OutcomeRow(name: "batch failure (quotaExceeded)", steps: [.batchFailed(ck(.quotaExceeded, nil))],
                   expected: .refused("quotaExceeded (25)")),
        OutcomeRow(name: "batch failure (networkFailure over a timeout)",
                   steps: [.batchFailed(ck(.networkFailure, CloudKitMessageSenderTests.url(.timedOut)))], expected: .unconfirmed),
        OutcomeRow(name: "batch failure (internalError)", steps: [.batchFailed(ck(.internalError, nil))], expected: .unconfirmed),
        // #299: refused before it ran (the live database's own check refuses
        // this way): definite, so the prompt stays on the Mac and nothing is
        // deleted.
        OutcomeRow(name: "batch failure (invalidArguments)", steps: [.batchFailed(ck(.invalidArguments, nil))],
                   expected: .refused("invalidArguments (12)")),
        OutcomeRow(name: "saved + batch failure (internalError)", steps: [.saved(0), .batchFailed(ck(.internalError, nil))],
                   expected: .unconfirmed),
        // #454: a saved record is never said to be unsaved, whatever the batch.
        OutcomeRow(name: "saved + batch failure (quotaExceeded)", steps: [.saved(0), .batchFailed(ck(.quotaExceeded, nil))],
                   expected: .unconfirmed),
        OutcomeRow(name: "batch failure from another domain", steps: [.batchFailed(NSError(domain: "x", code: 1))],
                   expected: .unconfirmed),
    ]

    @Test(arguments: writeRows)
    func aWriteHonoursTheRecordsOwnResult(_ row: OutcomeRow) {
        let prompt = TestPrompt()
        let log = RecordPathLog()
        Self.writer(ScriptedApprovalDatabase(ModifyOperationScript(row.steps)), log).write(prompt) { log.note($0) }
        #expect(log.all == [row.expected])
        #expect(log.audits == ["prompt=\(prompt.promptID.hex) record.write.\(ApprovalRecordAudit.code(row.expected))"])
    }

    // MARK: - Retraction (#308: the prompt's two records, by name)

    /// The prompt's record and its decision record, both named from the
    /// prompt ID alone, in the zone, in one operation that is not atomic and
    /// saves nothing; the live check admits it. A record that is already
    /// gone counts as deleted.
    @Test func aRetractionNamesThePromptAndItsDecisionRecord() throws {
        let prompt = TestPrompt()
        let database = ScriptedApprovalDatabase(ModifyOperationScript([
            .deleted(0), .deleteFailed(1, Self.ck(.unknownItem, nil)), .batchSucceeded]))
        let log = RecordPathLog()
        Self.writer(database, log).retract(prompt.promptID) { log.note($0) }
        #expect(database.submitted.count == 1, "one operation")
        let operation = try #require(database.submitted.first)
        #expect(operation.recordsToSave?.isEmpty ?? true)
        #expect(operation.recordIDsToDelete == [ApprovalRecordWriter.promptRecordID(prompt.promptID),
                                                CKRecord.ID(recordName: prompt.promptID.hex + "-decision",
                                                            zoneID: ApprovalRecordWriter.zoneID)])
        #expect(!operation.isAtomic, "each record is deleted on its own result")
        #expect(ApprovalRecordGuard.admits(operation), "the live check admits it")
        #expect(log.all == [.confirmed])
        #expect(log.audits == ["prompt=\(prompt.promptID.hex) record.retract.confirmed"])
    }

    /// The save stays atomic; so does the pairing record's deletion, of one
    /// record.
    @Test func onlyTheRetractionIsNotAtomic() throws {
        let database = ScriptedApprovalDatabase()
        Self.writer(database, RecordPathLog()).write(TestPrompt()) { _ in }
        #expect(try #require(database.submitted.first).isAtomic)
        #expect(ApprovalRecordWriter.makeOperation(saving: [], deleting: [CloudKitPairingRecords.recordID(String(repeating: "ab", count: 32))]) { _ in }
            .isAtomic)
    }

    static let retractRows: [OutcomeRow] = [
        OutcomeRow(name: "both deleted + batch success", steps: [.deleted(0), .deleted(1), .batchSucceeded], expected: .confirmed),
        OutcomeRow(name: "the prompt deleted, its decision record already gone + batch success",
                   steps: [.deleted(0), .deleteFailed(1, ck(.unknownItem, nil)), .batchSucceeded], expected: .confirmed),
        OutcomeRow(name: "both already gone + batch success",
                   steps: [.deleteFailed(0, ck(.unknownItem, nil)), .deleteFailed(1, ck(.unknownItem, nil)), .batchSucceeded],
                   expected: .confirmed),
        // CloudKit's Result overlay reads a batch partial failure as success
        // (issue #139), so each record's own result decides.
        OutcomeRow(name: "the prompt deleted, its decision record already gone + batch partial failure",
                   steps: [.deleted(0), .deleteFailed(1, ck(.unknownItem, nil)), .batchFailed(ck(.partialFailure, nil))],
                   expected: .confirmed),
        OutcomeRow(name: "the prompt's deletion refused (quotaExceeded) + batch success",
                   steps: [.deleteFailed(0, ck(.quotaExceeded, nil)), .deleteFailed(1, ck(.unknownItem, nil)), .batchSucceeded],
                   expected: .refused("quotaExceeded (25)")),
        OutcomeRow(name: "the decision record's deletion refused (quotaExceeded) + batch success",
                   steps: [.deleted(0), .deleteFailed(1, ck(.quotaExceeded, nil)), .batchSucceeded], expected: .refused("quotaExceeded (25)")),
        OutcomeRow(name: "one record unreported + batch success", steps: [.deleted(0), .batchSucceeded], expected: .unconfirmed),
        OutcomeRow(name: "no per-record result + batch success", steps: [.batchSucceeded], expected: .unconfirmed),
        OutcomeRow(name: "batch failure (serverResponseLost)", steps: [.batchFailed(ck(.serverResponseLost, nil))],
                   expected: .unconfirmed),
        OutcomeRow(name: "batch failure (invalidArguments)", steps: [.batchFailed(ck(.invalidArguments, nil))],
                   expected: .refused("invalidArguments (12)")),
        // #312: each record on its own — once both records reported deleted
        // or already gone, the deletion is confirmed whatever the batch said.
        OutcomeRow(name: "both deleted + batch failure (serverResponseLost)",
                   steps: [.deleted(0), .deleted(1), .batchFailed(ck(.serverResponseLost, nil))], expected: .confirmed),
        OutcomeRow(name: "the prompt deleted, its decision record already gone + batch failure (networkFailure)",
                   steps: [.deleted(0), .deleteFailed(1, ck(.unknownItem, nil)), .batchFailed(ck(.networkFailure, nil))],
                   expected: .confirmed),
        OutcomeRow(name: "both deleted + batch failure (internalError)",
                   steps: [.deleted(0), .deleted(1), .batchFailed(ck(.internalError, nil))], expected: .confirmed),
        OutcomeRow(name: "the prompt's deletion refused + batch failure (internalError)",
                   steps: [.deleteFailed(0, ck(.quotaExceeded, nil)), .deleted(1), .batchFailed(ck(.internalError, nil))],
                   // AMENDED (#454, deliberate): the batch leaves it open.
                   expected: .unconfirmed),
        OutcomeRow(name: "one record unreported + batch failure (serverResponseLost)",
                   steps: [.deleted(0), .batchFailed(ck(.serverResponseLost, nil))], expected: .unconfirmed),
        // #454: some records reported, not all: open whatever the batch said.
        OutcomeRow(name: "one record unreported + batch failure (quotaExceeded)",
                   steps: [.deleted(0), .batchFailed(ck(.quotaExceeded, nil))], expected: .unconfirmed),
    ]

    @Test(arguments: retractRows)
    func aRetractionHonoursTheRecordsOwnResult(_ row: OutcomeRow) {
        let log = RecordPathLog()
        let id = TestPrompt().promptID
        Self.writer(ScriptedApprovalDatabase(ModifyOperationScript(row.steps)), log).retract(id) { log.note($0) }
        #expect(log.all == [row.expected])
        #expect(log.audits == ["prompt=\(id.hex) record.retract.\(ApprovalRecordAudit.code(row.expected))"], "audited by its code")
    }

    // MARK: - The decision fetch (#308)

    static let first = PromptID(high: 0x0a, low: 1)!
    static let second = PromptID(high: 0x0b, low: 1)!

    static func decisionID(_ id: PromptID) -> CKRecord.ID {
        CKRecord.ID(recordName: id.hex + "-decision", zoneID: CKRecordZone.ID(zoneName: ApprovalWire.zoneName,
                                                                              ownerName: CKCurrentUserDefaultName))
    }

    /// One fetch of exactly the decision records asked for, by ID — each
    /// once, in prompt order, in this account's approvals zone — then the
    /// stop record by its one ID, once; every field, and the pairing fetch's
    /// configuration; the live check admits it.
    @Test func theDecisionFetchAsksForTheDecisionRecordsByID() throws {
        let operation = ApprovalRecordWriter.makeDecisionFetchOperation(promptIDs: [Self.second, Self.first, Self.second]) { _ in }
        #expect(operation.recordIDs == [Self.decisionID(Self.first), Self.decisionID(Self.second), CloudKitReplyRecords.stopRecordID])
        #expect(operation.desiredKeys == nil, "every field: the strict reading needs them all")
        #expect(operation.configuration.qualityOfService == .userInitiated)
        #expect(!operation.configuration.isLongLived)
        #expect(operation.configuration.timeoutIntervalForRequest == LidGuardTuning.requestTimeout)
        #expect(operation.configuration.timeoutIntervalForResource == LidGuardTuning.requestTimeout)
        #expect(ApprovalRecordGuard.admits(operation))
    }

    /// Plays CloudKit's part on the real fetch of `ids`; the round it came
    /// to, once.
    static func round(_ ids: [PromptID], _ steps: [DecisionFetchScript.Step]) -> [DecisionRound] {
        let rounds = ApprovalsInbox<DecisionRound>()
        let operation = ApprovalRecordWriter.makeDecisionFetchOperation(promptIDs: ids) { rounds.put($0) }
        DecisionFetchScript(steps).run(on: operation)
        return rounds.all
    }

    static let answer = DecisionRecordReaderTests.phoneRecord(name: first.hex + "-decision", promptID: first.hex as NSString)
    static func partial(_ inner: NSError) -> NSError {
        NSError(domain: CKErrorDomain, code: CKError.Code.partialFailure.rawValue,
                userInfo: [CKPartialErrorsByItemIDKey: [decisionID(first): inner]])
    }

    struct RoundRow: CustomTestStringConvertible, Sendable {
        let name: String
        let steps: [DecisionFetchScript.Step]
        let reading: DecisionFetchReading
        var retryAfter: Double? = nil
        var testDescription: String { name }
    }

    static let roundRows: [RoundRow] = [
        RoundRow(name: "the record + batch success", steps: [.record(0, answer), .batchSucceeded], reading: .answered(answer)),
        RoundRow(name: "the record + batch failure: its own result first",
                 steps: [.record(0, answer), .batchFailed(DecisionFetchScript.ck(.networkFailure))], reading: .answered(answer)),
        RoundRow(name: "unknownItem + batch success", steps: [.failed(0, DecisionFetchScript.ck(.unknownItem)), .batchSucceeded],
                 reading: .unanswered),
        RoundRow(name: "unknownItem as the one item of a partial failure",
                 steps: [.failed(0, partial(DecisionFetchScript.ck(.unknownItem))), .batchSucceeded], reading: .unanswered),
        RoundRow(name: "another error of its own + batch success",
                 steps: [.failed(0, DecisionFetchScript.ck(.networkFailure)), .batchSucceeded], reading: .unreached),
        RoundRow(name: "another error of its own + batch invalidArguments",
                 steps: [.failed(0, DecisionFetchScript.ck(.quotaExceeded)), .batchFailed(DecisionFetchScript.ck(.invalidArguments))],
                 reading: .unreached),
        RoundRow(name: "no result + batch invalidArguments (the live check's refusal)",
                 steps: [.batchFailed(DecisionFetchScript.ck(.invalidArguments))], reading: .refused),
        RoundRow(name: "no result + batch networkFailure", steps: [.batchFailed(DecisionFetchScript.ck(.networkFailure))],
                 reading: .unreached),
        RoundRow(name: "no result + batch success", steps: [.batchSucceeded], reading: .unreached),
        RoundRow(name: "no result + batch partial failure", steps: [.batchFailed(partial(DecisionFetchScript.ck(.unknownItem)))],
                 reading: .unreached),
        RoundRow(name: "no result + batch requestRateLimited, retry after 10",
                 steps: [.batchFailed(DecisionFetchScript.ck(.requestRateLimited, retryAfter: 10))], reading: .unreached, retryAfter: 10),
        RoundRow(name: "serviceUnavailable after 30 on the record, 5 on the batch: the longest",
                 steps: [.failed(0, DecisionFetchScript.ck(.serviceUnavailable, retryAfter: 30)),
                         .batchFailed(DecisionFetchScript.ck(.requestRateLimited, retryAfter: 5))], reading: .unreached, retryAfter: 30),
    ]

    /// The reading, row by row: each record's own result first; the live
    /// check's refusal is the one definite batch reading.
    @Test(arguments: roundRows)
    func aRoundReadsEachRecordsOwnResultFirst(_ row: RoundRow) throws {
        let rounds = Self.round([Self.first], row.steps)
        #expect(rounds.count == 1, "the completion runs once")
        let round = try #require(rounds.first)
        #expect(round.asked == [Self.first])
        #expect(round.readings == [Self.first: row.reading])
        #expect(round.retryAfter == row.retryAfter)
    }

    /// Several prompts: each its own reading; an ID's first result is its
    /// own; the batch result called twice is heard once.
    @Test func eachPromptTakesItsOwnFirstResultOnce() throws {
        let other = DecisionRecordReaderTests.phoneRecord(name: Self.first.hex + "-decision", promptID: Self.first.hex as NSString)
        let rounds = Self.round([Self.second, Self.first], [
            .record(0, Self.answer), .record(0, other), .failed(1, DecisionFetchScript.ck(.unknownItem)), .batchSucceeded,
            .batchFailed(DecisionFetchScript.ck(.invalidArguments))])
        #expect(rounds.count == 1, "the batch result is heard once")
        let round = try #require(rounds.first)
        #expect(round.asked == [Self.first, Self.second])
        #expect(round.readings == [Self.first: .answered(Self.answer), Self.second: .unanswered])
    }

    /// With no database (a build with no iCloud entitlement) nothing is
    /// submitted and the round reads refused for every prompt.
    @Test func noDatabaseSubmitsNoFetchAndReadsRefused() throws {
        let rounds = ApprovalsInbox<DecisionRound>()
        let writer = ApprovalRecordWriter(database: { nil }, audit: { _ in })
        writer.fetchDecisions(of: [Self.first, Self.second]) { rounds.put($0) }
        let round = try #require(rounds.all.first)
        #expect(rounds.all.count == 1)
        #expect(round.readings == [Self.first: .refused, Self.second: .refused] && round.retryAfter == nil)
        let database = ScriptedApprovalDatabase()
        ApprovalRecordWriter(database: { database }, audit: { _ in }).fetchDecisions(of: [Self.first]) { rounds.put($0) }
        #expect(database.fetched.count == 1 && database.submitted.isEmpty, "control: with a database, one fetch")
    }

    // MARK: - The database, asked for once (#299)

    /// Built, the writer asks for nothing; its first write asks for the
    /// database, and every later write and retraction reuses the answer.
    @Test func theDatabaseIsAskedForOnceOnTheFirstWrite() throws {
        let asks = ApprovalsInbox<Void>()
        let database = ScriptedApprovalDatabase()
        let writer = ApprovalRecordWriter(database: {
            asks.put(())
            return database
        }, audit: { _ in })
        #expect(asks.all.isEmpty, "construction asks for nothing")
        writer.write(TestPrompt()) { _ in }
        #expect(asks.all.count == 1)
        writer.write(TestPrompt()) { _ in }
        writer.retract(TestPrompt().promptID) { _ in }
        #expect(asks.all.count == 1, "asked once")
        #expect(database.submitted.count == 3)
    }

    /// With no database (a build with no iCloud entitlement), a write and a
    /// retraction are refused with their closed code before anything is
    /// submitted; an unfit prompt is still rejected first, asking nothing.
    @Test func noDatabaseRefusesBeforeAnythingIsSubmitted() throws {
        let asks = ApprovalsInbox<Void>()
        let log = RecordPathLog()
        let writer = ApprovalRecordWriter(database: {
            asks.put(())
            return nil
        }, audit: { log.audit($0) })
        var unfit = TestPrompt()
        unfit.toolName = ""
        writer.write(unfit) { log.note($0) }
        #expect(asks.all.isEmpty, "an unfit prompt asks for no database")
        let prompt = TestPrompt()
        writer.write(prompt) { log.note($0) }
        writer.retract(prompt.promptID) { log.note($0) }
        #expect(asks.all.count == 1, "asked once, and the answer kept")
        let refused = ApprovalRecordOutcome.refused("missingEntitlement (8)")
        #expect(ApprovalRecordWriter.noDatabase == refused)
        #expect(log.all == [.rejected, refused, refused])
        #expect(log.audits == ["prompt=\(prompt.promptID.hex) record.write.rejected",
                               "prompt=\(prompt.promptID.hex) record.write.refused missingEntitlement (8)",
                               "prompt=\(prompt.promptID.hex) record.retract.refused missingEntitlement (8)"])
    }

    // MARK: - The audit trail

    /// Closed codes and the random prompt ID: never the tool, the preview,
    /// the project or an error's own text.
    @Test func theAuditTrailCarriesNoPromptText() {
        var prompt = TestPrompt()
        prompt.toolName = "Bash"
        prompt.inputPreview = #"{"command":"echo secret-preview-text"}"#
        prompt.projectLabel = "secret-project-label"
        let log = RecordPathLog()
        let refusal = NSError(domain: CKErrorDomain, code: CKError.Code.quotaExceeded.rawValue,
                              userInfo: [NSLocalizedDescriptionKey: "secret-error-text"])
        for steps in Self.writeRows.map(\.steps) + [[.saveFailed(0, refusal), .batchSucceeded]] {
            Self.writer(ScriptedApprovalDatabase(ModifyOperationScript(steps)), log).write(prompt) { _ in }
        }
        #expect(log.audits.count == Self.writeRows.count + 1)
        for line in log.audits {
            for secret in ["Bash", "secret-preview-text", "secret-project-label", "secret-error-text", "echo"] {
                #expect(!line.contains(secret), "'\(line)' carries prompt or error text")
            }
            #expect(line.hasPrefix("prompt=\(prompt.promptID.hex) record.write."))
        }
    }
}

/// #312: the remembered prompts on their own — what a stored value names,
/// failing closed, and the launch pass over a played database: one deletion
/// of the two records of each remembered prompt, by its ID, in prompt
/// order, saving, fetching and listing nothing; a prompt forgotten only on a
/// confirmed deletion sent two minutes or more after its end. The wall clock
/// is the test's. Nothing reaches iCloud or the defaults.
struct RememberedPromptListTests {
    static let now = 1_800_000_000
    static let clock: @Sendable () -> Date = { Date(timeIntervalSince1970: TimeInterval(RememberedPromptListTests.now)) }
    static let a = PromptID(high: 0xA0, low: 1)!
    static let b = PromptID(high: 0xB0, low: 2)!

    static func names(_ id: PromptID) -> [String] { [id.hex, id.hex + "-decision"] }

    /// A list over `stored`, its writes collected.
    static func list(_ stored: Any?, _ writes: ApprovalsInbox<[String: Int]>) -> RememberedPromptList {
        RememberedPromptList(stored, now: clock, write: { writes.put($0) })
    }

    // MARK: - The launch pass

    /// One passed, one not: exactly two deletions, each of a prompt's two
    /// names, in prompt order, each on its own result; nothing saved or
    /// fetched; the passed one forgotten, the other kept.
    @Test func theLaunchPassDeletesEachRememberedPromptOnce() throws {
        let writes = ApprovalsInbox<[String: Int]>()
        let list = Self.list([Self.a.hex: Self.now - 600, Self.b.hex: Self.now + 1_800], writes)
        let database = ScriptedApprovalDatabase(deletions: ModifyOperationScript(RoutedIntake.deleted))
        let asks = ApprovalsInbox<Void>()
        list.withdrawAll(database: { asks.put(()); return database }, audit: { _ in })
        #expect(Self.a.hex < Self.b.hex, "vacuity: the order the rows state")
        #expect(database.submitted.map { ($0.recordIDsToDelete ?? []).map(\.recordName) } == [Self.names(Self.a), Self.names(Self.b)])
        #expect(database.submitted.allSatisfy { !$0.isAtomic && ($0.recordsToSave ?? []).isEmpty }, "nothing saved")
        #expect(database.fetched.isEmpty, "nothing fetched")
        #expect(asks.all.count == 1, "the database asked for once")
        #expect(list.ends == [Self.b: Self.now + 1_800], "the passed prompt forgotten, the other kept")
        #expect(writes.all == [[Self.b.hex: Self.now + 1_800]])
    }

    /// A relaunch: an armed run forwards a prompt; the value it last wrote
    /// is read by a new list, whose launch pass deletes exactly that
    /// prompt's two names.
    @MainActor
    @Test func aRelaunchDeletesWhatTheLastRunRemembered() throws {
        let armed = try ArmedApprovals()
        let (id, _) = try armed.forward()
        armed.world.controller.setEnabled(false)
        armed.settled()
        let stored: [String: Int] = try #require(armed.listWrites.all.last)
        #expect(stored.keys.sorted() == [id.hex], "vacuity: the run remembered its prompt")
        let database = ScriptedApprovalDatabase(deletions: ModifyOperationScript(RoutedIntake.deleted))
        RememberedPromptList(stored, write: { _ in }).withdrawAll(database: { database }, audit: { _ in })
        #expect(database.submitted.map { ($0.recordIDsToDelete ?? []).map(\.recordName) } == [Self.names(id)])
    }

    /// A build with no iCloud entitlement: the database is asked for once,
    /// nothing is submitted, each prompt is kept and its retraction logged
    /// as refused by its code.
    @Test func noDatabaseKeepsEveryPrompt() {
        let writes = ApprovalsInbox<[String: Int]>()
        let list = Self.list([Self.a.hex: Self.now - 600, Self.b.hex: Self.now - 600], writes)
        let asks = ApprovalsInbox<Void>()
        let lines = ApprovalsInbox<String>()
        list.withdrawAll(database: { asks.put(()); return nil }, audit: { lines.put($0.code) })
        #expect(asks.all.count == 1)
        #expect(list.ends.count == 2 && writes.all.isEmpty, "both kept")
        #expect(lines.all == [Self.a, Self.b].map { ApprovalRecordAudit.prompt($0, .retract, ApprovalRecordWriter.noDatabase).code })
        #expect(lines.all.first == "prompt=\(Self.a.hex) record.retract.refused missingEntitlement (8)")
    }

    /// Nothing remembered — absent, or empty: the database is never asked
    /// for, and nothing is written.
    @Test(arguments: [nil, [String: Int]()] as [[String: Int]?])
    func nothingRememberedAsksForNoDatabase(_ stored: [String: Int]?) {
        let writes = ApprovalsInbox<[String: Int]>()
        let asks = ApprovalsInbox<Void>()
        Self.list(stored, writes).withdrawAll(database: { asks.put(()); return nil }, audit: { _ in })
        #expect(asks.all.isEmpty, "never asked for")
        #expect(writes.all.isEmpty, "nothing written")
    }

    struct JunkRow: Sendable, CustomTestStringConvertible {
        let name: String
        let stored: @Sendable () -> Any
        var testDescription: String { name }
    }

    /// Six shapes of a stored value that names no prompt.
    static let junkRows: [JunkRow] = [
        JunkRow(name: "an array", stored: { [valid.hex] }),
        JunkRow(name: "text", stored: { valid.hex }),
        JunkRow(name: "a number", stored: { NSNumber(value: 5) }),
        JunkRow(name: "more than the capacity", stored: {
            Dictionary(uniqueKeysWithValues: (0...RememberedPromptList.capacity).map { (PromptID(high: 0xE0, low: UInt64($0 + 1))!.hex, 1) })
        }),
        JunkRow(name: "names that name no prompt", stored: {
            [valid.hex.uppercased(): 1, valid.hex + "-decision": 1, String(repeating: "ab", count: 32): 1]
        }),
        JunkRow(name: "a value that names no end", stored: { [valid.hex: "5"] }),
    ]

    /// A stored value that names no prompt asks for no database: it is
    /// written back once, as an empty value, and nothing is sent or logged.
    @Test(arguments: junkRows)
    func aValueThatNamesNothingAsksForNoDatabase(_ row: JunkRow) {
        #expect(RememberedPromptList.reading(row.stored(), now: Self.now) == ([:], false), "vacuity: it names nothing")
        let writes = ApprovalsInbox<[String: Int]>()
        let asks = ApprovalsInbox<Void>()
        let lines = ApprovalsInbox<String>()
        Self.list(row.stored(), writes).withdrawAll(database: { asks.put(()); return nil }, audit: { lines.put($0.code) })
        #expect(asks.all.isEmpty, "never asked for")
        #expect(writes.all == [[:]], "written back once, empty")
        #expect(lines.all.isEmpty, "nothing logged")
    }

    struct GraceRow: Sendable, CustomTestStringConvertible {
        /// The prompt's end, in seconds after the launch pass's clock.
        let end: Int
        let forgotten: Bool
        var testDescription: String { "an end \(end) s from now, \(forgotten ? "forgotten" : "kept")" }
    }

    static let graceRows: [GraceRow] = [
        GraceRow(end: -600, forgotten: true), GraceRow(end: -121, forgotten: true), GraceRow(end: -120, forgotten: true),
        GraceRow(end: -119, forgotten: false), GraceRow(end: -1, forgotten: false), GraceRow(end: 0, forgotten: false),
        GraceRow(end: 1_800, forgotten: false),
    ]

    /// The launch pass's two-minute rule: a prompt whose deletion is
    /// confirmed is forgotten only when that deletion was sent two minutes
    /// or more after the prompt's end; one sent sooner is kept for the next
    /// launch, and nothing is written for it.
    @Test(arguments: graceRows)
    func aConfirmedLaunchDeletionForgetsOnlyTwoMinutesAfterTheEnd(_ row: GraceRow) {
        #expect(RememberedPromptList.graceSeconds == 120, "vacuity: the rule's two minutes")
        let end: Int = Self.now + row.end
        let writes = ApprovalsInbox<[String: Int]>()
        let list = Self.list([Self.a.hex: end], writes)
        let database = ScriptedApprovalDatabase(deletions: ModifyOperationScript(RoutedIntake.deleted))
        list.withdrawAll(database: { database }, audit: { _ in })
        #expect(database.submitted.map { ($0.recordIDsToDelete ?? []).map(\.recordName) } == [Self.names(Self.a)],
                "one deletion of the prompt's two records, confirmed")
        let ends: [PromptID: Int] = row.forgotten ? [:] : [Self.a: end]
        let written: [[String: Int]] = row.forgotten ? [[:]] : []
        #expect(list.ends == ends, "forgotten two minutes after its end, kept for the next launch before")
        #expect(writes.all == written, "written only when forgotten")
    }

    /// A launch deletion refused or not confirmed: the prompt is kept, and
    /// nothing more is sent this run.
    @Test(arguments: [RoutedIntake.deletionRefused, RoutedIntake.deletionTimedOut])
    func aFailedLaunchDeletionKeepsThePrompt(_ answer: [ModifyOperationScript.Step]) {
        let writes = ApprovalsInbox<[String: Int]>()
        let list = Self.list([Self.a.hex: Self.now - 600], writes)
        let database = ScriptedApprovalDatabase(deletions: ModifyOperationScript(answer))
        list.withdrawAll(database: { database }, audit: { _ in })
        #expect(database.submitted.count == 1)
        #expect(list.ends == [Self.a: Self.now - 600] && writes.all.isEmpty, "kept")
    }

    /// A database that answers inside `submit`: no deadlock, and every
    /// outcome lands.
    @Test func anAnswerInsideSubmitLandsForEveryPrompt() {
        let writes = ApprovalsInbox<[String: Int]>()
        let ids: [PromptID] = (1...3).map { PromptID(high: 0xC0, low: UInt64($0))! }
        let list = Self.list(Dictionary(uniqueKeysWithValues: ids.map { ($0.hex, Self.now - 600) }), writes)
        let database = ScriptedApprovalDatabase(deletions: ModifyOperationScript(RoutedIntake.deleted))
        list.withdrawAll(database: { database }, audit: { _ in })
        #expect(database.submitted.count == 3)
        #expect(list.ends.isEmpty && writes.all.last == [:], "every outcome landed")
    }

    // MARK: - What a stored value names (fail closed)

    struct ReadingRow: Sendable, CustomTestStringConvertible {
        let name: String
        let stored: @Sendable () -> Any
        let ends: [PromptID: Int]
        /// The stored value is exactly what it names, so it is never
        /// written back.
        var exact = false
        var testDescription: String { name }
    }

    static let valid = PromptID(high: 0xD0, low: 9)!
    static let readingRows: [ReadingRow] = [
        ReadingRow(name: "an array", stored: { [valid.hex] }, ends: [:]),
        ReadingRow(name: "text", stored: { valid.hex }, ends: [:]),
        ReadingRow(name: "data", stored: { Data([1, 2]) }, ends: [:]),
        ReadingRow(name: "a number", stored: { NSNumber(value: 5) }, ends: [:]),
        ReadingRow(name: "more than the capacity", stored: {
            Dictionary(uniqueKeysWithValues: (0...RememberedPromptList.capacity).map { (PromptID(high: 0xE0, low: UInt64($0 + 1))!.hex, 1) })
        }, ends: [:]),
        ReadingRow(name: "31 digits", stored: { [String(valid.hex.dropLast()): 1, valid.hex: 5] }, ends: [valid: 5]),
        ReadingRow(name: "33 digits", stored: { [valid.hex + "0": 1, valid.hex: 5] }, ends: [valid: 5]),
        ReadingRow(name: "uppercase", stored: { [valid.hex.uppercased(): 1, valid.hex: 5] }, ends: [valid: 5]),
        ReadingRow(name: "all zero", stored: { [String(repeating: "0", count: 32): 1, valid.hex: 5] }, ends: [valid: 5]),
        ReadingRow(name: "a 64-digit pairing name", stored: { [String(repeating: "ab", count: 32): 1, valid.hex: 5] }, ends: [valid: 5]),
        ReadingRow(name: "a decision record's name", stored: { [valid.hex + "-decision": 1, valid.hex: 5] }, ends: [valid: 5]),
        ReadingRow(name: "not hex", stored: { [String(repeating: "g", count: 32): 1, valid.hex: 5] }, ends: [valid: 5]),
        ReadingRow(name: "a value in text", stored: { [valid.hex: "5"] }, ends: [:]),
        ReadingRow(name: "a fraction", stored: { [valid.hex: NSNumber(value: 5.5)] }, ends: [:]),
        ReadingRow(name: "an array value", stored: { [valid.hex: [5]] }, ends: [:]),
        ReadingRow(name: "a date", stored: { [valid.hex: Date(timeIntervalSince1970: 5)] }, ends: [:]),
        // As a property list hands them back, a Bool reads as 1 (long
        // passed) and a whole Double as that whole number.
        ReadingRow(name: "a Bool", stored: { [valid.hex: NSNumber(value: true)] }, ends: [valid: 1], exact: true),
        ReadingRow(name: "a whole Double", stored: { [valid.hex: NSNumber(value: 5.0)] }, ends: [valid: 5], exact: true),
        ReadingRow(name: "an end more than an hour ahead", stored: { [valid.hex: now + ApprovalWire.maxPromptTimeToLiveSeconds + 1] },
                   ends: [valid: 0]),
    ]

    /// Each row names what it states, and nothing else; the launch pass
    /// writes the stored value back as exactly what it names, before any
    /// outcome arrives, whenever it held anything else.
    @Test(arguments: readingRows)
    func aDamagedValueNamesOnlyWhatItHolds(_ row: ReadingRow) {
        let reading = RememberedPromptList.reading(row.stored(), now: Self.now)
        #expect(reading.ends == row.ends)
        #expect(reading.isExact == row.exact, "whether the stored value held anything else")
        let writes = ApprovalsInbox<[String: Int]>()
        let list = Self.list(row.stored(), writes)
        list.withdrawAll(database: { ScriptedApprovalDatabase() }, audit: { _ in })
        let named: [String: Int] = Dictionary(uniqueKeysWithValues: row.ends.map { ($0.key.hex, $0.value) })
        #expect(writes.all == (row.exact ? [] : [named]), "written back as named")
    }

    /// A clean value — absent, empty, at most the capacity of whole numbers
    /// under prompt IDs, an end up to an hour ahead — names itself and is
    /// never written back.
    @Test func aCleanValueIsNeverWrittenBack() {
        let full: [String: Int] = Dictionary(uniqueKeysWithValues: (1...RememberedPromptList.capacity).map {
            (PromptID(high: 0xE0, low: UInt64($0))!.hex, Self.now)
        })
        let clean: [[String: Int]] = [[:], [Self.valid.hex: Self.now + ApprovalWire.maxPromptTimeToLiveSeconds], full]
        #expect(RememberedPromptList.reading(nil, now: Self.now) == ([:], true))
        for value in clean {
            let reading = RememberedPromptList.reading(value, now: Self.now)
            #expect(reading.isExact && reading.ends.count == value.count)
            let writes = ApprovalsInbox<[String: Int]>()
            Self.list(value, writes).withdrawAll(database: { ScriptedApprovalDatabase() }, audit: { _ in })
            #expect(writes.all.isEmpty, "never written back")
        }
    }

    /// Remembering and forgetting: a known prompt keeps its end; a new one
    /// is refused while the list is full, with nothing written; a forgotten
    /// one is written out; forgetting an unknown one writes nothing.
    @Test func rememberAndForget() {
        let writes = ApprovalsInbox<[String: Int]>()
        let list = Self.list(nil, writes)
        #expect(list.remember(Self.a, until: 10))
        #expect(list.remember(Self.a, until: 20) && list.ends == [Self.a: 10], "a known prompt keeps its end")
        list.forget(Self.b)
        list.forget(Self.a)
        #expect(writes.all == [[Self.a.hex: 10], [:]])
        let full = Self.list(Dictionary(uniqueKeysWithValues: (1...RememberedPromptList.capacity).map {
            (PromptID(high: 0xE0, low: UInt64($0))!.hex, Self.now)
        }), writes)
        #expect(!full.remember(Self.a, until: 10), "full")
        #expect(writes.all.count == 2, "nothing written")
    }
}
