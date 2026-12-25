// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
@testable import NapCatWire
import Testing
@testable import NapCat
@testable import NapCatSeam

/// A link host over a socket under its own temporary root, a paired-key
/// store over in-memory fakes whose reads are recorded (and can be held), a
/// clock the test moves by hand, and every sink recorded. Nothing here
/// reaches a real folder, the keychain, a preference or a process.
final class ReplyLinkWorld: @unchecked Sendable {
    typealias Fixtures = ReplyFixtures

    /// The host's clock, moved by hand.
    final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var seconds: Double = 0
        private var slept: Double = 0

        func reading() -> ReplyClockReading { lock.withLock { Fixtures.at(seconds, slept: slept) } }
        func set(_ value: Double, slept: Double = 0) { lock.withLock { seconds = value; self.slept = slept } }
    }

    /// Calls of the injected peer reader.
    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }
        func bump() { lock.withLock { value += 1 } }
    }

    /// The key store's reads: where each ran, and a gate that can hold them.
    final class KeyReads: @unchecked Sendable {
        private let lock = NSLock()
        private var onHostQueue: [Bool] = []
        private var holding = false
        private var waiting = 0
        private let released = DispatchSemaphore(value: 0)
        let started = ApprovalsInbox<Void>()

        var count: Int { lock.withLock { onHostQueue.count } }
        var anyOnHostQueue: Bool { lock.withLock { onHostQueue.contains(true) } }

        func hold() { lock.withLock { holding = true } }

        /// Lets every held read go, and the later ones through.
        func release() {
            let held: Int = lock.withLock {
                holding = false
                defer { waiting = 0 }
                return waiting
            }
            for _ in 0..<held { released.signal() }
        }

        func record(onHostQueue: Bool) {
            let held: Bool = lock.withLock {
                self.onHostQueue.append(onHostQueue)
                if holding { waiting += 1 }
                return holding
            }
            started.put(())
            if held { released.wait() }
        }
    }

    /// The idle sink's calls: each report's handle, in order, and the
    /// episode each link last reported.
    final class IdleReports: @unchecked Sendable {
        private let arrived = ApprovalsInbox<ReplyLinkID>()
        private let lock = NSLock()
        private var episodes: [ReplyLinkID: Int] = [:]

        func put(_ id: ReplyLinkID, _ episode: Int) {
            lock.withLock { episodes[id] = episode }
            arrived.put(id)
        }

        /// The episode `id` last reported; 0 before its first report.
        func episode(_ id: ReplyLinkID) -> Int { lock.withLock { episodes[id] ?? 0 } }

        func next(within seconds: Double = ApprovalsInbox<Void>.arrivalSeconds) -> ReplyLinkID? { arrived.next(within: seconds) }

        var all: [ReplyLinkID] { arrived.all }
    }

    /// Holds the host's queue inside one call of a sink or of the clock,
    /// until the row lets it go, or by itself after `limitSeconds`: a row
    /// that would wait for ever fails instead.
    final class Hold: @unchecked Sendable {
        static let limitSeconds: Double = 20

        private let lock = NSLock()
        private var match: ((String) -> Bool)?
        private let released = DispatchSemaphore(value: 0)
        let reached = ApprovalsInbox<Void>()

        /// Holds the next call whose name `match` reads.
        func next(_ match: @escaping (String) -> Bool) { lock.withLock { self.match = match } }

        func pass(_ name: String) {
            let holds: Bool = lock.withLock {
                guard let match, match(name) else { return false }
                self.match = nil
                return true
            }
            guard holds else { return }
            reached.put(())
            _ = released.wait(timeout: .now() + Self.limitSeconds)
        }

        func release() { released.signal() }
    }

    /// Reaches the host from inside its own sinks, holding nothing.
    final class Reach: @unchecked Sendable { weak var host: ReplyLinkHost? }

    /// The stops as the status sink read them, for each slot.
    struct Heard: Equatable {
        let slot: ReplySlotID
        let stops: ReplyLinkHost.Stops
    }

    /// A tail as the sink got it.
    struct Tail: Equatable {
        let link: ReplyLinkID
        let episode: Int
        let label: String
        let text: [UInt8]
    }

    /// Why the host asked for no tail, as the tail sink was told.
    struct NoTail: Equatable {
        let link: ReplyLinkID
        let episode: Int
        let why: ReplyNoTail
    }

    /// A status as the sink got it.
    struct Status: Equatable {
        let slot: ReplySlotID
        let code: ReplyStatusCode
        let reply: [UInt8]
    }

    static let hostKey = DispatchSpecificKey<Bool>()

    let root: URL
    let socketPath: String
    let clock = Clock()
    let audits = ApprovalsInbox<String>()
    let statuses = ApprovalsInbox<Status>()
    let tails = ApprovalsInbox<Tail>()
    let noTails = ApprovalsInbox<NoTail>()
    let halts = ApprovalsInbox<ReplyLinkHost.Halt>()
    /// The stops, read from inside each call of the status sink and of the
    /// trip sink.
    let statusStops = ApprovalsInbox<Heard>()
    let haltStops = ApprovalsInbox<ReplyLinkHost.Stops>()
    /// Holds the audit sink at a code, or the clock (named `clockName`).
    let hold = Hold()
    static let clockName = "the clock"
    let idles = IdleReports()
    let readerCalls = Counter()
    let keyReads = KeyReads()
    let items = FakeTopicStore()
    let keys: PairedKeyStore
    var host: ReplyLinkHost?

    /// A started host. `peer`: what the injected reader answers (the real
    /// credentials when nil).
    init(limits: ReplyLinkHost.Limits = ReplyLinkWorld.slow, peer: ((Int32) -> SeamPeer?)? = nil, start: Bool = true) throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("rlh-" + UUID().uuidString.prefix(8).lowercased(), isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        socketPath = root.path + "/link/link.sock"
        precondition(socketPath.utf8.count < 104, "the scratch path must fit sun_path: \(socketPath)")
        keys = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: FakeTopicStore()), liveMarker: PairingLiveMarker(medium: FakeTopicStore()))
        let block: MacKeyBlock = PairingV2Fixture.block(of: PairingV2Fixture.macPrivateKey)
        let paired: PairedPhone = try #require(PairedPhone(publicKey: Array(Fixtures.phone.publicKey.x963Representation), macKey: block.macKey,
                                                           pairedAt: Date(timeIntervalSince1970: 1_800_000_000)))
        guard keys.commit(paired, block: block, selfTest: PairingV2Fixture.selfTest) else { throw WorldError.notPaired }
        let reads = keyReads
        items.setObserver { call in
            if call == "read" { reads.record(onHostQueue: DispatchQueue.getSpecific(key: ReplyLinkWorld.hostKey) == true) }
        }
        let (audits, statuses, halts, idles, clock, calls) = (audits, statuses, halts, idles, clock, readerCalls)
        let (statusStops, haltStops, hold, reach, tails, noTails) = (statusStops, haltStops, hold, Reach(), tails, noTails)
        let reader: (Int32) -> SeamPeer? = peer ?? SeamSocket.peer(of:)
        let host = ReplyLinkHost(socketPath: socketPath, keys: keys, lifetime: { 600 }, idle: { idles.put($0, $1) },
                                 tail: { Self.sort(Tail(link: $0, episode: $1, label: $3, text: $4), $2, tails, noTails) },
                                 status: { slot, code, reply in
                                     if let stops = reach.host?.stops { statusStops.put(Heard(slot: slot, stops: stops)) }
                                     statuses.put(Status(slot: slot, code: code, reply: reply))
                                 },
                                 halted: { halt in
                                     if let stops = reach.host?.stops { haltStops.put(stops) }
                                     halts.put(halt)
                                 },
                                 audit: { line in
                                     audits.put(line.code)
                                     hold.pass(line.code)
                                 },
                                 now: {
                                     hold.pass(Self.clockName)
                                     return clock.reading()
                                 },
                                 peerReader: { calls.bump(); return reader($0) }, limits: limits)
        reach.host = host
        host.queue.setSpecific(key: Self.hostKey, value: true)
        self.host = host
        if start { precondition(host.start(), "the scratch host must listen") }
    }

    deinit {
        host?.kill(.quit)
        try? FileManager.default.removeItem(at: root)
    }

    enum WorldError: Error { case notPaired, refused }

    /// What the tail sink got, in its inbox: a tail, or why there is none.
    static func sort(_ tail: Tail, _ why: ReplyNoTail?, _ tails: ApprovalsInbox<Tail>, _ noTails: ApprovalsInbox<NoTail>) {
        guard let why else { return tails.put(tail) }
        #expect(tail.label.isEmpty && tail.text.isEmpty, "a refusal carries no label and no text")
        noTails.put(NoTail(link: tail.link, episode: tail.episode, why: why))
    }

    /// Ticks and the hello limit far outside any row, unless a row sets them.
    static let slow = ReplyLinkHost.Limits(maxLinks: 64, acceptsPerSecond: 1_000, helloSeconds: 600, tickInterval: 3_600,
                                           maxEvidences: 8, strayFrames: 3)

    var started: ReplyLinkHost { host! }

    var socketExists: Bool { FileManager.default.fileExists(atPath: socketPath) }

    /// What the scratch folder holds.
    var folderEntries: [String] { (try? FileManager.default.contentsOfDirectory(atPath: root.path + "/link")) ?? [] }

    func session() -> ReplyLinkSession { ReplyLinkSession(socketPath) }

    /// A session whose `hello` the host admitted.
    func admitted(_ claim: String = ReplyLinkWorld.claimText, label: String = "") throws -> ReplyLinkSession {
        let session = self.session()
        try #require(session.connection != nil, "the session connects")
        session.claim = claim
        #expect(session.say(Self.hello(claim, label: label)))
        #expect(audits.next(where: { $0 == "reply.link.admitted" }) != nil, "the hello is admitted")
        return session
    }

    /// A session admitted and reported idle: it and the host's handle for it.
    func idle(_ claim: String = ReplyLinkWorld.claimText, label: String = "") throws -> (ReplyLinkSession, ReplyLinkID) {
        let session = try admitted(claim, label: label)
        #expect(session.say(.turnEnd(session: Self.claim(claim))))
        return (session, try #require(idles.next()))
    }

    /// The mint door's answer for `id`'s last idle report.
    func door(_ id: ReplyLinkID) -> ReplyMint? { started.mint(on: id, episode: idles.episode(id), shown: Fixtures.shown) }

    /// A slot minted on `id`.
    func mint(_ id: ReplyLinkID) throws -> ReplySlotID {
        guard case .minted(let slot, _, _)? = door(id) else { throw WorldError.refused }
        return slot
    }

    /// A slot minted on `id` and the phone's reply for it handed in: the
    /// `prepare` line the session got.
    func prepared(_ session: ReplyLinkSession, _ id: ReplyLinkID, text: [UInt8] = Fixtures.text) throws -> (ReplySlotID, String) {
        let slot = try mint(id)
        started.receive(try Fixtures.signed(text: text, slot: slot, shown: Fixtures.shown))
        let line = try #require(session.lines.next(where: { $0.contains(#""frame":"prepare""#) }))
        return (slot, line)
    }

    /// A slot prepared on `id`, then `ready` from its session: the text
    /// line the session got.
    func committed(_ session: ReplyLinkSession, _ id: ReplyLinkID, text: [UInt8] = Fixtures.text,
                   claim: String? = nil) throws -> (ReplySlotID, String) {
        let (slot, _) = try prepared(session, id, text: text)
        #expect(session.say(.ready(slot: Self.slot(slot), session: Self.claim(claim ?? session.claim))))
        let line = try #require(session.lines.next(where: { $0.contains(#""frame":"commit""#) }))
        return (slot, line)
    }

    /// A tail asked of `id` for `episode` (its last report's when nil).
    func ask(_ id: ReplyLinkID, _ episode: Int? = nil) { started.askTail(on: id, episode: episode ?? idles.episode(id)) }

    /// Waits until the host's queue has run everything handed to it so far.
    func settle() { started.queue.sync {} }

    /// A bare peer whose `hello` the host admitted and that reported idle:
    /// it and the host's handle for it.
    func bare(_ claim: String) throws -> (ReplyLinkRawPeer, ReplyLinkID) {
        let peer = try #require(ReplyLinkRawPeer(socketPath))
        #expect(peer.write(ReplyFrames.line(Self.hello(claim), form: .link)))
        #expect(audits.next(where: { $0 == "reply.link.admitted" }) != nil, "the hello is admitted")
        #expect(peer.write(ReplyFrames.line(.turnEnd(session: Self.claim(claim)), form: .link)))
        return (peer, try #require(idles.next()))
    }

    /// A stop asked from a thread of its own while the host's queue is held:
    /// `counted` once a third thread has read the stops moved, `returned`
    /// once the stop has returned.
    struct AskedStop {
        let counted = ApprovalsInbox<ReplyLinkHost.Stops>()
        let returned = ApprovalsInbox<Void>()
    }

    /// How long a row waits for a thread of its own before it gives up.
    static let threadSeconds: Double = 10

    func askStop(_ cause: ReplyKillCause) -> AskedStop {
        let asked = AskedStop()
        let host = started
        let before: ReplyLinkHost.Stops = host.stops
        Thread {
            host.kill(cause)
            asked.returned.put(())
        }.start()
        let giveUp = Date().addingTimeInterval(Self.threadSeconds)
        Thread {
            while Date() < giveUp {
                let read: ReplyLinkHost.Stops = host.stops
                if read != before { return asked.counted.put(read) }
                Thread.sleep(forTimeInterval: 0.001)
            }
        }.start()
        return asked
    }

    /// Whether `asked` returned. When it did not, this world is kept for
    /// good, so its own stop is never asked of a host that does not answer.
    func returns(_ asked: AskedStop) -> Bool {
        if asked.returned.next(within: Self.threadSeconds) != nil { return true }
        _ = Unmanaged.passRetained(self)
        return false
    }

    // MARK: Frames

    static let claimText = "zz-claim-0001"

    static func claim(_ text: String) -> ReplyFrames.SessionID { ReplyFrames.SessionID(Array(text.utf8))! }

    static func version(_ parts: [Int]) -> ReplyFrames.ClaudeVersion {
        ReplyFrames.ClaudeVersion(major: parts[0], minor: parts[1], patch: parts[2])!
    }

    static func hello(_ claim: String = claimText, version parts: [Int] = ReplyLinkHost.lowestVersion, label: String = "") -> ReplyFrame {
        .hello(ReplyFrames.Hello(kind: .terminal, session: Self.claim(claim), claude: version(parts)).stamped(label: label)!)
    }

    static func tail(_ text: [UInt8]) -> ReplyFrame { .tail(ReplyFrames.TailText(text)!) }

    /// The host's tail request, on a link.
    static let tailRequest: String = ReplyFrames.line(.tailRequest, form: .link)

    static func slot(_ id: ReplySlotID) -> ReplyFrames.Slot { ReplyFrames.Slot(id.bytes)! }

    /// The host's frame on a line, read as the host's.
    static func frame(_ line: String) -> ReplyFrame? {
        guard case .frame(let frame) = ReplyFrames.read(Array(line.utf8), form: .link, sentBy: .host) else { return nil }
        return frame
    }

    /// The table's end line for `slot`, as the audit carries it.
    static func ended(_ slot: ReplySlotID, _ code: ReplyStatusCode, _ cause: String) -> String {
        "slot=" + slot.hex + " reply.slot.ended." + code.rawValue + "." + cause
    }
}

/// A session's side of one link: its lines from the host and its close.
final class ReplyLinkSession: @unchecked Sendable {
    let queue = DispatchQueue(label: "test.replylink.session")
    let lines = ApprovalsInbox<String>()
    let closes = ApprovalsInbox<Void>()
    let connection: SeamConnection?
    /// The session ID this side claims (set by the world as it says `hello`).
    var claim: String = ReplyLinkWorld.claimText

    init(_ socketPath: String) {
        let queue = self.queue
        let lines = self.lines
        let closes = self.closes
        connection = queue.sync {
            let connection = SeamClient.connect(socketPath: socketPath, queue: queue)
            connection?.start(onLine: { lines.put(String(decoding: $0, as: UTF8.self)) }, onClose: { closes.put(()) })
            return connection
        }
    }

    deinit { queue.sync { connection?.close() } }

    @discardableResult
    func say(_ frame: ReplyFrame) -> Bool { line(ReplyFrames.line(frame, form: .link)) }

    @discardableResult
    func line(_ text: String) -> Bool { queue.sync { connection?.send(text) ?? false } }

    func close() { queue.sync { connection?.close() } }

    /// Whether the host closed the link within `seconds`.
    func closed(within seconds: Double = ApprovalsInbox<Void>.arrivalSeconds) -> Bool { closes.next(within: seconds) != nil }
}

/// A bare socket to the host that reads nothing unless asked: a peer that
/// does not read, and a peer the host may refuse.
final class ReplyLinkRawPeer {
    let descriptor: Int32

    init?(_ socketPath: String) {
        guard let address = SeamSocket.address(socketPath), let descriptor = SeamSocket.makeSocket() else { return nil }
        // The option before the connect: the host may close this peer at any
        // moment after it, and a socket closed from the far end takes none.
        var on: Int32 = 1
        guard setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)) == 0,
              SeamSocket.connect(descriptor, to: address) else {
            Darwin.close(descriptor)
            return nil
        }
        self.descriptor = descriptor
    }

    deinit { Darwin.close(descriptor) }

    /// The bytes the host wrote that this peer has not read.
    var unread: Int {
        var (count, length) = (Int32(0), socklen_t(MemoryLayout<Int32>.size))
        return getsockopt(descriptor, SOL_SOCKET, SO_NREAD, &count, &length) == 0 ? Int(count) : 0
    }

    func write(_ text: String) -> Bool {
        let bytes = Array((text + "\n").utf8)
        return bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) } == bytes.count
    }

    /// Everything the host wrote until it closed the link, or nil when it
    /// did not close within `seconds`.
    func readToEnd(within seconds: Double) -> [UInt8]? {
        let deadline = Date().addingTimeInterval(seconds)
        var bytes: [UInt8] = []
        while deadline.timeIntervalSinceNow > 0 {
            var poller = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&poller, 1, Int32(max(1, deadline.timeIntervalSinceNow * 1000)))
            guard ready > 0 else { continue }
            var buffer = [UInt8](repeating: 0, count: 65_536)
            let count = read(descriptor, &buffer, buffer.count)
            if count == 0 { return bytes }
            if count < 0 {
                if errno == EINTR || errno == EAGAIN { continue }
                return bytes
            }
            bytes += buffer[0..<count]
        }
        return nil
    }
}

