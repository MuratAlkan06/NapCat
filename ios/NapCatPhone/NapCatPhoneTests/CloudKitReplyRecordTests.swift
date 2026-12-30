import CloudKit
import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

/// F4.1 replies on the phone (#362): the reply records, each read and
/// written as the shape table of the twin suite (`ReplyWireContractTests
/// .recordShapes`) says, field for field: type, zone and name read
/// together; bytes bounded at the read; an empty label, context or reply
/// digest spelled by its absence; the reply and the stop saved create-only.
/// CKRecords are plain values and the operations real ones, their callbacks
/// fired by hand. No container, no database, nothing leaves the process.
@Suite struct CloudKitReplyRecordTests {
    typealias Shape = ReplyWireContractTests.ShapeRow
    static let zone = CKRecordZone.ID(zoneName: ReplyWire.zoneName, ownerName: CKCurrentUserDefaultName)
    static let slot: [UInt8] = Array(0x01...0x10)

    /// A field's good value, by row: the shape's most bytes but for the
    /// label and the context (their usual size), the wire's tokens, whole
    /// seconds.
    static func good(_ row: Shape) -> CKRecordValue {
        switch row.kind {
        case .int: return ReplyWire.wireVersion as NSNumber
        case .date: return Date(timeIntervalSince1970: row.field == "expires" ? 1_800_000_600 : 1_800_000_000) as NSDate
        case .token:
            switch (row.record, row.field) {
            case (.offer, "kind"): return ReplyWire.OfferKind.idle.token as NSString
            case (.offer, "contextState"): return ReplyWire.ContextState.shown.token as NSString
            case (.reply, "kind"): return ReplyWire.ReplyKind.text.token as NSString
            default: return ReplyWire.StatusCode.withdrawn.token as NSString
            }
        case .bytes:
            let count: Int = row.field == "label" ? 5 : row.field == "context" ? 18 : row.most
            return Data(repeating: 0x61, count: count) as NSData
        }
    }

    /// A record of `type` under `name`, each row's value set as the row
    /// says (encrypted or not), with `change` applied to it last.
    static func record(_ type: ReplyWire.RecordType, name: String? = nil, recordType: String? = nil, zone: CKRecordZone.ID = zone,
                       change: (CKRecord) -> Void = { _ in }) -> CKRecord {
        let recordName: String = name ?? ReplyWire.name(of: type == .status ? .status(slot: slot) : .offer(slot: slot)) ?? ""
        let record = CKRecord(recordType: recordType ?? type.rawValue, recordID: CKRecord.ID(recordName: recordName, zoneID: zone))
        for row in ReplyWireContractTests.shapes(of: type) {
            if row.encrypted {
                record.encryptedValues[row.field] = good(row)
            } else {
                record[row.field] = good(row)
            }
        }
        change(record)
        return record
    }

    /// Reads `record` with the reader for its row's record type.
    static func reads(_ record: CKRecord, as type: ReplyWire.RecordType) -> Bool {
        switch type {
        case .offer: CloudKitReplyRecords.offerClaim(from: record) != nil
        case .status: CloudKitReplyRecords.statusClaim(from: record) != nil
        case .reply, .remoteStop: false
        }
    }

    // MARK: Reading, from the table

    /// A record holding every field as the table says reads, with the slot
    /// from its name and each value as stored.
    @Test func aWellFormedRecordReads() throws {
        let offer = try #require(CloudKitReplyRecords.offerClaim(from: Self.record(.offer)))
        #expect(offer.slot == Self.slot && offer.wireVersion == 1 && offer.kind == .idle && offer.contextState == .shown)
        #expect(offer.minted == 1_800_000_000 && offer.expires == 1_800_000_600)
        #expect(offer.pairing == [UInt8](repeating: 0x61, count: 32) && offer.signature == Data(repeating: 0x61, count: 64))
        #expect(offer.label == [UInt8](repeating: 0x61, count: 5) && offer.contextBytes == [UInt8](repeating: 0x61, count: 18))
        let status = try #require(CloudKitReplyRecords.statusClaim(from: Self.record(.status)))
        #expect(status.slot == Self.slot && status.code == .withdrawn && status.time == 1_800_000_000)
        #expect(status.reply == [UInt8](repeating: 0x61, count: 32))
    }

