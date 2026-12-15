// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

// The record store as it stood before the stop rule, kept here, in the test
// target alone, as the oracle the differential below compares against: its
// body word for word, under another name (and its two private helpers'
// names). Nothing in the app names it.

final class CloudKitApprovalRecordsBeforeStop: ApprovalRecordSink, @unchecked Sendable {
    private let writer: ApprovalRecordWriter
    private let now: () -> Date
    /// The intake's own monotonic clock: what is left of a prompt's window
    /// as its record is written.
    private let ticks: () -> Int
    /// #312: the prompts whose records the Mac may have written.
    private let remembered: RememberedPromptList
    /// Where each save's outcome goes, from the writer's completion (any
    /// queue): the prompt's ID and what CloudKit answered.
    private let onSaveOutcome: @Sendable (PromptID, ApprovalRecordOutcome) -> Void
    /// #308: where each decision round goes, from the fetch's completion
    /// (any queue), never back into the store directly.
    private let onDecisions: @Sendable (DecisionRound) -> Void
    /// #312: where each deletion's outcome goes, from the writer's
    /// completion (any queue), never back into the store directly.
    private let onWithdrawal: @Sendable (PromptID, ApprovalRecordOutcome) -> Void
    /// #312: the end each saved prompt's lifecycle fixed, on `ticks`.
    private var ends: [PromptID: Int] = [:]
    /// #312: the prompts whose records are still to be deleted.
    private var owed: [PromptID: BeforeStopOwedWithdrawal] = [:]
    /// #312: the prompts made askable at a confirmed save, until withdrawn.
    private var askedOnce: Set<PromptID> = []
    /// S-PAIR-C2: the Mac's own copy of each prompt written and not yet
    /// retracted, the three fields exactly as written — what the verifier
    /// rebuilds the phone's `shown` digest from.
    private var copies: [PromptID: ForwardedCopy] = [:]
    /// #308: the prompts whose save was confirmed while the store held
    /// their copy, and whose decision record was not yet read or refused.
    private var asking: Set<PromptID> = []
    /// #308: whether a decision round is out (one at a time).
    private var roundInFlight = false
    /// #308: no round is asked for before this, on `ticks` (iCloud's pause).
    private var quietUntil = Int.min

    /// The longest pause iCloud's answer can set, in seconds.
    static let longestPause = 60

    /// #312: how long after each failed deletion it is sent again, in
    /// seconds; after the last, it is kept for the next launch.
    static let retryDelays = [10, 30, 90]

    /// `now`: the wall clock a record states its window in.
    /// `ticks`: the monotonic clock the intake's lifecycles end on.
    /// `remembered`: the prompts whose records the Mac may have written.
    /// `onDecisions`: called once for each decision round, with its answer.
    /// `onWithdrawal`: called once for each deletion, with what it came to.
    /// `onSaveOutcome`: called once for each save, with what it came to.
    init(writer: ApprovalRecordWriter, now: @escaping () -> Date = Date.init, ticks: @escaping () -> Int,
         remembered: RememberedPromptList,
         onDecisions: @escaping @Sendable (DecisionRound) -> Void,
         onWithdrawal: @escaping @Sendable (PromptID, ApprovalRecordOutcome) -> Void,
         onSaveOutcome: @escaping @Sendable (PromptID, ApprovalRecordOutcome) -> Void) {
        self.writer = writer
        self.now = now
        self.ticks = ticks
        self.remembered = remembered
        self.onDecisions = onDecisions
        self.onWithdrawal = onWithdrawal
        self.onSaveOutcome = onSaveOutcome
    }

