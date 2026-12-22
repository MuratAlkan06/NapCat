import CryptoKit
import NapCatWire

// NapCatLink — F4 replies: the reply link's relay, the helper's decisions.
// Design: design/remote-approvals.md.
//
// The helper sits between two hops: the pipe (its own stdin and stdout, the
// session's side, in the escaped form) and the reply socket (the link form).
// Each line is read strictly by the frames' reader, for its hop's form and
// its sending side: the host's kinds from the socket, the session's kinds
// from the pipe. Only the typed value is written on, in the other hop's
// form, so no byte is copied through. A line the reader refuses, a `hello`
// of another protocol version, or a reply's text the checks below refuse
// ends the link at once, with one closed code. Nothing is repaired, retried
// or reconnected.
//
// Every `hello` from the session carries the project label the helper
// computed once, at its start, from its own working directory by the
// project label rule. The session's form has no label member.
//
// A reply's text is handed to the session only when, in order:
// 1. it names the slot of the last `prepare` the helper handed on, whose
//    `ready` the helper saw and handed on, and no text came before it for
//    that `ready`;
// 2. it is read at most two seconds after that `ready` on the helper's own
//    clock, which keeps counting while the Mac sleeps; a reading earlier
//    than the `ready`'s ends the link;
// 3. the reply text rules accept its decoded bytes;
// 4. the SHA-256 of its decoded bytes is the digest its `prepare` named.
// Its line must then be written within the same two seconds. The relay
// keeps a slot, a digest and the time of a `ready`, never a text.
//
// PURE: no I/O. Every time is a reading handed in by the caller.

/// The two hops the helper relays between.
public enum LinkHop: CaseIterable, Sendable {
    /// The reply socket: the link form; the host's frames come in.
    case socket
    /// The helper's stdin and stdout: the escaped form; the session's frames
    /// come in.
    case pipe

    var code: String {
        switch self {
        case .socket: "socket"
        case .pipe: "pipe"
        }
    }
}

/// Why a reply's text is not handed on.
public enum LinkCommitRefusal: CaseIterable, Sendable {
    /// No `prepare` was handed on.
    case unprepared
    /// It names a slot other than the prepared one.
    case otherSlot
    /// Its slot's `ready` was not seen yet.
    case early
    /// A text for that `ready` was handed on before.
    case repeated
    /// It came more than two seconds after the `ready`.
    case late
    /// The clock reads earlier than the `ready`.
    case backwards
    /// The reply text rules refuse its decoded bytes.
    case text
    /// Its SHA-256 is not the prepared digest.
    case digest

    var code: String {
        switch self {
        case .unprepared: "unprepared"
        case .otherSlot: "slot"
        case .early: "early"
        case .repeated: "repeated"
        case .late: "late"
        case .backwards: "backwards"
        case .text: "text"
        case .digest: "digest"
        }
    }
}

/// Why the link ended: each case is one closed code.
public enum LinkEnd: Equatable, Sendable {
    /// The helper's own path is not the fixed place.
    case place
    /// No home folder for this user.
    case home
    /// The pipe toward the session could not be set up.
    case output
    /// No listener of this user at the reply socket.
    case peer
    /// The session's side closed the pipe.
    case inputEnded
    /// Reading the pipe failed.
    case inputFailed
    /// The reply socket closed.
    case socketClosed
    /// The host sent `bye`, which was handed on first.
    case bye
    /// A line the frames' reader refuses, from `hop`, for `reason`.
    case refused(LinkHop, ReplyFrames.Refusal)
    /// A `hello` of another protocol version.
    case anotherVersion
    /// The helper's label could not be stamped on a `hello`.
    case label
    /// A reply's text the checks refuse.
    case reply(LinkCommitRefusal)
    /// A line toward `hop` was not written whole in time.
    case writeFailed(LinkHop)

    /// The closed code, the only thing of an end that may be logged.
    public var code: String {
        switch self {
        case .place: "place"
        case .home: "home"
        case .output: "output"
        case .peer: "peer"
        case .inputEnded: "input.ended"
        case .inputFailed: "input.failed"
        case .socketClosed: "socket.closed"
        case .bye: "bye"
        case .refused(let hop, let reason): "refused." + hop.code + "." + reason.code
        case .anotherVersion: "version"
        case .label: "label"
        case .reply(let refusal): "reply." + refusal.code
        case .writeFailed(let hop): "write." + hop.code
        }
    }

    /// The process's exit status: 0 when either side closed or the host
    /// said `bye`, 1 for everything else.
    public var status: Int32 {
        switch self {
        case .inputEnded, .socketClosed, .bye: 0
        case .place, .home, .output, .peer, .inputFailed, .refused, .anotherVersion, .label, .reply, .writeFailed: 1
        }
    }
}

/// What the relay keeps between two lines: a slot, a digest and a time,
/// never a text.
public enum LinkHold: Equatable, Sendable {
    /// Nothing is prepared.
    case none
    /// A `prepare` was handed on; its `ready` is not seen yet.
    case prepared(slot: ReplyFrames.Slot, digest: ReplyFrames.Digest)
    /// Its `ready` was seen and handed on at `at`.
    case ready(slot: ReplyFrames.Slot, digest: ReplyFrames.Digest, at: UInt64)
    /// A text for that `ready` was handed on.
    case spent(slot: ReplyFrames.Slot)
}