    /// Each field, row by row: absent (required, or empty for the three that
    /// spell empty by absence), present empty, stored the other way, of
    /// another kind, and for bytes one under and one over its bound.
    @Test(arguments: ReplyWireContractTests.recordShapes.filter { $0.record == .offer || $0.record == .status })
    func eachFieldIsReadStrictly(_ row: Shape) {
        let kind: ReplyWire.RecordType = row.record
        let absent = Self.record(kind) { record in
            if row.encrypted { record.encryptedValues[row.field] = nil } else { record[row.field] = nil }
        }
        #expect(Self.reads(absent, as: kind) == row.absentIsEmpty, "absent")
        let flipped = Self.record(kind) { record in
            if row.encrypted {
                record.encryptedValues[row.field] = nil
                record[row.field] = Self.good(row)
            } else {
                record[row.field] = nil
                record.encryptedValues[row.field] = Self.good(row)
            }
        }
        #expect(!Self.reads(flipped, as: kind), "stored \(row.encrypted ? "in the clear" : "encrypted")")
        let others: [CKRecordValue] = switch row.kind {
        case .int: ["x" as NSString, Date(timeIntervalSince1970: 1) as NSDate, Data([1]) as NSData]
        case .token: [42 as NSNumber, Date(timeIntervalSince1970: 1) as NSDate, Data([1]) as NSData]
        case .date: [42 as NSNumber, "x" as NSString, Data([1]) as NSData]
        case .bytes: [42 as NSNumber, "x" as NSString, Date(timeIntervalSince1970: 1) as NSDate]
        }
        for other in others {
            let mistyped = Self.record(kind) { record in
                if row.encrypted { record.encryptedValues[row.field] = other } else { record[row.field] = other }
            }
            #expect(!Self.reads(mistyped, as: kind), "another kind: \(other)")
        }
        guard row.kind == .bytes else { return }
        let empty = Self.record(kind) { $0.encryptedValues[row.field] = Data() as NSData }
        #expect(!Self.reads(empty, as: kind), "present and empty")
        for count in [row.least, row.most] {
            let fits = Self.record(kind) { $0.encryptedValues[row.field] = Data(repeating: 0x61, count: count) as NSData }
            #expect(Self.reads(fits, as: kind), "\(count) bytes")
        }
        for count in [row.least - 1, row.most + 1] {
            let off = Self.record(kind) { $0.encryptedValues[row.field] = Data(repeating: 0x61, count: count) as NSData }
            #expect(!Self.reads(off, as: kind), "\(count) bytes")
        }
    }

    /// Every offer and status field is covered by the table, each once.
    @Test func theTableCoversEveryReadField() {
        let offer = ReplyWireContractTests.shapes(of: .offer).map(\.field)
        let status = ReplyWireContractTests.shapes(of: .status).map(\.field)
        #expect(offer == ReplyWire.OfferField.allCases.map(\.rawValue) && status == ReplyWire.StatusField.allCases.map(\.rawValue))
    }

    /// Any other key, in the clear or encrypted, is refused.
    @Test func anotherKeyIsRefused() {
        for type in [ReplyWire.RecordType.offer, .status] {
            #expect(!Self.reads(Self.record(type) { $0["note"] = "x" as NSString }, as: type))
            #expect(!Self.reads(Self.record(type) { $0.encryptedValues["note"] = "x" as NSString }, as: type))
            #expect(Self.reads(Self.record(type), as: type), "the control reads")
        }
    }

    /// Times are whole seconds from 0 to 2^53; a fraction or a value outside
    /// is refused.
    @Test func timesAreWholeSeconds() {
        let fields: [(ReplyWire.RecordType, String)] = [(.offer, "minted"), (.offer, "expires"), (.status, "time")]
        for (type, field) in fields {
            for (seconds, reads) in [(1_800_000_000.0, true), (0.0, true), (9_007_199_254_740_992.0, true), (1_800_000_000.5, false),
                                     (-1.0, false), (9_007_199_254_740_994.0, false)] {
                let record = Self.record(type) { $0[field] = Date(timeIntervalSince1970: seconds) as NSDate }
                #expect(Self.reads(record, as: type) == reads, "\(type.rawValue).\(field) at \(seconds)")
            }
        }
    }

    /// Tokens are read byte for byte by the wire's own `read`: any other
    /// spelling is refused.
    @Test func tokensAreReadByTheWire() {
        let rows: [(ReplyWire.RecordType, String, Bool, [String])] = [
            (.offer, "kind", false, ["Idle", "idle ", "text", ""]),
            (.offer, "contextState", true, ["Shown", "hidden", "suppress", ""]),
            (.status, "code", true, ["Delivered", "delivered ", "ok", ""]),
        ]
        for (type, field, encrypted, spellings) in rows {
            for spelling in spellings {
                let record = Self.record(type) {
                    if encrypted { $0.encryptedValues[field] = spelling as NSString } else { $0[field] = spelling as NSString }
                }
                #expect(!Self.reads(record, as: type), "\(field) \(spelling.debugDescription)")
            }
        }
    }

