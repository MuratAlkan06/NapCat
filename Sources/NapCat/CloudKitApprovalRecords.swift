import CloudKit
import Foundation
import NapCatWire
import os

// F4 slice S3: the Mac's half of the CloudKit record path. Design:
// design/remote-approvals.md.
//
// SECOND FILE THAT MAY NAME CLOUDKIT (deliberate lint amendment, #146): its
// RECORD vocabulary only — records, record IDs and zones, the modify
// operation and CloudKit's error codes (an exact allow-list). The container,
// the database, the account check and the entitlement probe stay in
// CloudKitMessageSender.swift alone. The operation built here COULD reach
// iCloud if it ran: one run with no database set targets the user's private
// database. So nothing here runs it — no start, no queue, no database `add` —
// it only goes to the database seam, whose one app conformer is the live
// database in the container's file, built behind the entitlement probe and
// checking every operation it is handed (#299; LidGuardStructureTests,
// ApprovalRecordPathStructureTests lock 4).
//
// - The WRITER saves one PromptRequest record per prompt the category gate
//   already forwarded (`GateApprovedPrompt`: the writer never classifies),
//   into the approvals zone, named by the prompt's random 128-bit ID, with
//   every field a person could read stored encrypted, and RETRACTS it: one
//   deletion naming that record and the prompt's decision record, both
//   derived from the prompt ID alone, each on its own result (#308). It
//   also asks for decision records by their IDs, one fetch at a time (#308).
//   Every verdict on an operation honours each record's own result (#139);
//   since #312 a deletion that is not atomic is confirmed once each of its
//   records reported itself deleted or already gone.
// - The READER parses, validates and logs PromptDecision records in a
//   closed vocabulary, and does nothing else. A reading is a claim, never a
//   verdict: since S-PAIR-C2 (#181) the store hands a claim's evidence, with
//   its own copy of the prompt, on to the decision verifier, and only the
//   verifier's result reaches the intake.
// - The RECORD STORE (`CloudKitApprovalRecords`, routed through the revised
//   gate, #145) is the intake's record sink over the writer: it writes the
//   gate's forward answer as it is handed (the tool and the gate's own copy
//   of the preview), keeps its own copy of what it wrote (S-PAIR-C2), and
//   every withdrawal retracts the record and its decision record by name.
//   Since #299 it hands each save's outcome on, and settles it on the
//   seam's queue before the prompt's lifecycle hears it: confirmed, the
//   record was accepted; refused or not fit to write, the prompt is
//   forgotten; not confirmed either way, its record is deleted once. Since
//   #308, on the seam's queue too, it asks for the decision records of the
//   prompts whose saves were confirmed, one round at a time, and reads each
//   answer once. Since #312 each withdrawal holds: one deletion of a prompt
//   at a time, one that is not confirmed sent again three times, and one
//   more deletion two minutes after the prompt's end; a save confirmed
//   after its prompt was withdrawn is not accepted, and deleted once more.
// - The REMEMBERED PROMPTS (#312): the ID and the stated end of each prompt
//   whose record the Mac may have written, kept through one keyed write
//   before the save is submitted, until a deletion sent two minutes or more
//   after that end is confirmed; at launch, the two records of each are
//   deleted once, by their names, and nothing is saved or read.
// - The PAIRING RESPONSE READER (S-PAIR-C1, #168) reads a PairingResponse
//   record strictly, field by field, into its bytes or a closed fault. It
//   holds no key and checks no MAC or proof (the ceremony does, with its
//   nonce), and in this slice only tests hand it a record: no CloudKit
//   operation for the pairing record exists yet.
//
// ARMED AT ONE CHECK (lint-locked): the app builds the record store and its
// writer once, in the toggle's wiring of its one host, which the toggle's
// arming check alone arms (#316), as each prompt opens; a prompt the check
// keeps is not saved, not remembered and not asked about, and the database
// is not asked for for it; and this file names nothing of the verdict API
// (the seam, the intake, the lifecycle, the channel's verdict wire, the
// gate) but the intake's record-sink protocol, once, as the record store's
// own conformance.
// UNPRIVILEGED — no sudo, no PLAN §4 command, no subprocess.

/// A prompt the category gate already FORWARDED, as its record carries it.
/// The writer takes it as it is and never classifies anything: only the
/// gate's own forward answer conforms (`ForwardedPrompt`, built by the
/// record store alone; lint-locked).
protocol GateApprovedPrompt: Sendable {
    var promptID: PromptID { get }
    /// The Claude Code tool name, exactly as the gate classified it.
    var toolName: String { get }
    /// The gate's own copy of the tool's arguments
    /// (`ApprovalGate.forwardedPreview`: no description, never the relayed
    /// text).
    var inputPreview: String { get }
    /// The originating project's label.
    var projectLabel: String { get }
    var createdAt: Date { get }
    /// `createdAt` plus what is left of the prompt's lifecycle window, at
    /// most the wire's longest.
    var expiresAt: Date { get }
}

/// THE seam over CloudKit I/O for the record path: run this operation
/// against the owner's private database. It is the only thing that runs an
/// operation built here: this file never starts or runs one itself, on a
/// receiver or on `self`, never queues one and never adds one to a database;
/// and its ONE app conformer is the live database
/// `CloudKitMessageSender.makeLiveApprovalsDatabase()` builds (#299: the
/// container's own file, behind the entitlement probe), which runs only a
/// prompt record's create-only save, a prompt's retraction and (#308) a
/// fetch of decision records by their IDs (its own check,
/// `ApprovalRecordGuard`) and is asked for only by the writer (both
/// lint-locked).
protocol ApprovalRecordDatabase: AnyObject, Sendable {
    func submit(_ operation: CKFetchRecordsOperation)
    func submit(_ operation: CKModifyRecordsOperation)
}

/// What one record operation came to.
enum ApprovalRecordOutcome: Equatable, Sendable {
    /// Every record reported done (saved; deleted or already gone) and the
    /// batch agreed; or (#312) a deletion that is not atomic, every record
    /// of which reported itself deleted or already gone.
    case confirmed
    /// A record's own failure, whatever its code, or a definitive batch
    /// refusal: nothing was committed. Carries the closed diagnostic code
    /// (`quotaExceeded (25)`), never the error's own text.
    case refused(String)
    /// It may or may not have landed: a batch timeout or lost response, a
    /// batch success with no per-record result, or a batch error the
    /// definitive table does not list.
    case unconfirmed
    /// The prompt was not fit to write; nothing was submitted.
    case rejected
}

/// Which record operation an audit line is about.
enum ApprovalRecordAction: String, Sendable {
    case write
    case retract
}

/// Writes and retracts PromptRequest records through the database seam.
final class ApprovalRecordWriter: Sendable {
    private let database: @Sendable () -> (any ApprovalRecordDatabase)?
    private let audit: @Sendable (ApprovalRecordAudit) -> Void
    /// Whether the database was asked for yet, and what it gave.
    private let resolution = OSAllocatedUnfairLock<(asked: Bool, live: (any ApprovalRecordDatabase)?)>(initialState: (false, nil))

    /// `database` is asked once, on the first write or retraction
    /// (construction does no I/O); nil — a build with no iCloud entitlement —
    /// refuses every write and retraction before anything is submitted
    /// (`noDatabase`).
    init(database: @escaping @Sendable () -> (any ApprovalRecordDatabase)?,
         audit: @escaping @Sendable (ApprovalRecordAudit) -> Void = ApprovalRecordLog.record) {
        self.database = database
        self.audit = audit
    }

    /// What a write or a retraction comes to with no database: refused,
    /// with CloudKit's own code for a build with no iCloud entitlement.
    static let noDatabase = ApprovalRecordOutcome.refused(CloudKitMessageSender.diagnosticCode(CKError(.missingEntitlement)))

    /// Saves the prompt's record. An unfit prompt (`makePromptRecord`) is
    /// rejected, and with no database the save is refused, before anything
    /// is submitted.
    func write(_ prompt: some GateApprovedPrompt, completion: @escaping @Sendable (ApprovalRecordOutcome) -> Void) {
        let id = prompt.promptID
        guard let record = Self.makePromptRecord(prompt) else {
            audit(.prompt(id, .write, .rejected))
            completion(.rejected)
            return
        }
        guard let database = resolvedDatabase() else {
            audit(.prompt(id, .write, Self.noDatabase))
            completion(Self.noDatabase)
            return
        }
        let audit = self.audit
        database.submit(Self.makeOperation(saving: [record], deleting: []) { outcome in
            audit(.prompt(id, .write, outcome))
            completion(outcome)
        })
    }

