// NapCatWire: F4 replies, the frames of the reply link (issue #377).
// Design: design/remote-approvals.md, "Replies: the link's frames".
//
// The reply link has two ends: the link's host, which sends five kinds of
// frame, and the session's side, which sends fifteen. Each line on the link
// is one frame: one JSON object, without its line break, in exactly one
// spelling. This file says what a line may be. Two sources read and write
// frames: the Mac's link host, which the app builds behind the Replies
// switch alone (off by default), and the link's helper, which nothing
// starts. A reply's text crosses the link in one frame alone, after the link
// answered that it is ready.
//
// Two forms spell the same frames. On the link form a text travels as
// `text64`, unpadded base64url of its bytes, and `hello` carries the project
// label. On the escaped form a text travels as `text`, a JSON string in
// which every code unit outside printable ASCII is escaped, and `hello`
// carries no label. Every byte of every line, on both forms, is printable
// ASCII.
//
// The reader takes a line as bytes, for one form and one sending side, and
// answers with a frame, with "another protocol version" or with a refusal
// and its reason. The checks run in this order; the first failure wins:
// 1. length: the line is longer than its form's longest line;
// 2. shape: its bytes are not UTF-8, or not exactly one strict JSON object;
// 3. kind: no `frame` string names one of the twenty kinds;
// 4. direction: the kind is one the other side sends;
// 5. length: the line is longer than 512 bytes and carries no text;
// 6. another protocol version: a `hello` whose `v` is one to four digits
//    other than this version's; the answer carries no value of the line;
// 7. members: the members are not exactly the kind's on this form, or one
//    is outside its rule;
// 8. spelling: the line is not, byte for byte, the writer's line for what
//    was read.
// Nothing is repaired. Each member is a statement by the side that sent it,
// held to its form. The session ID is compared byte for byte and never
// logged: this file gives it no text.
//
// PURE: no imports, no I/O, no clock, no randomness, no state between two
// calls. Lines, keys and tokens are compared as bytes; nothing here reads a
// property of a code point, maps a case, normalises or hashes. JSON is read
// by the approvals' one strict reader (`ApprovalPreview`), base64url by the
// signing file's codec, UTF-8 by the text rules' decoder, a slot by the
// reply wire's rule and a label by the label rule's check for frames.
// `ReplyFramesTests` pins every kind, member, cap and spelling.

/// The reply link's frames: the constants, the closed lists, the member
/// values, the reader and the writer.
public enum ReplyFrames {
    // MARK: - Constants

    /// The protocol version every `hello` carries as `v`.
    public static let protocolVersion = 1

    /// The most bytes of a reply's text: the reply text rules' own cap.
    public static let maxReplyTextByteCount = ReplyTextPolicy.maxByteCount

    /// The most bytes of a tail's text.
    public static let maxTailTextByteCount = 16_384

    /// The most bytes of any line that carries no text.
    public static let maxShortLineByteCount = 512

    /// The fewest and the most bytes of a session ID.
    public static let minSessionByteCount = 1
    public static let maxSessionByteCount = 128

    /// The largest part of a Claude Code version.
    public static let maxVersionPart = 99_999

    /// The most digits counted before `v` is read as a number.
    static let maxProtocolVersionDigits = 4

    /// The most digits counted before a part of `claude` is read as a number.
    static let maxVersionPartDigits = 5

    /// The longest line the writer makes on the link form: a tail of
    /// `maxTailTextByteCount` bytes, as 21,846 base64url characters, in its
    /// 28 bytes of frame.
    public static let longestLinkLine = 21_874

    /// The longest line the writer makes on the escaped form: a tail of
    /// `maxTailTextByteCount` control characters, six bytes each, in its 26
    /// bytes of frame.
    public static let longestEscapedLine = 98_330

    static let quote = UInt8(ascii: "\"")
    static let backslash = UInt8(ascii: "\\")
    static let dot = UInt8(ascii: ".")
    static let zero = UInt8(ascii: "0")
    static let nine = UInt8(ascii: "9")

