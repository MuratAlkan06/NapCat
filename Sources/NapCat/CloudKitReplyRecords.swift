import CloudKit
import Foundation
import NapCatWire

// F4 replies: the Mac's reply records (#365). Offers and statuses are
// written through this file's seam, behind the Replies switch, and one
// slot's records deleted; a reply is read by the name of an offer this Mac
// saved, in the fetch that reads the stop first. The stop is read by the
// approvals record path, which names `StopPresence` and the stop's members of
// `CloudKitReplyRecords` (its ID, the selection of its own result, the
// stop-only fetch), and by the offer flow's round, each at a pinned site
// (lint-locked). Design: design/remote-approvals.md, "Replies:
// the Mac's records" and "Stop remote control".
//
// THIRD FILE THAT MAY NAME CLOUDKIT (lint-locked by path, with its own exact
// list of CloudKit names): records, record IDs and zones, the modify and
// fetch operations and their configuration, and CloudKit's error codes. It
// holds no container, names no database and runs nothing: each reply
// operation built here goes to the reply records' own seam,
// `ReplyRecordDatabase`. One app type conforms to it: the live reply
// database in the container's file, which runs an operation only once its
// own check has passed it and refuses any other (lint-locked). The
// stop-only fetch goes to the approvals record path's seam, through its
// writer.
//
// - It BUILDS the offer record and the status record: the wire's fields
//   (`ReplyWire`), each stored encrypted exactly when the wire lists it,
//   under the slot's name in the approvals zone. An empty label, context or
//   reply digest is spelled by leaving the field out; no other value is
//   ever stored empty, and every time is whole seconds from 0 to 2^53.
// - Each SAVE is create-only: one record, none deleted, never an overwrite.
// - It READS a reply record strictly into the verifier's evidence: record
//   type, zone and name together, the slot from the name alone, the exact
//   field set with each field stored as the wire says, the version an Int,
//   the time whole seconds, the kind read byte for byte by the wire, the
//   text 1 to 8,192 bytes and the signature 64, both from the encrypted
//   values only. Any other key, kind, type, zone or name form is a closed
//   fault, never a repair. A reading is a claim: the verifier judges it.
// - It reads the STOP's presence from the stop record's own fetch result,
//   taken from a fetch's per-record results by the stop's full record ID at
//   one site: any record there reads as stopped, whatever it holds.
// - It builds the stop record's one DELETION, the owner's re-arm at the Mac
//   alone reaches (lint-locked): the stop's one ID, nothing else, nothing
//   saved. Nothing here saves under the stop's name.
// - It builds one slot's DELETION for the reply seam: one of three sets of
//   that one slot's names, nothing saved. No other operation here deletes.
// - It builds the round's FETCH for the reply seam, by record ID alone. What
//   the fetch brought back is handed on unread (`ReplyRoundAnswer`): a reply
//   record is read as it is taken out of that answer, and what is not taken
//   out is let go unread.
//
// UNPRIVILEGED — no sudo, no privileged command, no subprocess.

/// THE seam over CloudKit I/O for the reply records: run this operation
/// against the owner's private database. Nothing in this file runs, queues
/// or adds an operation itself. One app type conforms to the seam: the live
/// reply database in the container's file, on its declaration's one line
/// (lint-locked).
protocol ReplyRecordDatabase: AnyObject, Sendable {
    func submit(_ operation: CKModifyRecordsOperation)
    func submit(_ operation: CKFetchRecordsOperation)
}

/// A reply record as the Mac read it: the verifier's evidence, a CLAIM every
/// field of which the verifier checks again, or why the record is not even
/// that.
enum ReplyRecordReading: Sendable {
    case evidence(ReplyEvidence)
    case malformed(ReplyRecordFault)
}

