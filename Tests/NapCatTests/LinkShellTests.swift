// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// Command Line Tools frameworks folder does not ship.
import AppKit
import CryptoKit
@testable import NapCatLink
import NapCatSeam
@testable import NapCatWire
import Testing

/// F4 replies: the reply link helper's shell (`LinkShell`), run in this
/// process against a real listener in a private scratch home, through pipes
/// that stand for its stdin, stdout and error stream. The helper's own path,
/// its home, its working directory, its peer reader, its log and its exit
/// are handed in; no test runs a built helper.
struct LinkShellTests {
    /// How long a test waits for something that must happen (a loaded CI
    /// machine can be slow to deliver a close), and for something that must
    /// not.
    static let patience: Double = 30
    static let quiet: Double = 0.3
    static let workingDirectory = "/Users/someone/Projects/Demo App"

    static func thisUser(_ descriptor: Int32) -> SeamPeer? { SeamPeer(uid: geteuid(), tokenUID: geteuid(), pid: getpid()) }
    static func anotherUser(_ descriptor: Int32) -> SeamPeer? { SeamPeer(uid: geteuid() &+ 1, tokenUID: geteuid() &+ 1, pid: 1) }
    static func nobody(_ descriptor: Int32) -> SeamPeer? { nil }

    // MARK: - The rig

    /// A scratch home with a listener at the reply socket, three pipes and
    /// inboxes for what the shell reports. The shell owns the read end of
    /// its input and the write end of its output; the rig owns the rest.
    final class Rig: @unchecked Sendable {
        let root: String
        var home: String { root }
        let shellQueue = DispatchQueue(label: "test.link.shell")
        let serverQueue = DispatchQueue(label: "test.link.server")
        private(set) var listener: SeamListener?
        let connections = SeamInbox<SeamConnection>()
        let serverLines = SeamInbox<String>()
        let serverCloses = SeamInbox<Void>()
        let ends = SeamInbox<LinkEnd>()
        let notes = SeamInbox<LinkEnd>()
        private let held = SeamInbox<SeamConnection>()
        private let lock = NSLock()
        private var peerReads = 0
        let input: (read: Int32, write: Int32)
        let output: (read: Int32, write: Int32)
        let errors: (read: Int32, write: Int32)
        /// A second descriptor for the input's read end, kept by the rig, so
        /// a test can see whether the shell read a line.
        let inputWitness: Int32
        private var pending: [UInt8] = []
        var shell: LinkShell?

        init() throws {
            root = "/private/tmp/ncl-" + UUID().uuidString.prefix(8).lowercased()
            try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            input = try Self.pipe()
            output = try Self.pipe()
            errors = try Self.pipe()
            inputWitness = dup(input.read)
            _ = fcntl(input.write, F_SETNOSIGPIPE, 1)
            _ = fcntl(errors.write, F_SETNOSIGPIPE, 1)
            try #require(inputWitness >= 0 && LinkPaths.socketPath(home: root).utf8.count < 104)
        }

        static func pipe() throws -> (read: Int32, write: Int32) {
            var ends: [Int32] = [0, 0]
            try #require(Darwin.pipe(&ends) == 0)
            return (ends[0], ends[1])
        }

        deinit {
            serverQueue.sync { listener?.stop() }
            // The witness first: with the shell's own read end closed, a
            // write still waiting on a full pipe then fails at once.
            Darwin.close(inputWitness)
            writerQueue.sync {}
            closeInput()
            for descriptor in [output.read, errors.read, errors.write] { Darwin.close(descriptor) }
            try? FileManager.default.removeItem(atPath: root)
        }

        /// Listens at the reply socket under the home. `reading` false: the
        /// accepted connection is held and never read.
        func listen(reading: Bool = true) throws {
            let listener = SeamListener(socketPath: LinkPaths.socketPath(home: root), queue: serverQueue)
            let started: Bool = serverQueue.sync {
                listener.start(onConnection: { [self] connection in
                    if reading {
                        connection.start(onLine: { [self] in serverLines.put(String(decoding: $0, as: UTF8.self)) },
                                         onClose: { [self] in serverCloses.put(()) })
                    }
                    held.put(connection)
                    connections.put(connection)
                })
            }
            try #require(started, "the listener started")
            self.listener = listener
        }

        var peerReadCount: Int {
            lock.lock()
            defer { lock.unlock() }
            return peerReads
        }

