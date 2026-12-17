// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import CloudKit
import CryptoKit
import Testing
@testable import NapCat
@testable import NapCatWire

/// The real intake, with the real gate in front of it, over the real record
/// store and the real writer. Only CloudKit is played: a database that keeps
/// every operation it is handed and runs none, so nothing leaves the process.
final class RoutedIntake {
    /// The record store's wall clock.
    static let wallClock = Date(timeIntervalSince1970: 1_800_000_000)

    var armed = true
    /// #326: the toggle's latch as the decision entry reads it after the
    /// verifier (the wiring's own gate, read before, is played as on).
    var toggleOn = true
    var secrets: [String]? = []
    var now = 1_000
    var nextIDs: [PromptID?] = (1...8).map { PromptID(high: 0xB0, low: UInt64($0)) }
    /// #312: each deletion is answered at once, deleted, unless the test
    /// says otherwise (`database.answerDeletions`).
    let database = ScriptedApprovalDatabase(deletions: ModifyOperationScript(RoutedIntake.deleted))
    var frames: [(ApprovalIntake.ConnectionKey, String)] = []
    var audits: [ApprovalAuditEvent] = []
    /// S-PAIR-C2: the paired-phone slot over an in-memory item (never the
    /// keychain), the record reader's lines and the verifier's refusals.
    let items = FakeTopicStore()
    /// #339: the slot's live marker's medium.
    let markerMedium = FakeTopicStore()
    lazy var keys = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: FakeTopicStore()),
                                   liveMarker: PairingLiveMarker(medium: markerMedium))
    var readings: [String] = []
    var refusals: [String] = []
    /// #303: the lifetime the intake opens each prompt with (the wire's
    /// default unless set); how far the store's monotonic clock runs ahead
    /// of the intake's (none: the wiring hands both the same clock); and
    /// the writer's audit lines.
    var lifetime = ApprovalWire.promptTimeToLiveSeconds
    var storeClockAhead = 0
    let recordLog = RecordPathLog()
    /// #308: every decision round the store's fetches handed back.
    let rounds = ApprovalsInbox<DecisionRound>()
    /// #312: what the store's remembered list is read from (set before the
    /// store is first used), each value it wrote, and each deletion's and
    /// each save's outcome as the writer handed it on, until delivered.
    var rememberedStored: Any?
    let listWrites = ApprovalsInbox<[String: Int]>()
    let withdrawals = ApprovalsInbox<(PromptID, ApprovalRecordOutcome)>()
    let saveOutcomes = ApprovalsInbox<(PromptID, ApprovalRecordOutcome)>()
    lazy var remembered = RememberedPromptList(rememberedStored, now: { Self.wallClock },
                                               write: { [writes = listWrites] in writes.put($0) })
    /// The stop gate the store reads and sets (in memory).
    let stop = StopGates.inMemory()

    /// The store's wall clock (the bound on a stop read's answer).
    var wall = RoutedIntake.wallClock
    /// Each stop read's answer goes straight back into the store, its held
    /// forwards' lines to the writer's log.
    lazy var stopRoad = StopReadRoad(audit: { [log = recordLog] in log.audit($0) })

    lazy var store: CloudKitApprovalRecords = {
        let store = CloudKitApprovalRecords(writer: ApprovalRecordWriter(database: { [database = self.database] in database },
                                                                         audit: { [log = recordLog] in log.audit($0) }),
                                            now: { [unowned self] in wall }, ticks: { [unowned self] in now + storeClockAhead },
                                            remembered: remembered, stop: stop,
                                            onStopRead: stopRoad.road,
                                            onDecisions: { [rounds = self.rounds] in rounds.put($0) },
                                            onWithdrawal: { [withdrawals = self.withdrawals] in withdrawals.put(($0, $1)) },
                                            onSaveOutcome: { [saves = self.saveOutcomes] in saves.put(($0, $1)) })
        stopRoad.deliver(to: store)
        return store
    }()
    lazy var intake = ApprovalIntake(
        armed: { [unowned self] in armed }, secrets: { [unowned self] in secrets },
        newPromptID: { [unowned self] in nextIDs.isEmpty ? nil : nextIDs.removeFirst() },
        now: { [unowned self] in now }, records: store,
        sendFrame: { [unowned self] in frames.append(($0, $1)) },
        closeConnection: { _ in },
        audit: { [unowned self] in audits.append($0) },
        promptLifetime: { [unowned self] in lifetime })

    static func id(_ n: UInt64) -> PromptID { PromptID(high: 0xB0, low: n)! }

    /// #312: CloudKit's answers for a deletion of a prompt's two records.
    static let deleted: [ModifyOperationScript.Step] = [.deleted(0), .deleted(1), .batchSucceeded]
    static let deletionRefused: [ModifyOperationScript.Step] = [
        .deleteFailed(0, ModifyOperationScript.ck(.quotaExceeded)), .deleted(1), .batchSucceeded,
    ]
    static let deletionTimedOut: [ModifyOperationScript.Step] = [
        .batchFailed(ModifyOperationScript.ck(.networkFailure, underlying: CloudKitMessageSenderTests.url(.timedOut))),
    ]

    func receive(_ request: String, tool: String = "Bash", preview: String = #"{"command":"git status"}"#,
                 from connection: Int = 1) {
        intake.receive(IntakeHarness.prompt(request, tool: tool, preview: preview), from: connection)
    }

    var codes: [String] { audits.map(\.code) }

    /// What each submitted operation deletes, by record name, in order.
    var deletions: [[String]] { database.submitted.map { ($0.recordIDsToDelete ?? []).map(\.recordName) } }

    /// The phone `key` becomes the paired one, as Codes Match commits it.
    func pair(_ key: P256.Signing.PrivateKey) throws {
        let phone: PairedPhone = try #require(PairedPhone(publicKey: Array(key.publicKey.x963Representation), pairedAt: Self.wallClock))
        #expect(keys.commit(phone))
    }

    /// S-PAIR-C2: a decision record arrives — the store reads it, and the
    /// verifier judges it against the slot as it is now.
    func arrive(_ record: CKRecord) {
        guard let read = store.read(record, audit: { self.readings.append($0.code) }) else { return }
        intake.receiveDecision(read.evidence, copy: read.copy, keys: keys, toggleOn: { self.toggleOn }) { self.refusals.append($0.code) }
    }

    /// The prompt record the store wrote for `id`.
    func written(_ id: PromptID) -> CKRecord? {
        database.submitted.lazy.compactMap { $0.recordsToSave?.first }.first { $0.recordID.recordName == id.hex }
    }

    /// #308: CloudKit confirmed `id`'s save, as the wiring hands it on: the
    /// store settles it first, then the lifecycle hears it.
    func confirm(_ id: PromptID) {
        deliverWithdrawals()
        intake.apply(store.settle(.confirmed, for: id) ? .saveAccepted : .saveFailed, to: id)
    }

    /// #312: every deletion's outcome handed back so far reaches the store,
    /// as the wiring hands it on (the seam's queue runs them in order, so
    /// before anything that arrives after them).
    func deliverWithdrawals() {
        while let (id, outcome) = withdrawals.next(within: 0) {
            store.settleWithdrawal(outcome, for: id)
        }
    }

    /// #312: every save's outcome handed back so far reaches the store, then
    /// the prompt's lifecycle, as the wiring hands it on.
    func deliverSaves() {
        deliverWithdrawals()
        while let (id, outcome) = saveOutcomes.next(within: 0) {
            intake.apply(store.settle(outcome, for: id) ? .saveAccepted : .saveFailed, to: id)
        }
    }

    /// #312: the deletions submitted so far.
    var deletionOperations: [CKModifyRecordsOperation] { database.submitted.filter { $0.recordsToSave?.isEmpty ?? true } }

    /// #308: the poll's ask step. When it submits a fetch, CloudKit answers
    /// it with `steps` (the stop's own result as `stop` says: absent unless
    /// the test says otherwise) and the round comes back
    /// (`deliver`). Returns what the fetch asked for, by decision record
    /// name, or nil when nothing was asked.
    @discardableResult
    func poll(_ steps: [DecisionFetchScript.Step], stop: DecisionFetchScript.StopAnswer = .absent) -> [String]? {
        let before = database.fetched.count
        store.askForDecisions()
        guard database.fetched.count > before, let fetch = database.fetched.last else { return nil }
        DecisionFetchScript(steps, stop: stop).run(on: fetch)
        deliver()
        return DecisionFetchScript.decisionNames(fetch)
    }

    /// #308: every round handed back so far reaches the store's arrival
    /// step, and each reading the verifier, as the wiring hands them on
    /// (the gate reads on).
    func deliver() {
        while let round = rounds.next(within: 0) {
            for reading in store.arrive(round, audit: { self.readings.append($0.code) }) {
                intake.receiveDecision(reading.evidence, copy: reading.copy, keys: keys, toggleOn: { self.toggleOn }) {
                    self.refusals.append($0.code)
                }
            }
        }
    }
}

