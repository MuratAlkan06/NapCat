// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import NapCatWire
import Testing
@testable import NapCat

/// The reply records' seam, played by a test: it keeps every operation it is
/// handed and, when given a script, plays CloudKit's part on it at once.
/// Nothing reaches iCloud.
final class ScriptedReplyDatabase: ReplyRecordDatabase, @unchecked Sendable {
    private let lock = NSLock()
    private let script: ModifyOperationScript?
    private var operations: [CKModifyRecordsOperation] = []

    init(_ script: ModifyOperationScript? = nil) {
        self.script = script
    }

    func submit(_ operation: CKModifyRecordsOperation) {
        lock.lock()
        operations.append(operation)
        lock.unlock()
        script?.run(on: operation)
    }

    var submitted: [CKModifyRecordsOperation] {
        lock.lock()
        defer { lock.unlock() }
        return operations
    }
}

/// Collects what each save's completion received.
final class ReplySaveLog: @unchecked Sendable {
    private let lock = NSLock()
    private var saves: [ReplyRecordSave] = []

    func note(_ save: ReplyRecordSave) { lock.lock(); saves.append(save); lock.unlock() }
    var all: [ReplyRecordSave] { lock.lock(); defer { lock.unlock() }; return saves }
}

/// F4 replies on the Mac (#365): the reply records, each written and read as
/// the shape table of the twin suite (`ReplyWireContractTests.recordShapes`)
/// says, field for field: the offer and the status built with every field
/// stored as the wire lists it and no value ever stored empty; the reply read
/// strictly into the verifier's evidence, record type, zone and name
/// together, the slot from the name alone; the saves create-only; the stop's
/// presence read by its name alone. CKRecords are plain values and the
/// operations real ones, their callbacks fired by hand. No container, no
/// database, nothing leaves the process.
@Suite struct CloudKitReplyRecordTests {
    typealias Shape = ReplyWireContractTests.ShapeRow
    static var zone: CKRecordZone.ID { CKRecordZone.ID(zoneName: ReplyWire.zoneName, ownerName: CKCurrentUserDefaultName) }
    static let slotHex = "0123456789abcdeffedcba9876543210"
    static let slotID = ReplySlotID(hex: slotHex)!
    static let replyName = slotHex + "-reply"
    static let decided = Date(timeIntervalSince1970: 1_800_000_123)

    // MARK: Reading the reply, from the table

    /// A reply field's good value, by row: the wire's version and kind, a
    /// whole second, a short text and each other value at its bound.
    static func good(_ row: Shape) -> CKRecordValue {
        switch row.kind {
        case .int: return ReplyWire.wireVersion as NSNumber
        case .date: return decided as NSDate
        case .token: return ReplyWire.ReplyKind.text.token as NSString
        case .bytes: return Data(repeating: 0x61, count: row.field == "text" ? 28 : row.most) as NSData
        }
    }

    /// A reply record under `name`, each row's value set as the row says
    /// (encrypted or not), with `change` applied to it last.
    static func replyRecord(name: String = replyName, recordType: String = ReplyWire.RecordType.reply.rawValue,
                            zone: CKRecordZone.ID = zone, change: (CKRecord) -> Void = { _ in }) -> CKRecord {
        let record = CKRecord(recordType: recordType, recordID: CKRecord.ID(recordName: name, zoneID: zone))
        for row in ReplyWireContractTests.shapes(of: .reply) {
            if row.encrypted {
                record.encryptedValues[row.field] = good(row)
            } else {
                record[row.field] = good(row)
            }
        }
        change(record)
        return record
    }

    /// The reading's fault; nil when the record reads as evidence.
    static func fault(_ record: CKRecord) -> ReplyRecordFault? {
        if case .malformed(let fault) = CloudKitReplyRecords.reading(of: record) { return fault }
        return nil
    }

    static func evidence(_ record: CKRecord) -> ReplyEvidence? {
        if case .evidence(let evidence) = CloudKitReplyRecords.reading(of: record) { return evidence }
        return nil
    }

    /// The fault for a value of the wrong kind or bound, by field.
    static let fieldFaults: [String: ReplyRecordFault] = [
        "wireVersion": .malformedWireVersion, "decided": .malformedDecided, "kind": .unknownKind,
        "text": .malformedText, "signature": .malformedSignature,
    ]

    /// A record holding every reply field as the table says reads as the
    /// verifier's evidence: the slot from its name, each value as stored.
    @Test func aWellFormedReplyReadsAsTheVerifiersEvidence() throws {
        let evidence = try #require(Self.evidence(Self.replyRecord()))
        #expect(evidence.wireVersion == 1 && evidence.slot == Self.slotHex && evidence.kind == "text")
        #expect(evidence.text == [UInt8](repeating: 0x61, count: 28) && evidence.decided == Self.decided)
        #expect(evidence.signature == Data(repeating: 0x61, count: 64))
        #expect(Set(Self.fieldFaults.keys) == Set(ReplyWireContractTests.shapes(of: .reply).map(\.field)), "a fault for every field")
    }