    /// #308: deletes the prompt's record and its decision record, the two
    /// named from the prompt ID alone (`promptRecordID`, `decisionRecordID`)
    /// and nothing else, in one operation that is not atomic: each record is
    /// deleted on its own result, and a record that is already gone counts
    /// as deleted. With no database nothing is submitted, and the
    /// retraction is refused.
    func retract(_ id: PromptID, completion: @escaping @Sendable (ApprovalRecordOutcome) -> Void) {
        guard let database = resolvedDatabase() else {
            audit(.prompt(id, .retract, Self.noDatabase))
            completion(Self.noDatabase)
            return
        }
        let doomed = [Self.promptRecordID(id), Self.decisionRecordID(id)]
        let audit = self.audit
        database.submit(Self.makeOperation(saving: [], deleting: doomed, atomic: false) { outcome in
            audit(.prompt(id, .retract, outcome))
            completion(outcome)
        })
    }

    /// #308: asks for the decision records of `ids` in one fetch by their
    /// IDs (`makeDecisionFetchOperation`), through the database the first
    /// save asked for. `completion` receives the round once, on whatever
    /// queue CloudKit answers on. With no database nothing is submitted and
    /// the round reads refused for every prompt, and the stop unreached.
    func fetchDecisions(of ids: [PromptID], completion: @escaping @Sendable (DecisionRound) -> Void) {
        guard let database = resolvedDatabase() else {
            let refused = ids.reduce(into: [PromptID: DecisionFetchReading]()) { $0[$1] = .refused }
            return completion(DecisionRound(asked: ids, readings: refused, stop: .unreached, retryAfter: nil))
        }
        database.submit(Self.makeDecisionFetchOperation(promptIDs: ids, completion: completion))
    }

    /// Stop remote control: one read of the stop record's presence alone
    /// (`CloudKitReplyRecords.makeStopFetchOperation`), through the database
    /// the first save asked for. `completion` receives it once, on whatever
    /// queue CloudKit answers on. With no database nothing is submitted and
    /// the stop reads unreached, never absent.
    func readStop(completion: @escaping @Sendable (StopPresence) -> Void) {
        guard let database = resolvedDatabase() else { return completion(.unreached) }
        database.submit(CloudKitReplyRecords.makeStopFetchOperation(completion: completion))
    }

    /// Stop remote control, the owner's re-arm at the Mac alone: the stop
    /// record's one deletion (`CloudKitReplyRecords.makeStopDeletionOperation`),
    /// submitted once, through the database the first operation asked for,
    /// and never queued, sent again or remembered. `completion` receives,
    /// once, whether the stop's own result read deleted or already gone.
    /// With no database nothing is submitted and it reads false.
    func deleteStop(completion: @escaping @Sendable (Bool) -> Void) {
        guard let database = resolvedDatabase() else { return completion(false) }
        database.submit(CloudKitReplyRecords.makeStopDeletionOperation(completion: completion))
    }

    /// The database, asked for once (as `CloudKitPairingRecords` asks for
    /// its own): the first write, retraction, fetch, stop read or stop
    /// deletion asks, every later one reuses the answer, nil included.
    private func resolvedDatabase() -> (any ApprovalRecordDatabase)? {
        let ask = database
        return resolution.withLock { state in
            if !state.asked { state = (true, ask()) }
            return state.live
        }
    }

    // MARK: - The record (pure, unit-tested without iCloud)

    /// The dedicated approvals zone of the owner's private database.
    static var zoneID: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: ApprovalWire.zoneName, ownerName: CKCurrentUserDefaultName)
    }

    /// A prompt's record is named by its random 128-bit ID, nothing else.
    static func promptRecordID(_ id: PromptID) -> CKRecord.ID {
        CKRecord.ID(recordName: id.hex, zoneID: zoneID)
    }

    /// #308: a prompt's decision record is named from the prompt's ID alone,
    /// as the phone names it (`ApprovalWire.decisionRecordName`).
    static func decisionRecordID(_ id: PromptID) -> CKRecord.ID {
        CKRecord.ID(recordName: ApprovalWire.decisionRecordName(for: id), zoneID: zoneID)
    }

    /// THE one place a PromptRequest record is built: every
    /// `ApprovalWire.PromptField`, each stored encrypted exactly when the
    /// wire lists it in `encryptedPromptFields`. nil when the prompt is not
    /// fit to write: an empty tool name, or a window that is not a positive
    /// span of at most the wire's longest (#303).
    static func makePromptRecord(_ prompt: some GateApprovedPrompt) -> CKRecord? {
        let window = prompt.expiresAt.timeIntervalSince(prompt.createdAt)
        guard !prompt.toolName.isEmpty, window > 0,
              window <= TimeInterval(ApprovalWire.maxPromptTimeToLiveSeconds) else { return nil }
        let record = CKRecord(recordType: ApprovalWire.RecordType.prompt.rawValue,
                              recordID: promptRecordID(prompt.promptID))
        for field in ApprovalWire.PromptField.allCases {
            let value = promptValue(field, of: prompt)
            if ApprovalWire.encryptedPromptFields.contains(field) {
                record.encryptedValues[field.rawValue] = value
            } else {
                record[field.rawValue] = value
            }
        }
        return record
    }

    /// One field's value. Exhaustive on purpose: a new wire field does not
    /// compile until it has its value.
    static func promptValue(_ field: ApprovalWire.PromptField, of prompt: some GateApprovedPrompt) -> CKRecordValue {
        switch field {
        case .wireVersion: return ApprovalWire.wireVersion as NSNumber
        case .toolName: return prompt.toolName as NSString
        case .inputPreview: return prompt.inputPreview as NSString
        case .projectLabel: return prompt.projectLabel as NSString
        case .createdAt: return prompt.createdAt as NSDate
        case .expiresAt: return prompt.expiresAt as NSDate
        }
    }

    // MARK: - The operation (issue #139: each record's own result counts)

    /// THE record operation, built here so a test can play CloudKit's part
    /// on the real thing (`ModifyOperationScript`). A new record only (never
    /// overwrite one), atomic in the custom zone unless `atomic` is false
    /// (#308: the retraction alone, so each record is deleted on its own
    /// result), the same request/resource ceiling as the alert lane,
    /// user-initiated priority.
    ///
    /// What `completion` receives (`RecordResults.outcome`):
    /// - a record's own failure → `refused(<its code>)`, whatever the batch
    ///   said — except a delete of a record already gone, which is done;
    /// - (#312) not atomic, and every record reported done → `confirmed`,
    ///   whatever the batch said;
    /// - every record reported done and the batch succeeded → `confirmed`;
    /// - the batch succeeded with a record unreported → `unconfirmed`;
    /// - the batch failed and no record failed → `batchOutcome`.
    static func makeOperation(saving records: [CKRecord], deleting doomed: [CKRecord.ID],
                              atomic: Bool = true, completion: @escaping @Sendable (ApprovalRecordOutcome) -> Void)
        -> CKModifyRecordsOperation {
        let operation = CKModifyRecordsOperation(recordsToSave: records, recordIDsToDelete: doomed)
        operation.savePolicy = .ifServerRecordUnchanged
        operation.isAtomic = atomic
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        configuration.isLongLived = false
        configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout
        configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout
        operation.configuration = configuration
        let results = RecordResults(expected: records.count + doomed.count, eachOnItsOwn: !atomic)
        operation.perRecordSaveBlock = { _, result in results.note(result.map { _ in () }, deleting: false) }
        operation.perRecordDeleteBlock = { _, result in results.note(result, deleting: true) }
        operation.modifyRecordsResultBlock = { batch in completion(results.outcome(batch: batch)) }
        return operation
    }

    /// A delete that found nothing: the record is gone, which is the point.
    static func isGone(_ error: any Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == CKErrorDomain && nsError.code == CKError.Code.unknownItem.rawValue
    }

    /// A BATCH failure with no record failure, as the alert lane judges one
    /// (issue #139): a timeout-class transport error underneath →
    /// `unconfirmed`; a code in the alert lane's definitive table →
    /// `refused`; `invalidArguments` → `refused` (#299: a request refused
    /// before it ran, the live database's own check's refusal among them);
    /// anything else → `unconfirmed`. The alert lane's table is unchanged.
    static func batchOutcome(_ error: any Error) -> ApprovalRecordOutcome {
        let nsError = CloudKitMessageSender.recordLevelError(error as NSError)
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlying.domain == NSURLErrorDomain,
           LidGuardPolicy.unconfirmedTransportErrorCodes.contains(underlying.code) {
            return .unconfirmed
        }
        guard nsError.domain == CKErrorDomain, let code = CKError.Code(rawValue: nsError.code),
              code == .invalidArguments || CloudKitMessageSender.definitiveFailureText(code) != nil else {
            return .unconfirmed
        }
        return .refused(CloudKitMessageSender.diagnosticCode(nsError))
    }

    // MARK: - The decision fetch (#308)

    /// THE decision fetch, built here so a test can play CloudKit's part on
    /// the real thing: the decision records of the prompts asked about, by
    /// their IDs alone (`decisionRecordID`), each once, in prompt order, and
    /// then the stop record by its one ID, once; every field (the strict
    /// reading needs them all); the pairing fetch's configuration. Each ID's
    /// first result is its own, and `completion` receives the round once
    /// (`DecisionRound.reading`), with the stop's presence taken from the
    /// stop's own result.
    static func makeDecisionFetchOperation(promptIDs: [PromptID], completion: @escaping @Sendable (DecisionRound) -> Void)
        -> CKFetchRecordsOperation {
        let asked = Set(promptIDs).sorted { $0.hex < $1.hex }
        let operation = CKFetchRecordsOperation(recordIDs: asked.map { decisionRecordID($0) } + [CloudKitReplyRecords.stopRecordID])
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        configuration.isLongLived = false
        configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout
        configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout
        operation.configuration = configuration
        let fetched = FetchedDecisions()
        operation.perRecordResultBlock = { id, result in fetched.note(id, result) }
        operation.fetchRecordsResultBlock = { batch in
            guard let round = fetched.finish(asked: asked, batch: batch) else { return }
            completion(round)
        }
        return operation
    }
}