    /// The intake saves only as the prompt's lifecycle opens (lint-locked).
    /// `expiresAt` is the end the lifecycle fixed, on the intake's monotonic
    /// clock, which a record cannot carry: the record states that same end
    /// on the wall clock — what is left of the lifecycle's window
    /// (`expiresAt` less `ticks()`), added to the time of writing. A window
    /// already over, or longer than the wire's longest, is not fit to write
    /// (`makePromptRecord`). The writer audits the outcome and hands it on
    /// (`onSaveOutcome`); until it is settled (`settle`) and the lifecycle
    /// hears it, the prompt stays `saving`, and no decision can count. #312:
    /// the prompt and the end its record states are remembered first, in
    /// whole seconds, before the save is submitted; a prompt the full list
    /// cannot take is not submitted and reads as not fit to write.
    func save(_ id: PromptID, tool: ApprovalTool, inputPreview: String, expiresAt: Int) {
        let createdAt = now()
        let prompt = BeforeStopForwardedPrompt(promptID: id, toolName: tool.rawValue, inputPreview: inputPreview, createdAt: createdAt,
                                     expiresAt: createdAt.addingTimeInterval(TimeInterval(expiresAt - ticks())))
        copies[id] = ForwardedCopy(promptID: id, toolName: prompt.toolName, inputPreview: prompt.inputPreview,
                                   projectLabel: prompt.projectLabel)
        ends[id] = expiresAt
        guard remembered.remember(id, until: RememberedPromptList.wholeSeconds(prompt.expiresAt)) else {
            return onSaveOutcome(id, .rejected)
        }
        let report = onSaveOutcome
        writer.write(prompt) { report(id, $0) }
    }

    /// A save's outcome, on the seam's queue, before the prompt's lifecycle
    /// hears it: whether CloudKit accepted the record. Confirmed, while the
    /// store holds its copy: accepted, and (#308) its decision record is
    /// asked for from now on, made askable once (#312). Confirmed for a
    /// prompt the store no longer holds (#312: withdrawn, or never held):
    /// not accepted, and the late record is deleted once more (`retract`).
    /// Refused, or not fit to write: not accepted, and the store forgets the
    /// prompt (nothing was committed, so nothing is deleted). Not confirmed
    /// either way: not accepted, and the record is deleted once, by its ID.
    func settle(_ outcome: ApprovalRecordOutcome, for id: PromptID) -> Bool {
        switch outcome {
        case .confirmed:
            guard copies[id] != nil else {
                retract(id)
                return false
            }
            if askedOnce.insert(id).inserted { asking.insert(id) }
            return true
        case .refused, .rejected:
            copies[id] = nil
            asking.remove(id)
            askedOnce.remove(id)
            ends[id] = nil
            remembered.forget(id)
            return false
        case .unconfirmed:
            retract(id)
            return false
        }
    }

    /// #308: the store forgets the prompt, and the writer deletes its record
    /// and its decision record, by the two names its ID derives. #312: the
    /// deletion's outcome is handed on (`withdraw`).
    func retract(_ id: PromptID) {
        copies[id] = nil
        asking.remove(id)
        askedOnce.remove(id)
        withdraw(id)
    }

    /// #312: the prompt's two records are to be deleted, with no try spent
    /// yet: still remembered (again, if it was let go, until the later of
    /// its stated end and now: best effort, a full list still sends), and
    /// one deletion of it at a time — while one is out, one more is sent
    /// once it returns.
    private func withdraw(_ id: PromptID) {
        var entry = owed[id] ?? BeforeStopOwedWithdrawal(end: ends[id] ?? ticks())
        entry.tries = 0
        entry.due = nil
        _ = remembered.remember(id, until: RememberedPromptList.wholeSeconds(now()) + max(entry.end - ticks(), 0))
        if entry.out {
            entry.again = true
            owed[id] = entry
            return
        }
        owed[id] = entry
        sendDeletion(id)
    }

    /// #312: the one deletion of the prompt's two records, its outcome
    /// handed on with the prompt's ID.
    private func sendDeletion(_ id: PromptID) {
        owed[id]?.out = true
        owed[id]?.sentAt = ticks()
        let report = onWithdrawal
        writer.retract(id) { report(id, $0) }
    }