/// What to do with one line.
public enum LinkStep: Equatable, Sendable {
    /// Write `line` toward `hop`. For a reply's text, `by` is the latest
    /// clock reading the write may end at; otherwise nil.
    case forward(String, to: LinkHop, by: UInt64?)
    /// Write `line` toward `hop`, then end the link.
    case forwardThenEnd(String, to: LinkHop, LinkEnd)
    /// End the link; nothing is written.
    case end(LinkEnd)
}

/// The reply link's relay: one per link.
public struct LinkRelay: Sendable {
    /// The longest a reply's text may follow its `ready`, and its line's
    /// write may run: two seconds, in nanoseconds.
    public static let commitWindow: UInt64 = 2_000_000_000

    /// The project label every `hello` carries on the link form.
    let label: String
    /// What the relay keeps between lines.
    public private(set) var hold: LinkHold = .none

    /// A relay for a helper started in `workingDirectory`: the label is
    /// computed here, once, by the project label rule.
    public init(workingDirectory: String) {
        label = ApprovalProjectLabel.label(forProjectRoot: workingDirectory)
    }

    /// What to do with one line read from the reply socket at `now`.
    public mutating func fromSocket(_ line: [UInt8], now: UInt64) -> LinkStep {
        switch ReplyFrames.read(line, form: .link, sentBy: .host) {
        case .refused(let reason): return end(.refused(.socket, reason))
        case .anotherVersion: return end(.anotherVersion)
        case .frame(let frame): return hostFrame(frame, now: now)
        }
    }

    /// What to do with one line read from the pipe at `now`.
    public mutating func fromPipe(_ line: [UInt8], now: UInt64) -> LinkStep {
        switch ReplyFrames.read(line, form: .escaped, sentBy: .session) {
        case .refused(let reason): return end(.refused(.pipe, reason))
        case .anotherVersion: return end(.anotherVersion)
        case .frame(let frame): return sessionFrame(frame, now: now)
        }
    }

    /// A host's frame, toward the session. A reply's text goes through
    /// `handOn` alone.
    mutating func hostFrame(_ frame: ReplyFrame, now: UInt64) -> LinkStep {
        switch frame {
        case .replyText(let slot, let text):
            return handOn(slot: slot, text: text, now: now)
        case .prepare(let slot, let digest):
            hold = .prepared(slot: slot, digest: digest)
        case .bye:
            return .forwardThenEnd(ReplyFrames.line(.bye, form: .escaped), to: .pipe, .bye)
        default:
            break
        }
        return .forward(ReplyFrames.line(frame, form: .escaped), to: .pipe, by: nil)
    }

    /// A session's frame, toward the host: a `hello` with the helper's own
    /// label, a `ready` noted for the prepared slot.
    mutating func sessionFrame(_ frame: ReplyFrame, now: UInt64) -> LinkStep {
        switch frame {
        case .hello(let hello):
            guard let stamped = hello.stamped(label: label) else { return end(.label) }
            return .forward(ReplyFrames.line(.hello(stamped), form: .link), to: .socket, by: nil)
        case .ready(let slot, _):
            if case .prepared(let prepared, let digest) = hold, prepared == slot {
                hold = .ready(slot: slot, digest: digest, at: now)
            }
        default:
            break
        }
        return .forward(ReplyFrames.line(frame, form: .link), to: .socket, by: nil)
    }

    /// The one place a reply's text is handed toward the session: every
    /// check, in order, then its one line.
    mutating func handOn(slot: ReplyFrames.Slot, text: ReplyFrames.ReplyText, now: UInt64) -> LinkStep {
        let held: LinkHold = hold
        hold = .none
        guard case .ready(let readySlot, let digest, let readyAt) = held, readySlot == slot else {
            return end(.reply(Self.refusal(held, slot)))
        }
        guard now >= readyAt else { return end(.reply(.backwards)) }
        guard now - readyAt <= Self.commitWindow else { return end(.reply(.late)) }
        guard ReplyTextPolicy.replyRefusal(text.bytes) == nil else { return end(.reply(.text)) }
        guard Array(SHA256.hash(data: text.bytes)) == digest.bytes else { return end(.reply(.digest)) }
        hold = .spent(slot: slot)
        let (windowEnd, overflow) = readyAt.addingReportingOverflow(Self.commitWindow)
        return .forward(ReplyFrames.line(.replyText(slot: slot, text: text), form: .escaped), to: .pipe,
                        by: overflow ? UInt64.max : windowEnd)
    }

    /// Why a text for `slot` finds no `ready` to follow.
    static func refusal(_ held: LinkHold, _ slot: ReplyFrames.Slot) -> LinkCommitRefusal {
        switch held {
        case .none: .unprepared
        case .prepared(let prepared, _): prepared == slot ? .early : .otherSlot
        case .ready: .otherSlot
        case .spent(let spent): spent == slot ? .repeated : .otherSlot
        }
    }

    /// Ends the link: nothing is kept.
    mutating func end(_ end: LinkEnd) -> LinkStep {
        hold = .none
        return .end(end)
    }
}