/// What one decision fetch came to for one prompt it asked about (#308): a
/// closed reading, each record's own result first.
enum DecisionFetchReading: Equatable, Sendable {
    /// The decision record came back; the record store reads it strictly.
    case answered(CKRecord)
    /// No decision record by that ID yet (`unknownItem`): asked again.
    case unanswered
    /// Nothing this round (any other error, or no result at all): asked
    /// again.
    case unreached
    /// The live database's own check refused the fetch (`invalidArguments`,
    /// with no result of its own): definite, never asked again.
    case refused
}

/// One decision fetch's answer (#308): what came of each prompt it asked
/// about, what the stop record's own result read as, and the longest pause
/// iCloud asked for. Built in this file alone, from the fetch's own
/// callbacks or, with no database, as refused.
struct DecisionRound: Sendable {
    /// The prompts asked about, each once, in prompt order.
    let asked: [PromptID]
    /// What came of each.
    let readings: [PromptID: DecisionFetchReading]
    /// The stop's presence in this round, from its own result alone
    /// (`CloudKitReplyRecords.stopPresence(in:)`): the record store judges
    /// it before any decision of the round.
    let stop: StopPresence
    /// The largest `CKError.retryAfterSeconds` on the batch's error or any
    /// record's (set for `requestRateLimited` and `serviceUnavailable`).
    let retryAfter: Double?

    fileprivate init(asked: [PromptID], readings: [PromptID: DecisionFetchReading], stop: StopPresence, retryAfter: Double?) {
        self.asked = asked
        self.readings = readings
        self.stop = stop
        self.retryAfter = retryAfter
    }

    /// The closed reading, per prompt asked about, its record's own result
    /// first (`results`, by record name):
    /// - the record came back → `answered`;
    /// - `unknownItem`, alone or as the one item of a partial failure →
    ///   `unanswered`;
    /// - any other error of its own → `unreached`;
    /// - no result of its own, and the batch failed with `invalidArguments`
    ///   (the live database's own check refuses this way) → `refused`;
    /// - no result of its own otherwise → `unreached`.
    /// `stop` is the stop's presence, as its own result read.
    static func reading(asked: [PromptID], results: [String: Result<CKRecord, any Error>], stop: StopPresence,
                        batch: Result<Void, any Error>) -> DecisionRound {
        var readings: [PromptID: DecisionFetchReading] = [:]
        for id in asked {
            switch results[ApprovalWire.decisionRecordName(for: id)] {
            case .success(let record)?:
                readings[id] = .answered(record)
            case .failure(let error)?:
                readings[id] = ApprovalRecordWriter.isGone(CloudKitMessageSender.recordLevelError(error as NSError)) ? .unanswered : .unreached
            case nil:
                readings[id] = isRefusal(batch) ? .refused : .unreached
            }
        }
        var errors: [any Error] = results.values.compactMap { result in
            if case .failure(let error) = result { return error }
            return nil
        }
        if case .failure(let error) = batch { errors.append(error) }
        return DecisionRound(asked: asked, readings: readings, stop: stop,
                             retryAfter: errors.compactMap { ($0 as? CKError)?.retryAfterSeconds }.max())
    }

    /// The live database's own check's refusal: the batch failed with
    /// `invalidArguments`.
    static func isRefusal(_ batch: Result<Void, any Error>) -> Bool {
        guard case .failure(let error) = batch else { return false }
        let nsError = error as NSError
        return nsError.domain == CKErrorDomain && nsError.code == CKError.Code.invalidArguments.rawValue
    }
}

// MARK: - The intake's record store (routed through the revised gate)

/// The record store behind the intake: each prompt the category gate
/// forwarded becomes one PromptRequest record, and each withdrawal (the
/// session's end, the kill switch, the TTL) retracts it with its decision
/// record, by their two names. It is handed the gate's forward answer —
/// the tool and the gate's own copy of the preview, never the relayed text —
/// and writes exactly that: it never classifies, and it holds no way back to
/// the dialog. Confined to the seam's queue, like the intake (hence
/// `@unchecked Sendable`: the wiring hands each save's outcome, each
/// deletion's outcome and each decision round back to it there, through the
/// host's door, and the host's poll and deletion timer run its steps there,
/// and nowhere else).
///
/// #312: a prompt is remembered (`RememberedPromptList`) before its save is
/// submitted, and forgotten when the save is refused or not fit to write,
/// or when a deletion sent two minutes or more after its end is confirmed.
/// Each withdrawal deletes its two records, one deletion of a prompt at a
/// time; one that is not confirmed is sent again 10, 30 and 90 seconds
/// after each failure, then kept for the next launch.
///
/// Built once, by the toggle's wiring of the app's one host (#299,
/// lint-locked), which the toggle's arming check alone arms (#316): the
/// intake asks it to save only a prompt the gate forwarded while the check
/// read true as it opened.
final class CloudKitApprovalRecords: ApprovalRecordSink, @unchecked Sendable {
    private let writer: ApprovalRecordWriter
    private let now: () -> Date
    /// The intake's own monotonic clock: what is left of a prompt's window
    /// as its record is written.
    private let ticks: () -> Int
    /// #312: the prompts whose records the Mac may have written.
    private let remembered: RememberedPromptList
    /// The stopped fact both directions read at their gates, and the
    /// handler a stop found runs (`RemoteStopGate`).
    private let stop: RemoteStopGate
    /// Where each save's outcome goes, from the writer's completion (any
    /// queue): the prompt's ID and what CloudKit answered.
    private let onSaveOutcome: @Sendable (PromptID, ApprovalRecordOutcome) -> Void
    /// #308: where each decision round goes, from the fetch's completion
    /// (any queue), never back into the store directly.
    private let onDecisions: @Sendable (DecisionRound) -> Void
    /// #312: where each deletion's outcome goes, from the writer's
    /// completion (any queue), never back into the store directly.
    private let onWithdrawal: @Sendable (PromptID, ApprovalRecordOutcome) -> Void
    /// #312: the end each saved prompt's lifecycle fixed, on `ticks`.
    private var ends: [PromptID: Int] = [:]
    /// #312: the prompts whose records are still to be deleted.
    private var owed: [PromptID: OwedWithdrawal] = [:]
    /// #312: the prompts made askable at a confirmed save, until withdrawn.
    private var askedOnce: Set<PromptID> = []
    /// S-PAIR-C2: the Mac's own copy of each prompt written and not yet
    /// retracted, the three fields exactly as written — what the verifier
    /// rebuilds the phone's `shown` digest from.
    private var copies: [PromptID: ForwardedCopy] = [:]
    /// #308: the prompts whose save was confirmed while the store held
    /// their copy, and whose decision record was not yet read or refused.
    private var asking: Set<PromptID> = []
    /// #308: whether a decision round is out (one at a time).
    private var roundInFlight = false
    /// #308: no round is asked for before this, on `ticks` (iCloud's pause).
    private var quietUntil = Int.min
    /// Stop remote control: the forwards waiting for their stop read.
    private var waiting: [PromptID: WaitingForward] = [:]
    /// How many forwards have reached the store: the order a stop read
    /// serves them in, never a clock.
    private var arrivals = 0
    /// The arrival count when the stop read now out began; nil: none out.
    private var readBegan: Int?
    /// Where each stop read's answer goes, from the fetch's completion (any
    /// queue), never back into the store directly.
    private let onStopRead: @Sendable (StopRead) -> Void

