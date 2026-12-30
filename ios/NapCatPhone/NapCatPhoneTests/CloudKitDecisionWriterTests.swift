import CloudKit
import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

/// The decision seam, played by a test: it keeps every operation it is
/// handed and plays CloudKit's part on it at once from a script. Nothing
/// reaches iCloud.
final class ScriptedApprovalDatabase: CloudKitApprovalDatabase, @unchecked Sendable {
    private let lock = NSLock()
    private let script: ModifyOperationScript
    private var operations: [CKModifyRecordsOperation] = []

    init(_ script: ModifyOperationScript) {
        self.script = script
    }

    func submit(_ operation: CKModifyRecordsOperation) {
        lock.lock()
        operations.append(operation)
        lock.unlock()
        script.run(on: operation)
    }

    /// #194's operations are never this fake's: each is refused, as the live
    /// database refuses what it does not admit, and counted.
    func submit(_ snapshot: CKFetchRecordZoneChangesOperation) {
        noteOther()
        snapshot.fetchRecordZoneChangesResultBlock?(.failure(CKError(.invalidArguments)))
    }

    func submit(_ lookup: CKFetchSubscriptionsOperation) {
        noteOther()
        lookup.fetchSubscriptionsResultBlock?(.failure(CKError(.invalidArguments)))
    }

    func submit(_ change: CKModifySubscriptionsOperation) {
        noteOther()
        change.modifySubscriptionsResultBlock?(.failure(CKError(.invalidArguments)))
    }

    private var others = 0

    private func noteOther() {
        lock.lock()
        others += 1
        lock.unlock()
    }

    var submitted: [CKModifyRecordsOperation] {
        lock.lock()
        defer { lock.unlock() }
        return operations
    }

    /// How many operations of another kind it was handed (none, in the
    /// record suites).
    var otherSubmissions: Int {
        lock.lock()
        defer { lock.unlock() }
        return others
    }
}

/// F4 slice S3: the decision record the phone writes back, and what each
/// CloudKit answer to it means. CKRecords are plain values; the operation is
/// the real one, its callbacks fired by hand.
@Suite struct CloudKitDecisionWriterTests {
    static let promptID = RequestFixtures.id(0x77)
    static let decidedAt = Date(timeIntervalSince1970: 1_800_000_321)
    /// The writer only writes: any 64 bytes stand for the signature here
    /// (the signature's own tests are `DecisionSignerTests`).
    static let signature = Data((0..<64).map { UInt8($0) })
    static let decision = PhoneDecision(promptID: promptID, verdict: .allow, decidedAt: decidedAt, signature: signature)!
    typealias Field = ApprovalWire.DecisionField

    static func ck(_ code: CKError.Code, _ underlying: NSError? = nil) -> NSError {
        ModifyOperationScript.ck(code, underlying: underlying)
    }

    // MARK: The record

    /// The wire's PromptDecision, in the approvals zone: the prompt ID, the
    /// verdict and the 64-byte signature encrypted (S-PAIR-B), the version
    /// and the time in the clear.
    @Test func theRecordIsTheWiresSignedDecision() {
        let record = CloudKitAlertSource.makeDecisionRecord(Self.decision)
        #expect(record.recordType == ApprovalWire.RecordType.decision.rawValue)
        #expect(record.recordID.zoneID.zoneName == ApprovalWire.zoneName)
        #expect(record.recordID.zoneID.ownerName == CKCurrentUserDefaultName)
        let encrypted = Set(record.encryptedValues.allKeys())
        let plain = Set(record.allKeys()).subtracting(encrypted)
        #expect(encrypted == [Field.promptID.rawValue, Field.verdict.rawValue, Field.signature.rawValue])
        #expect(encrypted == Set(ApprovalWire.encryptedDecisionFields.map(\.rawValue)))
        #expect(plain == [Field.wireVersion.rawValue, Field.decidedAt.rawValue])
        #expect(encrypted.isSubset(of: Set(ApprovalWire.encryptedDecisionFields.map(\.rawValue))))
        #expect(plain.isDisjoint(with: Set(ApprovalWire.encryptedDecisionFields.map(\.rawValue))))
        #expect(record[Field.wireVersion.rawValue] as? Int == ApprovalWire.wireVersion)
        #expect(record.encryptedValues[Field.promptID.rawValue] as? String == Self.promptID.hex)
        #expect(record.encryptedValues[Field.verdict.rawValue] as? String == "allow")
        #expect(record[Field.decidedAt.rawValue] as? Date == Self.decidedAt)
        #expect(record.encryptedValues[Field.signature.rawValue] as? Data == Self.signature)
        #expect(Set(record.allKeys()) == Set(Field.allCases.map(\.rawValue)), "every wire field, nothing else")
    }

