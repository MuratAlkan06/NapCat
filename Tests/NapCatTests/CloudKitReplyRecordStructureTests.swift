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
/// 1. Unwired: outside the file, no source of the four targets names its
///    types, however spelled.
/// 2. Create-only: two record constructions and one operation, each on its
///    pinned line, however spelled; one save policy, `.ifServerRecordUnchanged`;
///    atomic; nothing deleted, and no word of a deletion but the
///    construction's empty list.
/// 3. Every operation goes to the seam: the factory is named by its
///    declaration and the writer's two submits alone, the seam's `submit` by
///    its requirement and those two, and the operation by the factory's own
///    lines.
///
/// Each lock is a pure function over `uncutPathSources()` and fails on each
/// of its canaries, so none can pass vacuously.
struct CloudKitReplyRecordStructureTests {
    typealias Sources = ApprovalChannelStructureTests.Sources
    typealias RecordPath = ApprovalRecordPathStructureTests

    static let file = RecordPath.replyRecordsFile

    // MARK: - 1. Unwired

    /// The file's types, each declared once in it. AMENDED (#371,
    /// deliberate): the offer's and the status's plain field structs are
    /// gone; the builders take the values the Mac signed (the signing file's,
    /// held by `ReplyOfferValueStructureTests`).
    static let types: [(name: String, declaration: String)] = [
        ("ReplyRecordDatabase", "protocol ReplyRecordDatabase: AnyObject, Sendable {"),
        ("ReplyRecordReading", "enum ReplyRecordReading: Sendable {"),
        ("ReplyRecordFault", "enum ReplyRecordFault: String, CaseIterable, Sendable {"),
        ("ReplyRecordSave", "enum ReplyRecordSave: String, Equatable, Sendable {"),
        ("StopPresence", "enum StopPresence: String, Equatable, Sendable {"),
        ("CloudKitReplyRecords", "enum CloudKitReplyRecords {"),
        ("ReplyRecordWriter", "struct ReplyRecordWriter: Sendable {"),
    ]
    static let typePattern = #"\b(?:"# + types.map(\.name).joined(separator: "|") + #")\b"#

    /// `sources`: `uncutPathSources()`.
    static func unwiredFailures(_ sources: Sources) -> [String] {
        let records = RecordPath.text(file, in: sources)
        var failures: [String] = types.filter { !records.contains($0.declaration) }
            .map { "'\($0.declaration)' not found in \(file) — the unwired lock would be vacuous" }
        for (name, text) in sources where name != file {
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                failures += RecordPath.siteFailures(typePattern, in: copy, file: name, allowed: [:],
                                                    rule: "no app source names the reply records' types: nothing writes or reads one")
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func noAppSourceNamesTheReplyRecords() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.unwiredFailures(sources).isEmpty, "\(Self.unwiredFailures(sources))")
        #expect(sources.contains { $0.name == ApprovalChannelStructureTests.serverPath }, "vacuity: the channel's files are read, by path")
        let mutants: [(String, Sources)] = [
            ("the app builds the writer", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nlet zz = ReplyRecordWriter(database: d)" }),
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
    static let constructions: [String: [String: Int]] = [
        "CKRecord": [offerConstruction: 1, statusConstruction: 1],
        "CKModifyRecordsOperation": [operationConstruction: 1],
    ]
    static let savePolicy = "operation.savePolicy = .ifServerRecordUnchanged"
    static let atomic = "operation.isAtomic = true"
    static let factoryHead = "static func makeCreateOperation(_ record: CKRecord, completion: @escaping @Sendable (ReplyRecordSave) -> Void)"
    static let submitLine = "database.submit(CloudKitReplyRecords.makeCreateOperation(record, completion: completion))"
    static let requirement = "func submit(_ operation: CKModifyRecordsOperation)"
    static let factorySites: [String: Int] = [factoryHead: 1, submitLine: 2]
    static let submitSites: [String: Int] = [requirement: 1, submitLine: 2]
    /// Every line naming `operation`: the seam's parameter, then the factory
    /// building, configuring and returning it.
    static let operationSites: [String: Int] = [
        requirement: 1, operationConstruction: 1, savePolicy: 1, atomic: 1, "operation.configuration = configuration": 1,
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
            failures += RecordPath.siteFailures(#"\bisAtomic\b"#, in: copy, file: file, allowed: [atomic: 1],
                                                rule: "the one save is atomic")
            failures += RecordPath.siteFailures(#"(?i)delet"#, in: copy, file: file, allowed: [operationConstruction: 1],
                                                rule: "nothing deleted: no word of a deletion but the construction's empty list")
            failures += RecordPath.siteFailures(#"\bmakeCreateOperation\b"#, in: copy, file: file, allowed: factorySites,
                                                rule: "the save's factory is reached by the writer's two submits alone")
            failures += RecordPath.siteFailures(#"\bsubmit\b"#, in: copy, file: file, allowed: submitSites,
                                                rule: "the seam is named by its requirement and the writer's two submits alone")
            failures += RecordPath.siteFailures(#"\boperation\b"#, in: copy, file: file, allowed: operationSites,
                                                rule: "the factory builds, configures and returns its operation, nothing else")
        }
        for (name, text) in sources where name != file && RecordPath.hits(#"\bmakeCreateOperation\b"#, in: text) {
            failures.append("'makeCreateOperation' in \(name) — only the reply records' writer reaches the save's factory")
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

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        RecordPath.mutate(sources, name, transform)
    }
}