    /// The two-byte escapes of the escaped form: the code point, then the
    /// byte after the backslash.
    static let shortEscapes: [(scalar: UInt32, byte: UInt8)] = [
        (0x22, UInt8(ascii: "\"")), (0x5C, UInt8(ascii: "\\")), (0x08, UInt8(ascii: "b")), (0x0C, UInt8(ascii: "f")),
        (0x0A, UInt8(ascii: "n")), (0x0D, UInt8(ascii: "r")), (0x09, UInt8(ascii: "t")),
    ]

    // MARK: - Forms and sides

    /// The two spellings of a frame.
    public enum Form: CaseIterable, Sendable {
        /// A text as `text64`, unpadded base64url; `hello` with `label`.
        case link
        /// A text as `text`, an escaped JSON string; `hello` without `label`.
        case escaped

        /// The longest line of this form; a longer one is refused unread.
        public var longestLine: Int {
            switch self {
            case .link: ReplyFrames.longestLinkLine
            case .escaped: ReplyFrames.longestEscapedLine
            }
        }

        /// The member that carries a text on this form.
        var textMember: Member {
            switch self {
            case .link: .text64
            case .escaped: .text
            }
        }

        /// Whether `hello` carries the project label on this form.
        var carriesLabel: Bool {
            switch self {
            case .link: true
            case .escaped: false
            }
        }
    }

    /// The two ends of the link. Each sends its own kinds, and a reader
    /// refuses the other's.
    public enum Side: CaseIterable, Sendable {
        /// The link's host: five kinds.
        case host
        /// The session's side: fifteen kinds.
        case session
    }

    // MARK: - The closed lists

    /// The twenty kinds, the host's five first, each in its one spelling.
    public enum Kind: CaseIterable, Sendable {
        /// Send the end of the last answer.
        case tailRequest
        /// A reply is held for this slot; its SHA-256.
        case prepare
        /// The reply's text.
        case replyText
        /// The slot is over.
        case cancel
        /// The link is refused or over.
        case bye
        /// The first line.
        case hello
        /// The idle report: a main turn ended with an answer and the
        /// session is idle.
        case turnEnd
        /// The session left idle.
        case state
        /// A main turn started.
        case busy
        /// A prompt was submitted at the Mac.
        case local
        /// A command ran.
        case command
        /// The turn was stopped at the Mac.
        case stop
        /// The conversation is being swapped.
        case conversationSwap
        /// A delivery from elsewhere arrived.
        case receive
        /// The session ended.
        case end
        /// The end of the last answer.
        case tail
        /// Ready for this slot's text.
        case ready
        /// Not ready.
        case notReady
        /// What became of the text.
        case result
        /// A tripwire.
        case trip

        public var token: String {
            switch self {
            case .tailRequest: "tail?"
            case .prepare: "prepare"
            case .replyText: "commit"
            case .cancel: "cancel"
            case .bye: "bye"
            case .hello: "hello"
            case .turnEnd: "turnEnd"
            case .state: "state"
            case .busy: "busy"
            case .local: "local"
            case .command: "command"
            case .stop: "stop"
            case .conversationSwap: "load"
            case .receive: "receive"
            case .end: "end"
            case .tail: "tail"
            case .ready: "ready"
            case .notReady: "notReady"
            case .result: "result"
            case .trip: "trip"
            }
        }

        /// The side that sends this kind.
        public var side: Side {
            switch self {
            case .tailRequest, .prepare, .replyText, .cancel, .bye:
                .host
            case .hello, .turnEnd, .state, .busy, .local, .command, .stop, .conversationSwap, .receive, .end, .tail, .ready, .notReady,
                 .result, .trip:
                .session
            }
        }

        /// Whether a line of this kind carries a text, and so is held to its
        /// form's longest line instead of `maxShortLineByteCount`.
        public var carriesText: Bool {
            switch self {
            case .replyText, .tail:
                true
            case .tailRequest, .prepare, .cancel, .bye, .hello, .turnEnd, .state, .busy, .local, .command, .stop, .conversationSwap,
                 .receive, .end, .ready, .notReady, .result, .trip:
                false
            }
        }

        /// The kind `token` spells, byte for byte; nil for any other bytes.
        public static func read(_ token: [UInt8]) -> Kind? {
            allCases.first { $0.token.utf8.elementsEqual(token) }
        }
    }

    /// The kinds of session a `hello` may name.
    public enum SessionKind: CaseIterable, Sendable {
        case terminal