    /// One decision record per prompt: a retry names the same record, any
    /// other prompt another one, and none is the prompt's own record.
    @Test func eachPromptHasOneDecisionRecord() {
        let deny = PhoneDecision(promptID: Self.promptID, verdict: .deny, decidedAt: Self.decidedAt.addingTimeInterval(5),
                                 signature: Self.signature)!
        #expect(CloudKitAlertSource.makeDecisionRecord(deny).recordID == CloudKitAlertSource.makeDecisionRecord(Self.decision).recordID)
        let other = PhoneDecision(promptID: RequestFixtures.id(0x78), verdict: .allow, decidedAt: Self.decidedAt,
                                  signature: Self.signature)!
        #expect(CloudKitAlertSource.makeDecisionRecord(other).recordID != CloudKitAlertSource.makeDecisionRecord(Self.decision).recordID)
        #expect(CloudKitAlertSource.decisionRecordID(for: Self.promptID).recordName != Self.promptID.hex)
    }

    /// #194: the decision record is named by the wire's one spelling, the one
    /// the Mac will read it by: the prompt's record name and `-decision`.
    @Test func theDecisionIsNamedByTheWire() {
        let id = CloudKitAlertSource.decisionRecordID(for: Self.promptID)
        #expect(id.recordName == ApprovalWire.decisionRecordName(for: Self.promptID))
        #expect(id.recordName == Self.promptID.hex + "-decision")
        #expect(id.zoneID == CloudKitAlertSource.approvalsZoneID)
        #expect(CloudKitAlertSource.makeDecisionRecord(Self.decision).recordID == id)
    }

    /// A new record only: an answer is never overwritten.
    @Test func theSaveNeverOverwritesAnAnswer() async throws {
        let database = ScriptedApprovalDatabase(ModifyOperationScript([.saved(0), .batchSucceeded]))
        _ = await CloudKitDecisionWriter(database: database).write(Self.decision)
        let operation = try #require(database.submitted.first)
        #expect(database.submitted.count == 1)
        #expect(operation.savePolicy == .ifServerRecordUnchanged)
        #expect(operation.isAtomic)
        #expect(operation.configuration.qualityOfService == .userInitiated)
        #expect(operation.recordsToSave?.map(\.recordID) == [CloudKitAlertSource.decisionRecordID(for: Self.promptID)])
    }

    // MARK: Each record's own result counts

    struct Row: CustomTestStringConvertible, Sendable {
        let name: String
        let steps: [ModifyOperationScript.Step]
        let expected: DecisionWriteOutcome
        var testDescription: String { name }
    }