/// Why a reply record is not even a claim: a closed vocabulary, in the
/// reading's order (the first failure wins).
enum ReplyRecordFault: String, CaseIterable, Sendable {
    case wrongRecordType
    case wrongZone
    /// Not a reply's name: 32 lowercase hex digits of a slot that is not
    /// zero, then `-reply`, and nothing else.
    case wrongRecordName
    /// A key outside the wire's reply fields.
    case unknownField
    /// A field the wire encrypts, stored in the clear.
    case unencryptedField
    /// A field the wire keeps in the clear, stored encrypted.
    case misplacedField
    /// A field is absent: every reply field is required.
    case missingField
    /// The version is not an Int.
    case malformedWireVersion
    /// The time is not a Date of whole seconds from 0 to 2^53.
    case malformedDecided
    /// The kind is not a String spelling one of the wire's kinds.
    case unknownKind
    /// The text is not bytes, or not 1 to 8,192 of them.
    case malformedText
    /// The signature is not 64 bytes.
    case malformedSignature
}

/// What one create-only save of a reply record came to.
enum ReplyRecordSave: String, Equatable, Sendable {
    /// iCloud saved it.
    case saved
    /// A record is there already under its name: nothing was written over
    /// it.
    case taken
    /// Nothing was saved.
    case failed
    /// It may or may not have been saved.
    case unconfirmed
}

/// What the stop record's own fetch result says.
enum StopPresence: String, Equatable, Sendable {
    /// A record is there under the stop's name.
    case stopped
    /// CloudKit reported no record by that ID.
    case absent
    /// Anything else: another error, or no result of its own. Never read as
    /// absent.
    case unreached
}

/// Which of one slot's names a deletion names: these three sets and no
/// other.
enum ReplySlotNames: Equatable, Sendable {
    /// The reply's alone: its record was read.
    case reply
    /// The offer's and the reply's: the slot ended.
    case offerAndReply
    /// The offer's, the reply's and the status's.
    case all
}