        public var token: String {
            switch self {
            case .terminal: "terminal"
            }
        }

        /// The session kind `token` spells, byte for byte; nil otherwise.
        public static func read(_ token: [UInt8]) -> SessionKind? {
            allCases.first { $0.token.utf8.elementsEqual(token) }
        }
    }

    /// What became of a reply's text, as a `result` states it.
    public enum Outcome: CaseIterable, Sendable {
        case started
        case dropped

        public var token: String {
            switch self {
            case .started: "started"
            case .dropped: "dropped"
            }
        }

        /// The outcome `token` spells, byte for byte; nil otherwise.
        public static func read(_ token: [UInt8]) -> Outcome? {
            allCases.first { $0.token.utf8.elementsEqual(token) }
        }
    }

    /// Why a `result` says the text was dropped.
    public enum DropReason: CaseIterable, Sendable {
        /// The text named a slot other than the prepared one.
        case slot
        case notClean
        case notIdle
        /// The slot was submitted before.
        case repeated
        /// Outside the two seconds after `ready`, either way.
        case stale
        /// An earlier submission has not settled.
        case unsettled
        case tripped
        /// The session refused the submission.
        case refused
        /// The submission call failed.
        case failed

        public var token: String {
            switch self {
            case .slot: "slot"
            case .notClean: "notClean"
            case .notIdle: "notIdle"
            case .repeated: "repeated"
            case .stale: "stale"
            case .unsettled: "unsettled"
            case .tripped: "tripped"
            case .refused: "refused"
            case .failed: "failed"
            }
        }

        /// The reason `token` spells, byte for byte; nil otherwise.
        public static func read(_ token: [UInt8]) -> DropReason? {
            allCases.first { $0.token.utf8.elementsEqual(token) }
        }
    }

    /// The codes a `trip` carries.
    public enum TripCode: CaseIterable, Sendable {
        case command
        case kept
        case late
        case mismatch

        public var token: String {
            switch self {
            case .command: "command"
            case .kept: "kept"
            case .late: "late"
            case .mismatch: "mismatch"
            }
        }

        /// The code `token` spells, byte for byte; nil otherwise.
        public static func read(_ token: [UInt8]) -> TripCode? {
            allCases.first { $0.token.utf8.elementsEqual(token) }
        }
    }

    /// The members a frame may carry, each in its one spelling.
    enum Member: CaseIterable, Sendable {
        case frame
        case v
        case kind
        case session
        case claude
        case label
        case slot
        case digest
        case text64
        case text
        case outcome
        case reason
        case code

        var key: String {
            switch self {
            case .frame: "frame"
            case .v: "v"
            case .kind: "kind"
            case .session: "session"
            case .claude: "claude"
            case .label: "label"
            case .slot: "slot"
            case .digest: "digest"
            case .text64: "text64"
            case .text: "text"
            case .outcome: "outcome"
            case .reason: "reason"
            case .code: "code"
            }
        }
    }

    // MARK: - Member values (each built only inside its rule)

    /// A slot: 16 bytes, not all zero (`ReplyWire.isSlot`), written as 32
    /// lowercase hex digits, the name of its offer's record.
    public struct Slot: Equatable, Sendable {
        public let bytes: [UInt8]

        public init?(_ bytes: [UInt8]) {
            guard ReplyWire.isSlot(bytes) else { return nil }
            self.bytes = bytes
        }
    }

    /// A SHA-256 digest: 32 bytes, written as 64 lowercase hex digits.
    public struct Digest: Equatable, Sendable {
        public let bytes: [UInt8]

        public init?(_ bytes: [UInt8]) {
            guard bytes.count == ApprovalSigning.digestByteCount else { return nil }
            self.bytes = bytes
        }
    }

    /// A session ID, as the session's side states it: 1 to 128 bytes, each
    /// printable ASCII other than the space, the quote and the backslash.
    /// Compared byte for byte; it has no text here.
    public struct SessionID: Equatable, Sendable {
        let bytes: [UInt8]

        public init?(_ bytes: [UInt8]) {
            guard bytes.count >= ReplyFrames.minSessionByteCount, bytes.count <= ReplyFrames.maxSessionByteCount,
                  bytes.allSatisfy({ $0 > 0x20 && $0 < 0x7F && $0 != ReplyFrames.quote && $0 != ReplyFrames.backslash }) else {
                return nil
            }
            self.bytes = bytes
        }
    }