    static let rows: [Row] = [
        Row(name: "saved + batch success", steps: [.saved(0), .batchSucceeded], expected: .saved),
        // The Mac's #139 shape: a refused record inside a successful batch.
        Row(name: "refused (quotaExceeded) + batch success", steps: [.saveFailed(0, ck(.quotaExceeded)), .batchSucceeded],
            expected: .failed),
        Row(name: "refused (zoneNotFound) + batch success", steps: [.saveFailed(0, ck(.zoneNotFound)), .batchSucceeded],
            expected: .failed),
        // AMENDED (#442, deliberate): a refusal whose code does not say that
        // nothing was saved may have been saved (was: failed).
        Row(name: "refused (internalError) + batch success", steps: [.saveFailed(0, ck(.internalError)), .batchSucceeded],
            expected: .unconfirmed),
        Row(name: "refused (another domain) + batch success", steps: [.saveFailed(0, NSError(domain: "x", code: 1)), .batchSucceeded],
            expected: .unconfirmed),
        // AMENDED (#454, deliberate): a network code alone does not say that
        // nothing was saved; over a transport error that says that no
        // connection was made, it does.
        Row(name: "refused (networkFailure) + batch success", steps: [.saveFailed(0, ck(.networkFailure)), .batchSucceeded],
            expected: .unconfirmed),
        Row(name: "refused (networkFailure over cannotConnectToHost) + batch success",
            steps: [.saveFailed(0, ck(.networkFailure, ModifyOperationScript.url(.cannotConnectToHost))), .batchSucceeded], expected: .failed),
        Row(name: "refused (networkFailure over a timeout) + batch success",
            steps: [.saveFailed(0, ck(.networkFailure, ModifyOperationScript.url(.timedOut))), .batchSucceeded], expected: .unconfirmed),
        Row(name: "refused (serverRecordChanged over a timeout) + batch success",
            steps: [.saveFailed(0, ck(.serverRecordChanged, ModifyOperationScript.url(.timedOut))), .batchSucceeded], expected: .unconfirmed),
        // #454: a transport error of any other kind leaves a refusal open,
        // and so does a batch that leaves it open.
        Row(name: "refused (quotaExceeded over cannotParseResponse) + batch success",
            steps: [.saveFailed(0, ck(.quotaExceeded, ModifyOperationScript.url(.cannotParseResponse))), .batchSucceeded],
            expected: .unconfirmed),
        Row(name: "refused (quotaExceeded) + batch failure (networkFailure over a timeout)",
            steps: [.saveFailed(0, ck(.quotaExceeded)), .batchFailed(ck(.networkFailure, ModifyOperationScript.url(.timedOut)))],
            expected: .unconfirmed),
        Row(name: "refused (quotaExceeded) + batch failure (quotaExceeded)",
            steps: [.saveFailed(0, ck(.quotaExceeded)), .batchFailed(ck(.quotaExceeded))], expected: .failed),
        Row(name: "refused (internalError) + batch failure (quotaExceeded)",
            steps: [.saveFailed(0, ck(.internalError)), .batchFailed(ck(.quotaExceeded))], expected: .unconfirmed),
        Row(name: "already answered + batch success", steps: [.saveFailed(0, ck(.serverRecordChanged)), .batchSucceeded],
            expected: .alreadyAnswered),
        Row(name: "already answered + batch failure (networkFailure over a timeout)",
            steps: [.saveFailed(0, ck(.serverRecordChanged)), .batchFailed(ck(.networkFailure, ModifyOperationScript.url(.timedOut)))],
            expected: .alreadyAnswered),
        Row(name: "batch success with no per-record result", steps: [.batchSucceeded], expected: .unconfirmed),
        Row(name: "batch failure (serverResponseLost)", steps: [.batchFailed(ck(.serverResponseLost))], expected: .unconfirmed),
        // AMENDED (#454, deliberate): as the record's own.
        Row(name: "batch failure (networkUnavailable)", steps: [.batchFailed(ck(.networkUnavailable))], expected: .unconfirmed),
        Row(name: "batch failure (networkUnavailable over notConnectedToInternet)",
            steps: [.batchFailed(ck(.networkUnavailable, ModifyOperationScript.url(.notConnectedToInternet)))], expected: .failed),
        Row(name: "batch failure (zoneNotFound)", steps: [.batchFailed(ck(.zoneNotFound))], expected: .failed),
        // The live approvals database's refusal (it runs no decision yet).
        Row(name: "batch failure (invalidArguments)", steps: [.batchFailed(ck(.invalidArguments))], expected: .failed),
        Row(name: "batch failure (networkFailure over a timeout)",
            steps: [.batchFailed(ck(.networkFailure, ModifyOperationScript.url(.timedOut)))], expected: .unconfirmed),
        // AMENDED (#454, deliberate): as above.
        Row(name: "batch failure (networkFailure)", steps: [.batchFailed(ck(.networkFailure))], expected: .unconfirmed),
        Row(name: "batch failure (networkFailure over secureConnectionFailed)",
            steps: [.batchFailed(ck(.networkFailure, ModifyOperationScript.url(.secureConnectionFailed)))], expected: .unconfirmed),
        Row(name: "batch failure (serviceUnavailable)", steps: [.batchFailed(ck(.serviceUnavailable))], expected: .unconfirmed),
        Row(name: "batch failure (serverRejectedRequest)", steps: [.batchFailed(ck(.serverRejectedRequest))], expected: .unconfirmed),
        Row(name: "batch failure (internalError)", steps: [.batchFailed(ck(.internalError))], expected: .unconfirmed),
        Row(name: "saved + batch failure (internalError)", steps: [.saved(0), .batchFailed(ck(.internalError))],
            expected: .unconfirmed),
        // #442: a saved record is never said to be unsaved, whatever the batch.
        Row(name: "saved + batch failure (quotaExceeded)", steps: [.saved(0), .batchFailed(ck(.quotaExceeded))],
            expected: .unconfirmed),
        Row(name: "saved + batch failure (serverRecordChanged)", steps: [.saved(0), .batchFailed(ck(.serverRecordChanged))],
            expected: .unconfirmed),
        Row(name: "batch failure from another domain", steps: [.batchFailed(NSError(domain: "x", code: 1))],
            expected: .unconfirmed),
    ]

