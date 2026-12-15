// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import NapCatWire
import Testing
@testable import NapCat

/// #299: the record path's live database checks each operation it is
/// handed (`ApprovalRecordGuard`) and runs only a prompt's create-only save
/// and a prompt's retraction. The check is pure: these rows run it over
/// real operations, the writer's own among them. No container, no
/// database, nothing leaves the process.
struct ApprovalRecordGuardTests {
    struct Row: CustomTestStringConvertible, Sendable {
        let name: String
        let admitted: Bool
        let make: @Sendable () throws -> CKModifyRecordsOperation
        var testDescription: String { name }
    }

    static let prompt = TestPrompt()
    static var id: PromptID { prompt.promptID }
    static let other = PromptID(high: 0x0bad_cafe, low: 0x0000_0001)!

    static func recordID(_ name: String, zone: String = ApprovalWire.zoneName,
                         owner: String = CKCurrentUserDefaultName) -> CKRecord.ID {
        CKRecord.ID(recordName: name, zoneID: CKRecordZone.ID(zoneName: zone, ownerName: owner))
    }

    static func record(_ name: String, type: String = ApprovalWire.RecordType.prompt.rawValue, zone: String = ApprovalWire.zoneName,
                       owner: String = CKCurrentUserDefaultName) -> CKRecord {
        CKRecord(recordType: type, recordID: recordID(name, zone: zone, owner: owner))
    }