    /// Each reply field, row by row: absent (every reply field is
    /// required), stored the other way, of another kind, and for bytes
    /// present and empty, at each bound and one past it.
    @Test(arguments: ReplyWireContractTests.recordShapes.filter { $0.record == .reply })
    func eachReplyFieldIsReadStrictly(_ row: Shape) throws {
        let fault: ReplyRecordFault = try #require(Self.fieldFaults[row.field])
        let absent = Self.replyRecord { record in
            if row.encrypted { record.encryptedValues[row.field] = nil } else { record[row.field] = nil }
        }
        #expect(Self.fault(absent) == (row.absentIsEmpty ? nil : .missingField), "absent")
        let flipped = Self.replyRecord { record in
            if row.encrypted {
                record.encryptedValues[row.field] = nil
                record[row.field] = Self.good(row)
            } else {
                record[row.field] = nil
                record.encryptedValues[row.field] = Self.good(row)
            }
        }
        #expect(Self.fault(flipped) == (row.encrypted ? .unencryptedField : .misplacedField), "stored the other way")
        let others: [CKRecordValue] = switch row.kind {
        case .int: ["1" as NSString, Date(timeIntervalSince1970: 1) as NSDate, Data([1]) as NSData]
        case .token: [42 as NSNumber, Date(timeIntervalSince1970: 1) as NSDate, Data(Array("text".utf8)) as NSData]
        case .date: [1_800_000_123 as NSNumber, "1800000123" as NSString, Data([1]) as NSData]
        case .bytes: [42 as NSNumber, "a" as NSString, Date(timeIntervalSince1970: 1) as NSDate]
        }
        for other in others {
            let mistyped = Self.replyRecord { record in
                if row.encrypted { record.encryptedValues[row.field] = other } else { record[row.field] = other }
            }
            #expect(Self.fault(mistyped) == fault, "another kind: \(other)")
        }
        guard row.kind == .bytes else { return }
        let empty = Self.replyRecord { $0.encryptedValues[row.field] = Data() as NSData }
        #expect(Self.fault(empty) == fault, "present and empty")
        for count in [row.least, row.most] {
            let fits = Self.replyRecord { $0.encryptedValues[row.field] = Data(repeating: 0x61, count: count) as NSData }
            #expect(Self.fault(fits) == nil, "\(count) bytes")
        }
        for count in [row.least - 1, row.most + 1] {
            let off = Self.replyRecord { $0.encryptedValues[row.field] = Data(repeating: 0x61, count: count) as NSData }
            #expect(Self.fault(off) == fault, "\(count) bytes")
        }
    }

    /// The text is read from the encrypted values only, as its exact bytes:
    /// a text in the clear is refused. (CloudKit itself refuses one key on
    /// both sides of a record.)
    @Test func theTextIsReadFromTheEncryptedValuesOnly() throws {
        let clear = Self.replyRecord {
            $0.encryptedValues["text"] = nil
            $0["text"] = Data(repeating: 0x62, count: 28) as NSData
        }
        #expect(Self.fault(clear) == .unencryptedField)
        let exact: [UInt8] = Array("  Run it again \u{1F600}\n".utf8)
        let read = try #require(Self.evidence(Self.replyRecord { $0.encryptedValues["text"] = Data(exact) as NSData }))
        #expect(read.text == exact, "the exact bytes, never trimmed or normalised")
    }

    /// Any other key, in the clear or encrypted, is refused: a slot field
    /// among them, since the slot comes from the name alone.
    @Test func anotherKeyIsRefused() {
        let keys: [(String, CKRecord)] = [
            ("a clear key", Self.replyRecord { $0["note"] = "x" as NSString }),
            ("an encrypted key", Self.replyRecord { $0.encryptedValues["note"] = "x" as NSString }),
            ("a slot field", Self.replyRecord { $0.encryptedValues["slot"] = Self.slotHex as NSString }),
            ("an offer's field", Self.replyRecord { $0.encryptedValues["pairing"] = Data(repeating: 1, count: 32) as NSData }),
        ]
        for (name, record) in keys {
            #expect(Self.fault(record) == .unknownField, "\(name)")
        }
        #expect(Self.fault(Self.replyRecord()) == nil, "the control reads")
    }

    /// The time is whole seconds from 0 to 2^53; a fraction or a value
    /// outside is refused.
    @Test func theTimeIsWholeSecondsFrom0To2Pow53() {
        let rows: [(Double, Bool)] = [(1_800_000_123, true), (0, true), (9_007_199_254_740_992, true), (1_800_000_123.5, false),
                                      (0.25, false), (-1, false), (9_007_199_254_740_994, false), (.infinity, false), (.nan, false)]
        for (seconds, reads) in rows {
            let record = Self.replyRecord { $0["decided"] = Date(timeIntervalSince1970: seconds) as NSDate }
            #expect(Self.fault(record) == (reads ? nil : .malformedDecided), "decided at \(seconds)")
        }
    }

    /// The kind is read byte for byte by the wire's own `read`: any other
    /// spelling is refused.
    @Test func theKindIsReadByTheWire() {
        for spelling in ["Text", "text ", " text", "TEXT", "idle", "", "text\u{0}", "te\u{301}xt"] {
            let record = Self.replyRecord { $0.encryptedValues["kind"] = spelling as NSString }
            #expect(Self.fault(record) == .unknownKind, "kind \(spelling.debugDescription)")
        }
        #expect(Self.evidence(Self.replyRecord())?.kind == ReplyWire.ReplyKind.text.token)
    }

    // MARK: Type, zone and name together