    @Test(arguments: rows)
    func aWriteHonoursTheRecordsOwnResult(_ row: Row) async {
        let database = ScriptedApprovalDatabase(ModifyOperationScript(row.steps))
        #expect(await CloudKitDecisionWriter(database: database).write(Self.decision) == row.expected)
    }

    /// The outcome is decided once, on the first batch result.
    @Test func aSecondBatchResultChangesNothing() async {
        let database = ScriptedApprovalDatabase(ModifyOperationScript([.saved(0), .batchSucceeded,
                                                                       .batchFailed(Self.ck(.quotaExceeded))]))
        #expect(await CloudKitDecisionWriter(database: database).write(Self.decision) == .saved)
    }

    // MARK: Through the inbox

    /// The whole phone half: an answer goes from the inbox through the
    /// signer and the real record and operation, and CloudKit's answer
    /// decides what it shows. The record's signature is one the Mac counts.
    @MainActor
    @Test(arguments: [(DecisionWriteOutcome.saved, RequestStatus.sent(.deny)),
                      (.alreadyAnswered, .answered)])
    func anAnswerTravelsTheRecordPath(_ outcome: DecisionWriteOutcome, _ expected: RequestStatus) async throws {
        let steps: [ModifyOperationScript.Step] = outcome == .saved
            ? [.saved(0), .batchSucceeded] : [.saveFailed(0, Self.ck(.serverRecordChanged)), .batchSucceeded]
        let database = ScriptedApprovalDatabase(ModifyOperationScript(steps))
        let clock = TestClock()
        let keys = PhoneKeyringTests.World()
        let publicKey = try #require(keys.keyring.makeProvisional(pinning: keys.mac))
        #expect(keys.keyring.commitProvisional(pinning: keys.mac))
        let inbox = RequestInbox(writer: CloudKitDecisionWriter(database: database), biometrics: ScriptedBiometricGate(),
                                 keyring: keys.keyring, clock: { clock.now })
        let request = RequestFixtures.request(5, createdAt: clock.now)
        inbox.receive([request])
        await inbox.deny(request.id)
        #expect(inbox.status(of: request.id) == expected)
        let record = try #require(database.submitted.first?.recordsToSave?.first)
        #expect(record.encryptedValues[Field.verdict.rawValue] as? String == "deny")
        #expect(record.encryptedValues[Field.promptID.rawValue] as? String == request.id.hex)
        let signature = try #require(record.encryptedValues[Field.signature.rawValue] as? Data)
        let decidedAt = try #require(record[Field.decidedAt.rawValue] as? Date)
        let read = try #require(PhoneDecision(promptID: request.id, verdict: .deny, decidedAt: decidedAt, signature: signature))
        #expect(MacCheck.verifies(read, copy: request, publicKey: publicKey))
    }

    // MARK: Behind the answer switch (#300)