    /// A Claude Code version, as the session's side states it: three
    /// numbers, each 0 to `maxVersionPart`.
    public struct ClaudeVersion: Equatable, Sendable {
        public let major: Int
        public let minor: Int
        public let patch: Int

        public init?(major: Int, minor: Int, patch: Int) {
            guard [major, minor, patch].allSatisfy({ $0 >= 0 && $0 <= ReplyFrames.maxVersionPart }) else { return nil }
            self.major = major
            self.minor = minor
            self.patch = patch
        }
    }

    /// A reply's text, as the host sends it: 1 to `maxReplyTextByteCount`
    /// bytes of well-formed UTF-8 without U+0000.
    public struct ReplyText: Equatable, Sendable {
        public let bytes: [UInt8]

        public init?(_ bytes: [UInt8]) {
            guard !bytes.isEmpty, bytes.count <= ReplyFrames.maxReplyTextByteCount, ReplyFrames.isText(bytes) else { return nil }
            self.bytes = bytes
        }
    }

    /// The end of the last answer, as the session's side sends it: 0 to
    /// `maxTailTextByteCount` bytes of well-formed UTF-8 without U+0000.
    public struct TailText: Equatable, Sendable {
        public let bytes: [UInt8]

        public init?(_ bytes: [UInt8]) {
            guard bytes.count <= ReplyFrames.maxTailTextByteCount, ReplyFrames.isText(bytes) else { return nil }
            self.bytes = bytes
        }
    }

    /// A `hello`: the session kind, the session ID, the Claude Code version
    /// and the project label, each as the session's side states it. The
    /// label is empty until one is stamped.
    public struct Hello: Equatable, Sendable {
        public let kind: SessionKind
        public let session: SessionID
        public let claude: ClaudeVersion
        let labelBytes: [UInt8]

        /// A `hello` with the empty label.
        public init(kind: SessionKind, session: SessionID, claude: ClaudeVersion) {
            self.init(kind: kind, session: session, claude: claude, labelBytes: [])
        }

        private init(kind: SessionKind, session: SessionID, claude: ClaudeVersion, labelBytes: [UInt8]) {
            self.kind = kind
            self.session = session
            self.claude = claude
            self.labelBytes = labelBytes
        }

        /// The project label: empty, or one the label rule admits on the wire.
        public var label: String { String(decoding: labelBytes, as: UTF8.self) }

        /// This `hello` with `label` stamped, or nil for a label the label
        /// rule does not admit on the wire (`admitsOnTheWire`). The empty
        /// label is admitted.
        public func stamped(label: String) -> Hello? {
            guard ApprovalProjectLabel.admitsOnTheWire(label) else { return nil }
            return Hello(kind: kind, session: session, claude: claude, labelBytes: Array(label.utf8))
        }
    }

    // MARK: - Reading

    /// Why a line is refused: the six closed reasons, in the order the
    /// reader checks them (`length` twice).
    public enum Refusal: CaseIterable, Sendable {
        case length
        case shape
        case kind
        case direction
        case members
        case spelling

        /// The reason's closed code.
        public var code: String {
            switch self {
            case .length: "length"
            case .shape: "shape"
            case .kind: "kind"
            case .direction: "direction"
            case .members: "members"
            case .spelling: "spelling"
            }
        }
    }

    /// The reader's answer for one line.
    public enum Reading: Equatable, Sendable {
        /// The line is this frame, in its one spelling.
        case frame(ReplyFrame)
        /// A `hello` of another protocol version; the answer carries no
        /// value of the line.
        case anotherVersion
        /// The line is refused, for this reason.
        case refused(Refusal)
    }

