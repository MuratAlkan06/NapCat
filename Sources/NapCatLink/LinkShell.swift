import Darwin
import Dispatch
import NapCatSeam
import NapCatWire

// NapCatLink — F4 replies: the reply link helper's input and output.
// Design: design/remote-approvals.md.
//
// Everything the helper touches is handed in (`LinkSystem`): its own path,
// the home folder, the working directory, the peer reader, the clock, the
// three descriptors, the log and the exit. Every decision is `LinkRelay`'s;
// this file moves lines. In order, at the start:
// 1. the kernel's path of the running image must be its own canonical form
//    and equal `LinkPaths.helper`, byte for byte, before any socket call,
//    frame read or log line;
// 2. the home folder comes from the user database, never the environment;
// 3. the label is computed once from the working directory;
// 4. the reply socket is reached only through the seam's own connect, whose
//    peer check passes only a listener that runs as this user, before a
//    single line is read from either side.
// Each line toward the session is written whole within its deadline (for a
// reply's text, no later than the end of its two seconds); the socket's
// writes keep the seam's own whole-frame deadline. A write not done by its
// deadline, either side closing, or a `bye` ends the link: the other side
// is closed and the process ends, once, with one closed code. The helper
// never writes its error stream.

/// Everything the helper touches, handed in.
public struct LinkSystem {
    /// The path of the helper's own running image, or nil.
    public var ownPath: () -> String?
    /// The user's home folder, or nil.
    public var home: () -> String?
    /// The helper's working directory, or nil.
    public var workingDirectory: () -> String?
    /// Who is on the other end of a connected socket.
    public var peerReader: (Int32) -> SeamPeer?
    /// A clock reading, in nanoseconds.
    public var clock: () -> UInt64
    /// The pipe from the session.
    public var input: Int32
    /// The pipe toward the session.
    public var output: Int32
    /// The error stream: never written.
    public var errorStream: Int32
    /// How long one line toward the session may take to write, all of it,
    /// in nanoseconds.
    public var frameTimeout: UInt64
    /// The queue every step runs on.
    public var queue: DispatchQueue
    /// Takes the link's one closed code.
    public var note: (LinkEnd) -> Void
    /// Ends the process.
    public var exit: (LinkEnd) -> Void

    public init(ownPath: @escaping () -> String?, home: @escaping () -> String?, workingDirectory: @escaping () -> String?,
                peerReader: @escaping (Int32) -> SeamPeer?, clock: @escaping () -> UInt64, input: Int32, output: Int32,
                errorStream: Int32, frameTimeout: UInt64, queue: DispatchQueue, note: @escaping (LinkEnd) -> Void,
                exit: @escaping (LinkEnd) -> Void) {
        self.ownPath = ownPath
        self.home = home
        self.workingDirectory = workingDirectory
        self.peerReader = peerReader
        self.clock = clock
        self.input = input
        self.output = output
        self.errorStream = errorStream
        self.frameTimeout = frameTimeout
        self.queue = queue
        self.note = note
        self.exit = exit
    }

    /// The most bytes of a path the kernel gives for a running image (four
    /// times the longest path, as libproc's own limit).
    static let imagePathBufferSize = 4 * Int(MAXPATHLEN)

    /// The path of the running image, as the kernel gives it; nil when it
    /// cannot be read, is not its own canonical form or is not UTF-8. Never
    /// argv, never the environment.
    public static func runningImagePath() -> String? {
        var image = [CChar](repeating: 0, count: imagePathBufferSize)
        guard proc_pidpath(getpid(), &image, UInt32(image.count)) > 0 else { return nil }
        var canonical = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(image, &canonical) != nil, strcmp(image, canonical) == 0 else { return nil }
        return text(image)
    }

    /// The working directory, from the kernel; nil when it cannot be read.
    /// Never the environment.
    public static func currentDirectory() -> String? {
        var directory = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard getcwd(&directory, directory.count) != nil else { return nil }
        return text(directory)
    }

    /// The text of a C string up to its first NUL, when its bytes are
    /// well-formed UTF-8; nil otherwise (nothing is repaired).
    static func text(_ characters: [CChar]) -> String? {
        let bytes: [UInt8] = characters.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        let text = String(decoding: bytes, as: UTF8.self)
        return text.utf8.elementsEqual(bytes) ? text : nil
    }

    /// The clock that keeps counting while the Mac sleeps, in nanoseconds.
    public static func continuousNanoseconds() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
    }
}

/// The reply link helper's shell: one per process.
public final class LinkShell: @unchecked Sendable {
    /// How long one line toward the session may take to write, all of it:
    /// the seam's own whole-frame deadline, in nanoseconds.
    public static let frameTimeout: UInt64 = UInt64(SeamSocket.sendTimeoutSeconds) * 1_000_000_000

    let given: LinkSystem
    var relay: LinkRelay?
    var connection: SeamConnection?
    var inputSource: DispatchSourceRead?
    var reader = ChannelLineReader(limit: ReplyFrames.longestEscapedLine)
    /// Set while a line goes to the socket: a close it causes is that
    /// write's failure.
    var sending = false
    var ended = false

