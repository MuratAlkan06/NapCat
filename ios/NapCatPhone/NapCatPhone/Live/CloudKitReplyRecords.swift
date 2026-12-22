import CloudKit
import Foundation
import NapCatWire

/// THE reply records on the phone (#362): the second file that imports
/// CloudKit (`CloudKitStructureTests` lists both by path). Design:
/// design/remote-approvals.md, "Replies on the iPhone".
///
/// It reads an offer and a status record strictly into a claim, builds the
/// reply snapshot that reads them (#368), and builds the reply record, the
/// stop record and their create-only saves; it hands each operation to the
/// approvals seam. It builds no container, names no database and runs
/// nothing itself. Since #368 the app builds its writers at one live site
/// each (`RequestInbox.make`), and the live approvals database's admit list
/// runs exactly these operations (`CloudKitAlertSource.isReplySnapshot`,
/// `isReplyCreation`, `isStopCreation`).
///
/// The shapes are the wire's (`ReplyWire`), field for field: every field
/// but the version, the kinds and the times is encrypted; bytes are bytes,
/// tokens strings read by the wire's own `read`, times whole seconds. An
/// empty label, context or reply digest is spelled by leaving the field
/// out: a present empty one is refused, and every other field is required.
enum CloudKitReplyRecords {
    // MARK: Reading

    /// An offer record as a claim, or nil when it is not a well-formed one:
    /// another record type, zone or name form (type, zone and name are read
    /// together, so a prompt's record under a 32-digit name is no offer), a
    /// key outside the wire, a field stored in the clear that the wire
    /// encrypts (or the reverse), a missing or mistyped value, a time with a
    /// fraction, an unknown token, or bytes outside their bound. The slot
    /// comes from the name alone.
    static func offerClaim(from record: CKRecord) -> ReplyOfferClaim? {
        typealias Field = ReplyWire.OfferField
        guard record.recordType == ReplyWire.RecordType.offer.rawValue, record.recordID.zoneID.zoneName == ReplyWire.zoneName,
              case .offer(let slot)? = ReplyWire.readName(record.recordID.recordName),
              keysFit(record, fields: Field.allCases.map(\.rawValue), encrypted: ReplyWire.encryptedOfferFields.map(\.rawValue),
                      absentIsEmpty: [Field.label.rawValue, Field.context.rawValue]),
              let wireVersion = record[Field.wireVersion.rawValue] as? Int,
              let kind = (record[Field.kind.rawValue] as? String).flatMap(ReplyWire.OfferKind.read),
              let minted = (record[Field.minted.rawValue] as? Date).flatMap(ReplyTime.seconds),
              let expires = (record[Field.expires.rawValue] as? Date).flatMap(ReplyTime.seconds),
              let pairing = bytes(record, Field.pairing.rawValue),
              let label = optionalBytes(record, Field.label.rawValue),
              let context = optionalBytes(record, Field.context.rawValue),
              let contextState = (record.encryptedValues[Field.contextState.rawValue] as? String).flatMap(ReplyWire.ContextState.read),
              let signature = bytes(record, Field.signature.rawValue) else { return nil }
        return ReplyOfferClaim(wireVersion: wireVersion, slot: slot, kind: kind, minted: minted, expires: expires, pairing: pairing,
                               label: label, context: context, contextState: contextState, signature: Data(signature))
    }

    /// A status record as a claim, or nil when it is not a well-formed one,
    /// as an offer's. The slot comes from the name alone.
    static func statusClaim(from record: CKRecord) -> ReplyStatusClaim? {
        typealias Field = ReplyWire.StatusField
        guard record.recordType == ReplyWire.RecordType.status.rawValue, record.recordID.zoneID.zoneName == ReplyWire.zoneName,
              case .status(let slot)? = ReplyWire.readName(record.recordID.recordName),
              keysFit(record, fields: Field.allCases.map(\.rawValue), encrypted: ReplyWire.encryptedStatusFields.map(\.rawValue),
                      absentIsEmpty: [Field.reply.rawValue]),
              let wireVersion = record[Field.wireVersion.rawValue] as? Int,
              let time = (record[Field.time.rawValue] as? Date).flatMap(ReplyTime.seconds),
              let pairing = bytes(record, Field.pairing.rawValue),
              let code = (record.encryptedValues[Field.code.rawValue] as? String).flatMap(ReplyWire.StatusCode.read),
              let reply = optionalBytes(record, Field.reply.rawValue),
              let signature = bytes(record, Field.signature.rawValue) else { return nil }
        return ReplyStatusClaim(wireVersion: wireVersion, slot: slot, time: time, pairing: pairing, code: code, reply: reply,
                                signature: Data(signature))
    }