    /// The writer's own record for the test prompt.
    static func written() throws -> CKRecord { try #require(ApprovalRecordWriter.makePromptRecord(prompt)) }

    /// The writer's own operation, around these records and IDs.
    static func operation(saving records: [CKRecord], deleting doomed: [CKRecord.ID]) -> CKModifyRecordsOperation {
        ApprovalRecordWriter.makeOperation(saving: records, deleting: doomed) { _ in }
    }

    /// A save as a hand-built operation would carry it, under `policy`.
    static func save(_ records: [CKRecord], policy: CKModifyRecordsOperation.RecordSavePolicy) -> CKModifyRecordsOperation {
        let operation = CKModifyRecordsOperation(recordsToSave: records, recordIDsToDelete: nil)
        operation.savePolicy = policy
        return operation
    }

    /// The same record, as if the server had sent it: with a change tag
    /// (an existing record, not a new one). Its system fields are archived,
    /// the archive's tag pointed at a string the archive already holds, and
    /// the record read back.
    static func withChangeTag(_ record: CKRecord) throws -> CKRecord {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        var archive = try #require(try PropertyListSerialization.propertyList(from: coder.encodedData, format: nil) as? [String: Any])
        var top = try #require(archive["$top"] as? [String: Any])
        top["ETag"] = top["RecordType"]
        archive["$top"] = top
        let data = try PropertyListSerialization.data(fromPropertyList: archive, format: .binary, options: 0)
        let decoder = try NSKeyedUnarchiver(forReadingFrom: data)
        decoder.requiresSecureCoding = true
        let tagged = try #require(CKRecord(coder: decoder))
        decoder.finishDecoding()
        return tagged
    }

    static let rows: [Row] = [
        // Admitted: the record path's two operations, as the writer builds them.
        Row(name: "one new prompt record, saved create-only", admitted: true) { operation(saving: [try written()], deleting: []) },
        Row(name: "a deletion of that prompt's record", admitted: true) {
            operation(saving: [], deleting: [ApprovalRecordWriter.promptRecordID(id)])
        },
        Row(name: "that prompt's record with its decision record", admitted: true) {
            operation(saving: [], deleting: [ApprovalRecordWriter.promptRecordID(id), recordID(ApprovalWire.decisionRecordName(for: id))])
        },
        Row(name: "the same two, the decision record first", admitted: true) {
            operation(saving: [], deleting: [recordID(ApprovalWire.decisionRecordName(for: id)), ApprovalRecordWriter.promptRecordID(id)])
        },
        // Refused: everything else.
        Row(name: "nothing at all", admitted: false) { operation(saving: [], deleting: []) },
        Row(name: "two saves", admitted: false) { operation(saving: [try written(), record(other.hex)], deleting: []) },
        Row(name: "a save with a deletion", admitted: false) {
            operation(saving: [try written()], deleting: [ApprovalRecordWriter.promptRecordID(id)])
        },
        Row(name: "another record type", admitted: false) {
            operation(saving: [record(id.hex, type: ApprovalWire.RecordType.decision.rawValue)], deleting: [])
        },
        Row(name: "another zone", admitted: false) { operation(saving: [record(id.hex, zone: "other-zone")], deleting: []) },
        Row(name: "another owner", admitted: false) { operation(saving: [record(id.hex, owner: "someone-else")], deleting: []) },
        Row(name: "a name of 31 digits", admitted: false) { operation(saving: [record(String(id.hex.dropLast()))], deleting: []) },
        Row(name: "a name of 33 digits", admitted: false) { operation(saving: [record(id.hex + "0")], deleting: []) },
        Row(name: "an uppercase name", admitted: false) { operation(saving: [record(id.hex.uppercased())], deleting: []) },
        Row(name: "an all-zero name", admitted: false) {
            operation(saving: [record(String(repeating: "0", count: ApprovalWire.promptIDHexDigits))], deleting: [])
        },
        Row(name: "a record with a change tag", admitted: false) { operation(saving: [try withChangeTag(try written())], deleting: []) },
        Row(name: "saved under allKeys", admitted: false) { save([try written()], policy: .allKeys) },
        Row(name: "saved under changedKeys", admitted: false) { save([try written()], policy: .changedKeys) },
        Row(name: "three deletions", admitted: false) {
            operation(saving: [], deleting: [ApprovalRecordWriter.promptRecordID(id), recordID(ApprovalWire.decisionRecordName(for: id)),
                                             ApprovalRecordWriter.promptRecordID(other)])
        },
        Row(name: "a decision record alone", admitted: false) {
            operation(saving: [], deleting: [recordID(ApprovalWire.decisionRecordName(for: id))])
        },
        Row(name: "a prompt's record with another prompt's decision record", admitted: false) {
            operation(saving: [], deleting: [ApprovalRecordWriter.promptRecordID(id), recordID(ApprovalWire.decisionRecordName(for: other))])
        },
        Row(name: "a prompt's record twice", admitted: false) {
            operation(saving: [], deleting: [ApprovalRecordWriter.promptRecordID(id), ApprovalRecordWriter.promptRecordID(id)])
        },
        Row(name: "two prompts' records", admitted: false) {
            operation(saving: [], deleting: [ApprovalRecordWriter.promptRecordID(id), ApprovalRecordWriter.promptRecordID(other)])
        },
        Row(name: "a deletion in another zone", admitted: false) { operation(saving: [], deleting: [recordID(id.hex, zone: "other-zone")]) },
        Row(name: "a deletion for another owner", admitted: false) {
            operation(saving: [], deleting: [recordID(id.hex, owner: "someone-else")])
        },
        Row(name: "a pairing record's name (64 digits)", admitted: false) {
            operation(saving: [], deleting: [recordID(String(repeating: "ab", count: 32))])
        },
    ]

    @Test(arguments: rows)
    func theCheckAdmitsOnlyThePromptsTwoOperations(_ row: Row) throws {
        let operation = try row.make()
        #expect(ApprovalRecordGuard.admits(operation) == row.admitted)
    }

    /// Vacuity: each refused row changes one thing from an admitted one, and
    /// the change-tag fixture really carries a tag.
    @Test func theFixturesAreWhatTheyClaim() throws {
        let written = try Self.written()
        #expect(written.recordChangeTag == nil, "the writer's record is new")
        let tagged = try Self.withChangeTag(written)
        #expect(tagged.recordChangeTag != nil, "the fixture carries a change tag")
        #expect(tagged.recordType == written.recordType && tagged.recordID == written.recordID)
        #expect(ApprovalRecordGuard.admits(Self.operation(saving: [Self.record(Self.id.hex)], deleting: [])),
                "a bare record of the right type, zone and name is admitted: the rows change one thing each")
        #expect(Self.rows.filter(\.admitted).count == 4 && Self.rows.count == 25)
    }

    /// A refusal is never run: the operation's own result block is told
    /// `invalidArguments`, once, which the record path reads as refused.
    @Test func aRefusalTellsTheOperationInvalidArguments() throws {
        let log = RecordPathLog()
        let operation = ApprovalRecordWriter.makeOperation(saving: [try Self.written(), Self.record(Self.other.hex)], deleting: []) {
            log.note($0)
        }
        #expect(!ApprovalRecordGuard.admits(operation))
        ApprovalRecordGuard.refuse(operation)
        #expect(log.all == [.refused("invalidArguments (12)")])
    }

    // MARK: - The read shape (#308)

    struct FetchRow: CustomTestStringConvertible, Sendable {
        let name: String
        let admitted: Bool
        let make: @Sendable () -> CKFetchRecordsOperation
        var testDescription: String { name }
    }

