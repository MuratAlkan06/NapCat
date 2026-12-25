// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import CryptoKit
@testable import NapCatWire
import Testing
@testable import NapCat

/// The reply records' seam, held as `HeldReplyDatabase` holds it, with one
/// word in a row's list of steps for each operation as it is submitted.
final class OfferFlowDatabase: ReplyRecordDatabase, @unchecked Sendable {
    let held = HeldReplyDatabase()
    private let steps: ApprovalsInbox<String>
    /// Run inside the submit of the next deletion.
    let onDeletion = ReplyOfferWorld.Inside<Void>()

    init(steps: ApprovalsInbox<String>) { self.steps = steps }

    func submit(_ operation: CKModifyRecordsOperation) {
        let type: String? = operation.recordsToSave?.first?.recordType
        steps.put(type == ReplyWire.RecordType.offer.rawValue ? "offer" : type == nil ? "deletion" : "status")
        held.submit(operation)
        if type == nil { onDeletion.pass(()) }
    }

    func submit(_ operation: CKFetchRecordsOperation) {
        steps.put("round")
        held.submit(operation)
    }
}

extension ReplyOfferFlow {
    /// A report handed over by a row itself, with the clocks as they read now.
    func reported(_ link: ReplyLinkID, _ episode: Int) { reported(link, episode, at: clock()) }

    /// A tail handed over by a row itself.
    func tailed(_ link: ReplyLinkID, _ episode: Int, label: String, tail: [UInt8]) {
        tailed(link, episode, nil, label: label, tail: tail)
    }

    /// Why no tail was asked for, told by a row itself.
    func tailed(_ link: ReplyLinkID, _ episode: Int, _ why: ReplyNoTail) { tailed(link, episode, why, label: "", tail: []) }
}

/// The offer flow over a real host on a socket under its own temporary root,
/// a paired slot in memory, the software enclave, a held database and clocks
/// the rows move: the three sinks, the names' store and the status desk are
/// joined to it as one queue's. Nothing here reaches a real folder, the
/// keychain, a preference, iCloud or a process.
final class ReplyOfferWorld: @unchecked Sendable {
    typealias Link = ReplyLinkWorld

    /// A step a row runs once, from inside a call.
    final class Inside<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var step: ((Value) -> Void)?

        func next(_ step: @escaping (Value) -> Void) { lock.withLock { self.step = step } }

        func pass(_ value: Value) {
            let held: ((Value) -> Void)? = lock.withLock {
                defer { step = nil }
                return step
            }
            held?(value)
        }
    }

    /// A value a row sets from one thread and the flow reads from another.
    final class Held<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var held: Value

        init(_ value: Value) { held = value }

        var value: Value {
            get { lock.withLock { held } }
            set { lock.withLock { held = newValue } }
        }
    }

    /// What the link claims in every row that names nothing else.
    static let label = "zzLabelMark"
    static let tail = "zzTailMark reply.slot.minted"
    /// A slot's life here: shorter than the cap, so a life taken from
    /// anywhere but the door shows.
    static let life = 420

    let queue = DispatchQueue(label: "reply-offer-flow-tests")
    let link: ReplyLinkWorld
    let time: ReplyFlowTime
    let pairing = MacSignerTests.World()
    /// The slot the host and the signer read, and the enclave it signs with:
    /// the world's own, or those of a pairing world joined to it.
    private let slot: (keys: PairedKeyStore, enclave: SoftwareMacEnclave)
    let database: OfferFlowDatabase
    let doors = ReplyOfferDoors()
    let names: ReplyRecordNames
    private(set) var flow: ReplyOfferFlow!
    private let hostClock: @Sendable () -> ReplyClockReading
    private let clock: @Sendable () -> ReplyClockReading
    private let key: DispatchSpecificKey<Bool>

    /// The steps that leave the flow, in order: "round", "minted", "kept",
    /// "offer", "status", "deletion".
    let steps = ApprovalsInbox<String>()
    let lines = ApprovalsInbox<ReplyOfferLine>()
    let deskLines = ApprovalsInbox<ReplyStatusLine>()
    let roundLines = ApprovalsInbox<ReplyRoundLine>()
    let refusals = ApprovalsInbox<(MacSignerRefusal, Bool)>()
    let minted = ApprovalsInbox<ReplySlotID>()
    let kept = ApprovalsInbox<[String]>()
    /// What the names' store told as it let a slot go.
    let stillKept = ApprovalsInbox<Int>()
    /// Held to the row's end: a session let go of closes its link.
    let sessions = ApprovalsInbox<ReplyLinkSession>()
    /// How often what a stop record there runs was run.
    let founds = ApprovalsInbox<Void>()
    /// The rounds a row answered, and the slots whose offer's save it
    /// answered as saved.
    let answered = ApprovalsInbox<Void>()
    let saved = ApprovalsInbox<ReplySlotID>()
    /// The stopped fact.
    let stopped = Held(false)
    /// How far the suspending clock is behind: the time asleep.
    private let slept = Held(Duration.zero)
    /// How far the flow's own wall clock is ahead of the host's.
    let ahead = Held(0)
    /// While set, the host's sinks hand nothing to the flow.
    let isDeaf = Held(false)
    /// Run once from inside: a signature; the door's turn, as the slot is
    /// minted; the names' keeping; the next read of the stopped fact.
    let onSign = Inside<Void>()
    let onMint = Inside<ReplySlotID>()
    let onKeep = Inside<Void>()
    let onFact = Inside<Void>()
    /// Run once as the host next reads its clock, in the turn that does.
    let onClock = Inside<Void>()

    /// `remembered`: the stored value the names' store is built over.
    init(paired: Bool = true, starts: Bool = true, remembered: Any? = nil,
         slot: (keys: PairedKeyStore, enclave: SoftwareMacEnclave)? = nil) throws {
        link = try ReplyLinkWorld(start: false)
        self.slot = slot ?? (pairing.keys, pairing.enclave)
        let (queue, steps) = (queue, steps)
        let time = ReplyFlowTime(queue: queue)
        self.time = time
        let database = OfferFlowDatabase(steps: steps)
        self.database = database
        key = DispatchSpecificKey<Bool>()
        queue.setSpecific(key: key, value: true)
        if paired {
            let phone: PairedPhone = try #require(PairedPhone(publicKey: Array(ReplyFixtures.phone.publicKey.x963Representation),
                                                              macKey: PairingV2Fixture.macKey, pairedAt: MacSignerTests.pairedAt))
            #expect(pairing.keys.commit(phone, block: PairingV2Fixture.macBlock, selfTest: PairingV2Fixture.selfTest))
        }
        let (slept, ahead, onKeep, kept, stillKept) = (slept, ahead, onKeep, kept, stillKept)
        let hostClock: @Sendable () -> ReplyClockReading = {
            let now = time.reading
            return ReplyClockReading(wall: now.wall, continuous: now.continuous, suspending: now.suspending.advanced(by: .zero - slept.value))
        }
        let clock: @Sendable () -> ReplyClockReading = {
            let now = hostClock()
            return ReplyClockReading(wall: now.wall + ahead.value, continuous: now.continuous, suspending: now.suspending)
        }
        self.hostClock = hostClock
        self.clock = clock
        names = ReplyRecordNames(stored: remembered, database: database, queue: queue, clock: clock, after: { time.after($0, $1) }, keep: {
            kept.put($0)
            steps.put("kept")
            onKeep.pass(())
        }, stillKept: { stillKept.put($0) })
        if starts { precondition(makeHost(halted: { _ in }).start(), "the scratch host must listen") }
    }

    /// The writer, the signer, the desk, the rounds, the flow and the host,
    /// in that order, over the world's one database, names' store and queue, with
    /// the app's own three sinks, its own class of refusals and its own
    /// reading of the flow's codes. `stop`: the stopped fact and what a stop
    /// record there runs, the world's own when nil. `unpaired`: what a
    /// refusal of that class runs. `offered`: what hears of an offer, and of
    /// a refusal that is not of that class where it counts.
    func makeHost(stop: (isStopped: @Sendable () -> Bool, isThere: @Sendable () -> Void)? = nil, unpaired: @escaping @Sendable () -> Void = {},
                  offered: @escaping @Sendable (RepliesOfferReport) -> Void = { _ in },
                  halted: @escaping @Sendable (ReplyLinkHost.Halt) -> Void) -> ReplyLinkHost {
        let (queue, link, slot, doors, steps, time, key) = (queue, link, slot, doors, steps, time, key)
        let (stopped, isDeaf, onSign, onMint, onFact, onClock) = (stopped, isDeaf, onSign, onMint, onFact, onClock)
        let hostClock: @Sendable () -> ReplyClockReading = { [hostClock] in
            onClock.pass(())
            return hostClock()
        }
        let (lines, deskLines, roundLines, refusals, minted, founds) = (lines, deskLines, roundLines, refusals, minted, founds)
        let after: ReplyFlowTimer.After = { time.after($0, $1) }
        let refused: @Sendable (MacSignerRefusal) -> Void = {
            refusals.put(($0, DispatchQueue.getSpecific(key: key) == true))
            if RepliesController.saysUnpaired($0) { unpaired() } else if let report = RepliesController.refusalReport($0) { offered(report) }
        }
        let writer = ReplyRecordWriter(database: database)
        let signer = MacSigner(keys: slot.keys, enclave: InterruptedMacEnclave(inner: slot.enclave) { onSign.pass(()) }, audit: { _ in })
        let desk = ReplyStatusDesk(signer: signer, writer: writer, queue: queue, clock: clock, after: after,
                                   noStatusCount: { doors.noStatusCount }, refused: refused, audit: { deskLines.put($1) })
        let isStopped: @Sendable () -> Bool = {
            onFact.pass(())
            return stop?.isStopped() ?? stopped.value
        }
        let rounds = ReplyRounds(doors: doors, names: names, queue: queue, clock: clock, isStopped: isStopped, audit: { roundLines.put($0) })
        let flow = ReplyOfferFlow(doors: doors, database: database, names: names, signer: signer, writer: writer, desk: desk, rounds: rounds,
                                  queue: queue, clock: clock, after: after, isStopped: isStopped,
                                  stopIsThere: {
                                      founds.put(())
                                      if let stop { stop.isThere() } else { stopped.value = true }
                                  },
                                  refused: refused, audit: {
                                      lines.put($0)
                                      if let report = RepliesController.offerReport($0) { offered(report) }
                                  })
        self.flow = flow
        let (idles, tails, noTails, statuses, halts, audits) = (link.idles, link.tails, link.noTails, link.statuses, link.halts, link.audits)
        let idle = RepliesController.idleSink(flow, on: queue)
        let tail = RepliesController.tailSink(flow, on: queue)
        let status = RepliesController.statusSink(flow, on: queue)
        // Each hand-over comes before the row is told of it.
        let host = ReplyLinkHost(
            socketPath: link.socketPath, keys: slot.keys, lifetime: { Self.life },
            idle: { id, episode in
                if !isDeaf.value { idle(id, episode) }
                idles.put(id, episode)
            },
            tail: { id, episode, why, label, text in
                tail(id, episode, why, label, text)
                Link.sort(Link.Tail(link: id, episode: episode, label: label, text: text), why, tails, noTails)
            },
            status: { slot, code, reply in
                status(slot, code, reply)
                statuses.put(Link.Status(slot: slot, code: code, reply: reply))
            },
            halted: { halt in
                halted(halt)
                halts.put(halt)
            },
            audit: { line in
                if case .table(.minted(let slot)) = line {
                    steps.put("minted")
                    onMint.pass(slot)
                    minted.put(slot)
                }
                audits.put(line.code)
            },
            now: hostClock, limits: Link.slow)
        host.queue.setSpecific(key: Link.hostKey, value: true)
        link.host = host
        doors.host = host
        return host
    }

    var host: ReplyLinkHost { link.started }

    // MARK: Steps

    /// Waits until both queues have run everything handed to them so far,
    /// and what that led to.
    func settle() {
        for _ in 0..<5 {
            link.settle()
            queue.sync {}
        }
    }

    func on(_ step: (ReplyOfferFlow) -> Void) {
        queue.sync { step(flow) }
        settle()
    }

    func advance(_ wait: Duration) {
        time.advance(wait)
        settle()
    }

    /// The Mac slept: the clocks but one ran on, and no pass was run.
    func sleep(_ wait: Duration) {
        time.sleep(wait)
        slept.value += wait
    }

    /// A stop asked at the Mac, from the row's own thread.
    func stop(_ cause: ReplyKillCause) {
        host.kill(cause)
        settle()
    }

    /// An idle report of an admitted session: the host's handle for it.
    @discardableResult
    func report(_ session: ReplyLinkSession) throws -> ReplyLinkID {
        #expect(session.say(.turnEnd(session: Link.claim(session.claim))))
        let id = try #require(link.idles.next())
        settle()
        return id
    }

    /// A session admitted and reported idle.
    func joined(_ claim: String = Link.claimText, label: String = ReplyOfferWorld.label) throws -> (ReplyLinkSession, ReplyLinkID) {
        let session = try link.admitted(claim, label: label)
        sessions.put(session)
        return (session, try report(session))
    }

    /// CloudKit's part on the `index`th round, the last when nil: the stop's
    /// answer, then each reply asked for beside it, its record in `found`,
    /// its error in `errors` or no record by its ID, then the batch's.
    func answerRound(_ stop: DecisionFetchScript.StopAnswer = .absent, _ index: Int? = nil, found: [ReplySlotID: CKRecord] = [:],
                     errors: [ReplySlotID: NSError] = [:], batch: DecisionFetchScript.Step = .batchSucceeded) {
        let rounds = database.held.fetched
        guard let round = index.map({ rounds[$0] }) ?? rounds.last else { Issue.record("no round is out"); return }
        let records: [String: CKRecord] = Dictionary(uniqueKeysWithValues: found.map { ($0.key.hex + "-reply", $0.value) })
        let failed: [String: NSError] = Dictionary(uniqueKeysWithValues: errors.map { ($0.key.hex + "-reply", $0.value) })
        let replies: [DecisionFetchScript.Step] = (round.recordIDs ?? []).enumerated().dropFirst().map { index, id in
            records[id.recordName].map { .record(index, $0) } ?? .failed(index, failed[id.recordName] ?? DecisionFetchScript.ck(.unknownItem))
        }
        answered.put(())
        DecisionFetchScript(replies + [batch], stop: stop).run(on: round)
        settle()
    }

    /// Whether a round has begun and the row has not answered it.
    var isRoundOut: Bool { rounds > answered.all.count }

    /// A session's tail, taken by the host.
    func sendTail(_ session: ReplyLinkSession, _ text: String = ReplyOfferWorld.tail) throws {
        #expect(session.say(Link.tail(Array(text.utf8))))
        _ = try #require(link.tails.next())
        settle()
    }

    /// A session that reported idle, up to the save of its offer.
    func offered(_ claim: String = Link.claimText, label: String = ReplyOfferWorld.label,
                 tail: String = ReplyOfferWorld.tail) throws -> (ReplyLinkSession, ReplyLinkID, ReplySlotID) {
        let (session, id) = try joined(claim, label: label)
        return (session, id, try offer(session, tail: tail))
    }

    /// An idle session's round answered and its tail sent: the slot minted.
    func offer(_ session: ReplyLinkSession, tail: String = ReplyOfferWorld.tail) throws -> ReplySlotID {
        answerRound()
        try sendTail(session, tail)
        return try #require(minted.next(), "a slot is minted")
    }

    /// An offer saved and published.
    func published(_ claim: String = Link.claimText) throws -> (ReplyLinkSession, ReplyLinkID, ReplySlotID) {
        let made = try offered(claim)
        answerSave(.saved, offers.count - 1)
        #expect(lines.all.last == .published)
        return made
    }

    /// One more offer saved and published, by a round of its own, begun
    /// 2.5 s after the last one: a round that is out finds the stop absent
    /// first, and no reply.
    func alsoPublished(_ claim: String) throws -> (ReplyLinkSession, ReplyLinkID, ReplySlotID) {
        if isRoundOut { answerRound() }
        let (session, id) = try joined(claim)
        if !isRoundOut { advance(.milliseconds(2_500)) }
        let slot = try offer(session)
        answerSave(.saved, offers.count - 1)
        #expect(lines.all.last == .published)
        return (session, id, slot)
    }

    /// CloudKit's part on the `index`th offer's save.
    func answerSave(_ save: ReplyRecordSave, _ index: Int = 0) {
        let saves = database.held.submitted.filter { $0.recordsToSave?.first?.recordType == ReplyWire.RecordType.offer.rawValue }
        guard saves.indices.contains(index) else { Issue.record("no save \(index) is out"); return }
        if save == .saved, let slot = (saves[index].recordsToSave?.first?.recordID.recordName).flatMap(ReplySlotID.init(hex:)) { saved.put(slot) }
        let ck: (CKError.Code) -> NSError = { ModifyOperationScript.ck($0) }
        let steps: [ModifyOperationScript.Step] = switch save {
        case .saved: [.saved(0), .batchSucceeded]
        case .unconfirmed: [.batchFailed(ck(.operationCancelled))]
        case .failed: [.batchFailed(ck(.notAuthenticated))]
        case .taken: [.saveFailed(0, ck(.serverRecordChanged)), .batchFailed(ck(.partialFailure))]
        }
        ModifyOperationScript(steps).run(on: saves[index])
        settle()
    }

    /// CloudKit's part on the last deletion submitted: every name deleted.
    func confirmLastDeletion() {
        guard let last = database.held.submitted.last(where: { $0.recordIDsToDelete?.isEmpty == false }) else { return }
        ModifyOperationScript((last.recordIDsToDelete ?? []).indices.map { .deleted($0) } + [.batchSucceeded]).run(on: last)
        settle()
    }

    /// CloudKit's part on the last deletion submitted: not confirmed.
    func failLastDeletion() {
        guard let last = database.held.submitted.last(where: { $0.recordIDsToDelete?.isEmpty == false }) else { return }
        ModifyOperationScript([.batchFailed(ModifyOperationScript.ck(.networkFailure))]).run(on: last)
        settle()
    }

    // MARK: What came of it

    private func records(_ type: ReplyWire.RecordType) -> [CKRecord] {
        database.held.submitted.compactMap { $0.recordsToSave?.first }.filter { $0.recordType == type.rawValue }
    }

    var offers: [CKRecord] { records(.offer) }
    var statuses: [CKRecord] { records(.status) }
    /// The record names of each deletion submitted, in order.
    var deletions: [[String]] {
        database.held.submitted.map { ($0.recordIDsToDelete ?? []).map(\.recordName) }.filter { !$0.isEmpty }
    }
    var rounds: Int { database.held.fetched.count }
    /// The record names each round asked for, in order.
    var asked: [[String]] { database.held.fetched.map { ($0.recordIDs ?? []).map(\.recordName) } }
    var signatures: Int { slot.enclave.signCount }
    /// How often the mint door was called: each call is one line.
    var doorCalls: Int { link.audits.all.filter { $0.hasPrefix("reply.mint.") || $0.hasSuffix(" reply.slot.minted") }.count }
    /// The host's lines that a slot of the table ended.
    var ends: [String] { link.audits.all.filter { $0.contains(" reply.slot.ended.") } }
    var publishedSlots: [ReplySlotID] { queue.sync { flow.published } }

    static func text(_ record: CKRecord, _ field: ReplyWire.OfferField) -> [UInt8]? {
        let value: Data? = record.encryptedValues[field.rawValue]
        return value.map { Array($0) }
    }

    /// The door was never called; nothing was minted, signed, remembered or
    /// submitted; and one closed code says why.
    func expectNothingOffered(_ line: ReplyOfferLine, _ note: String) {
        #expect(doorCalls == 0 && minted.all.isEmpty, "\(note): \(link.audits.all)")
        expectNothingWritten([line], note)
    }

    /// Nothing was signed, remembered or submitted, now or an hour later.
    func expectNothingWritten(_ codes: [ReplyOfferLine], _ note: String) {
        let calls = doorCalls
        let asked = rounds
        advance(.seconds(3_600))
        #expect(doorCalls == calls && rounds == asked, "\(note): tried again")
        #expect(signatures == 0 && kept.all.isEmpty, "\(note)")
        #expect(database.held.submitted.isEmpty, "\(note)")
        #expect(lines.all == codes, "\(note): \(lines.all)")
        expectNoClaim(note)
    }

    /// How many reports the flow keeps, between two tries or in one.
    var reportsKept: Int {
        queue.sync { Mirror(reflecting: flow!).children.first { $0.label == "attempts" }.map { Mirror(reflecting: $0.value).children.count } ?? -1 }
    }

    /// Whether a try waits for a tail.
    var waitsForATail: Bool {
        queue.sync { Mirror(reflecting: flow!).children.first { $0.label == "attempts" }.map { String(reflecting: $0.value).contains("forTail") } ?? false }
    }

    /// A stop record that was not read.
    static let unread: DecisionFetchScript.StopAnswer = .failed(ModifyOperationScript.ck(.networkFailure))

    /// The report's next try, 30 s after `codes` were told and no sooner: the
    /// stop is read again, and an offer of its own is made and published.
    @discardableResult
    func expectAnotherTry(_ codes: [ReplyOfferLine], _ session: ReplyLinkSession, _ note: String) throws -> ReplySlotID {
        let (asked, calls, made) = (rounds, doorCalls, offers.count)
        #expect(lines.all == codes && reportsKept == 1, "\(note): \(lines.all)")
        advance(.milliseconds(29_999))
        #expect(rounds == asked && doorCalls == calls, "\(note): sooner")
        advance(.milliseconds(1))
        #expect(rounds == asked + 1, "\(note): the stop is read again")
        answerRound()
        try sendTail(session)
        #expect(doorCalls == calls + 1 && offers.count == made + 1, "\(note): \(link.audits.all.suffix(4))")
        answerSave(.saved, made)
        let all: [ReplyOfferLine] = codes + [.published]
        #expect(lines.all == all && reportsKept == 0, "\(note): \(lines.all)")
        expectNoClaim(note)
        return try #require(minted.all.last)
    }

    /// No try follows in an hour: no read of the stop, no line and no slot,
    /// and the flow keeps no report.
    func expectNoTry(_ note: String) {
        #expect(reportsKept == 0, "\(note): a report is kept")
        let (asked, told, made) = (rounds, lines.all, minted.all.count)
        advance(.seconds(3_600))
        #expect(rounds == asked && lines.all == told && minted.all.count == made, "\(note): \(lines.all)")
        expectNoClaim(note)
    }

    /// No label and no byte of a tail in a line, a record name, a stored
    /// value or a file.
    func expectNoClaim(_ note: String) {
        let told: [String] = link.audits.all + lines.all.map(\.code) + deskLines.all.map(\.code) + roundLines.all.map(\.code)
        let recordNames: [String] = database.held.submitted.flatMap { operation in
            (operation.recordsToSave ?? []).map(\.recordID.recordName) + (operation.recordIDsToDelete ?? []).map(\.recordName)
        }
        for text in told + recordNames + kept.all.flatMap({ $0 }) + link.folderEntries {
            #expect(!text.contains("zz"), "\(note): \(text)")
        }
        #expect(link.folderEntries.allSatisfy { $0 == "link.sock" || $0 == RepliesArmedFile.name }, "\(note): \(link.folderEntries)")
    }
}

/// F4 replies: the offer flow (#388), over a real host and the parts it is
/// joined to: each condition of a mint, what comes between the mint and the
/// signature, one value from the gate to the record, each refusal and each
/// save's outcome, a stop asked at each step, the round's rhythm, the two
/// waits across a sleep, and that one try leads to at most one offer.
// AMENDED (#429, deliberate): an end for a passing reason is followed by the
// report's next try (was: one report led to at most one offer).
@Suite struct ReplyOfferFlowTests {
    typealias World = ReplyOfferWorld
    typealias Link = ReplyLinkWorld
    typealias Names = ReplyRecordNamesTests
    typealias Fixtures = ReplyFixtures