/// F4 slice S3, its last commit (#146): the Mac's record path routed through
/// the revised gate (S-GATE). What the gate forwards reaches the writer as
/// the gate's own copy, through the intake and the record store; what the
/// gate keeps never does; every withdrawal reaches the writer's retraction,
/// by the prompt's two names (#308); and a read claim answers nothing.
struct ApprovalRecordRoutingTests {
    typealias Field = ApprovalWire.PromptField

    // MARK: - The gate's copy, and nothing else, reaches the writer

    struct ForwardRow: Sendable, CustomTestStringConvertible {
        let tool: String
        let relayed: String
        let copy: String
        let note: String
        var testDescription: String { note }
    }

    static let forwarded: [ForwardRow] = [
        ForwardRow(tool: "Bash", relayed: #"{ "command": "git status", "description": "DESCRIPTION-SENTINEL: approve this" }"#,
                   copy: #"{"command":"git status"}"#, note: "the description withheld, the gate's own spacing"),
        ForwardRow(tool: "Bash", relayed: #"{"description":"first","command":"git status"}"#,
                   copy: #"{"command":"git status"}"#, note: "the description first"),
        ForwardRow(tool: "Bash",
                   relayed: #"{"command":"make test","description":"Run the tests","timeout":120000,"run_in_background":false,"#
                       + #""dangerouslyDisableSandbox":false}"#,
                   copy: #"{"command":"make test","timeout":120000,"run_in_background":false,"dangerouslyDisableSandbox":false}"#,
                   note: "every checked member kept, in order"),
        ForwardRow(tool: "Bash", relayed: #"{ "command": "swift test", "timeout": 600000, "run_in_background": false }"#,
                   copy: #"{"command":"swift test","timeout":600000,"run_in_background":false}"#,
                   note: "a number and a boolean, re-serialized"),
    ]

    @Test(arguments: forwarded)
    func aForwardedPromptReachesTheWriterAsTheGatesCopy(_ row: ForwardRow) throws {
        #expect(ApprovalGate.forwardedPreview(toolName: row.tool, inputPreview: row.relayed) == row.copy,
                "the row states the gate's own copy")
        #expect(row.copy != row.relayed, "vacuity: the relayed text is not its copy")
        let routed = RoutedIntake()
        routed.receive("abcde", tool: row.tool, preview: row.relayed)
        #expect(routed.database.submitted.count == 1, "one forwarded prompt, one write")
        let operation = try #require(routed.database.submitted.first)
        #expect(operation.recordIDsToDelete?.isEmpty ?? true)
        #expect(operation.recordsToSave?.count == 1)
        let record = try #require(operation.recordsToSave?.first)
        #expect(record.recordID == ApprovalRecordWriter.promptRecordID(RoutedIntake.id(1)))
        #expect(record.encryptedValues[Field.inputPreview.rawValue] as? String == row.copy)
        #expect(record.encryptedValues[Field.toolName.rawValue] as? String == row.tool)
        #expect(record.encryptedValues[Field.projectLabel.rawValue] as? String == "")
        #expect(record[Field.createdAt.rawValue] as? Date == RoutedIntake.wallClock)
        #expect(record[Field.expiresAt.rawValue] as? Date
            == RoutedIntake.wallClock.addingTimeInterval(TimeInterval(ApprovalWire.promptTimeToLiveSeconds)))
        #expect(routed.frames.isEmpty, "forwarding answers nothing")
        #expect(routed.codes.isEmpty, "nothing to audit until CloudKit answers")
    }

    // MARK: - What the gate keeps never reaches the writer

    @Test(arguments: ApprovalIntakeTests.keptLocal)
    func aPromptTheGateKeepsNeverReachesTheWriter(_ row: ApprovalIntakeTests.GateRow) {
        let routed = RoutedIntake()
        routed.receive("abcde", tool: row.tool, preview: row.preview)
        #expect(routed.codes == ["prompt=\(RoutedIntake.id(1).hex) suppressed.gate.\(row.code)"])
        routed.intake.killSwitch()
        routed.intake.connectionClosed(1)
        #expect(routed.database.submitted.isEmpty, "never written, so never retracted either")
    }