    /// The live inbox's writer as its factory picks it: the CloudKit one,
    /// over the database it is handed, only with the switch on and a
    /// database; every other case gives the unsent writer, and the inbox
    /// over it is read only. Picking writes nothing.
    @MainActor
    @Test(arguments: [true, false], [true, false])
    func theLiveWriterNeedsTheSwitchAndADatabase(_ hasDatabase: Bool, _ switchOn: Bool) {
        let database = ScriptedApprovalDatabase(ModifyOperationScript([]))
        let writer: any DecisionWriter = RequestInbox.liveWriter(database: hasDatabase ? database : nil, answersOn: switchOn)
        let live: Bool = hasDatabase && switchOn
        #expect((writer is CloudKitDecisionWriter) == live)
        #expect((writer is UnsentDecisionWriter) == !live)
        if let cloudKit = writer as? CloudKitDecisionWriter {
            #expect(cloudKit.database as AnyObject === database, "over the database it was handed")
        }
        let inbox = RequestInbox(writer: writer, biometrics: ScriptedBiometricGate(), keyring: RequestFixtures.pairedKeyring())
        #expect(inbox.isReadOnly == !live)
        #expect(database.submitted.isEmpty)
        #expect(database.otherSubmissions == 0)
    }

    /// One prompt held by an inbox on the live writer with the switch on,
    /// over a scripted database, a paired software key and a gate that
    /// confirms.
    @MainActor
    struct SwitchedOn {
        let database: ScriptedApprovalDatabase
        let gate: ScriptedBiometricGate
        let keys: PhoneKeyringTests.World
        let publicKey: [UInt8]
        let clock: TestClock
        let request: PendingRequest
        let inbox: RequestInbox

        init(_ steps: [ModifyOperationScript.Step]) {
            let database = ScriptedApprovalDatabase(ModifyOperationScript(steps))
            let gate = ScriptedBiometricGate()
            let paired = DecisionSignerTests.paired()
            let clock = TestClock()
            let request = RequestFixtures.request(6, createdAt: clock.now)
            let inbox = RequestInbox(writer: RequestInbox.liveWriter(database: database, answersOn: true), biometrics: gate,
                                     keyring: paired.keys.keyring, clock: { clock.now })
            inbox.receive([request])
            self.database = database
            self.gate = gate
            self.keys = paired.keys
            self.publicKey = paired.publicKey
            self.clock = clock
            self.request = request
            self.inbox = inbox
        }

        func answer(_ verdict: ApprovalWire.Verdict) async {
            switch verdict {
            case .allow: await inbox.allow(request.id)
            case .deny: await inbox.deny(request.id)
            }
        }
    }

    /// Switch on: an answer is signed after a match of its own and saved as
    /// its prompt's ONE decision record, created, never an overwrite: the
    /// one save the live database admits (`isDecisionCreation`), named for
    /// the prompt in the approvals zone, with a 64-byte signature the Mac
    /// counts over the shared decision message. The screen reads Sent.
    @MainActor
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func anAnswerWithTheSwitchOnIsSavedOnceCreateOnly(_ verdict: ApprovalWire.Verdict) async throws {
        let world = SwitchedOn([.saved(0), .batchSucceeded])
        #expect(!world.inbox.isReadOnly)
        await world.answer(verdict)
        #expect(world.gate.requests == [RequestInbox.reason(for: verdict)], "one match, asked for this answer")
        #expect(world.gate.matches.count == 1)
        #expect(world.gate.matches.allSatisfy { !$0.isValid }, "the match ends with its answer")
        #expect(world.keys.enclave.signed.count == 1)
        #expect(world.database.submitted.count == 1)
        #expect(world.database.otherSubmissions == 0)
        let operation = try #require(world.database.submitted.first)
        #expect(CloudKitAlertSource.isDecisionCreation(operation), "the save the live database admits")
        #expect(operation.savePolicy == .ifServerRecordUnchanged)
        #expect(operation.recordIDsToDelete?.isEmpty ?? true)
        let records: [CKRecord] = try #require(operation.recordsToSave)
        try #require(records.count == 1)
        let record: CKRecord = records[0]
        #expect(record.recordType == ApprovalWire.RecordType.decision.rawValue)
        #expect(record.recordChangeTag == nil, "a new record")
        #expect(record.recordID.recordName == world.request.id.hex + "-decision")
        #expect(record.recordID.recordName == ApprovalWire.decisionRecordName(for: world.request.id))
        #expect(record.recordID.zoneID == CloudKitAlertSource.approvalsZoneID)
        #expect(record.recordID.zoneID.zoneName == ApprovalWire.zoneName)
        #expect(record.encryptedValues[Field.promptID.rawValue] as? String == world.request.id.hex)
        #expect(record.encryptedValues[Field.verdict.rawValue] as? String == verdict.rawValue)
        let signature = try #require(record.encryptedValues[Field.signature.rawValue] as? Data)
        #expect(signature.count == 64)
        #expect(signature.count == ApprovalSigning.signatureByteCount)
        let decidedAt = try #require(record[Field.decidedAt.rawValue] as? Date)
        let read = try #require(PhoneDecision(promptID: world.request.id, verdict: verdict, decidedAt: decidedAt, signature: signature))
        #expect(MacCheck.verifies(read, copy: world.request, publicKey: world.publicKey), "the Mac counts it")
        let status: RequestStatus = try #require(world.inbox.status(of: world.request.id))
        #expect(status == .sent(verdict))
        #expect(status.line(at: world.clock.now).text.hasPrefix("Sent — "))
    }