    /// The longest pause iCloud's answer can set, in seconds.
    static let longestPause = 60

    /// How long after a forward reaches the store its stop read may answer
    /// and still serve it, in seconds; later, the forward stays on the Mac.
    static let stopReadBound: TimeInterval = 3.0

    /// #312: how long after each failed deletion it is sent again, in
    /// seconds; after the last, it is kept for the next launch.
    static let retryDelays = [10, 30, 90]

    /// `now`: the wall clock a record states its window in.
    /// `ticks`: the monotonic clock the intake's lifecycles end on.
    /// `remembered`: the prompts whose records the Mac may have written.
    /// `stop`: the stopped fact and the handler a stop found runs.
    /// `onStopRead`: called once for each stop read, with its answer.
    /// `onDecisions`: called once for each decision round, with its answer.
    /// `onWithdrawal`: called once for each deletion, with what it came to.
    /// `onSaveOutcome`: called once for each save, with what it came to.
    init(writer: ApprovalRecordWriter, now: @escaping () -> Date = Date.init, ticks: @escaping () -> Int,
         remembered: RememberedPromptList, stop: RemoteStopGate,
         onStopRead: @escaping @Sendable (StopRead) -> Void,
         onDecisions: @escaping @Sendable (DecisionRound) -> Void,
         onWithdrawal: @escaping @Sendable (PromptID, ApprovalRecordOutcome) -> Void,
         onSaveOutcome: @escaping @Sendable (PromptID, ApprovalRecordOutcome) -> Void) {
        self.writer = writer
        self.now = now
        self.ticks = ticks
        self.remembered = remembered
        self.stop = stop
        self.onStopRead = onStopRead
        self.onDecisions = onDecisions
        self.onWithdrawal = onWithdrawal
        self.onSaveOutcome = onSaveOutcome
    }

    /// The intake saves only as the prompt's lifecycle opens (lint-locked).
    /// `expiresAt` is the end the lifecycle fixed, on the intake's monotonic
    /// clock, which a record cannot carry: the record states that same end
    /// on the wall clock — what is left of the lifecycle's window
    /// (`expiresAt` less `ticks()`), added to the time of writing. A window
    /// already over, or longer than the wire's longest, is not fit to write
    /// (`makePromptRecord`). The writer audits the outcome and hands it on
    /// (`onSaveOutcome`); until it is settled (`settle`) and the lifecycle
    /// hears it, the prompt stays `saving`, and no decision can count.
    ///
    /// STOP FIRST: the record is submitted only after a stop read that
    /// began after the prompt reached the store answered absent within
    /// `stopReadBound` (`stopAnswered`); with a stop in force on this Mac it
    /// is never submitted and reads as not fit to write. #312: the prompt
    /// and the end its record states are remembered right before the save
    /// is submitted, in whole seconds; a prompt the full list cannot take
    /// is not submitted and reads as not fit to write.
    func save(_ id: PromptID, tool: ApprovalTool, inputPreview: String, expiresAt: Int) {
        let createdAt = now()
        let prompt = ForwardedPrompt(promptID: id, toolName: tool.rawValue, inputPreview: inputPreview, createdAt: createdAt,
                                     expiresAt: createdAt.addingTimeInterval(TimeInterval(expiresAt - ticks())))
        copies[id] = ForwardedCopy(promptID: id, toolName: prompt.toolName, inputPreview: prompt.inputPreview,
                                   projectLabel: prompt.projectLabel)
        ends[id] = expiresAt
        guard !stop.isStopped else { return onSaveOutcome(id, .rejected) }
        arrivals += 1
        waiting[id] = WaitingForward(prompt: prompt, arrival: arrivals, arrivedAt: createdAt, arrivedTick: ticks())
        readStop()
    }

    /// The one stop read out at a time: begun when a forward waits and
    /// none is out, it serves exactly the forwards that reached the store
    /// before it began (the arrival count, never a clock). Its answer goes
    /// to `onStopRead`, never back here directly.
    private func readStop() {
        guard readBegan == nil, !waiting.isEmpty else { return }
        let began = arrivals
        readBegan = began
        let report = onStopRead
        writer.readStop { report(StopRead(began: began, presence: $0)) }
    }

    /// A stop read's answer, on the seam's queue (the wiring hands it here
    /// through the host's door), for each waiting forward, in arrival order:
    /// - a stop found (the stop gate's handler runs first, once) or in
    ///   force: every waiting forward is kept on the Mac;
    /// - past `stopReadBound` since the forward reached the store: kept,
    ///   whatever the answer says;
    /// - reached the store after the read began: waits for the next read;
    /// - unreached: kept;
    /// - absent: the forward is remembered and its record submitted
    ///   (`writeForward`).
    /// A kept forward logs one closed code and reads as not fit to write.
    /// Then the next read begins if a forward still waits.
    func stopAnswered(_ read: StopRead, audit: (ApprovalRecordAudit) -> Void = ApprovalRecordLog.record) {
        guard readBegan == read.began else { return }
        readBegan = nil
        if read.presence == .stopped { stop.stopFound() }
        let moment = now()
        let tick = ticks()
        for entry in waiting.values.sorted(by: { $0.arrival < $1.arrival }) {
            let id = entry.prompt.promptID
            let hold: RemoteStopHold?
            if stop.isStopped {
                hold = read.presence == .stopped ? .stopped : .inForce
            } else if !Self.isWithinBound(arrivedAt: entry.arrivedAt, arrivedTick: entry.arrivedTick, moment: moment, tick: tick) {
                hold = .late
            } else if entry.arrival > read.began {
                continue
            } else {
                hold = Self.stopHold(read.presence, inForce: false)
            }
            waiting[id] = nil
            guard let hold else {
                writeForward(entry.prompt)
                continue
            }
            audit(.forwardHeld(id, hold))
            onSaveOutcome(id, .rejected)
        }
        readStop()
    }

    /// Whether a stop read answered at `moment` (the wall clock) and `tick`
    /// (the monotonic clock, whole seconds) still serves a forward that
    /// reached the store at `arrivedAt` and `arrivedTick`: at most
    /// `stopReadBound` seconds after, and never before, on the wall clock,
    /// and at most that many whole seconds on the monotonic one.
    static func isWithinBound(arrivedAt: Date, arrivedTick: Int, moment: Date, tick: Int) -> Bool {
        let elapsed: TimeInterval = moment.timeIntervalSince(arrivedAt)
        return elapsed >= 0 && elapsed <= stopReadBound && tick - arrivedTick <= Int(stopReadBound.rounded(.up))
    }

    /// The forward's save, once its stop read answered absent: remembered
    /// first (#312), then submitted; one the full list cannot take is not
    /// submitted and reads as not fit to write.
    private func writeForward(_ prompt: ForwardedPrompt) {
        let id = prompt.promptID
        guard remembered.remember(id, until: RememberedPromptList.wholeSeconds(prompt.expiresAt)) else {
            return onSaveOutcome(id, .rejected)
        }
        let report = onSaveOutcome
        writer.write(prompt) { report(id, $0) }
    }

    /// A save's outcome, on the seam's queue, before the prompt's lifecycle
    /// hears it: whether CloudKit accepted the record. Confirmed, while the
    /// store holds its copy: accepted, and (#308) its decision record is
    /// asked for from now on, made askable once (#312). Confirmed for a
    /// prompt the store no longer holds (#312: withdrawn, or never held):
    /// not accepted, and the late record is deleted once more (`retract`).
    /// Refused, or not fit to write: not accepted, and the store forgets the
    /// prompt (nothing was committed, so nothing is deleted). Not confirmed
    /// either way: not accepted, and the record is deleted once, by its ID.
    func settle(_ outcome: ApprovalRecordOutcome, for id: PromptID) -> Bool {
        switch outcome {
        case .confirmed:
            guard copies[id] != nil else {
                retract(id)
                return false
            }
            if askedOnce.insert(id).inserted { asking.insert(id) }
            return true
        case .refused, .rejected:
            copies[id] = nil
            asking.remove(id)
            askedOnce.remove(id)
            ends[id] = nil
            remembered.forget(id)
            return false
        case .unconfirmed:
            retract(id)
            return false
        }
    }