    /// Reads one line (without its line break) on `form`, as sent by
    /// `side`: the frame it is, "another protocol version", or the first
    /// reason it is refused.
    public static func read(_ bytes: [UInt8], form: Form, sentBy side: Side) -> Reading {
        guard bytes.count <= form.longestLine else { return .refused(.length) }
        guard ReplyTextPolicy.decoded(bytes) != nil else { return .refused(.shape) }
        guard let members = ApprovalPreview.parseObject(String(decoding: bytes, as: UTF8.self)) else { return .refused(.shape) }
        guard let kind = kindNamed(in: members) else { return .refused(.kind) }
        guard kind.side == side else { return .refused(.direction) }
        guard kind.carriesText || bytes.count <= maxShortLineByteCount else { return .refused(.length) }
        if kind == .hello, let version = plainNumber(.v, in: members), version != protocolVersion { return .anotherVersion }
        guard let frame = frameValue(kind, members, form: form) else { return .refused(.members) }
        guard line(frame, form: form).utf8.elementsEqual(bytes) else { return .refused(.spelling) }
        return .frame(frame)
    }

    /// The kind the `frame` member names, or nil.
    static func kindNamed(in members: [PreviewMember]) -> Kind? {
        guard let token = string(.frame, in: members) else { return nil }
        return Kind.read(token)
    }

    /// The value of `member`, matched by its key's bytes, or nil.
    static func value(_ member: Member, in members: [PreviewMember]) -> PreviewValue? {
        members.first { $0.key.utf8.elementsEqual(member.key.utf8) }?.value
    }

    /// The bytes of `member` when it is a string, or nil.
    static func string(_ member: Member, in members: [PreviewMember]) -> [UInt8]? {
        guard case .string(let text)? = value(member, in: members) else { return nil }
        return Array(text.utf8)
    }

    /// `member` as a number when it is one to `maxProtocolVersionDigits`
    /// digits, or nil.
    static func plainNumber(_ member: Member, in members: [PreviewMember]) -> Int? {
        guard case .number(let text)? = value(member, in: members) else { return nil }
        return number(Array(text.utf8), maxDigits: maxProtocolVersionDigits)
    }

    /// The number `digits` spell: one to `maxDigits` ASCII digits, the first
    /// not a zero unless it is the only one. The digits are counted before
    /// the number is built; nil for anything else.
    static func number(_ digits: [UInt8], maxDigits: Int) -> Int? {
        guard !digits.isEmpty, digits.count <= maxDigits, digits.allSatisfy({ $0 >= zero && $0 <= nine }),
              digits.count == 1 || digits[0] != zero else { return nil }
        return digits.reduce(0) { $0 * 10 + Int($1 - zero) }
    }

    /// Whether `members` are exactly `wanted`, each matched by its key's
    /// bytes (the strict reader has refused a duplicate key).
    static func holdsExactly(_ wanted: [Member], _ members: [PreviewMember]) -> Bool {
        members.count == wanted.count && wanted.allSatisfy { member in value(member, in: members) != nil }
    }

    /// The value of a line of `kind` whose members are exactly the kind's
    /// on `form`, each inside its rule; nil otherwise.
    static func frameValue(_ kind: Kind, _ members: [PreviewMember], form: Form) -> ReplyFrame? {
        switch kind {
        case .tailRequest:
            return holdsExactly([.frame], members) ? .tailRequest : nil
        case .prepare:
            guard holdsExactly([.frame, .slot, .digest], members), let slot = Self.slot(in: members),
                  let digest = Self.digest(in: members) else { return nil }
            return .prepare(slot: slot, digest: digest)
        case .replyText:
            guard holdsExactly([.frame, .slot, form.textMember], members), let slot = Self.slot(in: members),
                  let bytes = Self.text(in: members, form: form), let text = ReplyText(bytes) else { return nil }
            return .replyText(slot: slot, text: text)
        case .cancel:
            guard holdsExactly([.frame, .slot], members), let slot = Self.slot(in: members) else { return nil }
            return .cancel(slot: slot)
        case .bye:
            return holdsExactly([.frame], members) ? .bye : nil
        case .hello:
            guard let hello = Self.hello(in: members, form: form) else { return nil }
            return .hello(hello)
        case .turnEnd:
            guard holdsExactly([.frame, .session], members), let session = Self.session(in: members) else { return nil }
            return .turnEnd(session: session)
        case .state:
            return holdsExactly([.frame], members) ? .state : nil
        case .busy:
            return holdsExactly([.frame], members) ? .busy : nil
        case .local:
            return holdsExactly([.frame], members) ? .local : nil
        case .command:
            return holdsExactly([.frame], members) ? .command : nil
        case .stop:
            return holdsExactly([.frame], members) ? .stop : nil
        case .conversationSwap:
            return holdsExactly([.frame], members) ? .conversationSwap : nil
        case .receive:
            return holdsExactly([.frame], members) ? .receive : nil
        case .end:
            return holdsExactly([.frame], members) ? .end : nil
        case .tail:
            guard holdsExactly([.frame, form.textMember], members), let bytes = Self.text(in: members, form: form),
                  let text = TailText(bytes) else { return nil }
            return .tail(text)
        case .ready:
            guard holdsExactly([.frame, .slot, .session], members), let slot = Self.slot(in: members),
                  let session = Self.session(in: members) else { return nil }
            return .ready(slot: slot, session: session)
        case .notReady:
            guard holdsExactly([.frame, .slot], members), let slot = Self.slot(in: members) else { return nil }
            return .notReady(slot: slot)
        case .result:
            return result(in: members)
        case .trip:
            guard holdsExactly([.frame, .code], members), let token = string(.code, in: members),
                  let code = TripCode.read(token) else { return nil }
            return .trip(code)
        }
    }