    /// Switch on: a decision saved already reads Answered, and nothing more
    /// is offered.
    @MainActor
    @Test func aDecisionSavedAlreadyReadsAnsweredWithTheSwitchOn() async throws {
        let world = SwitchedOn([.saveFailed(0, Self.ck(.serverRecordChanged)), .batchSucceeded])
        await world.answer(.allow)
        #expect(world.database.submitted.count == 1)
        let status: RequestStatus = try #require(world.inbox.status(of: world.request.id))
        #expect(status == .answered)
        #expect(status.line(at: world.clock.now).text.hasPrefix("Answered — "))
        #expect(status.answers.isEmpty)
    }

    /// Switch on: a refused record shows the unsent note, and both answers
    /// are on offer again.
    @MainActor
    @Test func aRefusedRecordReadsUnsentWithTheSwitchOn() async throws {
        let world = SwitchedOn([.saveFailed(0, Self.ck(.quotaExceeded)), .batchSucceeded])
        await world.answer(.deny)
        #expect(world.database.submitted.count == 1)
        let status: RequestStatus = try #require(world.inbox.status(of: world.request.id))
        #expect(status == .pending(until: world.request.expiresAt, note: .unsent))
        #expect(status.note?.text.hasPrefix("Unsent — ") == true)
        #expect(status.answers == ApprovalWire.Verdict.allCases)
    }

    /// Switch on: an answer iCloud did not confirm may have landed, so it is
    /// the only answer offered again (the other asks for no match), and its
    /// resend asks for a match of its own, is signed afresh and is saved by
    /// its own create-only request.
    @MainActor
    @Test func anUnconfirmedAnswerIsTheOnlyOneOfferedAgainWithTheSwitchOn() async throws {
        let world = SwitchedOn([.batchFailed(Self.ck(.serverResponseLost))])
        let held: RequestStatus = .pending(until: world.request.expiresAt, note: .unconfirmed(.allow))
        await world.answer(.allow)
        let first: RequestStatus = try #require(world.inbox.status(of: world.request.id))
        #expect(first == held)
        #expect(first.answers == [.allow], "only the same answer")
        await world.answer(.deny)
        #expect(world.gate.requests == [RequestInbox.allowReason], "Deny asks for no match")
        #expect(world.database.submitted.count == 1)
        await world.answer(.allow)
        #expect(world.gate.requests == [RequestInbox.allowReason, RequestInbox.allowReason], "a match of its own")
        #expect(world.gate.matches.count == 2)
        #expect(world.gate.matches.allSatisfy { !$0.isValid })
        #expect(world.keys.enclave.signed.count == 2, "signed afresh")
        #expect(world.database.submitted.count == 2)
        #expect(world.database.submitted.allSatisfy { CloudKitAlertSource.isDecisionCreation($0) })
        #expect(world.inbox.status(of: world.request.id) == held)
    }
}
