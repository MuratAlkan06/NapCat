// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing

/// F4 replies on the Mac (#365): the locks over the reply records' file,
/// beside lock 4 of `ApprovalRecordPathStructureTests` (CloudKit by path, its
/// own exact list of CloudKit names, nothing run, a seam no app type adopts)
/// and the reply wire's per-name sites (`ReplyVerifierTests`).
///
/// 1. Unwired for replies (AMENDED, re-cut for the stop, deliberate): the
///    file declares exactly the types its list names; outside the file its
///    types are named on pinned lines alone, each exactly so often — the
///    approvals record path's stop read (the stop's ID in the decision
///    fetch, the round's presence, the selection of the stop's own result)
///    and the approvals live check's stop ID — and by no other line of the
///    four targets, however spelled. AMENDED (#388, deliberate): and the
///    live reply database's lines in the container's file — its factory, its
///    declaration and its check's lines (was: the stop's lines alone).
/// 2. Create-only: two record constructions and one save operation, each on
///    its pinned line, however spelled; one save policy,
///    `.ifServerRecordUnchanged`; atomic; nothing deleted, and no word of a
///    deletion but the save's empty list — AMENDED (stop remote control,
///    deliberate): and the stop record's one deletion, its builder's and its
///    result holder's lines alone (its builder pinned whole by
///    `RemoteStopStructureTests`). AMENDED (#388, deliberate): and one
///    slot's deletion, not atomic, its builder's lines alone, pinned whole
///    here (`pins`) with the live check's reading of a record's fields (was:
///    the stop's deletion alone).
/// 3. Every operation goes to the seam: the factory is named by its
///    declaration and the writer's two submits alone, the seam's `submit` by
///    its requirement and those two, and the operation by the factory's own
///    lines. AMENDED (#388, deliberate): the seam has two requirements, a
///    modify operation's and a fetch's (was: one). The round's fetch is
///    pinned whole (#395).
/// 4. The stop's own result, judged at one site (stop remote control): the
///    judgment, the missing check and the selection by the stop's full
///    record ID, each pinned whole; every line of the file naming the
///    judgment or the missing check, and every one returning a presence,
///    each exactly so often (the result holders' lines included). AMENDED
///    (#388, deliberate): and the slot deletion's holder's line (was: the
///    stop's two holders alone).
///
/// 4b. A reply record is read on one line, as it is taken out of its
///    round's answer, and taken out on one line, in the reply rounds; the
///    answer is let go of where it is made and by the offer flow (#395).
///
/// 5. Built where the wiring builds them (#388): the remembered names'
///    store on one line of the Replies factory; the status desk and the
///    offer flow each on one line where the host is built. Each is named
///    there, on its declaration, where it is handed on and, the first two,
///    where the flow holds what it is handed, alone, however a construction
///    of one is spelled. AMENDED (deliberate; was: none of the three built).
///    AMENDED (#395, deliberate): and the reply rounds (was: those three).
///
/// Each lock is a pure function over `uncutPathSources()` and fails on each
/// of its canaries, so none can pass vacuously.
struct CloudKitReplyRecordStructureTests {
    typealias Sources = ApprovalChannelStructureTests.Sources
    typealias RecordPath = ApprovalRecordPathStructureTests

    static let file = RecordPath.replyRecordsFile

    // MARK: - 1. Unwired for replies; the stop at its pinned sites

    /// The file's types, each declared once in it: exactly these, private
    /// ones included (`declaredTypeFailures`). AMENDED (#371, deliberate):
    /// the offer's and the status's plain field structs are gone; the
    /// builders take the values the Mac signed (the signing file's, held by
    /// `ReplyOfferValueStructureTests`).
    // AMENDED (#388, deliberate): eleven types, the slot deletion's result
    // holder among them (was: ten).
    // AMENDED (#395, deliberate): thirteen, a round's answer and which names
    // a deletion names among them (was: eleven).
    static let types: [(name: String, declaration: String)] = [
        ("ReplyRecordDatabase", "protocol ReplyRecordDatabase: AnyObject, Sendable {"),
        ("ReplyRecordReading", "enum ReplyRecordReading: Sendable {"),
        ("ReplyRecordFault", "enum ReplyRecordFault: String, CaseIterable, Sendable {"),
        ("ReplyRecordSave", "enum ReplyRecordSave: String, Equatable, Sendable {"),
        ("StopPresence", "enum StopPresence: String, Equatable, Sendable {"),
        ("ReplySlotNames", "enum ReplySlotNames: Equatable, Sendable {"),
        ("ReplyRoundAnswer", "struct ReplyRoundAnswer: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {"),
        ("CloudKitReplyRecords", "enum CloudKitReplyRecords {"),
        ("ReplyRecordWriter", "struct ReplyRecordWriter: Sendable {"),
        ("CreateResult", "private final class CreateResult: @unchecked Sendable {"),
        ("StopResults", "private final class StopResults: @unchecked Sendable {"),
        ("StopDeletion", "private final class StopDeletion: @unchecked Sendable {"),
        ("SlotRemoval", "private final class SlotRemoval: @unchecked Sendable {"),
    ]
    /// Aliases local to one function of the file: declared there, and no
    /// name another file could reach.
    static let localAliases: [(name: String, declaration: String)] = [
        ("Field", "typealias Field = ReplyWire.ReplyField"),
    ]
    static let typePattern = #"\b(?:"# + types.map(\.name).joined(separator: "|") + #")\b"#

    /// A type declaration, nested or not, with any modifiers: its name.
    static let declarationPattern = #"\b(?:class|struct|enum|protocol|actor|typealias)\s+(`?)([A-Za-z_][A-Za-z0-9_]*)\1"#