    // MARK: Before the door

    enum Missing: String, CaseIterable {
        case stopThere, stopUnread, roundBefore, noTail, tailLate, tailOfAnotherReport, nothingShown, stopInForce

        /// Whether the report's next try follows.
        var isPassing: Bool {
            switch self {
            case .stopUnread, .roundBefore, .noTail, .tailLate, .tailOfAnotherReport: true
            case .stopThere, .nothingShown, .stopInForce: false
            }
        }
    }

    /// Each condition of a mint, missing by itself: the door is not called,
    /// nothing is minted, signed, remembered or submitted, and one closed
    /// code says why. Then nothing follows, or, for a stop not read and a tail
    /// not in time, the report's next try.
    // AMENDED (#429, deliberate): the next try (was: nothing after any).
    @Test(arguments: Missing.allCases)
    func eachMissingConditionEndsTheReportBeforeTheDoor(_ missing: Missing) throws {
        let world = try World()
        let (session, id) = try world.joined()
        #expect(world.rounds == 1 && world.doorCalls == 0)
        var line = ReplyOfferLine.noTail
        switch missing {
        case .stopThere:
            line = .stopThere
            world.answerRound(.stopped)
            #expect(world.founds.all.count == 1)
        case .stopUnread:
            line = .stopUnread
            world.answerRound(.failed(ModifyOperationScript.ck(.networkFailure)))
            #expect(world.founds.all.isEmpty)
        case .roundBefore:
            // The first report's own round serves the second report nothing.
            line = .stopUnread
            #expect(session.say(.busy))
            world.advance(.seconds(1))
            try world.report(session)
            world.answerRound(.absent)
            #expect(session.lines.all.isEmpty && world.rounds == 1, "no tail is asked for on the earlier round")
            world.advance(.seconds(2))
            #expect(world.rounds == 2)
            world.answerRound(.silent)
        case .noTail:
            world.answerRound()
            #expect(session.lines.next() == Link.tailRequest)
            world.advance(.milliseconds(1_999))
            #expect(world.lines.all.isEmpty, "1.999 s after the request")
            world.advance(.milliseconds(1))
        case .tailLate:
            world.answerRound()
            world.time.sleep(.seconds(2))
            try world.sendTail(session)
        case .tailOfAnotherReport:
            world.answerRound()
            world.on { $0.tailed(id, 2, label: World.label, tail: Array(World.tail.utf8)) }
            #expect(world.lines.all.isEmpty, "handed on for a report that is not this attempt's")
            world.advance(.seconds(2))
        case .nothingShown:
            line = .nothingShown
            world.answerRound()
            world.on { $0.offer(on: id, showing: nil) }
        case .stopInForce:
            line = .stopInForce
            world.answerRound()
            world.stopped.value = true
            try world.sendTail(session)
        }
        guard missing.isPassing else { return world.expectNothingOffered(line, missing.rawValue) }
        #expect(world.doorCalls == 0 && world.signatures == 0, "\(missing)")
        #expect(world.kept.all.isEmpty && world.database.held.submitted.isEmpty, "\(missing)")
        // The tail asked for comes, too late for the try that asked for it.
        if missing == .noTail || missing == .tailOfAnotherReport { try world.sendTail(session) }
        let codes: [ReplyOfferLine] = missing == .roundBefore ? [.replaced, line] : [line]
        try world.expectAnotherTry(codes, session, missing.rawValue)
    }

    enum NotAsked: String, CaseIterable { case notIdle, noLink, notRunning, noHello }

    /// A request for the tail that the host refuses because the report no
    /// longer stands, its link is gone or had no `hello`, or the host does not
    /// run ends the report at once, before the tail's time is over, with one
    /// closed code: the door is not called, the stop is not read again, and
    /// nothing follows in an hour.
    @Test(arguments: NotAsked.allCases)
    func aRequestTheHostRefusesEndsTheReportAtOnce(_ why: NotAsked) throws {
        let world = try World()
        switch why {
        case .notIdle:
            let (session, _) = try world.joined()
            #expect(session.say(.busy))
            #expect(session.say(.notReady(slot: Link.slot(Fixtures.otherSlotID))))
            #expect(world.link.audits.next(where: { $0 == "reply.slot.ignored.noSlot" }) != nil, "the frame was handled")
        case .noLink:
            let (session, _) = try world.joined()
            session.line("not a frame")
            #expect(session.closed())
        case .notRunning:
            // The stop is counted before the flow takes the report in.
            let session = try world.link.admitted()
            world.queue.suspend()
            #expect(session.say(.turnEnd(session: Link.claim(session.claim))))
            let isIn = world.link.idles.next()
            world.host.kill(.repliesOff)
            world.queue.resume()
            #expect(isIn != nil)
        case .noHello:
            // A link the host holds and that said nothing yet; its report is
            // handed over by the row itself.
            world.isDeaf.value = true
            let (_, id) = try world.joined()
            world.isDeaf.value = false
            let calls = world.link.readerCalls.count
            let quiet = world.link.session()
            #expect(quiet.connection != nil)
            world.sessions.put(quiet)
            for _ in 0..<600 where world.link.readerCalls.count == calls { Thread.sleep(forTimeInterval: 0.05) }
            world.settle()
            world.on { $0.reported(ReplyLinkID(value: id.value + 1), 0) }
        }
        world.settle()
        #expect(world.lines.all.isEmpty && world.rounds == 1)
        world.answerRound()
        #expect(world.lines.all == [.notAsked], "at once: \(world.lines.all)")
        #expect(world.link.audits.all.last == "reply.tail.door." + why.rawValue, "\(world.link.audits.all.suffix(3))")
        let told: ReplyNoTail = why == .notIdle ? .movedOn : .linkGone
        #expect(world.link.noTails.all.map(\.why) == [told], "\(world.link.noTails.all)")
        world.expectNothingOffered(.notAsked, why.rawValue)
        #expect(world.rounds == 1 && world.time.waiting == 0, "\(why)")
    }

    static let everyNoTail: [ReplyNoTail] = [.movedOn, .linkGone, .requestOut]

    /// What the host tells of a request it did not write changes nothing for
    /// another episode, for an older report, or with no report there; and a
    /// tail no report waits for is dropped.
    @Test func whatIsToldForAnotherReportChangesNothing() throws {
        let world = try World()
        let nobody = ReplyLinkID(value: 7)
        func tell(_ link: ReplyLinkID, _ episode: Int, _ note: String) {
            for why in Self.everyNoTail { world.on { $0.tailed(link, episode, why) } }
            world.on { $0.tailed(link, episode, label: World.label, tail: Array(World.tail.utf8)) }
            #expect(world.lines.all.allSatisfy { $0 == .replaced } && world.doorCalls == 0, "\(note): \(world.lines.all)")
        }
        tell(nobody, 1, "no report")
        let (session, id) = try world.joined()
        world.answerRound()
        #expect(session.lines.next() == Link.tailRequest)
        tell(nobody, 1, "another link")
        for episode in [0, 2] { tell(id, episode, "another episode") }
        // A newer report: the older one's request is answered first.
        #expect(session.say(.busy))
        try world.report(session)
        #expect(session.say(Link.tail(Array(World.tail.utf8))))
        #expect(world.link.audits.next(where: { $0 == "reply.tail.dropped" }) != nil)
        world.advance(.milliseconds(2_500))
        world.answerRound()
        #expect(session.lines.next() == Link.tailRequest)
        tell(id, 1, "the older report")
        try world.sendTail(session)
        #expect(world.minted.next() != nil && world.doorCalls == 1)
        world.answerSave(.saved)
        #expect(world.lines.all == [.replaced, .published], "\(world.lines.all)")
        for why in Self.everyNoTail { world.on { $0.tailed(id, 2, why) } }
        #expect(world.lines.all == [.replaced, .published] && world.publishedSlots.count == 1, "a report with its offer published")
        world.expectNoClaim("told for another")
    }

    enum Refusal: String, CaseIterable {
        case notRunning, noLink, notIdle, linkHasSlot, tableFull, linkHourly, hourly
    }

    /// The door's nil, and each refusal of the table a report can meet: one
    /// closed code, and nothing is signed, remembered or submitted. After a
    /// refusal of the table that has passed 30 s later, the report's next try
    /// is published; after the door's nil nothing follows.
    // AMENDED (#429, deliberate): the next try (was: nothing after any). The
    // hour's mints are used up just under an hour before the report.
    @Test(arguments: Refusal.allCases)
    func aDoorThatMintsNothingEndsTheReport(_ refusal: Refusal) throws {
        let world = try World()
        /// Mints by the test itself on `session`, and ends each slot.
        func useUp(_ count: Int, _ claim: String) throws -> ReplyLinkSession {
            world.isDeaf.value = true
            let session = try world.link.admitted(claim)
            for _ in 0..<count {
                let id = try world.report(session)
                _ = try #require(world.link.door(id))
                #expect(session.say(.busy))
                _ = try #require(world.link.statuses.next())
                world.time.sleep(.seconds(30))
            }
            world.isDeaf.value = false
            return session
        }
        var open: ReplySlotID?
        var others: [ReplyLinkSession] = []
        let session: ReplyLinkSession
        var code = "reply.mint.refused." + refusal.rawValue
        switch refusal {
        case .notRunning, .noLink, .notIdle:
            code = "reply.mint.door." + refusal.rawValue
            session = try world.joined().0
        case .linkHasSlot:
            world.isDeaf.value = true
            session = try world.link.admitted()
            open = try world.link.mint(try world.report(session))
            world.isDeaf.value = false
            try world.report(session)
        case .tableFull:
            world.isDeaf.value = true
            for index in 0..<ReplySlotTable.maxSlots {
                others.append(try world.link.admitted("zz-claim-\(index)"))
                _ = try #require(world.link.door(try world.report(others[index])))
            }
            world.isDeaf.value = false
            session = try world.joined().0
        case .linkHourly:
            session = try useUp(ReplySlotTable.linkMintsPerHour, "zz-claim-one")
            world.time.sleep(.seconds(3_585 - 30 * ReplySlotTable.linkMintsPerHour))
            try world.report(session)
        case .hourly:
            for index in 0..<3 { _ = try useUp(20, "zz-claim-\(index)") }
            world.time.sleep(.seconds(3_585 - 30 * 60))
            session = try world.joined().0
        }
        world.answerRound()
        // From inside the last read before the door: the row's own change.
        world.onFact.next { _ in
            switch refusal {
            case .notRunning: world.host.kill(.quit)
            case .noLink:
                session.line("not a frame")
                _ = world.link.audits.next(where: { $0.hasPrefix("reply.link.refused.") })
                world.link.settle()
            case .notIdle:
                #expect(session.say(.turnEnd(session: Link.claim(session.claim))))
                _ = world.link.idles.next()
            default: break
            }
        }
        let calls = world.doorCalls
        try world.sendTail(session)
        #expect(world.link.audits.all.contains(code), "\(refusal): \(world.link.audits.all.suffix(4))")
        #expect(world.doorCalls == calls + 1, "\(refusal)")
        #expect(world.lines.all.first == .notMinted && world.signatures == 0, "\(refusal): \(world.lines.all)")
        #expect(world.kept.all.isEmpty && world.offers.isEmpty, "\(refusal)")
        switch refusal {
        // The report that ended the older one's standing goes on by itself.
        case .notIdle: return
        case .notRunning, .noLink: return world.expectNoTry(refusal.rawValue)
        case .linkHasSlot: world.host.offerEnded(try #require(open), .notSaved)
        case .tableFull: #expect(others[0].say(.busy) && world.link.statuses.next() != nil)
        case .linkHourly, .hourly: break
        }
        world.settle()
        try world.expectAnotherTry([.notMinted], session, refusal.rawValue)
    }

    // MARK: Between the door and the signature

    enum Between: String, CaseIterable { case stopInForce, overtaken, endedFirst }

    /// What comes after the slot was minted and before the flow's next turn
    /// (the stopped fact, a stop asked at the Mac, the slot's own end)
    /// stops the offer there: nothing is signed, remembered or submitted,
    /// and the slot's status is not written.
    @Test(arguments: Between.allCases)
    func whatComesBetweenTheMintAndTheNextTurnStopsTheOffer(_ between: Between) throws {
        let world = try World()
        let (session, _) = try world.joined()
        world.answerRound()
        var asked: Link.AskedStop?
        world.onMint.next { slot in
            switch between {
            case .stopInForce: world.stopped.value = true
            case .overtaken:
                asked = world.link.askStop(.repliesOff)
                #expect(asked?.counted.next(within: Link.threadSeconds) != nil)
            case .endedFirst: world.queue.async { world.flow.ended(slot, .answeredAtMac, reply: []) }
            }
        }
        try world.sendTail(session)
        let slot = try #require(world.minted.next())
        if let asked { #expect(world.link.returns(asked)) }
        world.settle()
        let line: ReplyOfferLine = switch between {
        case .stopInForce: .stopInForce
        case .overtaken: .overtaken
        case .endedFirst: .endedFirst
        }
        #expect(world.lines.all == [line] && world.pairing.enclave.restoreCount == 0, "\(world.lines.all)")
        // The stop that set the fact ends the slot in its own step.
        world.stop(.remoteStop)
        #expect(world.ends.count == 1 && world.ends[0].contains(slot.hex), "\(world.ends)")
        #expect(world.deskLines.all == [.noOffer], "\(world.deskLines.all)")
        world.expectNothingWritten([line], between.rawValue)
    }

    /// The gate's one value is the slot's digest, what the Mac signed and
    /// what the record carries, byte for byte; the two times are the door's
    /// answer, whatever the flow's own clock reads since; the kind is idle.
    @Test func oneValueGoesFromTheGateToTheRecord() throws {
        let world = try World()
        world.ahead.value = 7
        world.advance(.seconds(90))
        let wall = world.time.reading.wall
        let text = "The build is done.\nAll 12 tests pass \u{2014} ready."
        let (session, _, slot) = try world.offered(label: "Project one", tail: text)
        let shown = try #require(ReplyOfferContext.shown(label: Array("Project one".utf8), tail: Array(text.utf8)))
        let record = try #require(world.offers.first)
        #expect(world.offers.count == 1 && record.recordID.recordName == slot.hex)
        #expect(World.text(record, .label) == shown.label && World.text(record, .context) == Array(text.utf8))
        #expect(CloudKitReplyRecords.isWhole(record, .offer))
        let minted = try #require(record[ReplyWire.OfferField.minted.rawValue] as? Date)
        let expires = try #require(record[ReplyWire.OfferField.expires.rawValue] as? Date)
        #expect(minted == Date(timeIntervalSince1970: TimeInterval(wall)), "the door's own reading")
        #expect(expires.timeIntervalSince(minted) == TimeInterval(World.life) && World.life <= ReplyWire.offerLifetimeCapSeconds)
        #expect(record[ReplyWire.OfferField.kind.rawValue] as? String == ReplyWire.OfferKind.idle.token)
        let pairing: [UInt8] = Fixtures.pairingDigest(phone: Array(Fixtures.phone.publicKey.x963Representation), mac: PairingV2Fixture.macKey)
        let message = try #require(ReplySigning.offerMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing, slot: slot.bytes, kind: .idle,
                                                             minted: wall, expires: wall + World.life, shown: shown.digest))
        #expect(ReplyOfferSigningTests.macSigned(message, try #require(World.text(record, .signature))), "signed over the gate's digest")
        // The slot holds that digest: a reply to exactly this offer is taken.
        world.host.receive(try Fixtures.signed(slot: slot, shown: shown.digest))
        #expect(session.lines.next(where: { $0.contains(#""frame":"prepare""#) }) != nil)
    }

    // MARK: Refused signatures

    /// Has the world's next offer refused with `refusal`: `.noPairing` in a
    /// world whose slot holds none.
    static func refuse(_ refusal: MacSignerRefusal, in world: World) {
        let pairing = world.pairing
        switch refusal {
        case .noPairing: break
        case .unreadable: pairing.items.setReadAnswer(.failed(status: -25308))
        case .unpairOutstanding:
            pairing.items.setFailDeletes(true)
            #expect(!pairing.keys.unpair())
        case .notLive: pairing.markerMedium.replaceValue(nil)
        case .messageRefused:
            // Times no door answers, in the place of the door's own turn.
            world.onMint.next { slot in
                world.queue.async {
                    guard let shown = ReplyOfferContext.shown(label: [], tail: []) else { return }
                    world.flow.signInTurn(slot, minted: 1_800_000_000, expires: 1_800_000_601, shown)
                }
            }
        case .restoreRefused: pairing.enclave.setRestoreFails(true)
        case .keyMismatch: pairing.enclave.setRestoresAs(.init())
        case .signatureRefused: pairing.enclave.setSignFails(true)
        }
    }

    /// Each of the signer's refusals: the slot ends with no status, one
    /// closed code, the same for each; nothing is remembered or submitted;
    /// and the refusal's value goes to the one sink, once, on the flow's
    /// queue. After a key that could not be read the report's next try
    /// follows; after the seven others nothing.
    // AMENDED (#429, deliberate): the next try (was: nothing after any).
    @Test(arguments: MacSignerRefusal.allCases)
    func eachRefusedSignatureEndsTheSlotWithNoStatus(_ refusal: MacSignerRefusal) throws {
        let world = try World(paired: refusal != .noPairing)
        Self.refuse(refusal, in: world)
        let (session, _) = try world.joined()
        world.answerRound()
        try world.sendTail(session)
        let slot = try #require(world.minted.next())
        #expect(world.ends == [Link.ended(slot, .withdrawn, "offer.notSaved")], "\(world.ends)")
        #expect(world.link.statuses.all.isEmpty && world.deskLines.all.isEmpty, "no status")
        #expect(world.refusals.all.map(\.0) == [refusal] && world.refusals.all.allSatisfy(\.1), "\(world.refusals.all)")
        if refusal == .unreadable {
            #expect(world.kept.all.isEmpty && world.database.held.submitted.isEmpty && world.rounds == 1)
            world.pairing.items.setReadAnswer(nil)
            let second = try world.expectAnotherTry([.notSigned], session, refusal.rawValue)
            return #expect(second != slot && world.refusals.all.count == 1 && world.kept.all == [[second.hex]], "\(world.kept.all)")
        }
        world.advance(.seconds(3_600))
        #expect(world.refusals.all.count == 1 && world.lines.all == [.notSigned], "\(world.lines.all)")
        #expect(world.kept.all.isEmpty && world.database.held.submitted.isEmpty && world.rounds == 1)
        world.expectNoClaim(refusal.rawValue)
    }

    /// An offer's refusal and a status's, each of a step a stop overtook:
    /// nothing is handed on, and nothing is written.
    @Test func aRefusalAStopOvertookIsNotHandedOn() throws {
        let offer = try World()
        let (session, _) = try offer.joined()
        offer.pairing.enclave.setSignFails(true)
        offer.answerRound()
        offer.onSign.next { offer.host.kill(.repliesOff) }
        try offer.sendTail(session)
        #expect(offer.refusals.all.isEmpty && offer.lines.all == [.overtaken], "\(offer.lines.all)")
        #expect(offer.kept.all.isEmpty && offer.database.held.submitted.isEmpty)

        let status = try World()
        let (ending, _, _) = try status.published()
        status.pairing.enclave.setSignFails(true)
        status.onSign.next { status.host.kill(.unpaired) }
        #expect(ending.say(.busy))
        _ = try #require(status.link.statuses.next())
        status.settle()
        #expect(status.refusals.all.isEmpty && status.deskLines.all == [.overtaken] && status.statuses.isEmpty, "\(status.deskLines.all)")
    }

    // MARK: The save

    /// The names are remembered once the offer is signed and before it is
    /// submitted.
    @Test func theNamesAreKeptAfterTheSignatureAndBeforeTheSave() throws {
        let world = try World()
        var atKeep: (signatures: Int, offers: Int)?
        world.onKeep.next { atKeep = (world.signatures, world.offers.count) }
        let (_, _, slot) = try world.offered()
        #expect(atKeep?.signatures == 1 && atKeep?.offers == 0)
        let order: [String] = ["round", "minted", "kept", "offer"]
        #expect(world.steps.all == order, "\(world.steps.all)")
        let kept: [[String]] = [[slot.hex]]
        #expect(world.kept.all == kept, "\(world.kept.all)")
    }

    struct Outcome: CustomTestStringConvertible, Sendable {
        let save: ReplyRecordSave
        /// Whether the slot had ended by itself while the save was out.
        let endedFirst: Bool
        var testDescription: String { save.rawValue + (endedFirst ? ", ended first" : "") }
        static let all: [Outcome] = [ReplyRecordSave.saved, .unconfirmed, .failed, .taken].flatMap {
            [Outcome(save: $0, endedFirst: false), Outcome(save: $0, endedFirst: true)]
        }
    }

    /// Each outcome of the save, and each with the slot already ended by
    /// itself: whether the slot is published, how it ends, when its names
    /// are deleted and whether its status is written.
    // AMENDED (#395, deliberate): a deletion that is out is answered before
    // the next one goes: the end mark's before the one at the save's return,
    // and that one before the last (was: each at its own time).
    // AMENDED (#429, deliberate): a save that was not confirmed or that failed
    // is followed by a second try, unless the slot had ended by itself (was:
    // by nothing).
    @Test(arguments: Outcome.all)
    func eachSaveOutcomeEndsAsItsOwn(_ outcome: Outcome) throws {
        let world = try World()
        let (session, _, slot) = try world.offered()
        let names: [String] = Names.offerAndReply(slot)
        if outcome.endedFirst {
            #expect(session.say(.busy))
            _ = try #require(world.link.statuses.next())
            world.settle()
            #expect(world.deletions == [names] && world.statuses.isEmpty, "held while the save is out")
        }
        let before = world.deletions.count
        world.answerSave(outcome.save)
        if outcome.endedFirst {
            #expect(world.deletions == [names], "one is out")
            world.failLastDeletion()
        }
        let mayStand: Bool = outcome.save == .saved || outcome.save == .unconfirmed
        let line: ReplyOfferLine = switch outcome.save {
        case .saved: outcome.endedFirst ? .endedFirst : .published
        case .unconfirmed: .notConfirmed
        case .failed: .notSaved
        case .taken: .nameTaken
        }
        let isPublished: Bool = line == .published
        let published: [ReplySlotID] = isPublished ? [slot] : []
        #expect(world.lines.all == [line] && world.publishedSlots == published, "\(world.lines.all)")
        #expect(world.deletions.count == before + (isPublished ? 0 : 1), "by a deletion submitted after the save's return")
        #expect(world.deletions.allSatisfy { $0 == names }, "\(world.deletions)")
        var end: String = Link.ended(slot, .withdrawn, "offer." + (outcome.save == .unconfirmed ? "notConfirmed" : "notSaved"))
        if outcome.endedFirst || isPublished { end = Link.ended(slot, .withdrawn, "withdrawal.turnStarted") }
        if isPublished {
            #expect(world.ends.isEmpty && world.statuses.isEmpty)
            #expect(session.say(.busy))
            _ = try #require(world.link.statuses.next())
            world.settle()
            #expect(world.deletions == [names] && world.publishedSlots.isEmpty)
        }
        #expect(world.ends == [end], "\(world.ends)")
        let statuses: [String] = mayStand ? [slot.hex + "-status"] : []
        let dropped: [ReplyStatusLine] = outcome.endedFirst && !mayStand ? [.noOffer] : []
        #expect(world.statuses.map(\.recordID.recordName) == statuses)
        #expect(world.deskLines.all == dropped, "\(world.deskLines.all)")
        // 600 s after the slot's end its three names are deleted once more.
        world.confirmLastDeletion()
        world.advance(.seconds(World.life + 600))
        let isTriedAgain: Bool = !isPublished && !outcome.endedFirst
        #expect(world.deletions.last == Names.allThree(slot) && world.offers.count == 1 && world.rounds == (isTriedAgain ? 2 : 1))
        world.expectNoClaim(outcome.testDescription)
    }