    /// #308: the store forgets the prompt, and the writer deletes its record
    /// and its decision record, by the two names its ID derives. #312: the
    /// deletion's outcome is handed on (`withdraw`). A forward still waiting
    /// for its stop read was never submitted nor remembered: it is let go,
    /// and nothing is deleted.
    func retract(_ id: PromptID) {
        guard waiting.removeValue(forKey: id) == nil else {
            copies[id] = nil
            ends[id] = nil
            return
        }
        copies[id] = nil
        asking.remove(id)
        askedOnce.remove(id)
        withdraw(id)
    }

    /// #312: the prompt's two records are to be deleted, with no try spent
    /// yet: still remembered (again, if it was let go, until the later of
    /// its stated end and now: best effort, a full list still sends), and
    /// one deletion of it at a time — while one is out, one more is sent
    /// once it returns.
    private func withdraw(_ id: PromptID) {
        var entry = owed[id] ?? OwedWithdrawal(end: ends[id] ?? ticks())
        entry.tries = 0
        entry.due = nil
        _ = remembered.remember(id, until: RememberedPromptList.wholeSeconds(now()) + max(entry.end - ticks(), 0))
        if entry.out {
            entry.again = true
            owed[id] = entry
            return
        }
        owed[id] = entry
        sendDeletion(id)
    }

    /// #312: the one deletion of the prompt's two records, its outcome
    /// handed on with the prompt's ID.
    private func sendDeletion(_ id: PromptID) {
        owed[id]?.out = true
        owed[id]?.sentAt = ticks()
        let report = onWithdrawal
        writer.retract(id) { report(id, $0) }
    }

    /// #312: a deletion's outcome, on the seam's queue (the wiring hands it
    /// here through the host's door). One more wanted: sent now. Confirmed,
    /// sent two minutes or more after the prompt's end: forgotten.
    /// Confirmed sooner: one more deletion is due two minutes after that
    /// end, with its own tries. Anything else: sent again after the next
    /// delay, and after the last, kept for the next launch.
    func settleWithdrawal(_ outcome: ApprovalRecordOutcome, for id: PromptID) {
        guard var entry = owed[id] else { return }
        entry.out = false
        if entry.again {
            entry.again = false
            owed[id] = entry
            return sendDeletion(id)
        }
        if outcome == .confirmed {
            guard entry.sentAt < entry.end + RememberedPromptList.graceSeconds else {
                owed[id] = nil
                ends[id] = nil
                remembered.forget(id)
                return
            }
            entry.tries = 0
            entry.due = entry.end + RememberedPromptList.graceSeconds
        } else {
            entry.tries += 1
            entry.due = entry.tries <= Self.retryDelays.count ? ticks() + Self.retryDelays[entry.tries - 1] : nil
        }
        owed[id] = entry
    }

    /// #312: the host's deletion timer, on the seam's queue: each deletion
    /// whose time has come and that is not out is sent, in prompt order.
    func withdrawDue() {
        let moment = ticks()
        for id in owed.keys.sorted(by: { $0.hex < $1.hex }) {
            guard let entry = owed[id], !entry.out, let due = entry.due, moment >= due else { continue }
            owed[id]?.due = nil
            sendDeletion(id)
        }
    }

    /// #312: whether a deletion is waiting for its time (none out).
    var owesWithdrawals: Bool {
        owed.values.contains { !$0.out && $0.due != nil }
    }

    /// The waiting buzz is the alert lane's to supersede (a later slice).
    func supersedeWaitingAlert(_ id: PromptID) {}

    /// #308: the host's poll, on the seam's queue. One round at a time, and
    /// none before iCloud's pause ends: the decision records of the prompts
    /// it is asking about, in one fetch; nothing while it asks about none.
    /// The round's answer goes to `onDecisions`, never back here directly.
    func askForDecisions() {
        guard !roundInFlight, ticks() >= quietUntil, !asking.isEmpty else { return }
        roundInFlight = true
        writer.fetchDecisions(of: asking.sorted { $0.hex < $1.hex }, completion: onDecisions)
    }

    /// #308: a round's answer, on the seam's queue (the wiring hands it here
    /// through the host's door). The next round may go out, after any pause
    /// iCloud asked for (at most `longestPause`). A refused prompt is not
    /// asked about again. THE STOP FIRST: unless the round's stop read
    /// absent and no stop is in force on this Mac (`stopHold`), no decision
    /// of the round is read, each prompt stays asked about, one closed code
    /// is logged, and nothing is returned; a stop found runs the stop gate's
    /// handler, once, before this returns. Otherwise each prompt the store
    /// still holds whose decision record came back is read once, strictly
    /// (`read`), and not asked about again whatever the reading came to; a
    /// prompt it no longer holds is skipped. Returns, in prompt order, each
    /// claim's evidence with the store's own copy, for the verifier.
    func arrive(_ round: DecisionRound, audit: (ApprovalRecordAudit) -> Void = ApprovalRecordLog.record)
        -> [(evidence: DecisionEvidence, copy: ForwardedCopy?)] {
        roundInFlight = false
        if let retryAfter = round.retryAfter { quietUntil = ticks() + Self.pause(retryAfter) }
        for id in round.asked where round.readings[id] == .refused { asking.remove(id) }
        if let hold = Self.stopHold(round.stop, inForce: stop.isStopped) {
            if hold == .stopped { stop.stopFound() }
            audit(.roundHeld(hold))
            return []
        }
        return round.asked.filter { copies[$0] != nil }.compactMap { id in
            guard case .answered(let record)? = round.readings[id] else { return nil }
            asking.remove(id)
            return read(record, audit: audit)
        }
    }

    /// What a stop read keeps on the Mac: nil only when the stop's own
    /// result read absent and no stop is in force on this Mac. A record
    /// there is `stopped`; anything not read is `unreached`, never absent.
    static func stopHold(_ presence: StopPresence, inForce: Bool) -> RemoteStopHold? {
        switch presence {
        case .stopped: return .stopped
        case .unreached: return .unreached
        case .absent: return inForce ? .inForce : nil
        }
    }

    /// iCloud's pause in whole seconds, at most `longestPause`; anything not
    /// a finite number of seconds pauses that long.
    static func pause(_ seconds: Double) -> Int {
        guard seconds.isFinite else { return longestPause }
        return Int(min(max(seconds, 0), Double(longestPause)).rounded(.up))
    }

    /// S-PAIR-C2 (#181): a decision record, read strictly and audited. A
    /// claim goes on, for the verifier, as its evidence with this store's
    /// own copy of that prompt — none once the prompt is retracted, or for
    /// one it never wrote. A record that is not even a claim goes nowhere.
    func read(_ record: CKRecord, audit: (ApprovalRecordAudit) -> Void = ApprovalRecordLog.record)
        -> (evidence: DecisionEvidence, copy: ForwardedCopy?)? {
        guard case .claim(let claim) = DecisionRecordReader.read(record, audit: audit) else { return nil }
        return (claim.evidence, copies[claim.promptID])
    }
}

/// The gate's forward answer as the record store hands it to the writer: the
/// ONE conformance to `GateApprovedPrompt` (lint-locked), built only in
/// `CloudKitApprovalRecords.save` from what the intake handed it.
private struct ForwardedPrompt: GateApprovedPrompt {
    let promptID: PromptID
    let toolName: String
    let inputPreview: String
    /// No project label crosses the seam yet (a later slice).
    let projectLabel = ""
    let createdAt: Date
    let expiresAt: Date
}

/// Stop remote control: what one stop read came to, for the forwards that
/// reached the record store before it began. Built by the store alone, as
/// each read begins, and handed back to it through the wiring.
struct StopRead: Sendable {
    /// The store's arrival count when the read began: it serves exactly
    /// the forwards that had arrived by then.
    fileprivate let began: Int
    /// The stop's presence, as its own result read.
    let presence: StopPresence
}

/// A forward waiting for its stop read: the record it would write, its
/// place in the arrival order, and when it reached the store on the wall
/// clock and on the store's monotonic clock.
private struct WaitingForward {
    let prompt: ForwardedPrompt
    let arrival: Int
    let arrivedAt: Date
    let arrivedTick: Int
}