    /// A `result`: `reason` exactly when the outcome is `dropped`.
    static func result(in members: [PreviewMember]) -> ReplyFrame? {
        guard let token = string(.outcome, in: members), let outcome = Outcome.read(token),
              let slot = Self.slot(in: members) else { return nil }
        switch outcome {
        case .started:
            return holdsExactly([.frame, .slot, .outcome], members) ? .result(slot: slot, dropped: nil) : nil
        case .dropped:
            guard holdsExactly([.frame, .slot, .outcome, .reason], members), let token = string(.reason, in: members),
                  let reason = DropReason.read(token) else { return nil }
            return .result(slot: slot, dropped: reason)
        }
    }

    /// A `hello` of this protocol version: on the link form with `label`,
    /// on the escaped form without it.
    static func hello(in members: [PreviewMember], form: Form) -> Hello? {
        let wanted: [Member] = form.carriesLabel ? [.frame, .v, .kind, .session, .claude, .label] : [.frame, .v, .kind, .session, .claude]
        guard holdsExactly(wanted, members), plainNumber(.v, in: members) == protocolVersion,
              let kindToken = string(.kind, in: members), let kind = SessionKind.read(kindToken),
              let session = Self.session(in: members), let claudeText = string(.claude, in: members),
              let claude = claudeVersion(claudeText) else { return nil }
        let hello = Hello(kind: kind, session: session, claude: claude)
        guard form.carriesLabel else { return hello }
        guard let label = string(.label, in: members) else { return nil }
        return hello.stamped(label: String(decoding: label, as: UTF8.self))
    }

    /// The slot `slot` spells, by the reply wire's rule, or nil.
    static func slot(in members: [PreviewMember]) -> Slot? {
        guard let digits = string(.slot, in: members), let bytes = ReplyWire.slot(hex: digits[...]) else { return nil }
        return Slot(bytes)
    }

    /// The digest `digest` spells in 64 lowercase hex digits, or nil.
    static func digest(in members: [PreviewMember]) -> Digest? {
        guard let digits = string(.digest, in: members), digits.count == 2 * ApprovalSigning.digestByteCount else { return nil }
        var bytes: [UInt8] = []
        var index = 0
        while index < digits.count {
            guard let high = ApprovalSigning.hexDigits.firstIndex(of: digits[index]),
                  let low = ApprovalSigning.hexDigits.firstIndex(of: digits[index + 1]) else { return nil }
            bytes.append(UInt8(high << 4 | low))
            index += 2
        }
        return Digest(bytes)
    }

    /// The session ID `session` states, or nil.
    static func session(in members: [PreviewMember]) -> SessionID? {
        guard let bytes = string(.session, in: members) else { return nil }
        return SessionID(bytes)
    }