    /// A reply only from a `Reply` under a reply's name in the approvals
    /// zone: every other type under a reply's name, and a reply under every
    /// other name form, are refused.
    @Test func typeZoneAndNameAreReadTogether() {
        let rows: [(String, CKRecord, ReplyRecordFault?)] = [
            ("the reply", Self.replyRecord(), nil),
            ("under an offer's name", Self.replyRecord(name: Self.slotHex), .wrongRecordName),
            ("under a status name", Self.replyRecord(name: Self.slotHex + "-status"), .wrongRecordName),
            ("under the stop's name", Self.replyRecord(name: ReplyWire.remoteStopName), .wrongRecordName),
            ("under a decision name", Self.replyRecord(name: Self.slotHex + "-decision"), .wrongRecordName),
            ("under a prompt's name", Self.replyRecord(name: TestPrompt().promptID.hex), .wrongRecordName),
            ("the zero slot", Self.replyRecord(name: String(repeating: "0", count: 32) + "-reply"), .wrongRecordName),
            ("an uppercase digit", Self.replyRecord(name: "0123456789ABCDEFfedcba9876543210-reply"), .wrongRecordName),
            ("a short slot", Self.replyRecord(name: String(Self.slotHex.dropLast()) + "-reply"), .wrongRecordName),
            ("another ending", Self.replyRecord(name: Self.slotHex + "-replies"), .wrongRecordName),
            ("a trailing space", Self.replyRecord(name: Self.replyName + " "), .wrongRecordName),
            ("an offer's type", Self.replyRecord(recordType: ReplyWire.RecordType.offer.rawValue), .wrongRecordType),
            ("a status's type", Self.replyRecord(recordType: ReplyWire.RecordType.status.rawValue), .wrongRecordType),
            ("the stop's type", Self.replyRecord(recordType: ReplyWire.RecordType.remoteStop.rawValue), .wrongRecordType),
            ("a prompt's type", Self.replyRecord(recordType: ApprovalWire.RecordType.prompt.rawValue), .wrongRecordType),
            ("a decision's type", Self.replyRecord(recordType: ApprovalWire.RecordType.decision.rawValue), .wrongRecordType),
            ("a pairing response's type", Self.replyRecord(recordType: ApprovalWire.RecordType.pairingResponse.rawValue), .wrongRecordType),
            ("the type in another case", Self.replyRecord(recordType: "reply"), .wrongRecordType),
            ("another zone", Self.replyRecord(zone: CKRecordZone.ID(zoneName: "other-zone-v1", ownerName: CKCurrentUserDefaultName)),
             .wrongZone),
            ("the default zone", Self.replyRecord(zone: CKRecordZone.default().zoneID), .wrongZone),
        ]
        for (name, record, fault) in rows {
            #expect(Self.fault(record) == fault, "\(name)")
        }
    }

    /// The slot comes from the name alone: the same fields under another
    /// reply name read as that name's slot.
    @Test(arguments: ReplyWireContractTests.nameRows)
    func theSlotComesFromTheNameAlone(_ row: ReplyWireContractTests.NameRow) throws {
        let evidence = try #require(Self.evidence(Self.replyRecord(name: row.slot + "-reply")))
        #expect(evidence.slot == row.slot)
    }

    /// A reply is no decision, and a decision no reply, both ways; the
    /// Mac's own prompt record is no reply either.
    @Test func aReplyIsNoDecisionAndNoPrompt() throws {
        let reply = Self.replyRecord()
        #expect(DecisionRecordReader.reading(of: reply) == .malformed(.wrongRecordType))
        let decisionAsReply = Self.replyRecord(recordType: ApprovalWire.RecordType.decision.rawValue)
        #expect(DecisionRecordReader.reading(of: decisionAsReply) == .malformed(.unknownField), "the reply's fields are no decision's")
        #expect(Self.fault(DecisionRecordReaderTests.phoneRecord()) == .wrongRecordType)
        #expect(Self.fault(DecisionRecordReaderTests.phoneRecord(name: Self.replyName)) == .wrongRecordType)
        let prompt = try #require(ApprovalRecordWriter.makePromptRecord(TestPrompt()))
        #expect(Self.fault(prompt) == .wrongRecordType)
    }

    /// Known answer: the signing vectors' reply, as its record carries it,
    /// reads into the evidence the reply verifier accepts through a slot
    /// pairing the vectors' two keys; one changed text byte is refused.
    @Test func theVectorsReplyReadsAndVerifies() throws {
        typealias Verifier = ReplySigningMacVerifierTests
        typealias Vectors = ReplySigningVectorTests
        let row = Verifier.basic
        func record(_ text: [UInt8]) -> CKRecord {
            Self.replyRecord(name: row.slot + "-reply") {
                $0.encryptedValues["text"] = Data(text) as NSData
                $0["decided"] = Date(timeIntervalSince1970: TimeInterval(row.decided)) as NSDate
                $0.encryptedValues["signature"] = Data(Vectors.bytes(Vectors.replySignature)) as NSData
            }
        }
        let text: [UInt8] = Vectors.bytes(row.text)
        let evidence = try #require(Self.evidence(record(text)))
        let outcome = Verifier.verify(evidence, try Verifier.open(), try Verifier.slot())
        guard case .accepted(let reply) = outcome.result else {
            Issue.record("the vectors' reply must verify: \(outcome.result)")
            return
        }
        #expect(reply.text == text && reply.slot == ReplySlotID(hex: row.slot) && outcome.lines.isEmpty)
        var changed: [UInt8] = text
        changed[0] ^= 0x01
        let refused = try #require(Self.evidence(record(changed)))
        #expect(Verifier.verify(refused, try Verifier.open(), try Verifier.slot()).result == .refused(.signatureInvalid))
    }

