// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import CloudKit
import NapCatWire
import Testing
@testable import NapCat

/// F4 slice S3: the Mac's PromptDecision reader. A decision record is
/// parsed, validated and logged — and that is all: a reading is a claim,
/// never a verdict (since S-PAIR-C2 its evidence goes to the verifier).
struct DecisionRecordReaderTests {
    static let promptID = PromptID(high: 0xfeed_face_cafe_beef, low: 0x0000_0000_0000_0042)!
    static let decidedAt = Date(timeIntervalSince1970: 1_800_000_123)
    /// #308: another prompt, for the name rule.
    static let otherPromptID = PromptID(high: 0xfeed_face_cafe_beef, low: 0x0000_0000_0000_0043)!
    typealias Field = ApprovalWire.DecisionField

    /// A decision record exactly as the phone writes one (the wire's fields;
    /// the content encrypted; no signature before pairing; #308: named by
    /// its prompt's decision name), with overrides.
    static func phoneRecord(
        type: String = ApprovalWire.RecordType.decision.rawValue,
        zone: String = ApprovalWire.zoneName,
        name: String = DecisionRecordReaderTests.promptID.hex + "-decision",
        wireVersion: NSObject? = ApprovalWire.wireVersion as NSNumber,
        promptID: NSObject? = DecisionRecordReaderTests.promptID.hex as NSString,
        verdict: NSObject? = "allow" as NSString,
        decidedAt: NSObject? = DecisionRecordReaderTests.decidedAt as NSDate,
        signature: NSObject? = nil
    ) -> CKRecord {
        let zoneID = CKRecordZone.ID(zoneName: zone, ownerName: CKCurrentUserDefaultName)
        let record = CKRecord(recordType: type, recordID: CKRecord.ID(recordName: name, zoneID: zoneID))
        record[Field.wireVersion.rawValue] = wireVersion as? CKRecordValue
        record.encryptedValues[Field.promptID.rawValue] = promptID as? CKRecordValue
        record.encryptedValues[Field.verdict.rawValue] = verdict as? CKRecordValue
        record[Field.decidedAt.rawValue] = decidedAt as? CKRecordValue
        record.encryptedValues[Field.signature.rawValue] = signature as? CKRecordValue
        return record
    }

    // MARK: - A well-formed record is a claim