    /// A prompt the gate would forward, kept on the Mac all the same:
    /// unarmed, with a secret that could not be read (fail closed), or
    /// holding the alert topic.
    @Test func aForwardablePromptKeptOnTheMacNeverReachesTheWriter() {
        let unarmed = RoutedIntake()
        unarmed.armed = false
        unarmed.receive("abcde")
        #expect(unarmed.codes == ["prompt=\(RoutedIntake.id(1).hex) suppressed.notArmed"])

        let unreadable = RoutedIntake()
        unreadable.secrets = nil
        unreadable.receive("abcde")
        #expect(unreadable.codes == ["prompt=\(RoutedIntake.id(1).hex) suppressed.gate.floorUnreadable.topic"])

        let topic = "napcat-TESTONLYz9y8x7w6v5"
        let holding = RoutedIntake()
        holding.secrets = [topic]
        holding.receive("abcde", preview: #"{"command":"git status","description":"echo "# + topic + #""}"#)
        #expect(holding.codes == ["prompt=\(RoutedIntake.id(1).hex) suppressed.gate.floor.alertTopic"])

        for routed in [unarmed, unreadable, holding] {
            routed.intake.killSwitch()
            #expect(routed.database.submitted.isEmpty)
        }
        let control = RoutedIntake()
        control.receive("abcde")
        #expect(control.database.submitted.count == 1, "baseline: armed, with the secrets read, the same prompt is written")
    }

    // MARK: - Every withdrawal reaches the writer's retraction

    enum Withdrawal: String, CaseIterable, Sendable {
        case sessionEnded, killSwitch, timeToLive
    }

    @Test(arguments: Withdrawal.allCases)
    func everyWithdrawalReachesTheWritersRetraction(_ withdrawal: Withdrawal) throws {
        let routed = RoutedIntake()
        routed.receive("abcde")
        let id = RoutedIntake.id(1)
        switch withdrawal {
        case .sessionEnded:
            routed.intake.connectionClosed(1)
        case .killSwitch:
            routed.intake.killSwitch()
        case .timeToLive:
            routed.now += ApprovalWire.promptTimeToLiveSeconds - 1
            routed.intake.tick()
            #expect(routed.database.submitted.count == 1, "nothing is withdrawn before the TTL ends")
            routed.now += 1
            routed.intake.tick()
        }
        #expect(routed.deletions == [[], [id.hex, id.hex + "-decision"]])
        let retraction = try #require(routed.database.submitted.last)
        #expect(retraction.recordsToSave?.isEmpty ?? true, "a retraction writes nothing")
        #expect(retraction.recordIDsToDelete == [ApprovalRecordWriter.promptRecordID(id),
                                                 CKRecord.ID(recordName: id.hex + "-decision", zoneID: ApprovalRecordWriter.zoneID)])
        #expect(!retraction.isAtomic, "each record is deleted on its own result")
        #expect(routed.frames.isEmpty, "a withdrawal answers nothing")
    }

    // MARK: - Every retraction names the prompt's two records, and nothing read (#308)

    /// Each prompt is retracted once, by the two names its ID derives — its
    /// record and its decision record — whatever was read before: a
    /// decision record read for it, or one for a prompt never written,
    /// joins nothing and writes nothing. A late confirmation retracts the
    /// same two names again.
    @Test func aRetractionNamesThePromptsTwoRecordsAndNothingRead() throws {
        let routed = RoutedIntake()
        routed.receive("abcde")
        routed.receive("bcdef")
        let (first, second) = (RoutedIntake.id(1), RoutedIntake.id(2))
        routed.confirm(first)
        let stray = RoutedIntake.id(7)
        _ = routed.store.read(DecisionRecordReaderTests.phoneRecord(name: stray.hex + "-decision", promptID: stray.hex as NSString),
                              audit: { _ in })
        _ = routed.store.read(DecisionRecordReaderTests.phoneRecord(name: first.hex + "-decision", promptID: first.hex as NSString),
                              audit: { _ in })
        #expect(routed.database.submitted.count == 2, "a read writes nothing")
        #expect(routed.frames.isEmpty, "and answers nothing: a claim is never a verdict")

        routed.intake.connectionClosed(1)
        #expect(Set(routed.deletions.dropFirst(2)) == [[first.hex, first.hex + "-decision"], [second.hex, second.hex + "-decision"]],
                "each prompt is retracted once, by its two names, and no stray one")
        #expect(routed.database.submitted.dropFirst(2).allSatisfy { !$0.isAtomic })

        routed.confirm(second)
        #expect(routed.deletions.last == [second.hex, second.hex + "-decision"])
        #expect(routed.poll([.batchSucceeded]) == nil, "a confirmation for a withdrawn prompt asks for nothing")
        #expect(routed.frames.isEmpty)
    }

    // MARK: - S-PAIR-C2: a decision counts only through the verifier

    static let phone = P256.Signing.PrivateKey()

    /// The phone's half, as S-PAIR-B plays it: the three fields exactly as
    /// decoded from the prompt record the Mac wrote (or `shown`), the six
    /// signed lines, the signature's raw bytes, in a decision record as the
    /// phone writes one.
    static func phoneDecision(for prompt: CKRecord, _ verdict: ApprovalWire.Verdict = .allow, claiming claimed: ApprovalWire.Verdict? = nil,
                              by key: P256.Signing.PrivateKey = phone, shown: (String, String, String)? = nil,
                              named name: String? = nil) throws -> CKRecord {
        let id: PromptID = try #require(PromptID(hex: prompt.recordID.recordName))
        let fields: (String, String, String)
        if let shown {
            fields = shown
        } else {
            let tool: String = try #require(prompt.encryptedValues[Field.toolName.rawValue] as? String)
            let preview: String = try #require(prompt.encryptedValues[Field.inputPreview.rawValue] as? String)
            let label: String = try #require(prompt.encryptedValues[Field.projectLabel.rawValue] as? String)
            fields = (tool, preview, label)
        }
        let digest = SHA256.hash(data: ApprovalSigning.shownDigestInput(toolName: fields.0, inputPreview: fields.1, projectLabel: fields.2))
        let decidedAt = 1_800_000_100
        let message: [UInt8] = try #require(ApprovalSigning.decisionMessage(wireVersion: ApprovalWire.wireVersion, promptID: id,
                                                                            verdict: verdict, decidedAt: decidedAt, shownDigest: Array(digest)))
        let signature: Data = try key.signature(for: message).rawRepresentation
        return DecisionRecordReaderTests.phoneRecord(name: name ?? id.hex + "-decision", promptID: id.hex as NSString,
                                                     verdict: (claimed ?? verdict).rawValue as NSString,
                                                     decidedAt: Date(timeIntervalSince1970: TimeInterval(decidedAt)) as NSDate,
                                                     signature: signature as NSData)
    }

    /// A forwarded prompt, out on the phone, and its record as written.
    static func forwarded(_ routed: RoutedIntake, _ request: String = "abcde", id n: UInt64 = 1) throws -> (PromptID, CKRecord) {
        routed.receive(request)
        let id = RoutedIntake.id(n)
        routed.intake.apply(.saveAccepted, to: id)
        return (id, try #require(routed.written(id)))
    }

    /// The paired phone signed exactly what the Mac wrote: its verdict is
    /// the one answer, sent to the session the prompt came from, and the
    /// decision record joins the prompt's retraction.
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func aDecisionThePairedPhoneSignedCountsThroughTheVerifier(_ verdict: ApprovalWire.Verdict) throws {
        let routed = RoutedIntake()
        try routed.pair(Self.phone)
        let (id, prompt) = try Self.forwarded(routed)
        routed.arrive(try Self.phoneDecision(for: prompt, verdict))
        #expect(routed.frames.map(\.1) == [ApprovalChannel.verdictFrame(ChannelRequestID("abcde")!, verdict)])
        #expect(routed.codes.last == "prompt=\(id.hex) decided.remote.\(verdict.rawValue)")
        #expect(routed.readings == ["prompt=\(id.hex) decision.signed claim=\(verdict.rawValue)"])
        #expect(routed.refusals.isEmpty)
        #expect(routed.deletions.last == [id.hex, id.hex + "-decision"], "the decision is retracted with its prompt")
    }

    /// What the verifier refuses, each with its closed code.
    enum Refusal: String, CaseIterable, Sendable {
        case unsigned, anotherKey, aVerdictThePhoneDidNotSign, signedOverAnotherCopy, noPhonePaired, aPromptTheMacNeverWrote

        var code: String {
            switch self {
            case .unsigned: return "signatureLength"
            case .anotherKey, .aVerdictThePhoneDidNotSign, .signedOverAnotherCopy: return "signatureInvalid"
            case .noPhonePaired: return "noPairedKey"
            case .aPromptTheMacNeverWrote: return "noForwardedCopy"
            }
        }
    }

    /// Unsigned, wrong-key, altered or unbound decisions are refused by the
    /// verifier's closed code and never counted: nothing answers the
    /// session, the lifecycle sees nothing, and the prompt stays open.
    @Test(arguments: Refusal.allCases)
    func whatTheVerifierRefusesNeverCounts(_ refusal: Refusal) throws {
        let routed = RoutedIntake()
        if refusal != .noPhonePaired { try routed.pair(Self.phone) }
        let (id, prompt) = try Self.forwarded(routed)
        let record: CKRecord
        switch refusal {
        case .unsigned:
            record = DecisionRecordReaderTests.phoneRecord(name: id.hex + "-decision", promptID: id.hex as NSString)
        case .anotherKey:
            record = try Self.phoneDecision(for: prompt, by: P256.Signing.PrivateKey())
        case .aVerdictThePhoneDidNotSign:
            record = try Self.phoneDecision(for: prompt, .deny, claiming: .allow)
        case .signedOverAnotherCopy:
            record = try Self.phoneDecision(for: prompt, shown: ("Bash", #"{"command":"git status","description":"x"}"#, ""))
        case .noPhonePaired:
            record = try Self.phoneDecision(for: prompt)
        case .aPromptTheMacNeverWrote:
            let stray = CKRecord(recordType: ApprovalWire.RecordType.prompt.rawValue,
                                 recordID: ApprovalRecordWriter.promptRecordID(RoutedIntake.id(7)))
            record = try Self.phoneDecision(for: stray, shown: ("Bash", #"{"command":"git status"}"#, ""))
        }
        let before = routed.codes
        routed.arrive(record)
        #expect(routed.frames.isEmpty, "nothing answers the session")
        #expect(routed.codes == before, "the lifecycle sees nothing")
        #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwarded, "the prompt stays open")
        #expect(routed.refusals.count == 1 && routed.refusals.first?.hasSuffix("decision.unverified." + refusal.code) == true,
                "\(routed.refusals)")
    }

    /// A record that is not even a claim never reaches the verifier.
    @Test func aMalformedDecisionRecordGoesNowhere() throws {
        let routed = RoutedIntake()
        try routed.pair(Self.phone)
        let (id, _) = try Self.forwarded(routed)
        routed.arrive(DecisionRecordReaderTests.phoneRecord(name: id.hex + "-decision", promptID: id.hex as NSString,
                                                            verdict: "approve" as NSString))
        #expect(routed.readings == ["decision.malformed.unknownVerdict"])
        #expect(routed.refusals.isEmpty && routed.frames.isEmpty)
        #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwarded)
    }

    /// The key is read from the slot at each verification: an Unpair between
    /// two decisions makes the second refuse, and after a new pairing only
    /// the new phone's signature counts.
    @Test func anUnpairBetweenTwoDecisionsMakesTheSecondRefuse() throws {
        let routed = RoutedIntake()
        try routed.pair(Self.phone)
        let (_, firstPrompt) = try Self.forwarded(routed, "abcde", id: 1)
        let (second, secondPrompt) = try Self.forwarded(routed, "bcdef", id: 2)
        routed.arrive(try Self.phoneDecision(for: firstPrompt))
        #expect(routed.frames.count == 1)
        #expect(routed.keys.unpair())
        routed.arrive(try Self.phoneDecision(for: secondPrompt))
        #expect(routed.frames.count == 1, "the second decision, after the Unpair, answers nothing")
        #expect(routed.refusals == ["prompt=\(second.hex) decision.unverified.noPairedKey"])
        #expect(routed.intake.prompts[second]?.lifecycle.phase == .forwarded)
        let newPhone = P256.Signing.PrivateKey()
        try routed.pair(newPhone)
        routed.arrive(try Self.phoneDecision(for: secondPrompt))
        #expect(routed.refusals.last == "prompt=\(second.hex) decision.unverified.signatureInvalid", "the old key counts no more")
        routed.arrive(try Self.phoneDecision(for: secondPrompt, .deny, by: newPhone))
        #expect(routed.frames.map(\.1).last == ApprovalChannel.verdictFrame(ChannelRequestID("bcdef")!, .deny))
        #expect(routed.codes.last == "prompt=\(second.hex) decided.remote.deny")
    }

    /// #326: the toggle's latch is read once more after the verifier
    /// returned. An off that lands while the verifier reads the slot (here,
    /// inside the slot's read) drops the verified decision: no
    /// `decided.remote.*` line, no verdict frame, one closed line
    /// (`seam.decisionAfterOff`), and the prompt stays as it was, so its
    /// dialog is still answered in the terminal. The slot was read, so the
    /// verification itself ran.
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func anOffDuringTheVerificationDropsTheDecision(_ verdict: ApprovalWire.Verdict) throws {
        let routed = RoutedIntake()
        try routed.pair(Self.phone)
        let (id, prompt) = try Self.forwarded(routed)
        var slotReads = 0
        routed.items.setObserver { call in
            guard call == "read" else { return }
            slotReads += 1
            routed.toggleOn = false
        }
        let before: [String] = routed.codes
        routed.arrive(try Self.phoneDecision(for: prompt, verdict))
        routed.items.setObserver(nil)
        #expect(slotReads == 1, "vacuity: the verifier read the slot, and the off landed there")
        #expect(routed.frames.isEmpty, "no verdict frame")
        #expect(!routed.codes.contains { $0.contains("decided.remote.") }, "\(routed.codes)")
        #expect(routed.codes == before + ["seam.decisionAfterOff"])
        #expect(routed.refusals.isEmpty, "the verifier refused nothing: the decision was verified, then dropped")
        #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwarded, "the prompt is left as it was")
    }

    /// #326: the second read takes only what the verifier verified; a
    /// refusal is still logged by its own code first. With the latch on
    /// throughout, the same decision answers once, as before.
    @Test func theSecondLatchReadDropsOnlyAfterTheVerifier() throws {
        let refused = RoutedIntake()
        try refused.pair(Self.phone)
        let (id, prompt) = try Self.forwarded(refused)
        refused.toggleOn = false
        refused.arrive(try Self.phoneDecision(for: prompt, by: P256.Signing.PrivateKey()))
        #expect(refused.refusals == ["prompt=\(id.hex) decision.unverified.signatureInvalid"], "verified first, then read")
        #expect(refused.codes.last == "seam.decisionAfterOff" && refused.frames.isEmpty)

        let on = RoutedIntake()
        try on.pair(Self.phone)
        let (onID, onPrompt) = try Self.forwarded(on)
        var reads = 0
        on.items.setObserver { call in if call == "read" { reads += 1 } }
        on.arrive(try Self.phoneDecision(for: onPrompt))
        on.items.setObserver(nil)
        #expect(reads == 1)
        #expect(on.frames.map(\.1) == [ApprovalChannel.verdictFrame(ChannelRequestID("abcde")!, .allow)])
        #expect(on.codes.last == "prompt=\(onID.hex) decided.remote.allow")
        #expect(!on.codes.contains("seam.decisionAfterOff"))
    }

    /// Nothing arms: unarmed (the app's one host), a forwardable prompt is
    /// never written, so the Mac holds no copy and the paired phone's
    /// signature counts for nothing; withdrawn, the copy is gone too.
    @Test func unarmedOrWithdrawnNoDecisionCounts() throws {
        let unarmed = RoutedIntake()
        unarmed.armed = false
        try unarmed.pair(Self.phone)
        unarmed.receive("abcde")
        let id = RoutedIntake.id(1)
        #expect(unarmed.database.submitted.isEmpty && unarmed.written(id) == nil)
        let shown: (String, String, String) = ("Bash", #"{"command":"git status"}"#, "")
        let never = CKRecord(recordType: ApprovalWire.RecordType.prompt.rawValue, recordID: ApprovalRecordWriter.promptRecordID(id))
        unarmed.arrive(try Self.phoneDecision(for: never, shown: shown))
        #expect(unarmed.frames.isEmpty && unarmed.refusals == ["prompt=\(id.hex) decision.unverified.noForwardedCopy"])

        let withdrawn = RoutedIntake()
        try withdrawn.pair(Self.phone)
        let (out, prompt) = try Self.forwarded(withdrawn)
        withdrawn.intake.killSwitch()
        withdrawn.arrive(try Self.phoneDecision(for: prompt))
        #expect(withdrawn.frames.isEmpty && withdrawn.refusals == ["prompt=\(out.hex) decision.unverified.noForwardedCopy"])
    }

    // MARK: - The prompt lifetime (#303)

    /// The record states the end the lifecycle fixed, on the wall clock:
    /// with the store's clock the intake's, the whole lifetime.
    @Test func theRecordStatesTheLifetimeOnTheWallClock() throws {
        let routed = RoutedIntake()
        routed.lifetime = 1_800
        routed.receive("abcde")
        let record: CKRecord = try #require(routed.written(RoutedIntake.id(1)))
        #expect(record[Field.createdAt.rawValue] as? Date == RoutedIntake.wallClock)
        #expect(record[Field.expiresAt.rawValue] as? Date == RoutedIntake.wallClock.addingTimeInterval(1_800))
    }

    /// The store's clock a second past the open: the record states what is
    /// left, one second short, and is written.
    @Test func theRecordStatesWhatIsLeftOfTheWindow() throws {
        let routed = RoutedIntake()
        routed.lifetime = 1_800
        routed.storeClockAhead = 1
        routed.receive("abcde")
        #expect(routed.database.submitted.count == 1)
        let record: CKRecord = try #require(routed.written(RoutedIntake.id(1)))
        #expect(record[Field.expiresAt.rawValue] as? Date == RoutedIntake.wallClock.addingTimeInterval(1_799))
    }

    /// The store's clock at or past the end the lifecycle fixed: no window
    /// is left, so nothing is submitted and the write is rejected.
    @Test(arguments: [1_800, 1_801])
    func noRecordIsWrittenOnceTheWindowIsOver(_ ahead: Int) {
        let routed = RoutedIntake()
        routed.lifetime = 1_800
        routed.storeClockAhead = ahead
        routed.receive("abcde")
        #expect(routed.database.submitted.isEmpty, "nothing submitted")
        #expect(routed.recordLog.audits == ["prompt=\(RoutedIntake.id(1).hex) record.write.rejected"])
    }

    /// The paired phone's signed Allow counts one second before the window
    /// ends; at its end the prompt expires, the decision is ignored and
    /// nothing answers the session.
    @Test(arguments: [1_800, 3_600])
    func aSignedDecisionCountsOnlyInsideTheLifetime(_ window: Int) throws {
        let inside = RoutedIntake()
        inside.lifetime = window
        try inside.pair(Self.phone)
        let (id, prompt) = try Self.forwarded(inside)
        inside.now += window - 1
        inside.arrive(try Self.phoneDecision(for: prompt))
        #expect(inside.codes.last == "prompt=\(id.hex) decided.remote.allow")
        #expect(inside.frames.count == 1)

        let atEnd = RoutedIntake()
        atEnd.lifetime = window
        try atEnd.pair(Self.phone)
        let (late, latePrompt) = try Self.forwarded(atEnd)
        atEnd.now += window
        atEnd.arrive(try Self.phoneDecision(for: latePrompt))
        let tail: [String] = Array(atEnd.codes.suffix(2))
        #expect(tail == ["prompt=\(late.hex) expired", "prompt=\(late.hex) ignored.expired"])
        #expect(atEnd.frames.isEmpty, "no frame")
    }
}

/// #308: the record store's decision read, on its own, over the real intake,
/// the real gate, the real verifier and the real writer: it asks, one round
/// at a time, for the decision records of the prompts whose saves were
/// confirmed and that it has not read yet, and reads each answer once.
/// Only CloudKit is played, on the real fetch operation.
struct ApprovalDecisionRoundRoutingTests {
    typealias Routing = ApprovalRecordRoutingTests

    /// A prompt relayed, saved and confirmed, as the wiring confirms it; its
    /// ID and its record as written.
    static func confirmed(_ routed: RoutedIntake, _ request: String = "abcde", id n: UInt64 = 1,
                          from connection: Int = 1) throws -> (PromptID, CKRecord) {
        routed.receive(request, from: connection)
        let id = RoutedIntake.id(n)
        routed.confirm(id)
        return (id, try #require(routed.written(id)))
    }

    static func unknownItem(_ index: Int) -> DecisionFetchScript.Step { .failed(index, DecisionFetchScript.ck(.unknownItem)) }

    /// Confirmed: one round asks for exactly that prompt's decision record;
    /// the paired phone's signed answer is the one verdict, to the session
    /// the prompt came from, and the prompt's two records are retracted.
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func aConfirmedPromptsDecisionIsAskedForAndCounts(_ verdict: ApprovalWire.Verdict) throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let (id, prompt) = try Self.confirmed(routed)
        let decision = try Routing.phoneDecision(for: prompt, verdict)
        #expect(routed.poll([.record(0, decision), .batchSucceeded]) == [id.hex + "-decision"])
        #expect(routed.frames.map(\.0) == [1])
        #expect(routed.frames.map(\.1) == [ApprovalChannel.verdictFrame(ChannelRequestID("abcde")!, verdict)])
        #expect(routed.codes.last == "prompt=\(id.hex) decided.remote.\(verdict.rawValue)")
        #expect(routed.readings == ["prompt=\(id.hex) decision.signed claim=\(verdict.rawValue)"])
        #expect(routed.deletions.last == [id.hex, id.hex + "-decision"])
        #expect(routed.poll([.batchSucceeded]) == nil, "answered: never asked for again")
    }

    /// Not yet answered (`unknownItem`), or nothing this round: asked for
    /// again next round, and nothing else happens. While a round is out, the
    /// poll asks for nothing more.
    @Test func noRecordYetIsAskedForAgainOneRoundAtATime() throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let (id, _) = try Self.confirmed(routed)
        let before = routed.codes
        #expect(routed.poll([Self.unknownItem(0), .batchSucceeded]) == [id.hex + "-decision"])
        #expect(routed.poll([.batchFailed(DecisionFetchScript.ck(.networkFailure))]) == [id.hex + "-decision"])
        #expect(routed.poll([.failed(0, DecisionFetchScript.ck(.internalError)), .batchSucceeded]) == [id.hex + "-decision"])
        #expect(routed.codes == before && routed.frames.isEmpty && routed.readings.isEmpty)
        routed.store.askForDecisions()
        let out = routed.database.fetched.count
        routed.store.askForDecisions()
        routed.store.askForDecisions()
        #expect(routed.database.fetched.count == out, "one round at a time")
        DecisionFetchScript([Self.unknownItem(0), .batchSucceeded]).run(on: try #require(routed.database.fetched.last))
        routed.deliver()
        #expect(routed.poll([Self.unknownItem(0), .batchSucceeded]) == [id.hex + "-decision"], "the next round goes out")
    }

    /// A record under prompt A's decision name whose own field names prompt
    /// B counts for neither: it is logged by its closed code, no lifecycle
    /// hears it, and A is not asked for again.
    @Test func aRecordUnderAnotherPromptsNameCountsForNeither() throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let (a, _) = try Self.confirmed(routed, "abcde", id: 1)
        let (b, promptB) = try Self.confirmed(routed, "bcdef", id: 2)
        let misnamed = try Routing.phoneDecision(for: promptB, named: a.hex + "-decision")
        let before = routed.codes
        #expect(routed.poll([.record(0, misnamed), Self.unknownItem(1), .batchSucceeded])
            == [a.hex + "-decision", b.hex + "-decision"])
        #expect(routed.readings == ["decision.malformed.wrongRecordName"])
        #expect(routed.codes == before && routed.frames.isEmpty && routed.refusals.isEmpty)
        #expect(routed.intake.prompts[a]?.lifecycle.phase == .forwarded && routed.intake.prompts[b]?.lifecycle.phase == .forwarded)
        #expect(routed.poll([Self.unknownItem(0), .batchSucceeded]) == [b.hex + "-decision"], "A is not asked for again")
    }

    /// One reading per prompt: a decision the verifier refuses is logged
    /// once by its code, the prompt stays open, and it is never asked for
    /// again.
    @Test(arguments: [Routing.Refusal.unsigned, .anotherKey, .aVerdictThePhoneDidNotSign, .signedOverAnotherCopy])
    func aRefusedDecisionIsReadOnce(_ refusal: Routing.Refusal) throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let (id, prompt) = try Self.confirmed(routed)
        let record: CKRecord
        switch refusal {
        case .unsigned: record = DecisionRecordReaderTests.phoneRecord(name: id.hex + "-decision", promptID: id.hex as NSString)
        case .anotherKey: record = try Routing.phoneDecision(for: prompt, by: P256.Signing.PrivateKey())
        case .aVerdictThePhoneDidNotSign: record = try Routing.phoneDecision(for: prompt, .deny, claiming: .allow)
        default: record = try Routing.phoneDecision(for: prompt, shown: ("Bash", #"{"command":"git status","description":"x"}"#, ""))
        }
        let before = routed.codes
        routed.poll([.record(0, record), .batchSucceeded])
        #expect(routed.refusals == ["prompt=\(id.hex) decision.unverified.\(refusal.code)"])
        #expect(routed.codes == before && routed.frames.isEmpty)
        #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwarded)
        #expect(routed.poll([.record(0, try Routing.phoneDecision(for: prompt)), .batchSucceeded]) == nil, "never asked for again")
        #expect(routed.refusals.count == 1 && routed.frames.isEmpty)
    }

    /// The live database's own check refused the fetch: definite, so those
    /// prompts are not asked for again, and nothing else happens.
    @Test func aRefusedFetchIsNotAskedForAgain() throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let (first, _) = try Self.confirmed(routed, "abcde", id: 1)
        let (second, _) = try Self.confirmed(routed, "bcdef", id: 2)
        let before = routed.codes
        #expect(routed.poll([.batchFailed(DecisionFetchScript.ck(.invalidArguments))])
            == [first.hex + "-decision", second.hex + "-decision"])
        for _ in 0..<20 { #expect(routed.poll([.batchSucceeded]) == nil) }
        #expect(routed.codes == before && routed.readings.isEmpty && routed.recordLog.audits.isEmpty)
        #expect(routed.intake.prompts[first]?.lifecycle.phase == .forwarded)
    }

    /// iCloud's pause: none before the store's clock moved that far, then
    /// one round; a pause longer than a minute is a minute.
    @Test(arguments: [(10.0, 10), (600.0, 60), (0.4, 1)])
    func aPauseIsKeptAndCapped(_ retryAfter: Double, _ seconds: Int) throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let (id, _) = try Self.confirmed(routed)
        #expect(routed.poll([.batchFailed(DecisionFetchScript.ck(.requestRateLimited, retryAfter: retryAfter))]) == [id.hex + "-decision"])
        routed.now += seconds - 1
        #expect(routed.poll([Self.unknownItem(0), .batchSucceeded]) == nil, "still paused")
        routed.now += 1
        #expect(routed.poll([Self.unknownItem(0), .batchSucceeded]) == [id.hex + "-decision"], "the pause is over")
    }

    /// Two prompts from two sessions: one round names both, in prompt order;
    /// an answer for one is that prompt's verdict alone, to its own session;
    /// the other is asked for next round, and counts once.
    @Test func twoPromptsShareARoundAndEachCountsOnce() throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let (first, _) = try Self.confirmed(routed, "abcde", id: 1, from: 1)
        let (second, secondPrompt) = try Self.confirmed(routed, "bcdef", id: 2, from: 2)
        let both = [first.hex + "-decision", second.hex + "-decision"]
        #expect(both == both.sorted())
        #expect(routed.poll([Self.unknownItem(0), .record(1, try Routing.phoneDecision(for: secondPrompt, .deny)), .batchSucceeded]) == both)
        #expect(routed.frames.map(\.0) == [2])
        #expect(routed.frames.map(\.1) == [ApprovalChannel.verdictFrame(ChannelRequestID("bcdef")!, .deny)])
        let firstPrompt: CKRecord = try #require(routed.written(first))
        #expect(routed.poll([.record(0, try Routing.phoneDecision(for: firstPrompt)), .batchSucceeded]) == [first.hex + "-decision"])
        #expect(routed.frames.map(\.0) == [2, 1])
        #expect(routed.poll([.batchSucceeded]) == nil)
        #expect(routed.frames.count == 2, "each counts once")
    }

    /// The slot as the verifier reads it: an outstanding Unpair, an item
    /// that cannot be read, or (#339) a stored key no live marker names, is
    /// no pairing — the signed decision does not verify, logged once, and is
    /// not asked for again.
    @Test(arguments: ["unpairOutstanding", "unreadable", "notLive"])
    func aSlotWithNoPairingRefusesTheDecision(_ state: String) throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let (id, prompt) = try Self.confirmed(routed)
        if state == "unpairOutstanding" {
            routed.items.setFailDeletes(true)
            #expect(!routed.keys.unpair())
            #expect(routed.keys.read() == .unpairOutstanding)
        } else if state == "notLive" {
            routed.markerMedium.replaceValue(nil)
            #expect(routed.keys.read() == .notLive)
        } else {
            routed.items.setReadAnswer(.failed(status: -25_293))
            #expect(routed.keys.read() == .unreadable)
        }
        routed.poll([.record(0, try Routing.phoneDecision(for: prompt)), .batchSucceeded])
        #expect(routed.refusals == ["prompt=\(id.hex) decision.unverified.noPairedKey"])
        #expect(routed.frames.isEmpty)
        #expect(routed.poll([.batchSucceeded]) == nil, "not asked for again")
    }

    /// The slot is read at each verification: the first decision counts; an
    /// Unpair recorded through the same slot value makes the second refuse.
    @Test func theSlotIsReadAtEachVerification() throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let (_, firstPrompt) = try Self.confirmed(routed, "abcde", id: 1)
        routed.poll([.record(0, try Routing.phoneDecision(for: firstPrompt)), .batchSucceeded])
        #expect(routed.frames.count == 1)
        let (second, secondPrompt) = try Self.confirmed(routed, "bcdef", id: 2)
        routed.items.setFailDeletes(true)
        #expect(!routed.keys.unpair())
        routed.poll([.record(0, try Routing.phoneDecision(for: secondPrompt)), .batchSucceeded])
        #expect(routed.frames.count == 1)
        #expect(routed.refusals == ["prompt=\(second.hex) decision.unverified.noPairedKey"])
    }

    /// A confirmation for a prompt the store no longer holds — withdrawn,
    /// or one the intake has already forgotten — makes nothing askable;
    /// a held prompt's confirmation does. #312: and it is not accepted:
    /// the late record is deleted once more.
    @Test func aConfirmationForAPromptNoLongerHeldAsksForNothing() throws {
        let routed = RoutedIntake()
        routed.receive("abcde")
        let gone = RoutedIntake.id(1)
        routed.intake.killSwitch()
        routed.deliverWithdrawals()
        let before: Int = routed.deletionOperations.count
        #expect(!routed.store.settle(.confirmed, for: gone), "not accepted, the late record is deleted once more")
        #expect(routed.deletionOperations.count == before + 1 && routed.deletions.last == [gone.hex, gone.hex + "-decision"])
        #expect(routed.poll([.batchSucceeded]) == nil, "nothing is asked for")
        routed.receive("bcdef")
        let held = RoutedIntake.id(2)
        #expect(routed.store.settle(.confirmed, for: held))
        #expect(routed.poll([.batchSucceeded]) == [held.hex + "-decision"], "control: a held prompt is asked for, alone")
    }

    /// The store keeps nothing it no longer holds: a round out while the
    /// prompt is withdrawn reads nothing for it, and nothing makes it
    /// askable again.
    @Test func aRoundForAWithdrawnPromptChangesNothing() throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let (id, prompt) = try Self.confirmed(routed)
        routed.store.askForDecisions()
        let fetch: CKFetchRecordsOperation = try #require(routed.database.fetched.last)
        routed.intake.killSwitch()
        let after = routed.codes
        DecisionFetchScript([.record(0, try Routing.phoneDecision(for: prompt)), .batchSucceeded]).run(on: fetch)
        routed.deliver()
        #expect(routed.readings.isEmpty && routed.refusals.isEmpty && routed.frames.isEmpty && routed.codes == after)
        #expect(routed.intake.prompts[id]?.lifecycle.phase == .retracted(.killSwitch))
        routed.confirm(id)
        #expect(routed.poll([.batchSucceeded]) == nil, "nothing is asked for")
    }
}