/// #312: a prompt whose two records the store is still to delete. Times are
/// on the store's monotonic clock.
private struct OwedWithdrawal {
    /// The end the prompt's lifecycle fixed.
    let end: Int
    /// Failed deletions since the last confirmed one or the last withdrawal.
    var tries = 0
    /// A deletion is out.
    var out = false
    /// One more deletion is wanted once the one out returns.
    var again = false
    /// When the deletion out was sent.
    var sentAt = 0
    /// When the next deletion is due; nil: none is scheduled.
    var due: Int?

    init(end: Int) {
        self.end = end
    }
}

/// #312: the prompts whose records the Mac may have written: each prompt's
/// ID and the end its record states, in whole seconds since 1970. One list,
/// built once by the toggle's wiring from what the app's own domain held,
/// and shared by the record store and the launch pass; every change is
/// written whole, as it is made, through the one keyed write it was handed.
/// The stored value holds prompt IDs and times only.
///
/// What it reads (`reading`), failing closed: anything but a dictionary of
/// at most `capacity` entries names nothing; an entry whose key is not a
/// prompt ID's one spelling, or whose value is not a whole number, names
/// nothing; an end more than the wire's longest window after the reading's
/// own clock counts as passed. Nothing is deleted on account of an entry
/// that names nothing, and the launch pass drops it from the stored value.
final class RememberedPromptList: Sendable {
    /// At most this many prompts are remembered: one the full list cannot
    /// take is not sent.
    static let capacity = 256
    /// How long after a prompt's end its records are deleted once more.
    static let graceSeconds = 120

    private let entries: OSAllocatedUnfairLock<[PromptID: Int]>
    /// The one keyed write of the whole value.
    private let keep: @Sendable ([String: Int]) -> Void
    private let now: @Sendable () -> Date
    /// Whether the stored value held exactly what was kept.
    private let isExact: Bool

    /// `stored`: the value as the app's own domain holds it (nil: absent).
    /// `now`: the wall clock. `write`: the one keyed write of the whole
    /// value. Construction reads `stored` and writes nothing.
    init(_ stored: Any?, now: @escaping @Sendable () -> Date = { Date() },
         write: @escaping @Sendable ([String: Int]) -> Void) {
        let read = Self.reading(stored, now: Self.wholeSeconds(now()))
        entries = OSAllocatedUnfairLock(initialState: read.ends)
        isExact = read.isExact
        self.now = now
        keep = write
    }

    /// A moment in whole seconds since 1970, rounded up.
    static func wholeSeconds(_ moment: Date) -> Int {
        Int(moment.timeIntervalSince1970.rounded(.up))
    }

    /// What a stored value names, at `now` (whole seconds since 1970), and
    /// whether it held exactly that.
    static func reading(_ stored: Any?, now: Int) -> (ends: [PromptID: Int], isExact: Bool) {
        guard let stored else { return ([:], true) }
        guard let value = stored as? [String: Any], value.count <= capacity else { return ([:], false) }
        var ends: [PromptID: Int] = [:]
        for (name, raw) in value {
            guard let id = PromptID(hex: name), let end = raw as? Int else { continue }
            ends[id] = end > now + ApprovalWire.maxPromptTimeToLiveSeconds ? 0 : end
        }
        let isExact = ends.count == value.count && ends.allSatisfy { value[$0.key.hex] as? Int == $0.value }
        return (ends, isExact)
    }

    /// The whole value as it is written.
    private static func stored(_ ends: [PromptID: Int]) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: ends.map { ($0.key.hex, $0.value) })
    }

    /// Remembers `id` until `end`, written before this returns. A known ID
    /// keeps its end; a new one is refused (false, nothing written) while
    /// the list is full.
    func remember(_ id: PromptID, until end: Int) -> Bool {
        let keep = self.keep
        return entries.withLock { ends in
            guard ends[id] == nil else { return true }
            guard ends.count < Self.capacity else { return false }
            ends[id] = end
            keep(Self.stored(ends))
            return true
        }
    }

    /// Lets `id` go, written before this returns; nothing if it is not known.
    func forget(_ id: PromptID) {
        let keep = self.keep
        entries.withLock { ends in
            guard ends.removeValue(forKey: id) != nil else { return }
            keep(Self.stored(ends))
        }
    }

    /// What is remembered now.
    var ends: [PromptID: Int] { entries.withLock { $0 } }

    /// The launch pass, whatever the toggle says: the stored value is
    /// written back first when it held anything that names nothing; then,
    /// with anything remembered, one deletion of the two records of each
    /// prompt, by its ID, in prompt order, through a writer of its own over
    /// `database` (asked for once, and never with nothing remembered). A
    /// prompt whose deletion is confirmed, sent two minutes or more after
    /// its end, is forgotten; any other is kept for the next launch. It
    /// saves, fetches and lists nothing, and never deletes a name it did
    /// not remember.
    func withdrawAll(database: @escaping @Sendable () -> (any ApprovalRecordDatabase)?,
                     audit: @escaping @Sendable (ApprovalRecordAudit) -> Void = ApprovalRecordLog.record) {
        let keep = self.keep
        let exact = isExact
        let kept: [PromptID: Int] = entries.withLock { ends in
            if !exact { keep(Self.stored(ends)) }
            return ends
        }
        guard !kept.isEmpty else { return }
        let sentAt = Self.wholeSeconds(now())
        let writer = ApprovalRecordWriter(database: database, audit: audit)
        for id in kept.keys.sorted(by: { $0.hex < $1.hex }) {
            writer.retract(id) { [self] outcome in settleLaunch(outcome, for: id, sentAt: sentAt) }
        }
    }

    /// A launch deletion's outcome, on whatever queue CloudKit answers on.
    private func settleLaunch(_ outcome: ApprovalRecordOutcome, for id: PromptID, sentAt: Int) {
        guard outcome == .confirmed else { return }
        let keep = self.keep
        entries.withLock { ends in
            guard let end = ends[id], sentAt >= end + Self.graceSeconds else { return }
            ends[id] = nil
            keep(Self.stored(ends))
        }
    }
}

/// Holds each record's own result until the batch result arrives, then says
/// what the operation came to (`ApprovalRecordWriter.makeOperation`). #312:
/// an operation that is not atomic (`eachOnItsOwn`) is judged by each
/// record's own result once every record has reported.
private final class RecordResults: @unchecked Sendable {
    private let lock = NSLock()
    private let expected: Int
    private let eachOnItsOwn: Bool
    private var reported = 0
    private var refusal: (any Error)?

    init(expected: Int, eachOnItsOwn: Bool) {
        self.expected = expected
        self.eachOnItsOwn = eachOnItsOwn
    }

    func note(_ result: Result<Void, any Error>, deleting: Bool) {
        lock.lock()
        defer { lock.unlock() }
        reported += 1
        if case .failure(let error) = result, refusal == nil, !(deleting && ApprovalRecordWriter.isGone(error)) {
            refusal = error
        }
    }

    func outcome(batch: Result<Void, any Error>) -> ApprovalRecordOutcome {
        lock.lock()
        defer { lock.unlock() }
        if let refusal { return .refused(CloudKitMessageSender.diagnosticCode(refusal)) }
        if eachOnItsOwn, reported >= expected { return .confirmed }
        switch batch {
        case .success: return reported >= expected ? .confirmed : .unconfirmed
        case .failure(let error): return ApprovalRecordWriter.batchOutcome(error)
        }
    }
}

// MARK: - The reader

/// A decision record as the Mac read it: a CLAIM about one prompt, or why
/// the record is malformed. There is no verified reading: no reading is
/// handed to anything that answers a dialog — a claim's evidence goes to the
/// decision verifier, whose result alone reaches the intake (S-PAIR-C2,
/// lint-locked).
enum DecisionRecordReading: Equatable, Sendable {
    case claim(DecisionClaim)
    case malformed(DecisionRecordFault)
}

/// A well-formed decision record: what it claims, and nothing more.
struct DecisionClaim: Equatable, Sendable {
    /// The record's own name (approvals zone): since #308 always the
    /// decision name of `promptID`, which the reader requires.
    let recordName: String
    let promptID: PromptID
    let claimedVerdict: ApprovalWire.Verdict
    /// The phone's clock: audit only (freshness is judged on the Mac's).
    let decidedAt: Date
    /// The signature field's bytes as read, unchecked (the verifier checks
    /// them); empty when the record carries none. Never "verified".
    let signature: Data

    /// What the claim hands the verifier (S-PAIR-C2): its fields as the
    /// record held them — the reader accepts each in one spelling only —
    /// every one of which the verifier checks again.
    var evidence: DecisionEvidence {
        DecisionEvidence(wireVersion: ApprovalWire.wireVersion, promptID: promptID.hex, verdict: claimedVerdict.rawValue,
                         decidedAt: decidedAt, signature: signature)
    }
}