    /// #312: a deletion's outcome, on the seam's queue (the wiring hands it
    /// here through the host's door). One more wanted: sent now. Confirmed,
    /// sent two minutes or more after the prompt's end: forgotten.
    /// Confirmed sooner: one more deletion is due two minutes after that
    /// end, with its own tries. Anything else: sent again after the next
    /// delay, and after the last, kept for the next launch.
    func settleWithdrawal(_ outcome: ApprovalRecordOutcome, for id: PromptID) {
        guard var entry = owed[id] else { return }
        entry.out = false
        if entry.again {
            entry.again = false
            owed[id] = entry
            return sendDeletion(id)
        }
        if outcome == .confirmed {
            guard entry.sentAt < entry.end + RememberedPromptList.graceSeconds else {
                owed[id] = nil
                ends[id] = nil
                remembered.forget(id)
                return
            }
            entry.tries = 0
            entry.due = entry.end + RememberedPromptList.graceSeconds
        } else {
            entry.tries += 1
            entry.due = entry.tries <= Self.retryDelays.count ? ticks() + Self.retryDelays[entry.tries - 1] : nil
        }
        owed[id] = entry
    }

    /// #312: the host's deletion timer, on the seam's queue: each deletion
    /// whose time has come and that is not out is sent, in prompt order.
    func withdrawDue() {
        let moment = ticks()
        for id in owed.keys.sorted(by: { $0.hex < $1.hex }) {
            guard let entry = owed[id], !entry.out, let due = entry.due, moment >= due else { continue }
            owed[id]?.due = nil
            sendDeletion(id)
        }
    }

    /// #312: whether a deletion is waiting for its time (none out).
    var owesWithdrawals: Bool {
        owed.values.contains { !$0.out && $0.due != nil }
    }

    /// The waiting buzz is the alert lane's to supersede (a later slice).
    func supersedeWaitingAlert(_ id: PromptID) {}

    /// #308: the host's poll, on the seam's queue. One round at a time, and
    /// none before iCloud's pause ends: the decision records of the prompts
    /// it is asking about, in one fetch; nothing while it asks about none.
    /// The round's answer goes to `onDecisions`, never back here directly.
    func askForDecisions() {
        guard !roundInFlight, ticks() >= quietUntil, !asking.isEmpty else { return }
        roundInFlight = true
        writer.fetchDecisions(of: asking.sorted { $0.hex < $1.hex }, completion: onDecisions)
    }

    /// #308: a round's answer, on the seam's queue (the wiring hands it here
    /// through the host's door). The next round may go out, after any pause
    /// iCloud asked for (at most `longestPause`). A refused prompt is not
    /// asked about again. Each prompt the store still holds whose decision
    /// record came back is read once, strictly (`read`), and not asked about
    /// again whatever the reading came to; a prompt it no longer holds is
    /// skipped. Returns, in prompt order, each claim's evidence with the
    /// store's own copy, for the verifier.
    func arrive(_ round: DecisionRound, audit: (ApprovalRecordAudit) -> Void = ApprovalRecordLog.record)
        -> [(evidence: DecisionEvidence, copy: ForwardedCopy?)] {
        roundInFlight = false
        if let retryAfter = round.retryAfter { quietUntil = ticks() + Self.pause(retryAfter) }
        for id in round.asked where round.readings[id] == .refused { asking.remove(id) }
        return round.asked.filter { copies[$0] != nil }.compactMap { id in
            guard case .answered(let record)? = round.readings[id] else { return nil }
            asking.remove(id)
            return read(record, audit: audit)
        }
    }

    /// iCloud's pause in whole seconds, at most `longestPause`; anything not
    /// a finite number of seconds pauses that long.
    static func pause(_ seconds: Double) -> Int {
        guard seconds.isFinite else { return longestPause }
        return Int(min(max(seconds, 0), Double(longestPause)).rounded(.up))
    }

