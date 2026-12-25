import Dispatch
import NapCatSeam
import NapCatWire
import os

// F4 replies: the Mac's end of the reply link. The app builds one host, on
// one line, behind the Replies switch alone (lint-locked). With the switch
// off nothing listens, mints a slot or writes a frame.
//
// The host listens on a second same-user socket, at the path it is handed,
// in a folder only this user can enter. Each peer must run as this user, by
// its socket credentials and its audit token, before a byte of it is read
// (the seam's check); a peer that fails is closed unread. The host passes
// the check's answer through unchanged and reads no field of the peer.
// Every frame on a link is that link's claim.
//
// ONE QUEUE: the accept, every frame, every timer, the switch's read, the
// text's one write and the stop all run on the host's queue. The paired key
// is read on a second queue of the host's, by the reply verifier alone; its
// answer is applied back on the first.
//
// The host owns the one slot table. A link's first frame must be a `hello`
// the host admits; after it, each frame is one of the table's events, and
// every step the table returns is executed in its order (`execute`). The
// host writes to a link at five lines: the tail request, `prepare`, the
// reply's text, `cancel`, and `bye`, the first and only write to a link whose
// `hello` it refuses.
// The stop (`kill`) writes nothing. It is counted as it is asked, on its
// caller's thread, and from then on the switch reads off: the host starts no
// further write to a link. Then, on the host's queue, every slot ends, every
// link closes, the timers stop and the socket goes.
//
// The tail, the end of a session's last message, is asked for through a door
// that never waits, for one idle report, and one request at a time is out on
// a link. The link's `tail` is handed on with the label of the link's own
// `hello` only while that report stands. Both are the link's claims. When
// the door writes no request, the same sink is told why, with one closed
// value (`ReplyNoTail`).
//
// Replies stop from inside a turn, as for a `trip`, when a reply handed to
// a link is not confirmed started in time or its link ends first: the stop
// runs with the cause `repliesOff`, then the trip sink is told once, with
// one closed value (`Halt`).
//
// Fail closed: anything outside these rules closes the link; nothing is
// repaired.

/// Why the host wrote no request for a tail, as the tail sink is told: the
/// case alone. The audit line says which of the door's refusals it was.
enum ReplyNoTail: Equatable, Sendable {
    /// The report it was asked for no longer stands.
    case movedOn
    /// The link is gone or had no `hello`, or the host does not run.
    case linkGone
    /// An earlier request is still out on the link.
    case requestOut
}

final class ReplyLinkHost: @unchecked Sendable {
    /// The host's limits, each a starting value.
    struct Limits: Sendable {
        /// Links open at once; one more is closed unread, nothing displaced.
        var maxLinks = 64
        /// Accepts in any one second on the host's clock; one more is
        /// closed unread.
        var acceptsPerSecond = 8
        /// How long a link may take to send its `hello`.
        var helloSeconds: Double = 5
        /// How often the table is asked, while it holds a slot.
        var tickInterval: Double = 0.5
        /// Evidences waiting for the verifier or in it, at once.
        var maxEvidences = 8
        /// Frames for no live slot on a link since its last mint; one more
        /// closes the link.
        var strayFrames = 3

        static let standard = Limits()
    }

    /// The lowest Claude Code version a `hello` may state. A lower one is
    /// answered with `bye`.
    static let lowestVersion: [Int] = [2, 1, 355]
    /// Versions refused even at or above it.
    static let refusedVersions: [[Int]] = []

    /// Why the host stopped replies from inside a turn: no word, or the
    /// code a `trip` carried. Nothing else.
    enum Halt: Equatable, Sendable {
        case noWord
        case command
        case kept
        case late
        case mismatch

        /// A `trip`'s code, one case each and no default.
        static func heard(_ code: ReplyFrames.TripCode) -> Halt {
            switch code {
            case .command: .command
            case .kept: .kept
            case .late: .late
            case .mismatch: .mismatch
            }
        }

        var token: String {
            switch self {
            case .noWord: "noWord"
            case .command: "command"
            case .kept: "kept"
            case .late: "late"
            case .mismatch: "mismatch"
            }
        }
    }

