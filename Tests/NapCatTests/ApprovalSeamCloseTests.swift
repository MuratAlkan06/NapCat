// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCatSeam

/// A closed seam connection delivers no further line: not one its peer writes
/// after the close, not one that waits unread in its socket, and not one read
/// in the same chunk as the line whose handler closed it. So a frame read
/// from the seam belongs to the connection that was open when it was read.
/// Both ends run in this process: a socket pair configured like a real
/// connection, or a real listener and client in a private scratch directory.
struct ApprovalSeamCloseTests {
    static let peer = SeamPeer(uid: geteuid(), tokenUID: geteuid(), pid: getpid())
    /// How long a test watches for a line that must not arrive. A line the
    /// seam delivers arrives within milliseconds.
    static let quietSeconds: Double = 0.5

    /// One end of a socket pair as a started connection on its own queue
    /// (the end a handler reads); the other end a bare descriptor the test
    /// writes to, configured like a connected seam socket so a write after
    /// the close fails instead of raising SIGPIPE.
    final class Pair: @unchecked Sendable {
        let queue: DispatchQueue
        let connection: SeamConnection
        let ours: Int32
        let theirs: Int32
        /// Every delivered line, waited on one by one.
        let lines = SeamInbox<String>()
        /// Every delivered line, never taken: the whole record.
        let delivered = SeamInbox<String>()
        let closes = SeamInbox<Void>()

        /// `trigger`: the line whose handler closes the connection.
        init(closingOn trigger: String? = nil) throws {
            var pair: [Int32] = [-1, -1]
            try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
            try #require(SeamSocket.configureConnected(pair[0]) && SeamSocket.configureConnected(pair[1]))
            let queue = DispatchQueue(label: "test.seam.close.pair")
            let connection = SeamConnection(descriptor: pair[0], peer: ApprovalSeamCloseTests.peer, queue: queue)
            ours = pair[0]
            theirs = pair[1]
            self.queue = queue
            self.connection = connection
            let lines = self.lines
            let delivered = self.delivered
            let closes = self.closes
            queue.sync {
                connection.start(onLine: { [weak connection] bytes in
                    let line = String(decoding: bytes, as: UTF8.self)
                    delivered.put(line)
                    lines.put(line)
                    if line == trigger { connection?.close() }
                }, onClose: { closes.put(()) })
            }
        }

        deinit {
            Darwin.close(theirs)
        }

        /// Writes `text` from the far end in one call; true when all of it
        /// went into the socket.
        func write(_ text: String) -> Bool {
            let bytes = Array(text.utf8)
            return bytes.withUnsafeBytes { Darwin.write(theirs, $0.baseAddress, $0.count) } == bytes.count
        }

        /// Whether bytes wait unread on the connection's end within
        /// `seconds` (a poll: nothing is read).
        func bytesWaiting(within seconds: Double) -> Bool {
            var ready = pollfd(fd: ours, events: Int16(POLLIN), revents: 0)
            return poll(&ready, 1, Int32(seconds * 1_000)) == 1 && ready.revents & Int16(POLLIN) != 0
        }

        /// Whether the far end reads the end of the stream within `seconds`:
        /// the connection's descriptor is released. Returns the moment it is.
        func farEndSeesTheClose(within seconds: Double) -> Bool {
            let deadline = Date().addingTimeInterval(seconds)
            var buffer = [UInt8](repeating: 0, count: 256)
            while deadline.timeIntervalSinceNow > 0 {
                var ready = pollfd(fd: theirs, events: Int16(POLLIN), revents: 0)
                let polled = poll(&ready, 1, Int32(max(1, deadline.timeIntervalSinceNow * 1_000)))
                if polled < 0 && errno != EINTR { return false }
                guard polled > 0 else { continue }
                let count = read(theirs, &buffer, buffer.count)
                if count == 0 || (count < 0 && errno == ECONNRESET) { return true }
            }
            return false
        }
    }

    // MARK: - After the close