    /// S-PAIR-C2 (#181): a decision record, read strictly and audited. A
    /// claim goes on, for the verifier, as its evidence with this store's
    /// own copy of that prompt — none once the prompt is retracted, or for
    /// one it never wrote. A record that is not even a claim goes nowhere.
    func read(_ record: CKRecord, audit: (ApprovalRecordAudit) -> Void = ApprovalRecordLog.record)
        -> (evidence: DecisionEvidence, copy: ForwardedCopy?)? {
        guard case .claim(let claim) = DecisionRecordReader.read(record, audit: audit) else { return nil }
        return (claim.evidence, copies[claim.promptID])
    }
}

/// The gate's forward answer as the record store hands it to the writer: the
/// ONE conformance to `GateApprovedPrompt` (lint-locked), built only in
/// `CloudKitApprovalRecords.save` from what the intake handed it.
private struct BeforeStopForwardedPrompt: GateApprovedPrompt {
    let promptID: PromptID
    let toolName: String
    let inputPreview: String
    /// No project label crosses the seam yet (a later slice).
    let projectLabel = ""
    let createdAt: Date
    let expiresAt: Date
}

/// #312: a prompt whose two records the store is still to delete. Times are
/// on the store's monotonic clock.
private struct BeforeStopOwedWithdrawal {
    /// The end the prompt's lifecycle fixed.
    let end: Int
    /// Failed deletions since the last confirmed one or the last withdrawal.
    var tries = 0
    /// A deletion is out.
    var out = false
    /// One more deletion is wanted once the one out returns.
    var again = false
    /// When the deletion out was sent.
    var sentAt = 0
    /// When the next deletion is due; nil: none is scheduled.
    var due: Int?

    init(end: Int) {
        self.end = end
    }
}


/// The record store's steps the differential drives, as the wiring drives
/// them; the store before the stop rule and the store with it both have
/// them.
protocol DifferentialRecordStore: ApprovalRecordSink {
    func settle(_ outcome: ApprovalRecordOutcome, for id: PromptID) -> Bool
    func settleWithdrawal(_ outcome: ApprovalRecordOutcome, for id: PromptID)
    func withdrawDue()
    func askForDecisions()
    func arrive(_ round: DecisionRound, audit: (ApprovalRecordAudit) -> Void) -> [(evidence: DecisionEvidence, copy: ForwardedCopy?)]
}

extension CloudKitApprovalRecords: DifferentialRecordStore {}
extension CloudKitApprovalRecordsBeforeStop: DifferentialRecordStore {}

