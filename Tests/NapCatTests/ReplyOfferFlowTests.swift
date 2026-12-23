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
    let refusals = ApprovalsInbox<(MacSignerRefusal, Bool)>()
    let minted = ApprovalsInbox<ReplySlotID>()
    let kept = ApprovalsInbox<[String]>()
    /// Held to the row's end: a session let go of closes its link.
    private let sessions = ApprovalsInbox<ReplyLinkSession>()
    /// How often what a stop record there runs was run.
    let founds = ApprovalsInbox<Void>()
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

    init(paired: Bool = true, starts: Bool = true) throws {
        link = try ReplyLinkWorld(start: false)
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
        let (slept, ahead, onKeep, kept) = (slept, ahead, onKeep, kept)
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
        names = ReplyRecordNames(stored: nil, database: database, queue: queue, clock: clock, after: { time.after($0, $1) }, keep: {
            kept.put($0)
            steps.put("kept")
            onKeep.pass(())
        }, stillKept: { _ in })
        if starts { precondition(makeHost(halted: { _ in }).start(), "the scratch host must listen") }
    }

    /// The writer, the signer, the desk, the flow and the host, in that
    /// order, over the world's one database, names' store and queue.
    func makeHost(halted: @escaping @Sendable (ReplyLinkHost.Halt) -> Void) -> ReplyLinkHost {
        let (queue, link, pairing, doors, steps, time, key) = (queue, link, pairing, doors, steps, time, key)
        let (stopped, isDeaf, onSign, onMint, onFact) = (stopped, isDeaf, onSign, onMint, onFact)
        let (lines, deskLines, refusals, minted, founds) = (lines, deskLines, refusals, minted, founds)
        let after: ReplyFlowTimer.After = { time.after($0, $1) }
        let refused: @Sendable (MacSignerRefusal) -> Void = { refusals.put(($0, DispatchQueue.getSpecific(key: key) == true)) }
        let writer = ReplyRecordWriter(database: database)
        let signer = MacSigner(keys: pairing.keys, enclave: InterruptedMacEnclave(inner: pairing.enclave) { onSign.pass(()) }, audit: { _ in })
        let desk = ReplyStatusDesk(signer: signer, writer: writer, queue: queue, clock: clock, after: after,
                                   noStatusCount: { doors.noStatusCount }, refused: refused, audit: { deskLines.put($1) })
        let flow = ReplyOfferFlow(doors: doors, database: database, names: names, signer: signer, writer: writer, desk: desk, queue: queue,
                                  clock: clock, after: after,
                                  isStopped: {
                                      onFact.pass(())
                                      return stopped.value
                                  },
                                  stopIsThere: {
                                      founds.put(())
                                      stopped.value = true
                                  },
                                  refused: refused, audit: { lines.put($0) })
        self.flow = flow
        let (idles, tails, statuses, halts, audits) = (link.idles, link.tails, link.statuses, link.halts, link.audits)
        // Each hand-over comes before the row is told of it.
        let host = ReplyLinkHost(
            socketPath: link.socketPath, keys: pairing.keys, lifetime: { Self.life },
            idle: { id, episode in
                if !isDeaf.value { queue.async { flow.reported(id, episode) } }
                idles.put(id, episode)
            },
            tail: { id, episode, label, text in
                queue.async { flow.tailed(id, episode, label: label, tail: text) }
                tails.put(Link.Tail(link: id, episode: episode, label: label, text: text))
            },
            status: { slot, code, reply in
                queue.async { flow.ended(slot, code, reply: reply) }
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

    /// CloudKit's part on the `index`th round, the last when nil.
    func answerRound(_ stop: DecisionFetchScript.StopAnswer = .absent, _ index: Int? = nil) {
        let rounds = database.held.fetched
        guard let round = index.map({ rounds[$0] }) ?? rounds.last else { Issue.record("no round is out"); return }
        DecisionFetchScript([.batchSucceeded], stop: stop).run(on: round)
        settle()
    }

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

    /// CloudKit's part on the `index`th offer's save.
    func answerSave(_ save: ReplyRecordSave, _ index: Int = 0) {
        let saves = database.held.submitted.filter { $0.recordsToSave?.first?.recordType == ReplyWire.RecordType.offer.rawValue }
        guard saves.indices.contains(index) else { Issue.record("no save \(index) is out"); return }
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
    var signatures: Int { pairing.enclave.signCount }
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

    /// No label and no byte of a tail in a line, a record name, a stored
    /// value or a file.
    func expectNoClaim(_ note: String) {
        let told: [String] = link.audits.all + lines.all.map(\.code) + deskLines.all.map(\.code)
        let recordNames: [String] = database.held.submitted.flatMap { operation in
            (operation.recordsToSave ?? []).map(\.recordID.recordName) + (operation.recordIDsToDelete ?? []).map(\.recordName)
        }
        for text in told + recordNames + kept.all.flatMap({ $0 }) + link.folderEntries {
            #expect(!text.contains("zz"), "\(note): \(text)")
        }
        #expect(link.folderEntries.allSatisfy { $0 == "link.sock" }, "\(note): \(link.folderEntries)")
    }
}

/// F4 replies: the offer flow (#388), over a real host and the parts it is
/// joined to: each condition of a mint, what comes between the mint and the
/// signature, one value from the gate to the record, each refusal and each
/// save's outcome, a stop asked at each step, the round's rhythm, the two
/// waits across a sleep, and that one report leads to at most one offer.
@Suite struct ReplyOfferFlowTests {
    typealias World = ReplyOfferWorld
    typealias Link = ReplyLinkWorld
    typealias Names = ReplyRecordNamesTests
    typealias Fixtures = ReplyFixtures

    // MARK: Before the door

    enum Missing: String, CaseIterable {
        case stopThere, stopUnread, roundBefore, noTail, tailLate, tailOfAnotherReport, nothingShown, stopInForce
    }

    /// Each condition of a mint, missing by itself: the door is not called,
    /// nothing is minted, signed, remembered or submitted, and one closed
    /// code says why.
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
            world.advance(.seconds(3_600))
            #expect(world.lines.all == [.replaced, line], "\(world.lines.all)")
            #expect(world.doorCalls == 0 && world.signatures == 0 && world.database.held.submitted.isEmpty)
            return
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
        world.expectNothingOffered(line, missing.rawValue)
    }

    enum Refusal: String, CaseIterable {
        case notRunning, noLink, notIdle, linkHasSlot, tableFull, linkHourly, hourly
    }

    /// The door's nil, and each refusal of the table a report can meet: one
    /// closed code, and nothing is signed, remembered or submitted.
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
            _ = try #require(world.link.door(try world.report(session)))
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
            try world.report(session)
        case .hourly:
            for index in 0..<3 { _ = try useUp(20, "zz-claim-\(index)") }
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

    /// Each of the signer's refusals: the slot ends with no status, one
    /// closed code, the same for each; nothing is remembered or submitted;
    /// and the refusal's value goes to the one sink, once, on the flow's
    /// queue.
    @Test(arguments: MacSignerRefusal.allCases)
    func eachRefusedSignatureEndsTheSlotWithNoStatus(_ refusal: MacSignerRefusal) throws {
        let world = try World(paired: refusal != .noPairing)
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
        let (session, _) = try world.joined()
        world.answerRound()
        try world.sendTail(session)
        let slot = try #require(world.minted.next())
        #expect(world.ends == [Link.ended(slot, .withdrawn, "offer.notSaved")], "\(world.ends)")
        #expect(world.link.statuses.all.isEmpty && world.deskLines.all.isEmpty, "no status")
        #expect(world.refusals.all.map(\.0) == [refusal] && world.refusals.all.allSatisfy(\.1), "\(world.refusals.all)")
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
        world.advance(.seconds(World.life + 600))
        #expect(world.deletions.last == Names.allThree(slot) && world.offers.count == 1 && world.rounds == 1)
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
            world.advance(.seconds(2))
            world.expectNothingOffered(.noTail, "the door is not called")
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

    // MARK: One report, one offer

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

    /// A tail handed over twice for one report makes one offer.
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
        world.advance(.seconds(3_600))
        #expect(world.doorCalls == 1 && world.rounds == 1 && world.offers.count == 1)
        #expect(world.lines.all == [.notSaved], "\(world.lines.all)")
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
    /// the link: no tail comes, and the report ends with its one code.
    @Test func aRefusedTailRequestEndsTheReport() throws {
        let world = try World()
        let (session, _) = try world.joined()
        world.answerRound()
        #expect(session.lines.next() == Link.tailRequest)
        world.advance(.seconds(3))
        try world.report(session)
        world.answerRound()
        #expect(world.link.audits.all.last == "reply.tail.door.requestOut", "\(world.link.audits.all)")
        world.advance(.seconds(2))
        #expect(world.lines.all == [.noTail, .noTail] && world.doorCalls == 0, "\(world.lines.all)")
        #expect(session.lines.all == [Link.tailRequest])
        world.expectNoClaim("one request at a time")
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

    /// Every text and every run of bytes `value` holds, however deep: but
    /// for the host's and the database's own, which the flow only reaches.
    /// With the names of the classes it went through.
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
        #expect(Set(codes).count == codes.count && codes.count == 14)
        for code in codes {
            #expect(code.range(of: #"^reply\.flow\.[A-Za-z]+$"#, options: .regularExpression) != nil, "\(code)")
        }
        #expect(!codes.contains { ReplyStatusLine.allCases.map(\.code).contains($0) })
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

    static let mintLine =
        "guard case .minted(let slot, let minted, let expires)? = doors.host?.mint(on: link, episode: attempt.episode, shown: shown.digest) else {"
    static let tailLine = "doors.host?.askTail(on: attempt.link, episode: attempt.episode)"
    static let offerEndLine = "doors.host?.offerEnded(slot, how)"
    static let gateLine = "offer(on: link, showing: ReplyOfferContext.shown(label: Array(label.utf8), tail: tail))"
    static let signLine =
        "let answer = signer.signOffer(ReplyOfferTerms(slot: slot, kind: .idle, minted: minted, expires: expires, shown: shown))"
    static let saveLine = "writer.save(offer) { [queue, weak self] save in"
    static let roundLine = "database.submit(CloudKitReplyRecords.makeRoundFetchOperation(replies: []) { [queue, weak self] stop, _ in"
    static let presenceLine = "private func cameBack(_ stop: StopPresence) {"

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
            ("a second round", Self.added(sources, "func zz(_ d: D) { d.submit(CloudKitReplyRecords.makeRoundFetchOperation(replies: []) { _, _ in }) }")),
            ("a reply named in the round", Self.changed(sources, "makeRoundFetchOperation(replies: [])", "makeRoundFetchOperation(replies: Array(slots.keys))")),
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

    // MARK: - 2. No screen, no lid, no presence

    static let replySources: [String] = [
        "CloudKitReplyRecords.swift", "RepliesController.swift", "RepliesPolicy.swift", "ReplyClock.swift", "ReplyLinkHost.swift",
        "ReplyOfferContext.swift", file, "ReplyRecordNames.swift", "ReplySlots.swift", "ReplyStatusDesk.swift", "ReplyVerifier.swift",
    ]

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
        ].map { ($0.0, Self.added(sources, $0.1)) }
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
        failures += Host.sites(screens, #"\bReplyOffer(?:Flow|Doors|Line)\b"#, [:], "no panel, Settings or iPhone source names the offer flow")
        return failures
    }

    @Test func noScreenNamesTheFlow() throws {
        let sources: Sources = try RecordPath.uncutPathSources() + Self.phoneSources()
        let phone = try #require(sources.first { $0.name.hasPrefix("ios/") }?.name)
        let canaries: [(String, Sources)] = [
            ("the flow in a Settings pane", Self.added(sources, "let zz: ReplyOfferFlow? = nil", in: "SettingsPanes.swift")),
            ("a code of the flow's in the panel", Self.added(sources, "let zz = ReplyOfferLine.published", in: "MenuPanelView.swift")),
            ("the flow in the iPhone app", Self.added(sources, "let zz: ReplyOfferFlow? = nil", in: phone)),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain it", Self.added(sources, "let replyOfferFlows = 0, zzReplyOfferLine = 1", in: "SettingsPanes.swift")),
        ]
        Host.expectCanaries(sources, Self.panelFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 4. A closed list of codes

    static let codeLine = #"var code: String { "reply.flow." + rawValue }"#
    static let auditSites: [String: Int] = [
        "private let audit: @Sendable (ReplyOfferLine) -> Void": 1,
        "refused: @escaping @Sendable (MacSignerRefusal) -> Void, audit: @escaping @Sendable (ReplyOfferLine) -> Void) {": 1,
        "self.audit = audit": 2, "guard let stops = doors.stops else { return audit(.overtaken) }": 1, "return audit(.notMinted)": 1,
        "audit(entry.isPublished ? .published : .stopInForce)": 1, "audit(line)": 3,
    ]
    static let lineSites: [String: Int] = [
        "enum ReplyOfferLine: String, CaseIterable, Sendable {": 1, "private let audit: @Sendable (ReplyOfferLine) -> Void": 1,
        "refused: @escaping @Sendable (MacSignerRefusal) -> Void, audit: @escaping @Sendable (ReplyOfferLine) -> Void) {": 1,
        "private func end(_ link: ReplyLinkID, _ line: ReplyOfferLine) {": 1, "private func drop(_ slot: ReplySlotID, _ line: ReplyOfferLine) {": 1,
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
            ("an audit of a value", Self.changed(sources, "return audit(.notMinted)", "return audit(zzLine(link))")),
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
    static let shownSites: [(pattern: String, lines: [String: Int], rule: String)] = [
        (#"\b(?:String|Substring|Character|Data|NSData|NSString|Any|AnyObject)\b"#,
         ["enum ReplyOfferLine: String, CaseIterable, Sendable {": 1, codeLine: 1,
          "func tailed(_ link: ReplyLinkID, _ episode: Int, label: String, tail: [UInt8]) {": 1], "no member of the flow's is a text"),
        (#"\bUInt8\b"#, ["func tailed(_ link: ReplyLinkID, _ episode: Int, label: String, tail: [UInt8]) {": 1,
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

    /// The flow's three types print and reflect as their names and members,
    /// a code as its own word: none has a member to show a claim by.
    @Test func theFlowsTypesPrintNoClaim() throws {
        let world = try ReplyOfferWorld()
        #expect(String(describing: world.flow!) == "NapCat.ReplyOfferFlow" && String(describing: world.doors) == "NapCat.ReplyOfferDoors")
        #expect(String(describing: ReplyOfferLine.notMinted) == "notMinted")
        let members: [String] = Mirror(reflecting: world.flow!).children.compactMap(\.label)
        let expected: [String] = ["doors", "database", "names", "signer", "writer", "desk", "queue", "clock", "after", "isStopped", "stopIsThere",
                                  "refused", "audit", "reports", "attempts", "mints", "round", "roundBegan", "isRoundAsked", "slots"]
        #expect(members == expected, "\(members)")
    }
}