    /// The stops so far: every one, and those whose cause asks for no
    /// status.
    struct Stops: Equatable, Sendable {
        var all = 0
        var withNoStatus = 0
    }

    /// Why the mint door refused, before the table was asked.
    enum DoorRefusal: String, Equatable, Sendable {
        case notRunning, noLink, noHello, notIdle
    }

    /// Why the tail door asked for nothing.
    enum TailRefusal: String, Equatable, Sendable {
        case notRunning, noLink, noHello, notIdle, requestOut

        /// What the tail sink is told of it: one arm each and no default.
        var told: ReplyNoTail {
            switch self {
            case .notIdle: .movedOn
            case .notRunning, .noLink, .noHello: .linkGone
            case .requestOut: .requestOut
            }
        }
    }

    /// One audit line: a closed code, the table's and the verifier's among
    /// them. Never a frame's value, a session ID, a label or a text, and
    /// never the slot a record names: the verifier's line is its reason
    /// alone.
    enum Audit: Equatable, Sendable {
        case peerRefused
        case acceptLimit
        case linkLimit
        case admitted
        case helloLate
        case helloRefused
        case beforeHello
        case lineRefused(ReplyFrames.Refusal)
        case badFrame
        case strayFrames
        case dropped(ReplyFrames.DropReason)
        case unwritable
        case evidenceIdle
        case evidenceFull
        case doorRefused(DoorRefusal)
        case tailRefused(TailRefusal)
        case tailDropped
        case offerIdle
        case recordIdle
        case halted(Halt)
        case table(ReplySlotAudit)
        case verifier(ReplyVerifierAudit)

        var code: String {
            switch self {
            case .peerRefused: "reply.link.peerRefused"
            case .acceptLimit: "reply.link.acceptLimit"
            case .linkLimit: "reply.link.linkLimit"
            case .admitted: "reply.link.admitted"
            case .helloLate: "reply.link.helloLate"
            case .helloRefused: "reply.link.helloRefused"
            case .beforeHello: "reply.link.beforeHello"
            case .lineRefused(let reason): "reply.link.refused." + reason.code
            case .badFrame: "reply.link.badFrame"
            case .strayFrames: "reply.link.strayFrames"
            case .dropped(let reason): "reply.link.dropped." + reason.token
            case .unwritable: "reply.link.unwritable"
            case .evidenceIdle: "reply.evidence.idle"
            case .evidenceFull: "reply.evidence.full"
            case .doorRefused(let reason): "reply.mint.door." + reason.rawValue
            case .tailRefused(let reason): "reply.tail.door." + reason.rawValue
            case .tailDropped: "reply.tail.dropped"
            case .offerIdle: "reply.offer.idle"
            case .recordIdle: "reply.record.idle"
            case .halted(let halt): "reply.link.halted." + halt.token
            case .table(.ignored(_, .noSlot)): ReplySlotAudit.ignored(nil, .noSlot).code
            case .table(let line): line.code
            case .verifier(let line): ReplyVerifierAudit(slot: nil, reason: line.reason).code
            }
        }
    }

    /// One link, as the host holds it.
    private struct Link {
        let connection: SeamConnection
        /// Runs until the link's `hello` is admitted.
        var helloTimer: DispatchSourceTimer?
        /// Whether its `hello` was admitted.
        var admitted = false
        /// The session ID it claims: from its `hello`, replaced at each idle
        /// report. Compared through the table alone; never logged.
        var claim: ReplyFrames.SessionID?
        /// The label its `hello` claims, as it came; empty: none. Handed to
        /// the tail sink alone; never compared, never logged.
        var label = ""
        /// The episode its tail request is out for; nil while none is. Ended
        /// by the link's `tail`, or with the link, and by nothing else.
        var asked: Int?
        /// Whether its last idle report stands: set by the report, ended by
        /// the link's next frame that says its session moved on.
        var idle = false
        /// Raised at every `load` and `end`.
        var conversation = 0
        /// Raised at every idle report.
        var episode = 0
        /// Frames for no live slot since its last mint.
        var stray = 0
        /// Whether the table was told it ended.
        var told = false
    }