/// The reply link host: the peer check and the limits, `hello`, the frames,
/// the mint door, the road to the reply's text, the verify hop, the ticks,
/// the stop and the Replies-off rule, over real sockets under a temporary
/// root, with a clock the test moves.
struct ReplyLinkHostTests {
    typealias World = ReplyLinkWorld
    typealias Fixtures = ReplyFixtures

    static let short: Double = 0.4

    // MARK: - Listening, the peer check, the limits

    @Test func startListensAndAStopRemovesTheSocket() throws {
        let world = try World()
        #expect(world.socketExists, "listening at the injected path")
        let session = try world.admitted()
        world.started.kill(.quit)
        #expect(session.closed(), "the link ends")
        #expect(!world.socketExists, "after a stop the socket file is gone")
        // A path the seam refuses: false, nothing listening, the switch off.
        let refused = try World(start: false)
        try FileManager.default.createDirectory(atPath: refused.socketPath, withIntermediateDirectories: true)
        #expect(!refused.started.start(), "a directory where the socket goes is refused")
        #expect(refused.door(ReplyLinkID(value: 1)) == nil, "the switch stays off")
        #expect(refused.audits.all.contains("reply.mint.door.notRunning"))
    }

    @Test(arguments: ["another user", "another token user", "no credentials"])
    func aPeerOfAnotherUserIsClosedBeforeAFrameIsRead(_ row: String) throws {
        let own = geteuid()
        let answer: SeamPeer? = switch row {
        case "another user": SeamPeer(uid: own + 1, tokenUID: own, pid: 1)
        case "another token user": SeamPeer(uid: own, tokenUID: own + 1, pid: 1)
        default: nil
        }
        let world = try World(peer: { _ in answer })
        let peer = try #require(ReplyLinkRawPeer(world.socketPath))
        _ = peer.write(ReplyFrames.line(World.hello(), form: .link))
        #expect(peer.readToEnd(within: ApprovalsInbox<Void>.arrivalSeconds) == [], "closed, nothing written")
        #expect(world.audits.next(where: { $0 == "reply.link.peerRefused" }) != nil, "one closed code")
        world.settle()
        #expect(world.audits.all == ["reply.link.peerRefused"], "what it wrote reached no handler: \(world.audits.all)")
        #expect(world.idles.all.isEmpty && world.readerCalls.count == 1)
    }

    @Test func theReadersAnswerIsPassedThroughUnchanged() throws {
        let own = geteuid()
        let world = try World(peer: { _ in SeamPeer(uid: own, tokenUID: own, pid: 4_242) })
        _ = try world.admitted()
        #expect(world.readerCalls.count == 1, "the injected reader decides the peer, once")
    }