    /// The stop's members and type, named outside the file on these lines
    /// alone, each exactly so often (a line naming two counts two). The
    /// approvals record path: the stop's ID in the decision fetch, the
    /// round's presence, the selection of the stop's own result, the stop
    /// rule's reading of it, the writer's stop-only read and its answer, the
    /// writer's one stop deletion. The approvals live check: the stop's ID.
    /// The toggle: the re-arm's read of the stop.
    // AMENDED (#388, deliberate): in the container's file, the stop's ID on
    // two lines, the approvals live check's and the reply live check's, and
    // the live reply database's factory, its declaration and its check's two
    // reads of a record's fields (was: the approvals live check's one line).
    // AMENDED (#388, deliberate): and the remembered names' three lines: the
    // seam held and handed in, and one slot's deletion (was: none).
    // AMENDED (#395, deliberate): the deletion's line names one of three sets
    // of names, and the store's purposes say which on one line more (was:
    // with or without the status's name, on the deletion's line).
    // AMENDED (#388, deliberate): and the status desk's four lines: the
    // writer held and handed in, and a save's outcome taken twice, the
    // offer's and the status's (was: none).
    // AMENDED (#388, deliberate): and the offer flow's five lines: the seam
    // held and handed in with the writer, the round's one fetch, the stop's
    // presence and the offer's save as each comes back (was: none).
    // AMENDED (#395, deliberate): the round's return names its answer beside
    // the stop's presence (was: the presence alone).
    // AMENDED (#395, deliberate): and the reply rounds' two lines, which take
    // that answer (was: none).
    static let stopSites: [String: [String: Int]] = [
        RecordPath.recordPathFile: [
            "let operation = CKFetchRecordsOperation(recordIDs: asked.map { decisionRecordID($0) } + [CloudKitReplyRecords.stopRecordID])": 1,
            "let stop: StopPresence": 1,
            "fileprivate init(asked: [PromptID], readings: [PromptID: DecisionFetchReading], stop: StopPresence, retryAfter: Double?) {": 1,
            "static func reading(asked: [PromptID], results: [String: Result<CKRecord, any Error>], stop: StopPresence,": 1,
            "return DecisionRound.reading(asked: asked, results: results, stop: CloudKitReplyRecords.stopPresence(in: byID), batch: batch)": 1,
            "static func stopHold(_ presence: StopPresence, inForce: Bool) -> RemoteStopHold? {": 1,
            "func readStop(completion: @escaping @Sendable (StopPresence) -> Void) {": 1,
            "database.submit(CloudKitReplyRecords.makeStopFetchOperation(completion: completion))": 1,
            "let presence: StopPresence": 1,
            "database.submit(CloudKitReplyRecords.makeStopDeletionOperation(completion: completion))": 1,
        ],
        ApprovalChannelStructureTests.toggleFile: [
            "private let readStop: (@escaping @Sendable (StopPresence) -> Void) -> Void": 1,
            "readStop: @escaping (@escaping @Sendable (StopPresence) -> Void) -> Void,": 1,
            "private func rearmRead(_ presence: StopPresence, number: Int, generation: Int) {": 1,
        ],
        "CloudKitMessageSender.swift": [
            "isInApprovalsZone(id) && id.recordName == CloudKitReplyRecords.stopRecordID.recordName": 2,
            PhoneTransportStructureTests.replyFactoryHead: 1,
            PhoneTransportStructureTests.replyDatabaseHead: 1,
            "case .offer?: return CloudKitReplyRecords.isWhole(record, .offer)": 1,
            "case .status?: return CloudKitReplyRecords.isWhole(record, .status)": 1,
        ],
        namesFile: [
            "private let database: any ReplyRecordDatabase": 1,
            "init(stored: Any?, database: any ReplyRecordDatabase, queue: DispatchQueue, clock: @escaping @Sendable () -> ReplyClockReading,": 1,
            namesDeletionLine: 1,
            "var names: ReplySlotNames {": 1,
        ],
        roundsFile: [
            ReplyRoundsStructureTests.handOverHead: 1, ReplyRoundsStructureTests.handOnReplyHead: 1,
        ],
        deskFile: [
            "private let writer: ReplyRecordWriter": 1,
            "init(signer: MacSigner, writer: ReplyRecordWriter, queue: DispatchQueue, clock: @escaping @Sendable () -> ReplyClockReading,": 1,
            "func saved(_ slot: ReplySlotID, _ save: ReplyRecordSave) {": 1,
            "private func answered(_ slot: ReplySlotID, _ save: ReplyRecordSave) {": 1,
        ],
        flowFile: [
            "private let database: any ReplyRecordDatabase": 1, "private let writer: ReplyRecordWriter": 1,
            "init(doors: ReplyOfferDoors, database: any ReplyRecordDatabase, names: ReplyRecordNames, signer: MacSigner, writer: ReplyRecordWriter,": 2,
            ReplyOfferFlowStructureTests.roundLine: 1, ReplyOfferFlowStructureTests.presenceLine: 2,
            "private func returned(_ slot: ReplySlotID, _ save: ReplyRecordSave) {": 1,
        ],
        // AMENDED (#388, deliberate): and the Replies wiring's two lines: the
        // seam taken where the host is built, and the one writer built over
        // it (was: no app source builds the writer).
        wiringFile: [hostHeadLine: 1, RepliesStructureTests.writerLine: 1],
    ]
    /// #388: the Replies wiring's file.
    static let wiringFile = ReplyLinkHostStructureTests.switchFile
    /// #388: the offer flow holds the seam and the writer it is handed.
    static let flowFile = ReplyOfferFlowStructureTests.file
    /// #388: the status desk holds the writer it is handed.
    static let deskFile = "ReplyStatusDesk.swift"
    /// #388: the remembered names' store holds the seam it is handed and
    /// submits one operation on it: a deletion of a remembered slot's names,
    /// on one line.
    static let namesFile = "ReplyRecordNames.swift"
    static let namesDeletionLine = "database.submit(CloudKitReplyRecords.makeSlotDeletionOperation(deletion.slot, "
        + "deletion.purpose.names) { [queue, weak self] confirmed in"
    /// #395: the reply rounds take a round's answer.
    static let roundsFile = ReplyLinkHostStructureTests.roundsFile

    /// The types `text` declares, by name, nested or not (whole-line
    /// comments are already removed; a trailing one is read as code).
    static func declaredTypes(_ text: String) -> Set<String> {
        guard let regex = try? NSRegularExpression(pattern: declarationPattern) else { return ["<bad pattern>"] }
        let code = LidGuardStructureTests.codeOnly(text)
        return Set(regex.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap {
            Range($0.range(at: 2), in: code).map { String(code[$0]) }
        })
    }