/// One world: the real intake, the real gate and verifier, the real writer,
/// over the store before the stop rule or the store with it (its stop read
/// answered absent at once, as a test's database answers it). CloudKit is
/// played on the real operations; nothing leaves the process.
final class DifferentialWorld {
    let before: Bool
    var now = 1_000
    var nextIDs: [PromptID?] = (1...200).map { PromptID(high: 0xD0, low: UInt64($0)) }
    let database = ScriptedApprovalDatabase()
    let recordLog = RecordPathLog()
    var audits: [String] = []
    var frames: [String] = []
    var readings: [String] = []
    var refusals: [String] = []
    let rounds = ApprovalsInbox<DecisionRound>()
    let withdrawals = ApprovalsInbox<(PromptID, ApprovalRecordOutcome)>()
    let saveOutcomes = ApprovalsInbox<(PromptID, ApprovalRecordOutcome)>()
    let listWrites = ApprovalsInbox<[String: Int]>()
    let items = FakeTopicStore()
    lazy var keys = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: FakeTopicStore()),
                                   liveMarker: PairingLiveMarker(medium: FakeTopicStore()))
    /// How many saves CloudKit answered so far, and which deletions.
    var savesAnswered = 0
    var deletionsAnswered: Set<ObjectIdentifier> = []

    init(before: Bool) { self.before = before }

    lazy var remembered = RememberedPromptList(nil, now: { RoutedIntake.wallClock }, write: { [listWrites] in listWrites.put($0) })

    lazy var store: DifferentialRecordStore = {
        let writer = ApprovalRecordWriter(database: { [database] in database }, audit: { [recordLog] in recordLog.audit($0) })
        if before {
            return CloudKitApprovalRecordsBeforeStop(writer: writer, now: { RoutedIntake.wallClock }, ticks: { [unowned self] in now },
                                                     remembered: remembered,
                                                     onDecisions: { [rounds] in rounds.put($0) },
                                                     onWithdrawal: { [withdrawals] in withdrawals.put(($0, $1)) },
                                                     onSaveOutcome: { [saveOutcomes] in saveOutcomes.put(($0, $1)) })
        }
        let road = StopReadRoad(audit: { [recordLog] in recordLog.audit($0) })
        let store = CloudKitApprovalRecords(writer: writer, now: { RoutedIntake.wallClock }, ticks: { [unowned self] in now },
                                            remembered: remembered, stop: StopGates.inMemory(),
                                            onStopRead: road.road,
                                            onDecisions: { [rounds] in rounds.put($0) },
                                            onWithdrawal: { [withdrawals] in withdrawals.put(($0, $1)) },
                                            onSaveOutcome: { [saveOutcomes] in saveOutcomes.put(($0, $1)) })
        road.deliver(to: store)
        return store
    }()

    lazy var intake = ApprovalIntake(
        armed: { true }, secrets: { [] },
        newPromptID: { [unowned self] in nextIDs.isEmpty ? nil : nextIDs.removeFirst() },
        now: { [unowned self] in now }, records: store,
        sendFrame: { [unowned self] in frames.append("\($0) \($1)") },
        closeConnection: { _ in },
        audit: { [unowned self] in audits.append($0.code) })

    func pair() throws {
        let phone: PairedPhone = try #require(PairedPhone(publicKey: Array(ApprovalRecordRoutingTests.phone.publicKey.x963Representation),
                                                          pairedAt: RoutedIntake.wallClock))
        #expect(keys.commit(phone))
    }

    var saves: [CKModifyRecordsOperation] { database.submitted.filter { !($0.recordsToSave ?? []).isEmpty } }
    var deletionOperations: [CKModifyRecordsOperation] { database.submitted.filter { ($0.recordsToSave ?? []).isEmpty } }

    /// One step of a vector, as the wiring would run it.
    func run(_ op: DifferentialOp) throws {
        switch op {
        case .receive(let tool, let preview, let request, let connection):
            intake.receive(IntakeHarness.prompt(request, tool: tool, preview: preview), from: connection)
        case .answerSave(let answer):
            guard savesAnswered < saves.count else { return }
            let save = saves[savesAnswered]
            savesAnswered += 1
            ModifyOperationScript(answer.steps).run(on: save)
        case .answerDeletion(let answer):
            // The first deletion not yet answered, by its records' names: the
            // intake walks its prompts in its own table's order, so two
            // worlds may send one step's deletions in another order.
            let open = deletionOperations.filter { !deletionsAnswered.contains(ObjectIdentifier($0)) }
            guard let deletion = open.min(by: { ($0.recordIDsToDelete ?? []).map(\.recordName).joined()
                < ($1.recordIDsToDelete ?? []).map(\.recordName).joined() }) else { return }
            deletionsAnswered.insert(ObjectIdentifier(deletion))
            let count = deletion.recordIDsToDelete?.count ?? 0
            ModifyOperationScript(answer.deletionSteps(count)).run(on: deletion)
        case .deliver:
            while let (id, outcome) = withdrawals.next(within: 0) { store.settleWithdrawal(outcome, for: id) }
            while let (id, outcome) = saveOutcomes.next(within: 0) {
                intake.apply(store.settle(outcome, for: id) ? .saveAccepted : .saveFailed, to: id)
            }
        case .poll(let answer):
            let before = database.fetched.count
            store.askForDecisions()
            if database.fetched.count > before, let fetch = database.fetched.last {
                let names = DecisionFetchScript.decisionNames(fetch)
                var steps: [DecisionFetchScript.Step] = []
                for (index, name) in names.enumerated() {
                    switch answer {
                    case .nothingYet: steps.append(.failed(index, DecisionFetchScript.ck(.unknownItem)))
                    case .unreached: steps.append(.failed(index, DecisionFetchScript.ck(.networkFailure)))
                    case .decided(let verdict):
                        let hex = String(name.prefix(ApprovalWire.promptIDHexDigits))
                        if index == 0, let record = saves.lazy.compactMap({ $0.recordsToSave?.first }).first(where: { $0.recordID.recordName == hex }) {
                            steps.append(.record(index, try ApprovalRecordRoutingTests.phoneDecision(for: record, verdict)))
                        } else {
                            steps.append(.failed(index, DecisionFetchScript.ck(.unknownItem)))
                        }
                    }
                }
                DecisionFetchScript(steps + [.batchSucceeded]).run(on: fetch)
            }
            while let round = rounds.next(within: 0) {
                for reading in store.arrive(round, audit: { self.readings.append($0.code) }) {
                    intake.receiveDecision(reading.evidence, copy: reading.copy, keys: keys, toggleOn: { true }) {
                        self.refusals.append($0.code)
                    }
                }
            }
        case .tick(let seconds):
            now += seconds
            intake.tick()
            store.withdrawDue()
        case .close(let connection):
            intake.connectionClosed(connection)
        case .kill:
            intake.killSwitch()
        }
    }

    /// Everything the differential compares.
    struct Observed: Equatable {
        let phases: [String]
        let frames: [String]
        let audits: [String]
        let recordAudits: [String]
        let readings: [String]
        let refusals: [String]
        let saves: [String]
        let deletions: [[String]]
        let fetches: [[String]]
        let listWrites: [[String: Int]]
    }

    var observed: Observed {
        let typed = ApprovalWire.PromptField.self
        return Observed(
            phases: intake.prompts.map { "\($0.key.hex)=\($0.value.lifecycle.phase)" }.sorted(),
            frames: frames, audits: audits, recordAudits: recordLog.audits, readings: readings, refusals: refusals,
            saves: saves.compactMap { $0.recordsToSave?.first }.map { record in
                [record.recordID.recordName, record.encryptedValues[typed.toolName.rawValue] as? String ?? "",
                 record.encryptedValues[typed.inputPreview.rawValue] as? String ?? "",
                 "\(record[typed.createdAt.rawValue] as? Date ?? .distantPast)", "\(record[typed.expiresAt.rawValue] as? Date ?? .distantPast)"]
                    .joined(separator: "|")
            },
            deletions: deletionOperations.map { ($0.recordIDsToDelete ?? []).map(\.recordName) },
            fetches: database.fetched.map(DecisionFetchScript.decisionNames),
            listWrites: listWrites.all)
    }
}