/// What one round's fetch brought back, unread. Its records leave it two
/// ways: one at a time, as `take` reads it, or all at once and unread, by
/// `letGo`. The fetch's own blocks hold the same records for as long as
/// CloudKit keeps the operation, so whoever is handed one empties it. It
/// hands out no CloudKit value and prints and reflects as its type's name.
struct ReplyRoundAnswer: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    private let fetched: StopResults

    fileprivate init(_ fetched: StopResults) { self.fetched = fetched }

    /// Takes the record under `slot`'s reply name out of the answer and
    /// reads it, here alone (lint-locked). A record there whose own ID is
    /// another reads as malformed. nil: no record came back under that name,
    /// or an error did.
    func take(_ slot: ReplySlotID) -> ReplyRecordReading? {
        guard let id = CloudKitReplyRecords.replyRecordID(of: slot), case .success(let record)? = fetched.take(id) else { return nil }
        guard record.recordID == id else { return .malformed(.wrongRecordName) }
        return CloudKitReplyRecords.reading(of: record)
    }

    /// Lets go of everything still in the answer, unread.
    func letGo() { fetched.letGo() }

    /// For tests: how many results are still held.
    var held: Int { fetched.count }

    var description: String { "ReplyRoundAnswer" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

enum CloudKitReplyRecords {
    // MARK: Names

    /// The approvals zone of the owner's private database.
    static var zoneID: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: ReplyWire.zoneName, ownerName: CKCurrentUserDefaultName)
    }

    /// The stop record's one ID: its one name, in the approvals zone.
    static var stopRecordID: CKRecord.ID {
        CKRecord.ID(recordName: ReplyWire.remoteStopName, zoneID: zoneID)
    }

    // MARK: Building

    /// THE one place an offer record is built, from an offer the Mac signed
    /// (#371: `SignedReplyOffer`, the signing file's, and nothing else):
    /// every wire field, each stored encrypted exactly when the wire lists
    /// it, under the slot's name in the approvals zone; an empty label or
    /// context left out. nil, and nothing built, for an empty pairing or
    /// signature, a time outside whole seconds from 0 to 2^53, or a
    /// suppressed context that is not empty.
    static func makeOfferRecord(_ offer: SignedReplyOffer) -> CKRecord? {
        guard let name = ReplyWire.name(of: .offer(slot: offer.slot.bytes)), !offer.pairing.isEmpty, !offer.signature.isEmpty,
              isWireTime(offer.minted), isWireTime(offer.expires),
              offer.contextState != .suppressed || offer.context.isEmpty else { return nil }
        let record = CKRecord(recordType: ReplyWire.RecordType.offer.rawValue, recordID: CKRecord.ID(recordName: name, zoneID: zoneID))
        for field in ReplyWire.OfferField.allCases {
            store(offerValue(field, of: offer), as: field.rawValue, encrypted: ReplyWire.encryptedOfferFields.contains(field), in: record)
        }
        return record
    }

    /// One field's value, the offer's own; nil for an empty label or
    /// context. Exhaustive on purpose: a new wire field does not compile
    /// until it is decided here.
    static func offerValue(_ field: ReplyWire.OfferField, of offer: SignedReplyOffer) -> CKRecordValue? {
        switch field {
        case .wireVersion: return ReplyWire.wireVersion as NSNumber
        case .kind: return offer.kind.token as NSString
        case .minted: return date(offer.minted)
        case .expires: return date(offer.expires)
        case .pairing: return Data(offer.pairing) as NSData
        case .label: return leftOutIfEmpty(offer.label)
        case .context: return leftOutIfEmpty(offer.context)
        case .contextState: return offer.contextState.token as NSString
        case .signature: return Data(offer.signature) as NSData
        }
    }

    /// THE one place a status record is built, from a status the Mac signed
    /// (#371: `SignedReplyStatus`, the signing file's, and nothing else):
    /// every wire field, each stored encrypted exactly when the wire lists
    /// it, under the slot's status name in the approvals zone; an empty
    /// reply digest left out. nil, and nothing built, for an empty pairing
    /// or signature, or a time outside whole seconds from 0 to 2^53.
    static func makeStatusRecord(_ status: SignedReplyStatus) -> CKRecord? {
        guard let name = ReplyWire.name(of: .status(slot: status.slot.bytes)), !status.pairing.isEmpty, !status.signature.isEmpty,
              isWireTime(status.time) else { return nil }
        let record = CKRecord(recordType: ReplyWire.RecordType.status.rawValue, recordID: CKRecord.ID(recordName: name, zoneID: zoneID))
        for field in ReplyWire.StatusField.allCases {
            store(statusValue(field, of: status), as: field.rawValue, encrypted: ReplyWire.encryptedStatusFields.contains(field), in: record)
        }
        return record
    }

    /// One field's value, the status's own; nil for an empty reply digest.
    /// Exhaustive on purpose: a new wire field does not compile until it is
    /// decided here.
    static func statusValue(_ field: ReplyWire.StatusField, of status: SignedReplyStatus) -> CKRecordValue? {
        switch field {
        case .wireVersion: return ReplyWire.wireVersion as NSNumber
        case .time: return date(status.time)
        case .pairing: return Data(status.pairing) as NSData
        case .code: return status.code.token as NSString
        case .reply: return leftOutIfEmpty(status.reply)
        case .signature: return Data(status.signature) as NSData
        }
    }

    /// Stores `value` under `key`, encrypted or in the clear as the wire
    /// says; nil leaves the field out.
    private static func store(_ value: CKRecordValue?, as key: String, encrypted: Bool, in record: CKRecord) {
        guard let value else { return }
        if encrypted {
            record.encryptedValues[key] = value
        } else {
            record[key] = value
        }
    }

    /// Bytes whose empty value is spelled by leaving the field out.
    private static func leftOutIfEmpty(_ bytes: [UInt8]) -> CKRecordValue? {
        bytes.isEmpty ? nil : Data(bytes) as NSData
    }

    /// A time of whole seconds as the Date a record holds.
    private static func date(_ seconds: Int) -> CKRecordValue {
        Date(timeIntervalSince1970: TimeInterval(seconds)) as NSDate
    }

    /// Whether `seconds` is a time a reply record may hold: 0 to 2^53.
    static func isWireTime(_ seconds: Int) -> Bool {
        seconds >= 0 && seconds <= ReplyClock.latestWall
    }

    /// Whether `date` is a time a reply record may hold: whole seconds from
    /// 0 to 2^53.
    static func isWireTime(_ date: Date) -> Bool {
        let seconds = date.timeIntervalSince1970
        return seconds.isFinite && seconds >= 0 && seconds <= TimeInterval(ReplyClock.latestWall)
            && seconds == seconds.rounded(.towardZero)
    }

    // MARK: Reading

    /// A reply record, read strictly: the record type, the zone and the name
    /// together (a reply only from a `Reply` under a reply's name, the slot
    /// from that name alone); then the exact field set, each field stored as
    /// the wire says, all of them present; then each value, the encrypted
    /// ones from the encrypted values only. The first failure wins.
    static func reading(of record: CKRecord) -> ReplyRecordReading {
        typealias Field = ReplyWire.ReplyField
        guard record.recordType == ReplyWire.RecordType.reply.rawValue else { return .malformed(.wrongRecordType) }
        guard record.recordID.zoneID.zoneName == ReplyWire.zoneName else { return .malformed(.wrongZone) }
        guard case .reply(let slot)? = ReplyWire.readName(record.recordID.recordName) else { return .malformed(.wrongRecordName) }
        let encrypted = Set(record.encryptedValues.allKeys())
        let clear = Set(record.allKeys()).subtracting(encrypted)
        let known = Set(Field.allCases.map(\.rawValue))
        let secret = Set(ReplyWire.encryptedReplyFields.map(\.rawValue))
        guard encrypted.union(clear).isSubset(of: known) else { return .malformed(.unknownField) }
        guard clear.isDisjoint(with: secret) else { return .malformed(.unencryptedField) }
        guard encrypted.isSubset(of: secret) else { return .malformed(.misplacedField) }
        guard encrypted.union(clear) == known else { return .malformed(.missingField) }
        guard let wireVersion = record[Field.wireVersion.rawValue] as? Int else { return .malformed(.malformedWireVersion) }
        guard let decided = record[Field.decided.rawValue] as? Date, isWireTime(decided) else { return .malformed(.malformedDecided) }
        guard let token = record.encryptedValues[Field.kind.rawValue] as? String,
              let kind = ReplyWire.ReplyKind.read(token) else { return .malformed(.unknownKind) }
        guard let text = record.encryptedValues[Field.text.rawValue] as? Data, !text.isEmpty,
              text.count <= ReplyTextPolicy.maxByteCount else { return .malformed(.malformedText) }
        guard let signature = record.encryptedValues[Field.signature.rawValue] as? Data,
              signature.count == ApprovalSigning.signatureByteCount else { return .malformed(.malformedSignature) }
        return .evidence(ReplyEvidence(wireVersion: wireVersion, slot: ApprovalSigning.lowercaseHex(slot), kind: kind.token,
                                       text: Array(text), decided: decided, signature: signature))
    }

    // MARK: The stop

    /// The stop's presence from its record's own fetch result (fetched by
    /// `stopRecordID`), judged by that name alone, as the phone's stop
    /// writer judges it: any record CloudKit hands back reads as stopped,
    /// and nothing of it is read, neither its type nor its fields. Only
    /// CloudKit's `unknownItem` for that record reads as absent; any other
    /// error, or no result of its own, is unreached, never absent.
    static func stopPresence(_ result: Result<CKRecord, any Error>?) -> StopPresence {
        switch result {
        case .success?: return .stopped
        case .failure(let error)?: return isMissing(error) ? .absent : .unreached
        case nil: return .unreached
        }
    }

    /// No record by that ID: CloudKit's `unknownItem`, as the record's own
    /// error.
    static func isMissing(_ error: any Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == CKErrorDomain && nsError.code == CKError.Code.unknownItem.rawValue
    }

    /// THE one place the stop's own result is taken from a fetch's
    /// per-record results: under the stop's full record ID (its name, its
    /// zone and that zone's owner), never by position and never by name
    /// alone, then judged by `stopPresence`. No result under that ID reads
    /// as unreached, whatever the batch said.
    static func stopPresence(in results: [CKRecord.ID: Result<CKRecord, any Error>]) -> StopPresence {
        stopPresence(results[stopRecordID])
    }

    /// THE stop-only fetch, built here so a test can play CloudKit's part on
    /// the real thing: the stop record by its one ID and nothing else; the
    /// record path's request ceiling on both timeouts, user-initiated, not
    /// long-lived. `completion` receives the stop's presence once, taken
    /// from the fetch's own per-record results (`stopPresence(in:)`). It
    /// goes to the approvals record path's seam, through its writer.
    static func makeStopFetchOperation(completion: @escaping @Sendable (StopPresence) -> Void) -> CKFetchRecordsOperation {
        let fetch = CKFetchRecordsOperation(recordIDs: [stopRecordID])
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        configuration.isLongLived = false
        configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout
        configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout
        fetch.configuration = configuration
        let fetched = StopResults()
        fetch.perRecordResultBlock = { id, result in fetched.note(id, result) }
        fetch.fetchRecordsResultBlock = { _ in
            guard let presence = fetched.finish() else { return }
            completion(presence)
        }
        return fetch
    }

    /// THE one deletion of the stop record (pinned whole), the owner's
    /// re-arm at the Mac alone reaches it: it takes no record ID and no name,
    /// only a completion; nothing to save and exactly the stop's one ID to
    /// delete; not long-lived; the record path's request ceiling on both
    /// timeouts; user-initiated. Never built through the record path's
    /// operation factory, never queued, sent again or remembered.
    /// `completion` receives, once, whether the stop's own result read
    /// deleted or already gone (`unknownItem`); any other result, or none
    /// of its own, is false.
    static func makeStopDeletionOperation(completion: @escaping @Sendable (Bool) -> Void) -> CKModifyRecordsOperation {
        let deletion = CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: [stopRecordID])
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        configuration.isLongLived = false
        configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout
        configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout
        deletion.configuration = configuration
        let deleted = StopDeletion()
        deletion.perRecordDeleteBlock = { id, result in deleted.note(id, result) }
        deletion.modifyRecordsResultBlock = { _ in
            guard let gone = deleted.finish() else { return }
            completion(gone)
        }
        return deletion
    }

    /// Whether `record` is a `type` record, an offer or a status, holding
    /// the wire's fields for it, those the wire encrypts as encrypted values
    /// and the others in the clear, and no other key (pinned whole). Only a
    /// field whose empty value is spelled by leaving it out may be absent.
    /// For the live reply database's own check, right before a save.
    static func isWhole(_ record: CKRecord, _ type: ReplyWire.RecordType) -> Bool {
        let fields: [String]
        let encrypted: [String]
        let leftOut: [String]
        switch type {
        case .offer:
            fields = ReplyWire.OfferField.allCases.map(\.rawValue)
            encrypted = ReplyWire.encryptedOfferFields.map(\.rawValue)
            leftOut = [ReplyWire.OfferField.label.rawValue, ReplyWire.OfferField.context.rawValue]
        case .status:
            fields = ReplyWire.StatusField.allCases.map(\.rawValue)
            encrypted = ReplyWire.encryptedStatusFields.map(\.rawValue)
            leftOut = [ReplyWire.StatusField.reply.rawValue]
        case .reply, .remoteStop:
            return false
        }
        let hidden = Set(record.encryptedValues.allKeys())
        let clear = Set(record.allKeys()).subtracting(hidden)
        return record.recordType == type.rawValue && clear == Set(fields).subtracting(encrypted)
            && hidden.isSubset(of: encrypted) && hidden.isSuperset(of: Set(encrypted).subtracting(leftOut))
    }

    // MARK: The round

    /// THE round's fetch for the reply seam, built here so a test can play
    /// CloudKit's part on the real thing: the stop record by its one ID,
    /// then the reply record of each slot in `slots` by its own name, and
    /// nothing else; with no slot, the stop alone. The stop-only fetch's
    /// configuration. `completion` receives, once: the stop's presence,
    /// judged from its own result (`stopPresence(in:)`); the pause iCloud
    /// asked for (`pause`); and the answer, unread. Under any presence but
    /// `absent` the answer is emptied before it is handed on.
    static func makeRoundFetchOperation(replies slots: [ReplySlotID],
                                        completion: @escaping @Sendable (StopPresence, Duration, ReplyRoundAnswer) -> Void)
        -> CKFetchRecordsOperation {
        let round = CKFetchRecordsOperation(recordIDs: [stopRecordID] + slots.compactMap { replyRecordID(of: $0) })
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        configuration.isLongLived = false
        configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout
        configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout
        round.configuration = configuration
        let fetched = StopResults()
        round.perRecordResultBlock = { id, result in fetched.note(id, result) }
        round.fetchRecordsResultBlock = { batch in
            guard let stop = fetched.finish() else { return }
            let asked = pause(askedBy: fetched.errors(with: batch))
            let answer = ReplyRoundAnswer(fetched)
            if stop != .absent { answer.letGo() }
            completion(stop, asked, answer)
        }
        return round
    }

    /// The longest pause of iCloud's that is honoured, in seconds.
    static let longestPause = 60

    /// The pause iCloud asked for: the largest retry-after on `errors`, a
    /// round's batch error and its records' own, in whole seconds, rounded
    /// up, at most `longestPause`. One that is not a finite number is the
    /// longest; with none it is zero.
    static func pause(askedBy errors: [any Error]) -> Duration {
        let asked: [Int] = errors.compactMap { ($0 as? CKError)?.retryAfterSeconds }.map {
            $0.isFinite ? Int(min(max($0, 0), Double(longestPause)).rounded(.up)) : longestPause
        }
        return .seconds(asked.max() ?? 0)
    }

    /// The reply record's ID for `slot`: its reply name in the approvals
    /// zone.
    static func replyRecordID(of slot: ReplySlotID) -> CKRecord.ID? {
        ReplyWire.name(of: .reply(slot: slot.bytes)).map { CKRecord.ID(recordName: $0, zoneID: zoneID) }
    }

    // MARK: One slot's names

    /// THE deletion of one slot's names for the reply seam (pinned whole):
    /// the set of `slot`'s names that `which` says, each in the approvals
    /// zone; nothing to save, and no name from anywhere but the slot's own
    /// ID. NOT ATOMIC: each name is deleted and answered on its own, so one
    /// name's failure holds back no other.
    /// Not long-lived; the record path's request ceiling on both timeouts;
    /// user-initiated. `completion` receives, once, whether the deletion is
    /// confirmed: every name's own result read deleted or already gone
    /// (`unknownItem`). Any other result for a name, or none, is false.
    static func makeSlotDeletionOperation(_ slot: ReplySlotID, _ which: ReplySlotNames, completion: @escaping @Sendable (Bool) -> Void)
        -> CKModifyRecordsOperation {
        let offer = ReplyWire.name(of: .offer(slot: slot.bytes))
        let reply = ReplyWire.name(of: .reply(slot: slot.bytes))
        let status = ReplyWire.name(of: .status(slot: slot.bytes))
        let names = switch which {
        case .reply: [reply]
        case .offerAndReply: [offer, reply]
        case .all: [offer, reply, status]
        }
        let doomed = names.compactMap { $0 }.map { CKRecord.ID(recordName: $0, zoneID: zoneID) }
        let removal = CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: doomed)
        removal.isAtomic = false
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        configuration.isLongLived = false
        configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout
        configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout
        removal.configuration = configuration
        let answers = SlotRemoval(doomed)
        removal.perRecordDeleteBlock = { id, result in answers.note(id, result) }
        removal.modifyRecordsResultBlock = { _ in
            guard let confirmed = answers.finish() else { return }
            completion(confirmed)
        }
        return removal
    }

    // MARK: The save

    /// THE save of one new record, built here so a test can play CloudKit's
    /// part on the real thing. CREATE-ONLY: one record to save and none to
    /// delete, under `.ifServerRecordUnchanged`, so a record already saved
    /// under its name is refused, never overwritten; the record path's
    /// request ceiling, user-initiated. `completion` receives `saveOutcome`
    /// once.
    static func makeCreateOperation(_ record: CKRecord, completion: @escaping @Sendable (ReplyRecordSave) -> Void)
        -> CKModifyRecordsOperation {
        let operation = CKModifyRecordsOperation(recordsToSave: [record], recordIDsToDelete: nil)
        operation.savePolicy = .ifServerRecordUnchanged
        operation.isAtomic = true
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        configuration.isLongLived = false
        configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout
        configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout
        operation.configuration = configuration
        let saved = CreateResult()
        operation.perRecordSaveBlock = { _, result in saved.note(result.map { _ in () }) }
        operation.modifyRecordsResultBlock = { batch in
            guard let outcome = saved.finish(batch: batch) else { return }
            completion(outcome)
        }
        return operation
    }

    /// What a save came to, the record's own result first:
    /// - the record's own failure → `taken` for `serverRecordChanged` (a
    ///   record is there under its name), else `failed`;
    /// - the batch succeeded → `saved`, or `unconfirmed` with no result of
    ///   the record's own;
    /// - the batch failed after the record's own result said saved →
    ///   `unconfirmed` (#371: the two disagree, so it may or may not have
    ///   been saved);
    /// - the batch failed, no result of the record's own → `taken` for
    ///   `serverRecordChanged`; `unconfirmed` for a timeout-class transport
    ///   error underneath; `failed` for a code in the alert lane's
    ///   definitive table or `invalidArguments`; anything else
    ///   `unconfirmed`.
    static func saveOutcome(record: Result<Void, any Error>?, batch: Result<Void, any Error>) -> ReplyRecordSave {
        if case .failure(let error)? = record { return isTaken(error) ? .taken : .failed }
        switch batch {
        case .success:
            return record == nil ? .unconfirmed : .saved
        case .failure(let error):
            guard record == nil else { return .unconfirmed }
            let nsError = CloudKitMessageSender.recordLevelError(error as NSError)
            if isTaken(nsError) { return .taken }
            if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.domain == NSURLErrorDomain,
               LidGuardPolicy.unconfirmedTransportErrorCodes.contains(underlying.code) {
                return .unconfirmed
            }
            guard nsError.domain == CKErrorDomain, let code = CKError.Code(rawValue: nsError.code),
                  code == .invalidArguments || CloudKitMessageSender.definitiveFailureText(code) != nil else { return .unconfirmed }
            return .failed
        }
    }

    /// A record is there already under the name: `serverRecordChanged`.
    static func isTaken(_ error: any Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == CKErrorDomain && nsError.code == CKError.Code.serverRecordChanged.rawValue
    }
}