    /// A save that returns with a stop found: the offer is not published,
    /// its names are deleted and its status is written.
    @Test func aSaveReturnedUnderTheStoppedFactIsNotPublished() throws {
        let world = try World()
        let (_, _, slot) = try world.offered()
        world.stopped.value = true
        world.answerSave(.saved)
        #expect(world.lines.all == [.stopInForce] && world.publishedSlots.isEmpty)
        #expect(world.deletions.isEmpty, "\(world.steps.all) \(world.deletions)")
        world.stop(.remoteStop)
        #expect(world.deletions == [Names.offerAndReply(slot)] && world.statuses.count == 1)
    }

    // MARK: A stop at each step

    enum Asked: String, CaseIterable {
        case atTheReport, inTheSpacing, inTheRhythm, atWhatIsOwed, inTheRound, inTheTail, atTheLastRead, atTheDoor
        case inTheSignature, asTheNamesAreKept, inTheSave, asAFiring
    }

    /// A stop asked at each step of an offer: from then on nothing is
    /// minted, signed, remembered or submitted for it by the steps that
    /// left before; deletions go on; and an offer already submitted is
    /// deleted when its save returns, with the status its cause asks for.
    // AMENDED (#395, deliberate): in the last three cases the deletion at the
    // save's return follows the end mark's answer (was: at once).
    @Test(arguments: Asked.allCases)
    func aStopAskedAtEachStepEndsTheOffer(_ asked: Asked) throws {
        let world = try World()
        switch asked {
        case .atTheReport:
            let session = try world.link.admitted()
            world.queue.suspend()
            #expect(session.say(.turnEnd(session: Link.claim(session.claim))))
            let isIn = world.link.idles.next()
            world.host.kill(.repliesOff)
            world.queue.resume()
            #expect(isIn != nil)
            world.settle()
            world.answerRound()
            // AMENDED (#429, deliberate): the host does not run, which is told
            // at once (was: no tail within 2 s).
            world.expectNothingOffered(.notAsked, "the door is not called")
        case .inTheSpacing:
            let (session, _, _) = try world.published()
            #expect(session.say(.busy))
            _ = try #require(world.link.statuses.next())
            try world.report(session)
            world.stop(.repliesOff)
            world.advance(.seconds(60))
            #expect(world.lines.all == [.published, .overtaken] && world.rounds == 1, "\(world.lines.all)")
            #expect(session.lines.all == [Link.tailRequest] && world.doorCalls == 1)
        case .inTheRhythm:
            let first = try world.joined()
            world.answerRound(.silent)
            let second = try world.joined("zz-claim-two")
            #expect(world.rounds == 1 && first.1 != second.1)
            world.stop(.repliesOff)
            world.advance(.seconds(60))
            #expect(world.rounds == 1 && world.doorCalls == 0 && world.lines.all == [.stopUnread, .overtaken], "\(world.lines.all)")
        case .atWhatIsOwed:
            let (_, _, slot) = try world.published()
            world.stop(.unpaired)
            #expect(world.host.start() && world.deletions.isEmpty)
            world.database.onDeletion.next { world.host.kill(.repliesOff) }
            let (next, _) = try world.joined("zz-claim-two")
            #expect(next.lines.all.isEmpty && world.deletions == [Names.offerAndReply(slot)], "a stop holds no deletion back")
            world.advance(.seconds(60))
            #expect(world.rounds == 1 && world.doorCalls == 1 && world.lines.all == [.published, .overtaken], "\(world.lines.all)")
        case .inTheRound:
            let (session, _) = try world.joined()
            world.stop(.repliesOff)
            world.answerRound(.stopped)
            #expect(world.founds.all.isEmpty && !world.stopped.value && session.lines.all.isEmpty, "the answer is not looked at")
            world.expectNothingOffered(.overtaken, "dropped")
        case .inTheTail:
            let (session, _) = try world.joined()
            world.answerRound()
            #expect(session.lines.next() == Link.tailRequest)
            world.stop(.repliesOff)
            world.advance(.seconds(2))
            world.expectNothingOffered(.noTail, "no tail comes")
        case .atTheLastRead:
            let (session, _) = try world.joined()
            world.answerRound()
            world.onFact.next { world.host.kill(.repliesOff) }
            try world.sendTail(session)
            #expect(world.doorCalls == 1 && world.link.audits.all.last == "reply.mint.door.notRunning" && world.minted.all.isEmpty)
            world.expectNothingWritten([.notMinted], "the door answers nothing")
        case .atTheDoor:
            let (session, _) = try world.joined()
            world.answerRound()
            var stop: Link.AskedStop?
            world.onMint.next { _ in
                stop = world.link.askStop(.repliesOff)
                #expect(stop?.counted.next(within: Link.threadSeconds) != nil)
            }
            try world.sendTail(session)
            #expect(try world.link.returns(#require(stop)))
            world.settle()
            #expect(world.ends.count == 1 && world.deskLines.all == [.noOffer], "the stop ends the slot: \(world.ends)")
            world.expectNothingWritten([.overtaken], "minted, not signed")
        case .inTheSignature:
            let (session, _) = try world.joined()
            world.answerRound()
            world.onSign.next { world.host.kill(.repliesOff) }
            try world.sendTail(session)
            world.advance(.seconds(3_600))
            #expect(world.signatures == 1 && world.lines.all == [.overtaken], "\(world.lines.all)")
            #expect(world.deskLines.all == [.noOffer], "\(world.deskLines.all)")
            #expect(world.kept.all.isEmpty && world.database.held.submitted.isEmpty, "signed, and nothing of it leaves")
        case .asTheNamesAreKept, .inTheSave, .asAFiring:
            if asked == .asTheNamesAreKept { world.onKeep.next { world.host.kill(.repliesOff) } }
            let (session, _, slot) = try world.offered()
            if asked == .inTheSave { world.stop(.repliesOff) }
            if asked == .asAFiring {
                #expect(session.say(.trip(.command)))
                #expect(world.link.halts.next() == .command)
                world.settle()
            }
            let names: [String] = Names.offerAndReply(slot)
            #expect(world.deletions == [names] && world.statuses.isEmpty, "\(world.deletions)")
            world.answerSave(.saved)
            #expect(world.publishedSlots.isEmpty && world.lines.all == [.overtaken], "\(world.lines.all)")
            #expect(world.deletions == [names], "one is out")
            world.confirmLastDeletion()
            #expect(world.deletions == [names, names])
            #expect(world.statuses.map(\.recordID.recordName) == [slot.hex + "-status"], "the held status is written")
        }
        world.expectNoClaim(asked.rawValue)
    }

    // MARK: The round

    /// A round begins at once when none is out and the last began 2.5 s ago
    /// or longer, else when that time is up; one is out at a time, and one
    /// serves every report that came before it began. It asks for the stop
    /// record alone.
    @Test func aRoundKeepsItsRhythmAndServesTheReportsBeforeIt() throws {
        let world = try World()
        let (first, _) = try world.joined("zz-claim-one")
        #expect(world.rounds == 1, "at once")
        world.advance(.milliseconds(500))
        let (second, _) = try world.joined("zz-claim-two")
        world.advance(.milliseconds(500))
        let (third, _) = try world.joined("zz-claim-three")
        world.answerRound()
        #expect(first.lines.next() == Link.tailRequest)
        #expect(world.rounds == 1 && second.lines.all.isEmpty && third.lines.all.isEmpty, "it serves the one report before it")
        world.advance(.milliseconds(1_499))
        #expect(world.rounds == 1, "2.499 s after the last began")
        world.advance(.milliseconds(1))
        #expect(world.rounds == 2)
        let (fourth, _) = try world.joined("zz-claim-four")
        world.advance(.seconds(10))
        #expect(world.rounds == 2, "one out at a time, however long")
        world.answerRound()
        #expect(second.lines.next() == Link.tailRequest && third.lines.next() == Link.tailRequest)
        #expect(world.rounds == 3 && fourth.lines.all.isEmpty, "at once: its time was up")
        #expect(world.database.held.fetched.allSatisfy { $0.recordIDs == [CloudKitReplyRecords.stopRecordID] })
        #expect(world.time.waiting > 0, "vacuity: the tails' time is counted")
        world.advance(.seconds(60))
        #expect(world.rounds == 3 && world.time.waiting == 0, "the next one waits for the answer")
    }

    /// With Replies on again, a report's own round finds the stop record and
    /// runs what a found stop runs, once. While the stopped fact is set no
    /// round begins; once it is cleared, one does.
    @Test func aStopIsFoundOnceByARoundOfItsOwnRun() throws {
        let world = try World()
        let (first, _) = try world.joined("zz-claim-one")
        world.stop(.repliesOff)
        #expect(world.host.start())
        let (second, _) = try world.joined("zz-claim-two")
        world.advance(.seconds(5))
        #expect(world.rounds == 1, "the earlier round is still out")
        world.answerRound(.stopped)
        #expect(world.founds.all.isEmpty && !world.stopped.value && world.lines.all == [.overtaken], "\(world.lines.all)")
        #expect(world.rounds == 2, "the second report's own")
        world.answerRound(.stopped)
        #expect(world.founds.all.count == 1 && world.stopped.value && world.lines.all == [.overtaken, .stopThere], "\(world.lines.all)")
        let (third, _) = try world.joined("zz-claim-three")
        world.advance(.seconds(60))
        #expect(world.rounds == 2 && world.lines.all.last == .stopInForce && world.founds.all.count == 1)
        #expect([first, second, third].allSatisfy { $0.lines.all.isEmpty } && world.doorCalls == 0)
        world.stopped.value = false
        let (fourth, _) = try world.joined("zz-claim-four")
        #expect(world.rounds == 3)
        world.answerRound()
        #expect(fourth.lines.next() == Link.tailRequest && world.founds.all.count == 1)
    }

    // MARK: Deletions first

    /// An offer held from before a stop that asks for no status: its names
    /// are deleted and no status is written.
    @Test(arguments: [ReplyKillCause.unpaired, .pairingNotLive, .pairingReplaced])
    func anOfferOfAnEarlierRunIsDeletedWithNoStatus(_ cause: ReplyKillCause) throws {
        let world = try World()
        let (_, _, slot) = try world.published()
        world.stop(cause)
        #expect(world.host.start())
        let before = world.steps.all.count
        let (session, _) = try world.joined("zz-claim-two")
        #expect(world.deletions == [Names.offerAndReply(slot)] && world.doorCalls == 1)
        world.advance(.milliseconds(2_500))
        _ = try world.offer(session)
        let order: [String] = ["deletion", "round", "minted", "kept", "offer"]
        #expect(Array(world.steps.all.dropFirst(before)) == order, "\(world.steps.all)")
        #expect(world.statuses.isEmpty && world.deskLines.all.isEmpty && world.publishedSlots.isEmpty)
    }

    /// A deletion that fell due while the Mac slept is submitted before the
    /// next report's round and mint.
    @Test func aDeletionOwedGoesBeforeTheNextMintAfterAWake() throws {
        let world = try World()
        let (session, _, slot) = try world.published()
        #expect(session.say(.busy))
        _ = try #require(world.link.statuses.next())
        world.settle()
        world.failLastDeletion()
        #expect(world.deletions.count == 1, "owed again, 10 s from now")
        world.sleep(.seconds(31))
        #expect(world.deletions.count == 1)
        let before = world.steps.all.count
        try world.report(session)
        _ = try world.offer(session)
        let order: [String] = ["deletion", "round", "minted", "kept", "offer"]
        #expect(Array(world.steps.all.dropFirst(before)) == order, "\(world.steps.all)")
        #expect(world.deletions == [Names.offerAndReply(slot), Names.offerAndReply(slot)])
    }

    /// Two deletions overdue after a wake (#395): the first is submitted
    /// before the next report's round and mint; the door does not wait for
    /// the second, which goes out when the first has answered.
    @Test func theDoorDoesNotWaitForASecondOwedDeletion() throws {
        let world = try World()
        let (one, _, first) = try world.published("zz-claim-one")
        let (two, _, second) = try world.alsoPublished("zz-claim-two")
        for session in [one, two] {
            #expect(session.say(.busy))
            _ = try #require(world.link.statuses.next())
            world.settle()
            world.failLastDeletion()
        }
        #expect(world.deletions == [Names.offerAndReply(first), Names.offerAndReply(second)], "both owed again")
        world.sleep(.seconds(31))
        let before = world.steps.all.count
        try world.report(one)
        _ = try world.offer(one)
        let order: [String] = ["deletion", "round", "minted", "kept", "offer"]
        #expect(Array(world.steps.all.dropFirst(before)) == order, "\(world.steps.all)")
        #expect(world.deletions.count == 3 && world.deletions.last == Names.offerAndReply(first), "the one owed first")
        world.failLastDeletion()
        #expect(world.deletions.count == 4 && world.deletions.last == Names.offerAndReply(second))
    }

    // MARK: One try, one offer

    enum Older: String, CaseIterable { case inTheSpacing, inTheRhythm, inTheRound, inTheTail }

    /// A link's newer report takes its older one's place wherever that one
    /// stood: the door is called once, for the newer report alone.
    @Test(arguments: Older.allCases)
    func aNewerReportTakesTheOldersPlace(_ older: Older) throws {
        let world = try World()
        var before: [ReplyOfferLine] = []
        let session: ReplyLinkSession
        switch older {
        case .inTheSpacing:
            session = try world.published().0
            #expect(session.say(.busy))
            _ = try #require(world.link.statuses.next())
            try world.report(session)
            before = [.published]
        case .inTheRhythm:
            let (other, _) = try world.joined("zz-claim-other")
            world.answerRound(.silent)
            session = try world.joined().0
            #expect(other.lines.all.isEmpty && world.rounds == 1)
            before = [.stopUnread]
        case .inTheRound: session = try world.joined().0
        case .inTheTail:
            session = try world.joined().0
            world.answerRound()
            #expect(session.lines.next() == Link.tailRequest)
        }
        let calls = world.doorCalls
        #expect(session.say(.busy))
        try world.report(session)
        #expect(world.lines.all == before + [.replaced], "\(world.lines.all)")
        if older == .inTheTail {
            // The older request's tail comes, for a report that is over.
            #expect(session.say(Link.tail(Array(World.tail.utf8))))
            #expect(world.link.audits.next(where: { $0 == "reply.tail.dropped" }) != nil)
        }
        if older == .inTheRound { world.answerRound() }
        world.advance(.seconds(older == .inTheSpacing ? 30 : 3))
        _ = try world.offer(session)
        #expect(world.lines.all == before + [.replaced], "\(world.lines.all)")
        #expect(world.doorCalls == calls + 1)
        world.answerSave(.saved, world.offers.count - 1)
        #expect(world.lines.all.last == .published && world.publishedSlots.count == 1)
    }

    /// A tail handed over twice for one report makes one offer; its save
    /// failed, the next try makes one of its own.
    // AMENDED (#429, deliberate): the next try (was: nothing).
    @Test func oneReportMakesOneOffer() throws {
        let world = try World()
        let (session, id) = try world.joined()
        world.answerRound()
        #expect(session.lines.next() == Link.tailRequest)
        let tail: [UInt8] = Array(World.tail.utf8)
        world.on { flow in
            flow.tailed(id, 1, label: World.label, tail: tail)
            flow.tailed(id, 1, label: World.label, tail: tail)
        }
        #expect(world.doorCalls == 1 && world.minted.all.count == 1 && world.offers.count == 1)
        world.answerSave(.failed)
        // The tail the host asked the session for.
        try world.sendTail(session)
        #expect(world.doorCalls == 1 && world.rounds == 1 && world.offers.count == 1)
        try world.expectAnotherTry([.notSaved], session, "one report")
    }

    // MARK: The two waits

    /// The next report of a link waits out the table's spacing since its
    /// last mint: no round and no tail before it, and the table then mints.
    @Test func aReportInsideTheSpacingWaitsForIt() throws {
        let world = try World()
        let (session, _, _) = try world.published()
        #expect(session.say(.busy))
        _ = try #require(world.link.statuses.next())
        try world.report(session)
        world.advance(.milliseconds(29_999))
        #expect(world.rounds == 1 && world.doorCalls == 1 && world.lines.all == [.published], "29.999 s after the mint")
        world.advance(.milliseconds(1))
        #expect(world.rounds == 2)
        _ = try world.offer(session)
        world.answerSave(.saved, 1)
        #expect(world.lines.all == [.published, .published] && world.doorCalls == 2, "\(world.lines.all)")
    }

    /// Both waits count the time the Mac was asleep: after a sleep as long
    /// as the spacing a report goes on at once, and after a sleep as long as
    /// a tail may take its tail is late.
    @Test func theTwoWaitsCountTheTimeAsleep() throws {
        let world = try World()
        let (session, _, _) = try world.published()
        #expect(session.say(.busy))
        _ = try #require(world.link.statuses.next())
        world.sleep(.seconds(30))
        try world.report(session)
        #expect(world.rounds == 2, "nothing is waited for")
        world.answerRound()
        world.sleep(.seconds(2))
        try world.sendTail(session)
        #expect(world.lines.all == [.published, .noTail] && world.doorCalls == 1, "\(world.lines.all)")
    }

    // MARK: What is shown

    /// Each link gets its own slot and its own offer, with its own context.
    @Test func eachLinkGetsItsOwnOffer() throws {
        let world = try World()
        let (_, _, first) = try world.offered("zz-claim-one", label: "zz-label", tail: "the first's last words")
        world.advance(.milliseconds(2_500))
        let (_, _, second) = try world.offered("zz-claim-one", label: "zz-label", tail: "the second's last words")
        #expect(first != second && world.offers.map(\.recordID.recordName) == [first.hex, second.hex])
        let labels: [[UInt8]?] = [Array("zz-label".utf8), Array("zz-label".utf8)]
        let contexts: [[UInt8]?] = [Array("the first's last words".utf8), Array("the second's last words".utf8)]
        #expect(world.offers.map { World.text($0, .label) } == labels)
        #expect(world.offers.map { World.text($0, .context) } == contexts)
        world.answerSave(.saved, 1)
        world.answerSave(.saved, 0)
        #expect(Set(world.publishedSlots) == Set([first, second]))
    }

    /// A tail the gate shows nothing of still makes an offer, with no
    /// context: one longer than the gate reads, one that is not text, and
    /// an empty one.
    @Test func aTailTheGateShowsNothingOfStillMakesAnOffer() throws {
        let tails: [(String, [UInt8])] = [
            ("too long", [UInt8](repeating: 0x7a, count: ReplyOfferContext.maxTailByteCount + 1)), ("not text", [0x7a, 0x7a, 0xff, 0xfe]), ("empty", []),
        ]
        for (name, tail) in tails {
            let world = try World()
            let (session, id) = try world.joined()
            world.answerRound()
            #expect(session.lines.next() == Link.tailRequest)
            world.on { $0.tailed(id, 1, label: World.label, tail: tail) }
            let record = try #require(world.offers.first, "\(name)")
            #expect(World.text(record, .context) == nil && World.text(record, .label) == Array(World.label.utf8), "\(name)")
            #expect(record.encryptedValues[ReplyWire.OfferField.contextState.rawValue] as? String == ReplyWire.ContextState.suppressed.token, "\(name)")
            world.answerSave(.saved)
            #expect(world.lines.all == [.published], "\(name)")
            world.expectNoClaim(name)
        }
    }

    // MARK: What the Mac's own state ends

    /// A tail request the host refuses, while an earlier one is still out on
    /// the link: the try ends at once with its one code, and the report's
    /// next one, the earlier request answered by then, is published.
    // AMENDED (#429, deliberate): the host tells the refusal, which ends the
    // try at once, and another follows (was: 2 s later, as a tail that did
    // not come, and none followed).
    @Test func aRefusedTailRequestEndsTheReport() throws {
        let world = try World()
        let (session, _) = try world.joined()
        world.answerRound()
        #expect(session.lines.next() == Link.tailRequest)
        world.advance(.seconds(3))
        try world.report(session)
        world.answerRound()
        #expect(world.link.audits.all.last == "reply.tail.door.requestOut", "\(world.link.audits.all)")
        #expect(world.lines.all == [.noTail, .notAsked] && world.doorCalls == 0, "\(world.lines.all)")
        #expect(session.lines.all == [Link.tailRequest])
        world.expectNoClaim("one request at a time")
        #expect(session.say(Link.tail(Array(World.tail.utf8))))
        #expect(world.link.audits.next(where: { $0 == "reply.tail.dropped" }) != nil, "the older report's")
        try world.expectAnotherTry([.noTail, .notAsked], session, "one request at a time")
    }

    /// The Mac slept while an offer stood: the table ends the slot, its
    /// names are deleted and its status is written.
    @Test func anOfferTheMacSleptThroughEndsWithItsStatus() throws {
        let world = try World()
        let (session, _, slot) = try world.published()
        world.sleep(.seconds(31))
        #expect(session.say(.busy))
        _ = try #require(world.link.statuses.next())
        world.settle()
        #expect(world.ends == [Link.ended(slot, .expired, "slept")], "\(world.ends)")
        #expect(world.deletions == [Names.offerAndReply(slot)] && world.publishedSlots.isEmpty)
        #expect(world.statuses.map(\.recordID.recordName) == [slot.hex + "-status"])
        #expect(world.lines.all == [.published])
        world.expectNoClaim("slept")
    }

    // MARK: Nothing owed, nothing kept

    /// With no report and nothing owed the flow asks for no pass, fetches
    /// nothing and submits nothing: before the first report, with the
    /// stopped fact set, and once an offer has ended and its names are gone.
    @Test func nothingRunsWhileNothingIsOwed() throws {
        let world = try World()
        let session = try world.link.admitted(label: World.label)
        world.settle()
        world.advance(.seconds(3_600))
        #expect(world.time.waiting == 0 && world.rounds == 0 && world.database.held.submitted.isEmpty)
        world.stopped.value = true
        try world.report(session)
        #expect(world.time.waiting == 0 && world.rounds == 0 && world.lines.all == [.stopInForce], "\(world.lines.all)")
        world.stopped.value = false
        #expect(session.say(.busy))
        try world.report(session)
        let slot = try world.offer(session)
        world.answerSave(.saved)
        #expect(session.say(.busy))
        _ = try #require(world.link.statuses.next())
        world.settle()
        var confirmed = 1
        for _ in 0..<3 {
            for operation in world.database.held.submitted.dropFirst(confirmed) {
                let deleted: [ModifyOperationScript.Step] = (operation.recordIDsToDelete ?? []).indices.map { .deleted($0) }
                let saved: [ModifyOperationScript.Step] = operation.recordsToSave?.isEmpty == false ? [.saved(0)] : []
                ModifyOperationScript(deleted + saved + [.batchSucceeded]).run(on: operation)
                confirmed += 1
            }
            world.advance(.seconds(1_200))
        }
        let kept: [[String]] = [[slot.hex], []]
        #expect(world.kept.all == kept, "\(world.kept.all)")
        #expect(world.deskLines.all == [.saved], "\(world.deskLines.all)")
        let submitted = world.database.held.submitted.count
        world.advance(.seconds(100_000))
        #expect(world.time.waiting == 0 && world.rounds == 1 && world.database.held.submitted.count == submitted)
    }

    /// Every text and every run of bytes in what `value` holds, however
    /// deep, with the names of the classes it went through. The host and the
    /// database are the flow's to reach, not to hold.
    static func held(by value: Any) -> (texts: [String], classes: Set<String>) {
        var seen: Set<ObjectIdentifier> = []
        var classes: Set<String> = []
        var found: [String] = []
        func walk(_ value: Any, _ depth: Int) {
            guard depth < 12, !(value is ReplyLinkHost), !(value is any ReplyRecordDatabase) else { return }
            if let text = value as? String { return found.append(text) }
            if let bytes = value as? [UInt8] { return found.append(String(decoding: bytes, as: UTF8.self)) }
            if let data = value as? Data { return found.append(String(decoding: data, as: UTF8.self)) }
            let mirror = Mirror(reflecting: value)
            if mirror.displayStyle == .class {
                guard seen.insert(ObjectIdentifier(value as AnyObject)).inserted else { return }
                classes.insert(String(describing: type(of: value)))
            }
            for child in mirror.children { walk(child.value, depth + 1) }
        }
        walk(value, 0)
        return (found, classes)
    }