        func linkSystem(ownPath: String? = LinkPaths.helper, home: String?? = nil, workingDirectory: String? = LinkShellTests.workingDirectory,
                    peer: @escaping (Int32) -> SeamPeer? = LinkShellTests.thisUser, frameTimeout: UInt64 = LinkShell.frameTimeout,
                    clock: @escaping () -> UInt64 = LinkSystem.continuousNanoseconds) -> LinkSystem {
            let resolvedHome: String? = home ?? root
            return LinkSystem(
                ownPath: { ownPath }, home: { resolvedHome }, workingDirectory: { workingDirectory },
                peerReader: { [self] descriptor in
                    lock.lock()
                    peerReads += 1
                    lock.unlock()
                    return peer(descriptor)
                },
                clock: clock, input: input.read, output: output.write, errorStream: errors.write, frameTimeout: frameTimeout,
                queue: shellQueue, note: { [self] in notes.put($0) }, exit: { [self] in ends.put($0) })
        }

        @discardableResult
        func start(_ system: LinkSystem) -> LinkShell {
            let shell = LinkShell(given: system)
            self.shell = shell
            shell.start()
            return shell
        }

        /// Starts a shell with the defaults and waits for its connection.
        func connected() throws -> SeamConnection {
            try listen()
            start(linkSystem())
            return try #require(connections.next(within: LinkShellTests.patience), "the shell connected")
        }

        /// Waits until the shell's queue has run everything handed to it so
        /// far: after a start, the shell has checked its peer and reads both
        /// sides.
        func settle() { shellQueue.sync {} }

        let writerQueue = DispatchQueue(label: "test.link.writer")

        /// Writes `line` and a line feed toward the shell, all of it: at once
        /// when it is short (the pipe holds it), otherwise from the rig's own
        /// queue (a full pipe never holds the test).
        func send(_ line: String) {
            let bytes = Array(line.utf8) + [0x0A]
            let descriptor = input.write
            let write = {
                var offset = 0
                while offset < bytes.count {
                    let written = bytes[offset...].withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
                    if written < 0 && errno == EINTR { continue }
                    guard written > 0 else { return }
                    offset += written
                }
            }
            if bytes.count <= 4_096 { write() } else { writerQueue.async(execute: write) }
        }

        /// Closes the test's end of the shell's input, once.
        func closeInput() {
            lock.lock()
            defer { lock.unlock() }
            guard !inputClosed else { return }
            inputClosed = true
            Darwin.close(input.write)
        }
        private var inputClosed = false

        func serverSend(_ connection: SeamConnection, _ line: String) {
            serverQueue.sync { _ = connection.send(line) }
        }

        func serverClose(_ connection: SeamConnection) {
            serverQueue.sync { connection.close() }
        }

        /// The next line the shell wrote toward the session, or nil at the end
        /// of its output or after `seconds`.
        func helperLine(within seconds: Double = LinkShellTests.patience) -> String? {
            let deadline = Date().addingTimeInterval(seconds)
            while true {
                if let newline = pending.firstIndex(of: 0x0A) {
                    let line = String(decoding: pending[..<newline], as: UTF8.self)
                    pending.removeSubrange(...newline)
                    return line
                }
                let left = deadline.timeIntervalSinceNow
                guard left > 0 else { return nil }
                var ready = pollfd(fd: output.read, events: Int16(POLLIN), revents: 0)
                guard poll(&ready, 1, Int32(left * 1000) + 1) > 0 else { continue }
                var buffer = [UInt8](repeating: 0, count: 65_536)
                let count = read(output.read, &buffer, buffer.count)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { return nil }
                pending += buffer[0..<count]
            }
        }

        /// Whether the shell's output is closed with nothing more in it.
        func helperOutputEnded(within seconds: Double = LinkShellTests.patience) -> Bool {
            helperLine(within: seconds) == nil && pending.isEmpty && isClosed(output.read)
        }

        func isClosed(_ descriptor: Int32) -> Bool {
            var ready = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&ready, 1, 0) > 0 else { return false }
            var byte: UInt8 = 0
            return read(descriptor, &byte, 1) == 0
        }

        /// The bytes still waiting in the input pipe (read through the
        /// witness): what the shell did not read.
        func unreadInput() -> String {
            let flags = fcntl(inputWitness, F_GETFL)
            _ = fcntl(inputWitness, F_SETFL, flags | O_NONBLOCK)
            var buffer = [UInt8](repeating: 0, count: 65_536)
            let count = read(inputWitness, &buffer, buffer.count)
            return count > 0 ? String(decoding: buffer[0..<count], as: UTF8.self) : ""
        }