    /// The version `text` spells: three numbers joined by dots, each one to
    /// `maxVersionPartDigits` digits with no leading zero; nil otherwise.
    static func claudeVersion(_ text: [UInt8]) -> ClaudeVersion? {
        let parts: [[UInt8]] = text.split(separator: dot, omittingEmptySubsequences: false).map { Array($0) }
        guard parts.count == 3, let major = number(parts[0], maxDigits: maxVersionPartDigits),
              let minor = number(parts[1], maxDigits: maxVersionPartDigits),
              let patch = number(parts[2], maxDigits: maxVersionPartDigits) else { return nil }
        return ClaudeVersion(major: major, minor: minor, patch: patch)
    }

    /// A text's bytes as `form` carries them: on the link form the bytes
    /// `text64` spells in unpadded base64url, on the escaped form the bytes
    /// of `text`; nil when the member is not a string or not base64url.
    static func text(in members: [PreviewMember], form: Form) -> [UInt8]? {
        guard let characters = string(form.textMember, in: members) else { return nil }
        switch form {
        case .link: return ApprovalSigning.base64URLDecoded(characters)
        case .escaped: return characters
        }
    }

    /// Whether `bytes` are well-formed UTF-8 by the text rules' decoder,
    /// with no U+0000.
    static func isText(_ bytes: [UInt8]) -> Bool {
        guard let scalars = ReplyTextPolicy.decoded(bytes) else { return false }
        return !scalars.contains(0)
    }

    // MARK: - Writing

    /// The one line of `frame` on `form`, without a line break. Every byte
    /// is printable ASCII.
    public static func line(_ frame: ReplyFrame, form: Form) -> String {
        var bytes: [UInt8] = [UInt8(ascii: "{")] + key(.frame) + quoted(frame.kind.token)
        switch frame {
        case .tailRequest, .bye, .state, .busy, .local, .command, .stop, .conversationSwap, .receive, .end:
            break
        case .prepare(let slot, let digest):
            bytes += member(.slot, quoted(ApprovalSigning.lowercaseHex(slot.bytes)))
            bytes += member(.digest, quoted(ApprovalSigning.lowercaseHex(digest.bytes)))
        case .replyText(let slot, let text):
            bytes += member(.slot, quoted(ApprovalSigning.lowercaseHex(slot.bytes)))
            bytes += member(form.textMember, textValue(text.bytes, form: form))
        case .cancel(let slot), .notReady(let slot):
            bytes += member(.slot, quoted(ApprovalSigning.lowercaseHex(slot.bytes)))
        case .hello(let hello):
            bytes += member(.v, Array(String(protocolVersion).utf8))
            bytes += member(.kind, quoted(hello.kind.token))
            bytes += member(.session, [quote] + hello.session.bytes + [quote])
            let claude: String = String(hello.claude.major) + "." + String(hello.claude.minor) + "." + String(hello.claude.patch)
            bytes += member(.claude, quoted(claude))
            if form.carriesLabel { bytes += member(.label, [quote] + hello.labelBytes + [quote]) }
        case .turnEnd(let session):
            bytes += member(.session, [quote] + session.bytes + [quote])
        case .tail(let text):
            bytes += member(form.textMember, textValue(text.bytes, form: form))
        case .ready(let slot, let session):
            bytes += member(.slot, quoted(ApprovalSigning.lowercaseHex(slot.bytes)))
            bytes += member(.session, [quote] + session.bytes + [quote])
        case .result(let slot, let dropped):
            bytes += member(.slot, quoted(ApprovalSigning.lowercaseHex(slot.bytes)))
            if let dropped {
                bytes += member(.outcome, quoted(Outcome.dropped.token)) + member(.reason, quoted(dropped.token))
            } else {
                bytes += member(.outcome, quoted(Outcome.started.token))
            }
        case .trip(let code):
            bytes += member(.code, quoted(code.token))
        }
        return String(decoding: bytes + [UInt8(ascii: "}")], as: UTF8.self)
    }

    /// `"key":`.
    static func key(_ member: Member) -> [UInt8] {
        quoted(member.key) + [UInt8(ascii: ":")]
    }

    /// `,"key":value`.
    static func member(_ member: Member, _ value: [UInt8]) -> [UInt8] {
        [UInt8(ascii: ",")] + key(member) + value
    }

    /// `text` in quotes. Only for text no byte of which needs an escape:
    /// tokens, keys, hex, base64url and versions.
    static func quoted(_ text: String) -> [UInt8] {
        [quote] + Array(text.utf8) + [quote]
    }