    @Test(arguments: ApprovalWire.Verdict.allCases)
    func aPhoneDecisionIsAnUnsignedClaim(_ verdict: ApprovalWire.Verdict) {
        let reading = DecisionRecordReader.reading(of: Self.phoneRecord(verdict: verdict.rawValue as NSString))
        #expect(reading == .claim(DecisionClaim(recordName: Self.promptID.hex + "-decision", promptID: Self.promptID,
                                                claimedVerdict: verdict, decidedAt: Self.decidedAt, signature: Data())))
    }

    /// S-PAIR-C2: the signature's bytes are carried, unchecked, into the
    /// evidence the verifier is handed, with every other field as read.
    @Test func aSignatureIsCarriedUncheckedForTheVerifier() {
        let reading = DecisionRecordReader.reading(of: Self.phoneRecord(verdict: "deny" as NSString,
                                                                        signature: Data([1, 2, 3]) as NSData))
        guard case .claim(let claim) = reading else {
            Issue.record("not a claim: \(reading)")
            return
        }
        #expect(claim.signature == Data([1, 2, 3]))
        let evidence = claim.evidence
        #expect(evidence.wireVersion == ApprovalWire.wireVersion && evidence.promptID == Self.promptID.hex)
        #expect(evidence.verdict == "deny" && evidence.decidedAt == Self.decidedAt && evidence.signature == Data([1, 2, 3]))
    }

    /// There is no verified reading to reach: the signature is bytes nobody
    /// checked yet, and a claim holds no flag that could say otherwise.
    @Test func noReadingIsAVerdict() {
        let claim = DecisionClaim(recordName: "r", promptID: Self.promptID, claimedVerdict: .allow,
                                  decidedAt: Self.decidedAt, signature: Data([1]))
        let fields = Mirror(reflecting: claim).children.map { $0.label ?? "" }
        #expect(fields == ["recordName", "promptID", "claimedVerdict", "decidedAt", "signature"])
        #expect(!Mirror(reflecting: claim).children.contains { $0.value is Bool }, "no verified flag")
        // #146: the intake's record store reads a claim and hands nothing
        // back to it. #308: a read joins nothing: the retraction names the
        // prompt's two records, by the names its ID derives.
        let database = ScriptedApprovalDatabase()
        let road = StopReadRoad()
        let store = CloudKitApprovalRecords(writer: ApprovalRecordWriter(database: { database }, audit: { _ in }),
                                            ticks: { 0 }, remembered: RememberedPromptList(nil, write: { _ in }), stop: StopGates.inMemory(),
                                            onStopRead: road.road,
                                            onDecisions: { _ in }, onWithdrawal: { _, _ in }, onSaveOutcome: { _, _ in })
        road.deliver(to: store)
        store.save(Self.promptID, tool: .bash, inputPreview: #"{"command":"git status"}"#,
                   expiresAt: ApprovalWire.promptTimeToLiveSeconds)
        _ = store.read(Self.phoneRecord(), audit: { _ in })
        #expect(database.submitted.count == 1, "a claim writes nothing")
        store.retract(Self.promptID)
        #expect(database.submitted.last?.recordIDsToDelete?.map(\.recordName) == [Self.promptID.hex, Self.promptID.hex + "-decision"])
    }

    // MARK: - Malformed records are not even claims

    struct FaultRow: CustomTestStringConvertible, Sendable {
        let name: String
        let record: @Sendable () -> CKRecord
        let fault: DecisionRecordFault
        var testDescription: String { name }
    }

    static let faultRows: [FaultRow] = [
        FaultRow(name: "a prompt record", record: { phoneRecord(type: ApprovalWire.RecordType.prompt.rawValue) },
                 fault: .wrongRecordType),
        FaultRow(name: "an alert record", record: { phoneRecord(type: AlertWire.recordType) }, fault: .wrongRecordType),
        // #365: a reply record's type, with the decision's own fields under
        // a decision name, is no decision either.
        FaultRow(name: "an offer record", record: { phoneRecord(type: ReplyWire.RecordType.offer.rawValue) }, fault: .wrongRecordType),
        FaultRow(name: "a reply record", record: { phoneRecord(type: ReplyWire.RecordType.reply.rawValue) }, fault: .wrongRecordType),
        FaultRow(name: "a status record", record: { phoneRecord(type: ReplyWire.RecordType.status.rawValue) }, fault: .wrongRecordType),
        FaultRow(name: "a stop record", record: { phoneRecord(type: ReplyWire.RecordType.remoteStop.rawValue) }, fault: .wrongRecordType),
        FaultRow(name: "the default zone", record: { phoneRecord(zone: CKRecordZone.ID.defaultZoneName) }, fault: .wrongZone),
        FaultRow(name: "an extra field", record: {
            let record = phoneRecord()
            record["sessionId"] = "x" as NSString
            return record
        }, fault: .unknownField),
        FaultRow(name: "an extra encrypted field", record: {
            let record = phoneRecord()
            record.encryptedValues["note"] = "x" as NSString
            return record
        }, fault: .unknownField),
        FaultRow(name: "the prompt ID in the clear", record: {
            let record = phoneRecord(promptID: nil)
            record[Field.promptID.rawValue] = promptID.hex as NSString
            return record
        }, fault: .unencryptedField),
        FaultRow(name: "the verdict in the clear", record: {
            let record = phoneRecord(verdict: nil)
            record[Field.verdict.rawValue] = "allow" as NSString
            return record
        }, fault: .unencryptedField),
        FaultRow(name: "a signature in the clear", record: {
            let record = phoneRecord()
            record[Field.signature.rawValue] = Data([1]) as NSData
            return record
        }, fault: .unencryptedField),
        FaultRow(name: "the version encrypted", record: {
            let record = phoneRecord(wireVersion: nil)
            record.encryptedValues[Field.wireVersion.rawValue] = 1 as NSNumber
            return record
        }, fault: .misplacedField),
        FaultRow(name: "version 2", record: { phoneRecord(wireVersion: 2 as NSNumber) }, fault: .wrongWireVersion),
        FaultRow(name: "no version", record: { phoneRecord(wireVersion: nil) }, fault: .wrongWireVersion),
        FaultRow(name: "a version as text", record: { phoneRecord(wireVersion: "1" as NSString) }, fault: .wrongWireVersion),
        FaultRow(name: "no prompt ID", record: { phoneRecord(promptID: nil) }, fault: .malformedPromptID),
        FaultRow(name: "an uppercase prompt ID", record: { phoneRecord(promptID: promptID.hex.uppercased() as NSString) },
                 fault: .malformedPromptID),
        FaultRow(name: "a short prompt ID", record: { phoneRecord(promptID: "abc" as NSString) }, fault: .malformedPromptID),
        FaultRow(name: "the all-zero prompt ID", record: { phoneRecord(promptID: String(repeating: "0", count: 32) as NSString) },
                 fault: .malformedPromptID),
        // #308: the record's name is its own prompt's decision name.
        FaultRow(name: "another prompt's decision name", record: { phoneRecord(name: otherPromptID.hex + "-decision") },
                 fault: .wrongRecordName),
        FaultRow(name: "the prompt's own name", record: { phoneRecord(name: promptID.hex) }, fault: .wrongRecordName),
        FaultRow(name: "an uppercase decision name", record: { phoneRecord(name: promptID.hex.uppercased() + "-decision") },
                 fault: .wrongRecordName),
        FaultRow(name: "another suffix", record: { phoneRecord(name: promptID.hex + "-answer") }, fault: .wrongRecordName),
        FaultRow(name: "a name the reader never derives", record: { phoneRecord(name: "decision-record") }, fault: .wrongRecordName),
        FaultRow(name: "no verdict", record: { phoneRecord(verdict: nil) }, fault: .unknownVerdict),
        FaultRow(name: "an unknown verdict", record: { phoneRecord(verdict: "approve" as NSString) }, fault: .unknownVerdict),
        FaultRow(name: "a capitalised verdict", record: { phoneRecord(verdict: "Allow" as NSString) }, fault: .unknownVerdict),
        FaultRow(name: "no decision time", record: { phoneRecord(decidedAt: nil) }, fault: .missingDecidedAt),
        FaultRow(name: "an empty signature", record: { phoneRecord(signature: Data() as NSData) }, fault: .malformedSignature),
        FaultRow(name: "a signature as text", record: { phoneRecord(signature: "sig" as NSString) }, fault: .malformedSignature),
    ]

    @Test(arguments: faultRows)
    func aMalformedRecordIsNotEvenAClaim(_ row: FaultRow) {
        #expect(DecisionRecordReader.reading(of: row.record()) == .malformed(row.fault))
    }

    @Test func everyFaultIsReachable() {
        #expect(Set(Self.faultRows.map(\.fault)) == Set(DecisionRecordFault.allCases))
    }

    // MARK: - Logged, closed vocabulary, nothing else

    @Test func aReadingIsLoggedInAClosedVocabulary() {
        var lines: [String] = []
        _ = DecisionRecordReader.read(Self.phoneRecord()) { lines.append($0.code) }
        _ = DecisionRecordReader.read(Self.phoneRecord(verdict: "deny" as NSString, signature: Data([9]) as NSData)) {
            lines.append($0.code)
        }
        _ = DecisionRecordReader.read(Self.phoneRecord(verdict: "secret-verdict-text" as NSString)) { lines.append($0.code) }
        #expect(lines == ["prompt=\(Self.promptID.hex) decision.unsigned claim=allow",
                          "prompt=\(Self.promptID.hex) decision.signed claim=deny",
                          "decision.malformed.unknownVerdict"])
        for fault in DecisionRecordFault.allCases {
            #expect(ApprovalRecordAudit.decision(.malformed(fault)).code == "decision.malformed.\(fault.rawValue)")
        }
    }

    /// #308: a claim is read only from the record the retraction of its
    /// prompt deletes: the writer derives that name from the prompt ID
    /// alone, and the reader requires it, in the approvals zone.
    @Test func aClaimNamesTheRecordARetractionDeletes() throws {
        let record = Self.phoneRecord()
        guard case .claim(let claim) = DecisionRecordReader.reading(of: record) else {
            Issue.record("not a claim")
            return
        }
        #expect(claim.recordName == ApprovalRecordWriter.decisionRecordID(claim.promptID).recordName)
        let database = ScriptedApprovalDatabase()
        ApprovalRecordWriter(database: { database }, audit: { _ in }).retract(claim.promptID) { _ in }
        let deleted = try #require(database.submitted.first?.recordIDsToDelete)
        #expect(deleted.last == record.recordID)
    }
}