    // MARK: Building the offer and the status, from the table

    static let offer = ReplyOfferFields(slot: slotID, kind: .idle, minted: 1_800_000_000, expires: 1_800_000_600,
                                        pairing: [UInt8](repeating: 0x11, count: 32), label: Array("Project (2)".utf8),
                                        context: Array("All tests pass.".utf8), contextState: .shown,
                                        signature: Data(repeating: 0x22, count: 64))
    static let status = ReplyStatusFields(slot: slotID, time: 1_800_000_300, pairing: [UInt8](repeating: 0x33, count: 32),
                                          code: .delivered, reply: [UInt8](repeating: 0x44, count: 32),
                                          signature: Data(repeating: 0x55, count: 64))

    /// The offer with some of its values changed.
    static func offer(minted: Int? = nil, expires: Int? = nil, pairing: [UInt8]? = nil, label: [UInt8]? = nil,
                      context: [UInt8]? = nil, contextState: ReplyWire.ContextState? = nil, signature: Data? = nil) -> ReplyOfferFields {
        ReplyOfferFields(slot: offer.slot, kind: offer.kind, minted: minted ?? offer.minted, expires: expires ?? offer.expires,
                         pairing: pairing ?? offer.pairing, label: label ?? offer.label, context: context ?? offer.context,
                         contextState: contextState ?? offer.contextState, signature: signature ?? offer.signature)
    }

    /// The status with some of its values changed.
    static func status(time: Int? = nil, pairing: [UInt8]? = nil, code: ReplyWire.StatusCode? = nil, reply: [UInt8]? = nil,
                       signature: Data? = nil) -> ReplyStatusFields {
        ReplyStatusFields(slot: status.slot, time: time ?? status.time, pairing: pairing ?? status.pairing, code: code ?? status.code,
                          reply: reply ?? status.reply, signature: signature ?? status.signature)
    }

    /// The record for `type`, with one bytes field set to `bytes` (or none
    /// changed).
    static func built(_ type: ReplyWire.RecordType, field: String? = nil, bytes: [UInt8] = []) -> CKRecord? {
        switch (type, field) {
        case (.offer, "pairing"?): CloudKitReplyRecords.makeOfferRecord(offer(pairing: bytes))
        case (.offer, "label"?): CloudKitReplyRecords.makeOfferRecord(offer(label: bytes))
        case (.offer, "context"?): CloudKitReplyRecords.makeOfferRecord(offer(context: bytes))
        case (.offer, "signature"?): CloudKitReplyRecords.makeOfferRecord(offer(signature: Data(bytes)))
        case (.offer, _): CloudKitReplyRecords.makeOfferRecord(offer)
        case (.status, "pairing"?): CloudKitReplyRecords.makeStatusRecord(status(pairing: bytes))
        case (.status, "reply"?): CloudKitReplyRecords.makeStatusRecord(status(reply: bytes))
        case (.status, "signature"?): CloudKitReplyRecords.makeStatusRecord(status(signature: Data(bytes)))
        case (.status, _): CloudKitReplyRecords.makeStatusRecord(status)
        default: nil
        }
    }