    /// A decision record's ID, as the phone names it.
    static func decisionID(_ id: PromptID, zone: String = ApprovalWire.zoneName,
                           owner: String = CKCurrentUserDefaultName) -> CKRecord.ID {
        recordID(ApprovalWire.decisionRecordName(for: id), zone: zone, owner: owner)
    }

    /// `n` distinct prompts.
    static func prompts(_ n: Int) -> [PromptID] { (1...n).map { PromptID(high: 0xF0, low: UInt64($0))! } }

    /// A fetch of exactly these IDs, as a hand-built operation would carry them.
    static func fetch(_ ids: [CKRecord.ID]) -> CKFetchRecordsOperation { CKFetchRecordsOperation(recordIDs: ids) }

    static let fetchRows: [FetchRow] = [
        // Admitted: the writer's own fetch, of one, two and 256 decision records.
        FetchRow(name: "one decision record", admitted: true) {
            ApprovalRecordWriter.makeDecisionFetchOperation(promptIDs: [id]) { _ in } },
        FetchRow(name: "two decision records", admitted: true) {
            ApprovalRecordWriter.makeDecisionFetchOperation(promptIDs: [id, other]) { _ in } },
        FetchRow(name: "256 decision records", admitted: true) {
            ApprovalRecordWriter.makeDecisionFetchOperation(promptIDs: prompts(256)) { _ in } },
        // Refused: everything else, one change each.
        FetchRow(name: "no IDs at all", admitted: false) { CKFetchRecordsOperation() },
        FetchRow(name: "no ID", admitted: false) { fetch([]) },
        FetchRow(name: "257 decision records", admitted: false) { fetch(prompts(257).map { decisionID($0) }) },
        FetchRow(name: "a duplicate", admitted: false) { fetch([decisionID(id), decisionID(id)]) },
        FetchRow(name: "a prompt's own name", admitted: false) { fetch([recordID(id.hex)]) },
        FetchRow(name: "a pairing record's name (64 digits)", admitted: false) { fetch([recordID(String(repeating: "ab", count: 32))]) },
        FetchRow(name: "a decision name over uppercase hex", admitted: false) { fetch([recordID(id.hex.uppercased() + "-decision")]) },
        FetchRow(name: "a decision name over 31 digits", admitted: false) { fetch([recordID(String(id.hex.dropLast()) + "-decision")]) },
        FetchRow(name: "a decision name over 33 digits", admitted: false) { fetch([recordID(id.hex + "0-decision")]) },
        FetchRow(name: "a decision name over the all-zero ID", admitted: false) {
            fetch([recordID(String(repeating: "0", count: ApprovalWire.promptIDHexDigits) + "-decision")]) },
        FetchRow(name: "another suffix", admitted: false) { fetch([recordID(id.hex + "-answer")]) },
        FetchRow(name: "the suffix twice", admitted: false) { fetch([recordID(id.hex + "-decision-decision")]) },
        FetchRow(name: "another zone", admitted: false) { fetch([decisionID(id, zone: "other-zone")]) },
        FetchRow(name: "another owner", admitted: false) { fetch([decisionID(id, owner: "someone-else")]) },
        FetchRow(name: "one bad name among good ones", admitted: false) {
            fetch([decisionID(id), recordID(other.hex), decisionID(other)]) },
    ]

    @Test(arguments: fetchRows)
    func theCheckAdmitsOnlyTheReadShape(_ row: FetchRow) {
        #expect(ApprovalRecordGuard.admits(row.make()) == row.admitted)
    }

    /// Vacuity: the admitted fetches are the IDs the refused rows change,
    /// and every prompt the intake can hold fits one fetch.
    @Test func theReadShapeFixturesAreWhatTheyClaim() {
        #expect(ApprovalRecordGuard.admits(Self.fetch([Self.decisionID(Self.id)])), "a hand-built fetch of the same ID is admitted")
        #expect(ApprovalRecordGuard.admits(Self.fetch(Self.prompts(256).map { Self.decisionID($0) })))
        #expect(Self.fetchRows.filter(\.admitted).count == 3 && Self.fetchRows.count == 18)
        #expect(ApprovalIntake.maxPrompts <= ApprovalRecordGuard.decisionFetchLimit)
    }

    // MARK: - The stop's read (stop remote control)

    static var stopID: CKRecord.ID { CloudKitReplyRecords.stopRecordID }