        /// Whether nothing at all was written to the error stream.
        var errorStreamIsEmpty: Bool {
            var ready = pollfd(fd: errors.read, events: Int16(POLLIN), revents: 0)
            return poll(&ready, 1, 0) == 0
        }

        /// The shell's one end: exactly one exit and at most one note, each
        /// a closed code; nothing written to the error stream.
        func end(within seconds: Double = LinkShellTests.patience) -> LinkEnd? {
            guard let end = ends.next(within: seconds) else { return nil }
            #expect(ends.next(within: LinkShellTests.quiet) == nil, "the shell ended once")
            let noted = notes.all
            #expect(noted.count <= 1 && noted.allSatisfy { $0 == end }, "one note, the end's: \(noted.map(\.code))")
            #expect(noted.allSatisfy { LinkRelayTests.allEnds.contains($0) && $0.code.allSatisfy { $0.isLowercase || $0 == "." } })
            #expect(errorStreamIsEmpty, "the error stream stays empty")
            return end
        }
    }

    // MARK: - Fixtures

    static func slot(_ seed: UInt8) throws -> ReplyFrames.Slot { try LinkRelayTests.slot(seed) }

    static func hello() throws -> ReplyFrames.Hello { try LinkRelayTests.hello() }

    static func link(_ frame: ReplyFrame) -> String { ReplyFrames.line(frame, form: .link) }
    static func escaped(_ frame: ReplyFrame) -> String { ReplyFrames.line(frame, form: .escaped) }

    // MARK: - The one place, checked first

    /// The shell at `path` ends non-zero before any socket call, frame read
    /// or log line.
    static func expectRefusedPlace(_ path: String?) throws {
        let rig = try Rig()
        try rig.listen()
        rig.send(escaped(.busy))
        rig.start(rig.linkSystem(ownPath: path))
        let end = try #require(rig.end())
        #expect(end == .place && end.status != 0, "\(String(describing: path))")
        #expect(rig.notes.all.isEmpty, "no log line")
        #expect(rig.connections.next(within: quiet) == nil && rig.peerReadCount == 0, "no socket call")
        #expect(rig.unreadInput() == escaped(.busy) + "\n", "no frame read")
    }

    @Test func aRelativeBuildPathIsRefused() throws {
        try Self.expectRefusedPlace("dist/NapCat.app/Contents/MacOS/napcat-link")
    }

    @Test func theRightEndingUnderAnotherFolderIsRefused() throws {
        try Self.expectRefusedPlace("/Users/someone/Applications/NapCat.app/Contents/MacOS/napcat-link")
    }

    @Test func aTrailingSlashIsRefused() throws {
        try Self.expectRefusedPlace(LinkPaths.helper + "/")
    }

    @Test func aLongerNameIsRefused() throws {
        try Self.expectRefusedPlace(LinkPaths.helper + "2")
    }

    @Test func anotherLetterCaseIsRefused() throws {
        try Self.expectRefusedPlace(LinkPaths.helper.uppercased())
        try Self.expectRefusedPlace(LinkPaths.helper.replacingOccurrences(of: "NapCat.app", with: "napcat.app"))
    }

    @Test func anEmptyPathIsRefused() throws {
        try Self.expectRefusedPlace("")
    }

    @Test func noPathIsRefused() throws {
        try Self.expectRefusedPlace(nil)
    }

    @Test func theFixedPlaceIsOneConstant() {
        #expect(LinkPaths.helper == "/Applications/NapCat.app/Contents/MacOS/napcat-link")
        #expect(LinkPaths.app == "/Applications/NapCat.app")
        #expect(LinkPaths.marketplaceRoot == "/Applications/NapCat.app/Contents/Resources/claude")
        #expect(LinkPaths.pluginRoot == "/Applications/NapCat.app/Contents/Resources/claude/plugins/napcat")
        #expect(LinkPaths.armedFileRelativePath == "Library/Application Support/NapCat/approvals/napcat-reply-armed")
    }

    // MARK: - The production resolver

    /// The path of this test process's own image, as the kernel gives it:
    /// absolute, real, and its own canonical form.
    @Test func theRunningImagePathIsAbsoluteRealAndCanonical() throws {
        let path = try #require(LinkSystem.runningImagePath())
        #expect(path.hasPrefix("/") && FileManager.default.fileExists(atPath: path), "\(path)")
        var image = [CChar](repeating: 0, count: LinkSystem.imagePathBufferSize)
        try #require(proc_pidpath(getpid(), &image, UInt32(image.count)) > 0)
        let kernels = try #require(LinkSystem.text(image))
        #expect(path.utf8.elementsEqual(kernels.utf8), "the kernel's own bytes: \(kernels)")
        var canonical = [CChar](repeating: 0, count: Int(PATH_MAX))
        let resolved = try #require(realpath(path, &canonical))
        #expect(String(cString: resolved) == path)
        #expect(path != LinkPaths.helper)
        let directory = try #require(LinkSystem.currentDirectory())
        #expect(directory.hasPrefix("/") && directory == FileManager.default.currentDirectoryPath)
    }

    @Test func aCStringThatIsNotUTF8GivesNoText() {
        #expect(LinkSystem.text([0x2F, 0x61, 0]) == "/a")
        #expect(LinkSystem.text([0x2F, CChar(bitPattern: 0xC3), 0x28, 0]) == nil)
        #expect(LinkSystem.text([0x2F, 0x61, 0, 0x62]) == "/a")
    }

    // MARK: - The home, from the provider

    @Test func theSocketIsUnderTheProvidedHome() {
        #expect(LinkPaths.socketPath(home: "/Users/someone/home") == "/Users/someone/home/" + SeamPaths.directoryRelativePath + "/" + ReplyLinkPaths.socketName)
        #expect(SeamPaths.directoryRelativePath == "Library/Application Support/NapCat/approvals")
    }

    @Test func noHomeEndsTheShell() throws {
        for home in [String?.none, ""] {
            let rig = try Rig()
            try rig.listen()
            rig.start(rig.linkSystem(home: .some(home)))
            #expect(rig.end() == .home)
            #expect(rig.connections.next(within: Self.quiet) == nil && rig.peerReadCount == 0)
        }
    }

    // MARK: - The peer runs as this user, or nothing is read

    @Test func aListenerOfThisUserIsRelayed() throws {
        let rig = try Rig()
        let connection = try rig.connected()
        rig.send(Self.escaped(.busy))
        #expect(rig.serverLines.next(within: Self.patience) == Self.link(.busy))
        rig.serverSend(connection, Self.link(.tailRequest))
        #expect(rig.helperLine() == Self.escaped(.tailRequest))
        #expect(rig.peerReadCount == 1)
        rig.serverClose(connection)
        #expect(rig.end() == .socketClosed)
    }

    static func expectNothingRead(_ peer: @escaping (Int32) -> SeamPeer?) throws {
        let rig = try Rig()
        try rig.listen()
        rig.send(escaped(.busy))
        rig.start(rig.linkSystem(peer: peer))
        let end = try #require(rig.end())
        #expect(end == .peer && end.status != 0)
        #expect(rig.peerReadCount == 1)
        #expect(rig.unreadInput() == escaped(.busy) + "\n", "no frame read from the pipe")
        if let connection = rig.connections.next(within: quiet) {
            rig.serverSend(connection, link(.tailRequest))
        }
        #expect(rig.helperOutputEnded(within: patience), "no frame read from the socket")
    }

    @Test func aListenerOfAnotherUserIsNeverRead() throws {
        try Self.expectNothingRead(Self.anotherUser)
    }

    @Test func aListenerWhoseUserCannotBeReadIsNeverRead() throws {
        try Self.expectNothingRead(Self.nobody)
    }

    // MARK: - A whole reply through the shell

    @Test func aReplyCrossesTheShellWithTheLabelAndEndsOnBye() throws {
        let rig = try Rig()
        let connection = try rig.connected()
        let hello = try Self.hello()
        rig.send(Self.escaped(.hello(hello)))
        #expect(rig.serverLines.next(within: Self.patience) == Self.link(.hello(try #require(hello.stamped(label: "Demo App")))))
        let slot = try Self.slot(7)
        let value = "Ship it \u{2014} thanks"
        let digest = try LinkRelayTests.digest(of: Array(value.utf8))
        rig.serverSend(connection, Self.link(.prepare(slot: slot, digest: digest)))
        #expect(rig.helperLine() == Self.escaped(.prepare(slot: slot, digest: digest)))
        let ready = ReplyFrame.ready(slot: slot, session: try LinkRelayTests.session())
        rig.send(Self.escaped(ready))
        #expect(rig.serverLines.next(within: Self.patience) == Self.link(ready))
        let commit = ReplyFrame.replyText(slot: slot, text: try LinkRelayTests.text(value))
        rig.serverSend(connection, Self.link(commit))
        #expect(rig.helperLine() == Self.escaped(commit))
        rig.send(Self.escaped(.result(slot: slot, dropped: nil)))
        #expect(rig.serverLines.next(within: Self.patience) == Self.link(.result(slot: slot, dropped: nil)))
        rig.serverSend(connection, Self.link(.bye))
        #expect(rig.helperLine() == Self.escaped(.bye), "bye is handed on first")
        #expect(rig.helperOutputEnded())
        #expect(rig.end() == .bye)
        #expect(rig.serverCloses.next(within: Self.patience) != nil)
        #expect(rig.connections.next(within: Self.quiet) == nil, "nothing reconnects")
    }

    /// A reply's text the helper refuses closes the link: nothing reaches
    /// the session, and the socket closes.
    @Test func aRefusedCommitClosesTheLink() throws {
        let rig = try Rig()
        let connection = try rig.connected()
        let slot = try Self.slot(7)
        let digest = try LinkRelayTests.digest(of: Array("other".utf8))
        rig.serverSend(connection, Self.link(.prepare(slot: slot, digest: digest)))
        #expect(rig.helperLine() == Self.escaped(.prepare(slot: slot, digest: digest)))
        rig.send(Self.escaped(.ready(slot: slot, session: try LinkRelayTests.session())))
        #expect(rig.serverLines.next(within: Self.patience) != nil)
        rig.serverSend(connection, Self.link(.replyText(slot: slot, text: try LinkRelayTests.text("Ship it"))))
        #expect(rig.helperOutputEnded(), "the text never reaches the session")
        let end = try #require(rig.end())
        #expect(end == .reply(.digest) && end.status != 0)
        #expect(rig.serverCloses.next(within: Self.patience) != nil)
    }

    /// Each refused line, from either side, closes both sides once, with
    /// one closed code and nothing on the error stream.
    static let refusedLines: [(String, LinkHop, String, LinkEnd)] = [
        ("a host kind on the pipe", .pipe, "{\"frame\":\"tail?\"}", .refused(.pipe, .direction)),
        ("a session kind on the socket", .socket, "{\"frame\":\"busy\"}", .refused(.socket, .direction)),
        ("an unknown kind on the pipe", .pipe, "{\"frame\":\"zz\"}", .refused(.pipe, .kind)),
        ("a duplicate key on the socket", .socket, "{\"frame\":\"bye\",\"frame\":\"bye\"}", .refused(.socket, .shape)),
        ("another version on the pipe", .pipe,
         "{\"frame\":\"hello\",\"v\":2,\"kind\":\"terminal\",\"session\":\"s\",\"claude\":\"2.1.353\"}", .anotherVersion),
        ("a commit with no prepare", .socket,
         "{\"frame\":\"commit\",\"slot\":\"0102030405060708090a0b0c0d0e0f10\",\"text64\":\"b2s\"}", .reply(.unprepared)),
    ]

    @Test(arguments: refusedLines)
    func aRefusedLineClosesBothSidesOnce(_ row: (String, LinkHop, String, LinkEnd)) throws {
        let rig = try Rig()
        let connection = try rig.connected()
        if row.1 == .pipe {
            rig.send(row.2)
        } else {
            rig.serverSend(connection, row.2)
        }
        #expect(rig.end() == row.3, "\(row.0)")
        #expect(rig.helperOutputEnded(), "\(row.0): the session's side is closed")
        #expect(rig.serverCloses.next(within: Self.patience) != nil, "\(row.0): the socket is closed")
    }

    /// A line longer than the session's form allows ends the link unread.
    @Test func anOverlongPipeLineClosesTheLink() throws {
        let rig = try Rig()
        _ = try rig.connected()
        rig.send(String(repeating: "a", count: ReplyFrames.longestEscapedLine + 1))
        #expect(rig.end() == .refused(.pipe, .length))
        #expect(rig.serverCloses.next(within: Self.patience) != nil)
    }

    // MARK: - No write waits without bound

    /// The session never reads: a line toward it is not written whole by
    /// its deadline, and the link ends.
    @Test func aSessionThatNeverReadsEndsTheLinkWithinTheDeadline() throws {
        let rig = try Rig()
        try rig.listen()
        rig.start(rig.linkSystem(frameTimeout: 200_000_000))
        let connection = try #require(rig.connections.next(within: Self.patience))
        let started = Date()
        rig.serverQueue.async {
            for _ in 0..<20_000 where connection.send(Self.link(.tailRequest)) {}
        }
        #expect(rig.end() == .writeFailed(.pipe))
        #expect(Date().timeIntervalSince(started) < 20, "the end came within the deadline's reach")
        #expect(rig.serverCloses.next(within: Self.patience) != nil)
    }

    /// The host never reads: a line toward it is not written whole by the
    /// seam's whole-frame deadline, and the link ends.
    @Test func aHostThatNeverReadsEndsTheLinkWithinTheSeamsDeadline() throws {
        let rig = try Rig()
        try rig.listen(reading: false)
        rig.start(rig.linkSystem())
        _ = try #require(rig.connections.next(within: Self.patience))
        let tail = try #require(ReplyFrames.TailText([UInt8](repeating: UInt8(ascii: "a"), count: ReplyFrames.maxTailTextByteCount)))
        let started = Date()
        // One tail's line on the link form is longer than the two socket
        // buffers together.
        rig.send(Self.escaped(.tail(tail)))
        #expect(rig.end() == .writeFailed(.socket))
        #expect(Date().timeIntervalSince(started) < 20)
        #expect(rig.helperOutputEnded())
    }

    /// The pipe writer stops at its deadline: a deadline already passed
    /// writes nothing; a full pipe ends the write in time.
    @Test func thePipeWriterKeepsItsDeadline() throws {
        let ends = try Rig.pipe()
        defer {
            Darwin.close(ends.read)
            Darwin.close(ends.write)
        }
        let flags = fcntl(ends.write, F_GETFL)
        try #require(fcntl(ends.write, F_SETFL, flags | O_NONBLOCK) == 0)
        #expect(!LinkShell.writeWhole("late", to: ends.write, by: 100, clock: { 100 }))
        var ready = pollfd(fd: ends.read, events: Int16(POLLIN), revents: 0)
        #expect(poll(&ready, 1, 0) == 0, "nothing was written")
        #expect(LinkShell.writeWhole("in time", to: ends.write, by: 101, clock: { 100 }))
        let clock = LinkSystem.continuousNanoseconds
        let started = clock()
        let big = String(repeating: "a", count: 1_000_000)
        #expect(!LinkShell.writeWhole(big, to: ends.write, by: started + 150_000_000, clock: clock))
        #expect(clock() - started < 5_000_000_000, "the full pipe released the writer")
    }

    /// A reply's text toward the session keeps the end of its two seconds
    /// even when the line's own deadline is later.
    @Test func aReplysTextKeepsTheEndOfItsWindow() throws {
        let rig = try Rig()
        var reading: UInt64 = 1_000
        let shell = LinkShell(given: rig.linkSystem(frameTimeout: 10_000_000_000, clock: { reading }))
        let flags = fcntl(rig.output.write, F_GETFL)
        try #require(fcntl(rig.output.write, F_SETFL, flags | O_NONBLOCK) == 0)
        #expect(!shell.pass("commit", to: .pipe, by: 999), "the window had ended")
        #expect(rig.helperLine(within: Self.quiet) == nil)
        reading = 998
        #expect(shell.pass("commit", to: .pipe, by: 999))
        #expect(rig.helperLine() == "commit")
        Darwin.close(rig.input.read)
        Darwin.close(rig.output.write)
    }

    // MARK: - Either side's end ends the link, once

    @Test func theEndOfTheInputEndsTheLink() throws {
        let rig = try Rig()
        _ = try rig.connected()
        rig.closeInput()
        let end = try #require(rig.end())
        #expect(end == .inputEnded && end.status == 0)
        #expect(rig.serverCloses.next(within: Self.patience) != nil)
        #expect(rig.helperOutputEnded())
        #expect(rig.connections.next(within: Self.quiet) == nil, "nothing reconnects")
    }

    @Test func theSocketsCloseEndsTheLink() throws {
        let rig = try Rig()
        let connection = try rig.connected()
        rig.settle()
        rig.serverClose(connection)
        let end = try #require(rig.end())
        #expect(end == .socketClosed && end.status == 0)
        #expect(rig.helperOutputEnded())
        #expect(rig.connections.next(within: Self.quiet) == nil, "nothing reconnects")
    }

    /// No listener at all: the shell ends without retrying.
    @Test func noListenerEndsTheShell() throws {
        let rig = try Rig()
        rig.start(rig.linkSystem())
        #expect(rig.end() == .peer)
        #expect(rig.peerReadCount == 0)
    }
}