/// The Mac's writer of offer and status records: each built here and saved
/// create-only through the reply seam. Built on one line, in the Replies
/// wiring (lint-locked).
struct ReplyRecordWriter: Sendable {
    let database: any ReplyRecordDatabase

    /// Saves the signed offer's record once. An offer not fit to build is
    /// not submitted, and fails.
    func save(_ offer: SignedReplyOffer, completion: @escaping @Sendable (ReplyRecordSave) -> Void) {
        guard let record = CloudKitReplyRecords.makeOfferRecord(offer) else { return completion(.failed) }
        database.submit(CloudKitReplyRecords.makeCreateOperation(record, completion: completion))
    }

    /// Saves the signed status's record once. A status not fit to build is
    /// not submitted, and fails.
    func save(_ status: SignedReplyStatus, completion: @escaping @Sendable (ReplyRecordSave) -> Void) {
        guard let record = CloudKitReplyRecords.makeStatusRecord(status) else { return completion(.failed) }
        database.submit(CloudKitReplyRecords.makeCreateOperation(record, completion: completion))
    }
}

/// #371: the verifier's evidence, which this file reads out of a reply
/// record, prints, debug-prints, dumps and reflects as its type's name and
/// nothing more: never a byte of the text or the signature.
extension ReplyEvidence: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String { "ReplyEvidence" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// Holds the record's own result until the batch result arrives, then says
/// what the save came to, once (`CloudKitReplyRecords.saveOutcome`). It
/// keeps only whether the record saved or why it did not: a record handed
/// back is never read.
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