    /// The stop record's one ID, beside decision records or alone, at most
    /// once; nothing else of the stop's.
    static let stopFetchRows: [FetchRow] = [
        // Admitted: the stop-only fetch, and a decision fetch naming the stop.
        FetchRow(name: "the stop-only fetch", admitted: true) { CloudKitReplyRecords.makeStopFetchOperation { _ in } },
        FetchRow(name: "the stop alone, hand-built", admitted: true) { fetch([stopID]) },
        FetchRow(name: "a decision fetch naming the stop", admitted: true) {
            ApprovalRecordWriter.makeDecisionFetchOperation(promptIDs: [id, other]) { _ in } },
        FetchRow(name: "the stop first, then a decision record", admitted: true) { fetch([stopID, decisionID(id)]) },
        FetchRow(name: "256 decision records and the stop", admitted: true) {
            ApprovalRecordWriter.makeDecisionFetchOperation(promptIDs: prompts(256)) { _ in } },
        // Refused: one change each.
        FetchRow(name: "the stop twice", admitted: false) { fetch([stopID, stopID]) },
        FetchRow(name: "the stop twice beside a decision record", admitted: false) { fetch([decisionID(id), stopID, stopID]) },
        FetchRow(name: "257 decision records and the stop", admitted: false) { fetch(prompts(257).map { decisionID($0) } + [stopID]) },
        FetchRow(name: "the stop's name in another zone", admitted: false) { fetch([recordID(stopID.recordName, zone: "other-zone")]) },
        FetchRow(name: "the stop's name under another owner", admitted: false) {
            fetch([recordID(stopID.recordName, owner: "someone-else")]) },
        FetchRow(name: "the stop's name in another zone beside a decision record", admitted: false) {
            fetch([decisionID(id), recordID(stopID.recordName, zone: "other-zone")]) },
        FetchRow(name: "the stop's name in the default zone", admitted: false) { fetch([CKRecord.ID(recordName: stopID.recordName)]) },
        FetchRow(name: "the stop's name with a suffix", admitted: false) { fetch([recordID(stopID.recordName + "-x")]) },
        FetchRow(name: "the stop's name uppercased", admitted: false) { fetch([recordID(stopID.recordName.uppercased())]) },
        FetchRow(name: "the stop beside a prompt's own name", admitted: false) { fetch([stopID, recordID(id.hex)]) },
        FetchRow(name: "the stop beside a pairing record's name", admitted: false) {
            fetch([stopID, recordID(String(repeating: "ab", count: 32))]) },
    ]

    @Test(arguments: stopFetchRows)
    func theCheckAdmitsTheStopsReadAlone(_ row: FetchRow) {
        #expect(ApprovalRecordGuard.admits(row.make()) == row.admitted)
    }

    /// Vacuity: the stop rows change one thing each from an admitted one.
    @Test func theStopFixturesAreWhatTheyClaim() {
        #expect(Self.stopFetchRows.filter(\.admitted).count == 5 && Self.stopFetchRows.count == 16)
        #expect(Self.stopID.recordName == ReplyWire.remoteStopName && Self.stopID.zoneID.zoneName == ApprovalWire.zoneName)
        #expect(ApprovalRecordGuard.admits(Self.fetch(Self.prompts(256).map { Self.decisionID($0) } + [Self.stopID])))
        #expect(ApprovalRecordGuard.isStopRecord(Self.stopID) && !ApprovalRecordGuard.isDecisionRecord(Self.stopID))
    }

    /// A save under the stop's name is refused, whatever it holds: the Mac
    /// never writes the stop record.
    @Test func noSaveUnderTheStopsNameIsAdmitted() throws {
        let stopRecord = CKRecord(recordType: ReplyWire.RecordType.remoteStop.rawValue, recordID: Self.stopID)
        let asPrompt = CKRecord(recordType: ApprovalWire.RecordType.prompt.rawValue, recordID: Self.stopID)
        for (name, operation) in [("the stop record, create-only", Self.operation(saving: [stopRecord], deleting: [])),
                                  ("a prompt's type under the stop's name", Self.operation(saving: [asPrompt], deleting: [])),
                                  ("the stop record beside a prompt", Self.operation(saving: [try Self.written(), stopRecord], deleting: [])),
                                  ("the stop record, written over", Self.save([stopRecord], policy: .allKeys))] {
            #expect(!ApprovalRecordGuard.admits(operation), "\(name)")
        }
    }