    /// A text's value on `form`: unpadded base64url in quotes on the link
    /// form, an escaped JSON string on the escaped form.
    static func textValue(_ text: [UInt8], form: Form) -> [UInt8] {
        switch form {
        case .link: return quoted(ApprovalSigning.base64URL(text))
        case .escaped: return escaped(text)
        }
    }

    /// `text` as a JSON string of printable ASCII: the quote, the backslash,
    /// U+0008, U+000C, the line feed, the carriage return and the tab as
    /// their two-byte escapes; every other code unit below U+0020 or from
    /// U+007F up as a backslash, `u` and four lowercase hex digits (a code
    /// point above U+FFFF as its two surrogates, one escape each);
    /// everything else, `/` included, as itself.
    static func escaped(_ text: [UInt8]) -> [UInt8] {
        var bytes: [UInt8] = [quote]
        for scalar in ReplyTextPolicy.decoded(text) ?? [] {
            if let short = shortEscapes.first(where: { $0.scalar == scalar }) {
                bytes += [backslash, short.byte]
            } else if scalar >= 0x20 && scalar < 0x7F {
                bytes.append(UInt8(scalar))
            } else if scalar > 0xFFFF {
                let offset: UInt32 = scalar - 0x10000
                bytes += codeUnit(0xD800 + offset >> 10) + codeUnit(0xDC00 + offset & 0x3FF)
            } else {
                bytes += codeUnit(scalar)
            }
        }
        return bytes + [quote]
    }

    /// One UTF-16 code unit as a backslash, `u` and four lowercase hex
    /// digits.
    static func codeUnit(_ unit: UInt32) -> [UInt8] {
        [backslash, UInt8(ascii: "u")] + [12, 8, 4, 0].map { ApprovalSigning.hexDigits[Int(unit >> UInt32($0) & 0xF)] }
    }
}

/// One frame of the reply link, built only inside the frames' rules, so the
/// writer has one line for every value on either form.
public enum ReplyFrame: Equatable, Sendable {
    /// `tail?`: send the end of the last answer.
    case tailRequest
    /// A reply is held for this slot; its SHA-256.
    case prepare(slot: ReplyFrames.Slot, digest: ReplyFrames.Digest)
    /// The reply's text for this slot.
    case replyText(slot: ReplyFrames.Slot, text: ReplyFrames.ReplyText)
    /// The slot is over.
    case cancel(slot: ReplyFrames.Slot)
    /// The link is refused or over.
    case bye
    /// The first line.
    case hello(ReplyFrames.Hello)
    /// The idle report: a main turn ended with an answer and the session is
    /// idle.
    case turnEnd(session: ReplyFrames.SessionID)
    /// The session left idle.
    case state
    /// A main turn started.
    case busy
    /// A prompt was submitted at the Mac.
    case local
    /// A command ran.
    case command
    /// The turn was stopped at the Mac.
    case stop
    /// The conversation is being swapped.
    case conversationSwap
    /// A delivery from elsewhere arrived.
    case receive
    /// The session ended.
    case end
    /// The end of the last answer.
    case tail(ReplyFrames.TailText)
    /// Ready for this slot's text.
    case ready(slot: ReplyFrames.Slot, session: ReplyFrames.SessionID)
    /// Not ready.
    case notReady(slot: ReplyFrames.Slot)
    /// What became of the text: started when `dropped` is nil, otherwise
    /// dropped for that reason.
    case result(slot: ReplyFrames.Slot, dropped: ReplyFrames.DropReason?)
    /// A tripwire.
    case trip(ReplyFrames.TripCode)

    /// The frame's kind.
    public var kind: ReplyFrames.Kind {
        switch self {
        case .tailRequest: .tailRequest
        case .prepare: .prepare
        case .replyText: .replyText
        case .cancel: .cancel
        case .bye: .bye
        case .hello: .hello
        case .turnEnd: .turnEnd
        case .state: .state
        case .busy: .busy
        case .local: .local
        case .command: .command
        case .stop: .stop
        case .conversationSwap: .conversationSwap
        case .receive: .receive
        case .end: .end
        case .tail: .tail
        case .ready: .ready
        case .notReady: .notReady
        case .result: .result
        case .trip: .trip
        }
    }
}