    /// Once an offer's save is back the flow holds no byte of its label, its
    /// tail or its context, and it holds none at any step before the door;
    /// it prints and reflects as its members, none of which is one.
    @Test func theFlowKeepsNothingOfWhatWasShown() throws {
        final class Control { let nested: [String: Any] = ["zz": ["a", World.tail]] }
        #expect(Self.held(by: Control()).texts.contains(World.tail), "vacuity: a text held deep is found")
        let world = try World()
        let (session, _) = try world.joined()
        func isClean(_ note: String) {
            let held = world.queue.sync { Self.held(by: world.flow as Any) }
            #expect(!held.texts.contains { $0.contains("zz") }, "\(note): \(held.texts)")
            let parts: Set<String> = ["ReplyOfferFlow", "ReplyRecordNames", "ReplyStatusDesk"]
            #expect(held.classes.isSuperset(of: parts), "vacuity, \(note): \(held.classes)")
        }
        isClean("before the round is back")
        _ = try world.offer(session)
        world.answerSave(.saved)
        #expect(world.lines.all == [.published])
        isClean("after the save is back")
    }

    /// The flow's codes are a closed list, each its own, and none is
    /// another part's.
    @Test func theFlowsCodesAreItsOwn() {
        let codes: [String] = ReplyOfferLine.allCases.map(\.code)
        // AMENDED (#429, deliberate): eighteen, with a tail not asked for, the
        // report's time over, a sleep since it, and a look that did not read
        // the stop (was: fourteen).
        #expect(Set(codes).count == codes.count && codes.count == 18)
        for code in codes {
            #expect(code.range(of: #"^reply\.flow\.[A-Za-z]+$"#, options: .regularExpression) != nil, "\(code)")
        }
        #expect(!codes.contains { ReplyStatusLine.allCases.map(\.code).contains($0) })
    }
}

/// The offer world behind a real Replies controller, joined as the app's
/// factory joins them: its launch pass over the one names' store, its host
/// factory over the world's parts. The stored switch is held in memory and
/// the reading of the pairing is the row's.
@MainActor
final class WiredOfferWorld {
    let offers: ReplyOfferWorld
    let armedFile: String
    var stored: Any?
    /// The kept note's code, in memory like the switch.
    var kept: Any?
    var paired = true
    /// The stopped fact of a row that joins another controller's.
    var readStopped: (() -> Bool)?
    var stop: (isStopped: @Sendable () -> Bool, isThere: @Sendable () -> Void)?
    private(set) var writes: [Bool] = []
    private(set) var lines: [RepliesAudit] = []
    private(set) var built = 0
    private(set) var readings = 0
    /// How often a refused signature told the controller of no pairing, and
    /// the closure it told it by.
    let told = ApprovalsInbox<Void>()
    private(set) var tell: (@Sendable () -> Void)?
    /// What the controller is told of the offers, in order.
    let reports = ApprovalsInbox<RepliesOfferReport>()
    /// Where it is handed over, in order: a hand-over that waits holds this
    /// queue alone, and no row.
    private let handing = DispatchQueue(label: "reply-offer-wiring-tests")
    private(set) var controller: RepliesController!

    init(reachable: Bool = true, stored: Any? = nil, remembered: Any? = nil,
         slot: (keys: PairedKeyStore, enclave: SoftwareMacEnclave)? = nil, holdsPairing: Bool = true) throws {
        let offers = try ReplyOfferWorld(paired: holdsPairing, starts: false, remembered: remembered, slot: slot)
        self.offers = offers
        armedFile = offers.link.root.path + "/link/" + RepliesArmedFile.name
        self.stored = stored
        controller = RepliesController(
            armedFile: armedFile, reachable: reachable,
            readSwitch: { [unowned self] in StoredReplies(own: self.stored, searched: self.stored) },
            writeSwitch: { [unowned self] on in
                writes.append(on)
                self.stored = on
            },
            readNote: { [unowned self] in StoredRepliesNote(own: self.kept) },
            writeNote: { [unowned self] in self.kept = $0.rawValue },
            clearNote: { [unowned self] in self.kept = nil },
            readSlot: { [unowned self] answer in
                readings += 1
                answer(paired)
            },
            stopInForce: { [unowned self] in readStopped?() ?? offers.stopped.value }, askRearm: {}, dropRearm: {},
            sweepRecords: { offers.queue.async { offers.names.sweep() } },
            makeHost: { [unowned self] unpaired, offered, halted in
                built += 1
                let (told, reports, handing) = (self.told, self.reports, self.handing)
                tell = unpaired
                return offers.makeHost(stop: stop, unpaired: {
                    unpaired()
                    told.put(())
                }, offered: { report in
                    handing.async { offered(report) }
                    reports.put(report)
                }, halted: halted)
            },
            audit: { [unowned self] in lines.append($0) })
    }

    var link: ReplyLinkWorld { offers.link }
    var armed: Bool { FileManager.default.fileExists(atPath: armedFile) }

    func spin(until done: () -> Bool) async {
        let deadline = Date().addingTimeInterval(ApprovalsInbox<Void>.arrivalSeconds)
        while !done(), Date() < deadline { try? await Task.sleep(nanoseconds: 5_000_000) }
    }

    /// Runs what was handed to the main actor so far.
    func settle() async {
        offers.settle()
        try? await Task.sleep(nanoseconds: 150_000_000)
    }

    /// On again or on, by the owner's switch, and listening.
    func turnOn() async {
        controller.setReplies(true)
        await spin { controller.phase == .on }
        #expect(controller.phase == .on && link.socketExists && armed, "on: \(controller.phase)")
    }

    /// Every road by which Replies end at this Mac, by its cause.
    func end(_ cause: ReplyKillCause) async {
        switch cause {
        case .repliesOff: controller.setReplies(false)
        case .remoteStop: controller.remoteStopArrived()
        case .quit: controller.shutdown()
        case .unpaired: controller.unpaired()
        case .pairingReplaced: controller.pairingReplaced()
        case .pairingNotLive:
            tell?()
            await spin { lines.last == .ended(.pairingNotLive) }
        }
        offers.settle()
        #expect(lines.contains(.ended(cause)), "\(cause): \(lines)")
    }

    /// No socket, no armed file, no host at work.
    func expectNothingRuns(_ note: String) {
        #expect(!link.socketExists && !armed && link.folderEntries.isEmpty, "\(note): \(link.folderEntries)")
        #expect(link.host?.isTicking != true, "\(note)")
    }
}

/// F4 replies: the offers behind the Replies switch (#388), over the real
/// controller and its real host: the launch's sweep and its second deletion
/// with Replies off, refused signatures, a stop found by the offers' own
/// round, every end of a slot and every cause Replies end for, one names'
/// store and one flow a run, and that a held flow holds nobody.
@MainActor
struct ReplyOfferWiringTests {
    typealias World = WiredOfferWorld
    typealias Names = ReplyRecordNamesTests

    static let first = ReplySlotID(hex: String(repeating: "0a", count: 16))!
    static let second = ReplySlotID(hex: String(repeating: "0b", count: 16))!

    /// CloudKit confirms the last operation submitted: its deletions, or the
    /// record it saves.
    static func confirmLast(_ offers: ReplyOfferWorld) {
        guard let last = offers.database.held.submitted.last else { Issue.record("nothing was submitted"); return }
        let deleted: [ModifyOperationScript.Step] = (last.recordIDsToDelete ?? []).indices.map { .deleted($0) }
        let saved: [ModifyOperationScript.Step] = last.recordsToSave?.isEmpty == false ? [.saved(0)] : []
        ModifyOperationScript(deleted + saved + [.batchSucceeded]).run(on: last)
        offers.settle()
    }

    // MARK: The launch

    /// At launch the three names of every slot a past run remembered are
    /// deleted, with the switch off and no host built. In a build that does
    /// not reach iCloud nothing is asked for; with nothing remembered
    /// nothing is submitted and no pass is asked for.
    // AMENDED (#395, deliberate): the second slot's deletion follows the
    // first one's answer (was: both at once).
    @Test func theLaunchDeletesWhatIsRememberedWithRepliesOff() async throws {
        let remembered: [String] = [Self.first.hex, Self.second.hex]
        for stored in [nil, false] as [Any?] {
            let world = try World(stored: stored, remembered: remembered)
            world.controller.deleteRememberedRecords()
            world.offers.settle()
            #expect(world.offers.deletions == [Names.allThree(Self.first)], "\(world.offers.deletions)")
            world.offers.failLastDeletion()
            #expect(world.offers.deletions == [Names.allThree(Self.first), Names.allThree(Self.second)], "\(world.offers.deletions)")
            world.controller.reconcile()
            await world.settle()
            #expect(world.controller.phase == .off && world.built == 0 && world.offers.rounds == 0)
            world.expectNothingRuns("the sweep alone")
        }
        let far = try World(reachable: false, stored: true, remembered: remembered)
        far.controller.deleteRememberedRecords()
        far.controller.reconcile()
        await far.settle()
        far.offers.advance(.seconds(3_600))
        #expect(far.offers.database.held.submitted.isEmpty && far.offers.time.waiting == 0 && far.built == 0)
        #expect(far.controller.phase == .unavailable(.noICloud))
        let empty = try World()
        empty.controller.deleteRememberedRecords()
        empty.offers.settle()
        #expect(empty.offers.database.held.submitted.isEmpty && empty.offers.time.waiting == 0)
    }

    /// The sweep's second deletion of each slot's three names is made
    /// 1,200 s after it began and no sooner, by the same store, with Replies
    /// off and no host built; the slot is forgotten when that one is
    /// confirmed. A run that ends first leaves it to the next one's sweep.
    @Test func theSweepsSecondDeletionNeedsNoHost() throws {
        let remembered: [String] = [Self.first.hex]
        let world = try World(remembered: remembered)
        world.controller.deleteRememberedRecords()
        world.offers.settle()
        Self.confirmLast(world.offers)
        world.offers.advance(.seconds(1_199))
        #expect(world.offers.deletions.count == 1 && world.offers.kept.all.isEmpty, "not sooner, and nothing forgotten")
        world.offers.advance(.seconds(1))
        #expect(world.offers.deletions == [Names.allThree(Self.first), Names.allThree(Self.first)])
        #expect(world.offers.kept.all.isEmpty && world.offers.stillKept.all.isEmpty)
        Self.confirmLast(world.offers)
        let forgotten: [[String]] = [[]]
        #expect(world.offers.kept.all == forgotten, "\(world.offers.kept.all)")
        #expect(world.offers.stillKept.all == [0])
        #expect(world.built == 0 && world.offers.rounds == 0 && world.controller.phase == .off)

        let ended = try World(remembered: remembered)
        ended.controller.deleteRememberedRecords()
        ended.offers.settle()
        #expect(ended.offers.kept.all.isEmpty, "the stored value stands as it was")
        let next = try World(remembered: remembered)
        next.controller.deleteRememberedRecords()
        next.offers.settle()
        #expect(next.offers.deletions == [Names.allThree(Self.first)], "a relaunch")
    }

    /// One store for the sweep and for the flow: once Replies are on and an
    /// offer is submitted, the stored value holds the swept slot and the new
    /// one together.
    @Test func theSweepAndTheOffersShareOneStore() async throws {
        let world = try World(remembered: [Self.first.hex])
        world.controller.deleteRememberedRecords()
        world.offers.settle()
        Self.confirmLast(world.offers)
        await world.turnOn()
        let (_, _, slot) = try world.offers.published()
        let kept: [[String]] = [[Self.first.hex, slot.hex]]
        #expect(world.offers.kept.all == kept, "\(world.offers.kept.all)")
        #expect(world.offers.deletions.count == 1)
        world.controller.shutdown()
    }

    // MARK: What a refused signature tells the policy

    /// The three refusals that say this Mac's key did not sign.
    nonisolated static let keyRefusals: [MacSignerRefusal] = [.restoreRefused, .keyMismatch, .signatureRefused]

    /// Each of the signer's refusals, over the app's own class of them: the
    /// offer is not written, the policy hears of it as the class says, once,
    /// and the stored switch stays.
    // AMENDED (#425, deliberate): three more are told as a key that did not
    // sign, and show the line with Replies on (was: the class alone).
    @Test(arguments: MacSignerRefusal.allCases)
    func eachRefusedOfferIsToldToThePolicyAsItsClassSays(_ refusal: MacSignerRefusal) async throws {
        let handedOver: Set<MacSignerRefusal> = [.noPairing, .unpairOutstanding, .notLive]
        let isHandedOver: Bool = handedOver.contains(refusal)
        let world = try World(holdsPairing: refusal != .noPairing)
        await world.turnOn()
        ReplyOfferFlowTests.refuse(refusal, in: world.offers)
        let (session, _) = try world.offers.joined()
        _ = try world.offers.offer(session)
        #expect(world.offers.refusals.all.map(\.0) == [refusal])
        #expect(world.offers.lines.all == [.notSigned], "\(world.offers.lines.all)")
        #expect(world.told.all.count == (isHandedOver ? 1 : 0))
        if isHandedOver { await world.spin { world.controller.phase != .on } } else { await world.settle() }
        #expect(world.controller.phase == (isHandedOver ? .unavailable(.notPaired) : .on))
        let isKeys: Bool = Self.keyRefusals.contains(refusal)
        let reports: [RepliesOfferReport] = isKeys ? [.notSigned] : []
        #expect(world.reports.all == reports, "\(world.reports.all)")
        #expect(world.controller.trouble == (isKeys ? .key : nil))
        #expect(world.lines.last == (isHandedOver ? .ended(.pairingNotLive) : .listening), "\(world.lines)")
        #expect(world.writes == [true] && world.stored as? Bool == true, "the stored switch stays")
        #expect(world.offers.kept.all.isEmpty && world.offers.database.held.submitted.isEmpty)
        world.controller.shutdown()
    }

    /// An offer and a status that cannot be signed are not written; each
    /// signature reads the slot anew. The offer is tried again.
    // AMENDED (#429, deliberate): the same report's second try publishes
    // (was: another report's).
    @Test func whatCannotBeSignedIsNotWritten() async throws {
        let world = try World()
        await world.turnOn()
        let items = world.offers.pairing.items
        let (session, _) = try world.offers.joined()
        items.setReadAnswer(.failed(status: -25308))
        _ = try world.offers.offer(session)
        #expect(world.offers.lines.all == [.notSigned] && world.offers.offers.isEmpty, "\(world.offers.lines.all)")
        items.setReadAnswer(nil)
        world.offers.advance(.seconds(30))
        let slot = try world.offers.offer(session)
        world.offers.answerSave(.saved)
        #expect(world.offers.publishedSlots == [slot])
        items.setReadAnswer(.failed(status: -25308))
        #expect(session.say(.busy))
        _ = try #require(world.link.statuses.next(where: { $0.slot == slot }))
        world.offers.settle()
        items.setReadAnswer(nil)
        #expect(world.offers.deskLines.all == [.refused] && world.offers.statuses.isEmpty, "\(world.offers.deskLines.all)")
        #expect(world.offers.deletions == [Names.offerAndReply(slot)])
        await world.settle()
        #expect(world.told.all.isEmpty && world.controller.phase == .on)
        #expect(world.reports.all == [.published] && world.controller.trouble == nil, "\(world.reports.all)")
        world.controller.shutdown()
    }

    /// A status this Mac's key did not sign shows the line as an offer does,
    /// at the first; the next published offer takes it away.
    @Test(arguments: keyRefusals)
    func aRefusedStatusShowsTheLineAsARefusedOfferDoes(_ refusal: MacSignerRefusal) async throws {
        let world = try World()
        await world.turnOn()
        let (session, _, slot) = try world.offers.published()
        ReplyOfferFlowTests.refuse(refusal, in: world.offers)
        #expect(session.say(.busy))
        _ = try #require(world.link.statuses.next(where: { $0.slot == slot }))
        world.offers.settle()
        let reports: [RepliesOfferReport] = [.published, .notSigned]
        #expect(world.reports.all == reports, "\(world.reports.all)")
        #expect(world.offers.deskLines.all == [.refused], "\(world.offers.deskLines.all)")
        await world.spin { world.controller.trouble != nil }
        #expect(world.controller.trouble == .key && world.controller.phase == .on && world.told.all.isEmpty)
        #expect(world.writes == [true], "the stored switch stays")
        #expect(world.lines == [.listening], "\(world.lines)")
        let enclave = world.offers.pairing.enclave
        enclave.setRestoreFails(false)
        enclave.setRestoresAs(nil)
        enclave.setSignFails(false)
        world.offers.advance(.seconds(30))
        try world.offers.report(session)
        _ = try world.offers.offer(session)
        world.offers.answerSave(.saved, 1)
        await world.spin { world.controller.trouble == nil }
        #expect(world.controller.trouble == nil && world.controller.phase == .on)
        world.controller.shutdown()
    }

    /// A refused status is told to the policy once too; what is told while
    /// nothing is on ends nothing.
    @Test func whatIsToldWhileNothingIsOnEndsNothing() async throws {
        let world = try World()
        await world.turnOn()
        let (session, _, slot) = try world.offers.published()
        world.offers.pairing.markerMedium.replaceValue(nil)
        #expect(session.say(.busy))
        _ = try #require(world.link.statuses.next(where: { $0.slot == slot }))
        world.offers.settle()
        #expect(world.told.all.count == 1 && world.offers.deskLines.all == [.refused])
        await world.spin { world.controller.phase != .on }
        #expect(world.lines.last == .ended(.pairingNotLive) && world.stored as? Bool == true)
        world.controller.setReplies(false)
        let ended: [RepliesAudit] = world.lines
        let tell = try #require(world.tell)
        tell()
        await world.settle()
        #expect(world.lines == ended && world.controller.phase == .off && world.writes == [true, false], "\(world.lines)")
        world.expectNothingRuns("told while off")
    }

    // MARK: What becomes of an offer