    /// Whether the record's keys are the wire's: each one of `fields`,
    /// stored encrypted exactly when `encrypted` lists it, and every field
    /// but those in `absentIsEmpty` present.
    private static func keysFit(_ record: CKRecord, fields: [String], encrypted: [String], absentIsEmpty: [String]) -> Bool {
        let hidden = Set(record.encryptedValues.allKeys())
        let clear = Set(record.allKeys()).subtracting(hidden)
        let wireHidden = Set(encrypted)
        let wireClear = Set(fields).subtracting(wireHidden)
        let required = Set(fields).subtracting(absentIsEmpty)
        return hidden.isSubset(of: wireHidden) && clear.isSubset(of: wireClear) && required.isSubset(of: hidden.union(clear))
    }

    /// An encrypted field's bytes, present and not empty.
    private static func bytes(_ record: CKRecord, _ key: String) -> [UInt8]? {
        guard let data = record.encryptedValues[key] as? Data, !data.isEmpty else { return nil }
        return Array(data)
    }

    /// An encrypted field whose empty value is its absence: absent, no
    /// bytes; present, its bytes, never empty. nil for a present empty one
    /// or another type.
    private static func optionalBytes(_ record: CKRecord, _ key: String) -> [UInt8]? {
        guard record.encryptedValues.allKeys().contains(key) else { return [] }
        return bytes(record, key)
    }

    // MARK: The read (#368)

    /// The fields the reply snapshot asks for: the offer's, then the
    /// status's not already named, each once, and no other.
    static var replyKeys: [CKRecord.FieldKey] {
        let offer: [String] = ReplyWire.OfferField.allCases.map(\.rawValue)
        let status: [String] = ReplyWire.StatusField.allCases.map(\.rawValue).filter { key in
            !offer.contains { $0.utf8.elementsEqual(key.utf8) }
        }
        return offer + status
    }

    /// THE reply snapshot (#368): every record the approvals zone holds now
    /// (no change token), each with the offer's and the status's fields
    /// only. Each record is read strictly as an offer or a status claim, its
    /// type, zone and name read together (`offerClaim(from:)`,
    /// `statusClaim(from:)`); any other record is dropped unread once both
    /// readers refused it. `then` hears once the claims the Mac offers, or
    /// nil when any part of the read failed: a failed read changes nothing.
    static func makeReplySnapshot(then: @escaping @Sendable (ReplyClaims?) -> Void) -> CKFetchRecordZoneChangesOperation {
        let zone = CKFetchRecordZoneChangesOperation.ZoneConfiguration()
        zone.desiredKeys = replyKeys
        let snapshot = CKFetchRecordZoneChangesOperation(recordZoneIDs: [CloudKitAlertSource.approvalsZoneID],
                                                         configurationsByRecordZoneID: [CloudKitAlertSource.approvalsZoneID: zone])
        snapshot.configuration = CloudKitAlertSource.approvalsZoneConfiguration
        let read = ReplyResults()
        snapshot.recordWasChangedBlock = { _, result in read.note(result.map { (offerClaim(from: $0), statusClaim(from: $0)) }) }
        snapshot.recordZoneFetchResultBlock = { _, result in
            if case .failure(let error) = result { read.note(.failure(error)) }
        }
        snapshot.fetchRecordZoneChangesResultBlock = { batch in
            guard let result = read.finish(batch: batch) else { return }
            switch result {
            case .success(let claims): then(claims)
            case .failure: then(nil)
            }
        }
        return snapshot
    }