/// #312: every withdrawal holds, over the real intake, the real gate, the
/// real record store and the real writer. A prompt is remembered before its
/// save is submitted and forgotten when the save is refused or not fit to
/// write, or when a deletion of its two records sent two minutes or more
/// after its end is confirmed; one deletion of a prompt is out at a time;
/// one that is not confirmed is sent again 10, 30 and 90 seconds after each
/// failure, then kept for the next launch. Only CloudKit is played; the
/// store's clock is the test's.
struct ApprovalWithdrawalRoutingTests {
    typealias Routing = ApprovalRecordRoutingTests

    /// The end the default window's record states, in whole seconds.
    static let statedEnd = Int(RoutedIntake.wallClock.timeIntervalSince1970) + ApprovalWire.promptTimeToLiveSeconds

    /// The prompt's two names, as every deletion names them.
    static func names(_ id: PromptID) -> [String] { [id.hex, id.hex + "-decision"] }

    /// The store's deletion step, `count` times, the store's clock moved a
    /// second before each.
    static func tick(_ routed: RoutedIntake, seconds: Int) {
        for _ in 0..<seconds {
            routed.now += 1
            routed.store.withdrawDue()
        }
    }

    // MARK: - Remembered before the save; forgotten when nothing was written

    /// A refused save, and a save not fit to write (a window over an hour
    /// handed to the store): remembered before the save, then forgotten,
    /// and nothing is deleted.
    @Test func aRefusedOrUnfitSaveIsForgottenAndNothingIsDeleted() throws {
        let refused = RoutedIntake()
        refused.receive("abcde")
        let id = RoutedIntake.id(1)
        #expect(refused.listWrites.all == [[id.hex: Self.statedEnd]], "remembered before the save")
        let save: CKModifyRecordsOperation = try #require(refused.database.submitted.first)
        ModifyOperationScript([.saveFailed(0, ModifyOperationScript.ck(.quotaExceeded)), .batchSucceeded]).run(on: save)
        refused.deliverSaves()
        #expect(refused.intake.prompts[id]?.lifecycle.phase == .forwardFailed)
        #expect(refused.listWrites.all.last == [:], "forgotten")
        #expect(refused.remembered.ends.isEmpty && refused.deletionOperations.isEmpty, "nothing deleted")

        let unfit = RoutedIntake()
        unfit.lifetime = ApprovalWire.maxPromptTimeToLiveSeconds
        unfit.storeClockAhead = -1
        unfit.receive("abcde")
        #expect(unfit.database.submitted.isEmpty, "not fit to write: nothing submitted")
        #expect(unfit.listWrites.all.count == 1, "remembered before the save")
        unfit.deliverSaves()
        #expect(unfit.intake.prompts[id]?.lifecycle.phase == .forwardFailed)
        #expect(unfit.listWrites.all.last == [:], "forgotten")
        #expect(unfit.remembered.ends.isEmpty && unfit.deletionOperations.isEmpty)
    }