    /// Each offer and status field, row by row: stored on the side the row
    /// says and on no other, as the row's kind (the tokens read back by the
    /// wire, the times whole seconds, bytes within the row's bound); and for
    /// bytes, an empty value left out where the row spells empty by its
    /// absence, and the record not built where it does not.
    @Test(arguments: ReplyWireContractTests.recordShapes.filter { $0.record == .offer || $0.record == .status })
    func eachFieldIsWrittenAsTheTableSays(_ row: Shape) throws {
        let record = try #require(Self.built(row.record))
        let hidden = Set(record.encryptedValues.allKeys())
        let clear = Set(record.allKeys()).subtracting(hidden)
        #expect(row.encrypted ? hidden.contains(row.field) && !clear.contains(row.field) : clear.contains(row.field) && !hidden.contains(row.field),
                "stored \(row.encrypted ? "encrypted" : "in the clear")")
        let value: CKRecordValue? = row.encrypted ? record.encryptedValues[row.field] : record[row.field]
        switch row.kind {
        case .int:
            #expect(value as? Int == ReplyWire.wireVersion)
        case .token:
            let token: String = try #require(value as? String)
            let read: Bool = switch row.field {
            case "kind": ReplyWire.OfferKind.read(token) != nil
            case "contextState": ReplyWire.ContextState.read(token) != nil
            default: ReplyWire.StatusCode.read(token) != nil
            }
            #expect(read, "the wire reads the token back")
        case .date:
            let seconds: Double = try #require(value as? Date).timeIntervalSince1970
            #expect(seconds >= 0 && seconds == seconds.rounded(.towardZero), "whole seconds")
        case .bytes:
            let count: Int = try #require(value as? Data).count
            #expect(count >= row.least && count <= row.most, "\(count) bytes within the bound")
            let empty: CKRecord? = Self.built(row.record, field: row.field, bytes: [])
            if row.absentIsEmpty {
                let left: CKRecord = try #require(empty, "built with the field left out")
                #expect(!Set(left.allKeys()).union(left.encryptedValues.allKeys()).contains(row.field), "left out")
            } else {
                #expect(empty == nil, "a required value is never stored empty")
            }
        }
    }

    /// Each record is the wire's, whole: its type, its name from the slot,
    /// the approvals zone, every field of the table and no other key, each
    /// value as handed.
    @Test func eachRecordIsTheWiresWhole() throws {
        let offer = try #require(CloudKitReplyRecords.makeOfferRecord(Self.offer))
        #expect(offer.recordType == ReplyWire.RecordType.offer.rawValue && offer.recordType != ApprovalWire.RecordType.prompt.rawValue)
        #expect(offer.recordID.recordName == Self.slotHex && offer.recordID.zoneID == Self.zone)
        #expect(Set(offer.allKeys()).union(offer.encryptedValues.allKeys()) == Set(ReplyWireContractTests.shapes(of: .offer).map(\.field)))
        #expect(offer["wireVersion"] as? Int == 1 && offer["kind"] as? String == "idle")
        #expect(offer["minted"] as? Date == Date(timeIntervalSince1970: 1_800_000_000) && offer["expires"] as? Date == Date(timeIntervalSince1970: 1_800_000_600))
        #expect(offer.encryptedValues["pairing"] as? Data == Data(Self.offer.pairing) && offer.encryptedValues["signature"] as? Data == Self.offer.signature)
        #expect(offer.encryptedValues["label"] as? Data == Data(Self.offer.label) && offer.encryptedValues["context"] as? Data == Data(Self.offer.context))
        #expect(offer.encryptedValues["contextState"] as? String == "shown")
        let status = try #require(CloudKitReplyRecords.makeStatusRecord(Self.status))
        #expect(status.recordType == ReplyWire.RecordType.status.rawValue)
        #expect(status.recordID.recordName == Self.slotHex + "-status" && status.recordID.zoneID == Self.zone)
        #expect(Set(status.allKeys()).union(status.encryptedValues.allKeys()) == Set(ReplyWireContractTests.shapes(of: .status).map(\.field)))
        #expect(status["wireVersion"] as? Int == 1 && status["time"] as? Date == Date(timeIntervalSince1970: 1_800_000_300))
        #expect(status.encryptedValues["pairing"] as? Data == Data(Self.status.pairing) && status.encryptedValues["code"] as? String == "delivered")
        #expect(status.encryptedValues["reply"] as? Data == Data(Self.status.reply) && status.encryptedValues["signature"] as? Data == Self.status.signature)
        for code in ReplyWire.StatusCode.allCases {
            let built = try #require(CloudKitReplyRecords.makeStatusRecord(Self.status(code: code)))
            #expect(built.encryptedValues["code"] as? String == code.token)
        }
    }

    /// Every time is written as whole seconds from 0 to 2^53: one outside is
    /// not written.
    @Test func timesAreWrittenAsWholeSecondsFrom0To2Pow53() throws {
        for (seconds, built) in [(0, true), (9_007_199_254_740_992, true), (-1, false), (9_007_199_254_740_993, false), (Int.max, false)] {
            let offers = [CloudKitReplyRecords.makeOfferRecord(Self.offer(minted: seconds)),
                          CloudKitReplyRecords.makeOfferRecord(Self.offer(expires: seconds))]
            #expect(offers.allSatisfy { ($0 != nil) == built }, "offer at \(seconds)")
            let status = CloudKitReplyRecords.makeStatusRecord(Self.status(time: seconds))
            #expect((status != nil) == built, "status at \(seconds)")
            if let status {
                #expect(status["time"] as? Date == Date(timeIntervalSince1970: TimeInterval(seconds)))
            }
        }
    }

    /// A suppressed context is absent: a suppressed offer carrying one is not
    /// written.
    @Test func aSuppressedContextIsLeftOut() throws {
        let suppressed = try #require(CloudKitReplyRecords.makeOfferRecord(Self.offer(context: [], contextState: .suppressed)))
        #expect(suppressed.encryptedValues["context"] == nil && suppressed.encryptedValues["contextState"] as? String == "suppressed")
        #expect(CloudKitReplyRecords.makeOfferRecord(Self.offer(contextState: .suppressed)) == nil)
        for state in [ReplyWire.ContextState.shown, .cut] {
            #expect(CloudKitReplyRecords.makeOfferRecord(Self.offer(contextState: state)) != nil, "\(state.token)")
        }
    }

    /// The Mac's offer and status are no reply and no decision, though an
    /// offer is named as a prompt is.
    @Test func theMacsRecordsAreNoReplyAndNoDecision() throws {
        let offer = try #require(CloudKitReplyRecords.makeOfferRecord(Self.offer))
        let status = try #require(CloudKitReplyRecords.makeStatusRecord(Self.status))
        let prompt = try #require(ApprovalRecordWriter.makePromptRecord(TestPrompt()))
        #expect(offer.recordID.recordName.count == prompt.recordID.recordName.count && offer.recordType != prompt.recordType,
                "the same name form as a prompt's, another type")
        for record in [offer, status] {
            #expect(Self.fault(record) == .wrongRecordType, "\(record.recordType)")
            #expect(DecisionRecordReader.reading(of: record) == .malformed(.wrongRecordType), "\(record.recordType)")
        }
    }

    // MARK: The save

    /// Each save is create-only: one record, none deleted, never an
    /// overwrite, the record path's request ceiling, user-initiated.
    @Test func theSavesAreCreateOnly() throws {
        let records = [try #require(CloudKitReplyRecords.makeOfferRecord(Self.offer)),
                       try #require(CloudKitReplyRecords.makeStatusRecord(Self.status))]
        for record in records {
            let operation = CloudKitReplyRecords.makeCreateOperation(record) { _ in }
            #expect(operation.savePolicy == .ifServerRecordUnchanged && operation.isAtomic, "\(record.recordType)")
            #expect(operation.recordsToSave?.count == 1 && operation.recordsToSave?.first === record, "\(record.recordType)")
            #expect(operation.recordIDsToDelete?.isEmpty ?? true, "\(record.recordType): nothing deleted")
            #expect(record.recordChangeTag == nil, "a new record")
            let configuration = try #require(operation.configuration)
            #expect(configuration.qualityOfService == .userInitiated && !configuration.isLongLived)
            #expect(configuration.timeoutIntervalForRequest == LidGuardTuning.requestTimeout
                    && configuration.timeoutIntervalForResource == LidGuardTuning.requestTimeout)
        }
    }

    /// What each CloudKit answer to a save means, the record's own result
    /// first; each save is submitted once and completes once.
    @Test func eachAnswerToASaveMeansOneOutcome() {
        let ck = { (code: CKError.Code) in ModifyOperationScript.ck(code) }
        let timedOut = ModifyOperationScript.ck(.networkFailure, underlying: NSError(domain: NSURLErrorDomain, code: URLError.timedOut.rawValue))
        let rows: [(String, [ModifyOperationScript.Step], ReplyRecordSave)] = [
            ("saved", [.saved(0), .batchSucceeded], .saved),
            ("the name taken", [.saveFailed(0, ck(.serverRecordChanged)), .batchFailed(ck(.partialFailure))], .taken),
            ("the name taken, batch only", [.batchFailed(ck(.serverRecordChanged))], .taken),
            // The overlay hands a batch partial failure on as success
            // (`ModifyOperationScriptTests`): with no result of the record's
            // own, it may or may not have landed.
            ("a partial failure, no record result", [.batchFailed(CloudKitMessageSenderTests.partial([ck(.serverRecordChanged)]))],
             .unconfirmed),
            ("refused", [.saveFailed(0, ck(.quotaExceeded)), .batchSucceeded], .failed),
            ("no answer for the record", [.batchSucceeded], .unconfirmed),
            ("a timeout", [.batchFailed(timedOut)], .unconfirmed),
            ("nothing saved", [.batchFailed(ck(.networkUnavailable))], .failed),
            ("refused by a database's own check", [.batchFailed(ck(.invalidArguments))], .failed),
            ("an error off the table", [.batchFailed(ck(.internalError))], .unconfirmed),
            ("the batch answered twice", [.saved(0), .batchSucceeded, .batchSucceeded], .saved),
        ]
        for (name, steps, outcome) in rows {
            for type in [ReplyWire.RecordType.offer, .status] {
                let database = ScriptedReplyDatabase(ModifyOperationScript(steps))
                let log = ReplySaveLog()
                let writer = ReplyRecordWriter(database: database)
                if type == .offer {
                    writer.save(Self.offer) { log.note($0) }
                } else {
                    writer.save(Self.status) { log.note($0) }
                }
                #expect(log.all == [outcome], "\(name), \(type.rawValue)")
                #expect(database.submitted.count == 1 && database.submitted.first?.savePolicy == .ifServerRecordUnchanged,
                        "\(name), \(type.rawValue): one create-only save")
                #expect(database.submitted.first?.recordsToSave?.first?.recordType == type.rawValue, "\(name), \(type.rawValue)")
            }
        }
    }

    /// A record not fit to build is not submitted, and fails.
    @Test func aRecordNotFitToBuildIsNotSubmitted() {
        let database = ScriptedReplyDatabase(ModifyOperationScript([.saved(0), .batchSucceeded]))
        let log = ReplySaveLog()
        let writer = ReplyRecordWriter(database: database)
        writer.save(Self.offer(pairing: [])) { log.note($0) }
        writer.save(Self.status(signature: Data())) { log.note($0) }
        #expect(log.all == [.failed, .failed] && database.submitted.isEmpty)
    }

    // MARK: The stop

    /// The stop record's one ID: its one name, in the approvals zone.
    @Test func theStopIsReachedByItsOneName() {
        let id = CloudKitReplyRecords.stopRecordID
        #expect(id.recordName == ReplyWire.remoteStopName && id.recordName == "remote-stop" && id.zoneID == Self.zone)
    }

    /// The stop's presence is read by its name alone: any record handed
    /// back as its own result reads as stopped, whatever its type and
    /// whatever it carries; only CloudKit's `unknownItem` for it reads as
    /// absent; anything else, or no result, is never absent.
    @Test func theStopIsReadByItsNameAlone() {
        func stop(type: String = ReplyWire.RecordType.remoteStop.rawValue, name: String = ReplyWire.remoteStopName,
                  change: (CKRecord) -> Void = { _ in }) -> CKRecord {
            let record = CKRecord(recordType: type, recordID: CKRecord.ID(recordName: name, zoneID: Self.zone))
            change(record)
            return record
        }
        let ck = { (code: CKError.Code) in ModifyOperationScript.ck(code) }
        let rows: [(String, Result<CKRecord, any Error>?, StopPresence)] = [
            ("the stop, no field", .success(stop()), .stopped),
            ("the stop carrying a clear field", .success(stop { $0["note"] = "x" as NSString }), .stopped),
            ("the stop carrying an encrypted field", .success(stop { $0.encryptedValues["note"] = Data([1]) as NSData }), .stopped),
            ("the stop carrying a reply's fields", .success(stop {
                $0["wireVersion"] = 1 as NSNumber
                $0.encryptedValues["kind"] = "text" as NSString
            }), .stopped),
            ("another type under the stop's name", .success(stop(type: ReplyWire.RecordType.reply.rawValue)), .stopped),
            ("a prompt's type under the stop's name", .success(stop(type: ApprovalWire.RecordType.prompt.rawValue)), .stopped),
            ("a record handed back under another name", .success(stop(name: Self.replyName)), .stopped),
            ("no record by that ID", .failure(ck(.unknownItem)), .absent),
            ("no network", .failure(ck(.networkUnavailable)), .unreached),
            ("a partial failure around the missing record", .failure(CloudKitMessageSenderTests.partial([ck(.unknownItem)])), .unreached),
            ("unknownItem's code in another domain", .failure(NSError(domain: NSURLErrorDomain, code: CKError.Code.unknownItem.rawValue)),
             .unreached),
            ("no result of its own", nil, .unreached),
        ]
        for (name, result, presence) in rows {
            #expect(CloudKitReplyRecords.stopPresence(result) == presence, "\(name)")
        }
    }

    /// Every CloudKit code the framework defines, each in turn, as the stop's
    /// own error: only `unknownItem` reads absent; every other one, and an
    /// unknown code, reads unreached, never absent.
    @Test func everyOtherCloudKitCodeReadsUnreached() {
        var checked = 0
        for raw in 0...64 {
            guard let code = CKError.Code(rawValue: raw) else { continue }
            checked += 1
            let presence = CloudKitReplyRecords.stopPresence(.failure(ModifyOperationScript.ck(code)))
            #expect(presence == (code == .unknownItem ? .absent : .unreached), "CKError code \(raw)")
            let selected = CloudKitReplyRecords.stopPresence(in: [CloudKitReplyRecords.stopRecordID: .failure(ModifyOperationScript.ck(code))])
            #expect(selected == presence, "CKError code \(raw), selected by the stop's ID")
        }
        #expect(checked >= 36, "vacuity: the CloudKit code space was enumerated")
        #expect(CloudKitReplyRecords.stopPresence(.failure(NSError(domain: CKErrorDomain, code: 9_999))) == .unreached)
    }

    /// The stop's own result is taken from a fetch's per-record results by
    /// the stop's full ID: the stop's name in another zone, or under another
    /// owner, is not the stop, and a record handed back under the stop's ID
    /// reads stopped whatever its own name; no result under the stop's ID is
    /// unreached, whatever the other IDs hold.
    @Test func theStopsOwnResultIsTakenByItsFullID() {
        let stopID = CloudKitReplyRecords.stopRecordID
        let otherZone = CKRecord.ID(recordName: stopID.recordName,
                                    zoneID: CKRecordZone.ID(zoneName: "another-zone", ownerName: CKCurrentUserDefaultName))
        let otherOwner = CKRecord.ID(recordName: stopID.recordName,
                                     zoneID: CKRecordZone.ID(zoneName: ReplyWire.zoneName, ownerName: "_someoneElse"))
        let defaultZone = CKRecord.ID(recordName: stopID.recordName)
        let decision = CKRecord.ID(recordName: Self.slotHex + "-decision", zoneID: Self.zone)
        let record = CKRecord(recordType: ReplyWire.RecordType.remoteStop.rawValue, recordID: stopID)
        let elsewhere = CKRecord(recordType: ReplyWire.RecordType.remoteStop.rawValue, recordID: CKRecord.ID(recordName: Self.replyName, zoneID: Self.zone))
        let missing: Result<CKRecord, any Error> = .failure(ModifyOperationScript.ck(.unknownItem))
        let rows: [(String, [CKRecord.ID: Result<CKRecord, any Error>], StopPresence)] = [
            ("the stop there", [stopID: .success(record)], .stopped),
            ("a record of another name under the stop's ID", [stopID: .success(elsewhere)], .stopped),
            ("no record by the stop's ID", [stopID: missing], .absent),
            ("no record by the stop's ID, a decision there", [stopID: missing, decision: .success(record)], .absent),
            ("nothing under the stop's ID", [:], .unreached),
            ("the stop's name in another zone", [otherZone: .success(record)], .unreached),
            ("the stop's name under another owner", [otherOwner: .success(record)], .unreached),
            ("the stop's name in the default zone", [defaultZone: .success(record)], .unreached),
            ("missing in another zone", [otherZone: missing], .unreached),
            ("only a decision answered", [decision: .success(record)], .unreached),
            ("the stop missing, its name there in another zone", [stopID: missing, otherZone: .success(record)], .absent),
            ("the stop there, its name missing in another zone", [stopID: .success(record), otherZone: missing], .stopped),
        ]
        for (name, results, presence) in rows {
            #expect(CloudKitReplyRecords.stopPresence(in: results) == presence, "\(name)")
        }
    }

    /// The stop-only fetch: the stop record by its one ID and nothing else,
    /// every field, the record path's configuration; its completion runs
    /// once, with the stop's own result; the approvals record path's live
    /// check admits it.
    @Test func theStopOnlyFetchAsksForTheStopAlone() throws {
        let presences = ApprovalsInbox<StopPresence>()
        let fetch = CloudKitReplyRecords.makeStopFetchOperation { presences.put($0) }
        #expect(fetch.recordIDs == [CloudKitReplyRecords.stopRecordID])
        #expect(fetch.desiredKeys == nil)
        #expect(fetch.configuration.qualityOfService == .userInitiated && !fetch.configuration.isLongLived)
        #expect(fetch.configuration.timeoutIntervalForRequest == LidGuardTuning.requestTimeout)
        #expect(fetch.configuration.timeoutIntervalForResource == LidGuardTuning.requestTimeout)
        #expect(ApprovalRecordGuard.admits(fetch))
        let rows: [(String, DecisionFetchScript.StopAnswer, [DecisionFetchScript.Step], StopPresence)] = [
            ("absent", .absent, [.batchSucceeded], .absent),
            ("stopped", .stopped, [.batchSucceeded], .stopped),
            ("stopped, the batch failed", .stopped, [.batchFailed(DecisionFetchScript.ck(.networkFailure))], .stopped),
            ("absent, the batch failed", .absent, [.batchFailed(DecisionFetchScript.ck(.networkFailure))], .absent),
            ("its own error", .failed(DecisionFetchScript.ck(.zoneNotFound)), [.batchSucceeded], .unreached),
            ("its own permission failure", .failed(DecisionFetchScript.ck(.permissionFailure)), [.batchSucceeded], .unreached),
            ("no result, the batch succeeded", .silent, [.batchSucceeded], .unreached),
            ("no result, the batch said unknownItem", .silent, [.batchFailed(DecisionFetchScript.ck(.unknownItem))], .unreached),
            ("no result, the check refused it", .silent, [.batchFailed(DecisionFetchScript.ck(.invalidArguments))], .unreached),
            ("the batch result twice", .absent, [.batchSucceeded, .batchFailed(DecisionFetchScript.ck(.networkFailure))], .absent),
        ]
        for (name, stop, steps, presence) in rows {
            let heard = ApprovalsInbox<StopPresence>()
            DecisionFetchScript(steps, stop: stop).run(on: CloudKitReplyRecords.makeStopFetchOperation { heard.put($0) })
            #expect(heard.all == [presence], "\(name): once, as its own result reads")
        }
    }

    /// The stop record's one deletion: exactly the stop's one ID, nothing
    /// saved, the record path's configuration, not long-lived; the
    /// approvals live check admits it and the pairing check refuses it.
    @Test func theStopDeletionDeletesTheStopAlone() {
        let deletion = CloudKitReplyRecords.makeStopDeletionOperation { _ in }
        #expect(deletion.recordIDsToDelete == [CloudKitReplyRecords.stopRecordID])
        #expect(deletion.recordsToSave?.isEmpty ?? true)
        #expect(deletion.configuration.qualityOfService == .userInitiated && !deletion.configuration.isLongLived)
        #expect(deletion.configuration.timeoutIntervalForRequest == LidGuardTuning.requestTimeout)
        #expect(deletion.configuration.timeoutIntervalForResource == LidGuardTuning.requestTimeout)
        #expect(ApprovalRecordGuard.admits(deletion))
        #expect(!PairingRecordGuard.admits(deletion))
    }

    /// The deletion's outcome, once, from the stop's own result alone:
    /// deleted, or already gone (`unknownItem`), is gone; every other code
    /// of its own, no result of its own, or a result under another ID, is
    /// not, whatever the batch said.
    @Test func theStopDeletionReadsTheStopsOwnResult() {
        let stopID = CloudKitReplyRecords.stopRecordID
        let elsewhere = CKRecord.ID(recordName: stopID.recordName,
                                    zoneID: CKRecordZone.ID(zoneName: "another-zone", ownerName: CKCurrentUserDefaultName))
        func outcome(_ fire: (CKModifyRecordsOperation) -> Void) -> [Bool] {
            let heard = ApprovalsInbox<Bool>()
            let deletion = CloudKitReplyRecords.makeStopDeletionOperation { heard.put($0) }
            fire(deletion)
            return heard.all
        }
        let ck = { (code: CKError.Code) in ModifyOperationScript.ck(code) }
        #expect(outcome { ModifyOperationScript([.deleted(0), .batchSucceeded]).run(on: $0) } == [true])
        #expect(outcome { ModifyOperationScript([.deleted(0), .batchFailed(ck(.networkFailure))]).run(on: $0) } == [true])
        #expect(outcome { ModifyOperationScript([.deleteFailed(0, ck(.unknownItem)), .batchSucceeded]).run(on: $0) } == [true])
        #expect(outcome { ModifyOperationScript([.batchSucceeded]).run(on: $0) } == [false], "no result of its own")
        #expect(outcome { ModifyOperationScript([.batchFailed(ck(.unknownItem))]).run(on: $0) } == [false], "the batch's word is not its own")
        #expect(outcome {
            $0.perRecordDeleteBlock?(elsewhere, .success(()))
            $0.modifyRecordsResultBlock?(.success(()))
        } == [false], "the stop's name elsewhere is not the stop")
        #expect(outcome { ModifyOperationScript([.deleted(0), .batchSucceeded, .batchSucceeded]).run(on: $0) } == [true], "once")
        var checked = 0
        for raw in 0...64 {
            guard let code = CKError.Code(rawValue: raw), code != .unknownItem else { continue }
            checked += 1
            #expect(outcome { ModifyOperationScript([.deleteFailed(0, ck(code)), .batchSucceeded]).run(on: $0) } == [false], "code \(raw)")
        }
        #expect(checked >= 36, "vacuity: the CloudKit code space was enumerated")
    }
}