/// Why a decision record is not even a claim.
enum DecisionRecordFault: String, CaseIterable, Sendable {
    case wrongRecordType
    case wrongZone
    /// A field outside `ApprovalWire.DecisionField`.
    case unknownField
    /// A field the wire encrypts, stored in the clear.
    case unencryptedField
    /// A field the wire keeps in the clear, stored encrypted.
    case misplacedField
    case wrongWireVersion
    case malformedPromptID
    /// #308: the record's name is not the decision name of the prompt its
    /// own field names (`ApprovalWire.decisionRecordName`).
    case wrongRecordName
    case unknownVerdict
    case missingDecidedAt
    case malformedSignature
}

enum DecisionRecordReader {
    /// Reads one record and logs the reading (closed vocabulary). That is
    /// all a reading does here; the record store hands a claim's evidence on.
    static func read(_ record: CKRecord,
                     audit: (ApprovalRecordAudit) -> Void = ApprovalRecordLog.record) -> DecisionRecordReading {
        let reading = reading(of: record)
        audit(.decision(reading))
        return reading
    }

    /// The strict reading: the record type and zone, then the exact field
    /// set (each field encrypted exactly when the wire encrypts it), then
    /// each value. Encrypted fields are read from the encrypted values only.
    /// #308: the record's name must be the decision name of the prompt its
    /// own field names, as the phone names it.
    static func reading(of record: CKRecord) -> DecisionRecordReading {
        guard record.recordType == ApprovalWire.RecordType.decision.rawValue else { return .malformed(.wrongRecordType) }
        guard record.recordID.zoneID.zoneName == ApprovalWire.zoneName else { return .malformed(.wrongZone) }
        let encrypted = Set(record.encryptedValues.allKeys())
        let plain = Set(record.allKeys()).subtracting(encrypted)
        let known = Set(ApprovalWire.DecisionField.allCases.map(\.rawValue))
        let secret = Set(ApprovalWire.encryptedDecisionFields.map(\.rawValue))
        guard encrypted.union(plain).isSubset(of: known) else { return .malformed(.unknownField) }
        guard plain.isDisjoint(with: secret) else { return .malformed(.unencryptedField) }
        guard encrypted.isSubset(of: secret) else { return .malformed(.misplacedField) }
        typealias Field = ApprovalWire.DecisionField
        guard record[Field.wireVersion.rawValue] as? Int == ApprovalWire.wireVersion else {
            return .malformed(.wrongWireVersion)
        }
        guard let hex = record.encryptedValues[Field.promptID.rawValue] as? String,
              let promptID = PromptID(hex: hex) else { return .malformed(.malformedPromptID) }
        guard record.recordID.recordName == ApprovalWire.decisionRecordName(for: promptID) else {
            return .malformed(.wrongRecordName)
        }
        guard let raw = record.encryptedValues[Field.verdict.rawValue] as? String,
              let verdict = ApprovalWire.Verdict(rawValue: raw) else { return .malformed(.unknownVerdict) }
        guard let decidedAt = record[Field.decidedAt.rawValue] as? Date else { return .malformed(.missingDecidedAt) }
        let signature: Data
        switch record.encryptedValues[Field.signature.rawValue] {
        case nil:
            signature = Data()
        case let bytes as Data where !bytes.isEmpty:
            signature = bytes
        default:
            return .malformed(.malformedSignature)
        }
        return .claim(DecisionClaim(recordName: record.recordID.recordName, promptID: promptID,
                                    claimedVerdict: verdict, decidedAt: decidedAt, signature: signature))
    }
}

// MARK: - The pairing response reader (S-PAIR-C1, #168)

/// A pairing response record as the Mac read it, field by field: what it
/// carries, or why it is not even that. A reading is NOT a pairing: the
/// ceremony checks the confirmation MAC and the proof against its own nonce
/// (`PairingResponseCheck`), and the owner compares the codes, before any key
/// is kept. Nothing here reads a decision or names the verdict API.
enum PairingResponseReading: Equatable, Sendable {
    case response(PairingResponseClaim)
    case malformed(PairingResponseFault)
}

/// A well-formed pairing response: its bytes, and nothing more.
struct PairingResponseClaim: Equatable, Sendable {
    /// x9.63, 65 bytes, the first 0x04.
    let publicKey: [UInt8]
    /// 32 bytes.
    let confirmation: [UInt8]
    /// Raw ECDSA, 64 bytes.
    let proof: [UInt8]
}

/// Why a pairing response record is not even a reading (closed vocabulary).
enum PairingResponseFault: String, CaseIterable, Sendable {
    case wrongRecordType
    case wrongZone
    /// Not the name the ceremony's nonce derives.
    case wrongRecordName
    /// A field outside `ApprovalWire.PairingResponseField`.
    case unknownField
    /// A field the wire encrypts, stored in the clear.
    case unencryptedField
    /// A field the wire keeps in the clear, stored encrypted.
    case misplacedField
    /// One of the four fields is absent.
    case missingField
    case wrongWireVersion
    case malformedPublicKey
    case malformedConfirmation
    case malformedProof
}

enum PairingResponseReader {
    /// The strict reading, as the phone's prompt reader reads its records:
    /// the record type, the zone and the name the ceremony derived, then the
    /// exact field set (each field encrypted exactly when the wire encrypts
    /// it, all four present), then each value. Encrypted fields are read from
    /// the encrypted values only. The first failure wins.
    static func reading(of record: CKRecord, expectedName: String) -> PairingResponseReading {
        guard record.recordType == ApprovalWire.RecordType.pairingResponse.rawValue else { return .malformed(.wrongRecordType) }
        guard record.recordID.zoneID.zoneName == ApprovalWire.zoneName else { return .malformed(.wrongZone) }
        guard record.recordID.recordName == expectedName else { return .malformed(.wrongRecordName) }
        let encrypted = Set(record.encryptedValues.allKeys())
        let plain = Set(record.allKeys()).subtracting(encrypted)
        let known = Set(ApprovalWire.PairingResponseField.allCases.map(\.rawValue))
        let secret = Set(ApprovalWire.encryptedPairingResponseFields.map(\.rawValue))
        guard encrypted.union(plain).isSubset(of: known) else { return .malformed(.unknownField) }
        guard plain.isDisjoint(with: secret) else { return .malformed(.unencryptedField) }
        guard encrypted.isSubset(of: secret) else { return .malformed(.misplacedField) }
        guard encrypted.union(plain) == known else { return .malformed(.missingField) }
        typealias Field = ApprovalWire.PairingResponseField
        guard record[Field.wireVersion.rawValue] as? Int == ApprovalWire.wireVersion else {
            return .malformed(.wrongWireVersion)
        }
        guard let key = record.encryptedValues[Field.publicKey.rawValue] as? Data,
              key.count == ApprovalSigning.publicKeyByteCount, key.first == 0x04 else {
            return .malformed(.malformedPublicKey)
        }
        guard let confirmation = record.encryptedValues[Field.confirmation.rawValue] as? Data,
              confirmation.count == ApprovalSigning.digestByteCount else { return .malformed(.malformedConfirmation) }
        guard let proof = record.encryptedValues[Field.proof.rawValue] as? Data,
              proof.count == ApprovalSigning.signatureByteCount else { return .malformed(.malformedProof) }
        return .response(PairingResponseClaim(publicKey: Array(key), confirmation: Array(confirmation), proof: Array(proof)))
    }
}

// MARK: - The pairing record, fetched and deleted (S-PAIR-C1.5, #170)

/// THE seam over CloudKit I/O for the pairing record: run this operation
/// against the owner's private database. Its one app conformer is the live
/// database `CloudKitMessageSender.makeLivePairingDatabase()` builds (the
/// container's own file, behind the entitlement probe), handed only to
/// `CloudKitPairingRecords`, which hands it only the two operations below
/// (all lint-locked).
protocol PairingRecordDatabase: AnyObject, Sendable {
    func submit(_ operation: CKFetchRecordsOperation)
    func submit(_ operation: CKModifyRecordsOperation)
}