    func finish(batch: Result<Void, any Error>) -> ReplyRecordSave? {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return nil }
        finished = true
        return CloudKitReplyRecords.saveOutcome(record: record, batch: batch)
    }
}

/// Holds a stop fetch's per-record results, by full record ID, until the
/// batch result arrives, then says once what the stop's own result reads as
/// (`CloudKitReplyRecords.stopPresence(in:)`). Each ID's first result is its
/// own; nothing of the stop's record is read. For the round's fetch it keeps
/// the results, unread, until its answer (`ReplyRoundAnswer`) takes each out
/// or lets them go.
private final class StopResults: @unchecked Sendable {
    private let lock = NSLock()
    private var results: [CKRecord.ID: Result<CKRecord, any Error>] = [:]
    private var finished = false

    func note(_ id: CKRecord.ID, _ result: Result<CKRecord, any Error>) {
        lock.lock()
        defer { lock.unlock() }
        if results[id] == nil { results[id] = result }
    }

    func finish() -> StopPresence? {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return nil }
        finished = true
        return CloudKitReplyRecords.stopPresence(in: results)
    }

    /// The batch's error and every record's own.
    func errors(with batch: Result<Void, any Error>) -> [any Error] {
        lock.lock()
        defer { lock.unlock() }
        var errors: [any Error] = []
        if case .failure(let error) = batch { errors.append(error) }
        for case .failure(let error) in results.values { errors.append(error) }
        return errors
    }

    /// The result under `id`, held here no longer.
    func take(_ id: CKRecord.ID) -> Result<CKRecord, any Error>? {
        lock.lock()
        defer { lock.unlock() }
        return results.removeValue(forKey: id)
    }

    /// Every result still held, let go of.
    func letGo() {
        lock.lock()
        defer { lock.unlock() }
        results = [:]
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return results.count
    }
}