    /// The stop record's deletion, its own shape: nothing saved and exactly
    /// the stop's one ID, compared whole; nothing beside it, never twice.
    @Test func theCheckAdmitsTheStopsDeletionAlone() throws {
        let stopRecord = CKRecord(recordType: ReplyWire.RecordType.remoteStop.rawValue, recordID: Self.stopID)
        let admitted: [(String, CKModifyRecordsOperation)] = [
            ("the one deletion's builder", CloudKitReplyRecords.makeStopDeletionOperation { _ in }),
            ("hand-built, nothing saved", CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: [Self.stopID])),
        ]
        let refused: [(String, CKModifyRecordsOperation)] = [
            ("the stop and a prompt's record", Self.operation(saving: [], deleting: [Self.stopID, ApprovalRecordWriter.promptRecordID(Self.id)])),
            ("a prompt's record and the stop", Self.operation(saving: [], deleting: [ApprovalRecordWriter.promptRecordID(Self.id), Self.stopID])),
            ("the stop and a decision record", Self.operation(saving: [], deleting: [Self.stopID, Self.decisionID(Self.id)])),
            ("the stop and a pairing record", Self.operation(saving: [], deleting: [Self.stopID, Self.recordID(String(repeating: "ab", count: 32))])),
            ("the stop twice", Self.operation(saving: [], deleting: [Self.stopID, Self.stopID])),
            ("the stop with a prompt's save", Self.operation(saving: [try Self.written()], deleting: [Self.stopID])),
            ("the stop with the stop saved", Self.operation(saving: [stopRecord], deleting: [Self.stopID])),
            ("the stop's name in another zone", Self.operation(saving: [], deleting: [Self.recordID(Self.stopID.recordName, zone: "other-zone")])),
            ("the stop's name under another owner", Self.operation(saving: [], deleting: [Self.recordID(Self.stopID.recordName, owner: "someone-else")])),
            ("the stop's name in the default zone", Self.operation(saving: [], deleting: [CKRecord.ID(recordName: Self.stopID.recordName)])),
            ("the stop's name with a suffix", Self.operation(saving: [], deleting: [Self.recordID(Self.stopID.recordName + "-x")])),
        ]
        for (name, operation) in admitted { #expect(ApprovalRecordGuard.admits(operation), "\(name)") }
        for (name, operation) in refused { #expect(!ApprovalRecordGuard.admits(operation), "\(name)") }
        #expect(!ApprovalRecordGuard.isRetraction([Self.stopID]), "the retraction's shape is not the stop's")
        #expect(!PairingRecordGuard.admits(CloudKitReplyRecords.makeStopDeletionOperation { _ in }), "the pairing check refuses it")
    }

    /// A refused fetch is never run: its own result block is told
    /// `invalidArguments`, once, which the round reads as refused; over a
    /// database the test holds, it is never kept.
    @Test func aRefusedFetchReadsRefusedAndIsNeverKept() throws {
        let rounds = ApprovalsInbox<DecisionRound>()
        let database = HeldApprovalDatabase(checked: true, reshapeFetch: { $0.recordIDs = ($0.recordIDs ?? []) + [Self.recordID(Self.other.hex)] })
        ApprovalRecordWriter(database: { database }, audit: { _ in }).fetchDecisions(of: [Self.id]) { rounds.put($0) }
        #expect(database.fetches.isEmpty, "never kept")
        let round = try #require(rounds.all.first)
        #expect(rounds.all.count == 1 && round.readings == [Self.id: .refused])
        // Control: the same fetch, unchanged, is kept.
        let control = HeldApprovalDatabase(checked: true)
        ApprovalRecordWriter(database: { control }, audit: { _ in }).fetchDecisions(of: [Self.id]) { _ in }
        #expect(control.fetches.count == 1)
    }

    /// The live database's `submit`, as it is pinned (its check, then the
    /// add), over a database the test holds: an operation off the list
    /// reaches the writer as refused with `invalidArguments`, and is never
    /// kept.
    @Test func anOperationOffTheListReachesTheWriterAsRefused() throws {
        let database = HeldApprovalDatabase(checked: true, reshape: { $0.savePolicy = .allKeys })
        let log = RecordPathLog()
        let writer = ApprovalRecordWriter(database: { database }, audit: { log.audit($0) })
        let prompt = TestPrompt()
        writer.write(prompt) { log.note($0) }
        #expect(log.all == [.refused("invalidArguments (12)")])
        #expect(log.audits == ["prompt=\(prompt.promptID.hex) record.write.refused invalidArguments (12)"])
        #expect(database.all.isEmpty, "never kept")
        // Control: the same write, unchanged, is kept.
        let control = HeldApprovalDatabase(checked: true)
        ApprovalRecordWriter(database: { control }, audit: { _ in }).write(prompt) { _ in }
        #expect(control.saves.count == 1)
    }
}