    /// Another report of `session`, 30 s later; its open slot, if it has one,
    /// has ended by then.
    static func reportAgain(_ session: ReplyLinkSession, _ world: World, ending slot: ReplySlotID? = nil) throws {
        #expect(session.say(.busy))
        if let slot { _ = try #require(world.link.statuses.next(where: { $0.slot == slot })) }
        world.offers.advance(.seconds(30))
        try world.offers.report(session)
    }

    /// Two tries of one report whose round does not read the stop show the
    /// line, at the second; the next published offer takes it away. A failed
    /// save shows it at the first. Replies stay on, nothing is told of the
    /// pairing, the stored switch is not written, and each outcome has its
    /// one line.
    // AMENDED (#429, deliberate): the tries follow by themselves, 30 s and
    // 60 s after the ones before (was: a report each).
    @Test func whatBecomesOfAnOfferShowsAndClearsTheLine() async throws {
        let world = try World()
        await world.turnOn()
        let unread: DecisionFetchScript.StopAnswer = .failed(ModifyOperationScript.ck(.networkFailure))
        let (session, _) = try world.offers.joined()
        world.offers.answerRound(unread)
        await world.settle()
        #expect(world.reports.all == [.unanswered] && world.controller.trouble == nil, "\(world.reports.all)")
        world.offers.advance(.seconds(30))
        world.offers.answerRound(unread)
        await world.spin { world.controller.trouble != nil }
        #expect(world.controller.trouble == .iCloud && world.controller.phase == .on)

        world.offers.advance(.seconds(60))
        let slot: ReplySlotID = try world.offers.offer(session)
        world.offers.answerSave(.saved)
        await world.spin { world.controller.trouble == nil }
        #expect(world.controller.trouble == nil && world.controller.phase == .on)

        try Self.reportAgain(session, world, ending: slot)
        _ = try world.offers.offer(session)
        world.offers.answerSave(.failed, 1)
        await world.spin { world.controller.trouble != nil }
        #expect(world.controller.trouble == .iCloud && world.controller.phase == .on)
        let codes: [ReplyOfferLine] = [.stopUnread, .stopUnread, .published, .notSaved]
        #expect(world.offers.lines.all == codes, "\(world.offers.lines.all)")
        let reports: [RepliesOfferReport] = [.unanswered, .unanswered, .published, .notSaved]
        #expect(world.reports.all == reports && world.told.all.isEmpty, "\(world.reports.all)")
        #expect(world.lines == [.listening], "\(world.lines)")
        #expect(world.writes == [true] && world.stored as? Bool == true, "the stored switch stays")
        world.controller.shutdown()
        #expect(world.controller.trouble == nil)
    }

    // MARK: A stop found by the offers' own round

    /// Over the real approvals toggle and its real stop gate: a report's own
    /// round finds the stop and runs the one handler, and both switches end.
    /// Cleared as the owner's re-arm clears it, both stay as the re-arm left
    /// them, and the handler has run once in all.
    @Test func aStopTheRoundFindsRunsTheOneHandlerOnce() async throws {
        let (approvals, _, gate) = try RepliesStopTests.joined(stopped: false)
        let toggle: RemoteApprovalsController = approvals.controller
        let world = try World()
        world.stop = toggle.stopForOffers
        world.readStopped = { toggle.stopInForce }
        toggle.join(world.controller)
        toggle.setEnabled(true)
        let approvalsWrites: [Bool] = approvals.writes
        await world.turnOn()
        let (first, _) = try world.offers.joined("zz-claim-one")
        world.controller.setReplies(false)
        await world.turnOn()
        let (second, _) = try world.offers.joined("zz-claim-two")
        world.offers.advance(.seconds(3))
        world.offers.answerRound(.stopped)
        await world.settle()
        #expect(world.offers.founds.all.isEmpty && !gate.isStopped && world.offers.minted.all.isEmpty)
        #expect(world.writes == [true, false, true] && approvals.writes == approvalsWrites && world.controller.phase == .on)

        #expect(world.offers.rounds == 2, "the second report's own round")
        world.offers.answerRound(.stopped)
        await world.spin { world.controller.phase == .off }
        #expect(world.offers.founds.all.count == 1 && gate.isStopped)
        #expect(toggle.phase == .off && toggle.stopped)
        #expect(world.lines.last == .ended(.remoteStop) && world.offers.minted.all.isEmpty, "\(world.lines)")
        #expect(first.closed() && second.closed())

        // The re-arm, asked for by the approvals switch and confirmed; the
        // Replies switch comes back by its own.
        toggle.setEnabled(true)
        await RepliesStopTests.confirmGone(approvals)
        #expect(!gate.isStopped && world.controller.phase == .off && world.stored as? Bool == false)
        await world.turnOn()
        let (third, _) = try world.offers.joined("zz-claim-three")
        world.offers.advance(.seconds(3))
        #expect(world.offers.rounds == 3)
        world.offers.answerRound()
        #expect(third.lines.next() == ReplyLinkWorld.tailRequest)
        await world.settle()
        #expect(world.offers.founds.all.count == 1 && !gate.isStopped)
        #expect(world.controller.phase == .on && toggle.phase != .off)
        world.controller.shutdown()
        toggle.shutdown()
    }

    /// With the stopped fact set as a report is taken in, no fetch reaches
    /// the database.
    @Test func aReportUnderTheStoppedFactBeginsNoRound() async throws {
        let (approvals, _, gate) = try RepliesStopTests.joined(stopped: false)
        let world = try World()
        world.stop = approvals.controller.stopForOffers
        await world.turnOn()
        gate.setAction {}
        gate.stopFound()
        _ = try world.offers.joined()
        world.offers.advance(.seconds(60))
        #expect(world.offers.rounds == 0 && world.offers.lines.all == [.stopInForce], "\(world.offers.lines.all)")
        #expect(world.offers.founds.all.isEmpty && world.offers.doorCalls == 0)
        world.controller.shutdown()
        approvals.controller.shutdown()
    }

    // MARK: Every end of a slot

    /// Every code the table hands over for a slot, through the app's own
    /// status sink: the offer's and the reply's names are deleted and one
    /// status with that code is written.
    @Test(arguments: ReplyStatusCode.allCases)
    func everyCodeOfTheTableDeletesTheNamesAndWritesOneStatus(_ code: ReplyStatusCode) async throws {
        let world = try World()
        await world.turnOn()
        let (_, _, slot) = try world.offers.published()
        let takesNone: Bool = ReplyStatusDesk.wireCode(code).allowsReply(byteCount: 0)
        let reply: [UInt8] = takesNone ? [] : [UInt8](repeating: 0x44, count: 32)
        RepliesController.statusSink(world.offers.flow, on: world.offers.queue)(slot, code, reply)
        world.offers.settle()
        #expect(world.offers.deletions == [Names.offerAndReply(slot)] && world.offers.publishedSlots.isEmpty)
        let status = try #require(world.offers.statuses.first)
        #expect(world.offers.statuses.count == 1 && status.recordID.recordName == slot.hex + "-status")
        let written: String? = status.encryptedValues[ReplyWire.StatusField.code.rawValue]
        #expect(written == ReplyStatusDesk.wireCode(code).token, "\(String(describing: written))")
        world.controller.shutdown()
    }

    /// Every cause Replies end for, with an offer published: its names are
    /// deleted, and its status is written when the cause asks for one, and
    /// none when it asks for none.
    // AMENDED (#395, deliberate): one deletion is out at a time, so the last
    // one follows the answer of the one before it, of the offer's and the
    // reply's names (was: the last deletion alone).
    @Test(arguments: ReplyKillCause.allCases)
    func everyCauseDeletesThePublishedOffersNames(_ cause: ReplyKillCause) async throws {
        let world = try World()
        await world.turnOn()
        let (_, _, slot) = try world.offers.published()
        await world.end(cause)
        guard !cause.asksForStatus else {
            #expect(world.offers.deletions == [Names.offerAndReply(slot)] && world.offers.statuses.count == 1, "\(world.offers.steps.all)")
            return
        }
        #expect(world.offers.statuses.isEmpty && world.offers.deskLines.all.isEmpty)
        let before = world.offers.steps.all.count
        await world.turnOn()
        let (session, _) = try world.offers.joined("zz-claim-two")
        world.offers.advance(.milliseconds(2_500))
        _ = try world.offers.offer(session)
        let order: [String] = ["deletion", "round", "minted", "kept", "offer"]
        #expect(Array(world.offers.steps.all.dropFirst(before)) == order, "\(world.offers.steps.all)")
        #expect(world.offers.deletions == [Names.offerAndReply(slot)] && world.offers.statuses.isEmpty && world.built == 1)
        world.controller.shutdown()

        let quiet = try World()
        await quiet.turnOn()
        let (_, _, last) = try quiet.offers.published()
        await quiet.end(cause)
        if cause != .unpaired { quiet.controller.setReplies(false) }
        quiet.offers.advance(.milliseconds(2_500))
        #expect(quiet.offers.deletions == [Names.offerAndReply(last)], "the slot's end")
        quiet.offers.confirmLastDeletion()
        quiet.offers.advance(.milliseconds((ReplyOfferWorld.life + 599) * 1_000 - 2_500))
        #expect(!quiet.offers.deletions.contains(Names.allThree(last)), "not sooner")
        quiet.offers.advance(.seconds(1))
        #expect(quiet.offers.deletions.last == Names.allThree(last) && quiet.offers.statuses.isEmpty && quiet.offers.rounds == 1)
        #expect(quiet.controller.phase == .off)
    }

    /// The same causes asked while the offer's save is out: once it is back
    /// the names are deleted, whatever it answers, and the offer was never
    /// published. The three that ask for no status leave none.
    // AMENDED (#395, deliberate): with a status, that one's end mark's
    // deletion is out as the save returns, and is answered first (was: not).
    @Test(arguments: ReplyKillCause.allCases)
    func everyCauseAskedDuringTheSaveDeletesTheOffer(_ cause: ReplyKillCause) async throws {
        let world = try World()
        await world.turnOn()
        let (_, _, slot) = try world.offers.offered()
        await world.end(cause)
        let before = world.offers.deletions.count
        #expect(before == (cause.asksForStatus ? 1 : 0))
        world.offers.answerSave(.saved)
        if cause.asksForStatus { world.offers.failLastDeletion() }
        #expect(world.offers.deletions.count == before + 1 && world.offers.deletions.last == Names.offerAndReply(slot))
        #expect(world.offers.publishedSlots.isEmpty && world.offers.lines.all == [.overtaken], "\(world.offers.lines.all)")
        #expect(world.offers.statuses.count == (cause.asksForStatus ? 1 : 0))
    }

    /// The flow's own event: a save not known to have reached iCloud ends
    /// the slot withdrawn, with its status and its names' deletion.
    @Test func anUnconfirmedSaveEndsTheSlotThroughTheHost() async throws {
        let world = try World()
        await world.turnOn()
        let (_, _, slot) = try world.offers.offered()
        world.offers.answerSave(.unconfirmed)
        #expect(world.offers.ends == [ReplyLinkWorld.ended(slot, .withdrawn, "offer.notConfirmed")], "\(world.offers.ends)")
        #expect(world.offers.deletions == [Names.offerAndReply(slot)] && world.offers.statuses.count == 1)
        #expect(world.controller.phase == .on)
        world.controller.shutdown()
    }

    // MARK: Dark

    /// With Replies off, with no pairing and in a build that does not reach
    /// iCloud no offer is made and none is asked for; nor after an off with
    /// a report still waiting.
    @Test func nothingIsOfferedWhileRepliesDoNotRun() async throws {
        let unpaired = try World()
        unpaired.paired = false
        let far = try World(reachable: false)
        let off = try World()
        for (note, world) in [("no pairing", unpaired), ("no iCloud", far)] {
            world.controller.setReplies(true)
            await world.settle()
            #expect(world.built == 0 && world.offers.rounds == 0 && world.offers.time.waiting == 0, "\(note)")
            #expect(world.offers.database.held.submitted.isEmpty && world.controller.phase != .on, "\(note)")
        }
        off.controller.reconcile()
        await off.settle()
        #expect(off.built == 0 && off.offers.time.waiting == 0)
        await off.turnOn()
        let (session, _, _) = try off.offers.published()
        #expect(session.say(.busy))
        _ = try #require(off.link.statuses.next())
        try off.offers.report(session)
        off.controller.setReplies(false)
        let asked = off.offers.rounds
        off.offers.advance(.seconds(3_600))
        #expect(off.offers.rounds == asked && off.offers.doorCalls == 1 && off.offers.lines.all == [.published, .overtaken], "\(off.offers.lines.all)")
        off.expectNothingRuns("an off with a report waiting")
    }

    /// A relaunch deletes the three names of a slot the run before left, and
    /// makes no offer for it.
    @Test func aRelaunchDeletesWhatTheRunBeforeLeft() async throws {
        let before = try World()
        await before.turnOn()
        let (_, _, slot) = try before.offers.published()
        let world = try World(stored: before.stored, remembered: before.offers.kept.all.last)
        world.controller.deleteRememberedRecords()
        world.controller.reconcile()
        await world.spin { world.controller.phase == .on }
        world.offers.settle()
        #expect(world.offers.deletions == [Names.allThree(slot)] && world.offers.statuses.isEmpty && world.offers.offers.isEmpty)
        #expect(world.controller.phase == .on && world.offers.rounds == 0)
        world.controller.shutdown()
        before.controller.shutdown()
    }

    /// With a label and a last message a session chose to look like a log
    /// line, every line is a closed code or a count.
    @Test func everyLineIsAClosedCodeOrACount() async throws {
        let world = try World()
        await world.turnOn()
        let (session, _, slot) = try world.offers.offered(label: "zz-reply.flow.published", tail: "zz reply.slot.minted\nreplies.ended.zz")
        world.offers.answerSave(.saved)
        #expect(session.say(.busy))
        _ = try #require(world.link.statuses.next(where: { $0.slot == slot }))
        world.offers.settle()
        Self.confirmLast(world.offers)
        world.controller.setReplies(false)
        await world.settle()
        let told: [RepliesAudit] = world.lines + world.offers.lines.all.map(RepliesAudit.offer) + world.offers.deskLines.all.map(RepliesAudit.offerStatus)
        let codes: [String] = told.map(\.code)
        #expect(codes.contains("reply.flow.published") && codes.contains("reply.status.saved"), "\(codes)")
        for code in codes { #expect(code.range(of: #"^repl(?:y|ies)\.[A-Za-z.]+$"#, options: .regularExpression) != nil, "\(code)") }
        #expect(RepliesAudit.recordsDeleted(stillKept: 3).code == "replies.records.deleted.stillKept.3" && RepliesAudit.noOffers.code == "replies.offers.none")
        world.offers.expectNoClaim("a label and a message like a log line")
    }

    // MARK: One flow a run

    /// The flow outlives the host's stop: the status an off asked for and
    /// the deletions are submitted after it, again when one is not
    /// confirmed; and a start after the off uses the same flow.
    // AMENDED (#395, deliberate): the end mark's deletion fails first, the
    // one at the save's return goes then, and it is that one, failed, which
    // is made again (was: the last of two that were out together).
    @Test func theFlowOutlivesAnOffAndIsUsedAgain() async throws {
        let world = try World()
        await world.turnOn()
        let (_, _, slot) = try world.offers.offered()
        let flow = try #require(world.offers.flow)
        world.controller.setReplies(false)
        world.expectNothingRuns("off")
        #expect(world.offers.statuses.isEmpty, "held while the save is out")
        world.offers.answerSave(.saved)
        #expect(world.offers.statuses.map(\.recordID.recordName) == [slot.hex + "-status"])
        #expect(world.offers.deletions == [Names.offerAndReply(slot)], "the end mark's")
        world.offers.failLastDeletion()
        #expect(world.offers.deletions.count == 2, "the one at the save's return, sent by that answer")
        world.offers.failLastDeletion()
        world.offers.advance(.milliseconds(9_999))
        #expect(world.offers.deletions.count == 2)
        world.offers.advance(.milliseconds(1))
        #expect(world.offers.deletions.count == 3 && world.offers.deletions.last == Names.offerAndReply(slot), "again, with Replies off")
        await world.turnOn()
        #expect(world.built == 1 && world.offers.flow === flow)
        let (_, _, next) = try world.offers.offered("zz-claim-two")
        world.offers.answerSave(.saved, 1)
        #expect(world.offers.publishedSlots == [next])
        world.controller.shutdown()
    }

    /// The app's own builder, over a slot with no pairing and a held
    /// database: a session's report leads to one round, and its answer to
    /// one tail request on that session's link. With no database a report
    /// leads to nothing.
    // AMENDED (#425, deliberate): and a round that does not read the stop is
    // told of the offers once, and of the pairing never (was: a round that
    // reads it absent alone).
    @Test(arguments: [(true, true), (true, false), (false, true)])
    func theAppsOwnBuilderJoinsTheHostToTheFlow(_ hasDatabase: Bool, _ isRead: Bool) throws {
        let parts = try ReplyOfferWorld(paired: false, starts: false)
        let link = parts.link
        let reports = ApprovalsInbox<RepliesOfferReport>()
        let unpaired = ApprovalsInbox<Void>()
        let host = RepliesController.liveHost(
            socketPath: link.socketPath, keys: parts.pairing.keys, database: hasDatabase ? parts.database : nil, names: hasDatabase ? parts.names : nil,
            queue: parts.queue, stop: ({ false }, {}), unpaired: { unpaired.put(()) }, offered: { reports.put($0) }, halted: { _ in })
        #expect(host.start())
        defer { host.kill(.quit) }
        let session = ReplyLinkSession(link.socketPath)
        #expect(session.say(ReplyLinkWorld.hello(session.claim)))
        #expect(session.say(.turnEnd(session: ReplyLinkWorld.claim(session.claim))))
        guard hasDatabase else {
            // A line that is no frame, read after the report.
            #expect(session.line("zz"))
            #expect(session.closed() && parts.rounds == 0 && reports.all.isEmpty)
            return
        }
        let deadline = Date().addingTimeInterval(ApprovalsInbox<Void>.arrivalSeconds)
        while parts.rounds == 0, Date() < deadline { usleep(2_000) }
        #expect(parts.rounds == 1)
        let round = try #require(parts.database.held.fetched.last)
        if isRead {
            DecisionFetchScript([.batchSucceeded], stop: .absent).run(on: round)
            #expect(session.lines.next(where: { $0 == ReplyLinkWorld.tailRequest }) != nil)
            #expect(reports.all.isEmpty)
        } else {
            DecisionFetchScript([.batchSucceeded], stop: .failed(ModifyOperationScript.ck(.networkFailure))).run(on: round)
            #expect(reports.next() == .unanswered)
            parts.queue.sync {}
            #expect(reports.all == [.unanswered])
        }
        #expect(unpaired.all.isEmpty, "nothing is told of the pairing")
    }

    // MARK: A held flow holds nobody

    /// Each of the three hand-overs returns while the flow's queue is held.
    // AMENDED (#429, deliberate): the tail sink's, for a tail and for a
    // refusal (was: for a tail alone).
    @Test func noSinkWaitsForTheFlowsQueue() throws {
        let offers = try ReplyOfferWorld()
        let (_, link) = try offers.joined()
        let (flow, queue) = (offers.flow, offers.queue)
        let hands: [(name: String, run: () -> Void)] = [
            ("the idle sink", { RepliesController.idleSink(flow, on: queue)(link, 99) }),
            ("the tail sink", { RepliesController.tailSink(flow, on: queue)(link, 98, nil, "zz", []) }),
            ("the tail sink, with a refusal", { RepliesController.tailSink(flow, on: queue)(link, 98, .linkGone, "", []) }),
            ("the status sink", { RepliesController.statusSink(flow, on: queue)(Self.first, .expired, []) }),
        ]
        for hand in hands {
            let release = DispatchSemaphore(value: 0)
            let isHeld = ReplyOfferWorld.Held(false)
            let began = ApprovalsInbox<Void>()
            queue.async {
                isHeld.value = true
                began.put(())
                _ = release.wait(timeout: .now() + 5)
                isHeld.value = false
            }
            #expect(began.next() != nil)
            hand.run()
            #expect(isHeld.value, "\(hand.name) returned while the queue was held")
            release.signal()
            offers.settle()
        }
        offers.stop(.quit)
    }

    enum HeldIn: String, CaseIterable { case aSignature, aSave, aRound }

    /// While the flow waits for a signature that does not return, for a save
    /// or for a round, the link queue waits for nothing: one session's idle
    /// report and another's tail are taken in, and an off asked from another
    /// thread returns. Once what was held returns, no offer is signed,
    /// remembered or submitted for any of them.
    // AMENDED (#395, deliberate): each deletion that is out is answered
    // before the last line, until none is owed (was: all were out).
    @Test(arguments: HeldIn.allCases)
    func aHeldFlowHoldsNobody(_ held: HeldIn) async throws {
        let world = try World()
        let (offers, link) = (world.offers, world.link)
        await world.turnOn()
        let (_, _, open) = try offers.published("zz-claim-open")
        let late = try link.admitted("zz-claim-late", label: "zz-late")
        let (waiting, _) = try offers.joined("zz-claim-waiting")
        if held != .aRound { _ = try offers.joined("zz-claim-busy") }
        offers.advance(.milliseconds(2_500))
        if held == .aRound {
            _ = try offers.joined("zz-claim-busy")
            offers.advance(.milliseconds(2_500))
        }
        offers.answerRound()
        #expect(waiting.lines.next() == ReplyLinkWorld.tailRequest, "asked for before the hold")
        let busy = try #require(offers.sessions.all.last)

        // Let go by the row once the off returned, and by itself if it waits.
        let release = DispatchSemaphore(value: 0)
        let isOut = ReplyOfferWorld.Held(false)
        let began = ApprovalsInbox<Void>()
        switch held {
        case .aSignature:
            offers.onSign.next {
                isOut.value = true
                began.put(())
                _ = release.wait(timeout: .now() + 5)
                isOut.value = false
            }
            #expect(busy.say(ReplyLinkWorld.tail(Array(ReplyOfferWorld.tail.utf8))))
            #expect(link.tails.next() != nil && began.next() != nil, "the signature is out")
        case .aSave:
            try offers.sendTail(busy)
            #expect(offers.offers.count == 2, "the save is out")
        case .aRound:
            #expect(offers.rounds == 3, "the round is out")
        }
        let isSigning: Bool = held == .aSignature
        offers.sessions.put(late)

        #expect(late.say(.turnEnd(session: ReplyLinkWorld.claim(late.claim))))
        #expect(link.idles.next() != nil && isOut.value == isSigning, "a report is taken in")
        #expect(waiting.say(ReplyLinkWorld.tail(Array(ReplyOfferWorld.tail.utf8))))
        #expect(link.tails.next() != nil && isOut.value == isSigning, "a tail is taken in")
        let returned = ApprovalsInbox<Bool>()
        let host = offers.host
        Thread.detachNewThread {
            host.kill(.repliesOff)
            returned.put(isOut.value)
        }
        #expect(returned.next(within: 10) == isSigning, "the off returned while it was out")
        #expect(link.statuses.all.contains { $0.slot == open && $0.code == .withdrawn })

        if !isSigning { offers.settle() }
        let (kept, made, mints) = (offers.kept.all, offers.offers.count, offers.minted.all.count)
        release.signal()
        switch held {
        case .aSignature: offers.settle()
        case .aSave: offers.answerSave(.saved, 1)
        case .aRound: offers.answerRound()
        }
        offers.advance(.seconds(60))
        #expect(offers.kept.all == kept && offers.offers.count == made, "\(offers.steps.all)")
        #expect(offers.publishedSlots.isEmpty && offers.minted.all.count == mints)
        var answered = 0
        while answered < offers.deletions.count {
            answered = offers.deletions.count
            offers.confirmLastDeletion()
        }
        #expect(offers.deletions.contains(Names.offerAndReply(open)) && offers.lines.all.contains(.overtaken), "\(offers.lines.all)")
        world.controller.shutdown()
    }
}

/// F4 replies: the tries of one report (#429), over the offer flow's world:
/// which ends are followed by another try, when it begins and until when,
/// what each try makes anew, and what ends a report's tries: the session
/// moving on, a stop asked or found, a newer report, the report's time and a
/// sleep of the Mac.
@Suite struct ReplyOfferTriesTests {
    typealias World = ReplyOfferWorld
    typealias Link = ReplyLinkWorld
    typealias Names = ReplyRecordNamesTests
    typealias Fixtures = ReplyFixtures

    static let unread: DecisionFetchScript.StopAnswer = World.unread

    /// A session whose report's first try did not read the stop.
    static func failed(_ world: World, _ claim: String = Link.claimText) throws -> (ReplyLinkSession, ReplyLinkID) {
        let made = try world.joined(claim)
        world.answerRound(unread)
        #expect(world.lines.all.last == .stopUnread && world.reportsKept == 1, "\(world.lines.all)")
        return made
    }

    // MARK: The waits and the bound

    struct Ladder: CustomTestStringConvertible, Sendable {
        /// How long each try lasts, and when each one begins, in seconds
        /// after the report.
        let lasts: Int
        let begins: [Int]
        var testDescription: String { "each try lasts \(lasts) s" }
        static let all: [Ladder] = [Ladder(lasts: 0, begins: [0, 30, 90, 210, 510]), Ladder(lasts: 10, begins: [0, 40, 110, 240, 550])]
    }

    /// A try begins 30, 60, 120 and 300 s after the one before it ended, and
    /// not a millisecond sooner; none begins once the report's time is over,
    /// which is one line of its own.
    @Test(arguments: Ladder.all)
    func eachTryBeginsItsWaitAfterTheOneBeforeEnded(_ ladder: Ladder) throws {
        let world = try World()
        _ = try world.joined()
        var ended = 0
        for (index, begin) in ladder.begins.enumerated() {
            if index > 0 {
                world.advance(.milliseconds((begin - ended) * 1_000 - 1))
                #expect(world.rounds == index, "\(begin) s: a millisecond sooner")
                world.advance(.milliseconds(1))
            }
            #expect(world.rounds == index + 1, "\(begin) s")
            world.advance(.seconds(ladder.lasts))
            world.answerRound(Self.unread)
            ended = begin + ladder.lasts
        }
        let unread: [ReplyOfferLine] = [ReplyOfferLine](repeating: .stopUnread, count: 5)
        #expect(world.lines.all == unread && world.time.waiting == 1, "\(world.lines.all)")
        world.advance(.seconds(3_600))
        #expect(world.rounds == 5 && world.lines.all == unread + [.timeOver], "\(world.lines.all)")
        #expect(world.reportsKept == 0 && world.time.waiting == 0 && world.doorCalls == 0)
        world.expectNoTry("after the last one")
    }

    /// A try due 599 s after the report begins; one due at 600 s or at 601 s
    /// does not, and the report ends with its one code.
    @Test(arguments: [599, 600, 601])
    func noTryBeginsOnceTheReportsTimeIsOver(_ due: Int) throws {
        let world = try World()
        let (session, _) = try world.joined()
        world.advance(.seconds(due - 30))
        world.answerRound(Self.unread)
        world.advance(.seconds(30))
        guard due >= 600 else {
            #expect(world.rounds == 2 && world.lines.all == [.stopUnread], "\(world.lines.all)")
            _ = try world.offer(session)
            world.answerSave(.saved)
            return #expect(world.lines.all == [.stopUnread, .published], "599 s: an offer is made")
        }
        #expect(world.rounds == 1 && world.lines.all == [.stopUnread, .timeOver], "\(world.lines.all)")
        world.expectNoTry("due at \(due) s")
    }

    /// A try that began in time and comes to the mint door once the report's
    /// time is over calls no door: one code, and nothing follows. The first
    /// try too.
    @Test(arguments: [true, false])
    func noOfferIsMadeOnceTheReportsTimeIsOver(_ isFirst: Bool) throws {
        let world = try World()
        let (session, _) = try world.joined()
        if !isFirst {
            world.advance(.seconds(569))
            world.answerRound(Self.unread)
            world.advance(.seconds(30))
            #expect(world.rounds == 2, "it begins at 599 s")
        }
        world.advance(.seconds(isFirst ? 601 : 2))
        world.answerRound()
        try world.sendTail(session)
        let codes: [ReplyOfferLine] = isFirst ? [.timeOver] : [.stopUnread, .timeOver]
        #expect(world.lines.all == codes && world.doorCalls == 0 && world.signatures == 0, "\(world.lines.all)")
        world.expectNoTry("601 s at the door")
    }

    /// The report's time counts a sleep too short to end the tries by itself,
    /// by the clocks alone: the wall clock was set back since the report.
    @Test func theReportsTimeCountsAShortSleep() throws {
        let world = try World()
        _ = try world.joined()
        world.ahead.value = -100
        world.sleep(.milliseconds(1_500))
        world.advance(.milliseconds(568_600))
        world.answerRound(Self.unread)
        world.advance(.seconds(30))
        #expect(world.rounds == 1 && world.lines.all == [.stopUnread, .timeOver], "\(world.lines.all)")
        world.expectNoTry("598.6 s awake and 1.5 s asleep")
    }

    /// The report's time counts from the host's hand-over: with the flow's
    /// queue held for 5 s after it, a try due 596 s after the flow took the
    /// report in does not begin. With nothing held it does.
    @Test(arguments: [true, false])
    func theReportsTimeCountsFromTheHandOver(_ isHeld: Bool) throws {
        let world = try World()
        let session = try world.link.admitted()
        world.sessions.put(session)
        world.queue.suspend()
        #expect(session.say(.turnEnd(session: Link.claim(session.claim))))
        let isIn = world.link.idles.next()
        if isHeld { world.time.sleep(.seconds(5)) }
        world.queue.resume()
        #expect(isIn != nil)
        world.settle()
        #expect(world.rounds == 1)
        world.advance(.seconds(566))
        world.answerRound(Self.unread)
        world.advance(.seconds(30))
        let codes: [ReplyOfferLine] = isHeld ? [.stopUnread, .timeOver] : [.stopUnread]
        #expect(world.rounds == (isHeld ? 1 : 2) && world.lines.all == codes, "\(world.lines.all)")
    }

    enum Asleep: String, CaseIterable { case inAWait, inTheSpacing, beforeTheDoor }

    /// A sleep of the Mac since the report ends its tries, wherever it came:
    /// in a wait, in the first try's spacing, and between a try's begin and
    /// its mint door. No stop is read, no door is called, and one code says
    /// so. A sleep of 2 s ends nothing.
    @Test(arguments: Asleep.allCases, [3, 2])
    func aSleepSinceTheReportEndsItsTries(_ step: Asleep, _ seconds: Int) throws {
        let world = try World()
        var before: [ReplyOfferLine] = []
        let session: ReplyLinkSession
        switch step {
        case .inAWait:
            session = try Self.failed(world).0
            before = [.stopUnread]
        case .inTheSpacing:
            session = try world.published().0
            #expect(session.say(.busy))
            _ = try #require(world.link.statuses.next())
            try world.report(session)
            before = [.published]
        case .beforeTheDoor: session = try world.joined().0
        }
        let calls = world.doorCalls
        world.advance(.seconds(10))
        world.sleep(.seconds(seconds))
        if step != .beforeTheDoor { world.advance(.seconds(20)) }
        let isOver: Bool = seconds > 2
        if step == .beforeTheDoor {
            world.answerRound()
            try world.sendTail(session)
        } else {
            #expect(world.rounds == (isOver ? 1 : 2), "\(step)")
            if !isOver { _ = try world.offer(session) }
        }
        guard isOver else {
            #expect(world.lines.all == before && world.doorCalls == calls + 1, "\(step): \(world.lines.all)")
            return
        }
        #expect(world.lines.all == before + [.slept] && world.doorCalls == calls, "\(step): \(world.lines.all)")
        world.expectNoTry(step.rawValue)
    }

    // MARK: Which ends are followed by a try

    /// The reading of a try's end, over every value of the lists it is made
    /// of: what is followed by another try, and nothing else.
    @Test func onlyThePassingEndsAreFollowedByATry() {
        let again: (ReplyTryEnd) -> Bool = { ReplyOfferFlow.isTriedAgain(after: $0) }
        let lines: Set<ReplyOfferLine> = [.stopUnread, .noTail, .notConfirmed, .notSaved, .nameTaken]
        #expect(Set(ReplyOfferLine.allCases.filter { again(.told($0)) }) == lines)
        let noTails: [ReplyNoTail] = [.requestOut, .movedOn, .linkGone].filter { again(.notAsked($0)) }
        #expect(noTails == [.requestOut])
        #expect(ReplyMintRefusal.allCases.count == 9 && ReplyMintRefusal.allCases.allSatisfy { again(.notMinted($0)) })
        let refusals: [MacSignerRefusal] = MacSignerRefusal.allCases.filter { again(.notSigned($0)) }
        #expect(refusals == [.unreadable] && MacSignerRefusal.allCases.count == 8)
        let raised: [ReplyOfferEnd?] = [nil, .notSaved, .notConfirmed]
        for how in raised {
            let codes: [ReplyStatusCode] = ReplyStatusCode.allCases.filter { again(.ended($0, raised: how)) }
            let expected: [ReplyStatusCode] = how == .notConfirmed ? [.withdrawn] : []
            #expect(codes == expected, "\(String(describing: how)): \(codes)")
        }
    }

    /// A save that was not confirmed, that failed or whose name was taken is
    /// followed by a second try, 30 s later and no sooner, which is published.
    @Test(arguments: [ReplyRecordSave.unconfirmed, .failed, .taken])
    func aSaveThatDidNotSucceedIsFollowedByASecondOffer(_ save: ReplyRecordSave) throws {
        let world = try World()
        let (session, _, slot) = try world.offered()
        world.answerSave(save)
        let line: ReplyOfferLine = save == .unconfirmed ? .notConfirmed : save == .failed ? .notSaved : .nameTaken
        let second = try world.expectAnotherTry([line], session, save.rawValue)
        #expect(second != slot && world.publishedSlots == [second])
    }

    enum Refused: String, CaseIterable { case notRunning, noLink, notIdle }

    /// The mint door's nil, for each reason a report can meet at its last
    /// step: nothing follows. (A link with no `hello` is met before it, at
    /// the tail door.)
    @Test(arguments: Refused.allCases)
    func theDoorsNilIsFollowedByNothing(_ refused: Refused) throws {
        let world = try World()
        let (session, _) = try world.joined()
        world.answerRound()
        world.onFact.next { _ in
            switch refused {
            case .notRunning: world.host.kill(.quit)
            case .noLink:
                session.line("not a frame")
                _ = world.link.audits.next(where: { $0.hasPrefix("reply.link.refused.") })
                world.link.settle()
            case .notIdle:
                #expect(session.say(.busy) && session.say(.notReady(slot: Link.slot(Fixtures.otherSlotID))))
                #expect(world.link.audits.next(where: { $0 == "reply.slot.ignored.noSlot" }) != nil)
            }
        }
        try world.sendTail(session)
        #expect(world.link.audits.all.contains("reply.mint.door." + refused.rawValue), "\(world.link.audits.all.suffix(4))")
        #expect(world.lines.all == [.notMinted], "\(world.lines.all)")
        world.expectNoTry(refused.rawValue)
    }

    // MARK: The host and the count are the guard

    /// What ends a session's standing or Replies themselves.
    enum MovedOn: CustomTestStringConvertible, Sendable, CaseIterable {
        case frame(Int), linkEnds, stop(ReplyKillCause)

        static var allCases: [MovedOn] {
            ReplyLinkHostTests.mapped.indices.map { .frame($0) } + [.linkEnds] + ReplyKillCause.allCases.map { .stop($0) }
        }
        var testDescription: String {
            switch self {
            case .frame(let index): ReplyLinkHostTests.mapped[index].name
            case .linkEnds: "the link ends"
            case .stop(let cause): cause.rawValue
            }
        }
    }

    enum When: String, CaseIterable { case inAWait, afterItsOffer, inTheSave }

    /// After a frame that says the session moved on, after its link's end and
    /// after each cause Replies end for, nothing is minted for its report
    /// again: in an hour in which every look finds the stop absent, every
    /// tail asked for comes, and Replies are on again.
    @Test(arguments: MovedOn.allCases, When.allCases)
    func nothingIsMintedOnceTheSessionMovedOn(_ moved: MovedOn, _ when: When) throws {
        let world = try World()
        let session: ReplyLinkSession
        switch when {
        case .inAWait: session = try Self.failed(world).0
        case .afterItsOffer: session = try world.published().0
        case .inTheSave: session = try world.offered().0
        }
        let (minted, signed, made) = (world.minted.all.count, world.signatures, world.offers.count)
        switch moved {
        case .frame(let index):
            #expect(session.say(ReplyLinkHostTests.mapped[index].frame))
            #expect(session.say(.notReady(slot: Link.slot(Fixtures.otherSlotID))))
            #expect(world.link.audits.next(where: { $0.hasPrefix("reply.slot.ignored.") }) != nil, "the frame was handled")
        case .linkEnds:
            session.line("not a frame")
            #expect(session.closed())
        case .stop(let cause):
            world.stop(cause)
            #expect(world.host.start())
        }
        world.settle()
        if when == .inTheSave { world.answerSave(.unconfirmed) }
        var tails = session.lines.all.filter { $0 == Link.tailRequest }.count
        for _ in 0..<240 {
            world.advance(.seconds(15))
            if world.isRoundOut { world.answerRound() }
            let asked = session.lines.all.filter { $0 == Link.tailRequest }.count
            if asked > tails {
                tails = asked
                session.say(Link.tail(Array(World.tail.utf8)))
                world.settle()
            }
        }
        #expect(world.minted.all.count == minted && world.signatures <= signed + 1 && world.offers.count == made, "\(world.steps.all)")
        // Vacuity: a try after the wait came to the tail door, which said no.
        let refused: ReplyNoTail? = switch moved {
        case .frame: .movedOn
        case .linkEnds: .linkGone
        case .stop: nil
        }
        if when == .inAWait, let refused { #expect(world.link.noTails.all.first?.why == refused && world.rounds > 1, "\(world.rounds)") }
        world.expectNoClaim("\(moved.testDescription), \(when)")
    }

    // MARK: A stop

    enum Off: CustomTestStringConvertible, Sendable, CaseIterable {
        case off(ReplyKillCause), offAndOn

        static var allCases: [Off] { ReplyKillCause.allCases.map { .off($0) } + [.offAndOn] }
        var testDescription: String {
            switch self {
            case .off(let cause): cause.rawValue
            case .offAndOn: "off and on again"
            }
        }
    }

    /// A stop asked in any of the waits, and an off with Replies on again:
    /// the wait's end begins nothing for the old report, reads no stop and
    /// has no line.
    @Test(arguments: Off.allCases, 1...4)
    func aStopInAWaitLetsTheReportGo(_ off: Off, _ wait: Int) throws {
        let world = try World()
        _ = try world.joined()
        world.answerRound(Self.unread)
        for length in [30, 60, 120].prefix(wait - 1) {
            world.advance(.seconds(length))
            world.answerRound(Self.unread)
        }
        #expect(world.rounds == wait && world.time.waiting == 1 && world.reportsKept == 1, "\(world.rounds)")
        world.advance(.seconds(10))
        switch off {
        case .off(let cause): world.stop(cause)
        case .offAndOn:
            world.stop(.repliesOff)
            #expect(world.host.start())
        }
        world.advance(.seconds(3_600))
        let codes: [ReplyOfferLine] = [ReplyOfferLine](repeating: .stopUnread, count: wait)
        #expect(world.rounds == wait && world.lines.all == codes, "\(world.lines.all)")
        #expect(world.reportsKept == 0 && world.time.waiting == 0 && world.doorCalls == 0)
    }

    enum Out: String, CaseIterable { case inTheRound, inTheTail, inTheSave }

    /// A stop asked while a try is out, which then ends for a passing reason:
    /// no wait is set, also with Replies on again by then.
    @Test(arguments: Out.allCases, [false, true])
    func aStopAskedInATrySetsNoWait(_ out: Out, _ isOnAgain: Bool) throws {
        let world = try World()
        let (session, _) = try world.joined()
        if out != .inTheRound { world.answerRound() }
        if out == .inTheTail { #expect(session.lines.next() == Link.tailRequest) }
        if out == .inTheSave { try world.sendTail(session) }
        world.stop(.repliesOff)
        if isOnAgain { #expect(world.host.start()) }
        switch out {
        case .inTheRound: world.answerRound(Self.unread)
        case .inTheTail: world.advance(.seconds(2))
        case .inTheSave: world.answerSave(.unconfirmed)
        }
        let line: ReplyOfferLine = out == .inTheTail ? .noTail : .overtaken
        #expect(world.lines.all == [line], "\(world.lines.all)")
        world.expectNoTry("\(out), on again: \(isOnAgain)")
    }

    // MARK: Each try is a new one

    /// The second try's tail, shown value, slot, times, signature and names
    /// are its own: nothing it mints, signs or saves is the first try's.
    @Test func eachTryMakesItsOwnOffer() throws {
        let world = try World()
        let (session, _, first) = try world.offered(tail: "the first words")
        world.answerSave(.failed)
        world.advance(.seconds(30))
        let wall = world.time.reading.wall
        let second = try world.offer(session, tail: "the second words")
        #expect(first != second && world.offers.count == 2)
        let (old, new) = (world.offers[0], world.offers[1])
        #expect(old.recordID.recordName == first.hex && new.recordID.recordName == second.hex)
        #expect(World.text(old, .context) == Array("the first words".utf8) && World.text(new, .context) == Array("the second words".utf8))
        let minted = try #require(new[ReplyWire.OfferField.minted.rawValue] as? Date)
        let expires = try #require(new[ReplyWire.OfferField.expires.rawValue] as? Date)
        #expect(minted == Date(timeIntervalSince1970: TimeInterval(wall)) && expires.timeIntervalSince(minted) == TimeInterval(World.life))
        #expect(old[ReplyWire.OfferField.minted.rawValue] as? Date != minted && old[ReplyWire.OfferField.expires.rawValue] as? Date != expires)
        let shown = try #require(ReplyOfferContext.shown(label: Array(World.label.utf8), tail: Array("the second words".utf8)))
        let pairing: [UInt8] = Fixtures.pairingDigest(phone: Array(Fixtures.phone.publicKey.x963Representation), mac: PairingV2Fixture.macKey)
        let message = try #require(ReplySigning.offerMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing, slot: second.bytes, kind: .idle,
                                                             minted: wall, expires: wall + World.life, shown: shown.digest))
        #expect(ReplyOfferSigningTests.macSigned(message, try #require(World.text(new, .signature))), "signed over its own values")
        #expect(World.text(old, .signature) != World.text(new, .signature) && world.signatures == 2)
        let kept: [[String]] = [[first.hex], [first.hex, second.hex]]
        #expect(world.kept.all == kept, "\(world.kept.all)")
        // The slot holds its own digest: a reply to the second offer is taken.
        world.answerSave(.saved, 1)
        world.host.receive(try Fixtures.signed(slot: second, shown: shown.digest))
        #expect(session.lines.next(where: { $0.contains(#""frame":"prepare""#) }) != nil)
    }

    /// A look begun before a try does not serve it, whether it began for
    /// another session's report or for a published offer: the next one does.
    @Test(arguments: [true, false])
    func aLookBegunBeforeATryDoesNotServeIt(_ isForAReport: Bool) throws {
        let world = try World()
        let start = world.time.reading.wall
        let (session, _) = try Self.failed(world, "zz-claim-one")
        if isForAReport {
            world.advance(.seconds(29))
            _ = try world.joined("zz-claim-two")
        } else {
            _ = try world.alsoPublished("zz-claim-two")
            // Every look is answered but the one that is out from 26 s on.
            for _ in 0..<80 where !world.isRoundOut || world.time.reading.wall < start + 26 {
                if world.isRoundOut { world.answerRound() }
                world.advance(.milliseconds(500))
            }
        }
        let looks = world.rounds
        #expect(world.isRoundOut && world.reportsKept == (isForAReport ? 2 : 1))
        #expect(world.time.reading.wall < start + 30, "vacuity: it began before the try")
        for _ in 0..<20 where world.time.reading.wall < start + 30 { world.advance(.milliseconds(500)) }
        #expect(world.rounds == looks && world.isRoundOut, "the try waits: one look is out")
        world.answerRound()
        #expect(world.link.audits.all.allSatisfy { !$0.hasPrefix("reply.tail.door") })
        world.advance(.milliseconds(2_500))
        #expect(world.rounds == looks + 1, "a look of its own")
        world.answerRound()
        #expect(session.lines.next() == Link.tailRequest)
        world.settle()
        #expect(session.lines.all == [Link.tailRequest], "asked once, on the later look")
    }

    /// One look serves every try that began before it.
    @Test func oneLookServesTwoTriesBegunBeforeIt() throws {
        let world = try World()
        let (one, _) = try world.joined("zz-claim-one")
        world.answerRound(Self.unread)
        world.advance(.milliseconds(2_500))
        let (two, _) = try world.joined("zz-claim-two")
        world.answerRound(Self.unread)
        #expect(world.rounds == 2 && world.reportsKept == 2)
        world.advance(.seconds(26))
        _ = try world.joined("zz-claim-three")
        #expect(world.rounds == 3)
        world.advance(.seconds(5))
        #expect(world.rounds == 3, "both tries wait for the look that is out")
        world.answerRound(Self.unread)
        #expect(world.rounds == 4, "its time was up")
        world.answerRound()
        #expect(one.lines.next() == Link.tailRequest && two.lines.next() == Link.tailRequest)
    }

    // MARK: What a slot's end says

    /// A published offer starts no try, whatever ends it.
    @Test(arguments: ReplyStatusCode.allCases)
    func aPublishedOfferIsFollowedByNoTry(_ code: ReplyStatusCode) throws {
        let world = try World()
        let (_, _, slot) = try world.published()
        #expect(world.reportsKept == 0)
        let takesNone: Bool = ReplyStatusDesk.wireCode(code).allowsReply(byteCount: 0)
        RepliesController.statusSink(world.flow, on: world.queue)(slot, code, takesNone ? [] : [UInt8](repeating: 0x44, count: 32))
        world.settle()
        #expect(world.publishedSlots.isEmpty)
        world.expectNoTry(code.rawValue)
        #expect(world.lines.all == [.published] && world.rounds == 1)
    }

    enum Expired: String, CaseIterable { case bySleep, byTheWallClock }

    /// An offer that expired starts no try: a published one, and one whose
    /// save was not confirmed or failed, where the table finds it expired as
    /// it hears of the save.
    @Test(arguments: Expired.allCases, [ReplyRecordSave.saved, .unconfirmed, .failed])
    func anExpiredOfferIsFollowedByNoTry(_ expired: Expired, _ save: ReplyRecordSave) throws {
        let world = try World()
        let (_, _, slot) = try world.offered()
        if save == .saved { world.answerSave(.saved) }
        switch expired {
        case .bySleep: world.sleep(.seconds(31))
        case .byTheWallClock: world.time.setWall(by: World.life + 30)
        }
        if save == .saved {
            world.host.offerEnded(slot, .notSaved)
            world.settle()
        } else {
            world.answerSave(save)
        }
        let cause: String = expired == .bySleep ? "slept" : "lifetime"
        #expect(world.ends == [Link.ended(slot, .expired, cause)], "\(world.ends)")
        world.expectNoTry("\(expired), \(save)")
        #expect(world.rounds == 1)
    }

    /// An offer that ended by an off, and one whose slot the session's own
    /// frame ended while its save was out, start no try, whatever the save
    /// then comes to.
    @Test(arguments: [ReplyRecordSave.saved, .unconfirmed, .failed, .taken])
    func anOfferWithdrawnByItselfIsFollowedByNoTry(_ save: ReplyRecordSave) throws {
        let off = try World()
        _ = try off.published()
        off.stop(.repliesOff)
        #expect(off.ends.count == 1 && off.host.start())
        off.expectNoTry("an off")

        let world = try World()
        let (session, _, slot) = try world.offered()
        #expect(session.say(.busy))
        _ = try #require(world.link.statuses.next())
        world.settle()
        #expect(world.ends == [Link.ended(slot, .withdrawn, "withdrawal.turnStarted")] && world.reportsKept == 0, "\(world.ends)")
        world.answerSave(save)
        world.expectNoTry("ended while its save was out, \(save)")
        #expect(world.rounds == 1 && world.lines.all.count == 1, "\(world.lines.all)")
    }

    /// The save does not succeed and, before the table hears of it, the
    /// session is answered at the Mac: that status ends the tries, though the
    /// wait was set.
    @Test(arguments: [ReplyRecordSave.unconfirmed, .failed])
    func aStatusOfAnotherCodeEndsTheTries(_ save: ReplyRecordSave) throws {
        let world = try World()
        let (session, _, slot) = try world.offered()
        let operation = try #require(world.database.held.submitted.first)
        let kept = World.Held(-1)
        // In the turn in which the host takes the session's frame: the save's
        // answer reaches the flow, whose event waits behind that turn.
        world.onClock.next {
            let code: CKError.Code = save == .unconfirmed ? .operationCancelled : .notAuthenticated
            ModifyOperationScript([.batchFailed(ModifyOperationScript.ck(code))]).run(on: operation)
            world.queue.sync {}
            kept.value = world.reportsKept
        }
        #expect(session.say(.local))
        _ = try #require(world.link.statuses.next())
        world.settle()
        #expect(kept.value == 1 && world.reportsKept == 0, "vacuity: the wait was set, and is let go")
        #expect(world.ends == [Link.ended(slot, .answeredAtMac, "local.prompt")], "\(world.ends)")
        #expect(world.lines.all == [save == .unconfirmed ? .notConfirmed : .notSaved], "\(world.lines.all)")
        world.expectNoTry(save.rawValue)
        #expect(world.rounds == 1)
    }

    // MARK: The first offer's names

    /// In the turn that takes a save's answer in, the deletion of that slot's
    /// offer's and reply's names is owed and, with none out, submitted: before
    /// the second try's door, and naming the first slot alone. Its status is
    /// written only where the save was not confirmed.
    @Test(arguments: [ReplyRecordSave.unconfirmed, .failed, .taken])
    func theFirstOffersNamesAreDeletedAsItsSaveReturns(_ save: ReplyRecordSave) throws {
        let world = try World()
        let (session, _, first) = try world.offered()
        world.answerSave(save)
        #expect(world.deletions == [Names.offerAndReply(first)], "\(world.deletions)")
        let statuses: [String] = save == .unconfirmed ? [first.hex + "-status"] : []
        #expect(world.statuses.map(\.recordID.recordName) == statuses && world.doorCalls == 1)
        world.confirmLastDeletion()
        let line: ReplyOfferLine = save == .unconfirmed ? .notConfirmed : save == .failed ? .notSaved : .nameTaken
        let second = try world.expectAnotherTry([line], session, save.rawValue)
        #expect(world.offers.map(\.recordID.recordName) == [first.hex, second.hex])
        #expect(world.deletions == [Names.offerAndReply(first)] && world.statuses.map(\.recordID.recordName) == statuses, "\(world.deletions)")
    }

    /// With another slot's deletion out and not answered, the second try's
    /// door is called all the same; the first slot's deletion goes out once
    /// that one has answered.
    @Test func theSecondTryWaitsForNoDeletion() throws {
        let world = try World()
        let (other, _, slot) = try world.published("zz-claim-other")
        let (session, _, first) = try Self.offeredBeside(world, "zz-claim-one")
        #expect(other.say(.busy))
        _ = try #require(world.link.statuses.next())
        world.settle()
        #expect(world.deletions == [Names.offerAndReply(slot)], "out, and not answered")
        world.answerSave(.failed, 1)
        #expect(world.deletions.count == 1, "one is out at a time")
        world.advance(.seconds(30))
        let calls = world.doorCalls
        _ = try world.offer(session)
        #expect(world.doorCalls == calls + 1 && world.offers.count == 3 && world.deletions.count == 1)
        world.confirmLastDeletion()
        #expect(world.deletions == [Names.offerAndReply(slot), Names.offerAndReply(first)], "\(world.deletions)")
    }

    /// A second session's offer, its save out, by a look of its own.
    static func offeredBeside(_ world: World, _ claim: String) throws -> (ReplyLinkSession, ReplyLinkID, ReplySlotID) {
        if world.isRoundOut { world.answerRound() }
        let (session, id) = try world.joined(claim)
        if !world.isRoundOut { world.advance(.milliseconds(2_500)) }
        return (session, id, try world.offer(session))
    }

    /// The first try's save was not confirmed, or failed, and may have landed:
    /// a reply under its name is asked for by no look, in its try's wait or
    /// after its second try is published, and nothing of it is handed on. Its
    /// three names are deleted once more 600 s after its offer's end, and it
    /// is forgotten once that deletion is confirmed.
    @Test(arguments: [ReplyRecordSave.unconfirmed, .failed])
    func aReplyToTheFirstOfferIsNeverAskedFor(_ save: ReplyRecordSave) throws {
        let world = try World()
        let (_, _, other) = try world.published("zz-claim-other")
        let (session, _, first) = try Self.offeredBeside(world, "zz-claim-one")
        let end = world.time.reading.wall + World.life + 600
        world.answerSave(save, 1)
        world.confirmLastDeletion()
        let reply: [ReplySlotID: CKRecord] = [first: try World.reply(first)]
        func look(until wall: Int) {
            while world.time.reading.wall < wall {
                if world.isRoundOut { world.answerRound(found: reply) }
                world.advance(.milliseconds(500))
            }
        }
        look(until: world.time.reading.wall + 30)
        #expect(world.asked.count > 5, "vacuity: looks ran in the wait")
        for _ in 0..<40 where !world.waitsForATail {
            if world.isRoundOut { world.answerRound(found: reply) } else { world.advance(.milliseconds(500)) }
        }
        try world.sendTail(session)
        #expect(world.offers.count == 3)
        let second = try #require(world.minted.all.last)
        world.answerSave(.saved, 2)
        let both: [ReplySlotID] = [other, second].sorted { $0.hex < $1.hex }
        #expect(world.publishedSlots == both)
        look(until: end - 1)
        let asked: Set<String> = Set(world.asked.flatMap { $0 })
        #expect(!asked.contains(first.hex + "-reply") && asked.contains(second.hex + "-reply"))
        #expect(world.roundLines.all.isEmpty && !world.link.audits.all.contains { $0.hasPrefix("slot=" + first.hex + " reply.unverified") })
        #expect(!world.deletions.contains(Names.allThree(first)), "not sooner")
        // Each deletion that is out is answered before the next one goes.
        for _ in 0..<12 where !world.deletions.contains(Names.allThree(first)) {
            world.confirmLastDeletion()
            world.advance(.milliseconds(250))
        }
        #expect(world.deletions.last == Names.allThree(first) && world.kept.all.last?.contains(first.hex) == true, "\(world.deletions)")
        world.confirmLastDeletion()
        #expect(world.kept.all.last?.contains(first.hex) == false, "forgotten once it is confirmed")
        world.expectNoClaim(save.rawValue)
    }

    // MARK: An outcome

    /// An outcome refused because the key could not be read is dropped once:
    /// it is not signed again, and no try begins, also once the key reads.
    @Test func anOutcomeThatWasNotSignedIsNotSignedAgain() throws {
        let world = try World()
        let (session, _, _) = try world.published()
        world.pairing.items.setReadAnswer(.failed(status: -25308))
        #expect(session.say(.busy))
        _ = try #require(world.link.statuses.next())
        world.settle()
        world.pairing.items.setReadAnswer(nil)
        let refusals: [MacSignerRefusal] = [.unreadable]
        #expect(world.deskLines.all == [.refused], "\(world.deskLines.all)")
        #expect(world.refusals.all.map(\.0) == refusals)
        let signed = world.signatures
        world.expectNoTry("an outcome not signed")
        #expect(world.signatures == signed && world.statuses.isEmpty && world.deskLines.all == [.refused], "\(world.deskLines.all)")
        #expect(world.host.start(), "Replies stay on")
        #expect(world.rounds == 1)
    }

    // MARK: A newer report

    enum Second: String, CaseIterable { case inAWait, inTheRound, inTheTail }

    /// A newer report ends the older one's tries, in a wait and in each step
    /// of its second try, and its own waits are its own: its first try failed,
    /// its next one begins 30 s after that end.
    @Test(arguments: Second.allCases)
    func aNewerReportEndsTheOldersTries(_ second: Second) throws {
        let world = try World()
        let (session, _) = try Self.failed(world)
        if second != .inAWait {
            world.advance(.seconds(30))
            #expect(world.rounds == 2)
        }
        if second == .inTheTail {
            world.answerRound()
            #expect(session.lines.next() == Link.tailRequest)
        }
        world.advance(.seconds(1))
        #expect(session.say(.busy))
        try world.report(session)
        #expect(world.reportsKept == 1)
        let told: [ReplyOfferLine] = second == .inAWait ? [.stopUnread] : [.stopUnread, .replaced]
        #expect(world.lines.all == told, "\(world.lines.all)")
        if second == .inTheRound { world.answerRound() }
        world.advance(.milliseconds(2_500))
        let asked = world.rounds
        #expect(world.isRoundOut)
        world.answerRound(Self.unread)
        world.advance(.milliseconds(29_999))
        #expect(world.rounds == asked && world.lines.all == told + [.stopUnread], "\(world.lines.all)")
        world.advance(.milliseconds(1))
        #expect(world.rounds == asked + 1 && world.reportsKept == 1)
    }

    /// The older report's save returns failed once a newer report is there:
    /// the newer one's try begins as its spacing ends, and is published.
    @Test(arguments: [ReplyRecordSave.unconfirmed, .failed])
    func anOlderSavesReturnLeavesTheNewerReportAlone(_ save: ReplyRecordSave) throws {
        let world = try World()
        let (session, _, _) = try world.offered()
        world.advance(.seconds(10))
        // Its slot stays open: the newer report ends the older one's tries.
        try world.report(session)
        #expect(world.reportsKept == 1 && world.lines.all.isEmpty)
        world.advance(.seconds(2))
        world.answerSave(save)
        let line: ReplyOfferLine = save == .unconfirmed ? .notConfirmed : .notSaved
        #expect(world.lines.all == [line] && world.reportsKept == 1, "\(world.lines.all)")
        world.advance(.milliseconds(17_999))
        #expect(world.rounds == 1, "29.999 s after the older one's mint")
        world.advance(.milliseconds(1))
        #expect(world.rounds == 2)
        _ = try world.offer(session)
        world.answerSave(.saved, 1)
        #expect(world.lines.all == [line, .published], "\(world.lines.all)")
        world.expectNoClaim(save.rawValue)
    }

    // MARK: One end, one wait

    /// A try told that a request is still out sets one wait, and its tail's
    /// time passing sets none beside it.
    @Test func oneEndSetsOneWait() throws {
        let world = try World()
        let (session, _) = try world.joined()
        world.answerRound()
        #expect(session.lines.next() == Link.tailRequest)
        world.advance(.seconds(2))
        #expect(world.lines.all == [.noTail] && world.time.waiting == 1)
        // The second try asks while the first one's request is still out.
        world.advance(.seconds(30))
        world.answerRound()
        #expect(world.lines.all == [.noTail, .notAsked], "\(world.lines.all)")
        world.advance(.seconds(3))
        #expect(world.lines.all == [.noTail, .notAsked] && world.time.waiting == 1 && world.reportsKept == 1, "\(world.time.waiting) waits")
        world.advance(.milliseconds(56_999))
        #expect(world.rounds == 2)
        world.advance(.milliseconds(1))
        #expect(world.rounds == 3, "60 s after the second one ended")
    }

    /// "No longer stands" and "gone", told once the try that asked has ended
    /// as late, end the report's tries with no line of their own; "still
    /// out", told late, changes nothing.
    @Test(arguments: [ReplyNoTail.movedOn, .linkGone, .requestOut])
    func aRefusalToldLateEndsTheTries(_ why: ReplyNoTail) throws {
        let world = try World()
        let (session, id) = try world.joined()
        world.answerRound()
        #expect(session.lines.next() == Link.tailRequest)
        world.advance(.seconds(2))
        #expect(world.lines.all == [.noTail] && world.reportsKept == 1)
        world.on { $0.tailed(id, 1, why) }
        #expect(world.lines.all == [.noTail], "\(world.lines.all)")
        guard why == .requestOut else { return world.expectNoTry("\(why)") }
        world.advance(.seconds(30))
        #expect(world.rounds == 2 && world.reportsKept == 1)
    }

    enum Later: String, CaseIterable { case inTheRound, inTheTail, inTheSave }

    /// A report whose first try's save did not succeed, with its second try
    /// at the step `later`; and the first one's slot.
    static func secondTry(_ world: World, _ later: Later, after save: ReplyRecordSave) throws -> (ReplyLinkSession, ReplyLinkID, ReplySlotID) {
        let (session, id, first) = try world.offered()
        world.answerSave(save)
        world.advance(.seconds(30))
        #expect(world.rounds == 2 && world.reportsKept == 1, "vacuity: the second try began")
        if later != .inTheRound {
            world.answerRound()
            #expect(session.lines.next() == Link.tailRequest && session.lines.next() == Link.tailRequest)
        }
        if later == .inTheSave { try world.sendTail(session) }
        return (session, id, first)
    }

    /// The second try goes on from `later`: it makes an offer of its own,
    /// that one's save fails, and the third try begins 60 s after that end
    /// and no sooner.
    static func expectTheSecondTryGoesOn(_ world: World, _ later: Later, _ session: ReplyLinkSession, _ save: ReplyRecordSave, _ note: String) throws {
        let told: ReplyOfferLine = save == .unconfirmed ? .notConfirmed : .notSaved
        #expect(world.lines.all == [told] && world.reportsKept == 1, "\(note): \(world.lines.all)")
        if later == .inTheRound { world.answerRound() }
        if later != .inTheSave { try world.sendTail(session) }
        #expect(world.offers.count == 2 && world.minted.all.count == 2, "\(note): \(world.offers.count) offers")
        world.answerSave(.failed, 1)
        #expect(world.lines.all == [told, .notSaved] && world.reportsKept == 1, "\(note): \(world.lines.all)")
        world.advance(.milliseconds(59_999))
        #expect(world.rounds == 2, "\(note): sooner")
        world.advance(.milliseconds(1))
        #expect(world.rounds == 3, "\(note): 60 s after the second one ended")
    }

    /// A status of the first try's slot, told once the second try has begun,
    /// changes nothing for it, whatever its code: that slot is the report's
    /// no longer.
    @Test(arguments: Later.allCases, [ReplyStatusCode.withdrawn, .answeredAtMac, .expired])
    func aStatusOfTheFirstSlotLeavesTheSecondTryAlone(_ later: Later, _ code: ReplyStatusCode) throws {
        for save in [ReplyRecordSave.unconfirmed, .failed] {
            let world = try World()
            let (session, _, first) = try Self.secondTry(world, later, after: save)
            world.on { $0.ended(first, code, reply: []) }
            try Self.expectTheSecondTryGoesOn(world, later, session, save, "\(later), \(code), \(save)")
        }
    }

    /// "Still out", told while the second try waits for no tail, before it
    /// asks for one or once its slot is minted, changes nothing for it.
    @Test(arguments: [Later.inTheRound, .inTheSave])
    func aRequestStillOutToldOutsideTheTailsWaitChangesNothing(_ later: Later) throws {
        let world = try World()
        let (session, id, _) = try Self.secondTry(world, later, after: .failed)
        world.on { $0.tailed(id, 1, .requestOut) }
        try Self.expectTheSecondTryGoesOn(world, later, session, .failed, "\(later)")
    }

    // MARK: Nothing kept, nothing owed

    /// In each of the waits the flow holds no byte of a label, a tail or a
    /// context, fetches nothing and submits nothing for the report, and no
    /// line carries one. Once the tries are over and every deletion is
    /// confirmed no pass is asked for.
    @Test func aWaitHoldsNothingAndAsksForNothing() throws {
        let world = try World()
        let (session, _) = try world.joined()
        var answered = 0
        /// Every deletion and every status that is out is answered, once.
        func answerWhatIsOut() {
            while answered < world.database.held.submitted.count {
                let operation = world.database.held.submitted[answered]
                answered += 1
                if operation.recordsToSave?.first?.recordType == ReplyWire.RecordType.offer.rawValue { continue }
                let deleted: [ModifyOperationScript.Step] = (operation.recordIDsToDelete ?? []).indices.map { .deleted($0) }
                let saved: [ModifyOperationScript.Step] = operation.recordsToSave?.isEmpty == false ? [.saved(0)] : []
                ModifyOperationScript(deleted + saved + [.batchSucceeded]).run(on: operation)
                world.settle()
            }
        }
        for (index, wait) in [30, 60, 120, 300, 300].enumerated() {
            _ = try world.offer(session)
            world.answerSave(index % 2 == 0 ? .failed : .unconfirmed, index)
            answerWhatIsOut()
            let held = world.queue.sync { ReplyOfferFlowTests.held(by: world.flow as Any) }
            #expect(!held.texts.contains { $0.contains("zz") }, "wait \(index + 1): \(held.texts)")
            #expect(held.classes.contains("ReplyRecordNames") && world.reportsKept == 1, "vacuity: \(held.classes)")
            let (asked, made) = (world.rounds, world.offers.count)
            world.advance(.milliseconds(wait * 1_000 - 1))
            #expect(world.rounds == asked && world.offers.count == made, "wait \(index + 1)")
            world.expectNoClaim("wait \(index + 1)")
            world.advance(.milliseconds(1))
        }
        #expect(world.rounds == 5 && world.offers.count == 5 && world.lines.all.last == .timeOver, "\(world.lines.all)")
        #expect(world.reportsKept == 0 && world.publishedSlots.isEmpty)
        for _ in 0..<20 {
            answerWhatIsOut()
            world.advance(.seconds(600))
        }
        let forgotten: [String] = []
        #expect(world.kept.all.last == forgotten, "\(world.kept.all)")
        let submitted = world.database.held.submitted.count
        world.advance(.seconds(100_000))
        #expect(world.time.waiting == 0 && world.rounds == 5 && world.database.held.submitted.count == submitted)
    }
}

/// F4 replies: a key that could not be read once (#429), behind the real
/// Replies controller.
@MainActor
struct ReplyOfferTriesWiringTests {
    /// The pairing key unreadable at an offer's signature and readable after
    /// it: Replies stay on, the stored switch is not written, and the
    /// report's second try is published 30 s later.
    @Test func aKeyThatWasNotReadCostsOneTryAlone() async throws {
        let world = try WiredOfferWorld()
        await world.turnOn()
        let items = world.offers.pairing.items
        let (session, _) = try world.offers.joined()
        items.setReadAnswer(.failed(status: -25308))
        _ = try world.offers.offer(session)
        items.setReadAnswer(nil)
        let refusals: [MacSignerRefusal] = [.unreadable]
        #expect(world.offers.lines.all == [.notSigned], "\(world.offers.lines.all)")
        #expect(world.offers.refusals.all.map(\.0) == refusals)
        await world.settle()
        #expect(world.controller.phase == .on && world.told.all.isEmpty && world.controller.trouble == nil)
        world.offers.advance(.milliseconds(29_999))
        #expect(world.offers.rounds == 1)
        world.offers.advance(.milliseconds(1))
        let slot = try world.offers.offer(session)
        world.offers.answerSave(.saved)
        #expect(world.offers.lines.all == [.notSigned, .published], "\(world.offers.lines.all)")
        #expect(world.offers.publishedSlots == [slot])
        await world.settle()
        #expect(world.controller.phase == .on && world.lines == [.listening], "\(world.lines)")
        #expect(world.writes == [true] && world.stored as? Bool == true, "the stored switch stays")
        #expect(world.reports.all == [.published] && world.controller.trouble == nil, "\(world.reports.all)")
        world.controller.shutdown()
    }
}

/// The locks over the offer flow's file (#388), beside the ones other suites
/// hold over it: no lock, no log and no interpolation, no comparison of a
/// label, a claim or a context (`ReplyLinkHostStructureTests`), the
/// construction pin and the reply records' names
/// (`CloudKitReplyRecordStructureTests`), and the gate's and the signer's
/// callers (`ReplyOfferValueStructureTests`).
///
/// 1. One call site each: the mint door, the tail door, the offer door, the
///    context gate and no other member of it, the offer's signature, the
///    offer's save, the round's fetch, the stop's presence and what a stop
///    record there runs. Outside the host's, the table's and this file no
///    source calls a door of the three.
///    1b (#429): a try's end is read by one function, pinned whole, at one
///    call site; a report's time is one deadline, made on one line and asked
///    on two; and a wait's one timer carries the count it was set under and
///    goes on for its own try alone.
/// 2. No reply source names the screen lock's controller, a reading of the
///    lock, a presence or biometry check, or the lid.
/// 3. No panel, Settings or iPhone source names a type of the flow's.
/// 4. The flow's codes are a closed list: the file holds one string, every
///    audit is one of its lines, and no code is built from a value.
/// 5. No member of the flow's types can hold a label, a tail or a context:
///    each type that could stands on a function's line alone.
struct ReplyOfferFlowStructureTests {
    typealias Sources = ApprovalChannelStructureTests.Sources
    typealias RecordPath = ApprovalRecordPathStructureTests
    typealias Host = ReplyLinkHostStructureTests

    static let file = "ReplyOfferFlow.swift"

    /// `rows`: each pattern's lines in the flow's file, in every scan copy,
    /// each exactly so often.
    static func failures(_ sources: Sources, _ rows: [(pattern: String, lines: [String: Int], rule: String)]) -> [String] {
        guard let flow = sources.first(where: { $0.name == file }), flow.text.contains("final class ReplyOfferFlow: @unchecked Sendable {") else {
            return ["\(file) is not read — the lock would be vacuous"]
        }
        var failures: [String] = []
        for copy in LidGuardStructureTests.constructorScanCopies(flow.text) {
            for (pattern, lines, rule) in rows { failures += RecordPath.siteFailures(pattern, in: copy, file: file, allowed: lines, rule: rule) }
        }
        return RecordPath.unique(failures)
    }

    static func added(_ sources: Sources, _ text: String, in name: String = file) -> Sources { Host.appended(sources, name, "\n" + text) }

    static func changed(_ sources: Sources, _ old: String, _ new: String) -> Sources {
        Host.mutate(sources, file) { $0.replacingOccurrences(of: old, with: new) }
    }

    // MARK: - 1. One call site each

    // AMENDED (#429, deliberate): the door's answer is read by its arms, so
    // that a refusal of the table is told from the door's nil (was: a guard).
    static let mintLine = "switch doors.host?.mint(on: link, episode: attempt.episode, shown: shown.digest) {"
    static let tailLine = "doors.host?.askTail(on: attempt.link, episode: attempt.episode)"
    static let offerEndLine = "doors.host?.offerEnded(slot, how)"
    static let gateLine = "offer(on: link, showing: ReplyOfferContext.shown(label: Array(label.utf8), tail: tail))"
    static let signLine =
        "let answer = signer.signOffer(ReplyOfferTerms(slot: slot, kind: .idle, minted: minted, expires: expires, shown: shown))"
    static let saveLine = "writer.save(offer) { [queue, weak self] save in"
    // AMENDED (#395, deliberate): the round's fetch names the replies the
    // rounds chose, and its return takes the pause and the answer beside the
    // stop's presence (was: the stop alone, both).
    static let roundLine = "database.submit(CloudKitReplyRecords.makeRoundFetchOperation(replies: replies) { [queue, weak self] stop, pause, answer in"
    static let presenceLine = "func cameBack(_ stop: StopPresence, _ pause: Duration, _ answer: ReplyRoundAnswer) {"
    static let handOverLine = "rounds.handOver(answer, for: began.replies.filter { slots[$0]?.isPublished == true }, from: began.stops)"

    static let callSites: [(pattern: String, lines: [String: Int], rule: String)] = [
        (#"\.\s*mint\s*\("#, [mintLine: 1], "the mint door is called on one line"),
        (#"\.\s*askTail\s*\("#, [tailLine: 1], "the tail door is called on one line"),
        (#"\.\s*offerEnded\s*\("#, [offerEndLine: 1], "the offer door is called on one line"),
        (#"\bReplyOfferContext\b"#, [gateLine: 1], "the gate is called on one line, and no other member of it"),
        (#"\bsignOffer\b"#, [signLine: 1], "an offer is signed on one line"),
        (#"\.\s*save\s*\("#, [saveLine: 1], "an offer is saved on one line"),
        (#"\.\s*submit\s*\("#, [roundLine: 1], "one operation is submitted here, the round's fetch"),
        (#"\bStopPresence\b"#, [presenceLine: 1], "the stop's presence is read on one line"),
        (#"\bcase\s+\.\s*stopped\b"#, ["case .stopped:": 1], "a stop record there is one arm"),
        (#"\bstopIsThere\b"#, ["private let stopIsThere: @Sendable () -> Void": 1,
                               "isStopped: @escaping @Sendable () -> Bool, stopIsThere: @escaping @Sendable () -> Void,": 1,
                               "self.stopIsThere = stopIsThere": 2, "stopIsThere()": 1], "what a stop record there runs is called on one line"),
        (#"\bisStopped\s*\("#, ["guard !isStopped() else { return waiting.forEach { end($0.link, .stopInForce) } }": 1,
                                "guard !isStopped() else { return end(link, .stopInForce) }": 1,
                                "guard !isStopped() else { return drop(slot, .stopInForce) }": 1, "entry.isPublished = !isStopped()": 1],
         "the stopped fact is read before a round, last before the door, first after it, and at the save's return"),
        // #395: each member of the rounds the flow calls, on its one line;
        // the answer, handed over once and let go once; and the return,
        // reached from the round's fetch alone.
        (#"\brounds\b"#, ["private let rounds: ReplyRounds": 1, "self.rounds = rounds": 2,
                          "desk: ReplyStatusDesk, rounds: ReplyRounds, queue: DispatchQueue, clock: @escaping @Sendable () -> ReplyClockReading, after: ReplyFlowTimer.After? = nil,": 1,
                          "return slots.values.filter(\\.isPublished).map(\\.heard).max().map { rounds.interval(sinceMintAt: $0) }": 1,
                          "guard !rounds.isPaused else { return }": 1, "let replies: [ReplySlotID] = rounds.due(published)": 1,
                          "rounds.pause(for: pause)": 1, handOverLine: 1], "each member of the rounds is called on one line"),
        (#"\banswer\b"#, [roundLine: 1, "queue.async { [weak self] in self?.cameBack(stop, pause, answer) }": 1, presenceLine: 1,
                          "defer { answer.letGo() }": 1, handOverLine: 1, signLine: 1, "switch answer {": 1],
         "a round's answer is handed over on one line and let go on one, and nothing else of it is asked"),
        (#"\bcameBack\b"#, [presenceLine: 1, "queue.async { [weak self] in self?.cameBack(stop, pause, answer) }": 1],
         "a round comes back from its own fetch alone"),
    ]

    /// `sources`: `uncutPathSources()`.
    static func callFailures(_ sources: Sources) -> [String] {
        let others: Sources = sources.filter { ![file, Host.hostFile, Host.slotsFile].contains($0.name) }
        return failures(sources, callSites)
            + Host.sites(others, #"\.\s*(?:mint|askTail|offerEnded)\s*\("#, [:], "no source but the flow's calls a door of the host's for an offer")
    }

    @Test func eachDoorAndEachStepHasOneCallSite() throws {
        let sources = try RecordPath.uncutPathSources()
        let canaries: [(String, Sources)] = [
            ("a second mint", Self.added(sources, "func zz(_ h: H, _ l: L) { _ = h.mint(on: l, episode: 1, shown: []) }")),
            ("a second tail request", Self.added(sources, "func zz(_ h: H, _ l: L) { h.askTail(on: l, episode: 1) }")),
            ("a second offer end", Self.added(sources, "func zz(_ h: H, _ s: S) { h.offerEnded(s, .notSaved) }")),
            ("a second gate", Self.added(sources, "let zz = ReplyOfferContext.shown(label: [], tail: [])")),
            ("another member of the gate", Self.changed(sources, "ReplyOfferContext.shown(label:", "ReplyOfferContext.context(of: tail) as Any; _ = (label:")),
            ("a second signature", Self.added(sources, "func zz(_ s: MacSigner, _ t: T) { _ = s.signOffer(t) }")),
            ("a second save", Self.added(sources, "func zz(_ w: W, _ o: O) { w.save(o) { _ in } }")),
            ("a second round", Self.added(sources, "func zz(_ d: D) { d.submit(CloudKitReplyRecords.makeRoundFetchOperation(replies: []) { _, _, _ in }) }")),
            // AMENDED (#395, deliberate): the same plant under its true name
            // (was: "a reply named in the round").
            ("a name the rounds did not choose", Self.changed(sources, "makeRoundFetchOperation(replies: replies)", "makeRoundFetchOperation(replies: Array(slots.keys))")),
            // #395: the replies of a round.
            ("the hand-over before the count is compared", Self.changed(sources, "        let served: [Attempt]",
                                                                        "        rounds.handOver(answer, for: began.replies, from: began.stops)\n        let served: [Attempt]")),
            ("the hand-over with the stop unread", Self.changed(sources, "                served.forEach { end($0.link, .stopUnread) }\n",
                                                               "                served.forEach { end($0.link, .stopUnread) }\n                \(Self.handOverLine)\n")),
            ("the answer not let go", Self.changed(sources, "        defer { answer.letGo() }\n", "")),
            ("a second hand-over", Self.changed(sources, "                \(Self.handOverLine)\n", "                \(Self.handOverLine)\n                \(Self.handOverLine)\n")),
            ("the pause not taken in", Self.changed(sources, "        rounds.pause(for: pause)\n", "")),
            ("a record taken by the flow", Self.changed(sources, "        defer { answer.letGo() }\n", "        defer { answer.letGo() }\n        _ = answer.take(zzSlot)\n")),
            ("a round that comes back from elsewhere", Self.added(sources, "func zz(_ f: F, _ a: A) { f.cameBack(.absent, .zero, a) }")),
            ("a second reading of the stop", Self.added(sources, "func zz(_ s: StopPresence) -> Bool { s == .stopped }")),
            ("what a stop runs, run again", Self.changed(sources, "            case .unreached:\n", "            case .unreached:\n                stopIsThere()\n")),
            ("the stopped fact unread before a round", Self.changed(sources, "        guard !isStopped() else { return waiting.forEach { end($0.link, .stopInForce) } }\n", "")),
            ("the mint door called by the desk", Self.added(sources, "func zz(_ h: H, _ l: L) { _ = h.mint(on: l, episode: 1, shown: []) }", in: "ReplyStatusDesk.swift")),
            ("the tail door called by the app", Self.added(sources, "func zz(_ h: H, _ l: L) { h.askTail(on: l, episode: 1) }", in: "NapCatApp.swift")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.added(sources, "enum ZZ { static let mintCount = 0, saved = 1, submitted = 2, signOffers = 3, stopIsThereNow = 4 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never host.mint(on:), never signOffer(t)"))),
        ]
        Host.expectCanaries(sources, Self.callFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 1b. The tries

    /// #429: what follows a try's end, whole: one arm for each end, and no
    /// `default`.
    static let decideWhole: String = [
        "} static func isTriedAgain(after end: ReplyTryEnd) -> Bool {", "switch end {",
        "case .told(.stopUnread), .told(.noTail): true", "case .told(.notConfirmed), .told(.notSaved), .told(.nameTaken): true",
        "case .told(.published), .told(.replaced), .told(.overtaken), .told(.stopInForce), .told(.stopThere): false",
        "case .told(.notAsked), .told(.nothingShown), .told(.notMinted), .told(.endedFirst), .told(.notSigned): false",
        "case .told(.timeOver), .told(.slept), .told(.lookUnread): false",
        "case .notAsked(.requestOut): true", "case .notAsked(.movedOn), .notAsked(.linkGone): false",
        "case .notMinted(.shownDigest), .notMinted(.wallClock), .notMinted(.linkHasSlot), .notMinted(.tableFull): true",
        "case .notMinted(.linkTooSoon), .notMinted(.linkHourly), .notMinted(.hourly), .notMinted(.lifetime), .notMinted(.slotID): true",
        "case .notSigned(let refusal): refusal == .unreadable",
        "case .ended(.withdrawn, raised: .notConfirmed?): true",
        "case .ended(.withdrawn, raised: .notSaved?), .ended(.withdrawn, raised: nil): false",
        "case .ended(.delivered, raised: _), .ended(.unconfirmed, raised: _), .ended(.notDelivered, raised: _): false",
        "case .ended(.answeredAtMac, raised: _), .ended(.expired, raised: _), .ended(.refused, raised: _): false",
        "}", "}",
    ].joined(separator: " ")
    /// Read with every whole pin (`DecisionSinkStructureTests`).
    static let pins: [DecisionSinkStructureTests.WholePin] = [(file, #"\bfunc\s+isTriedAgain\b"#, decideWhole)]

    static let deadlineLine = "deadline: ReplyDeadline(minted: reading, lifetimeSeconds: Self.reportSeconds))"
    static let tryBeginLine = "if let over = attempt.deadline.end(at: clock()) { return end(link, over == .slept ? .slept : .timeOver) }"
    static let tryTimerLine = "return after(rest) { [weak self] in self?.awaitTry(link, number, under: count) }"
    static let tryGuardLine =
        "guard let attempt = attempts[link], attempt.number == number, case .resting(let ended) = attempt.step else { return }"
    static let trySites: [(pattern: String, lines: [String: Int], rule: String)] = [
        (#"\bisTriedAgain\b"#, ["static func isTriedAgain(after end: ReplyTryEnd) -> Bool {": 1,
                                "guard Self.isTriedAgain(after: end), !hasMoved(from: attempt.stops) else {": 1],
         "a try's end is read in one place, beside the count its report was taken in under"),
        (#"\btryWaits\b"#, ["static let tryWaits: [Duration] = [.seconds(30), .seconds(60), .seconds(120), .seconds(300)]": 1,
                            "if let rest = rest(of: Self.tryWaits[min(attempt.ended, Self.tryWaits.count) - 1], since: ended) {": 2],
         "the four waits are named once and used on one line"),
        (#"\breportSeconds\b"#, ["static let reportSeconds = 600": 1, deadlineLine: 1], "a report's time is named once and used on one line"),
        (#"\bReplyDeadline\b"#, ["let deadline: ReplyDeadline": 1, deadlineLine: 1], "a report's deadline is made on one line and held as a constant"),
        (#"\bdeadline\b"#, ["let deadline: ReplyDeadline": 1, deadlineLine: 1, tryBeginLine: 2],
         "a report's deadline is asked on two lines: as a try begins, and before the last reads and the mint door"),
        (#"\bawaitTry\b"#, ["private func awaitTry(_ link: ReplyLinkID, _ number: Int, under count: Int) {": 1,
                            "awaitTry(link, attempt.number, under: attempt.stops)": 1, tryTimerLine: 1],
         "a wait's timer is asked for on one line, with the count of stops it was set under"),
        (#"\.\s*resting\s*\(\s*let\b"#, [tryGuardLine: 1], "a wait's timer goes on for the try it was set for alone, and only while that try's wait lasts"),
        (#"\bkind\b"#, [signLine: 1], "an offer has one kind, on one line"),
    ]

    /// `sources`: `uncutPathSources()`. The second deadline line stands right
    /// before the last two reads, and those right before the door.
    static func tryFailures(_ sources: Sources) -> [String] {
        var found: [String] = failures(sources, trySites) + DecisionSinkStructureTests.wholeFailures(sources, pins)
        let last: String = [tryBeginLine, "guard let stops = doors.stops else { return end(link, .overtaken) }",
                            "guard !isStopped() else { return end(link, .stopInForce) }", mintLine].joined(separator: " ")
        let first: String = ["guard doors.stops?.all == attempt.stops else { return end(link, .overtaken) }", tryBeginLine, "retract()",
                             "attempts[link]?.step = .forRound", "beginRound()"].joined(separator: " ")
        let text: String = MenuPanelStructureTests.flat(RecordPath.text(file, in: sources))
        for block in [first, last] where ApprovalChannelStructureTests.count(block, in: text) != 1 {
            found.append("a report's time is asked before the stop is read and before the mint door, in one block each: \(block)")
        }
        return found
    }

    @Test func aTrysEndIsReadOnceAndItsWaitCarriesTheCount() throws {
        let sources = try RecordPath.uncutPathSources()
        let asked: String = "        \(Self.tryBeginLine)\n"
        let canaries: [(String, Sources)] = [
            ("a default arm in the reading of a try's end", Self.changed(sources, "        case .told(.timeOver), .told(.slept), .told(.lookUnread): false\n", "        default: false\n")),
            ("an end read as another", Self.changed(sources, ".told(.stopUnread), .told(.noTail): true", ".told(.stopUnread), .told(.noTail), .told(.stopThere): true")),
            ("a second reading of a try's end", Self.added(sources, "func zz(_ e: ReplyTryEnd) -> Bool { ReplyOfferFlow.isTriedAgain(after: e) }")),
            ("the count not compared as a wait is set", Self.changed(sources, "guard Self.isTriedAgain(after: end), !hasMoved(from: attempt.stops) else {", "guard Self.isTriedAgain(after: end) else {")),
            ("a wait of its own", Self.changed(sources, "Self.tryWaits[min(attempt.ended, Self.tryWaits.count) - 1]", ".seconds(1)")),
            ("a longer list of waits", Self.changed(sources, ".seconds(120), .seconds(300)]", ".seconds(120), .seconds(300), .seconds(900)]")),
            ("another bound", Self.changed(sources, "static let reportSeconds = 600", "static let reportSeconds = 1_200")),
            ("a second deadline", Self.added(sources, "func zz(_ r: ReplyClockReading) -> ReplyDeadline { ReplyDeadline(minted: r, lifetimeSeconds: 600) }")),
            ("a deadline that can change", Self.changed(sources, "        let deadline: ReplyDeadline\n", "        var deadline: ReplyDeadline\n")),
            ("the time not asked before the stop is read", Self.changed(sources, asked + "        retract()\n", "        retract()\n")),
            ("the time not asked before the door", Self.changed(sources, asked + "        guard let stops", "        guard let stops")),
            ("the time asked after the last reads", Self.changed(sources, asked + "        guard let stops = doors.stops else { return end(link, .overtaken) }\n",
                                                                 "        guard let stops = doors.stops else { return end(link, .overtaken) }\n" + asked)),
            ("a second timer", Self.added(sources, "extension ReplyOfferFlow { func zz(_ l: ReplyLinkID) { awaitTry(l, 1, under: 0) } }")),
            ("a timer without the count", Self.changed(sources, "self?.awaitTry(link, number, under: count)", "self?.awaitTry(link, number, under: self?.doors.stops?.all ?? 0)")),
            ("a timer that goes on for another try", Self.changed(sources, "attempts[link], attempt.number == number, case .resting(let ended)", "attempts[link], case .resting(let ended)")),
            ("another kind", Self.changed(sources, "kind: .idle", "kind: .zz")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.added(sources, "enum ZZ { static let tryWaitsSeen = 0, reportSecondsLeft = 1, deadlines = 2, kinds = 3 }")),
        ]
        Host.expectCanaries(sources, Self.tryFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 2. No screen, no lid, no presence

    static let replySources: [String] = [
        "CloudKitReplyRecords.swift", "RepliesController.swift", "RepliesPolicy.swift", "ReplyClock.swift", "ReplyLinkHost.swift",
        // AMENDED (#395, deliberate): and the reply rounds' (was: the
        // eleven others).
        "ReplyOfferContext.swift", file, "ReplyRecordNames.swift", roundsFile, "ReplySlots.swift", "ReplyStatusDesk.swift", "ReplyVerifier.swift",
    ]
    static let roundsFile = "ReplyRounds.swift"

    /// Whether a source is one of the reply sources by its name.
    static func isReplySource(_ name: String) -> Bool {
        name.hasPrefix("Reply") || name.hasPrefix("Replies") || name == "CloudKitReplyRecords.swift"
    }

    static let screenNames = #"\bScreenLock\w*|\b[lL]idLock\w*|\bLockOrigin\b|\bLidState\w*|\blidState\w*|\bLidGuardController\b|\w*Clamshell\w*"#
        + #"|\b\w*CGS(?:ession)?\w*|\bscreenIsLocked\w*|\bisScreenLocked\w*|\bLAContext\b|\bLocalAuthentication\b|\bLAPolicy\b|\bevaluatePolicy\b"#
        + #"|\b[bB]iometry\w*|\buserPresence\b|\bCGEventSource\w*|\bsecondsSinceLastEventType\b"#

    /// `sources`: `uncutPathSources()`.
    static func screenFailures(_ sources: Sources) -> [String] {
        let replies: Sources = sources.filter { isReplySource($0.name) }
        let named: Set<String> = Set(replies.map(\.name))
        var failures: [String] = named == Set(replySources) ? [] : ["the reply sources are \(named.sorted())"]
        failures += Host.sites(replies, screenNames, [:], "no reply source reads the screen's lock, the lid or whether anyone is there")
        return failures
    }

    @Test func noReplySourceReadsTheScreenOrTheLid() throws {
        let sources = try RecordPath.uncutPathSources()
        let canaries: [(String, Sources)] = [
            ("the lock's controller", "let zz: ScreenLockController? = nil"), ("a lock-state reading", "let zz = CGSessionCopyCurrentDictionary()"),
            ("the lock's state by its reader", "func zz(_ m: M) -> Bool { m.screenIsLocked(in: nil) }"), ("a presence check", "let zz = LAContext()"),
            ("a biometry check", "func zz(_ c: C) -> Bool { c.biometryType == .none }"), ("a policy asked", "func zz(_ c: C) { c.evaluatePolicy(.p) }"),
            ("the lid", "let zz: LidStateSource? = nil"), ("the lid's lock", "let zz = LidLockPolicy.self"),
        ].map { ($0.0, Self.added(sources, $0.1)) } + [
            ("the lock's controller in the rounds", Self.added(sources, "let zz: ScreenLockController? = nil", in: Self.roundsFile)),
        ]
        let controls: [(String, Sources)] = [
            ("another source", Self.added(sources, "let zz: ScreenLockController? = nil", in: "MenuStateModel.swift")),
        ]
        Host.expectCanaries(sources, Self.screenFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 3. No screen of the app's names the flow

    /// The panel's and the Settings window's sources, and the iPhone app's.
    static let panelFiles: [String] = [
        "MenuContentView.swift", "MenuPanelVariants.swift", "MenuPanelView.swift", "MenuStateModel.swift", "PairingSheet.swift",
        "SettingsContent.swift", "SettingsPanes.swift", "SettingsWindowController.swift", "StatusItemController.swift",
    ]

    static func phoneSources() throws -> Sources {
        let root = LidGuardStructureTests.repoRoot().appendingPathComponent("ios/NapCatPhone/NapCatPhone")
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.map {
            ("ios/" + $0.lastPathComponent, LidGuardStructureTests.wholeLineCommentsRemoved(try String(contentsOf: $0, encoding: .utf8)))
        }
    }

    /// `sources`: `uncutPathSources()` with `phoneSources()`.
    static func panelFailures(_ sources: Sources) -> [String] {
        let screens: Sources = sources.filter { panelFiles.contains($0.name) || $0.name.hasPrefix("ios/") }
        var failures: [String] = screens.count > panelFiles.count + 5 ? [] : ["the app's screens are not read: \(screens.map(\.name))"]
        // AMENDED (#395, deliberate): and the rounds' two types (was: the
        // flow's three).
        failures += Host.sites(screens, #"\bReplyOffer(?:Flow|Doors|Line)\b|\bReplyRounds\b|\bReplyRoundLine\b"#, [:],
                               "no panel, Settings or iPhone source names the offer flow or its rounds")
        return failures
    }

    @Test func noScreenNamesTheFlow() throws {
        let sources: Sources = try RecordPath.uncutPathSources() + Self.phoneSources()
        let phone = try #require(sources.first { $0.name.hasPrefix("ios/") }?.name)
        let canaries: [(String, Sources)] = [
            ("the flow in a Settings pane", Self.added(sources, "let zz: ReplyOfferFlow? = nil", in: "SettingsPanes.swift")),
            ("a code of the flow's in the panel", Self.added(sources, "let zz = ReplyOfferLine.published", in: "MenuPanelView.swift")),
            ("the rounds in a Settings pane", Self.added(sources, "let zz: ReplyRounds? = nil", in: "SettingsPanes.swift")),
            ("the flow in the iPhone app", Self.added(sources, "let zz: ReplyOfferFlow? = nil", in: phone)),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain it", Self.added(sources, "let replyOfferFlows = 0, zzReplyOfferLine = 1", in: "SettingsPanes.swift")),
        ]
        Host.expectCanaries(sources, Self.panelFailures, canaries: canaries, controls: controls)
    }

    /// No source of the alert lane names a reply type: an alert holds
    /// nothing of an offer.
    static func alertFailures(_ sources: Sources) -> [String] {
        let lane: Sources = sources.filter { $0.name.hasPrefix("FinishAlert") }
        var failures: [String] = lane.count == 2 ? [] : ["the alert lane's two files are not read: \(lane.map(\.name))"]
        failures += Host.sites(lane, #"\bRepl(?:y|ies)[A-Z]\w*"#, [:], "no source of the alert lane names a reply type")
        return failures
    }

    @Test func noAlertNamesAReplyType() throws {
        let sources = try RecordPath.uncutPathSources()
        let canaries: [(String, Sources)] = [
            ("an offer in the alert's policy", Self.added(sources, "let zz: ReplyOfferShown? = nil", in: "FinishAlertPolicy.swift")),
            ("the Replies controller in the alert's", Self.added(sources, "let zz: RepliesController? = nil", in: "FinishAlertController.swift")),
        ]
        let controls: [(String, Sources)] = [
            ("words that only contain it", Self.added(sources, "let replyCount = 0, zzReplyOffer = 1, replies = 2", in: "FinishAlertPolicy.swift")),
        ]
        Host.expectCanaries(sources, Self.alertFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 4. A closed list of codes

    static let codeLine = #"var code: String { "reply.flow." + rawValue }"#
    // AMENDED (#429, deliberate): a look's own line, and a try's end that has
    // had its line tells none (was: the mint's no beside them).
    static let auditSites: [String: Int] = [
        "private let audit: @Sendable (ReplyOfferLine) -> Void": 1,
        "refused: @escaping @Sendable (MacSignerRefusal) -> Void, audit: @escaping @Sendable (ReplyOfferLine) -> Void) {": 1,
        "self.audit = audit": 2, "guard let stops = doors.stops else { return audit(.overtaken) }": 1,
        "if served.isEmpty { audit(.lookUnread) }": 1,
        "audit(entry.isPublished ? .published : .stopInForce)": 1, "if hasALine { audit(line) }": 1, "audit(line)": 2,
    ]
    // AMENDED (#429, deliberate): and the try's end that is told by a line
    // (was: without it).
    static let lineSites: [String: Int] = [
        "enum ReplyOfferLine: String, CaseIterable, Sendable {": 1, "private let audit: @Sendable (ReplyOfferLine) -> Void": 1,
        "refused: @escaping @Sendable (MacSignerRefusal) -> Void, audit: @escaping @Sendable (ReplyOfferLine) -> Void) {": 1,
        "case told(ReplyOfferLine)": 1, "private func end(_ link: ReplyLinkID, _ line: ReplyOfferLine, _ how: ReplyTryEnd? = nil) {": 1,
        "private func drop(_ slot: ReplySlotID, _ line: ReplyOfferLine, _ how: ReplyTryEnd? = nil) {": 1,
        "private func delete(_ slot: ReplySlotID, _ line: ReplyOfferLine) {": 1,
    ]

    /// `sources`: `uncutPathSources()`.
    static func codeFailures(_ sources: Sources) -> [String] {
        failures(sources, [
            ("\"", [codeLine: 2], "the flow's file holds one string, its codes' prefix"),
            (#"\baudit\b"#, auditSites, "every audit is a line of the closed list"),
            (#"\bReplyOfferLine\b"#, lineSites, "no line is made from a value"),
            (#"\brawValue\b"#, [codeLine: 1], "no code is made from a value"),
        ])
    }

    @Test func theFlowsCodesAreAClosedList() throws {
        let sources = try RecordPath.uncutPathSources()
        let canaries: [(String, Sources)] = [
            ("a code built from a slot", Self.added(sources, "func zz(_ s: ReplySlotID) -> ReplyOfferLine? { ReplyOfferLine(rawValue: s.hex) }")),
            ("a code with a value", Self.changed(sources, Self.codeLine, "var code: String { \"reply.flow.\" + rawValue + zz }")),
            ("a second text", Self.added(sources, "let zz = \"zz\"")),
            ("an audit of a value", Self.changed(sources, "audit(.lookUnread)", "audit(zzLine(link))")),
            ("an audit handed on", Self.added(sources, "func zz(_ a: (ReplySlotID) -> Void, _ s: ReplySlotID) { let audit = a; audit(s) }")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Self.added(sources, "enum ZZ { static let audits = 0, replyOfferLines = 1, rawValues = 2 }")),
        ]
        Host.expectCanaries(sources, Self.codeFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 5. Nothing shown is a member

    /// Each line of the flow's file naming a type that can hold a label, a
    /// tail or a context: the codes' own two, and functions' parameters.
    // AMENDED (#429, deliberate): the tail's function takes why there is none
    // too (was: a label and a tail alone).
    static let shownSites: [(pattern: String, lines: [String: Int], rule: String)] = [
        (#"\b(?:String|Substring|Character|Data|NSData|NSString|Any|AnyObject)\b"#,
         ["enum ReplyOfferLine: String, CaseIterable, Sendable {": 1, codeLine: 1,
          "func tailed(_ link: ReplyLinkID, _ episode: Int, _ why: ReplyNoTail?, label: String, tail: [UInt8]) {": 1], "no member of the flow's is a text"),
        (#"\bUInt8\b"#, ["func tailed(_ link: ReplyLinkID, _ episode: Int, _ why: ReplyNoTail?, label: String, tail: [UInt8]) {": 1,
                         "func ended(_ slot: ReplySlotID, _ code: ReplyStatusCode, reply: [UInt8]) {": 1], "no member of the flow's is a run of bytes"),
        (#"\bReplyOffer(?:Shown|Terms)\b"#, ["func offer(on link: ReplyLinkID, showing shown: ReplyOfferShown?) {": 1,
                                             "func signInTurn(_ slot: ReplySlotID, minted: Int, expires: Int, _ shown: ReplyOfferShown) {": 1, signLine: 1],
         "no member of the flow's is what an offer shows"),
        (#"\bSigned\w+\b"#, ["private func submit(_ offer: SignedReplyOffer, from count: Int) {": 1], "no member of the flow's is a signed value"),
    ]

    static func shownFailures(_ sources: Sources) -> [String] { failures(sources, shownSites) }

    @Test func noMemberOfTheFlowsCanHoldWhatIsShown() throws {
        let sources = try RecordPath.uncutPathSources()
        let anchor = "    private var reports = 0\n"
        #expect(RecordPath.text(Self.file, in: sources).contains(anchor), "vacuity: the canaries' anchor")
        func member(_ line: String) -> Sources { Self.changed(sources, anchor, anchor + "    " + line + "\n") }
        let canaries: [(String, Sources)] = [
            ("a label kept", member("private var lastLabel: String?")), ("a tail kept", member("private var tails: [ReplyLinkID: [UInt8]] = [:]")),
            ("a shown value kept", member("private var shown: ReplyOfferShown?")), ("a signed offer kept", member("private var offers: [SignedReplyOffer] = []")),
            ("the terms kept", member("private var terms: ReplyOfferTerms?")), ("anything kept", member("private var last: Any?")),
        ]
        let controls: [(String, Sources)] = [("a count kept", member("private var tails: Int = 0"))]
        Host.expectCanaries(sources, Self.shownFailures, canaries: canaries, controls: controls)
    }

    // AMENDED (#395, deliberate): the flow holds the rounds, and for when the
    // next look is asked for (was: whether one is).
    /// The flow's three types print and reflect as their names and members,
    /// a code as its own word: none has a member to show a claim by.
    @Test func theFlowsTypesPrintNoClaim() throws {
        let world = try ReplyOfferWorld()
        #expect(String(describing: world.flow!) == "NapCat.ReplyOfferFlow" && String(describing: world.doors) == "NapCat.ReplyOfferDoors")
        #expect(String(describing: ReplyOfferLine.notMinted) == "notMinted")
        let members: [String] = Mirror(reflecting: world.flow!).children.compactMap(\.label)
        let expected: [String] = ["doors", "database", "names", "signer", "writer", "desk", "rounds", "queue", "clock", "after", "isStopped",
                                  "stopIsThere", "refused", "audit", "reports", "attempts", "mints", "round", "roundBegan", "lookAsked", "slots"]
        #expect(members == expected, "\(members)")
    }
}