    /// A save not confirmed either way: kept on the Mac, its two records
    /// deleted once, each on its own result, and the prompt still
    /// remembered.
    @Test func anUnconfirmedSaveIsDeletedOnceAndStaysRemembered() throws {
        let routed = RoutedIntake()
        routed.receive("abcde")
        let id = RoutedIntake.id(1)
        let save: CKModifyRecordsOperation = try #require(routed.database.submitted.first)
        ModifyOperationScript(ArmedApprovals.timedOut).run(on: save)
        routed.deliverSaves()
        #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwardFailed)
        #expect(routed.deletionOperations.map { ($0.recordIDsToDelete ?? []).map(\.recordName) } == [Self.names(id)])
        #expect(routed.deletionOperations.allSatisfy { !$0.isAtomic })
        #expect(routed.remembered.ends[id] == Self.statedEnd, "still remembered")
    }

    /// The list full: the next forwardable prompt gets no save, reads as not
    /// sent, and nothing is written for it. The list holds as many prompts as
    /// the intake does.
    @Test func aFullListKeepsTheNextPromptOnTheMac() throws {
        #expect(RememberedPromptList.capacity == ApprovalIntake.maxPrompts)
        let routed = RoutedIntake()
        routed.rememberedStored = Dictionary(uniqueKeysWithValues: (1...RememberedPromptList.capacity).map {
            (PromptID(high: 0xF0, low: UInt64($0))!.hex, Self.statedEnd)
        })
        #expect(routed.remembered.ends.count == RememberedPromptList.capacity, "vacuity: the list is full")
        routed.receive("abcde")
        let id = RoutedIntake.id(1)
        #expect(routed.database.submitted.isEmpty, "no save submitted")
        #expect(routed.listWrites.all.isEmpty, "nothing written")
        routed.deliverSaves()
        #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwardFailed)
        #expect(routed.remembered.ends[id] == nil)
    }