    /// A suppressed context is absent: a suppressed offer that carries one
    /// is refused.
    @Test func aSuppressedContextIsAbsent() throws {
        let suppressed = Self.record(.offer) {
            $0.encryptedValues["contextState"] = ReplyWire.ContextState.suppressed.token as NSString
            $0.encryptedValues["context"] = nil
        }
        #expect(try #require(CloudKitReplyRecords.offerClaim(from: suppressed)).contextBytes.isEmpty)
        let carrying = Self.record(.offer) { $0.encryptedValues["contextState"] = ReplyWire.ContextState.suppressed.token as NSString }
        #expect(CloudKitReplyRecords.offerClaim(from: carrying) == nil)
    }

    // MARK: Type, zone and name together

    /// An offer only from a ReplyOffer under an offer's name, a status only
    /// from a ReplyStatus under a status name, in the approvals zone; the
    /// slot from the name alone.
    @Test func typeZoneAndNameAreReadTogether() throws {
        let hex = "0123456789abcdeffedcba9876543210"
        let offerRows: [(String, CKRecord, Bool)] = [
            ("the offer", Self.record(.offer, name: hex), true),
            ("under a status name", Self.record(.offer, name: hex + "-status"), false),
            ("under a reply name", Self.record(.offer, name: hex + "-reply"), false),
            ("under the stop's name", Self.record(.offer, name: ReplyWire.remoteStopName), false),
            ("a prompt's type under a 32-digit name", Self.record(.offer, name: hex, recordType: ApprovalWire.RecordType.prompt.rawValue), false),
            ("a status's type", Self.record(.offer, name: hex, recordType: ReplyWire.RecordType.status.rawValue), false),
            ("another zone", Self.record(.offer, name: hex, zone: CKRecordZone.ID(zoneName: "other-zone-v1", ownerName: CKCurrentUserDefaultName)),
             false),
            ("the default zone", Self.record(.offer, name: hex, zone: CKRecordZone.default().zoneID), false),
            ("the zero slot", Self.record(.offer, name: String(repeating: "0", count: 32)), false),
            ("an uppercase digit", Self.record(.offer, name: "0123456789ABCDEFfedcba9876543210"), false),
            ("another ending", Self.record(.offer, name: hex + "-decision"), false),
            ("a prompt's decision name", Self.record(.offer, name: hex + "-decision"), false),
        ]
        for (name, record, reads) in offerRows {
            #expect((CloudKitReplyRecords.offerClaim(from: record) != nil) == reads, "offer: \(name)")
        }
        #expect(CloudKitReplyRecords.offerClaim(from: Self.record(.offer, name: hex))?.slot == ReplyWireContractTests.bytes(hex))
        let statusRows: [(String, CKRecord, Bool)] = [
            ("the status", Self.record(.status, name: hex + "-status"), true),
            ("under an offer's name", Self.record(.status, name: hex), false),
            ("under a reply name", Self.record(.status, name: hex + "-reply"), false),
            ("an offer's type", Self.record(.status, name: hex + "-status", recordType: ReplyWire.RecordType.offer.rawValue), false),
            ("another zone", Self.record(.status, name: hex + "-status", zone: CKRecordZone.default().zoneID), false),
        ]
        for (name, record, reads) in statusRows {
            #expect((CloudKitReplyRecords.statusClaim(from: record) != nil) == reads, "status: \(name)")
        }
        #expect(CloudKitReplyRecords.statusClaim(from: Self.record(.status, name: hex + "-status"))?.slot == ReplyWireContractTests.bytes(hex))
    }

    /// An offer is no prompt: the prompt reader refuses an offer record,
    /// and the offer reader a prompt record under a prompt's name.
    @Test func anOfferIsNoPromptAndAPromptNoOffer() throws {
        let hex = "0123456789abcdeffedcba9876543210"
        #expect(CloudKitAlertSource.pendingRequest(from: Self.record(.offer, name: hex)) == nil)
        let prompt = CKRecord(recordType: ApprovalWire.RecordType.prompt.rawValue, recordID: CKRecord.ID(recordName: hex, zoneID: Self.zone))
        for field in ApprovalWire.PromptField.allCases {
            prompt[field.rawValue] = "x" as NSString
        }
        #expect(CloudKitReplyRecords.offerClaim(from: prompt) == nil && CloudKitReplyRecords.statusClaim(from: prompt) == nil)
    }

    // MARK: Writing the reply