    let queue = DispatchQueue(label: "com.muratalkan.napcat.replies.link")
    /// The verifier's queue: the paired key is read here alone.
    private let verifyQueue = DispatchQueue(label: "com.muratalkan.napcat.replies.verify")
    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "replies")

    private let limits: Limits
    private let keys: PairedKeyStore
    private let lifetime: () -> Int
    private let now: () -> ReplyClockReading
    private let peerReader: (Int32) -> SeamPeer?
    private let idle: (ReplyLinkID, Int) -> Void
    private let tail: (ReplyLinkID, Int, ReplyNoTail?, String, [UInt8]) -> Void
    private let status: (ReplySlotID, ReplyStatusCode, [UInt8]) -> Void
    private let halted: (Halt) -> Void
    private let audit: (Audit) -> Void
    private var listener: SeamListener?
    /// The switch's latch: on in `start()` once the listener listens, off in
    /// the stop.
    private var running = false
    /// The stops, counted under one lock held for one read or one raise: by
    /// the stop's door as it is asked, and by the stop itself.
    private let stopCounts = OSAllocatedUnfairLock(initialState: Stops())
    /// The count of every stop as `start()` read it when the latch went on.
    private var startedAt = 0
    /// THE switch: on while the latch is on and no stop was counted since.
    /// The mint, tail and offer doors, the two doors for a reply record and
    /// every write to a link read it, and the table right before the reply's
    /// text leaves.
    private var isOn: Bool { running && stops.all == startedAt }
    /// The one slot table, built at its first use, on the host's queue.
    private lazy var table: ReplySlotTable = ReplySlotTable(repliesOn: { [weak self] in self?.isOn == true }, lifetime: lifetime)
    private var links: [ReplyLinkID: Link] = [:]
    private var lastLink: UInt64 = 0
    /// When each accept of the last second was taken, on the host's clock.
    private var accepts: [ContinuousClock.Instant] = []
    /// Whether the peer just refused was refused at the accept limit.
    private var atLimit = false
    /// Evidences waiting for the verifier or in it.
    private var verifying = 0
    /// Runs exactly while the table holds a slot.
    private var tickTimer: DispatchSourceTimer?

    /// The five sinks run on the host's queue, must return at once and must
    /// not call the host back. The idle sink gets a link's handle and the
    /// episode its report just raised; the tail sink a link's handle, the
    /// episode the tail was asked for, and either nil, the label of the
    /// link's `hello` and the tail's bytes, or why none was asked for, with an
    /// empty label and no bytes. `peerReader` is injectable so tests can
    /// present a foreign peer.
    init(socketPath: String, keys: PairedKeyStore, lifetime: @escaping () -> Int,
         idle: @escaping (ReplyLinkID, Int) -> Void = { _, _ in },
         tail: @escaping (ReplyLinkID, Int, ReplyNoTail?, String, [UInt8]) -> Void = { _, _, _, _, _ in },
         status: @escaping (ReplySlotID, ReplyStatusCode, [UInt8]) -> Void = { _, _, _ in },
         halted: @escaping (Halt) -> Void = { _ in }, audit: @escaping (Audit) -> Void = ReplyLinkHost.log,
         now: @escaping () -> ReplyClockReading = ReplyClock.now,
         peerReader: @escaping (Int32) -> SeamPeer? = SeamSocket.peer(of:), limits: Limits = .standard) {
        self.keys = keys
        self.lifetime = lifetime
        self.idle = idle
        self.tail = tail
        self.status = status
        self.halted = halted
        self.audit = audit
        self.now = now
        self.peerReader = peerReader
        self.limits = limits
        listener = SeamListener(socketPath: socketPath, queue: queue, peerReader: { [weak self] in self?.screened($0) })
    }

    /// A host released without a stop leaves nothing running: its timers
    /// are cancelled here, its links close as they are released, and its
    /// listener removes the socket as it goes.
    deinit {
        tickTimer?.cancel()
        for link in links.values { link.helloTimer?.cancel() }
    }

    /// The audit's default: each code, logged.
    static func log(_ line: Audit) {
        logger.notice("\(line.code, privacy: .public)")
    }

    // MARK: - Doors

    /// The stops so far, from any queue; never waits on the host's.
    var stops: Stops { stopCounts.withLock { $0 } }

    /// Starts listening, from any queue but the host's own (it waits on
    /// it). False, with nothing listening and the switch off, when the path
    /// is refused.
    func start() -> Bool {
        dispatchPrecondition(condition: .notOnQueue(queue))
        return queue.sync {
            guard listener?.start(onConnection: { [weak self] in self?.accept($0) },
                                  onRefused: { [weak self] in self?.peerRefused() }) == true else { return false }
            startedAt = stops.all
            running = true
            return true
        }
    }

    /// Part 1 of the kill path, from any queue but the host's own (it waits
    /// on it). The stop is counted first, on the caller's thread, whether or
    /// not the host is running: from then on the switch reads off, and the
    /// host starts no further write to a link.
    func kill(_ cause: ReplyKillCause) {
        dispatchPrecondition(condition: .notOnQueue(queue))
        let silent: Int = cause.asksForStatus ? 0 : 1
        stopCounts.withLock { $0.all += 1; $0.withNoStatus += silent }
        queue.sync { stopAll(cause) }
    }

    /// The mint door, from any queue but the host's own (it waits on it):
    /// while the switch is on, on a link whose `hello` was admitted and whose
    /// last idle report stands and is the report of `episode`, the number
    /// the idle sink gave with it. The slot is bound to the host's handle,
    /// the link's two counters and the session ID it claimed at that report.
    /// The table's own answer; nil, with a closed code, when the host
    /// refuses first.
    func mint(on id: ReplyLinkID, episode: Int, shown: [UInt8]) -> ReplyMint? {
        dispatchPrecondition(condition: .notOnQueue(queue))
        return queue.sync {
            guard isOn else { return refuseDoor(.notRunning) }
            guard let link = links[id] else { return refuseDoor(.noLink) }
            guard link.admitted, let claim = link.claim else { return refuseDoor(.noHello) }
            guard link.idle, link.episode == episode else { return refuseDoor(.notIdle) }
            let reading = now()
            let binding = ReplyLinkBinding(link: id, conversation: link.conversation, episode: link.episode)
            let (answer, step) = table.mint(on: binding, sessionID: Self.claimText(claim), shown: shown, now: reading)
            if case .minted = answer { links[id]?.stray = 0 }
            execute(step, at: reading)
            return answer
        }
    }

    /// The tail door, from any queue; never waits: asks a link for the end
    /// of its session's last message, for the idle report of `episode`. The
    /// `tail` comes back through the tail sink; a refusal is one closed code,
    /// and the same sink is told why.
    func askTail(on id: ReplyLinkID, episode: Int) {
        queue.async { [weak self] in self?.requestTail(on: id, episode: episode) }
    }

    /// The offer door, from any queue; never waits: the offer of a slot was
    /// not saved, or is not known to be. The table ends the slot while it is
    /// open; a slot that took a reply does not change.
    func offerEnded(_ slot: ReplySlotID, _ how: ReplyOfferEnd) {
        queue.async { [weak self] in self?.endOffer(slot, how) }
    }

    /// A reply record's evidence, from any queue; never waits. The verify
    /// hop's first step runs on the host's queue.
    func receive(_ evidence: ReplyEvidence) {
        queue.async { [weak self] in self?.hand(evidence) }
    }

    /// The other door for a reply record, from any queue; never waits: the
    /// record asked for under a slot's reply name does not read as a reply.
    /// It takes that slot and nothing of the record, and answers nothing.
    func recordRefused(_ slot: ReplySlotID) {
        queue.async { [weak self] in self?.refuseRecord(slot) }
    }

    // MARK: - The listener

    /// The host's wrapper of the injected peer reader: at the accept limit
    /// it answers nil without calling the reader; otherwise the reader's
    /// answer, unchanged. A clock that ran backwards refuses.
    private func screened(_ descriptor: Int32) -> SeamPeer? {
        let at = now().continuous
        accepts.removeAll { $0.duration(to: at) >= .seconds(1) }
        guard accepts.allSatisfy({ $0.duration(to: at) >= .zero }), accepts.count < limits.acceptsPerSecond else {
            atLimit = true
            return nil
        }
        accepts.append(at)
        return peerReader(descriptor)
    }

    /// A peer closed unread: one closed code.
    private func peerRefused() {
        audit(atLimit ? .acceptLimit : .peerRefused)
        atLimit = false
    }

    /// A peer of this user: a link, while fewer than the limit are open.
    private func accept(_ connection: SeamConnection) {
        guard links.count < limits.maxLinks else {
            connection.close()
            return audit(.linkLimit)
        }
        lastLink += 1
        let id = ReplyLinkID(value: lastLink)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in self?.helloLate(id) }
        timer.schedule(deadline: .now() + limits.helloSeconds)
        links[id] = Link(connection: connection, helloTimer: timer)
        connection.start(onLine: { [weak self] in self?.take($0, on: id) }, onClose: { [weak self] in self?.ended(id) })
        timer.resume()
    }

    /// No `hello` in time: the link closes.
    private func helloLate(_ id: ReplyLinkID) {
        guard let link = links[id], !link.admitted else { return }
        audit(.helloLate)
        badFrame(id, at: now())
    }

    // MARK: - Frames

    /// One line from a link, read as the session's side's on the link
    /// form: before its `hello` is admitted, that `hello` alone; after it,
    /// each frame.
    private func take(_ line: [UInt8], on id: ReplyLinkID) {
        guard let link = links[id] else { return }
        let reading = now()
        let read = ReplyFrames.read(line, form: .link, sentBy: .session)
        guard link.admitted else { return greet(read, on: id, at: reading) }
        switch read {
        case .frame(let frame):
            handle(frame, on: id, at: reading)
        case .anotherVersion:
            audit(.badFrame)
            badFrame(id, at: reading)
        case .refused(let reason):
            audit(.lineRefused(reason))
            badFrame(id, at: reading)
        }
    }

    /// A link's first line: a `hello` the rule admits, or the link closes;
    /// `bye` first for a `hello` of another version or one the rule refuses.
    private func greet(_ read: ReplyFrames.Reading, on id: ReplyLinkID, at reading: ReplyClockReading) {
        switch read {
        case .frame(.hello(let hello)) where Self.admits(hello, lowest: Self.lowestVersion, refused: Self.refusedVersions):
            links[id]?.helloTimer?.cancel()
            links[id]?.helloTimer = nil
            links[id]?.admitted = true
            links[id]?.claim = hello.session
            links[id]?.label = hello.label
            audit(.admitted)
        case .frame(.hello), .anotherVersion:
            audit(.helloRefused)
            writable(id)?.send(ReplyFrames.line(.bye, form: .link))
            badFrame(id, at: reading)
        case .frame:
            audit(.beforeHello)
            badFrame(id, at: reading)
        case .refused(let reason):
            audit(.lineRefused(reason))
            badFrame(id, at: reading)
        }
    }

    /// The `hello` rule, pure: the kind `terminal`, and a stated version at
    /// or above `lowest` and not on `refused`, each read as three numbers,
    /// in order. (The reader has answered a `hello` of another protocol
    /// version already.)
    static func admits(_ hello: ReplyFrames.Hello, lowest: [Int], refused: [[Int]]) -> Bool {
        switch hello.kind {
        case .terminal: break
        }
        let stated: [Int] = [hello.claude.major, hello.claude.minor, hello.claude.patch]
        return lowest.count == 3 && !stated.lexicographicallyPrecedes(lowest) && !refused.contains(stated)
    }

    /// An admitted link's frame: one arm per kind and no default. Each kind
    /// that says the session moved on ends the idle report's standing
    /// before the table hears its event.
    private func handle(_ frame: ReplyFrame, on id: ReplyLinkID, at reading: ReplyClockReading) {
        switch frame {
        case .hello, .tailRequest, .prepare, .replyText, .cancel, .bye:
            audit(.badFrame)
            badFrame(id, at: reading)
        case .tail(let end):
            guard let link = links[id], let asked = link.asked else {
                audit(.badFrame)
                return badFrame(id, at: reading)
            }
            links[id]?.asked = nil
            guard link.idle, link.episode == asked else { return audit(.tailDropped) }
            tail(id, asked, nil, link.label, end.bytes)
        case .turnEnd(let session):
            links[id]?.episode += 1
            links[id]?.claim = session
            links[id]?.idle = true
            if let link = links[id] { idle(id, link.episode) }
        case .state:
            links[id]?.idle = false
            apply(.withdrawal(id, .leftIdle), at: reading)
        case .busy:
            links[id]?.idle = false
            apply(.withdrawal(id, .turnStarted), at: reading)
        case .local:
            links[id]?.idle = false
            apply(.local(id, .prompt), at: reading)
        case .command:
            links[id]?.idle = false
            apply(.local(id, .command), at: reading)
        case .stop:
            links[id]?.idle = false
            apply(.local(id, .stop), at: reading)
        case .conversationSwap:
            links[id]?.conversation += 1
            links[id]?.idle = false
            apply(.withdrawal(id, .conversationSwapped), at: reading)
        case .receive:
            links[id]?.idle = false
            apply(.withdrawal(id, .deliveryReceived), at: reading)
        case .end:
            links[id]?.conversation += 1
            links[id]?.idle = false
            apply(.withdrawal(id, .sessionEnded), at: reading)
        case .ready(let slot, let session):
            guard let slotID = Self.slotID(slot), let link = links[id] else { return badFrame(id, at: reading) }
            let binding = ReplyLinkBinding(link: id, conversation: link.conversation, episode: link.episode)
            answered(.ready(slotID, binding, sessionID: Self.claimText(session)), on: id, at: reading)
        case .notReady(let slot):
            guard let slotID = Self.slotID(slot) else { return badFrame(id, at: reading) }
            answered(.notReady(slotID, link: id), on: id, at: reading)
        case .result(let slot, let dropped):
            guard let slotID = Self.slotID(slot) else { return badFrame(id, at: reading) }
            if let dropped { audit(.dropped(dropped)) }
            answered(.result(slotID, link: id, dropped == nil ? .started : .dropped), on: id, at: reading)
        case .trip(let code):
            apply(.trip(id), at: reading, heard: code)
        }
    }

    /// The tail door's step, on the host's queue: one request, for a link
    /// whose `hello` was admitted and whose idle report of `episode` stands,
    /// while the switch is on and no request is out on the link.
    private func requestTail(on id: ReplyLinkID, episode: Int) {
        guard isOn else { return refuseTail(.notRunning, on: id, episode: episode) }
        guard let link = links[id] else { return refuseTail(.noLink, on: id, episode: episode) }
        guard link.admitted else { return refuseTail(.noHello, on: id, episode: episode) }
        guard link.idle, link.episode == episode else { return refuseTail(.notIdle, on: id, episode: episode) }
        guard link.asked == nil else { return refuseTail(.requestOut, on: id, episode: episode) }
        links[id]?.asked = episode
        writable(id)?.send(ReplyFrames.line(.tailRequest, form: .link))
    }

    /// The tail door's refusal: its code, then the tail sink told why, once.
    private func refuseTail(_ reason: TailRefusal, on id: ReplyLinkID, episode: Int) {
        audit(.tailRefused(reason))
        tail(id, episode, reason.told, "", [])
    }

    /// A link's answer for a slot: the table's event; one the table finds
    /// no live slot for is counted, and one past the limit since the link's
    /// last mint closes the link.
    private func answered(_ event: ReplySlotEvent, on id: ReplyLinkID, at reading: ReplyClockReading) {
        let step = apply(event, at: reading)
        guard step.audit.contains(where: { if case .ignored(_, .noSlot) = $0 { true } else { false } }), links[id] != nil else { return }
        links[id]?.stray += 1
        guard let stray = links[id]?.stray, stray > limits.strayFrames else { return }
        audit(.strayFrames)
        badFrame(id, at: reading)
    }

    /// The table's text for a claimed session ID: the writer's line for an
    /// idle report of it, so two claims give equal texts exactly when their
    /// bytes are equal. It goes to the table and nowhere else.
    private static func claimText(_ claim: ReplyFrames.SessionID) -> String {
        ReplyFrames.line(.turnEnd(session: claim), form: .link)
    }

    /// The table's ID for a frame's slot (16 bytes, high half first).
    private static func slotID(_ slot: ReplyFrames.Slot) -> ReplySlotID? {
        guard slot.bytes.count == 16 else { return nil }
        let half: (ArraySlice<UInt8>) -> UInt64 = { $0.reduce(0) { $0 << 8 | UInt64($1) } }
        return ReplySlotID(high: half(slot.bytes[0..<8]), low: half(slot.bytes[8..<16]))
    }

    // MARK: - The table

    /// The offer door's step, on the host's queue: the table's event, while
    /// the switch is on.
    private func endOffer(_ slot: ReplySlotID, _ how: ReplyOfferEnd) {
        guard isOn else { return audit(.offerIdle) }
        apply(.offerEnded(slot, how), at: now())
    }

    /// The step of the door for a record that does not read as a reply, on
    /// the host's queue: the table's event for that slot, while the switch
    /// is on. No key is read.
    private func refuseRecord(_ slot: ReplySlotID) {
        guard isOn else { return audit(.recordIdle) }
        apply(.unverified(slot), at: now())
    }

    /// One event, its step executed.
    @discardableResult
    private func apply(_ event: ReplySlotEvent, at reading: ReplyClockReading, heard code: ReplyFrames.TripCode? = nil) -> ReplySlotStep {
        let step = table.apply(event, now: reading)
        execute(step, at: reading, heard: code)
        return step
    }

    /// The Replies-off rule, pure. A step that asks for the kill path
    /// answers the `trip` code heard in its turn (no word when none was); a
    /// step that ends a slot `unconfirmed`, other than by the stop itself,
    /// answers no word; any other step, nothing.
    static func repliesOffRule(_ step: ReplySlotStep, heard code: ReplyFrames.TripCode?) -> Halt? {
        if step.effects.contains(.killPath) { return code.map(Halt.heard) ?? .noWord }
        let unconfirmed: Bool = step.audit.contains { line in
            guard case .ended(_, .unconfirmed, let cause) = line else { return false }
            if case .kill = cause { return false }
            return true
        }
        return unconfirmed ? .noWord : nil
    }

    /// THE executor: every step the host takes from the table, in the
    /// table's order: its audit lines, then its effects; the Replies-off
    /// rule is read once, and its path runs at the step's `killPath`, or
    /// after its last effect. Re-entrant: a write that fails closes its link
    /// inside it.
    private func execute(_ step: ReplySlotStep, at reading: ReplyClockReading, heard code: ReplyFrames.TripCode? = nil) {
        let halt: Halt? = Self.repliesOffRule(step, heard: code)
        for line in step.audit { audit(.table(line)) }
        for effect in step.effects {
            switch effect {
            case .prepare(let slotID, let id, let digest):
                guard let slot = ReplyFrames.Slot(slotID.bytes), let sum = ReplyFrames.Digest(digest) else { unwritable(id, at: reading); continue }
                writable(id)?.send(ReplyFrames.line(.prepare(slot: slot, digest: sum), form: .link))
            case .commitText(let payload):
                guard let slot = ReplyFrames.Slot(payload.slot.bytes), let text = ReplyFrames.ReplyText(payload.text) else {
                    unwritable(payload.link, at: reading)
                    continue
                }
                writable(payload.link)?.send(ReplyFrames.line(.replyText(slot: slot, text: text), form: .link))
            case .cancel(let slotID, let id):
                guard let slot = ReplyFrames.Slot(slotID.bytes) else { unwritable(id, at: reading); continue }
                writable(id)?.send(ReplyFrames.line(.cancel(slot: slot), form: .link))
            case .closeLink(let id):
                close(id, at: reading)
            case .status(let slotID, let statusCode, let reply):
                status(slotID, statusCode, reply)
            case .killPath:
                if let halt { repliesOff(halt) }
            }
        }
        if let halt { repliesOff(halt) }
        tickWhileHolding()
    }

    /// The Replies-off path, inside the turn: once while the latch is on.
    /// The stop with the cause `repliesOff`, its code, then the trip sink,
    /// last.
    private func repliesOff(_ halt: Halt) {
        guard running else { return }
        stopAll(.repliesOff)
        audit(.halted(halt))
        halted(halt)
    }

    /// A link's connection to write to, while the switch is on; none once a
    /// stop is asked.
    private func writable(_ id: ReplyLinkID) -> SeamConnection? {
        guard isOn else { return nil }
        return links[id]?.connection
    }

    /// A frame that cannot be built: nothing is written, the link closes.
    private func unwritable(_ id: ReplyLinkID, at reading: ReplyClockReading) {
        audit(.unwritable)
        close(id, at: reading)
    }

    /// The bad-frame row: the table ends the link's slot and asks for the
    /// close.
    private func badFrame(_ id: ReplyLinkID, at reading: ReplyClockReading) {
        guard links[id] != nil else { return }
        links[id]?.told = true
        apply(.linkEnded(id, .badFrame), at: reading)
    }

    /// Closes the link; the table is told, once.
    private func close(_ id: ReplyLinkID, at reading: ReplyClockReading) {
        guard let link = links.removeValue(forKey: id) else { return }
        link.helloTimer?.cancel()
        link.connection.close()
        if !link.told { apply(.linkEnded(id, .closed), at: reading) }
    }

    /// The link closed by itself (its peer, a frame left unfinished or too
    /// long, a write that failed).
    private func ended(_ id: ReplyLinkID) {
        close(id, at: now())
    }

    /// Part 1, on the host's queue, in order: the latch off; the stop
    /// counted, before its statuses and the trip sink; the table's kill;
    /// every link closed; the timers cancelled; the listener stopped.
    private func stopAll(_ cause: ReplyKillCause) {
        running = false
        stopCounts.withLock { $0.all += 1 }
        let reading = now()
        apply(.kill(cause), at: reading)
        for id in links.keys.sorted(by: { $0.value < $1.value }) { close(id, at: reading) }
        tickTimer?.cancel()
        tickTimer = nil
        listener?.stop()
    }

    /// The mint door's refusal: its code, and no answer.
    private func refuseDoor(_ reason: DoorRefusal) -> ReplyMint? {
        audit(.doorRefused(reason))
        return nil
    }

    // MARK: - Ticks

    /// The tick runs exactly while the table holds a slot.
    private func tickWhileHolding() {
        let holding: Bool = !table.slots.isEmpty
        if holding, tickTimer == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.setEventHandler { [weak self] in self?.ticked() }
            timer.schedule(deadline: .now() + limits.tickInterval, repeating: limits.tickInterval)
            tickTimer = timer
            timer.resume()
        } else if !holding, let timer = tickTimer {
            timer.cancel()
            tickTimer = nil
        }
    }

    private func ticked() {
        apply(.tick, at: now())
    }

    // MARK: - The verify hop

    /// The hop's first step, on the host's queue: the table's snapshot of
    /// the slot the evidence names, handed with the key store to the second
    /// queue. Dropped, with no key read, while the switch is off or while as
    /// many as its limit wait or run.
    private func hand(_ evidence: ReplyEvidence) {
        guard isOn else { return audit(.evidenceIdle) }
        guard verifying < limits.maxEvidences else { return audit(.evidenceFull) }
        verifying += 1
        let slot = ReplySlotID(hex: evidence.slot).flatMap { table.openSlot($0) }
        let keys = self.keys
        verifyQueue.async { [weak self] in
            var lines: [ReplyVerifierAudit] = []
            let result = ReplyVerifier.verify(evidence, slot: slot, keys: keys) { lines.append($0) }
            let refusals = lines
            self?.queue.async { [weak self] in self?.settle(result, refusals, named: evidence.slot) }
        }
    }

    /// The hop's last step, on the host's queue: the verifier's lines, then
    /// its result: a reply, or one more unverified record for a slot whose
    /// name is well formed.
    private func settle(_ result: ReplyVerification, _ refusals: [ReplyVerifierAudit], named slot: String) {
        verifying -= 1
        for line in refusals { audit(.verifier(line)) }
        let reading = now()
        switch result {
        case .accepted(let reply):
            apply(.reply(reply), at: reading)
        case .refused:
            if let id = ReplySlotID(hex: slot) { apply(.unverified(id), at: reading) }
        }
    }

    // MARK: - For tests

    /// Whether the tick is scheduled (from any queue but the host's own).
    var isTicking: Bool {
        dispatchPrecondition(condition: .notOnQueue(queue))
        return queue.sync { tickTimer != nil }
    }
}