/// Holds the stop deletion's own result, under the stop's full record ID,
/// until the batch result arrives, then says once whether the stop is gone:
/// its own result read deleted, or `unknownItem` (already gone).
private final class StopDeletion: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<Void, any Error>?
    private var finished = false

    func note(_ id: CKRecord.ID, _ result: Result<Void, any Error>) {
        lock.lock()
        defer { lock.unlock() }
        if id == CloudKitReplyRecords.stopRecordID, self.result == nil { self.result = result }
    }

    func finish() -> Bool? {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return nil }
        finished = true
        switch result {
        case .success?: return true
        case .failure(let error)?: return CloudKitReplyRecords.isMissing(error)
        case nil: return false
        }
    }
}

/// Holds each asked name's own result of a slot's deletion, by full record
/// ID, until the batch result arrives, then says once whether the deletion
/// is confirmed: every asked name's own result read deleted, or
/// `unknownItem` (already gone). A name that read as neither stays so,
/// whatever else is answered for it; one with no result of its own leaves
/// the deletion unconfirmed.
private final class SlotRemoval: @unchecked Sendable {
    private let lock = NSLock()
    private let asked: [CKRecord.ID]
    /// Whether each answered name is gone.
    private var gone: [CKRecord.ID: Bool] = [:]
    private var finished = false

    init(_ asked: [CKRecord.ID]) {
        self.asked = asked
    }

    func note(_ id: CKRecord.ID, _ result: Result<Void, any Error>) {
        lock.lock()
        defer { lock.unlock() }
        let isGone = switch result {
        case .success: true
        case .failure(let error): CloudKitReplyRecords.isMissing(error)
        }
        gone[id] = isGone && gone[id] != false
    }

    func finish() -> Bool? {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return nil }
        finished = true
        return !asked.isEmpty && asked.allSatisfy { gone[$0] == true }
    }
}