/// The app's pairing record source: the ONE conformer to `PairingRecordSource`
/// in the four targets (lint-locked to this declaration's line). It reaches
/// the pairing record by its ID alone — the approvals zone and the name the
/// ceremony derived from its nonce: no query, no listing, no save — and it
/// acts only on a well-formed name (64 lowercase hex digits).
///
/// A fetch comes to one of three outcomes, a CLOSED mapping
/// (`fetchOutcome`): the record read → `found`, read strictly with that same
/// name (`PairingResponseReader`); no record by that ID (`unknownItem`) →
/// `nothing`; anything else — no network, a timeout, no iCloud account, no
/// approvals zone or schema yet, a build with no iCloud entitlement, any
/// other error — → `unreachable`, which the ceremony shows as "still trying"
/// until its window ends it. A deletion is the record path's own operation
/// (`ApprovalRecordWriter.makeOperation`), deleting that one record and
/// saving none; gone (deleted now, or never there) is true.
final class CloudKitPairingRecords: PairingRecordSource, @unchecked Sendable {
    private let makeDatabase: @Sendable () -> (any PairingRecordDatabase)?
    private let lock = NSLock()
    private var resolved = false
    private var live: (any PairingRecordDatabase)?

    /// `database` is asked once, on the first fetch or deletion
    /// (construction does no I/O); nil — a build with no iCloud entitlement —
    /// leaves every fetch unreachable and every deletion undone.
    init(database: @escaping @Sendable () -> (any PairingRecordDatabase)?) {
        makeDatabase = database
    }

    func fetch(recordName: String) async -> PairingFetch {
        guard PairingResponseCheck.isRecordName(recordName), let database = resolvedDatabase() else { return .unreachable }
        return await withCheckedContinuation { continuation in
            database.submit(Self.makeFetchOperation(recordName: recordName) { continuation.resume(returning: $0) })
        }
    }

    func delete(recordName: String) async -> Bool {
        guard PairingResponseCheck.isRecordName(recordName), let database = resolvedDatabase() else { return false }
        return await withCheckedContinuation { continuation in
            database.submit(ApprovalRecordWriter.makeOperation(saving: [], deleting: [Self.recordID(recordName)]) { outcome in
                continuation.resume(returning: outcome == .confirmed)
            })
        }
    }

    private func resolvedDatabase() -> (any PairingRecordDatabase)? {
        lock.lock()
        defer { lock.unlock() }
        if !resolved {
            live = makeDatabase()
            resolved = true
        }
        return live
    }

    /// The pairing record's ID: the approvals zone and the derived name.
    static func recordID(_ recordName: String) -> CKRecord.ID {
        CKRecord.ID(recordName: recordName, zoneID: ApprovalRecordWriter.zoneID)
    }

    /// THE fetch operation, built here so a test can play CloudKit's part on
    /// the real thing: the one record by its ID, every field (the strict
    /// reading needs them all), the record path's request/resource ceiling,
    /// user-initiated. `completion` receives `fetchOutcome` once.
    static func makeFetchOperation(recordName: String, completion: @escaping @Sendable (PairingFetch) -> Void)
        -> CKFetchRecordsOperation {
        let operation = CKFetchRecordsOperation(recordIDs: [recordID(recordName)])
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        configuration.isLongLived = false
        configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout
        configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout
        operation.configuration = configuration
        let fetched = FetchedRecord()
        operation.perRecordResultBlock = { _, result in fetched.note(result) }
        operation.fetchRecordsResultBlock = { batch in
            guard let outcome = fetched.finish(recordName: recordName, batch: batch) else { return }
            completion(outcome)
        }
        return operation
    }

    /// The closed mapping, the record's own result first:
    /// - the record came back → `found`, read strictly with the name asked
    ///   for; nothing else is ever `found`;
    /// - no record by that ID (`unknownItem`, alone or as the one item of a
    ///   partial failure), for the record or, with no result of its own, the
    ///   batch → `nothing`;
    /// - every other error, network-class included, and a batch that
    ///   reported no record at all → `unreachable`.
    static func fetchOutcome(recordName: String, record: Result<CKRecord, any Error>?,
                             batch: Result<Void, any Error>) -> PairingFetch {
        switch record {
        case .success(let read)?:
            return .found(PairingResponseReader.reading(of: read, expectedName: recordName))
        case .failure(let error)?:
            return isMissing(error) ? .nothing : .unreachable
        case nil:
            if case .failure(let error) = batch, isMissing(error) { return .nothing }
            return .unreachable
        }
    }

    /// No record by that ID: `unknownItem`, alone or as the one item of a
    /// partial failure.
    static func isMissing(_ error: any Error) -> Bool {
        ApprovalRecordWriter.isGone(CloudKitMessageSender.recordLevelError(error as NSError))
    }
}

/// Holds the record's own result until the batch result arrives, then says
/// what the fetch came to, once (`CloudKitPairingRecords.fetchOutcome`).
private final class FetchedRecord: @unchecked Sendable {
    private let lock = NSLock()
    private var record: Result<CKRecord, any Error>?
    private var finished = false

    /// The first result is the record's.
    func note(_ result: Result<CKRecord, any Error>) {
        lock.lock()
        defer { lock.unlock() }
        if record == nil { record = result }
    }

    func finish(recordName: String, batch: Result<Void, any Error>) -> PairingFetch? {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return nil }
        finished = true
        return CloudKitPairingRecords.fetchOutcome(recordName: recordName, record: record, batch: batch)
    }
}

/// #308: holds each decision record's own result, by its name, until the
/// batch result arrives, then says what the round came to, once
/// (`DecisionRound.reading`). It also holds each result by its full record
/// ID, so the stop's own result is taken by its ID alone
/// (`CloudKitReplyRecords.stopPresence(in:)`).
private final class FetchedDecisions: @unchecked Sendable {
    private let lock = NSLock()
    private var results: [String: Result<CKRecord, any Error>] = [:]
    private var byID: [CKRecord.ID: Result<CKRecord, any Error>] = [:]
    private var finished = false

    /// Each name's first result is its own, and each ID's.
    func note(_ id: CKRecord.ID, _ result: Result<CKRecord, any Error>) {
        lock.lock()
        defer { lock.unlock() }
        if results[id.recordName] == nil { results[id.recordName] = result }
        if byID[id] == nil { byID[id] = result }
    }

    func finish(asked: [PromptID], batch: Result<Void, any Error>) -> DecisionRound? {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return nil }
        finished = true
        return DecisionRound.reading(asked: asked, results: results, stop: CloudKitReplyRecords.stopPresence(in: byID), batch: batch)
    }
}

// MARK: - The audit trail (closed vocabulary)

/// Why the stop rule kept something on the Mac: a closed vocabulary.
enum RemoteStopHold: String, Equatable, Sendable {
    /// The stop's own result read a record there.
    case stopped
    /// The stop's own result was not read: never taken as absent.
    case unreached
    /// A stop found earlier is in force on this Mac.
    case inForce
    /// No answer within `CloudKitApprovalRecords.stopReadBound` of the
    /// forward reaching the store.
    case late
}

/// One record-path log line: the random prompt ID and closed codes, never a
/// tool name, a preview, a project label or an error's own text.
enum ApprovalRecordAudit: Equatable, Sendable {
    case prompt(PromptID, ApprovalRecordAction, ApprovalRecordOutcome)
    case decision(DecisionRecordReading)
    /// A decision round the stop rule kept whole: nothing of it was read.
    case roundHeld(RemoteStopHold)
    /// A forward the stop rule kept on the Mac: its record never submitted.
    case forwardHeld(PromptID, RemoteStopHold)

    var code: String {
        switch self {
        case .prompt(let id, let action, let outcome):
            return "prompt=\(id.hex) record.\(action.rawValue).\(Self.code(outcome))"
        case .decision(.claim(let claim)):
            let state = claim.signature.isEmpty ? "unsigned" : "signed"
            return "prompt=\(claim.promptID.hex) decision.\(state) claim=\(claim.claimedVerdict.rawValue)"
        case .decision(.malformed(let fault)):
            return "decision.malformed.\(fault.rawValue)"
        case .roundHeld(let hold):
            return "decision.round.held.\(hold.rawValue)"
        case .forwardHeld(let id, let hold):
            return "prompt=\(id.hex) record.write.held.\(hold.rawValue)"
        }
    }

    static func code(_ outcome: ApprovalRecordOutcome) -> String {
        switch outcome {
        case .confirmed: return "confirmed"
        case .refused(let diagnostic): return "refused " + diagnostic
        case .unconfirmed: return "unconfirmed"
        case .rejected: return "rejected"
        }
    }
}

enum ApprovalRecordLog {
    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "approvals")

    static func record(_ event: ApprovalRecordAudit) {
        logger.notice("\(event.code, privacy: .public)")
    }
}