/// How CloudKit answers one save or deletion in a vector.
enum DifferentialAnswer: CaseIterable, Sendable {
    case confirmed, refused, unconfirmed

    var steps: [ModifyOperationScript.Step] {
        switch self {
        case .confirmed: [.saved(0), .batchSucceeded]
        case .refused: [.saveFailed(0, ModifyOperationScript.ck(.quotaExceeded)), .batchSucceeded]
        case .unconfirmed: [.batchFailed(ModifyOperationScript.ck(.networkFailure, underlying: CloudKitMessageSenderTests.url(.timedOut)))]
        }
    }

    func deletionSteps(_ count: Int) -> [ModifyOperationScript.Step] {
        switch self {
        case .confirmed: (0..<count).map { .deleted($0) } + [.batchSucceeded]
        case .refused: [.deleteFailed(0, ModifyOperationScript.ck(.quotaExceeded))] + (1..<max(count, 1)).map { .deleted($0) } + [.batchSucceeded]
        case .unconfirmed: [.batchFailed(ModifyOperationScript.ck(.networkFailure, underlying: CloudKitMessageSenderTests.url(.timedOut)))]
        }
    }
}

/// How a decision round is answered in a vector.
enum DifferentialRoundAnswer: Sendable {
    case nothingYet, unreached, decided(ApprovalWire.Verdict)
}

