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