    /// Lines delivered before the close arrive whole and in order; nothing
    /// after: not the end of a line begun before the close, not a line
    /// written while the close runs, not one written once it is done.
    @Test func noLineIsDeliveredAfterTheClose() throws {
        let pair = try Pair()
        #expect(pair.write("one\ntwo\n"))
        #expect(pair.write("three\nfou"))
        #expect(pair.lines.next() == "one")
        #expect(pair.lines.next() == "two")
        #expect(pair.lines.next() == "three")
        // Written while the connection's queue still runs the close, so the
        // bytes reach its socket before the descriptor is released.
        let lateWritten: Bool = pair.queue.sync { () -> Bool in
            pair.connection.close()
            return pair.write("r\nfive\n")
        }
        #expect(lateWritten, "vacuity: the late bytes reached the connection's socket")
        #expect(pair.closes.next() != nil, "the close is reported")
        #expect(pair.farEndSeesTheClose(within: ApprovalSeamTests.closeObservationSeconds),
                "the connection's descriptor is released")
        _ = pair.write("six\n")
        #expect(pair.lines.next(within: Self.quietSeconds) == nil, "no line after the close")
        #expect(pair.delivered.all == ["one", "two", "three"])
        #expect(pair.queue.sync { !pair.connection.isOpen })
    }

    /// A line that waits unread in the socket when the connection closes
    /// (its read already signalled, its handler not yet run) is dropped.
    @Test func aLineWaitingInTheSocketAtTheCloseIsDropped() throws {
        let pair = try Pair()
        #expect(pair.write("first\n"))
        #expect(pair.lines.next() == "first")
        let (written, waiting): (Bool, Bool) = pair.queue.sync { () -> (Bool, Bool) in
            let written = pair.write("unread\n")
            let waiting = pair.bytesWaiting(within: 5)
            pair.connection.close()
            return (written, waiting)
        }
        #expect(written && waiting, "vacuity: the line sat unread in the socket when the connection closed")
        #expect(pair.closes.next() != nil)
        #expect(pair.farEndSeesTheClose(within: ApprovalSeamTests.closeObservationSeconds))
        #expect(pair.lines.next(within: Self.quietSeconds) == nil, "the unread line is dropped")
        #expect(pair.delivered.all == ["first"])
    }

    /// A handler that closes its connection gets no further line, not even
    /// one read in the same chunk as the line it is handling.
    @Test func aHandlerThatClosesGetsNoFurtherLine() throws {
        let pair = try Pair(closingOn: "two")
        #expect(pair.write("one\ntwo\nthree\nfour\nhal"))
        #expect(pair.closes.next() != nil, "the second line's handler closed the connection")
        #expect(pair.farEndSeesTheClose(within: ApprovalSeamTests.closeObservationSeconds))
        _ = pair.write("f\n")
        #expect(pair.lines.next() == "one")
        #expect(pair.lines.next() == "two")
        #expect(pair.lines.next(within: Self.quietSeconds) == nil, "nothing after the closing line")
        #expect(pair.delivered.all == ["one", "two"])
    }

    // MARK: - Closing twice

    /// A second and a third close change nothing: the close is reported
    /// once, no line arrives, and nothing is sent.
    @Test func closingTwiceIsHarmlessAndDeliversNothing() throws {
        let pair = try Pair()
        #expect(pair.write("one\n"))
        #expect(pair.lines.next() == "one")
        let lateWritten: Bool = pair.queue.sync { () -> Bool in
            pair.connection.close()
            pair.connection.close()
            return pair.write("two\n")
        }
        #expect(lateWritten, "vacuity: the late line reached the connection's socket")
        #expect(pair.closes.next() != nil)
        #expect(pair.farEndSeesTheClose(within: ApprovalSeamTests.closeObservationSeconds))
        pair.queue.sync { pair.connection.close() }
        #expect(pair.closes.next(within: Self.quietSeconds) == nil, "the close is reported once")
        #expect(pair.lines.next(within: 0.05) == nil)
        #expect(pair.delivered.all == ["one"])
        #expect(!pair.queue.sync { pair.connection.send("x") }, "a closed connection sends nothing")
    }

    /// A connection closed twice closes its descriptor once: a descriptor
    /// that took the freed number in between stays open. The number is
    /// reused by the lowest-free rule; a round where another descriptor took
    /// it first is tried again.
    @Test func aSecondCloseLeavesADescriptorThatReusedTheNumberOpen() throws {
        let queue = DispatchQueue(label: "test.seam.close.reuse")
        var checked = false
        for _ in 0..<50 where !checked {
            var pair: [Int32] = [-1, -1]
            try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
            defer { Darwin.close(pair[1]) }
            let connection = SeamConnection(descriptor: pair[0], peer: Self.peer, queue: queue)
            queue.sync { connection.close() }
            let reused = dup(pair[1])
            try #require(reused >= 0)
            defer { Darwin.close(reused) }
            guard reused == pair[0] else { continue }
            queue.sync { connection.close() }
            #expect(fcntl(reused, F_GETFD) != -1, "the second close left the new descriptor open")
            checked = true
        }
        #expect(checked, "vacuity: a new descriptor took the closed one's number")
    }

    // MARK: - A new connection after a close

    /// NapCat's end: a real listener whose every accepted connection is
    /// started with its own handler, its lines tagged with its index.
    final class Listener: @unchecked Sendable {
        let queue = DispatchQueue(label: "test.seam.close.listener")
        let listener: SeamListener
        let connections = SeamInbox<SeamConnection>()
        let lines = SeamInbox<String>()
        let delivered = SeamInbox<String>()
        private let held = SeamInbox<SeamConnection>()
        private var accepted = 0

        init(_ fixture: SeamFixture) {
            listener = SeamListener(socketPath: fixture.socketPath, queue: queue)
        }

        func start() -> Bool {
            queue.sync {
                listener.start(onConnection: { [self] connection in
                    let index = accepted
                    accepted += 1
                    connection.start(onLine: { [self] in
                        let line = "\(index):" + String(decoding: $0, as: UTF8.self)
                        delivered.put(line)
                        lines.put(line)
                    }, onClose: {})
                    held.put(connection)
                    connections.put(connection)
                })
            }
        }

        func stop() { queue.sync { listener.stop() } }
    }

    /// The channel server's end: a link connected on `queue`, its lines
    /// going to `inbox` and `record`.
    static func link(_ fixture: SeamFixture, queue: DispatchQueue, inbox: SeamInbox<String>,
                     record: SeamInbox<String>) -> SeamConnection? {
        queue.sync {
            let connection = SeamClient.connect(socketPath: fixture.socketPath, queue: queue)
            connection?.start(onLine: {
                let line = String(decoding: $0, as: UTF8.self)
                record.put(line)
                inbox.put(line)
            }, onClose: {})
            return connection
        }
    }

    /// The channel server's link closes and it connects again; NapCat writes
    /// on the old connection and the new one. The closed link's handler gets
    /// nothing more, the new link's handler gets only the lines of its own
    /// connection, and NapCat's end of each connection reads only its own
    /// link's lines.
    @Test func aNewConnectionAfterACloseReceivesOnlyItsOwnLines() throws {
        let fixture = try SeamFixture()
        let napCat = Listener(fixture)
        #expect(napCat.start())
        defer { napCat.stop() }
        let linkQueue = DispatchQueue(label: "test.seam.close.links")
        let firstLines = SeamInbox<String>()
        let firstRecord = SeamInbox<String>()
        let secondLines = SeamInbox<String>()
        let secondRecord = SeamInbox<String>()

        let first = try #require(Self.link(fixture, queue: linkQueue, inbox: firstLines, record: firstRecord))
        let firstEnd = try #require(napCat.connections.next())
        #expect(linkQueue.sync { first.send("hello") })
        #expect(napCat.lines.next() == "0:hello")
        #expect(napCat.queue.sync { firstEnd.send("one") })
        #expect(firstLines.next() == "one")
        // NapCat writes while the link's queue still runs its close, so the
        // frame reaches the closed link's socket.
        let staleWritten: Bool = linkQueue.sync { () -> Bool in
            first.close()
            return napCat.queue.sync { () -> Bool in firstEnd.send("stale") }
        }
        #expect(staleWritten, "vacuity: NapCat's frame reached the closed link's socket")

        let second = try #require(Self.link(fixture, queue: linkQueue, inbox: secondLines, record: secondRecord))
        let secondEnd = try #require(napCat.connections.next())
        #expect(linkQueue.sync { second.send("again") })
        #expect(napCat.lines.next() == "1:again")
        #expect(napCat.queue.sync { secondEnd.send("two") })
        #expect(secondLines.next() == "two")
        _ = napCat.queue.sync { firstEnd.send("stale again") }

        #expect(firstLines.next(within: Self.quietSeconds) == nil, "the closed link gets nothing more")
        #expect(secondLines.next(within: Self.quietSeconds) == nil)
        #expect(firstRecord.all == ["one"])
        #expect(secondRecord.all == ["two"])
        #expect(napCat.delivered.all == ["0:hello", "1:again"])
        #expect(linkQueue.sync { !first.isOpen && second.isOpen })
        linkQueue.sync { second.close() }
        napCat.queue.sync {
            firstEnd.close()
            secondEnd.close()
        }
    }
}