    // MARK: The reply

    /// THE one place a Reply record is built: the wire's fields, each
    /// stored encrypted exactly when the wire lists it, under the name the
    /// wire gives the slot's reply, in the approvals zone. The text is the
    /// draft's exact bytes. nil for a slot that has no name.
    static func makeReplyRecord(_ reply: SignedReply) -> CKRecord? {
        guard let name = ReplyWire.name(of: .reply(slot: reply.slot)) else { return nil }
        let record = CKRecord(recordType: ReplyWire.RecordType.reply.rawValue,
                              recordID: CKRecord.ID(recordName: name, zoneID: CloudKitAlertSource.approvalsZoneID))
        for field in ReplyWire.ReplyField.allCases {
            let value = replyValue(field, of: reply)
            if ReplyWire.encryptedReplyFields.contains(field) {
                record.encryptedValues[field.rawValue] = value
            } else {
                record[field.rawValue] = value
            }
        }
        return record
    }

    /// One field's value, the reply's own. Exhaustive on purpose: a new
    /// wire field does not compile until it is decided here.
    static func replyValue(_ field: ReplyWire.ReplyField, of reply: SignedReply) -> CKRecordValue {
        switch field {
        case .wireVersion: return ReplyWire.wireVersion as NSNumber
        case .decided: return reply.decided as NSDate
        case .kind: return ReplyWire.ReplyKind.text.token as NSString
        case .text: return Data(reply.text) as NSData
        case .signature: return reply.signature as NSData
        }
    }

    // MARK: The stop

    /// THE one place the stop record is built: its one name, in the
    /// approvals zone, with no field. Presence is all it says.
    static func makeStopRecord() -> CKRecord {
        CKRecord(recordType: ReplyWire.RecordType.remoteStop.rawValue,
                 recordID: CKRecord.ID(recordName: ReplyWire.remoteStopName, zoneID: CloudKitAlertSource.approvalsZoneID))
    }

    // MARK: The save

    /// THE save of one new record (a reply or the stop), built here so a
    /// test can play CloudKit's part on the real thing. CREATE-ONLY: one
    /// record to save and none to delete, under `.ifServerRecordUnchanged`,
    /// so a record already saved under its name is refused, never
    /// overwritten. The record a refusal hands back is never read. What
    /// `completion` receives, once: the decision's table
    /// (`CloudKitAlertSource.decisionOutcome`), the record's own result
    /// first.
    static func makeCreateOperation(_ record: CKRecord,
                                    completion: @escaping @Sendable (DecisionWriteOutcome) -> Void) -> CKModifyRecordsOperation {
        let operation = CKModifyRecordsOperation(recordsToSave: [record], recordIDsToDelete: nil)
        operation.savePolicy = .ifServerRecordUnchanged
        operation.isAtomic = true
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        operation.configuration = configuration
        let saved = CreateResult()
        operation.perRecordSaveBlock = { _, result in saved.note(result.map { _ in () }) }
        operation.modifyRecordsResultBlock = { batch in
            guard let outcome = saved.finish(batch: batch) else { return }
            completion(outcome)
        }
        return operation
    }

    /// A reply's outcome: a reply for this offer saved already (the name
    /// taken) is `taken`, judged by the error's code alone.
    static func replyOutcome(_ outcome: DecisionWriteOutcome) -> ReplyWriteOutcome {
        switch outcome {
        case .saved: return .saved
        case .alreadyAnswered: return .taken
        case .failed: return .failed
        case .unconfirmed: return .unconfirmed
        }
    }

    /// The stop's outcome: a stop record already there reads as stopped.
    static func stopOutcome(_ outcome: DecisionWriteOutcome) -> StopOutcome {
        switch outcome {
        case .saved, .alreadyAnswered: return .stopped
        case .failed: return .failed
        case .unconfirmed: return .unconfirmed
        }
    }
}