    /// The limits of a host that is handed none, each by its value, and no
    /// limit beside them.
    @Test func theStandardLimitsAreTheDesignedValues() {
        let standard = ReplyLinkHost.Limits.standard
        #expect(standard.maxLinks == 64, "links at once")
        #expect(standard.acceptsPerSecond == 8, "accepts in any one second")
        #expect(standard.helloSeconds == 5, "seconds a link may take to send hello")
        #expect(standard.tickInterval == 0.5, "seconds between two ticks")
        #expect(standard.maxEvidences == 8, "evidences waiting or running")
        #expect(standard.strayFrames == 3, "frames for no live slot since the link's last mint")
        let fields: [String] = Mirror(reflecting: standard).children.compactMap(\.label)
        #expect(fields == ["maxLinks", "acceptsPerSecond", "helloSeconds", "tickInterval", "maxEvidences", "strayFrames"],
                "every limit is compared above: \(fields)")
    }

    @Test func eightAcceptsASecondAndTheNinthIsClosedUnread() throws {
        var limits = World.slow
        limits.acceptsPerSecond = 8
        let world = try World(limits: limits)
        world.clock.set(10)
        var sessions: [ReplyLinkSession] = []
        for index in 0..<8 {
            sessions.append(try world.admitted("zz-claim-\(index)"))
        }
        #expect(world.readerCalls.count == 8)
        let ninth = world.session()
        if ninth.connection != nil { #expect(ninth.closed(), "the ninth is closed unread") }
        #expect(world.audits.next(where: { $0 == "reply.link.acceptLimit" }) != nil)
        #expect(world.readerCalls.count == 8, "the injected reader is not called for the ninth")
        world.clock.set(11)
        sessions.append(try world.admitted("zz-claim-next"))
        #expect(world.readerCalls.count == 9, "one second later the next is taken")
        // A clock that ran backwards refuses.
        world.clock.set(10.5)
        let backwards = world.session()
        if backwards.connection != nil { #expect(backwards.closed()) }
        #expect(world.audits.next(where: { $0 == "reply.link.acceptLimit" }) != nil && world.readerCalls.count == 9)
    }

    @Test func the65thLinkIsClosedUnreadAndNothingIsDisplaced() throws {
        let world = try World()
        var sessions: [ReplyLinkSession] = []
        for index in 0..<64 {
            sessions.append(try world.admitted("zz-claim-\(index)"))
        }
        let extra = world.session()
        if extra.connection != nil { #expect(extra.closed(), "the 65th is closed unread") }
        #expect(world.audits.next(where: { $0 == "reply.link.linkLimit" }) != nil)
        #expect(sessions.allSatisfy { $0.closes.next(within: Self.short) == nil }, "nothing displaced")
        sessions[0].close()
        // A closed link frees its place: the next is taken.
        var next: ReplyLinkSession?
        for _ in 0..<50 where next == nil {
            world.settle()
            let candidate = world.session()
            if candidate.connection != nil, candidate.say(World.hello("zz-claim-again")),
               world.audits.next(within: 2, where: { $0 == "reply.link.admitted" || $0 == "reply.link.linkLimit" }) == "reply.link.admitted" {
                next = candidate
            }
        }
        #expect(next != nil, "when a link closes, the next is taken")
    }

    // MARK: - hello

    @Test func aLinksFirstFrameMustBeHelloAndOnlyTheFirst() throws {
        var limits = World.slow
        limits.helloSeconds = 0.3
        let world = try World(limits: limits)
        let early = world.session()
        #expect(early.say(.busy))
        #expect(early.closed(), "a first frame that is not hello closes the link")
        #expect(world.audits.next(where: { $0 == "reply.link.beforeHello" }) != nil)
        let twice = try world.admitted()
        #expect(twice.say(World.hello()))
        #expect(twice.closed(), "a second hello closes the link")
        #expect(world.audits.next(where: { $0 == "reply.link.badFrame" }) != nil)
        let silent = world.session()
        #expect(silent.closed(), "no frame within the hello limit closes the link")
        #expect(world.audits.next(where: { $0 == "reply.link.helloLate" }) != nil)
        #expect(early.lines.all.isEmpty && twice.lines.all.isEmpty && silent.lines.all.isEmpty, "none is written to")
    }

    /// The writer's `hello` with another protocol version, and with another
    /// session kind.
    static var anotherVersion: String { ReplyFrames.line(World.hello(), form: .link).replacingOccurrences(of: #""v":1,"#, with: #""v":2,"#) }
    static var anotherKind: String {
        ReplyFrames.line(World.hello(), form: .link).replacingOccurrences(of: #""kind":"terminal""#, with: #""kind":"desktop""#)
    }

    @Test func aRefusedHelloGetsByeAsItsFirstAndOnlyWrite() throws {
        let world = try World()
        let below = World.stepBelow(ReplyLinkHost.lowestVersion)
        for (name, line) in [("another protocol version", Self.anotherVersion),
                             ("a version below the lowest", ReplyFrames.line(World.hello(version: below), form: .link))] {
            let session = world.session()
            #expect(session.line(line), "\(name)")
            #expect(session.closed(), "\(name): the link closes")
            #expect(session.lines.all == [ReplyFrames.line(.bye, form: .link)], "\(name): bye first and only: \(session.lines.all)")
            #expect(world.audits.next(where: { $0 == "reply.link.helloRefused" }) != nil, "\(name): one closed code")
        }
        // Another kind is a refused line: closed with no write.
        let session = world.session()
        #expect(session.line(Self.anotherKind))
        #expect(session.closed())
        #expect(session.lines.all.isEmpty, "a refused line gets no write")
        #expect(world.audits.next(where: { $0 == "reply.link.refused.members" }) != nil)
    }

    static func stating(_ parts: [Int]) -> ReplyFrames.Hello {
        ReplyFrames.Hello(kind: .terminal, session: World.claim("zz"), claude: World.version(parts))
    }

    /// The pure rule over a lowest version it is handed (neutral numbers):
    /// three numbers, compared in order, never one alone and never as text.
    @Test func theHelloRuleReadsTheVersionAsThreeNumbers() {
        let lowest = [4, 7, 120]
        let rows: [([Int], Bool, String)] = [
            ([4, 7, 120], true, "at the lowest"), ([4, 7, 119], false, "one patch below"),
            ([4, 6, 500], false, "a lower minor with a higher patch"), ([3, 9, 900], false, "a lower major with a higher minor and patch"),
            ([4, 8, 3], true, "a higher minor with a lower patch"), ([5, 0, 0], true, "a higher major with a lower minor and patch"),
        ]
        for (parts, admitted, name) in rows {
            #expect(ReplyLinkHost.admits(Self.stating(parts), lowest: lowest, refused: []) == admitted, "\(name): \(parts)")
        }
        #expect(!ReplyLinkHost.admits(Self.stating([2, 1, 99]), lowest: [2, 1, 336], refused: []), "99 is below 336, as numbers")
        // The rule follows the lowest version it is handed.
        let compiled: [Int] = ReplyLinkHost.lowestVersion
        #expect(!ReplyLinkHost.admits(Self.stating(compiled), lowest: World.stepAbove(compiled), refused: []))
        #expect(ReplyLinkHost.admits(Self.stating(World.stepBelow(compiled)), lowest: World.stepBelow(compiled), refused: []))
        // A refused list (empty today): a row injects one; its neighbours stay admitted.
        let listed: [Int] = [4, 7, 130]
        #expect(!ReplyLinkHost.admits(Self.stating(listed), lowest: lowest, refused: [listed]))
        #expect(ReplyLinkHost.admits(Self.stating(World.stepBelow(listed)), lowest: lowest, refused: [listed]))
        #expect(ReplyLinkHost.admits(Self.stating(World.stepAbove(listed)), lowest: lowest, refused: [listed]))
        // A lowest version that is not three numbers admits nothing.
        #expect(!ReplyLinkHost.admits(Self.stating([9, 9, 9]), lowest: [4, 7], refused: []))
    }

    /// The pin of the lowest version a `hello` may state.
    static let lowestVersionPin: [Int] = [2, 1, 355]

    /// The compiled lowest version equals its pin, number by number; the
    /// refused list is empty; and the lowest version is never set below
    /// the bound.
    @Test func theLowestVersionIsPinned() {
        #expect(ReplyLinkHost.lowestVersion == Self.lowestVersionPin)
        #expect(ReplyLinkHost.refusedVersions.isEmpty)
        // The lowest version is never set below it.
        let bound: [Int] = [2, 1, 353]
        #expect(!ReplyLinkHost.lowestVersion.lexicographicallyPrecedes(bound) && ReplyLinkHost.lowestVersion.count == 3)
    }

    @Test func theSessionClaimIsInNoAuditLine() throws {
        let world = try World()
        let claim = "zz-unlogged-claim-7d1e"
        let other = "zz-unlogged-claim-7d1f"
        let (session, id) = try world.idle(claim)
        let (slot, _) = try world.prepared(session, id)
        #expect(session.say(.ready(slot: World.slot(slot), session: World.claim(other))))
        #expect(session.closed(), "a claim that differs closes the link")
        let (again, againID) = try world.idle(claim)
        _ = try world.committed(again, againID, claim: claim)
        world.started.kill(.quit)
        let bridge: [String] = [ReplyFrames.line(.turnEnd(session: World.claim(claim)), form: .link),
                                ReplyFrames.line(.turnEnd(session: World.claim(other)), form: .link)]
        let lines: [String] = world.audits.all
        #expect(lines.count > 5, "vacuity: \(lines.count) audit lines")
        for line in lines {
            #expect(!line.contains(claim) && !line.contains(other) && !bridge.contains(where: line.contains), "\(line)")
        }
    }

    // MARK: - Frames

    /// Each inbound kind on a link whose slot is open: the table's end it
    /// asks for, as the audit records it (the cause, the code).
    static let mapped: [(name: String, frame: ReplyFrame, code: ReplyStatusCode, cause: String)] = [
        ("state", .state, .withdrawn, "withdrawal.leftIdle"),
        ("busy", .busy, .withdrawn, "withdrawal.turnStarted"),
        ("local", .local, .answeredAtMac, "local.prompt"),
        ("command", .command, .answeredAtMac, "local.command"),
        ("stop", .stop, .answeredAtMac, "local.stop"),
        ("load", .conversationSwap, .withdrawn, "withdrawal.conversationSwapped"),
        ("receive", .receive, .withdrawn, "withdrawal.deliveryReceived"),
        ("end", .end, .withdrawn, "withdrawal.sessionEnded"),
    ]

    @Test func eachInboundKindMapsToItsEvent() throws {
        let world = try World()
        for row in Self.mapped {
            let (session, id) = try world.idle()
            let slot = try world.mint(id)
            #expect(session.say(row.frame))
            #expect(world.audits.next(where: { $0 == World.ended(slot, row.code, row.cause) }) != nil, "\(row.name)")
            let status = try #require(world.statuses.next(), "\(row.name)")
            #expect(status == World.Status(slot: slot, code: row.code, reply: []), "\(row.name)")
            #expect(session.closes.next(within: Self.short) == nil, "\(row.name): the link stays")
            session.close()
        }
        // The idle report: no event; the idle sink, with the host's handle.
        let (session, id) = try world.idle()
        #expect(session.say(.turnEnd(session: World.claim(World.claimText))))
        #expect(world.idles.next() == id, "once per report")
    }

    @Test(arguments: ["tail", "a refused line", "a host kind", "a second hello of another version"])
    func aBadFrameEndsTheSlotAndClosesTheLink(_ row: String) throws {
        let world = try World()
        let (session, id) = try world.idle()
        let slot = try world.mint(id)
        let line: String = switch row {
        case "tail": ReplyFrames.line(.tail(ReplyFrames.TailText(Array("the end".utf8))!), form: .link)
        case "a refused line": "{not a frame"
        case "a host kind": ReplyFrames.line(.cancel(slot: World.slot(slot)), form: .link)
        default: Self.anotherVersion
        }
        #expect(session.line(line))
        #expect(session.closed(), "\(row): the link closes")
        #expect(world.audits.next(where: { $0 == World.ended(slot, .withdrawn, "link.badFrame") }) != nil, "\(row)")
        #expect(world.statuses.next() == World.Status(slot: slot, code: .withdrawn, reply: []))
        #expect(session.lines.all.isEmpty, "\(row): nothing written")
    }

    @Test func aSecondIdleReportBeforeReadyCommitsNothing() throws {
        let world = try World()
        let (session, id) = try world.idle()
        let (slot, _) = try world.prepared(session, id)
        #expect(session.say(.turnEnd(session: World.claim(World.claimText))))
        #expect(world.idles.next() == id)
        #expect(session.say(.ready(slot: World.slot(slot), session: World.claim(World.claimText))))
        #expect(world.audits.next(where: { $0 == World.ended(slot, .notDelivered, "readyMismatched") }) != nil)
        #expect(session.lines.next(where: { $0.contains(#""frame":"cancel""#) }) != nil, "cancel goes to the link")
        #expect(!session.lines.all.contains { $0.contains(#""frame":"commit""#) }, "nothing committed")
    }

    @Test func aLinksFramesTouchItsOwnSlotAlone() throws {
        let world = try World()
        let (first, firstID) = try world.idle("zz-claim-a")
        let (second, secondID) = try world.idle("zz-claim-b")
        let (firstSlot, _) = try world.prepared(first, firstID)
        let (secondSlot, _) = try world.prepared(second, secondID)
        // The first link names the second's slot: its own slot ends, the
        // second's is untouched.
        #expect(first.say(.ready(slot: World.slot(secondSlot), session: World.claim("zz-claim-a"))))
        #expect(world.audits.next(where: { $0 == World.ended(firstSlot, .notDelivered, "readyMismatched") }) != nil)
        #expect(first.say(.result(slot: World.slot(secondSlot), dropped: nil)))
        #expect(second.say(.ready(slot: World.slot(secondSlot), session: World.claim("zz-claim-b"))))
        #expect(second.lines.next(where: { $0.contains(#""frame":"commit""#) }) != nil, "the second's slot still commits")
        #expect(!first.lines.all.contains { $0.contains(#""frame":"commit""#) })
    }

    @Test func everyLinkThatClosesIsReportedOnce() throws {
        let world = try World()
        // Open, preparing: withdrawn, with no cancel.
        let (open, openID) = try world.idle("zz-claim-a")
        let openSlot = try world.mint(openID)
        open.close()
        #expect(world.audits.next(where: { $0 == World.ended(openSlot, .withdrawn, "link.closed") }) != nil)
        #expect(world.statuses.next() == World.Status(slot: openSlot, code: .withdrawn, reply: []))
        let (preparing, preparingID) = try world.idle("zz-claim-b")
        let (preparingSlot, _) = try world.prepared(preparing, preparingID)
        preparing.close()
        #expect(world.audits.next(where: { $0 == World.ended(preparingSlot, .withdrawn, "link.closed") }) != nil)
        let digest = Array(SHA256.hash(data: Fixtures.text))
        #expect(world.statuses.next() == World.Status(slot: preparingSlot, code: .withdrawn, reply: digest))
        // The host's own close (a bad frame) is reported once too.
        let (bad, badID) = try world.idle("zz-claim-c")
        let badSlot = try world.mint(badID)
        #expect(bad.line("{"))
        #expect(bad.closed())
        #expect(world.audits.next(where: { $0 == World.ended(badSlot, .withdrawn, "link.badFrame") }) != nil)
        world.settle()
        let ends: [String] = world.audits.all.filter { $0.contains(badSlot.hex) && $0.contains("reply.slot.ended") }
        #expect(ends.count == 1, "one end: \(ends)")
        #expect(world.statuses.all.count == 3, "one status per slot")
    }

    @Test func framesForNoSlotAreBoundedSinceTheLastMint() throws {
        let world = try World()
        let (session, id) = try world.idle()
        let stray = World.slot(Fixtures.otherSlotID)
        let frames: [ReplyFrame] = [.ready(slot: stray, session: World.claim(World.claimText)), .notReady(slot: stray),
                                    .result(slot: stray, dropped: nil)]
        for frame in frames {
            #expect(session.say(frame))
            #expect(world.audits.next(where: { $0 == "reply.slot.ignored.noSlot" }) != nil, "logged")
        }
        #expect(session.closes.next(within: Self.short) == nil, "three are kept")
        // A mint starts the count again.
        let slot = try world.mint(id)
        #expect(session.say(.busy))
        #expect(world.audits.next(where: { $0 == World.ended(slot, .withdrawn, "withdrawal.turnStarted") }) != nil)
        for frame in frames {
            #expect(session.say(frame))
            #expect(world.audits.next(where: { $0 == "reply.slot.ignored.noSlot" }) != nil)
        }
        #expect(session.closes.next(within: Self.short) == nil, "three since the mint are kept")
        #expect(session.say(frames[0]))
        #expect(session.closed(), "the fourth since the last mint closes the link")
        #expect(world.audits.next(where: { $0 == "reply.link.strayFrames" }) != nil)
    }

    /// A table line for an event with no live slot reaches the audit sink as
    /// its code alone, whatever slot the event named; every other line is the
    /// table's own.
    @Test func aLineForNoLiveSlotIsItsCodeAlone() {
        let named: ReplySlotID = Fixtures.otherSlotID
        let noSlot: ReplySlotAudit = .ignored(named, .noSlot)
        #expect(noSlot.code.contains(named.hex), "vacuity: the table's line names the slot")
        #expect(ReplyLinkHost.Audit.table(noSlot).code == "reply.slot.ignored.noSlot")
        let held: ReplySlotAudit = .ignored(named, .resultDecides)
        #expect(ReplyLinkHost.Audit.table(held).code == held.code && held.code.contains(named.hex), "another reason: the table's own line")
    }

    @Test func aDroppedResultsReasonIsLoggedAsItsCode() throws {
        let world = try World()
        let (session, id) = try world.idle()
        let (slot, _) = try world.committed(session, id)
        #expect(session.say(.result(slot: World.slot(slot), dropped: .notIdle)))
        #expect(world.audits.next(where: { $0 == "reply.link.dropped.notIdle" }) != nil)
        #expect(world.audits.next(where: { $0 == World.ended(slot, .notDelivered, "dropped") }) != nil)
        #expect(world.statuses.next()?.code == .notDelivered)
    }

    // MARK: - The mint door

    @Test func theDoorMintsOnlyForAnAdmittedIdleLinkOfARunningHost() throws {
        let world = try World()
        let host = world.started
        #expect(world.door(ReplyLinkID(value: 99)) == nil)
        #expect(world.audits.next(where: { $0 == "reply.mint.door.noLink" }) != nil)
        let raw = world.session()
        _ = raw.say(.state)
        _ = raw.closed()
        let quiet = try world.admitted()
        // The admitted link's handle comes from its idle report; before it,
        // the door refuses the handle the host gave it.
        #expect(quiet.say(.turnEnd(session: World.claim(World.claimText))))
        let id = try #require(world.idles.next())
        let fresh = ReplyLinkID(value: id.value + 1)
        let later = try world.admitted("zz-claim-later")
        #expect(world.door(fresh) == nil, "a link that has not reported idle")
        #expect(world.audits.next(where: { $0 == "reply.mint.door.notIdle" }) != nil)
        let calls = world.readerCalls.count
        let unhello = world.session()
        #expect(unhello.connection != nil)
        // Its accept has run once the injected reader was called for it.
        for _ in 0..<600 where world.readerCalls.count == calls { _ = world.idles.next(within: 0.05) }
        world.settle()
        #expect(world.door(ReplyLinkID(value: fresh.value + 1)) == nil, "a link with no hello")
        #expect(world.audits.next(where: { $0 == "reply.mint.door.noHello" }) != nil)
        guard case .minted? = world.door(id) else {
            Issue.record("an admitted link that reported idle mints")
            return
        }
        // The table's own refusals pass through.
        #expect(world.door(id) == .refused(.linkHasSlot))
        host.kill(.quit)
        #expect(world.door(id) == nil, "a stopped host mints nothing")
        #expect(world.audits.next(where: { $0 == "reply.mint.door.notRunning" }) != nil)
        _ = (later, unhello)
    }

    /// An idle report stands until the link's next frame that says its
    /// session moved on, with or without a slot on the link; from then on the
    /// door mints nothing for the link until a new idle report.
    @Test(arguments: ReplyLinkHostTests.mapped.map(\.name))
    func aLinksIdleReportStandsUntilItsSessionMovesOn(_ name: String) throws {
        let row = try #require(Self.mapped.first { $0.name == name })
        let world = try World()
        let (session, id) = try world.idle()
        // With no slot: the frame, then an answer for a slot the table does
        // not hold. A link's frames are read in order, so once the answer is
        // logged the frame was handled.
        #expect(session.say(row.frame), "\(name)")
        #expect(session.say(.notReady(slot: World.slot(Fixtures.otherSlotID))), "\(name)")
        #expect(world.audits.next(where: { $0 == "reply.slot.ignored.noSlot" }) != nil, "\(name): the frame was handled")
        #expect(world.door(id) == nil, "\(name), no slot: the idle report no longer stands")
        #expect(world.audits.next(where: { $0 == "reply.mint.door.notIdle" }) != nil, "\(name), no slot: one closed code")
        // Only a new idle report restores it.
        #expect(session.say(.turnEnd(session: World.claim(session.claim))), "\(name)")
        #expect(world.idles.next() == id, "\(name): the same handle")
        guard case .minted(let slot, _, _)? = world.door(id) else {
            Issue.record("\(name): a new idle report mints")
            return
        }
        // With a slot: the frame ends the slot, and the report with it.
        #expect(session.say(row.frame), "\(name)")
        #expect(world.audits.next(where: { $0 == World.ended(slot, row.code, row.cause) }) != nil, "\(name): the slot ends")
        #expect(world.door(id) == nil, "\(name), with a slot: the idle report no longer stands")
        #expect(world.audits.next(where: { $0 == "reply.mint.door.notIdle" }) != nil, "\(name), with a slot: one closed code")
    }

    /// The door is called for one idle report, by the episode the idle sink
    /// gave with it: once the link has reported again, whatever came between
    /// the two reports, the first report's episode mints nothing, and the
    /// second's does.
    @Test(arguments: ReplyLinkHostTests.mapped.map(\.name) + ["no frame"])
    func theDoorMintsForTheReportItIsCalledForAlone(_ name: String) throws {
        let world = try World()
        let host = world.started
        let (session, id) = try world.idle()
        let first: Int = world.idles.episode(id)
        if let row = Self.mapped.first(where: { $0.name == name }) { #expect(session.say(row.frame), "\(name)") }
        #expect(session.say(.turnEnd(session: World.claim(session.claim))), "\(name)")
        #expect(world.idles.next() == id, "\(name): the same handle")
        let second: Int = world.idles.episode(id)
        #expect(second != first, "\(name): another number for another report")
        #expect(host.mint(on: id, episode: first, shown: Fixtures.shown) == nil, "\(name): the first report's episode")
        #expect(world.audits.next(where: { $0.hasPrefix("reply.mint.") || $0.contains("reply.slot.minted") }) == "reply.mint.door.notIdle", "\(name)")
        guard case .minted? = host.mint(on: id, episode: second, shown: Fixtures.shown) else {
            Issue.record("\(name): the second report's episode mints")
            return
        }
    }

    // MARK: - The tail

    /// The writer's longest tail is no longer than the most the offer's gate
    /// reads.
    @Test func theWiresTailBoundIsAtMostTheGates() {
        #expect(ReplyFrames.maxTailTextByteCount <= ReplyOfferContext.maxTailByteCount)
        #expect(ReplyOfferContext.maxTailByteCount == 16_384)
    }

    /// One request for a standing report; the link's `tail` comes back whole
    /// with the link's handle, the report's episode and the label of the
    /// link's `hello`. It ends neither the report's standing nor the slot,
    /// and after it the link can be asked again. No audit line holds the
    /// label or the tail.
    @Test func aTailComesBackWithItsHandleItsReportAndItsLinksLabel() throws {
        let world = try World()
        let label = "zz-unlogged-label"
        let (session, id) = try world.idle(label: label)
        #expect(session.say(.turnEnd(session: World.claim("zz-claim-later"))), "a later report claims another session")
        #expect(world.idles.next() == id)
        let episode: Int = world.idles.episode(id)
        let slot = try world.mint(id)
        let longest: [UInt8] = Array(String(repeating: "zz unlogged tail ", count: 1_000).utf8.prefix(ReplyFrames.maxTailTextByteCount))
        for text in [longest, [], Array("the end".utf8)] {
            world.ask(id)
            #expect(session.lines.next() == World.tailRequest, "one request")
            #expect(session.say(World.tail(text)))
            #expect(world.tails.next() == World.Tail(link: id, episode: episode, label: label, text: text), "\(text.count) bytes")
        }
        #expect(session.lines.all == [World.tailRequest, World.tailRequest, World.tailRequest], "nothing else is written")
        #expect(world.door(id) == .refused(.linkHasSlot), "the report stands and the slot is held")
        #expect(world.statuses.all.isEmpty && !world.audits.all.contains { $0.contains(slot.hex) && $0.contains("ended") })
        for line in world.audits.all { #expect(!line.contains(label) && !line.contains("unlogged"), "\(line)") }
        // A link whose `hello` has no label: the tail comes with none.
        let (plain, plainID) = try world.idle("zz-claim-plain")
        world.ask(plainID)
        #expect(plain.lines.next() == World.tailRequest)
        #expect(plain.say(World.tail(Array("another end".utf8))))
        #expect(world.tails.next() == World.Tail(link: plainID, episode: 1, label: "", text: Array("another end".utf8)))
    }

    /// The door asks for nothing, with one closed code, for a link the host
    /// does not hold, one with no `hello`, a report that does not stand or is
    /// not the one named, a link with a request out, and a stopped host. The
    /// tail sink is told each once, with the handle and the episode asked for
    /// and one of three cases; of a request that is written it is told
    /// nothing.
    // AMENDED (#429, deliberate): the sink is told why (was: an audit line
    // alone).
    @Test func theTailDoorAsksForAStandingReportAloneAndOnceAtATime() throws {
        let world = try World()
        var told = 0
        func refused(_ id: ReplyLinkID, _ episode: Int, _ code: String, _ why: ReplyNoTail, _ row: String) {
            world.ask(id, episode)
            #expect(world.audits.next(where: { $0.hasPrefix("reply.tail.") }) == "reply.tail.door." + code, "\(row)")
            #expect(world.noTails.next() == World.NoTail(link: id, episode: episode, why: why), "\(row)")
            told += 1
            #expect(world.noTails.all.count == told, "\(row): told once")
        }
        refused(ReplyLinkID(value: 99), 0, "noLink", .linkGone, "no such link")
        let (session, id) = try world.idle()
        let calls = world.readerCalls.count
        let quiet = world.session()
        #expect(quiet.connection != nil)
        // Its accept has run once the injected reader was called for it.
        for _ in 0..<600 where world.readerCalls.count == calls { Thread.sleep(forTimeInterval: 0.05) }
        world.settle()
        refused(ReplyLinkID(value: id.value + 1), 0, "noHello", .linkGone, "a link with no hello")
        let (later, laterID) = (try world.admitted("zz-claim-later"), ReplyLinkID(value: id.value + 2))
        refused(laterID, 0, "notIdle", .movedOn, "a link that has not reported idle")
        for episode in [0, 2, -1] {
            refused(id, episode, "notIdle", .movedOn, "episode \(episode), which is not the standing report's")
        }
        #expect(session.lines.all.isEmpty && later.lines.all.isEmpty && quiet.lines.all.isEmpty, "nothing written")
        world.ask(id)
        #expect(session.lines.next() == World.tailRequest)
        refused(id, 1, "requestOut", .requestOut, "one request at a time")
        // Another link's request is its own.
        #expect(later.say(.turnEnd(session: World.claim("zz-claim-later"))))
        #expect(world.idles.next(within: ApprovalsInbox<Void>.arrivalSeconds) == laterID)
        world.ask(laterID)
        #expect(later.lines.next() == World.tailRequest)
        #expect(session.say(.busy))
        #expect(session.say(.notReady(slot: World.slot(Fixtures.otherSlotID))))
        #expect(world.audits.next(where: { $0 == "reply.slot.ignored.noSlot" }) != nil, "the frame was handled")
        refused(id, 1, "notIdle", .movedOn, "a report that no longer stands")
        // A link that ended takes its request with it.
        later.close()
        for _ in 0..<600 where world.started.mint(on: laterID, episode: -1, shown: Fixtures.shown) == nil
            && world.audits.all.last != "reply.mint.door.noLink" { Thread.sleep(forTimeInterval: 0.01) }
        refused(laterID, 1, "noLink", .linkGone, "a link that ended")
        world.started.kill(.quit)
        refused(id, 1, "notRunning", .linkGone, "a stopped host")
        #expect(session.closed())
        #expect(session.lines.all == [World.tailRequest] && later.lines.all == [World.tailRequest], "one request each")
        #expect(world.tails.all.isEmpty)
    }

    /// Each frame that says the session moved on ends its report's standing
    /// for the tail door too: the sink is told once that the report no
    /// longer stands, and nothing is written.
    @Test(arguments: ReplyLinkHostTests.mapped.map(\.name))
    func aReportThatMovedOnIsToldToTheTailSink(_ name: String) throws {
        let world = try World()
        let (session, id) = try world.idle(label: "zz-label")
        let frame: ReplyFrame = try #require(Self.mapped.first { $0.name == name }?.frame)
        #expect(session.say(frame))
        #expect(session.say(.notReady(slot: World.slot(Fixtures.otherSlotID))))
        #expect(world.audits.next(where: { $0 == "reply.slot.ignored.noSlot" }) != nil, "\(name): the frame was handled")
        world.ask(id, 1)
        #expect(world.noTails.next() == World.NoTail(link: id, episode: 1, why: .movedOn), "\(name)")
        world.settle()
        #expect(world.noTails.all.count == 1 && world.tails.all.isEmpty && session.lines.all.isEmpty, "\(name): told once, nothing written")
    }

    /// A request stays out until the link's `tail` is back, whatever the
    /// session says meanwhile: not its report's end, not a new report. A
    /// `tail` whose report no longer stands reaches no sink and is one closed
    /// code; it restores no report and ends none, and the link can then be
    /// asked again.
    @Test(arguments: ReplyLinkHostTests.mapped.map(\.name) + ["no frame"])
    func aTailForAReportThatNoLongerStandsIsDropped(_ name: String) throws {
        let world = try World()
        let (session, id) = try world.idle(label: "zz-label")
        let late: [UInt8] = Array("a late end".utf8)
        let dropped: (String) -> Void = { step in
            #expect(session.say(World.tail(late)), "\(name), \(step)")
            #expect(world.audits.next(where: { $0.hasPrefix("reply.tail.") }) == "reply.tail.dropped", "\(name), \(step): one closed code")
        }
        let first: Int = world.idles.episode(id)
        let frame: ReplyFrame? = Self.mapped.first { $0.name == name }?.frame
        if let frame {
            world.ask(id)
            #expect(session.lines.next() == World.tailRequest, "\(name)")
            #expect(session.say(frame), "\(name)")
            dropped("the report ended")
            #expect(world.door(id) == nil, "\(name): the tail restored nothing")
            #expect(world.audits.next(where: { $0.hasPrefix("reply.mint.") }) == "reply.mint.door.notIdle", "\(name)")
            #expect(session.say(.turnEnd(session: World.claim(session.claim))), "\(name)")
            #expect(world.idles.next() == id, "\(name)")
        }
        let asked: Int = world.idles.episode(id)
        world.ask(id)
        #expect(session.lines.next() == World.tailRequest, "\(name): the dropped tail ended the request")
        if let frame { #expect(session.say(frame), "\(name)") }
        #expect(session.say(.turnEnd(session: World.claim(session.claim))), "\(name)")
        #expect(world.idles.next() == id, "\(name): a new report")
        let next: Int = world.idles.episode(id)
        #expect(next == asked + 1 && next > first, "\(name)")
        world.ask(id)
        #expect(world.audits.next(where: { $0.hasPrefix("reply.tail.") }) == "reply.tail.door.requestOut", "\(name): still out")
        let written: Int = frame == nil ? 1 : 2
        #expect(session.lines.all.count == written, "\(name): nothing written for the new report")
        dropped("another report stands")
        #expect(world.tails.all.isEmpty, "\(name): no sink is told")
        // The new report stands: it can be asked for, and it mints.
        world.ask(id)
        #expect(session.lines.next() == World.tailRequest, "\(name)")
        #expect(session.say(World.tail(Array("the end".utf8))), "\(name)")
        #expect(world.tails.next() == World.Tail(link: id, episode: next, label: "zz-label", text: Array("the end".utf8)), "\(name)")
        guard case .minted? = world.door(id) else {
            Issue.record("\(name): the standing report mints")
            return
        }
    }

    /// One request, one `tail`: a second one is a bad frame, as one that was
    /// never asked for is.
    @Test func aSecondTailForOneRequestIsABadFrame() throws {
        let world = try World()
        let (session, id) = try world.idle()
        let slot = try world.mint(id)
        world.ask(id)
        #expect(session.lines.next() == World.tailRequest)
        #expect(session.say(World.tail(Array("the end".utf8))))
        #expect(world.tails.next() != nil)
        #expect(session.say(World.tail(Array("another end".utf8))))
        #expect(session.closed(), "the link closes")
        #expect(world.audits.next(where: { $0 == World.ended(slot, .withdrawn, "link.badFrame") }) != nil)
        #expect(world.tails.all.count == 1 && world.audits.all.contains("reply.link.badFrame"))
    }

    /// Each link's `tail` comes back with its own handle and its own label, in
    /// whatever order the answers come.
    @Test func eachLinkGetsItsOwnTail() throws {
        let world = try World()
        let (first, firstID) = try world.idle("zz-claim-one", label: "zz-label")
        let (second, secondID) = try world.idle("zz-claim-one", label: "zz-label")
        let (third, thirdID) = try world.idle("zz-claim-one", label: "zz-another")
        #expect(Set([firstID, secondID, thirdID]).count == 3)
        for (session, id) in [(first, firstID), (second, secondID), (third, thirdID)] {
            world.ask(id)
            #expect(session.lines.next() == World.tailRequest)
        }
        #expect(third.say(World.tail(Array("the third's".utf8))))
        #expect(world.tails.next() == World.Tail(link: thirdID, episode: 1, label: "zz-another", text: Array("the third's".utf8)))
        #expect(second.say(World.tail(Array("the second's".utf8))))
        #expect(world.tails.next() == World.Tail(link: secondID, episode: 1, label: "zz-label", text: Array("the second's".utf8)))
        #expect(first.say(World.tail(Array("the first's".utf8))))
        #expect(world.tails.next() == World.Tail(link: firstID, episode: 1, label: "zz-label", text: Array("the first's".utf8)))
        #expect([first, second, third].allSatisfy { $0.lines.all == [World.tailRequest] }, "one request each")
    }

    // MARK: - The offer door

    /// An offer that was not saved ends its open slot with no status, and one
    /// not known to be saved with one, `withdrawn`; the link stays and no
    /// reply is taken for the slot after it. A slot that took a reply goes
    /// on, and no slot is one closed code.
    @Test(arguments: ReplyOfferEnd.allCases)
    func anOfferNotSavedEndsItsOpenSlotThroughTheDoor(_ how: ReplyOfferEnd) throws {
        let world = try World()
        let host = world.started
        let (session, id) = try world.idle("zz-claim-open")
        let slot = try world.mint(id)
        host.offerEnded(slot, how)
        #expect(world.audits.next(where: { $0 == World.ended(slot, .withdrawn, "offer." + how.rawValue) }) != nil, "\(how)")
        world.settle()
        #expect(world.statuses.all == (how == .notConfirmed ? [World.Status(slot: slot, code: .withdrawn, reply: [])] : []), "\(how)")
        host.offerEnded(slot, how)
        #expect(world.audits.next(where: { $0.contains("reply.slot.ignored.") }) == "reply.slot.ignored.noSlot", "\(how): no slot")
        host.receive(try Fixtures.signed(slot: slot, shown: Fixtures.shown))
        #expect(world.audits.next(where: { $0.hasPrefix("reply.unverified.") }) != nil, "\(how): a reply for it is refused")
        // A preparing slot, inside its `ready` window, then the same slot
        // committed, inside its start window: it goes on to its own end.
        let (held, heldID) = try world.idle("zz-claim-held")
        let (heldSlot, _) = try world.prepared(held, heldID)
        let ignored: String = "slot=" + heldSlot.hex + " reply.slot.ignored.notOpen"
        host.offerEnded(heldSlot, how)
        #expect(world.audits.next(where: { $0.contains("reply.slot.ignored.notOpen") }) == ignored, "\(how), preparing")
        #expect(held.say(.ready(slot: World.slot(heldSlot), session: World.claim(held.claim))))
        #expect(held.lines.next(where: { $0.contains(#""frame":"commit""#) }) != nil, "\(how): the text is still handed over")
        host.offerEnded(heldSlot, how)
        #expect(world.audits.next(where: { $0.contains("reply.slot.ignored.notOpen") }) == ignored, "\(how), committed")
        let before: Int = world.statuses.all.count
        #expect(before == (how == .notConfirmed ? 1 : 0), "\(how): no status for a slot that took a reply")
        #expect(held.say(.result(slot: World.slot(heldSlot), dropped: nil)))
        #expect(world.audits.next(where: { $0 == World.ended(heldSlot, .delivered, "started") }) != nil, "\(how): its result decides")
        #expect(session.closes.next(within: Self.short) == nil && session.lines.all.isEmpty, "\(how): the first link stays, unwritten to")
        #expect(world.halts.all.isEmpty, "\(how): Replies stay on")
    }

    /// The offer door reads the switch: on a stopped host, and once a stop is
    /// asked, it changes nothing and is one closed code.
    @Test(arguments: ReplyOfferEnd.allCases)
    func theOfferDoorDoesNothingOnceAStopIsAsked(_ how: ReplyOfferEnd) throws {
        let world = try World()
        let (session, id) = try world.idle("zz-claim-a")
        let slot = try world.mint(id)
        let (other, _) = try world.idle("zz-claim-b")
        world.hold.next { $0 == World.clockName }
        #expect(other.say(.busy))
        #expect(world.hold.reached.next() != nil, "a turn is under way")
        world.started.offerEnded(slot, how)
        let stop = world.askStop(.remoteStop)
        #expect(stop.counted.next(within: World.threadSeconds) != nil, "read counted from a third thread")
        world.hold.release()
        guard world.returns(stop) else {
            Issue.record("\(how): the stop returns")
            return
        }
        #expect(session.closed() && other.closed(), "\(how): every link ends")
        #expect(world.audits.next(where: { $0.hasPrefix("reply.offer.") }) == "reply.offer.idle", "\(how)")
        #expect(world.statuses.all == [World.Status(slot: slot, code: .withdrawn, reply: [])], "\(how): the stop's own status")
        #expect(world.audits.all.contains(World.ended(slot, .withdrawn, "kill.remoteStop")), "\(how): the stop ends the slot")
        world.started.offerEnded(slot, how)
        #expect(world.audits.next(where: { $0.hasPrefix("reply.offer.") }) == "reply.offer.idle", "\(how): after the stop")
        world.settle()
        #expect(world.statuses.all.count == 1 && !world.audits.all.contains { $0.contains("offer." + how.rawValue) }, "\(how)")
    }

    // MARK: - The door for a record that does not read as a reply

    /// The table's line for the `count`th record of `slot` that is no reply.
    static func counted(_ slot: ReplySlotID, _ count: Int) -> String {
        "slot=" + slot.hex + " reply.slot.unverified count=\(count)"
    }

    /// Whether `line` is the table's for such a record: counted, or an end.
    static func tellsOfASlot(_ line: String) -> Bool {
        line.contains(" reply.slot.unverified ") || line.contains(" reply.slot.ended.")
    }

    /// One record of `slot` that is no reply: `door`, one that does not read
    /// as a reply; else an evidence whose signature is not the phone's.
    static func noReply(_ kind: String, _ slot: ReplySlotID, to host: ReplyLinkHost) throws {
        guard kind != "door" else { return host.recordRefused(slot) }
        let good = try Fixtures.signed(slot: slot, shown: Fixtures.shown)
        host.receive(Fixtures.evidence(good, signature: Data(repeating: 1, count: 64)))
    }

    /// One record is one event of its own slot and of no other: no line is
    /// written to a link and no key is read. The slot stays open for its
    /// reply.
    @Test func aRecordThatIsNoReplyReachesItsOwnSlotAlone() throws {
        let world = try World()
        let host = world.started
        let (session, id) = try world.idle("zz-claim-a")
        let slot = try world.mint(id)
        let (other, otherID) = try world.idle("zz-claim-b")
        let otherSlot = try world.mint(otherID)
        let reads: Int = world.keyReads.count
        let before: Int = world.audits.all.count
        host.recordRefused(slot)
        world.settle()
        let first: [String] = Array(world.audits.all.dropFirst(before))
        #expect(first == [Self.counted(slot, 1)], "one line, its own slot's")
        // The other slot is as it was: its own first record is its first.
        host.recordRefused(otherSlot)
        world.settle()
        let both: [String] = Array(world.audits.all.dropFirst(before + 1))
        #expect(both == [Self.counted(otherSlot, 1)], "the other slot starts from its own first")
        #expect(world.keyReads.count == reads, "no key read")
        #expect(session.lines.next(within: Self.short) == nil && other.lines.all.isEmpty, "nothing written to a link")
        #expect(world.statuses.all.isEmpty && world.halts.all.isEmpty, "no slot ended, Replies stay on")
        host.receive(try Fixtures.signed(slot: slot, shown: Fixtures.shown))
        #expect(session.lines.next(where: { $0.contains(#""frame":"prepare""#) }) != nil, "the slot is still open for its reply")
    }

    /// Records of both kinds, in each order, and of the door's alone, at a
    /// slot that is open, preparing and committed: each is the table's one
    /// event for a record that does not verify, and a slot that took a reply
    /// goes on to its own end.
    @Test(arguments: [
        "door door evidence", "door evidence door", "evidence door door",
        "door evidence evidence", "evidence door evidence", "evidence evidence door", "door door door",
    ])
    func recordsOfBothKindsMeetTheSlotInEachOfItsStates(_ order: String) throws {
        let world = try World()
        let host = world.started
        let kinds: [String] = order.split(separator: " ").map { String($0) }
        let (session, id) = try world.idle("zz-claim-open")
        let slot = try world.mint(id)
        for (index, kind) in kinds.enumerated() {
            try Self.noReply(kind, slot, to: host)
            let line: String = index < 2 ? Self.counted(slot, index + 1) : World.ended(slot, .refused, "thirdUnverified")
            #expect(world.audits.next(where: Self.tellsOfASlot) == line, "\(order), open, \(index + 1)")
        }
        let refused = World.Status(slot: slot, code: .refused, reply: [])
        #expect(world.statuses.next() == refused, "\(order): its one status")
        let (held, heldID) = try world.idle("zz-claim-held")
        let (heldSlot, _) = try world.prepared(held, heldID)
        #expect(world.audits.next(where: { $0.hasSuffix(" reply.slot.prepared") }) != nil)
        for (index, kind) in kinds.enumerated() {
            try Self.noReply(kind, heldSlot, to: host)
            #expect(world.audits.next(where: Self.tellsOfASlot) == Self.counted(heldSlot, index + 1), "\(order), preparing, \(index + 1)")
        }
        #expect(held.say(.ready(slot: World.slot(heldSlot), session: World.claim(held.claim))))
        #expect(held.lines.next(where: { $0.contains(#""frame":"commit""#) }) != nil, "\(order): its text is handed over")
        #expect(world.audits.next(where: { $0.hasSuffix(" reply.slot.committed") }) != nil)
        for (index, kind) in kinds.enumerated() {
            try Self.noReply(kind, heldSlot, to: host)
            #expect(world.audits.next(where: Self.tellsOfASlot) == Self.counted(heldSlot, index + 4), "\(order), committed, \(index + 1)")
        }
        #expect(held.say(.result(slot: World.slot(heldSlot), dropped: nil)))
        let delivered = World.Status(slot: heldSlot, code: .delivered, reply: Array(SHA256.hash(data: Fixtures.text)))
        #expect(world.statuses.next() == delivered, "\(order): its result decides")
        world.settle()
        #expect(world.statuses.all.count == 2 && world.halts.all.isEmpty, "\(order): one status each, Replies stay on")
        #expect(session.closes.next(within: Self.short) == nil && session.lines.all.isEmpty, "\(order): the first link stays, unwritten to")
        #expect(held.lines.all.count == 2, "\(order): `prepare` and the text alone")
    }

    /// A record for a slot that is not there is one closed code without the
    /// slot. A slot on another link is as it was, and no link closes for it.
    @Test(arguments: ["never minted", "ended", "expired", "over in the door's own turn"])
    func aRecordForASlotThatIsNotThereIsOneClosedCode(_ row: String) throws {
        let world = try World()
        let host = world.started
        let (session, id) = try world.idle("zz-claim-gone")
        let slot: ReplySlotID = row == "never minted" ? Fixtures.otherSlotID : try world.mint(id)
        world.clock.set(300)
        let (other, otherID) = try world.idle("zz-claim-open")
        let openSlot = try world.mint(otherID)
        let (third, _) = try world.idle("zz-claim-third")
        let expired: String = World.ended(slot, .expired, "lifetime")
        switch row {
        case "ended":
            #expect(session.say(.busy))
            #expect(world.audits.next(where: { $0 == World.ended(slot, .withdrawn, "withdrawal.turnStarted") }) != nil)
        case "expired":
            world.clock.set(601)
            #expect(third.say(.busy))
            #expect(world.audits.next(where: { $0 == expired }) != nil)
        case "over in the door's own turn":
            world.clock.set(601)
        default: break
        }
        world.settle()
        let before: Int = world.audits.all.count
        for _ in 0..<5 { host.recordRefused(slot) }
        world.settle()
        let ignored: [String] = Array(repeating: "reply.slot.ignored.noSlot", count: 5)
        let lines: [String] = Array(world.audits.all.dropFirst(before))
        let expected: [String] = row == "over in the door's own turn" ? [expired] + ignored : ignored
        #expect(lines == expected, "\(row): \(lines)")
        host.recordRefused(openSlot)
        world.settle()
        #expect(world.audits.all.last == Self.counted(openSlot, 1), "\(row): the open slot starts from its own first")
        for link in [session, other, third] {
            #expect(link.closes.all.isEmpty && link.lines.all.isEmpty, "\(row): each link stays, unwritten to")
        }
        #expect(world.halts.all.isEmpty, "\(row)")
    }

    /// The door reads the switch before anything else: with the host never
    /// started, stopped, or a stop asked whose turn is still to come, a
    /// record is one closed code and no event. After an off and an on its
    /// slot is gone, and a record for it is one closed code too.
    @Test(arguments: ["never started", "stopped", "a stop asked"])
    func theRecordDoorDoesNothingWhileRepliesAreOff(_ row: String) throws {
        let world = try World(start: row != "never started")
        let host = world.started
        let reads: Int = world.keyReads.count
        var slot: ReplySlotID = Fixtures.slotID
        var links: [ReplyLinkSession] = []
        if row != "never started" {
            let (session, id) = try world.idle("zz-claim-a")
            slot = try world.mint(id)
            links.append(session)
        }
        if row == "a stop asked" {
            let (other, _) = try world.idle("zz-claim-b")
            links.append(other)
            world.hold.next { $0 == World.clockName }
            #expect(other.say(.busy))
            #expect(world.hold.reached.next() != nil, "a turn is under way")
            host.recordRefused(slot)
            let stop = world.askStop(.repliesOff)
            #expect(stop.counted.next(within: World.threadSeconds) != nil, "read counted from a third thread")
            world.hold.release()
            guard world.returns(stop) else {
                Issue.record("the stop returns")
                return
            }
        } else {
            if row == "stopped" { host.kill(.repliesOff) }
            host.recordRefused(slot)
        }
        world.settle()
        let off: [String] = world.audits.all
        #expect(off.filter { $0 == "reply.record.idle" }.count == 1, "\(row): one closed code")
        #expect(!off.contains { $0.contains("reply.slot.unverified") || $0.contains("reply.slot.ignored") }, "\(row): no event")
        #expect(world.keyReads.count == reads, "\(row): no key read")
        for link in links { #expect(link.closed() && link.lines.all.isEmpty, "\(row): the link ended, unwritten to") }
        let statuses: Int = world.statuses.all.count
        #expect(statuses == (row == "never started" ? 0 : 1), "\(row): the stop's own status alone")
        #expect(host.start(), "\(row): on again")
        host.recordRefused(slot)
        world.settle()
        let on: [String] = Array(world.audits.all.dropFirst(off.count))
        #expect(on == ["reply.slot.ignored.noSlot"], "\(row): \(on)")
        #expect(world.statuses.all.count == statuses, "\(row): no status for it")
    }

    /// The door returns while the host's queue is held in a write that its
    /// peer does not read, with more such writes to come. A stop asked then
    /// lets the queue go, so a door that waited fails here and does not
    /// hang.
    @Test func theRecordDoorReturnsWhileAWriteIsUnderWay() throws {
        let digest = try #require(ReplyFrames.Digest(Array(SHA256.hash(data: Fixtures.text))))
        let first: Int = Self.written([.prepare(slot: World.slot(Fixtures.slotID), digest: digest)]).count
        let world = try World(peer: Self.room(Int32(first + 10)))
        let host = world.started
        var peers: [ReplyLinkRawPeer] = []
        for index in 0..<7 {
            let (peer, id) = try world.bare("zz-claim-\(index)")
            let slot = try world.mint(id)
            host.receive(try Fixtures.signed(slot: slot, shown: Fixtures.shown))
            #expect(world.audits.next(where: { $0 == "slot=" + slot.hex + " reply.slot.prepared" }) != nil)
            peers.append(peer)
        }
        let (open, openID) = try world.idle("zz-claim-open")
        let openSlot = try world.mint(openID)
        let (other, _) = try world.idle("zz-claim-other")
        // One turn ends the seven, each with its `cancel`, one by one.
        world.clock.set(2.5)
        #expect(other.say(.busy))
        for _ in 0..<10_000 where peers[0].unread <= first { Thread.sleep(forTimeInterval: 0.001) }
        #expect(peers[0].unread > first, "vacuity: the first write is under way")
        let returned = ApprovalsInbox<Void>()
        Thread {
            host.recordRefused(openSlot)
            returned.put(())
        }.start()
        let isBack: Bool = returned.next(within: World.threadSeconds) != nil
        let begun: Int = peers.filter { $0.unread > first }.count
        let stop = world.askStop(.remoteStop)
        #expect(isBack && begun < peers.count, "the door returned with \(begun) of \(peers.count) writes begun")
        guard world.returns(stop) else {
            Issue.record("the stop returns")
            return
        }
        world.settle()
        #expect(world.audits.all.filter { $0 == "reply.record.idle" }.count == 1, "its step ran behind that turn, with the switch off")
        #expect(!world.audits.all.contains(Self.counted(openSlot, 1)) && open.lines.all.isEmpty)
    }

    /// Every line the door brings is a closed code, a slot's random ID and a
    /// count: never what a link claims, its label or a reply's text.
    @Test func theRecordDoorsLinesHoldCodesAndCountsAlone() throws {
        let world = try World()
        let host = world.started
        let label = "zz-unlogged label (9), reply.slot"
        let claim = "zz-unlogged-claim-5c2a"
        let text: [UInt8] = Array("zz-unlogged text of a reply, count 9".utf8)
        let (session, id) = try world.idle(claim, label: label)
        let (slot, _) = try world.prepared(session, id, text: text)
        let (other, otherID) = try world.idle(claim, label: label)
        let openSlot = try world.mint(otherID)
        let before: Int = world.audits.all.count
        host.recordRefused(slot)
        for _ in 0..<4 { host.recordRefused(openSlot) }
        world.settle()
        let expected: [String] = [
            Self.counted(slot, 1), Self.counted(openSlot, 1), Self.counted(openSlot, 2),
            World.ended(openSlot, .refused, "thirdUnverified"), "reply.slot.ignored.noSlot",
        ]
        let lines: [String] = Array(world.audits.all.dropFirst(before))
        #expect(lines == expected, "\(lines)")
        host.kill(.repliesOff)
        host.recordRefused(slot)
        world.settle()
        #expect(world.audits.all.last == "reply.record.idle")
        let hidden: [String] = [
            "unlogged", label, claim, ReplyFrames.line(.turnEnd(session: World.claim(claim)), form: .link), ApprovalSigning.base64URL(text),
        ]
        for line in world.audits.all {
            #expect(!hidden.contains(where: line.contains), "\(line)")
        }
        #expect(session.closed() && other.closed())
    }

    // MARK: - The road to the reply's text

    @Test func theReplysTextLeavesOnceOnItsOwnLinkAndIsHeldNowhereAfter() throws {
        let world = try World()
        let (session, id) = try world.idle("zz-claim-a")
        let (other, _) = try world.idle("zz-claim-b")
        let (third, _) = try world.idle("zz-claim-c")
        let text = Array("a reply only one frame carries".utf8)
        let (slot, prepare) = try world.prepared(session, id, text: text)
        guard case .prepare(let preparedSlot, let digest)? = World.frame(prepare) else {
            Issue.record("a prepare line: \(prepare)")
            return
        }
        #expect(preparedSlot == World.slot(slot) && digest.bytes == Array(SHA256.hash(data: text)))
        #expect(!prepare.contains(ApprovalSigning.base64URL(text)), "prepare carries the digest, never the text")
        #expect(session.say(.ready(slot: World.slot(slot), session: World.claim("zz-claim-a"))))
        let line = try #require(session.lines.next(where: { $0.contains(#""frame":"commit""#) }))
        guard case .replyText(let textSlot, let sent)? = World.frame(line) else {
            Issue.record("a text line: \(line)")
            return
        }
        #expect(textSlot == World.slot(slot) && sent.bytes == text)
        world.settle()
        let host = world.started
        #expect(!host.queue.sync { ReplySlotTableTests.holds(host, text) }, "neither the host nor its table holds the text")
        #expect(other.lines.next(within: Self.short) == nil && third.lines.all.isEmpty, "two other links see nothing")
        // Once: a second ready closes the link and writes nothing more. The
        // session reads every line before the close, so none is still to come.
        #expect(session.say(.ready(slot: World.slot(slot), session: World.claim("zz-claim-a"))))
        #expect(session.closed(), "a second ready closes the link")
        #expect(world.audits.next(where: { $0 == World.ended(slot, .unconfirmed, "link.badFrame") }) != nil)
        #expect(session.lines.all.filter { $0.contains(#""frame":"commit""#) }.count == 1)
    }

    @Test func aHeldReplyIsFoundBeforeItsWrite() throws {
        let world = try World()
        let (session, id) = try world.idle()
        let text = Array("a reply held until ready".utf8)
        _ = try world.prepared(session, id, text: text)
        world.settle()
        let host = world.started
        #expect(host.queue.sync { ReplySlotTableTests.holds(host, text) }, "vacuity: the search finds a held text")
    }

    @Test(arguments: ["late", "notReady"])
    func aLateReadyOrNotReadyCommitsNothing(_ row: String) throws {
        let world = try World()
        let (session, id) = try world.idle()
        let (slot, _) = try world.prepared(session, id)
        if row == "late" {
            world.clock.set(2.5)
            #expect(session.say(.ready(slot: World.slot(slot), session: World.claim(World.claimText))))
        } else {
            #expect(session.say(.notReady(slot: World.slot(slot))))
        }
        #expect(session.lines.next(where: { $0.contains(#""frame":"cancel""#) }) != nil, "\(row): cancel goes to the link")
        let status = try #require(world.statuses.next())
        #expect(status.slot == slot && status.code == .notDelivered, "\(row)")
        #expect(!session.lines.all.contains { $0.contains(#""frame":"commit""#) }, "\(row): nothing committed")
    }

    // MARK: - The verify hop

    @Test func theKeyIsReadOffTheLinkQueueAndTheResultAppliedOnIt() throws {
        let world = try World()
        let (session, id) = try world.idle()
        _ = try world.prepared(session, id)
        #expect(world.keyReads.count >= 1 && !world.keyReads.anyOnHostQueue, "the key store is never read on the host's queue")
    }

    @Test func aHeldKeyReadBlocksNoLinkAndNoStop() throws {
        let world = try World()
        let (first, firstID) = try world.idle("zz-claim-a")
        let (second, secondID) = try world.idle("zz-claim-b")
        let (secondSlot, _) = try world.prepared(second, secondID)
        let firstSlot = try world.mint(firstID)
        world.keyReads.hold()
        // Whatever fails below, no read stays held after the test.
        defer { world.keyReads.release() }
        let before = world.keyReads.count
        world.started.receive(try Fixtures.signed(slot: firstSlot, shown: Fixtures.shown))
        #expect(world.keyReads.started.next(where: { _ in world.keyReads.count > before }) != nil, "the read is held")
        #expect(second.say(.ready(slot: World.slot(secondSlot), session: World.claim("zz-claim-b"))))
        #expect(second.lines.next(where: { $0.contains(#""frame":"commit""#) }) != nil, "another slot commits meanwhile")
        let killed = ApprovalsInbox<Void>()
        let host = world.started
        // On a thread of its own, never a shared queue: a loaded runner
        // cannot leave it waiting for one.
        Thread {
            host.kill(.quit)
            killed.put(())
        }.start()
        #expect(killed.next() != nil, "a stop returns while the read is held")
        let statusesAtKill = world.statuses.all.count
        world.keyReads.release()
        #expect(world.audits.next(where: { $0 == "reply.slot.ignored.noSlot" }) != nil, "the late result reaches the table")
        world.settle()
        #expect(!first.lines.all.contains { $0.contains(#""frame":"prepare""#) }, "no prepare after the stop")
        #expect(world.statuses.all.count == statusesAtKill, "no status after the stop")
    }

    @Test func refusedRepliesCountAndTheNinthEvidenceIsDropped() throws {
        let world = try World()
        let (session, id) = try world.idle()
        let slot = try world.mint(id)
        let good = try Fixtures.signed(slot: slot, shown: Fixtures.shown)
        let forged = Fixtures.evidence(good, signature: Data(repeating: 1, count: 64))
        // A malformed name counts for nothing.
        world.started.receive(Fixtures.evidence(good, slot: "zz"))
        #expect(world.audits.next(where: { $0 == "reply.unverified.malformedSlot" }) != nil)
        for count in 1...2 {
            world.started.receive(forged)
            #expect(world.audits.next(where: { $0 == "slot=" + slot.hex + " reply.slot.unverified count=\(count)" }) != nil)
        }
        world.started.receive(forged)
        #expect(world.audits.next(where: { $0 == World.ended(slot, .refused, "thirdUnverified") }) != nil, "the third ends it")
        #expect(world.statuses.next() == World.Status(slot: slot, code: .refused, reply: []))
        // At most eight wait or run (the first holds the verifier's queue);
        // a ninth is dropped and counted against no slot.
        // The second session is kept too: its link must outlive the mint.
        let (second, secondID) = try world.idle("zz-claim-b")
        let held = try world.mint(secondID)
        world.keyReads.hold()
        defer { world.keyReads.release() }
        let before = world.keyReads.count
        for _ in 0..<8 { world.started.receive(forged) }
        #expect(world.keyReads.started.next(where: { _ in world.keyReads.count > before }) != nil, "the first read is held")
        world.started.receive(Fixtures.evidence(good, slot: held.hex))
        #expect(world.audits.next(where: { $0 == "reply.evidence.full" }) != nil)
        world.keyReads.release()
        world.settle()
        #expect(!world.audits.all.contains("slot=" + held.hex + " reply.slot.unverified count=1"), "the ninth counts for nothing")
        _ = (session, second)
    }

    /// The verifier's line for a refused record reaches the audit sink as
    /// its reason alone, whatever slot the record names.
    @Test func aRefusedRecordsLineIsItsReasonAlone() throws {
        let world = try World()
        let (session, id) = try world.idle()
        let slot = try world.mint(id)
        let good = try Fixtures.signed(slot: slot, shown: Fixtures.shown)
        world.started.receive(Fixtures.evidence(good, signature: Data(repeating: 1, count: 64)))
        #expect(world.audits.next(where: { $0.contains("reply.unverified.") }) == "reply.unverified.signatureInvalid")
        for reason in ReplyUnverifiedReason.allCases {
            let line = ReplyVerifierAudit(slot: slot, reason: reason)
            #expect(line.code.contains(slot.hex), "vacuity: the line names the slot")
            #expect(ReplyLinkHost.Audit.verifier(line).code == "reply.unverified." + reason.rawValue)
        }
        _ = session
    }

    @Test func evidenceForAHostNotRunningIsDroppedUnread() throws {
        let world = try World(start: false)
        let before = world.keyReads.count
        world.started.receive(try Fixtures.signed())
        #expect(world.audits.next(where: { $0 == "reply.evidence.idle" }) != nil)
        #expect(world.keyReads.count == before, "no key read")
    }

    // MARK: - Ticks

    @Test func theTickRunsWhileASlotIsHeldAndEndsItsWindows() throws {
        var limits = World.slow
        limits.tickInterval = 0.05
        let world = try World(limits: limits)
        let host = world.started
        #expect(!host.isTicking, "no slot, no timer")
        let (session, id) = try world.idle()
        let (slot, _) = try world.prepared(session, id)
        #expect(host.isTicking, "a slot, a timer")
        world.clock.set(2.1)
        #expect(world.audits.next(where: { $0 == World.ended(slot, .notDelivered, "readyLate") }) != nil, "within one tick")
        #expect(session.lines.next(where: { $0.contains(#""frame":"cancel""#) }) != nil)
        world.settle()
        #expect(!host.isTicking, "no slot, no timer")
        #expect(!host.queue.sync { ReplySlotTableTests.holds(host, Fixtures.text) }, "its text is gone")
        // A slot whose clocks drifted apart ends expired.
        world.clock.set(40)
        let drifted = try world.mint(id)
        world.clock.set(43, slept: 3)
        #expect(world.audits.next(where: { $0 == World.ended(drifted, .expired, "slept") }) != nil, "within one tick")
    }

    // MARK: - The stop, part 1

    @Test func aStopWritesNothingReadsNoKeyAndClosesEveryLink() throws {
        let world = try World()
        let (preparing, preparingID) = try world.idle("zz-claim-a")
        let (open, openID) = try world.idle("zz-claim-b")
        _ = try world.prepared(preparing, preparingID)
        _ = try world.mint(openID)
        let unadmitted = world.session()
        world.settle()
        let reads = world.keyReads.count
        let heard: [Int] = [preparing.lines.all.count, open.lines.all.count]
        world.started.kill(.repliesOff)
        for session in [preparing, open, unadmitted] { #expect(session.closed(), "every link ends") }
        #expect([preparing.lines.all.count, open.lines.all.count] == heard, "no byte after the stop began")
        #expect(world.keyReads.count == reads, "no key read")
        #expect(world.folderEntries.isEmpty, "the socket is gone and nothing is written: \(world.folderEntries)")
        #expect(!world.started.isTicking)
    }

    @Test(arguments: ReplyKillCause.allCases)
    func aStopsStatusesFollowItsCause(_ cause: ReplyKillCause) throws {
        let world = try World()
        let (session, id) = try world.idle("zz-claim-a")
        let (open, openID) = try world.idle("zz-claim-b")
        let (slot, _) = try world.committed(session, id)
        let openSlot = try world.mint(openID)
        world.started.kill(cause)
        world.settle()
        let expected: [World.Status] = cause.asksForStatus
            ? [World.Status(slot: slot, code: .unconfirmed, reply: Array(SHA256.hash(data: Fixtures.text))),
               World.Status(slot: openSlot, code: .withdrawn, reply: [])]
            : []
        #expect(world.statuses.all == expected, "\(cause)")
        #expect(world.halts.all.isEmpty, "\(cause)")
        _ = open
    }

    @Test func aStopWithSixtyFourLinksOpenReturnsAtOnce() throws {
        let world = try World()
        var peers: [ReplyLinkRawPeer] = []
        for index in 0..<64 {
            let peer = try #require(ReplyLinkRawPeer(world.socketPath))
            #expect(peer.write(ReplyFrames.line(World.hello("zz-claim-\(index)"), form: .link)))
            #expect(world.audits.next(where: { $0 == "reply.link.admitted" }) != nil)
            peers.append(peer)
        }
        let start = ContinuousClock.now
        world.started.kill(.quit)
        let took = start.duration(to: .now)
        #expect(took < .seconds(5), "\(took)")
        for peer in peers { #expect(peer.readToEnd(within: 5) == [], "each sees its end, nothing written") }
    }

    // MARK: - The stop, counted as it is asked

    /// The socket sizes these rows give the host's end of each link.
    static func room(_ bytes: Int32) -> (Int32) -> SeamPeer? {
        { descriptor in
            var (size, low) = (bytes, Int32(1))
            let length = socklen_t(MemoryLayout<Int32>.size)
            guard setsockopt(descriptor, SOL_SOCKET, SO_SNDBUF, &size, length) == 0,
                  setsockopt(descriptor, SOL_SOCKET, SO_SNDLOWAT, &low, length) == 0 else { return nil }
            return SeamSocket.peer(of: descriptor)
        }
    }

    /// The host's lines `frames` on a link, each with its newline.
    static func written(_ frames: [ReplyFrame]) -> [UInt8] {
        frames.flatMap { Array((ReplyFrames.line($0, form: .link) + "\n").utf8) }
    }

    /// A stop asked from another thread while a write is under way: a third
    /// thread reads it counted meanwhile, no other write of that turn or of
    /// a turn queued behind it starts, and the stop runs and returns. After
    /// a start the switch is on again, and the count has moved.
    @Test func aStopAskedWhileAWriteIsUnderWayStartsNoOther() throws {
        let digest = try #require(ReplyFrames.Digest(Array(SHA256.hash(data: Fixtures.text))))
        let prepare: (ReplySlotID) -> ReplyFrame = { .prepare(slot: World.slot($0), digest: digest) }
        let first: Int = Self.written([prepare(Fixtures.slotID)]).count
        let world = try World(peer: Self.room(Int32(first + 10)))
        let host = world.started
        // Seven links with a slot prepared on each, one with a slot open,
        // and one with none.
        var preparing: [(peer: ReplyLinkRawPeer, slot: ReplySlotID)] = []
        for index in 0..<7 {
            let (peer, id) = try world.bare("zz-claim-\(index)")
            let slot = try world.mint(id)
            host.receive(try Fixtures.signed(slot: slot, shown: Fixtures.shown))
            #expect(world.audits.next(where: { $0 == "slot=" + slot.hex + " reply.slot.prepared" }) != nil)
            preparing.append((peer, slot))
        }
        let (open, openID) = try world.idle("zz-claim-open")
        let openSlot = try world.mint(openID)
        let (other, _) = try world.idle("zz-claim-other")
        let evidence = try Fixtures.signed(slot: openSlot, shown: Fixtures.shown)
        let reads: Int = world.keyReads.count
        // One turn ends the seven, each with its `cancel`; the first of them
        // is under way when the stop is asked, with one more turn queued.
        world.clock.set(2.5)
        #expect(other.say(.busy))
        for _ in 0..<10_000 where preparing[0].peer.unread <= first { Thread.sleep(forTimeInterval: 0.001) }
        #expect(preparing[0].peer.unread > first, "vacuity: the first write is under way")
        host.receive(evidence)
        let stop = world.askStop(.remoteStop)
        let counted = stop.counted.next(within: World.threadSeconds)
        #expect(counted != nil, "read counted from a third thread")
        // The writes begun by now, and none after them.
        let begun: Int = preparing.prefix { $0.peer.unread > first }.count
        #expect(begun > 0 && begun < preparing.count, "vacuity: \(begun) begun")
        let heard: [[UInt8]?] = preparing.map { $0.peer.readToEnd(within: World.threadSeconds) }
        guard world.returns(stop) else {
            Issue.record("the stop returns")
            return
        }
        for (index, link) in preparing.enumerated() {
            let ready: [UInt8] = Self.written([prepare(link.slot)])
            let whole: [UInt8] = ready + Self.written([.cancel(slot: World.slot(link.slot))])
            if index < begun {
                #expect(heard[index].map { $0.count > first && whole.starts(with: $0) } == true, "link \(index): begun before the stop was counted")
            } else {
                #expect(heard[index] == ready, "link \(index): no later write of that turn")
            }
        }
        #expect(open.closed() && open.lines.all.isEmpty, "no write of the turn behind it")
        #expect(world.audits.all.contains("reply.evidence.idle") && world.keyReads.count == reads)
        #expect(world.statuses.all.map(\.slot) == preparing.map(\.slot) + [openSlot] && world.halts.all.isEmpty)
        // Off and on: the switch is on again, and the count stays moved.
        #expect(host.start())
        #expect(host.stops.all >= (counted?.all ?? .max), "the count only rises")
        let (again, againID) = try world.idle("zz-claim-again")
        _ = try world.committed(again, againID, claim: "zz-claim-again")
    }

    /// A stop asked before a `ready` is read: the table reads the switch off
    /// at it, the reply's text never leaves, and that turn writes nothing.
    @Test func aReadyReadAfterAStopIsAskedCommitsNothing() throws {
        let world = try World()
        let (early, earlyID) = try world.idle("zz-claim-early")
        let (earlySlot, earlyLine) = try world.prepared(early, earlyID)
        world.clock.set(1.5)
        let (session, id) = try world.idle("zz-claim-a")
        let (slot, line) = try world.prepared(session, id)
        // The first slot's window is over, the second's is not.
        world.clock.set(2.5)
        world.hold.next { $0 == World.clockName }
        #expect(session.say(.ready(slot: World.slot(slot), session: World.claim("zz-claim-a"))))
        #expect(world.hold.reached.next() != nil, "the ready's turn is under way")
        let stop = world.askStop(.repliesOff)
        #expect(stop.counted.next(within: World.threadSeconds) != nil, "read counted from a third thread")
        world.hold.release()
        guard world.returns(stop) else {
            Issue.record("the stop returns")
            return
        }
        #expect(session.closed() && early.closed(), "every link ends")
        #expect(world.audits.all.contains(World.ended(slot, .notDelivered, "latchOff")), "the switch read off at ready")
        #expect(world.audits.all.contains(World.ended(earlySlot, .notDelivered, "readyLate")), "vacuity: a later write was asked for")
        #expect(session.lines.all == [line] && early.lines.all == [earlyLine], "nothing written: \(session.lines.all) \(early.lines.all)")
        #expect(world.halts.all.isEmpty)
    }

    /// A tail asked for in a turn queued behind a stop that was asked: the
    /// door reads the switch off, and no request is written.
    @Test func aTailAskedForBehindAStopIsNotRequested() throws {
        let world = try World()
        let (session, id) = try world.idle("zz-claim-a")
        let (other, _) = try world.idle("zz-claim-b")
        world.hold.next { $0 == World.clockName }
        #expect(other.say(.busy))
        #expect(world.hold.reached.next() != nil, "a turn is under way")
        world.ask(id)
        let stop = world.askStop(.repliesOff)
        #expect(stop.counted.next(within: World.threadSeconds) != nil, "read counted from a third thread")
        world.hold.release()
        guard world.returns(stop) else {
            Issue.record("the stop returns")
            return
        }
        #expect(session.closed() && other.closed(), "every link ends")
        #expect(world.audits.all.contains("reply.tail.door.notRunning"), "one closed code")
        #expect(session.lines.all.isEmpty && other.lines.all.isEmpty, "nothing written: \(session.lines.all)")
        #expect(world.halts.all.isEmpty)
    }

    /// A stop asked once a step is decided and before its write: each of the
    /// host's writes stays unwritten.
    @Test(arguments: ["prepare", "commit", "cancel", "bye"])
    func aStopAskedBeforeAWriteLeavesItUnwritten(_ frame: String) throws {
        let world = try World()
        let host = world.started
        var writer: ReplyLinkSession
        let id: ReplyLinkID
        (writer, id) = try world.idle()
        var slot: ReplySlotID?
        switch frame {
        case "prepare":
            let minted = try world.mint(id)
            slot = minted
            world.hold.next { $0.hasSuffix(" reply.slot.prepared") }
            host.receive(try Fixtures.signed(slot: minted, shown: Fixtures.shown))
        case "commit":
            let prepared = try world.prepared(writer, id).0
            slot = prepared
            world.hold.next { $0.hasSuffix(" reply.slot.committed") }
            #expect(writer.say(.ready(slot: World.slot(prepared), session: World.claim(writer.claim))))
        case "cancel":
            let prepared = try world.prepared(writer, id).0
            slot = prepared
            world.hold.next { $0 == World.ended(prepared, .notDelivered, "notReady") }
            #expect(writer.say(.notReady(slot: World.slot(prepared))))
        default:
            writer = world.session()
            world.hold.next { $0 == "reply.link.helloRefused" }
            #expect(writer.line(Self.anotherVersion))
        }
        #expect(world.hold.reached.next() != nil, "\(frame): the step is decided")
        let heard: [String] = writer.lines.all
        let stop = world.askStop(.repliesOff)
        #expect(stop.counted.next(within: World.threadSeconds) != nil, "\(frame): read counted from a third thread")
        world.hold.release()
        guard world.returns(stop) else {
            Issue.record("\(frame): the stop returns")
            return
        }
        #expect(writer.closed(), "\(frame): the link ends")
        #expect(writer.lines.all == heard, "\(frame): nothing written: \(writer.lines.all)")
        if let slot {
            let code: ReplyStatusCode = switch frame {
            case "prepare": .withdrawn
            case "commit": .unconfirmed
            default: .notDelivered
            }
            #expect(world.statuses.all.map(\.slot) == [slot] && world.statuses.all.first?.code == code, "\(frame): its one status")
        }
        #expect(world.halts.all.isEmpty, "\(frame)")
    }

    /// Every stop is counted, whether or not the host is running, and one
    /// whose cause asks for no status is counted as such.
    @Test(arguments: ReplyKillCause.allCases)
    func everyStopIsCountedByItsCause(_ cause: ReplyKillCause) throws {
        for running in [true, false] {
            let world = try World(start: running)
            let before: ReplyLinkHost.Stops = world.started.stops
            world.started.kill(cause)
            let after: ReplyLinkHost.Stops = world.started.stops
            #expect(after.all > before.all, "\(cause), running: \(running)")
            #expect(after.withNoStatus == before.withNoStatus + (cause.asksForStatus ? 0 : 1), "\(cause), running: \(running)")
        }
    }

    /// A stop run from inside a turn is counted before its statuses and the
    /// trip sink.
    @Test(arguments: ["a trip", "the link lost", "the start window over"])
    func aStopRunInsideATurnIsCountedBeforeItsStatusesAndTheTripSink(_ row: String) throws {
        let world = try World()
        let (session, id) = try world.idle("zz-claim-a")
        let (other, otherID) = try world.idle("zz-claim-b")
        let slot: ReplySlotID = row == "a trip" ? try world.mint(id) : try world.committed(session, id).0
        let open = try world.mint(otherID)
        let before: ReplyLinkHost.Stops = world.started.stops
        switch row {
        case "a trip": #expect(session.say(.trip(.kept)))
        case "the link lost": session.close()
        default:
            world.clock.set(6.6)
            #expect(session.say(.result(slot: World.slot(slot), dropped: nil)))
        }
        #expect(world.halts.next() != nil, "\(row): the trip sink is told")
        let counted = ReplyLinkHost.Stops(all: before.all + 1, withNoStatus: before.withNoStatus)
        #expect(world.statusStops.all.filter { $0.slot == open }.map(\.stops) == [counted], "\(row): read from the open slot's status")
        #expect(world.haltStops.all == [counted], "\(row): read from the trip sink")
        #expect(other.closed(), "\(row): the stop ran")
    }

    @Test func afterAStopNothingCommitsAndAStartKeepsTheHourlyCount() throws {
        let world = try World()
        let host = world.started
        var sessions: [(ReplyLinkSession, ReplyLinkID)] = []
        for index in 0..<3 { sessions.append(try world.idle("zz-claim-\(index)")) }
        // Fifty-nine mints in the hour, each ended at once, and each round's
        // link then reports idle again; the sixtieth is prepared when the
        // stop comes.
        for round in 0..<59 {
            world.clock.set(Double(round) * 10)
            let (session, id) = sessions[round % 3]
            let slot = try world.mint(id)
            #expect(session.say(.busy))
            #expect(world.audits.next(where: { $0 == World.ended(slot, .withdrawn, "withdrawal.turnStarted") }) != nil)
            #expect(session.say(.turnEnd(session: World.claim(session.claim))))
            #expect(world.idles.next() == id)
        }
        let (session, id) = sessions[2]
        world.clock.set(590)
        let (slot, _) = try world.prepared(session, id)
        host.kill(.quit)
        #expect(session.closed())
        #expect(!session.say(.ready(slot: World.slot(slot), session: World.claim("zz-claim-2"))), "the link is gone")
        #expect(world.door(id) == nil, "the door refuses")
        let reads = world.keyReads.count
        host.receive(try Fixtures.signed(slot: slot, shown: Fixtures.shown))
        #expect(world.audits.next(where: { $0 == "reply.evidence.idle" }) != nil && world.keyReads.count == reads, "the switch is off")
        #expect(!session.lines.all.contains { $0.contains(#""frame":"commit""#) }, "nothing commits")
        #expect(host.start(), "a start listens again")
        let (fresh, freshID) = try world.idle("zz-claim-new")
        #expect(world.door(freshID) == .refused(.hourly), "with no slot, the hourly count kept")
        _ = fresh
    }

    @Test(arguments: ReplyFrames.TripCode.allCases)
    func aTripStopsRepliesAndTellsItsCodeOnce(_ code: ReplyFrames.TripCode) throws {
        for state in ["committed", "open", "none"] {
            let world = try World()
            let (session, id) = try world.idle("zz-claim-a")
            let (bystander, bystanderID) = try world.idle("zz-claim-b")
            let bystanderSlot = try world.mint(bystanderID)
            var slot: ReplySlotID?
            switch state {
            case "committed": slot = try world.committed(session, id).0
            case "open": slot = try world.mint(id)
            default: break
            }
            #expect(session.say(.trip(code)))
            #expect(world.halts.next() == ReplyLinkHost.Halt.heard(code), "\(code) \(state): told once, with its code")
            for each in [session, bystander] { #expect(each.closed(), "\(code) \(state): every link ends") }
            world.settle()
            #expect(world.halts.all.count == 1)
            #expect(!world.socketExists, "part 1 ran")
            var ended: [ReplySlotID] = [bystanderSlot]
            if let slot { ended.append(slot) }
            #expect(Set(world.statuses.all.map(\.slot)) == Set(ended), "\(code) \(state): a status for every slot it ended")
            #expect(world.audits.all.contains("reply.link.halted." + ReplyLinkHost.Halt.heard(code).token))
        }
    }

    /// The one real-time row: a full-size text to a peer that reads nothing.
    @Test func aFullTextToAPeerThatReadsNothingEndsItsLink() throws {
        let world = try World()
        let (other, _) = try world.idle("zz-claim-other")
        let peer = try #require(ReplyLinkRawPeer(world.socketPath))
        #expect(peer.write(ReplyFrames.line(World.hello("zz-claim-silent"), form: .link)))
        #expect(world.audits.next(where: { $0 == "reply.link.admitted" }) != nil)
        #expect(peer.write(ReplyFrames.line(.turnEnd(session: World.claim("zz-claim-silent")), form: .link)))
        let id = try #require(world.idles.next())
        // The longest text the reply rules admit: 2,000 code points of four
        // bytes each.
        let text: [UInt8] = Array(String(repeating: "\u{1F600}", count: ReplyTextPolicy.maxScalarCount).utf8)
        #expect(ReplyTextPolicy.replyRefusal(text) == nil && text.count == 4 * ReplyTextPolicy.maxScalarCount)
        let slot = try world.mint(id)
        world.started.receive(try Fixtures.signed(text: text, slot: slot, shown: Fixtures.shown))
        #expect(world.audits.next(where: { $0 == "slot=" + slot.hex + " reply.slot.prepared" }) != nil)
        let start = ContinuousClock.now
        #expect(peer.write(ReplyFrames.line(.ready(slot: World.slot(slot), session: World.claim("zz-claim-silent")), form: .link)))
        #expect(world.halts.next() == .noWord, "the link's end stops replies, told once, with no word")
        let took = start.duration(to: .now)
        #expect(took >= .seconds(1) && took < .seconds(10), "\(took)")
        #expect(world.audits.all.contains(World.ended(slot, .unconfirmed, "link.closed")), "its slot ends by the link row")
        #expect(other.closed(), "every other link sees its end")
    }

    @Test func aHostReleasedWithoutAStopLeavesNothingRunning() throws {
        let world = try World()
        let (session, id) = try world.idle()
        _ = try world.committed(session, id)
        let path = world.socketPath
        weak var gone: ReplyLinkHost?
        do {
            gone = world.host
            world.host = nil
        }
        #expect(gone == nil, "released")
        #expect(session.closed(), "its links close")
        #expect(!FileManager.default.fileExists(atPath: path), "its socket goes")
        let statuses = world.statuses.all.count
        let audits = world.audits.all.count
        #expect(world.halts.next(within: Self.short) == nil)
        #expect(world.statuses.all.count == statuses && world.audits.all.count == audits)
    }

    // MARK: - The Replies-off rule

    /// A table holding one slot on link 1 in `state` (minted at 0, prepared
    /// at 1 s, committed at 1.5 s), as the host would hold it.
    static func table(_ state: ReplySlotTableTests.State) throws -> (ReplySlotTable, ReplySlotID) {
        try ReplySlotTableTests.holding(state)
    }

    @Test func theRuleAsATableOverRealSteps() throws {
        typealias Table = ReplySlotTableTests
        let link1 = Table.link1
        let at = Fixtures.at
        var rows: [(String, ReplySlotStep, ReplyFrames.TripCode?, ReplyLinkHost.Halt?)] = []
        // No word.
        var held = try Self.table(.committed)
        rows.append(("the start window ended at a tick", held.0.apply(.tick, now: at(6.6, 0, nil)), nil, .noWord))
        for outcome in [ReplyLinkResult.started, .dropped] {
            held = try Self.table(.committed)
            rows.append(("a result after the window: \(outcome)", held.0.apply(.result(held.1, link: link1, outcome), now: at(6.6, 0, nil)), nil, .noWord))
        }
        held = try Self.table(.committed)
        rows.append(("the link closed, committed", held.0.apply(.linkEnded(link1, .closed), now: at(2, 0, nil)), nil, .noWord))
        held = try Self.table(.committed)
        rows.append(("a ready on a committed slot", held.0.apply(.ready(held.1, Table.link(1), sessionID: Table.session), now: at(2, 0, nil)),
                     nil, .noWord))
        held = try Self.table(.committed)
        rows.append(("a notReady on a committed slot", held.0.apply(.notReady(held.1, link: link1), now: at(2, 0, nil)), nil, .noWord))
        held = try Self.table(.committed)
        rows.append(("a result naming another slot", held.0.apply(.result(Fixtures.otherSlotID, link: link1, .started), now: at(2, 0, nil)),
                     nil, .noWord))
        // The trip, with its code, whatever the slot.
        for code in ReplyFrames.TripCode.allCases {
            for state in ReplySlotTableTests.State.allCases {
                held = try Self.table(state)
                rows.append(("a trip, \(state)", held.0.apply(.trip(link1), now: at(2, 0, nil)), code, .heard(code)))
            }
            var empty = Table.table()
            rows.append(("a trip, no slot", empty.apply(.trip(link1), now: at(2, 0, nil)), code, .heard(code)))
        }
        // Nothing: a kill, each cause, with a committed slot; every other code; no end.
        for cause in ReplyKillCause.allCases {
            held = try Self.table(.committed)
            rows.append(("a kill: \(cause)", held.0.apply(.kill(cause), now: at(2, 0, nil)), nil, nil))
        }
        held = try Self.table(.committed)
        rows.append(("delivered", held.0.apply(.result(held.1, link: link1, .started), now: at(2, 0, nil)), nil, nil))
        held = try Self.table(.committed)
        rows.append(("notDelivered", held.0.apply(.result(held.1, link: link1, .dropped), now: at(2, 0, nil)), nil, nil))
        held = try Self.table(.open)
        rows.append(("answeredAtMac", held.0.apply(.local(link1, .prompt), now: at(0.5, 0, nil)), nil, nil))
        held = try Self.table(.open)
        rows.append(("expired", held.0.apply(.tick, now: at(700, 0, nil)), nil, nil))
        held = try Self.table(.open)
        var refused: ReplySlotStep = ReplySlotStep()
        for _ in 0..<3 { refused = held.0.apply(.unverified(held.1), now: at(0.5, 0, nil)) }
        rows.append(("refused", refused, nil, nil))
        held = try Self.table(.open)
        rows.append(("withdrawn", held.0.apply(.withdrawal(link1, .turnStarted), now: at(0.5, 0, nil)), nil, nil))
        held = try Self.table(.committed)
        rows.append(("no end", held.0.apply(.withdrawal(link1, .turnStarted), now: at(2, 0, nil)), nil, nil))
        // A step that asks for the kill path, read with no code heard.
        held = try Self.table(.open)
        rows.append(("the kill path with no code heard", held.0.apply(.trip(link1), now: at(2, 0, nil)), nil, .noWord))
        for (name, step, code, expected) in rows {
            #expect(!step.audit.isEmpty || name == "no end", "vacuity: \(name)")
            #expect(ReplyLinkHost.repliesOffRule(step, heard: code) == expected, "\(name)")
        }
        // Every code but unconfirmed was read, each in a step that ended its slot.
        let codes = Set(rows.flatMap { $0.1.audit.compactMap { if case .ended(_, let code, _) = $0 { return code } else { return nil } } })
        #expect(codes == Set(ReplyStatusCode.allCases), "vacuity: every end code is read: \(codes)")
    }

    @Test func theStartWindowsEndStopsRepliesWithNoWord() throws {
        var limits = World.slow
        limits.tickInterval = 0.05
        let world = try World(limits: limits)
        let (session, id) = try world.idle("zz-claim-a")
        let (bystander, bystanderID) = try world.idle("zz-claim-b")
        let (slot, _) = try world.committed(session, id)
        let open = try world.mint(bystanderID)
        let heard = session.lines.all.count
        world.clock.set(6.6)
        #expect(world.halts.next() == .noWord, "told once, with no word")
        world.settle()
        let digest = Array(SHA256.hash(data: Fixtures.text))
        #expect(world.statuses.all == [World.Status(slot: slot, code: .unconfirmed, reply: digest),
                                       World.Status(slot: open, code: .withdrawn, reply: [])],
                "the slot's own status, then the stop's, then the sink: \(world.statuses.all)")
        for each in [session, bystander] { #expect(each.closed()) }
        #expect(session.lines.all.count == heard, "no byte after the slot ended")
        #expect(!world.socketExists && world.door(id) == nil)
        #expect(world.halts.next(within: Self.short) == nil && world.halts.all.count == 1)
    }

    @Test(arguments: ["the peer closes", "a ready", "a result naming another slot"])
    func aLinksLossWithItsSlotCommittedStopsReplies(_ row: String) throws {
        let world = try World()
        let (session, id) = try world.idle("zz-claim-a")
        let (bystander, _) = try world.idle("zz-claim-b")
        let (slot, _) = try world.committed(session, id)
        switch row {
        case "the peer closes": session.close()
        case "a ready": #expect(session.say(.ready(slot: World.slot(slot), session: World.claim("zz-claim-a"))))
        default: #expect(session.say(.result(slot: World.slot(Fixtures.otherSlotID), dropped: nil)))
        }
        #expect(world.halts.next() == .noWord, "\(row): told once, with no word")
        #expect(bystander.closed() && !world.socketExists, "\(row): part 1 ran")
        world.settle()
        #expect(world.statuses.all.first == World.Status(slot: slot, code: .unconfirmed, reply: Array(SHA256.hash(data: Fixtures.text))))
        #expect(world.halts.all.count == 1)
    }

    @Test(arguments: ["a frame on another link", "the mint door for another link", "the slot's own late start"])
    func whicheverTurnReadsTheClockFiresTheRule(_ row: String) throws {
        let world = try World()
        let (session, id) = try world.idle("zz-claim-a")
        let (other, otherID) = try world.idle("zz-claim-b")
        let (slot, _) = try world.committed(session, id)
        world.clock.set(6.6)
        switch row {
        case "a frame on another link":
            #expect(other.say(.busy))
        case "the mint door for another link":
            guard case .minted(let minted, _, _)? = world.door(otherID) else {
                Issue.record("the door's answer is the table's own")
                return
            }
            world.settle()
            #expect(world.statuses.all.contains(World.Status(slot: minted, code: .withdrawn, reply: [])), "the minted slot ends with the stop")
        default:
            #expect(session.say(.result(slot: World.slot(slot), dropped: nil)))
            #expect(world.audits.next(where: { $0 == "slot=" + slot.hex + " reply.lateStart" }) != nil, "the table's late-start line")
        }
        #expect(world.halts.next() == .noWord, "\(row)")
        world.settle()
        #expect(world.halts.all == [.noWord], "\(row): once")
        #expect(world.statuses.all.first?.slot == slot && world.statuses.all.first?.code == .unconfirmed)
    }

    @Test func theRuleFiresOncePerRunningPeriod() throws {
        var limits = World.slow
        limits.tickInterval = 0.05
        let world = try World(limits: limits)
        let host = world.started
        // Two windows that end in one tick: one stop, one sink, two statuses.
        let (first, firstID) = try world.idle("zz-claim-a")
        let (second, secondID) = try world.idle("zz-claim-b")
        let (firstSlot, _) = try world.committed(first, firstID, claim: "zz-claim-a")
        let (secondSlot, _) = try world.committed(second, secondID, claim: "zz-claim-b")
        world.clock.set(6.6)
        #expect(world.halts.next() == .noWord)
        world.settle()
        let unconfirmed = world.statuses.all.filter { $0.code == .unconfirmed }.map(\.slot)
        #expect(Set(unconfirmed) == [firstSlot, secondSlot])
        // Once: a stop from the door after it.
        host.kill(.repliesOff)
        #expect(world.halts.next(within: Self.short) == nil && world.halts.all.count == 1)
        // A new period is told once.
        world.clock.set(100)
        #expect(host.start())
        let (session, id) = try world.idle("zz-claim-c")
        _ = try world.committed(session, id, claim: "zz-claim-c")
        world.clock.set(106)
        #expect(world.halts.next() == .noWord)
        world.settle()
        #expect(world.halts.all == [.noWord, .noWord])
    }

    @Test func aTripOnACommittedSlotIsToldAsTheTrip() throws {
        let world = try World()
        let (session, id) = try world.idle()
        let (slot, _) = try world.committed(session, id)
        #expect(session.say(.trip(.late)))
        #expect(world.halts.next() == .late)
        world.settle()
        #expect(world.halts.all == [.late], "once, as the trip")
        #expect(world.statuses.all.first == World.Status(slot: slot, code: .unconfirmed, reply: Array(SHA256.hash(data: Fixtures.text))))
    }

    @Test func bytesWrittenBeforeTheCloseFireNothingMore() throws {
        let world = try World()
        let (session, id) = try world.idle("zz-claim-a")
        let (other, otherID) = try world.idle("zz-claim-b")
        let (slot, _) = try world.committed(session, id)
        let otherSlot = try world.mint(otherID)
        // The first trip's turn is held until the other link's bytes are out.
        world.hold.next { $0 == World.clockName }
        #expect(session.say(.trip(.kept)))
        #expect(world.hold.reached.next() != nil, "the trip's turn is under way")
        #expect(other.say(.trip(.command)))
        #expect(other.say(.ready(slot: World.slot(otherSlot), session: World.claim("zz-claim-b"))))
        world.hold.release()
        #expect(world.halts.next() != nil)
        world.settle()
        #expect(world.halts.next(within: Self.short) == nil && world.halts.all.count == 1, "one firing: \(world.halts.all)")
        _ = slot
    }

    @Test(arguments: ReplyKillCause.allCases)
    func aStopsStatusesForATextAwaitingItsStartFollowItsCause(_ cause: ReplyKillCause) throws {
        let world = try World()
        let (session, id) = try world.idle()
        let (slot, _) = try world.committed(session, id)
        world.started.kill(cause)
        world.settle()
        #expect(world.halts.next(within: Self.short) == nil, "\(cause)")
        let digest = Array(SHA256.hash(data: Fixtures.text))
        #expect(world.statuses.all == (cause.asksForStatus ? [World.Status(slot: slot, code: .unconfirmed, reply: digest)] : []))
    }

    @Test func evidenceWhileATextAwaitsItsStartFiresNothing() throws {
        let world = try World()
        let (session, id) = try world.idle("zz-claim-a")
        let (slot, _) = try world.committed(session, id)
        let good = try Fixtures.signed(slot: slot, shown: Fixtures.shown)
        world.started.receive(good)
        world.started.receive(Fixtures.evidence(good, signature: Data(repeating: 2, count: 64)))
        world.started.receive(Fixtures.evidence(good, slot: Fixtures.otherSlotID.hex))
        #expect(world.audits.next(where: { $0.hasSuffix("reply.unverified.noOpenSlot") }) != nil)
        world.settle()
        #expect(world.halts.next(within: Self.short) == nil && world.statuses.all.isEmpty, "evidence fires nothing")
        #expect(session.closes.next(within: Self.short) == nil)
    }

    @Test(arguments: ["one byte", "a byte more", "letter case"])
    func aReadyWhoseClaimDiffersCommitsNothing(_ row: String) throws {
        let world = try World()
        let claim = "zz-claim-0001"
        let differing: String = switch row {
        case "one byte": "zz-claim-0002"
        case "a byte more": "zz-claim-00011"
        default: "ZZ-claim-0001"
        }
        let (session, id) = try world.idle(claim)
        let (slot, _) = try world.prepared(session, id)
        #expect(session.say(.ready(slot: World.slot(slot), session: World.claim(differing))))
        #expect(session.closed(), "\(row): the link closes")
        #expect(world.audits.next(where: { $0 == World.ended(slot, .withdrawn, "sessionMismatch") }) != nil, "\(row)")
        #expect(!session.lines.all.contains { $0.contains(#""frame":"commit""#) }, "\(row): nothing committed")
        // An equal claim commits.
        let (equal, equalID) = try world.idle(claim)
        _ = try world.committed(equal, equalID, claim: claim)
    }
}

extension ReplyLinkWorld {
    /// The largest version below `version`: the patch less one; at patch 0,
    /// the minor less one with the largest patch; and so on.
    static func stepBelow(_ version: [Int]) -> [Int] {
        let top = ReplyFrames.maxVersionPart
        if version[2] > 0 { return [version[0], version[1], version[2] - 1] }
        if version[1] > 0 { return [version[0], version[1] - 1, top] }
        return [version[0] - 1, top, top]
    }

    /// The smallest version above `version`.
    static func stepAbove(_ version: [Int]) -> [Int] {
        let top = ReplyFrames.maxVersionPart
        if version[2] < top { return [version[0], version[1], version[2] + 1] }
        if version[1] < top { return [version[0], version[1] + 1, 0] }
        return [version[0] + 1, 0, 0]
    }
}