/// One step of a vector.
enum DifferentialOp: Sendable {
    case receive(tool: String, preview: String, request: String, connection: Int)
    case answerSave(DifferentialAnswer)
    case answerDeletion(DifferentialAnswer)
    case deliver
    case poll(DifferentialRoundAnswer)
    case tick(Int)
    case close(Int)
    case kill
}

/// Stop remote control, the differential: with the stop answering
/// absent at once, the record store with the stop rule behaves as the store
/// before it — the same prompt phases, frames and effects in order, the same
/// audit codes and readings, the same records saved and deleted, the same
/// decision names asked for and the same remembered list — over the existing
/// intake vectors and seeded sequences of every event the wiring runs.
struct RemoteStopDifferentialTests {
    /// A prompt from the existing vectors: what the gate forwards, and what
    /// it keeps.
    static var prompts: [(tool: String, preview: String)] {
        ApprovalRecordRoutingTests.forwarded.map { ($0.tool, $0.relayed) } + ApprovalIntakeTests.keptLocal.map { ($0.tool, $0.preview) }
    }

    /// A relay request ID of the wire's grammar for `n`: five letters of
    /// its alphabet, `n` in base 25.
    static func requestID(_ n: Int) -> String {
        let alphabet = Array(ApprovalChannel.requestIDAlphabet)
        var value = n
        var letters: [Character] = []
        for _ in 0..<ApprovalChannel.requestIDLength {
            letters.append(alphabet[value % alphabet.count])
            value /= alphabet.count
        }
        return String(letters)
    }

    /// What one step changed: the prompts' phases, and what the step
    /// added — frames, audit codes, readings, refusals, records saved and
    /// deleted, decision names asked for, the remembered list's writes —
    /// each in order across steps and, within one step (where the intake
    /// walks several prompts in its own table's order), as the same
    /// multiset.
    struct StepChange: Equatable {
        let phases: [String]
        let added: [[String]]
    }

    static func change(_ now: DifferentialWorld.Observed, after previous: DifferentialWorld.Observed?) -> StepChange {
        func tail<T>(_ all: [T], _ earlier: [T]?) -> [T] { Array(all.dropFirst(earlier?.count ?? 0)) }
        let lists: [String] = tail(now.listWrites, previous?.listWrites).map { value in
            value.keys.sorted().map { "\($0)=\(value[$0] ?? 0)" }.joined(separator: ",")
        }
        let added: [[String]] = [
            tail(now.frames, previous?.frames), tail(now.audits, previous?.audits), tail(now.recordAudits, previous?.recordAudits),
            tail(now.readings, previous?.readings), tail(now.refusals, previous?.refusals), tail(now.saves, previous?.saves),
            tail(now.deletions, previous?.deletions).map { $0.joined(separator: ",") },
            tail(now.fetches, previous?.fetches).map { $0.joined(separator: ",") }, lists,
        ].map { $0.sorted() }
        return StepChange(phases: now.phases, added: added)
    }