/// What writing the stop record came to.
enum StopOutcome: String, Equatable, Sendable {
    /// The stop record is saved: now, or already.
    case stopped
    /// Nothing was saved.
    case failed
    /// It may or may not have been saved.
    case unconfirmed
}

/// The CloudKit `ReplyWriter`: one signed reply record
/// (`CloudKitReplyRecords.makeReplyRecord`), created through the approvals
/// seam and never an overwrite. Built at one live site, the live board's
/// (`RequestInbox.liveReplies`, lint-locked), over the live approvals
/// database, whose admit list runs its save (`isReplyCreation`).
struct CloudKitReplyWriter: ReplyWriter {
    let database: any CloudKitApprovalDatabase

    func write(_ reply: SignedReply) async -> ReplyWriteOutcome {
        guard let record = CloudKitReplyRecords.makeReplyRecord(reply) else { return .failed }
        let outcome: DecisionWriteOutcome = await withCheckedContinuation { continuation in
            database.submit(CloudKitReplyRecords.makeCreateOperation(record) { continuation.resume(returning: $0) })
        }
        return CloudKitReplyRecords.replyOutcome(outcome)
    }
}

/// The CloudKit stop writer: the stop record, created once through the
/// approvals seam; one there already reads as stopped. Nothing on the phone
/// deletes or overwrites it. Built at one live site (`RequestInbox.make`,
/// lint-locked), over the live approvals database, whose admit list runs
/// its save (`isStopCreation`).
struct CloudKitStopWriter: StopWriter {
    let database: any CloudKitApprovalDatabase

    func stop() async -> StopOutcome {
        let record = CloudKitReplyRecords.makeStopRecord()
        let outcome: DecisionWriteOutcome = await withCheckedContinuation { continuation in
            database.submit(CloudKitReplyRecords.makeCreateOperation(record) { continuation.resume(returning: $0) })
        }
        return CloudKitReplyRecords.stopOutcome(outcome)
    }
}

/// Holds one new record's own result until the batch result arrives, then
/// says what the save came to, once (`CloudKitAlertSource.decisionOutcome`).
/// It keeps only whether the record saved or why it did not: a saved
/// record is dropped unread.
private final class CreateResult: @unchecked Sendable {
    private let lock = NSLock()
    private var record: Result<Void, any Error>?
    private var finished = false

    /// A failure is kept over a success: the record's own refusal decides.
    func note(_ result: Result<Void, any Error>) {
        lock.lock()
        defer { lock.unlock() }
        if case .failure = result {
            record = result
        } else if record == nil {
            record = result
        }
    }

    func finish(batch: Result<Void, any Error>) -> DecisionWriteOutcome? {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return nil }
        finished = true
        return CloudKitAlertSource.decisionOutcome(record: record, batch: batch)
    }
}

/// Holds the reply snapshot's records until its batch result arrives, then
/// says once what came in (#368): the offer and status claims among them,
/// or the first failure, a record's or the zone's before the batch's
/// (CloudKit can hand the batch a success for a record that did not load).
/// A record that is neither claim arrives as two nils, once both readers
/// refused it: nothing of it is kept.
private final class ReplyResults: @unchecked Sendable {
    private let lock = NSLock()
    private var offers: [ReplyOfferClaim] = []
    private var statuses: [ReplyStatusClaim] = []
    private var failure: (any Error)?
    private var finished = false

    func note(_ result: Result<(ReplyOfferClaim?, ReplyStatusClaim?), any Error>) {
        lock.lock()
        defer { lock.unlock() }
        switch result {
        case .success(let read):
            if let offer = read.0 { offers.append(offer) }
            if let status = read.1 { statuses.append(status) }
        case .failure(let error):
            if failure == nil { failure = error }
        }
    }

    func finish(batch: Result<Void, any Error>) -> Result<ReplyClaims, any Error>? {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return nil }
        finished = true
        if let failure { return .failure(failure) }
        if case .failure(let error) = batch { return .failure(error) }
        return .success(ReplyClaims(offers: offers, statuses: statuses))
    }
}