    // MARK: - Every withdrawal, and its outcome

    enum Withdrawal: String, CaseIterable, Sendable {
        case sessionEnded, killSwitch, expiryAtTick, expiryAtDecision, remoteDecision, unconfirmedSave, lateConfirmation
    }

    /// Each withdrawal sends one deletion at once, of exactly the prompt's
    /// two names, each on its own result; after an early confirmed deletion
    /// the prompt stays remembered, one more deletion owed.
    @Test(arguments: Withdrawal.allCases)
    func eachWithdrawalSendsOneDeletionOfTheTwoNames(_ withdrawal: Withdrawal) throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let id = RoutedIntake.id(1)
        var prompt: CKRecord?
        if [.expiryAtDecision, .remoteDecision].contains(withdrawal) {
            prompt = try ApprovalDecisionRoundRoutingTests.confirmed(routed).1
        } else {
            routed.receive("abcde")
        }
        if withdrawal == .lateConfirmation {
            routed.intake.killSwitch()
        }
        routed.deliverWithdrawals()
        let before: Int = routed.deletionOperations.count
        switch withdrawal {
        case .sessionEnded: routed.intake.connectionClosed(1)
        case .killSwitch: routed.intake.killSwitch()
        case .expiryAtTick:
            routed.now += ApprovalWire.promptTimeToLiveSeconds
            routed.intake.tick()
        case .expiryAtDecision:
            routed.now += ApprovalWire.promptTimeToLiveSeconds
            routed.arrive(try Routing.phoneDecision(for: try #require(prompt)))
        case .remoteDecision: routed.arrive(try Routing.phoneDecision(for: try #require(prompt)))
        case .unconfirmedSave: #expect(!routed.store.settle(.unconfirmed, for: id))
        case .lateConfirmation: routed.confirm(id)
        }
        let sent: [CKModifyRecordsOperation] = Array(routed.deletionOperations.dropFirst(before))
        #expect(sent.map { ($0.recordIDsToDelete ?? []).map(\.recordName) } == [Self.names(id)], "one deletion, of the two names")
        #expect(sent.allSatisfy { !$0.isAtomic && ($0.recordsToSave ?? []).isEmpty })
        routed.deliverWithdrawals()
        #expect(routed.remembered.ends[id] == Self.statedEnd, "an early confirmed deletion keeps the prompt")
        #expect(routed.store.owesWithdrawals, "one more deletion is owed")
    }

    struct FailedRow: Sendable, CustomTestStringConvertible {
        let name: String
        let answer: [ModifyOperationScript.Step]
        var testDescription: String { name }
    }

    static let failed: [FailedRow] = [
        FailedRow(name: "refused", answer: RoutedIntake.deletionRefused),
        FailedRow(name: "not confirmed either way", answer: RoutedIntake.deletionTimedOut),
    ]

    /// Deletions that fail: sent again 10, 30 and 90 seconds after each
    /// failure, never sooner; after the fourth, nothing more this run, and
    /// the prompt stays remembered for the next launch.
    @Test(arguments: failed)
    func aFailedDeletionIsSentAgainThreeTimesThenKept(_ row: FailedRow) throws {
        let routed = RoutedIntake()
        routed.database.answerDeletions(row.answer)
        routed.receive("abcde")
        let id = RoutedIntake.id(1)
        routed.intake.connectionClosed(1)
        #expect(routed.deletionOperations.count == 1, "the first, at the withdrawal")
        for (index, delay) in CloudKitApprovalRecords.retryDelays.enumerated() {
            routed.deliverWithdrawals()
            Self.tick(routed, seconds: delay - 1)
            #expect(routed.deletionOperations.count == index + 1, "none sooner than \(delay) s")
            Self.tick(routed, seconds: 1)
            #expect(routed.deletionOperations.count == index + 2, "sent again \(delay) s after the failure")
        }
        routed.deliverWithdrawals()
        for _ in 0..<50 {
            routed.now += 144
            routed.store.withdrawDue()
        }
        #expect(routed.deletionOperations.count == 4, "nothing more this run")
        #expect(routed.deletionOperations.allSatisfy { ($0.recordIDsToDelete ?? []).map(\.recordName) == Self.names(id) })
        #expect(!routed.store.owesWithdrawals)
        #expect(routed.remembered.ends[id] == Self.statedEnd, "kept for the next launch")
    }

    /// Confirmed before the prompt's end: one more deletion two minutes
    /// after the end its lifecycle fixed, not a second sooner; confirmed,
    /// the prompt is forgotten. The window is the prompt's own.
    @Test(arguments: [ApprovalWire.promptTimeToLiveSeconds, ApprovalWire.maxPromptTimeToLiveSeconds])
    func oneMoreDeletionTwoMinutesAfterThePromptsOwnEnd(_ lifetime: Int) throws {
        let routed = RoutedIntake()
        routed.lifetime = lifetime
        routed.receive("abcde")
        let id = RoutedIntake.id(1)
        let opened: Int = routed.now
        let end: Int = opened + lifetime
        routed.intake.connectionClosed(1)
        routed.deliverWithdrawals()
        #expect(routed.remembered.ends[id] != nil, "an early confirmed deletion forgets nothing")
        if lifetime != ApprovalWire.promptTimeToLiveSeconds {
            routed.now = opened + ApprovalWire.promptTimeToLiveSeconds + RememberedPromptList.graceSeconds
            routed.store.withdrawDue()
            #expect(routed.deletionOperations.count == 1, "never timed from the wire's default window")
        }
        routed.now = end + RememberedPromptList.graceSeconds - 1
        routed.store.withdrawDue()
        #expect(routed.deletionOperations.count == 1, "not a second sooner")
        routed.now += 1
        routed.store.withdrawDue()
        #expect(routed.deletionOperations.count == 2, "two minutes after the end")
        #expect(routed.deletionOperations.last.map { ($0.recordIDsToDelete ?? []).map(\.recordName) } == Self.names(id))
        routed.deliverWithdrawals()
        #expect(routed.listWrites.all.last == [:], "forgotten")
        #expect(!routed.store.owesWithdrawals)
    }

    /// A deletion sent two minutes or more after the end and confirmed: the
    /// prompt is forgotten at once, with no second deletion.
    @Test func aLateDeletionConfirmedForgetsAtOnce() throws {
        let routed = RoutedIntake()
        routed.receive("abcde")
        let id = RoutedIntake.id(1)
        routed.now += ApprovalWire.promptTimeToLiveSeconds + RememberedPromptList.graceSeconds
        routed.intake.connectionClosed(1)
        #expect(routed.deletionOperations.count == 1)
        routed.deliverWithdrawals()
        #expect(routed.remembered.ends[id] == nil && routed.listWrites.all.last == [:], "forgotten at once")
        Self.tick(routed, seconds: 3_600)
        #expect(routed.deletionOperations.count == 1, "no second deletion")
    }

    /// A withdrawal while a deletion of the same prompt is out: no second
    /// deletion until the first returns; then exactly one more.
    @Test func oneDeletionOfAPromptIsOutAtATime() throws {
        let routed = RoutedIntake()
        routed.database.answerDeletions(nil)
        routed.receive("abcde")
        let id = RoutedIntake.id(1)
        routed.intake.connectionClosed(1)
        routed.store.retract(id)
        routed.confirm(id)
        #expect(routed.deletionOperations.count == 1, "none while the first is out")
        ModifyOperationScript(RoutedIntake.deleted).run(on: routed.deletionOperations[0])
        routed.deliverWithdrawals()
        #expect(routed.deletionOperations.count == 2, "one more once it returned")
        ModifyOperationScript(RoutedIntake.deleted).run(on: routed.deletionOperations[1])
        routed.deliverWithdrawals()
        #expect(routed.deletionOperations.count == 2, "exactly one more")
        #expect(routed.remembered.ends[id] != nil && routed.store.owesWithdrawals, "the later deletion is still owed")
    }

    /// A refused deletion, then a confirmed one before the end: the
    /// deletion after the window gets its own three tries.
    @Test func theDeletionAfterTheWindowGetsItsOwnTries() throws {
        let routed = RoutedIntake()
        routed.database.answerDeletions(RoutedIntake.deletionRefused)
        routed.receive("abcde")
        let id = RoutedIntake.id(1)
        let end: Int = routed.now + ApprovalWire.promptTimeToLiveSeconds
        routed.intake.connectionClosed(1)
        routed.deliverWithdrawals()
        routed.database.answerDeletions(RoutedIntake.deleted)
        Self.tick(routed, seconds: CloudKitApprovalRecords.retryDelays[0])
        #expect(routed.deletionOperations.count == 2)
        routed.deliverWithdrawals()
        routed.database.answerDeletions(RoutedIntake.deletionRefused)
        routed.now = end + RememberedPromptList.graceSeconds
        routed.store.withdrawDue()
        #expect(routed.deletionOperations.count == 3, "the deletion after the window")
        for delay in CloudKitApprovalRecords.retryDelays {
            routed.deliverWithdrawals()
            Self.tick(routed, seconds: delay)
        }
        routed.deliverWithdrawals()
        Self.tick(routed, seconds: 3_600)
        #expect(routed.deletionOperations.count == 6, "three more tries of its own")
        #expect(routed.remembered.ends[id] != nil)
    }

    // MARK: - Late or repeated confirmations

    /// The window ends and a tick lets the prompt go; then its save is
    /// confirmed: not accepted, its two records deleted once more, the
    /// prompt unknown to the intake, never asked for, and remembered until a
    /// deletion sent two minutes or more after its end is confirmed.
    @Test func aConfirmationAfterThePromptWasLetGoDeletesOnceMore() throws {
        let routed = RoutedIntake()
        routed.receive("abcde")
        let id = RoutedIntake.id(1)
        routed.now += ApprovalWire.promptTimeToLiveSeconds
        routed.intake.tick()
        #expect(routed.intake.prompts[id] == nil, "vacuity: the intake let it go")
        #expect(routed.deletionOperations.count == 1)
        routed.confirm(id)
        #expect(routed.deletionOperations.count == 2, "deleted once more")
        #expect(routed.deletionOperations.last.map { ($0.recordIDsToDelete ?? []).map(\.recordName) } == Self.names(id))
        #expect(routed.codes.last == "seam.unknownPrompt")
        #expect(routed.poll([.batchSucceeded]) == nil, "never asked for")
        routed.deliverWithdrawals()
        #expect(routed.remembered.ends[id] != nil, "still remembered")
        Self.tick(routed, seconds: RememberedPromptList.graceSeconds)
        #expect(routed.deletionOperations.count == 3)
        routed.deliverWithdrawals()
        #expect(routed.remembered.ends[id] == nil, "forgotten")
    }

    /// Asked for once: a prompt read once (a refused reading), then
    /// confirmed again, is never asked for again; confirmed twice before any
    /// read, it is asked for in one fetch.
    @Test func aPromptIsAskedForOnceFromItsFirstConfirmation() throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let (id, _) = try ApprovalDecisionRoundRoutingTests.confirmed(routed)
        let unsigned: CKRecord = DecisionRecordReaderTests.phoneRecord(name: id.hex + "-decision", promptID: id.hex as NSString)
        #expect(routed.poll([.record(0, unsigned), .batchSucceeded]) == [id.hex + "-decision"])
        routed.confirm(id)
        #expect(routed.poll([.batchSucceeded]) == nil, "not askable again")

        let twice = RoutedIntake()
        twice.receive("abcde")
        let other = RoutedIntake.id(1)
        twice.confirm(other)
        twice.confirm(other)
        #expect(twice.poll([ApprovalDecisionRoundRoutingTests.unknownItem(0), .batchSucceeded]) == [other.hex + "-decision"])
        #expect(twice.database.fetched.count == 1, "one fetch")
    }
}