    public init(given: LinkSystem) {
        self.given = given
    }

    /// Starts the helper on its queue.
    public func start() {
        given.queue.async { [self] in begin() }
    }

    func begin() {
        guard let path = given.ownPath(), path.utf8.elementsEqual(LinkPaths.helper.utf8) else { return end(.place, noted: false) }
        guard let home = given.home(), !home.isEmpty else { return end(.home) }
        let relay = LinkRelay(workingDirectory: given.workingDirectory() ?? "")
        let flags = fcntl(given.output, F_GETFL)
        guard flags >= 0, fcntl(given.output, F_SETFL, flags | O_NONBLOCK) == 0,
              fcntl(given.output, F_SETNOSIGPIPE, 1) == 0 else { return end(.output) }
        guard let connection = SeamClient.connect(socketPath: LinkPaths.socketPath(home: home), queue: given.queue,
                                                  peerReader: given.peerReader) else { return end(.peer) }
        self.relay = relay
        self.connection = connection
        connection.start(onLine: { [self] line in fromSocket(line) }, onClose: { [self] in socketClosed() })
        let source = DispatchSource.makeReadSource(fileDescriptor: given.input, queue: given.queue)
        let input = given.input
        source.setEventHandler { [self] in drainInput() }
        source.setCancelHandler { Darwin.close(input) }
        inputSource = source
        source.resume()
    }

    func fromSocket(_ line: [UInt8]) {
        guard !ended, var relay else { return }
        let step = relay.fromSocket(line, now: given.clock())
        self.relay = relay
        perform(step)
    }

    func drainInput() {
        guard !ended else { return }
        var buffer = [UInt8](repeating: 0, count: 65_536)
        let count = read(given.input, &buffer, buffer.count)
        if count < 0 && (errno == EINTR || errno == EAGAIN) { return }
        guard count > 0 else { return end(count == 0 ? .inputEnded : .inputFailed) }
        for piece in reader.feed(Array(buffer[0..<count])) {
            guard !ended, var relay else { return }
            switch piece {
            case .line(let line):
                let step = relay.fromPipe(line, now: given.clock())
                self.relay = relay
                perform(step)
            case .overlong:
                end(.refused(.pipe, .length))
            }
        }
    }

    func socketClosed() {
        guard !sending else { return }
        end(.socketClosed)
    }

    func perform(_ step: LinkStep) {
        switch step {
        case .forward(let line, let hop, let by):
            if !pass(line, to: hop, by: by) { end(.writeFailed(hop)) }
        case .forwardThenEnd(let line, let hop, let reason):
            end(pass(line, to: hop, by: nil) ? reason : .writeFailed(hop))
        case .end(let reason):
            end(reason)
        }
    }

    /// Writes one line toward `hop`, whole, or reports false.
    func pass(_ line: String, to hop: LinkHop, by latest: UInt64?) -> Bool {
        switch hop {
        case .socket:
            guard let connection else { return false }
            sending = true
            defer { sending = false }
            return connection.send(line)
        case .pipe:
            let now = given.clock()
            let (frameEnd, overflow) = now.addingReportingOverflow(given.frameTimeout)
            let deadline = min(overflow ? UInt64.max : frameEnd, latest ?? UInt64.max)
            return Self.writeWhole(line, to: given.output, by: deadline, clock: given.clock)
        }
    }

    /// Writes `line` and its line feed to the non-blocking `descriptor`, all
    /// of it before the clock reads `deadline`: each piece goes out at once,
    /// and the wait for room is a poll bounded by what is left. False for a
    /// failed write or a missed deadline.
    static func writeWhole(_ line: String, to descriptor: Int32, by deadline: UInt64, clock: () -> UInt64) -> Bool {
        let bytes: [UInt8] = Array(line.utf8) + [0x0A]
        var offset = 0
        while offset < bytes.count {
            let now = clock()
            guard now < deadline else { return false }
            let written = bytes[offset...].withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
            if written > 0 {
                offset += written
                continue
            }
            if written < 0 && errno == EINTR { continue }
            guard written < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) else { return false }
            var room = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
            let milliseconds = Int32(clamping: max(1, (deadline - now) / 1_000_000))
            if poll(&room, 1, milliseconds) < 0 && errno != EINTR { return false }
        }
        return true
    }

    /// Ends the link once: both sides closed, the relay dropped, the closed
    /// code noted (unless the helper is not at its place), then the exit.
    func end(_ reason: LinkEnd, noted: Bool = true) {
        guard !ended else { return }
        ended = true
        relay = nil
        connection?.close()
        connection = nil
        if let inputSource {
            inputSource.cancel()
        } else {
            Darwin.close(given.input)
        }
        inputSource = nil
        Darwin.close(given.output)
        if noted { given.note(reason) }
        given.exit(reason)
    }
}