    static let reply = SignedReply(slot: slot, decided: Date(timeIntervalSince1970: 1_800_000_123), text: Array("Run the tests again, please.".utf8),
                                   textDigest: [UInt8](repeating: 3, count: 32), signature: Data(repeating: 4, count: 64))!

    /// The reply record is the wire's, field for field as the table says:
    /// the text in the encrypted values as the draft's exact bytes, under
    /// the slot's reply name in the approvals zone.
    @Test func theReplyRecordIsTheWiresFromTheTable() throws {
        let record = try #require(CloudKitReplyRecords.makeReplyRecord(Self.reply))
        #expect(record.recordType == ReplyWire.RecordType.reply.rawValue)
        #expect(record.recordID.recordName == ReplyWire.name(of: .reply(slot: Self.slot)) && record.recordID.zoneID == Self.zone)
        let hidden = Set(record.encryptedValues.allKeys())
        let clear = Set(record.allKeys()).subtracting(hidden)
        for row in ReplyWireContractTests.shapes(of: .reply) {
            #expect(row.encrypted ? hidden.contains(row.field) : clear.contains(row.field), "\(row.field)")
        }
        #expect(hidden.union(clear) == Set(ReplyWireContractTests.shapes(of: .reply).map(\.field)), "every field, nothing else")
        #expect(record.encryptedValues["text"] as? Data == Data(Self.reply.text))
        #expect(record.encryptedValues["signature"] as? Data == Self.reply.signature)
        #expect(record.encryptedValues["kind"] as? String == "text")
        #expect(record["wireVersion"] as? Int == 1 && record["decided"] as? Date == Self.reply.decided)
        #expect(record["text"] == nil, "never in the clear")
        let longest = try #require(SignedReply(slot: Self.slot, decided: Self.reply.decided, text: [UInt8](repeating: 0x61, count: 8_192),
                                               textDigest: Self.reply.textDigest, signature: Self.reply.signature))
        #expect((try #require(CloudKitReplyRecords.makeReplyRecord(longest))).encryptedValues["text"] as? Data
            == Data(repeating: 0x61, count: 8_192))
    }

    /// The save is create-only: one record, none deleted, never an
    /// overwrite. Handed to the live database's creation checks (#368), a
    /// reply's save is admitted as a reply's alone and the stop's as the
    /// stop's alone; neither as a pairing response's or a decision's.
    @Test func theSavesAreCreateOnlyAndEachIsAdmittedByItsOwnCheck() throws {
        let replyRecord = try #require(CloudKitReplyRecords.makeReplyRecord(Self.reply))
        let stopRecord = CloudKitReplyRecords.makeStopRecord()
        for record in [replyRecord, stopRecord] {
            let operation = CloudKitReplyRecords.makeCreateOperation(record) { _ in }
            #expect(operation.savePolicy == .ifServerRecordUnchanged && operation.isAtomic)
            #expect(operation.recordsToSave?.count == 1 && operation.recordsToSave?.first === record)
            #expect(operation.recordIDsToDelete?.isEmpty ?? true)
            #expect(record.recordChangeTag == nil)
            #expect(!CloudKitAlertSource.isPairingResponseCreation(operation), "\(record.recordType)")
            #expect(!CloudKitAlertSource.isDecisionCreation(operation), "\(record.recordType)")
            #expect(CloudKitAlertSource.isReplyCreation(operation) == (record === replyRecord), "\(record.recordType)")
            #expect(CloudKitAlertSource.isStopCreation(operation) == (record === stopRecord), "\(record.recordType)")
        }
    }

    /// What each CloudKit answer to a reply's save means: the record's own
    /// result first; a reply saved already under the name is `taken`.
    @Test func eachAnswerToAReplysSaveMeansOneOutcome() async throws {
        let ck = { (code: CKError.Code) in ModifyOperationScript.ck(code) }
        let timedOut = ModifyOperationScript.ck(.networkFailure, underlying: ModifyOperationScript.url(.timedOut))
        let noConnection = ModifyOperationScript.ck(.networkUnavailable, underlying: ModifyOperationScript.url(.notConnectedToInternet))
        let rows: [(String, ModifyOperationScript, ReplyWriteOutcome)] = [
            ("saved", ModifyOperationScript([.saved(0), .batchSucceeded]), .saved),
            ("the name taken", ModifyOperationScript([.saveFailed(0, ck(.serverRecordChanged)), .batchFailed(ck(.partialFailure))]), .taken),
            ("refused", ModifyOperationScript([.saveFailed(0, ck(.quotaExceeded)), .batchSucceeded]), .failed),
            // #442: only a code that says so means nothing was saved, and a
            // saved record is never said to be unsaved.
            ("refused with another code", ModifyOperationScript([.saveFailed(0, ck(.internalError)), .batchSucceeded]), .unconfirmed),
            ("refused over a timeout", ModifyOperationScript([.saveFailed(0, ModifyOperationScript.ck(
                .networkFailure, underlying: ModifyOperationScript.url(.timedOut))), .batchSucceeded]), .unconfirmed),
            ("saved, and the batch failed", ModifyOperationScript([.saved(0), .batchFailed(ck(.quotaExceeded))]), .unconfirmed),
            ("no answer for the record", ModifyOperationScript([.batchSucceeded]), .unconfirmed),
            ("a timeout", ModifyOperationScript([.batchFailed(ModifyOperationScript.ck(.networkFailure,
                                                                                      underlying: ModifyOperationScript.url(.timedOut)))]),
             .unconfirmed),
            // AMENDED (#454, deliberate): a network code alone does not say
            // that nothing was saved.
            ("a network code alone", ModifyOperationScript([.batchFailed(ck(.networkUnavailable))]), .unconfirmed),
            ("no connection was made", ModifyOperationScript([.batchFailed(noConnection)]), .failed),
            ("refused, and the batch timed out", ModifyOperationScript([.saveFailed(0, ck(.quotaExceeded)), .batchFailed(timedOut)]), .unconfirmed),
            ("refused by the live database", ModifyOperationScript([.batchFailed(ck(.invalidArguments))]), .failed),
        ]
        for (name, script, outcome) in rows {
            let database = ScriptedApprovalDatabase(script)
            #expect(await CloudKitReplyWriter(database: database).write(Self.reply) == outcome, "\(name)")
            #expect(database.submitted.count == 1 && database.otherSubmissions == 0, "\(name): one operation")
        }
    }

    // MARK: The stop

    /// The stop record has no field and its one name; its save is
    /// create-only, and one there already reads as stopped.
    @Test func theStopRecordIsPresenceAlone() async throws {
        let record = CloudKitReplyRecords.makeStopRecord()
        #expect(record.recordType == ReplyWire.RecordType.remoteStop.rawValue)
        #expect(record.recordID.recordName == ReplyWire.remoteStopName && record.recordID.zoneID == Self.zone)
        #expect(record.allKeys().isEmpty && record.encryptedValues.allKeys().isEmpty)
        let ck = { (code: CKError.Code) in ModifyOperationScript.ck(code) }
        let timedOut = ModifyOperationScript.ck(.networkFailure, underlying: ModifyOperationScript.url(.timedOut))
        let noConnection = ModifyOperationScript.ck(.networkUnavailable, underlying: ModifyOperationScript.url(.notConnectedToInternet))
        let rows: [(String, ModifyOperationScript, StopOutcome)] = [
            ("saved", ModifyOperationScript([.saved(0), .batchSucceeded]), .stopped),
            ("there already", ModifyOperationScript([.saveFailed(0, ck(.serverRecordChanged)), .batchFailed(ck(.partialFailure))]), .stopped),
            ("refused", ModifyOperationScript([.saveFailed(0, ck(.quotaExceeded)), .batchSucceeded]), .failed),
            // #442: as the reply's.
            ("refused with another code", ModifyOperationScript([.saveFailed(0, ck(.internalError)), .batchSucceeded]), .unconfirmed),
            ("refused over a timeout", ModifyOperationScript([.saveFailed(0, ModifyOperationScript.ck(
                .networkFailure, underlying: ModifyOperationScript.url(.timedOut))), .batchSucceeded]), .unconfirmed),
            ("saved, and the batch failed", ModifyOperationScript([.saved(0), .batchFailed(ck(.quotaExceeded))]), .unconfirmed),
            ("no answer for the record", ModifyOperationScript([.batchSucceeded]), .unconfirmed),
            // #454: as the reply's.
            ("refused, and the batch timed out", ModifyOperationScript([.saveFailed(0, ck(.quotaExceeded)), .batchFailed(timedOut)]), .unconfirmed),
            ("no connection was made", ModifyOperationScript([.batchFailed(noConnection)]), .failed),
        ]
        for (name, script, outcome) in rows {
            let database = ScriptedApprovalDatabase(script)
            #expect(await CloudKitStopWriter(database: database).stop() == outcome, "\(name)")
            let operation = try #require(database.submitted.first)
            #expect(database.submitted.count == 1 && operation.savePolicy == .ifServerRecordUnchanged, "\(name)")
            #expect(operation.recordIDsToDelete?.isEmpty ?? true, "\(name): nothing deleted")
        }
    }
}