    /// `sources`: `uncutPathSources()`.
    static func unwiredFailures(_ sources: Sources) -> [String] {
        let records = RecordPath.text(file, in: sources)
        var failures: [String] = (types + localAliases).filter { !records.contains($0.declaration) }
            .map { "'\($0.declaration)' not found in \(file) — the unwired lock would be vacuous" }
        let declared: Set<String> = Set((types + localAliases).map(\.name))
        for copy in LidGuardStructureTests.constructorScanCopies(records) where declaredTypes(copy) != declared {
            failures.append("\(file) declares \(declaredTypes(copy).sorted()) — exactly \(declared.sorted())")
        }
        for (name, text) in sources where name != file {
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                failures += RecordPath.siteFailures(typePattern, in: copy, file: name, allowed: stopSites[name] ?? [:],
                                                    rule: "outside the file, the reply records' types are named on pinned lines alone")
            }
        }
        for site in stopSites.keys where !sources.contains(where: { $0.name == site }) {
            failures.append("\(site) is not where the stop's site pin looks — it would be vacuous")
        }
        return RecordPath.unique(failures)
    }

    // AMENDED (#388, deliberate): the types are named on pinned lines alone,
    // the live reply database's among them (was: by no app source, but for
    // the stop's).
    @Test func theReplyRecordsTypesAreNamedOnPinnedLinesAlone() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.unwiredFailures(sources).isEmpty, "\(Self.unwiredFailures(sources))")
        #expect(sources.contains { $0.name == ApprovalChannelStructureTests.serverPath }, "vacuity: the channel's files are read, by path")
        let mutants: [(String, Sources)] = [
            ("the app builds the writer", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nlet zz = ReplyRecordWriter(database: d)" }),
            ("the Replies wiring builds a second writer", Self.mutate(sources, Self.wiringFile) { $0 + "\nfunc zz(_ d: D) -> Any { ReplyRecordWriter(database: d) }" }),
            ("the toggle reads a reply record", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0 + "\nfunc zz(_ r: R) -> Any { CloudKitReplyRecords.reading(of: r) }" }),
            ("the verifier takes a reading", Self.mutate(sources, "ReplyVerifier.swift") { $0 + "\nfunc zz(_ r: ReplyRecordReading) {}" }),
            ("the model reads the stop", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet zz = StopPresence.stopped" }),
            ("the container's file holds the seam", Self.mutate(sources, "CloudKitMessageSender.swift") {
                $0 + "\nlet zz: (any ReplyRecordDatabase)? = nil" }),
            ("the record path builds an offer", Self.mutate(sources, RecordPath.recordPathFile) {
                $0 + "\nfunc zz(_ o: SignedReplyOffer) -> Any? { CloudKitReplyRecords.makeOfferRecord(o) }" }),
            ("a channel source names a reading", Self.mutate(sources, ApprovalChannelStructureTests.serverPath) {
                $0 + "\nlet zz: ReplyRecordReading? = nil" }),
            ("a backticked writer in the table", Self.mutate(sources, "ReplySlots.swift") { $0 + "\nlet zz = `ReplyRecordWriter`.self" }),
            ("a save outcome in the seam's target", Self.mutate(sources, "Sources/NapCatSeam/SeamSocket.swift") {
                $0 + "\nlet zz = ReplyRecordSave.saved" }),
            ("a fault read in the intake", Self.mutate(sources, ApprovalChannelStructureTests.intakeFile) {
                $0 + "\nlet zz = ReplyRecordFault.allCases" }),
            ("a declaration renamed", Self.mutate(sources, Self.file) {
                $0.replacingOccurrences(of: "enum StopPresence: String, Equatable, Sendable {", with: "enum StopPresence: String, Sendable {") }),
            ("a further type in the file", Self.mutate(sources, Self.file) { $0 + "\nstruct ReplySpare {}" }),
            ("a private type in the file", Self.mutate(sources, Self.file) { $0 + "\nprivate enum Spare { case one }" }),
            ("a nested type in the file", Self.mutate(sources, Self.file) {
                $0.replacingOccurrences(of: "enum CloudKitReplyRecords {", with: "enum CloudKitReplyRecords {\n    typealias Spare = Int") }),
            // #388: the live reply database's lines, each at its one site.
            ("a second conformer in the container's file", Self.mutate(sources, "CloudKitMessageSender.swift") {
                $0 + "\nprivate final class SpareDatabase: ReplyRecordDatabase, @unchecked Sendable {}" }),
            ("the container's file builds a reply operation", Self.mutate(sources, "CloudKitMessageSender.swift") {
                $0 + "\nlet zz = CloudKitReplyRecords.makeRoundFetchOperation(replies: []) { _, _, _ in }" }),
            ("the check's reading of an offer gone", Self.mutate(sources, "CloudKitMessageSender.swift") {
                $0.replacingOccurrences(of: "return CloudKitReplyRecords.isWhole(record, .offer)", with: "return true") }),
            ("the database held by the model", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz: (any ReplyRecordDatabase)? = nil" }),
            ("a second deletion in the names' store", Self.mutate(sources, Self.namesFile) {
                $0 + "\nfunc zz(_ d: D, _ s: ReplySlotID) { d.submit(CloudKitReplyRecords.makeSlotDeletionOperation(s, .all) { _ in }) }" }),
            ("the names' store fetches", Self.mutate(sources, Self.namesFile) {
                $0 + "\nfunc zz(_ d: D) { d.submit(CloudKitReplyRecords.makeRoundFetchOperation(replies: []) { _, _, _ in }) }" }),
            ("the names' store builds a writer", Self.mutate(sources, Self.namesFile) {
                $0 + "\nfunc zz(_ d: D) -> Any { ReplyRecordWriter(database: d) }" }),
            ("the status named at an end mark", Self.mutate(sources, Self.namesFile) {
                $0.replacingOccurrences(of: "makeSlotDeletionOperation(deletion.slot, deletion.purpose.names)", with: "makeSlotDeletionOperation(deletion.slot, .all)") }),
            ("the rounds read a reply record", Self.mutate(sources, Self.roundsFile) { $0 + "\nfunc zz(_ r: ReplyRecordReading) {}" }),
            ("the rounds take a second answer", Self.mutate(sources, Self.roundsFile) { $0 + "\nfunc zz(_ a: ReplyRoundAnswer) {}" }),
            ("the desk takes a round's answer", Self.mutate(sources, Self.deskFile) { $0 + "\nfunc zz(_ a: ReplyRoundAnswer) {}" }),
            ("the status desk builds a writer", Self.mutate(sources, Self.deskFile) {
                $0 + "\nfunc zz(_ d: D) -> Any { ReplyRecordWriter(database: d) }" }),
            ("the status desk deletes a slot's names", Self.mutate(sources, Self.deskFile) {
                $0 + "\nfunc zz(_ d: D, _ s: ReplySlotID) { d.submit(CloudKitReplyRecords.makeSlotDeletionOperation(s, .all) { _ in }) }" }),
            ("the offer flow builds a writer", Self.mutate(sources, Self.flowFile) {
                $0 + "\nfunc zz(_ d: D) -> Any { ReplyRecordWriter(database: d) }" }),
            ("the offer flow deletes a slot's names", Self.mutate(sources, Self.flowFile) {
                $0 + "\nfunc zz(_ d: D, _ s: ReplySlotID) { d.submit(CloudKitReplyRecords.makeSlotDeletionOperation(s, .all) { _ in }) }" }),
            ("the offer flow reads a reply record", Self.mutate(sources, Self.flowFile) {
                $0 + "\nfunc zz(_ r: ReplyRecordReading) {}" }),
            ("a further stop site in the live checks", Self.mutate(sources, "CloudKitMessageSender.swift") {
                $0 + "\nlet zz = CloudKitReplyRecords.stopRecordID" }),
            ("the record path reads the stop by a bare result", Self.mutate(sources, RecordPath.recordPathFile) {
                $0 + "\nlet zz = CloudKitReplyRecords.stopPresence(nil)" }),
            ("the stop's site line names a second type", Self.mutate(sources, RecordPath.recordPathFile) {
                $0.replacingOccurrences(of: "let stop: StopPresence", with: "let stop: StopPresence; let zz: ReplyRecordSave? = nil") }),
            ("a pinned stop site gone", Self.mutate(sources, "CloudKitMessageSender.swift") {
                $0.replacingOccurrences(of: "id.recordName == CloudKitReplyRecords.stopRecordID.recordName", with: "id.recordName == \"remote-stop\"") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.unwiredFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        // Over-match controls: names that only contain a type's name, and a
        // whole-line comment naming them.
        #expect(Self.unwiredFailures(Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nlet replyRecordWriterCount = 0, stopPresenceNote = 1, zzCloudKitReplyRecordsName = 2"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never ReplyRecordWriter(database:), never StopPresence.stopped")
        }).isEmpty)
    }

    // MARK: - 2. Create-only, and 3. every operation goes to the seam

    static let offerConstruction =
        "let record = CKRecord(recordType: ReplyWire.RecordType.offer.rawValue, recordID: CKRecord.ID(recordName: name, zoneID: zoneID))"
    static let statusConstruction =
        "let record = CKRecord(recordType: ReplyWire.RecordType.status.rawValue, recordID: CKRecord.ID(recordName: name, zoneID: zoneID))"
    static let operationConstruction = "let operation = CKModifyRecordsOperation(recordsToSave: [record], recordIDsToDelete: nil)"
    /// AMENDED (stop remote control, deliberate): the stop-only fetch, built
    /// once, of the stop record's one ID alone; its factory is named by its
    /// declaration here and by the approvals writer's one submit alone.
    static let stopFetchConstruction = "let fetch = CKFetchRecordsOperation(recordIDs: [stopRecordID])"
    static let stopFetchHead = "static func makeStopFetchOperation(completion: @escaping @Sendable (StopPresence) -> Void) -> CKFetchRecordsOperation {"
    static let stopDeletionConstruction = "let deletion = CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: [stopRecordID])"
    static let roundConstruction = "let round = CKFetchRecordsOperation(recordIDs: [stopRecordID] + slots.compactMap { replyRecordID(of: $0) })"
    static let slotDeletionConstruction = "let removal = CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: doomed)"
    // AMENDED (#388, deliberate): one slot's deletion and the round's fetch,
    // each built once (was: the save, the stop's deletion and the stop-only
    // fetch).
    static let constructions: [String: [String: Int]] = [
        "CKRecord": [offerConstruction: 1, statusConstruction: 1],
        "CKModifyRecordsOperation": [operationConstruction: 1, stopDeletionConstruction: 1, slotDeletionConstruction: 1],
        "CKFetchRecordsOperation": [stopFetchConstruction: 1, roundConstruction: 1],
    ]
    /// Every line of the file with a word of a deletion: the save's empty
    /// list, and the stop's one deletion (its builder and its result's
    /// holder), each exactly so often.
    // AMENDED (#388, deliberate): and one slot's deletion, its builder's
    // three lines (was: the save's empty list and the stop's deletion).
    // AMENDED (#395, deliberate): that builder's first line takes one of
    // three sets of names (was: with or without the status's).
    static let deletionWordSites: [String: Int] = [
        operationConstruction: 1,
        RemoteStopStructureTests.deletionHead: 1,
        stopDeletionConstruction: 2,
        "deletion.configuration = configuration": 1,
        "let deleted = StopDeletion()": 2,
        "deletion.perRecordDeleteBlock = { id, result in deleted.note(id, result) }": 3,
        "deletion.modifyRecordsResultBlock = { _ in": 1,
        "guard let gone = deleted.finish() else { return }": 1,
        "return deletion": 1,
        "private final class StopDeletion: @unchecked Sendable {": 1,
        slotDeletionHead: 1,
        slotDeletionConstruction: 1,
        "removal.perRecordDeleteBlock = { id, result in answers.note(id, result) }": 1,
    ]
    static let slotDeletionHead =
        "static func makeSlotDeletionOperation(_ slot: ReplySlotID, _ which: ReplySlotNames, completion: @escaping @Sendable (Bool) -> Void)"
    static let savePolicy = "operation.savePolicy = .ifServerRecordUnchanged"
    static let atomic = "operation.isAtomic = true"
    static let notAtomic = "removal.isAtomic = false"
    static let factoryHead = "static func makeCreateOperation(_ record: CKRecord, completion: @escaping @Sendable (ReplyRecordSave) -> Void)"
    static let submitLine = "database.submit(CloudKitReplyRecords.makeCreateOperation(record, completion: completion))"
    static let requirement = "func submit(_ operation: CKModifyRecordsOperation)"
    static let fetchRequirement = "func submit(_ operation: CKFetchRecordsOperation)"
    static let factorySites: [String: Int] = [factoryHead: 1, submitLine: 2]
    // AMENDED (#388, deliberate): the seam's fetch requirement (was: its one
    // requirement and the writer's two submits).
    static let submitSites: [String: Int] = [requirement: 1, fetchRequirement: 1, submitLine: 2]
    /// Every line naming `operation`: the seam's parameter, then the factory
    /// building, configuring and returning it.
    // AMENDED (#388, deliberate): the fetch requirement's parameter too (was:
    // the modify requirement's alone).
    static let operationSites: [String: Int] = [
        requirement: 1, fetchRequirement: 1, operationConstruction: 1, savePolicy: 1, atomic: 1, "operation.configuration = configuration": 1,
        "operation.perRecordSaveBlock = { _, result in saved.note(result.map { _ in () }) }": 1,
        "operation.modifyRecordsResultBlock = { batch in": 1, "return operation": 1,
    ]

    /// `sources`: `uncutPathSources()`.
    static func saveFailures(_ sources: Sources) -> [String] {
        let records = RecordPath.text(file, in: sources)
        guard records.contains("enum CloudKitReplyRecords {") else {
            return ["'enum CloudKitReplyRecords {' not found in \(file) — the save locks would be vacuous"]
        }
        var failures: [String] = RecordPath.constructionFailures(records, file: file, lines: constructions)
        for copy in LidGuardStructureTests.constructorScanCopies(records) {
            failures += RecordPath.siteFailures(#"\bsavePolicy\b"#, in: copy, file: file, allowed: [savePolicy: 1],
                                                rule: "one save policy: create-only")
            // AMENDED (#388, deliberate): one slot's deletion is not atomic
            // (was: the save's line alone).
            failures += RecordPath.siteFailures(#"\bisAtomic\b"#, in: copy, file: file, allowed: [atomic: 1, notAtomic: 1],
                                                rule: "the one save is atomic, and one slot's deletion is not: each name on its own")
            failures += RecordPath.siteFailures(#"(?i)delet"#, in: copy, file: file, allowed: deletionWordSites,
                                                rule: "nothing deleted but the stop, once, and one slot's names: no word of a deletion but the save's empty list and the two deletions' lines")
            failures += RecordPath.siteFailures(#"\bmakeCreateOperation\b"#, in: copy, file: file, allowed: factorySites,
                                                rule: "the save's factory is reached by the writer's two submits alone")
            failures += RecordPath.siteFailures(#"\bsubmit\b"#, in: copy, file: file, allowed: submitSites,
                                                rule: "the seam is named by its two requirements and the writer's two submits alone")
            failures += RecordPath.siteFailures(#"\boperation\b"#, in: copy, file: file, allowed: operationSites,
                                                rule: "the factory builds, configures and returns its operation, nothing else")
        }
        for (name, text) in sources where name != file && RecordPath.hits(#"\bmakeCreateOperation\b"#, in: text) {
            failures.append("'makeCreateOperation' in \(name) — only the reply records' writer reaches the save's factory")
        }
        failures += RecordPath.siteFailures(#"\bmakeStopFetchOperation\b"#, in: records, file: file, allowed: [stopFetchHead: 1],
                                            rule: "the stop-only fetch's factory is declared once")
        for (name, text) in sources where name != file {
            failures += RecordPath.siteFailures(#"\bmakeStopFetchOperation\b"#, in: text, file: name,
                                                allowed: name == RecordPath.recordPathFile ? [RecordPath.stopReadSubmit: 1] : [:],
                                                rule: "the stop-only fetch is reached by the approvals writer's one stop read alone")
        }
        return RecordPath.unique(failures)
    }

    @Test func theSavesAreCreateOnlyAndGoToTheSeam() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.saveFailures(sources).isEmpty, "\(Self.saveFailures(sources))")
        let returned = "        return operation\n"
        #expect(RecordPath.text(Self.file, in: sources).contains(returned), "vacuity: the factory's return is the anchor")
        func changed(_ transform: (String) -> String) -> Sources { Self.mutate(sources, Self.file, transform) }
        let mutants: [(String, Sources)] = [
            ("an upsert", changed { $0.replacingOccurrences(of: Self.savePolicy, with: "operation.savePolicy = .allKeys") }),
            ("changed keys written over", changed { $0.replacingOccurrences(of: Self.savePolicy, with: "operation.savePolicy = .changedKeys") }),
            ("a second save policy", changed { $0.replacingOccurrences(of: returned, with: "        operation.savePolicy = .allKeys\n" + returned) }),
            ("not atomic", changed { $0.replacingOccurrences(of: Self.atomic, with: "operation.isAtomic = false") }),
            ("the stop deleted with a save", changed {
                $0.replacingOccurrences(of: "recordIDsToDelete: nil)", with: "recordIDsToDelete: [stopRecordID])") }),
            ("a deletion factory", changed {
                $0 + "\nextension CloudKitReplyRecords {\n    static func makeRemoval(_ id: CKRecord.ID) -> [CKRecord.ID] { [id] }\n"
                    + "    static let recordIDsToDelete = 0\n}" }),
            ("a deletion's own callback", changed {
                $0.replacingOccurrences(of: returned, with: "        operation.perRecordDeleteBlock = { _, _ in }\n" + returned) }),
            ("a second operation", changed { $0 + "\nlet zz = CKModifyRecordsOperation(recordsToSave: [], recordIDsToDelete: nil)" }),
            ("a second operation, init-spelled", changed { $0 + "\nlet zz = CKModifyRecordsOperation.init(recordsToSave: nil, recordIDsToDelete: nil)" }),
            ("a third record", changed { $0 + "\nlet zz = CKRecord(recordType: \"Reply\")" }),
            ("a record by implicit init", changed { $0 + "\nfunc zz() -> CKRecord {\n    return .init(recordType: \"Reply\")\n}" }),
            ("the operation's metatype", changed { $0 + "\nlet zz = CKModifyRecordsOperation.self" }),
            ("the factory's operation handed out", changed {
                $0.replacingOccurrences(of: returned, with: "        Spare.last = operation\n" + returned) }),
            ("the factory's operation run by a runner elsewhere", changed {
                $0.replacingOccurrences(of: returned, with: "        operation.go()\n" + returned) }),
            ("the writer keeps the operation", changed {
                $0.replacingOccurrences(of: "database.submit(CloudKitReplyRecords.makeCreateOperation(record, completion: completion))",
                                        with: "Spare.kept = (CloudKitReplyRecords.makeCreateOperation(record, completion: completion))") }),
            ("a third submit", changed { $0 + "\nfunc zz(d: any ReplyRecordDatabase, o: CKModifyRecordsOperation) { d.submit(o) }" }),
            ("the factory called a third time", changed {
                $0 + "\nfunc zz(_ r: CKRecord) { _ = CloudKitReplyRecords.makeCreateOperation(r) { _ in } }" }),
            ("the factory reached from another file", Self.mutate(sources, "ReplySlots.swift") {
                $0 + "\nlet zz = W.makeCreateOperation" }),
            ("a second stop fetch", changed { $0 + "\nlet zz = CKFetchRecordsOperation(recordIDs: [CloudKitReplyRecords.stopRecordID])" }),
            ("the stop fetch widened", changed {
                $0.replacingOccurrences(of: Self.stopFetchConstruction, with: "let fetch = CKFetchRecordsOperation(recordIDs: [stopRecordID, zz])") }),
            ("the stop fetch reached from the toggle", Self.mutate(sources, ApprovalChannelStructureTests.toggleFile) {
                $0 + "\nlet zz = CloudKitReplyRecords.makeStopFetchOperation { _ in }" }),
            // #388: one slot's deletion and the round's fetch.
            ("one slot's deletion set atomic", changed { $0.replacingOccurrences(of: Self.notAtomic, with: "removal.isAtomic = true") }),
            ("one slot's deletion left at the framework's default", changed {
                $0.replacingOccurrences(of: "        " + Self.notAtomic + "\n", with: "") }),
            ("the stop among a slot's names", changed {
                $0.replacingOccurrences(of: "recordIDsToDelete: doomed)", with: "recordIDsToDelete: doomed + [stopRecordID])") }),
            ("a second deletion of a slot's names", changed {
                $0 + "\nfunc zz(_ s: ReplySlotID) { _ = CloudKitReplyRecords.makeSlotDeletionOperation(s, .all) { _ in } }" }),
            ("the round's fetch without the stop", changed {
                $0.replacingOccurrences(of: "recordIDs: [stopRecordID] + slots", with: "recordIDs: slots") }),
            ("a second round's fetch", changed { $0 + "\nlet zz = CKFetchRecordsOperation(recordIDs: [])" }),
            ("a third requirement of the seam", changed {
                $0.replacingOccurrences(of: "    " + Self.fetchRequirement + "\n",
                                        with: "    " + Self.fetchRequirement + "\n    func submit(_ operation: CKQueryOperation)\n") }),
            ("the stop fetch reached twice by the record path", Self.mutate(sources, RecordPath.recordPathFile) {
                $0 + "\nfunc zz(d: D) { d.submit(CloudKitReplyRecords.makeStopFetchOperation { _ in }) }" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.saveFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        // Over-match controls: other words (`operations`, `submitted`,
        // `isAtomicSave`), a record ID built (another type), and a
        // whole-line comment naming what is ruled out.
        #expect(Self.saveFailures(changed {
            $0 + "\nfunc zz(_ operations: [Int], submitted: Bool, isAtomicSave: Bool) -> CKRecord.ID { CKRecord.ID(recordName: \"x\") }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n    /// never delete it, never .allKeys, never a second submit(operation)")
        }).isEmpty)
    }

    // MARK: - The slot deletion's builder, the check's reading of the fields and the round's fetch, whole (#388, #395)

    /// One slot's deletion, whole: one of three sets of the slot's own names;
    /// nothing saved; not atomic, so each name is answered on its own; and
    /// the answer of its holder, which asks for every one of those names.
    // AMENDED (#395, deliberate): the reply's name alone, the offer's and the
    // reply's, or all three, as one closed value with no `default` (was: the
    // offer's and the reply's, with or without the status's).
    static let slotDeletionWhole: String = [
        slotDeletionHead, "-> CKModifyRecordsOperation {",
        "let offer = ReplyWire.name(of: .offer(slot: slot.bytes))", "let reply = ReplyWire.name(of: .reply(slot: slot.bytes))",
        "let status = ReplyWire.name(of: .status(slot: slot.bytes))", "let names = switch which {",
        replySetLine, "case .offerAndReply: [offer, reply]", "case .all: [offer, reply, status]", "}",
        "let doomed = names.compactMap { $0 }.map { CKRecord.ID(recordName: $0, zoneID: zoneID) }",
        slotDeletionConstruction, notAtomic,
        "let configuration = CKOperation.Configuration()", "configuration.qualityOfService = .userInitiated",
        "configuration.isLongLived = false", "configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout",
        "configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout", "removal.configuration = configuration",
        "let answers = SlotRemoval(doomed)", "removal.perRecordDeleteBlock = { id, result in answers.note(id, result) }",
        "removal.modifyRecordsResultBlock = { _ in", "guard let confirmed = answers.finish() else { return }",
        "completion(confirmed)", "}", "return removal", "}",
    ].joined(separator: " ")
    /// A new record's fields as the live check reads them, whole: the wire's
    /// fields of its type, each on its side, and no other key.
    static let isWholeWhole: String = [
        "static func isWhole(_ record: CKRecord, _ type: ReplyWire.RecordType) -> Bool {",
        "let fields: [String]", "let encrypted: [String]", "let leftOut: [String]", "switch type {", "case .offer:",
        "fields = ReplyWire.OfferField.allCases.map(\\.rawValue)", "encrypted = ReplyWire.encryptedOfferFields.map(\\.rawValue)",
        "leftOut = [ReplyWire.OfferField.label.rawValue, ReplyWire.OfferField.context.rawValue]", "case .status:",
        "fields = ReplyWire.StatusField.allCases.map(\\.rawValue)", "encrypted = ReplyWire.encryptedStatusFields.map(\\.rawValue)",
        "leftOut = [ReplyWire.StatusField.reply.rawValue]", "case .reply, .remoteStop:", "return false", "}",
        "let hidden = Set(record.encryptedValues.allKeys())", "let clear = Set(record.allKeys()).subtracting(hidden)",
        "return record.recordType == type.rawValue && clear == Set(fields).subtracting(encrypted)",
        "&& hidden.isSubset(of: encrypted) && hidden.isSuperset(of: Set(encrypted).subtracting(leftOut))", "}",
    ].joined(separator: " ")
    static let replySetLine = "case .reply: [reply]"
    /// #395: the round's fetch, whole: the stop, then the replies asked for,
    /// by their names alone; and what is handed on, once: the stop's
    /// presence, the pause iCloud asked for, and the answer, unread, emptied
    /// first under any presence but `absent`.
    static let roundWhole: String = [
        "static func makeRoundFetchOperation(replies slots: [ReplySlotID],",
        "completion: @escaping @Sendable (StopPresence, Duration, ReplyRoundAnswer) -> Void)", "-> CKFetchRecordsOperation {",
        roundConstruction, "let configuration = CKOperation.Configuration()", "configuration.qualityOfService = .userInitiated",
        "configuration.isLongLived = false", "configuration.timeoutIntervalForRequest = LidGuardTuning.requestTimeout",
        "configuration.timeoutIntervalForResource = LidGuardTuning.requestTimeout", "round.configuration = configuration",
        "let fetched = StopResults()", "round.perRecordResultBlock = { id, result in fetched.note(id, result) }",
        "round.fetchRecordsResultBlock = { batch in", "guard let stop = fetched.finish() else { return }",
        "let asked = pause(askedBy: fetched.errors(with: batch))", "let answer = ReplyRoundAnswer(fetched)", emptiedLine,
        "completion(stop, asked, answer)", "}", "return round", "}",
    ].joined(separator: " ")
    static let emptiedLine = "if stop != .absent { answer.letGo() }"
    /// #395: a record's way out of a round's answer, whole: found by the name
    /// asked for, held no longer, its own ID the one asked for, whole, and
    /// read here.
    static let takeWhole: String = "func take(_ slot: ReplySlotID) -> ReplyRecordReading? { " + [
        "guard let id = CloudKitReplyRecords.replyRecordID(of: slot), case .success(let record)? = fetched.take(id) else { return nil }",
        ownIDLine, readingLine, "}",
    ].joined(separator: " ")
    static let ownIDLine = "guard record.recordID == id else { return .malformed(.wrongRecordName) }"
    static let readingLine = "return CloudKitReplyRecords.reading(of: record)"
    /// Read with every whole pin (`DecisionSinkStructureTests`).
    // AMENDED (#395, deliberate): the round's fetch, and a record's way out
    // of its answer, join (was: the first two).
    static let pins: [DecisionSinkStructureTests.WholePin] = [
        (file, #"\bfunc\s+makeSlotDeletionOperation\b"#, slotDeletionWhole),
        (file, #"\bfunc\s+isWhole\b"#, isWholeWhole),
        (file, #"\bfunc\s+makeRoundFetchOperation\b"#, roundWhole),
        (file, #"\bfunc\s+take\(_ slot\b"#, takeWhole),
    ]

    @Test func theSlotDeletionTheChecksReadingAndTheRoundsFetchArePinnedWhole() throws {
        let sources = try RecordPath.uncutPathSources()
        let failures = DecisionSinkStructureTests.wholeFailures(sources, Self.pins)
        #expect(failures.isEmpty, "\(failures)")
        func changed(_ transform: (String) -> String) -> Sources { Self.mutate(sources, Self.file, transform) }
        let mutants: [(String, Sources)] = [
            ("the slot's deletion set atomic", changed { $0.replacingOccurrences(of: Self.notAtomic, with: "removal.isAtomic = true") }),
            ("the slot's deletion left at the framework's default", changed {
                $0.replacingOccurrences(of: "        " + Self.notAtomic + "\n", with: "") }),
            ("the reply's name left out", changed { $0.replacingOccurrences(of: "case .offerAndReply: [offer, reply]", with: "case .offerAndReply: [offer]") }),
            ("the status's name always deleted", changed {
                $0.replacingOccurrences(of: "case .offerAndReply: [offer, reply]", with: "case .offerAndReply: [offer, reply, status]") }),
            // #395: the three sets, and no other.
            ("the offer's name in the reply's set", changed { $0.replacingOccurrences(of: Self.replySetLine, with: "case .reply: [offer, reply]") }),
            ("a fourth set", changed {
                $0.replacingOccurrences(of: "        " + Self.replySetLine + "\n", with: "        " + Self.replySetLine + "\n        case .offer: [offer]\n") }),
            ("a set by a default arm", changed { $0.replacingOccurrences(of: "case .all: [offer, reply, status]", with: "default: [offer, reply, status]") }),
            // #395: the round's fetch, and a record's way out of its answer.
            ("an answer handed on with a stop found", changed { $0.replacingOccurrences(of: "            " + Self.emptiedLine + "\n", with: "") }),
            ("an answer handed on with the stop unread", changed { $0.replacingOccurrences(of: Self.emptiedLine, with: "if stop == .stopped { answer.letGo() }") }),
            ("the pause read after the answer is emptied", changed {
                $0.replacingOccurrences(of: "completion(stop, asked, answer)", with: "completion(stop, pause(askedBy: fetched.errors(with: batch)), answer)") }),
            ("a record read whatever its own ID", changed { $0.replacingOccurrences(of: "        " + Self.ownIDLine + "\n", with: "") }),
            ("a record's own ID compared by its name alone", changed {
                $0.replacingOccurrences(of: "guard record.recordID == id else", with: "guard record.recordID.recordName == id.recordName else") }),
            ("one name never asked about", changed { $0.replacingOccurrences(of: "SlotRemoval(doomed)", with: "SlotRemoval(Array(doomed.dropLast()))") }),
            ("confirmed whatever the names' results", changed { $0.replacingOccurrences(of: "completion(confirmed)", with: "completion(true)") }),
            ("a second builder of the same name", changed {
                $0 + "\nenum Spare { static func makeSlotDeletionOperation() {} }" }),
            ("any key in the clear passed", changed {
                $0.replacingOccurrences(of: "clear == Set(fields).subtracting(encrypted)", with: "clear.isSuperset(of: Set(fields).subtracting(encrypted))") }),
            ("any encrypted key passed", changed { $0.replacingOccurrences(of: "hidden.isSubset(of: encrypted) && ", with: "") }),
            ("any field left out", changed {
                $0.replacingOccurrences(of: "&& hidden.isSuperset(of: Set(encrypted).subtracting(leftOut))", with: "") }),
            ("the record's type unread", changed { $0.replacingOccurrences(of: "record.recordType == type.rawValue && clear", with: "clear") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!DecisionSinkStructureTests.wholeFailures(mutant, Self.pins).isEmpty, "canary '\(name)' must fail the pin")
        }
        // Whitespace and a whole-line comment are free.
        #expect(DecisionSinkStructureTests.wholeFailures(changed {
            $0.replacingOccurrences(of: Self.notAtomic, with: Self.notAtomic + "\n\n")
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never func makeSlotDeletionOperation again")
        }, Self.pins).isEmpty)
    }

    // MARK: - 4. The stop's own result, judged at one site

    /// The judgment: any record there reads stopped and nothing of it is
    /// read; CloudKit's `unknownItem` alone reads absent; any other error,
    /// and no result of its own, reads unreached.
    static let presenceHead = "static func stopPresence(_ result: Result<CKRecord, any Error>?) -> StopPresence {"
    static let presenceBody = "switch result { case .success?: return .stopped"
        + " case .failure(let error)?: return isMissing(error) ? .absent : .unreached case nil: return .unreached }"
    static let missingHead = "static func isMissing(_ error: any Error) -> Bool {"
    static let missingBody = "let nsError = error as NSError"
        + " return nsError.domain == CKErrorDomain && nsError.code == CKError.Code.unknownItem.rawValue"
    /// The one selection: the stop's own result, by its full record ID.
    static let selectionHead = "static func stopPresence(in results: [CKRecord.ID: Result<CKRecord, any Error>]) -> StopPresence {"
    static let selectionBody = "stopPresence(results[stopRecordID])"
    static let presenceBodies: [(head: String, body: String, rule: String)] = [
        (presenceHead, presenceBody, "a record there reads stopped, unread; unknownItem alone reads absent; anything else unreached"),
        (missingHead, missingBody, "missing means CloudKit's unknownItem alone"),
        (selectionHead, selectionBody, "the stop's own result is taken by its full record ID alone"),
    ]
    static let holderLine = "return CloudKitReplyRecords.stopPresence(in: results)"
    /// Every line of the file naming the judgment or the missing check,
    /// each exactly so often: the declarations, the judgment's use of the
    /// check, the selection, and the result holders' lines (the stop-only
    /// fetch's and the stop deletion's).
    // AMENDED (#388, deliberate): and the slot deletion's holder's use of the
    // missing check (was: the stop's two holders' lines). The round's fetch
    // judges the stop by the stop-only fetch's holder: no line of its own.
    static let presenceSites: [String: Int] = [
        presenceHead: 1,
        "case .failure(let error)?: return isMissing(error) ? .absent : .unreached": 1,
        missingHead: 1,
        selectionHead: 1,
        selectionBody: 1,
        holderLine: 1,
        "case .failure(let error)?: return CloudKitReplyRecords.isMissing(error)": 1,
        "case .failure(let error): CloudKitReplyRecords.isMissing(error)": 1,
    ]
    /// Every line of the file returning a presence: the judgment, the
    /// selection and the stop-only fetch's holder.
    static let presenceReturnSites: [String: Int] = [presenceHead: 1, selectionHead: 1, "func finish() -> StopPresence? {": 1]

    /// `sources`: `uncutPathSources()`.
    static func presenceFailures(_ sources: Sources) -> [String] {
        let records = RecordPath.text(file, in: sources)
        var failures: [String] = []
        for (head, body, rule) in presenceBodies {
            guard let found = PhoneTransportStructureTests.body(after: head, in: records) else {
                failures.append("'\(head)' not found in \(file) — \(rule)")
                continue
            }
            if MenuPanelStructureTests.flat(found) != body {
                failures.append("\(rule) — exactly as pinned: \(MenuPanelStructureTests.flat(found))")
            }
        }
        for copy in LidGuardStructureTests.constructorScanCopies(records) {
            failures += RecordPath.siteFailures(#"\b(?:stopPresence|isMissing)\b"#, in: copy, file: file, allowed: presenceSites,
                                                rule: "the stop's presence is judged at one site and its own result selected at one")
            failures += RecordPath.siteFailures(#"->\s*StopPresence\b"#, in: copy, file: file, allowed: presenceReturnSites,
                                                rule: "a presence is returned by the judgment, the selection and the fetch's holder alone")
        }
        return RecordPath.unique(failures)
    }

    @Test func theStopsOwnResultIsJudgedAtOneSite() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.presenceFailures(sources).isEmpty, "\(Self.presenceFailures(sources))")
        func changed(_ transform: (String) -> String) -> Sources { Self.mutate(sources, Self.file, transform) }
        let mutants: [(String, Sources)] = [
            ("zoneNotFound also absent", changed {
                $0.replacingOccurrences(of: "nsError.code == CKError.Code.unknownItem.rawValue",
                                        with: "(nsError.code == CKError.Code.unknownItem.rawValue || nsError.code == CKError.Code.zoneNotFound.rawValue)") }),
            ("zoneNotFound absent at the judgment", changed {
                $0.replacingOccurrences(of: "return isMissing(error) ? .absent : .unreached",
                                        with: "return isMissing(error) || (error as? CKError)?.code == .zoneNotFound ? .absent : .unreached") }),
            ("no result of its own read as absent", changed {
                $0.replacingOccurrences(of: "case nil: return .unreached", with: "case nil: return .absent") }),
            ("the stop's result selected by the first value", changed {
                $0.replacingOccurrences(of: Self.selectionBody, with: "stopPresence(results.values.first)") }),
            ("the stop's result selected by its name alone", changed {
                $0.replacingOccurrences(of: Self.selectionBody,
                                        with: "stopPresence(results.first { $0.key.recordName == stopRecordID.recordName }?.value)") }),
            ("a second selection function", changed {
                $0 + "\nextension CloudKitReplyRecords {\n    static func stopRead(in results: [CKRecord.ID: Result<CKRecord, any Error>]) -> StopPresence {\n"
                    + "        stopPresence(results.values.first)\n    }\n}" }),
            ("a second selection function, judging alone", changed {
                $0 + "\nextension CloudKitReplyRecords {\n    static func stopRead(in results: [CKRecord.ID: Result<CKRecord, any Error>]) -> StopPresence {\n"
                    + "        results.values.first.map { _ in .stopped } ?? .unreached\n    }\n}" }),
            ("a record field read", changed {
                $0.replacingOccurrences(of: "case .success?: return .stopped",
                                        with: "case .success(let record)?: return record[\"state\"] == nil ? .absent : .stopped") }),
            ("the record's type read", changed {
                $0.replacingOccurrences(of: "case .success?: return .stopped",
                                        with: "case .success(let record)?: return record.recordType.isEmpty ? .absent : .stopped") }),
            ("the fetch's holder judging alone", changed {
                $0.replacingOccurrences(of: Self.holderLine, with: "return results.isEmpty ? .absent : .stopped") }),
            ("a second use of the missing check", changed { $0 + "\nfunc zz(_ e: any Error) -> Bool { CloudKitReplyRecords.isMissing(e) }" }),
            ("a backticked judgment", changed { $0 + "\nlet zz = CloudKitReplyRecords.`stopPresence`(nil)" }),
            ("the deletion's holder reading another code as gone", changed {
                $0.replacingOccurrences(of: "return CloudKitReplyRecords.isMissing(error)",
                                        with: "return CloudKitReplyRecords.isMissing(error) || (error as? CKError)?.code == .zoneNotFound") }),
            ("the slot deletion's holder reading another code as gone", changed {
                $0.replacingOccurrences(of: "case .failure(let error): CloudKitReplyRecords.isMissing(error)",
                                        with: "case .failure(let error): CloudKitReplyRecords.isMissing(error) || (error as? CKError)?.code == .zoneNotFound") }),
            ("the round judging the stop alone", changed {
                $0.replacingOccurrences(of: "guard let stop = fetched.finish() else { return }",
                                        with: "let stop = stopPresence(nil)") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.presenceFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        // Over-match controls: names that only contain the pinned ones, a
        // closure taking a presence, and a whole-line comment naming them.
        #expect(Self.presenceFailures(changed {
            $0 + "\nlet stopPresenceNote = 0, isMissingCount = 1\nlet zz: (StopPresence) -> Void = { _ in }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n    /// never stopPresence(nil), never isMissing(e) -> StopPresence")
        }).isEmpty)
    }

    // MARK: - 4b. A reply record, read at one site (#395)

    static let readingHead = "static func reading(of record: CKRecord) -> ReplyRecordReading {"
    static let takeHead = "func take(_ slot: ReplySlotID) -> ReplyRecordReading? {"
    static let takeCall = "switch answer.take(slot) {"
    static let letGoHead = "func letGo() { fetched.letGo() }"

    /// `sources`: `uncutPathSources()`. The reply reading is called by a
    /// record's way out of a round's answer alone, that by the rounds'
    /// hand-over alone; the answer's holder gives a record up there alone,
    /// and is emptied by the answer alone.
    static func readingFailures(_ sources: Sources) -> [String] {
        ReplyLinkHostStructureTests.sites(sources.filter { $0.name == file }, #"\breading\s*\("#, [file: [readingHead: 1, readingLine: 1]],
                                          "a reply record is read on one line, as it is taken out of its round's answer")
            + ReplyLinkHostStructureTests.sites(sources.filter { $0.name == file || $0.name.hasPrefix("Repl") }, #"\btake\s*\(\s*(?:_ slot|_ id|slot|id)\b"#, [
                file: [takeHead: 1, "func take(_ id: CKRecord.ID) -> Result<CKRecord, any Error>? {": 1,
                       "guard let id = CloudKitReplyRecords.replyRecordID(of: slot), case .success(let record)? = fetched.take(id) else { return nil }": 1],
                roundsFile: [takeCall: 1],
            ], "a record is taken out of a round's answer on one line, in the rounds' hand-over")
            + ReplyLinkHostStructureTests.sites(sources, #"\bletGo\s*\(\s*\)"#, [
                file: [letGoHead: 2, "func letGo() {": 1, emptiedLine: 1], flowFile: ["defer { answer.letGo() }": 1],
            ], "a round's answer is let go where it is made, under any presence but `absent`, and by the offer flow on one line")
    }

    @Test func aReplyRecordIsReadAsItIsTakenOutAlone() throws {
        let sources = try RecordPath.uncutPathSources()
        func changed(_ transform: (String) -> String) -> Sources { Self.mutate(sources, Self.file, transform) }
        let canaries: [(String, Sources)] = [
            ("a second reading in the file", changed { $0 + "\nfunc zz(_ r: CKRecord) -> Any { CloudKitReplyRecords.reading(of: r) }" }),
            ("a record read as it comes", changed {
                $0.replacingOccurrences(of: "round.perRecordResultBlock = { id, result in fetched.note(id, result) }",
                                        with: "round.perRecordResultBlock = { id, result in fetched.note(id, result); if case .success(let r) = result { _ = reading(of: r) } }") }),
            ("a second taking in the rounds", Self.mutate(sources, Self.roundsFile) { $0 + "\nfunc zz(_ a: A, _ slot: S) { _ = a.take(slot) }" }),
            ("a taking in the offer flow", Self.mutate(sources, Self.flowFile) { $0 + "\nfunc zz(_ a: A, _ slot: S) { _ = a.take(slot) }" }),
            ("the flow's letting go left out", Self.mutate(sources, Self.flowFile) { $0.replacingOccurrences(of: "        defer { answer.letGo() }\n", with: "") }),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.mutate(sources, Self.roundsFile) {
                $0 + "\nenum ZZ { static let takes = 0, retake = 1, letGoes = 2 }" + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never answer.take(slot), never answer.letGo()") }),
        ]
        ReplyLinkHostStructureTests.expectCanaries(sources, Self.readingFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 5. Built where the wiring builds them

    /// #388: the types pinned by construction, each named on its
    /// declaration, by its file.
    // AMENDED (#388, deliberate): three, the offer flow among them (was: the
    // names' store and the status desk).
    // AMENDED (#395, deliberate): four, the reply rounds among them (was:
    // three).
    static let unbuiltTypes: [(name: String, file: String, declaration: String)] = [
        ("ReplyRecordNames", namesFile, "final class ReplyRecordNames: @unchecked Sendable {"),
        ("ReplyStatusDesk", deskFile, "final class ReplyStatusDesk: @unchecked Sendable {"),
        ("ReplyOfferFlow", flowFile, "final class ReplyOfferFlow: @unchecked Sendable {"),
        ("ReplyRounds", roundsFile, "final class ReplyRounds: @unchecked Sendable {"),
    ]
    // AMENDED (#388, deliberate): the flow's member and the line of its
    // initializer that takes it, for the two it is handed (was: each type on
    // its declaration alone); the Replies factory's one line that builds the
    // names' store and the line that hands it on; the one line that builds
    // the desk and the one that builds the flow, where the host is built, the
    // flow's value there, and the three sinks that hand over to it (was:
    // built by no app source).
    // AMENDED (#395, deliberate): the names' store is held by the reply
    // rounds too, and the rounds are built on one line where the host is
    // built and held by the flow (was: the store held by the flow alone).
    static let holderLines: [String: [String: [String: Int]]] = [
        "ReplyRecordNames": [flowFile: [
            "private let names: ReplyRecordNames": 1,
            "init(doors: ReplyOfferDoors, database: any ReplyRecordDatabase, names: ReplyRecordNames, signer: MacSigner, writer: ReplyRecordWriter,": 1],
                             roundsFile: [
            "private let names: ReplyRecordNames": 1,
            "init(doors: ReplyOfferDoors, names: ReplyRecordNames, queue: DispatchQueue, clock: @escaping @Sendable () -> ReplyClockReading,": 1],
                             wiringFile: [RepliesStructureTests.namesLine: 1, hostHeadLine: 1]],
        "ReplyRounds": [flowFile: ["private let rounds: ReplyRounds": 1, flowSecondLine: 1], wiringFile: [RepliesStructureTests.roundsLine: 1]],
        "ReplyOfferFlow": [wiringFile: [
            "let flow: ReplyOfferFlow?": 1, RepliesStructureTests.flowLine: 1, RepliesStructureTests.idleSinkHead: 1,
            RepliesStructureTests.tailSinkHead: 1, RepliesStructureTests.statusSinkHead: 1]],
        "ReplyStatusDesk": [flowFile: [
            "private let desk: ReplyStatusDesk": 1, flowSecondLine: 1],
                            wiringFile: [RepliesStructureTests.deskLine: 1]],
    ]
    /// The flow's initializer's second line, which takes the desk and, #395,
    /// the rounds.
    static let flowSecondLine = "desk: ReplyStatusDesk, rounds: ReplyRounds, queue: DispatchQueue, "
        + "clock: @escaping @Sendable () -> ReplyClockReading, after: ReplyFlowTimer.After? = nil,"
    /// The first line of `liveHost`, which takes the database and the store.
    static let hostHeadLine =
        "nonisolated static func liveHost(socketPath: String, keys: PairedKeyStore, database: (any ReplyRecordDatabase)?, names: ReplyRecordNames?,"

    /// `sources`: `uncutPathSources()`. Each type is named on its
    /// declaration and its holder's lines alone, so no other line of the
    /// four targets builds it, `.init` spelled or not; and neither its own
    /// file nor its holder's has a construction of its own spelling (`Self(`,
    /// `self.init`, an implicit `.init`).
    static func unbuiltFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (name, file, declaration) in unbuiltTypes {
            if !RecordPath.text(file, in: sources).contains(declaration) {
                failures.append("'\(declaration)' not found in \(file) — the construction pin would be vacuous")
            }
            for (source, text) in sources {
                for copy in LidGuardStructureTests.constructorScanCopies(text) {
                    failures += RecordPath.siteFailures(#"\b"# + name + #"\b"#, in: copy, file: source,
                                                        allowed: source == file ? [declaration: 1] : holderLines[name]?[source] ?? [:],
                                                        rule: "\(name) is named on its declaration, where the offer flow holds it and where the wiring builds it alone")
                    if source == file || holderLines[name]?[source] != nil {
                        failures += RecordPath.siteFailures(#"\bSelf\s*\(|\.\s*init\b"#, in: copy, file: source, allowed: [:],
                                                            rule: "\(name) is built by its own name, on its one line")
                    }
                }
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func theNamesStoreTheStatusDeskTheRoundsAndTheOfferFlowAreBuiltOnTheirLinesAlone() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.unbuiltFailures(sources).isEmpty, "\(Self.unbuiltFailures(sources))")
        let app = "NapCatApp.swift"
        let mutants: [(String, Sources)] = [
            ("the names' store built by the app", Self.mutate(sources, app) {
                $0 + "\nlet zz = ReplyRecordNames(stored: nil, database: d, queue: q, clock: c, keep: k)" }),
            ("the names' store built, init-spelled", Self.mutate(sources, "RepliesController.swift") {
                $0 + "\nlet zz = ReplyRecordNames.init(stored: nil, database: d, queue: q, clock: c, keep: k)" }),
            ("the names' store built by an implicit init", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nlet zz: ReplyRecordNames = .init(stored: nil, database: d, queue: q, clock: c, keep: k)" }),
            ("a second names' store where the host is built", Self.mutate(sources, Self.wiringFile) {
                $0.replacingOccurrences(of: "ReplyLinkHost(socketPath:", with: "\n" + RepliesStructureTests.namesLine + "\nReplyLinkHost(socketPath:") }),
            ("the names' store built, backticked", Self.mutate(sources, app) { $0 + "\nlet zz = `ReplyRecordNames`(stored: nil)" }),
            ("the names' store's metatype", Self.mutate(sources, app) { $0 + "\nlet zz = ReplyRecordNames.self" }),
            ("the names' store built in its own file", Self.mutate(sources, Self.namesFile) {
                $0.replacingOccurrences(of: "    static let graceSeconds = 600\n",
                                        with: "    static let graceSeconds = 600\n    static func zz(_ d: D) -> Any { Self(stored: nil, database: d) }\n") }),
            ("a status desk built by the app", Self.mutate(sources, app) {
                $0 + "\nlet zz = ReplyStatusDesk(signer: s, writer: w, queue: q, clock: c, noStatusCount: n, refused: r, audit: a)" }),
            ("a status desk built, init-spelled", Self.mutate(sources, "RepliesController.swift") {
                $0 + "\nlet zz: ReplyStatusDesk = .init(signer: s, writer: w, queue: q, clock: c, noStatusCount: n, refused: r, audit: a)" }),
            ("a status desk built in its own file", Self.mutate(sources, Self.deskFile) {
                $0.replacingOccurrences(of: "    static let graceSeconds = 600\n",
                                        with: "    static let graceSeconds = 600\n    static func zz(_ s: MacSigner, _ w: W) -> Any { Self(signer: s, writer: w) }\n") }),
            ("an offer flow built by the app", Self.mutate(sources, app) {
                $0 + "\nlet zz = ReplyOfferFlow(doors: d, database: b, names: n, signer: s, writer: w, desk: k, queue: q)" }),
            ("an offer flow built, init-spelled", Self.mutate(sources, "RepliesController.swift") {
                $0 + "\nlet zz: ReplyOfferFlow = .init(doors: d, database: b, names: n, signer: s, writer: w, desk: k, queue: q)" }),
            ("a status desk built by the flow", Self.mutate(sources, Self.flowFile) {
                $0 + "\nlet zz = ReplyStatusDesk(signer: s, writer: w, queue: q, clock: c, noStatusCount: n, refused: r, audit: a)" }),
            ("the names' store built by the flow, implicitly", Self.mutate(sources, Self.flowFile) {
                $0.replacingOccurrences(of: "        self.names = names\n", with: "        self.names = .init(stored: nil, database: database, queue: queue)\n") }),
            ("a second desk where the host is built", Self.mutate(sources, Self.wiringFile) {
                $0.replacingOccurrences(of: RepliesStructureTests.deskLine, with: RepliesStructureTests.deskLine + "\n" + RepliesStructureTests.deskLine) }),
            ("a second flow where the host is built", Self.mutate(sources, Self.wiringFile) {
                $0.replacingOccurrences(of: "        doors.host = host\n", with: "        doors.host = host\n        let zz = ReplyOfferFlow(doors: doors)\n") }),
            ("second rounds where the host is built", Self.mutate(sources, Self.wiringFile) {
                $0.replacingOccurrences(of: "        doors.host = host\n", with: "        doors.host = host\n        let zz = ReplyRounds(doors: doors)\n") }),
            ("rounds built by the app", Self.mutate(sources, app) { $0 + "\nlet zz: ReplyRounds = .init(doors: d, names: n, queue: q)" }),
            ("rounds built in their own file", Self.mutate(sources, Self.roundsFile) {
                $0.replacingOccurrences(of: "    static let lastInterval: Duration = .seconds(60)\n",
                                        with: "    static let lastInterval: Duration = .seconds(60)\n    static func zz(_ d: D) -> Any { Self(doors: d) }\n") }),
            ("the names' store built in the channel's target", Self.mutate(sources, ApprovalChannelStructureTests.serverPath) {
                $0 + "\nlet zz = ReplyRecordNames(stored: nil)" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.unbuiltFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        // Over-match controls: names that only contain the type's, and a
        // whole-line comment naming it.
        #expect(Self.unbuiltFailures(Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nlet replyRecordNamesCount = 0, zzReplyRecordNamesSeen = 1, replyStatusDesks = 2"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never ReplyRecordNames(stored:)")
        }).isEmpty)
    }

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        RecordPath.mutate(sources, name, transform)
    }
}