    /// Runs `ops` through both worlds, comparing every step's change.
    static func compare(_ ops: [DifferentialOp], _ label: String) throws {
        let before = DifferentialWorld(before: true)
        let after = DifferentialWorld(before: false)
        try before.pair()
        try after.pair()
        var previousA: DifferentialWorld.Observed?
        var previousB: DifferentialWorld.Observed?
        for (index, op) in ops.enumerated() {
            try before.run(op)
            try after.run(op)
            let a = before.observed
            let b = after.observed
            let changeA = Self.change(a, after: previousA)
            let changeB = Self.change(b, after: previousB)
            #expect(changeA == changeB, "\(label), step \(index) (\(op))")
            if changeA != changeB { return }
            previousA = a
            previousB = b
        }
        #expect(after.database.stopReads.count == after.saves.count, "\(label): one stop read per forward, before its save")
        #expect(before.database.stopReads.isEmpty, "\(label): the store before the rule reads no stop")
    }

    /// The existing intake vectors: each prompt alone, through its whole
    /// life — confirmed and decided, refused, not confirmed, withdrawn,
    /// expired.
    @Test func theIntakeVectorsBehaveAsBefore() throws {
        for (n, prompt) in Self.prompts.enumerated() {
            let receive = DifferentialOp.receive(tool: prompt.tool, preview: prompt.preview, request: Self.requestID(n), connection: 1)
            try Self.compare([receive, .answerSave(.confirmed), .deliver, .poll(.nothingYet), .poll(.decided(.allow)),
                              .answerDeletion(.confirmed), .deliver, .tick(200), .deliver], "decided \(n)")
            try Self.compare([receive, .answerSave(.refused), .deliver, .poll(.nothingYet)], "refused \(n)")
            try Self.compare([receive, .answerSave(.unconfirmed), .deliver, .answerDeletion(.unconfirmed), .deliver, .tick(11),
                              .answerDeletion(.confirmed), .deliver], "unconfirmed \(n)")
            try Self.compare([receive, .close(1), .answerSave(.confirmed), .deliver, .answerDeletion(.confirmed), .deliver], "withdrawn \(n)")
            try Self.compare([receive, .answerSave(.confirmed), .deliver, .tick(ApprovalWire.promptTimeToLiveSeconds + 1),
                              .poll(.decided(.deny)), .answerDeletion(.refused), .deliver, .tick(31)], "expired \(n)")
            try Self.compare([receive, .kill, .answerSave(.confirmed), .deliver, .poll(.unreached)], "killed \(n)")
        }
    }

    /// Seeded sequences of every event the wiring runs, interleaved over
    /// several sessions.
    @Test func seededSequencesBehaveAsBefore() throws {
        let prompts = Self.prompts
        for seed in UInt64(1)...200 {
            var random = DecisionVerifierDifferentialTests.Seeded(state: seed)
            var ops: [DifferentialOp] = []
            for step in 0..<30 {
                switch random.next() % 12 {
                case 0, 1, 2:
                    let prompt = prompts[Int(random.next() % UInt64(prompts.count))]
                    ops.append(.receive(tool: prompt.tool, preview: prompt.preview, request: Self.requestID(Int(seed) * 100 + step),
                                        connection: 1 + Int(random.next() % 3)))
                case 3, 4: ops.append(.answerSave(DifferentialAnswer.allCases[Int(random.next() % 3)]))
                case 5: ops.append(.answerDeletion(DifferentialAnswer.allCases[Int(random.next() % 3)]))
                case 6, 7: ops.append(.deliver)
                case 8:
                    let answers: [DifferentialRoundAnswer] = [.nothingYet, .unreached, .decided(.allow), .decided(.deny)]
                    ops.append(.poll(answers[Int(random.next() % 4)]))
                case 9: ops.append(.tick([1, 11, 31, 91, 130][Int(random.next() % 5)]))
                case 10: ops.append(.close(1 + Int(random.next() % 3)))
                default: ops.append(random.next() % 4 == 0 ? .kill : .deliver)
                }
            }
            try Self.compare(ops + [.deliver, .poll(.nothingYet), .tick(2_000), .deliver], "seed \(seed)")
        }
    }
}
