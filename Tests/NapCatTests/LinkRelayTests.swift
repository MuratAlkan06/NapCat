// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// Command Line Tools frameworks folder does not ship.
import AppKit
import CryptoKit
@testable import NapCatLink
@testable import NapCatWire
import Testing

/// F4 replies: the reply link's relay (`LinkRelay`), pure. Every line is read
/// strictly for its hop and side and written on, in the other hop's form,
/// from its typed value; a reply's text is handed on only for the prepared
/// slot, after its `ready`, inside two seconds, when the text rules accept
/// its decoded bytes and its SHA-256 is the prepared digest. Anything else
/// ends the link.
struct LinkRelayTests {
    // MARK: - Fixtures

    static let workingDirectory = "/Users/someone/Projects/Demo App"
    static let label = "Demo App"
    /// One second, in the relay's nanoseconds.
    static let second: UInt64 = 1_000_000_000
    /// The time `ready` is read at in these tests.
    static let readyAt: UInt64 = 50 * second

    static func slot(_ seed: UInt8) throws -> ReplyFrames.Slot {
        try #require(ReplyFrames.Slot((0..<16).map { seed &+ UInt8($0) }))
    }

    static func digest(of bytes: [UInt8]) throws -> ReplyFrames.Digest {
        try #require(ReplyFrames.Digest(Array(SHA256.hash(data: bytes))))
    }

    static func text(_ value: String) throws -> ReplyFrames.ReplyText {
        try #require(ReplyFrames.ReplyText(Array(value.utf8)))
    }

    static func session() throws -> ReplyFrames.SessionID {
        try #require(ReplyFrames.SessionID(Array("session-0001".utf8)))
    }

    static func hello() throws -> ReplyFrames.Hello {
        let version = try #require(ReplyFrames.ClaudeVersion(major: 2, minor: 1, patch: 353))
        return ReplyFrames.Hello(kind: .terminal, session: try session(), claude: version)
    }

    static func link(_ frame: ReplyFrame) -> [UInt8] { Array(ReplyFrames.line(frame, form: .link).utf8) }
    static func escaped(_ frame: ReplyFrame) -> [UInt8] { Array(ReplyFrames.line(frame, form: .escaped).utf8) }

    /// A relay whose slot `slot` was prepared for `digest` and whose `ready`
    /// was read at `readyAt`.
    static func readyRelay(_ slot: ReplyFrames.Slot, digest: ReplyFrames.Digest) throws -> LinkRelay {
        var relay = LinkRelay(workingDirectory: workingDirectory)
        _ = relay.fromSocket(link(.prepare(slot: slot, digest: digest)), now: readyAt - second)
        _ = relay.fromPipe(escaped(.ready(slot: slot, session: try session())), now: readyAt)
        try #require(relay.hold == .ready(slot: slot, digest: digest, at: readyAt))
        return relay
    }

    /// The step for a commit of `value` on a relay ready for its own digest,
    /// read `after` the `ready`.
    static func commit(_ value: String, after: UInt64 = 1_000_000_000) throws -> LinkStep {
        let slot = try slot(1)
        var relay = try readyRelay(slot, digest: try digest(of: Array(value.utf8)))
        return relay.fromSocket(link(.replyText(slot: slot, text: try text(value))), now: readyAt + after)
    }

    static func forwarded(_ frame: ReplyFrame, to hop: LinkHop, by: UInt64? = nil) -> LinkStep {
        .forward(ReplyFrames.line(frame, form: hop == .pipe ? .escaped : .link), to: hop, by: by)
    }

    // MARK: - Each kind, each direction (strict read, typed rewrite)

    @Test func everyHostKindIsRewrittenInTheEscapedFormTowardTheSession() throws {
        let slot = try Self.slot(1)
        let digest = try Self.digest(of: Array("hello".utf8))
        var relay = LinkRelay(workingDirectory: Self.workingDirectory)
        for frame in [ReplyFrame.tailRequest, .prepare(slot: slot, digest: digest), .cancel(slot: slot)] {
            #expect(relay.fromSocket(Self.link(frame), now: 1) == Self.forwarded(frame, to: .pipe), "\(frame.kind)")
        }
        #expect(relay.fromSocket(Self.link(.bye), now: 2)
                == .forwardThenEnd(ReplyFrames.line(.bye, form: .escaped), to: .pipe, .bye))
        let commit = ReplyFrame.replyText(slot: slot, text: try Self.text("hello"))
        var ready = try Self.readyRelay(slot, digest: digest)
        #expect(ready.fromSocket(Self.link(commit), now: Self.readyAt + 1)
                == Self.forwarded(commit, to: .pipe, by: Self.readyAt + LinkRelay.commitWindow))
        #expect(Set(ReplyFrames.Kind.allCases.filter { $0.side == .host }.map(\.token)) == ["tail?", "prepare", "commit", "cancel", "bye"],
                "vacuity: the host's five kinds are the ones above")
    }

    @Test func everySessionKindIsRewrittenInTheLinkFormTowardTheHost() throws {
        let slot = try Self.slot(1)
        let session = try Self.session()
        let tail = try #require(ReplyFrames.TailText(Array("the end \u{1B}[2K \"quoted\" \u{1F600}\n".utf8)))
        let frames: [ReplyFrame] = [
            .turnEnd(session: session), .state, .busy, .local, .command, .stop, .conversationSwap, .receive, .end, .tail(tail),
            .ready(slot: slot, session: session), .notReady(slot: slot), .result(slot: slot, dropped: nil),
            .result(slot: slot, dropped: .stale), .trip(.mismatch),
        ]
        var relay = LinkRelay(workingDirectory: Self.workingDirectory)
        for frame in frames {
            #expect(relay.fromPipe(Self.escaped(frame), now: 1) == Self.forwarded(frame, to: .socket), "\(frame.kind)")
        }
        let hello = try Self.hello()
        let stamped = try #require(hello.stamped(label: Self.label))
        #expect(relay.fromPipe(Self.escaped(.hello(hello)), now: 1) == Self.forwarded(.hello(stamped), to: .socket))
        let kinds = Set(frames.map(\.kind) + [.hello])
        #expect(kinds == Set(ReplyFrames.Kind.allCases.filter { $0.side == .session }), "vacuity: all fifteen session kinds")
    }

    /// No byte is copied through: a text crosses as the other form's member,
    /// and a `hello` gains the label.
    @Test func noLineIsCopiedThrough() throws {
        let tail = try #require(ReplyFrames.TailText(Array("caf\u{E9}".utf8)))
        var relay = LinkRelay(workingDirectory: Self.workingDirectory)
        let input = Self.escaped(.tail(tail))
        guard case .forward(let line, .socket, nil) = relay.fromPipe(input, now: 1) else {
            Issue.record("the tail was not forwarded")
            return
        }
        #expect(!line.utf8.elementsEqual(input) && line.contains("\"text64\":") && !line.contains("\"text\":"))
        let hello = Self.escaped(.hello(try Self.hello()))
        guard case .forward(let helloLine, .socket, nil) = relay.fromPipe(hello, now: 1) else {
            Issue.record("the hello was not forwarded")
            return
        }
        #expect(!helloLine.utf8.elementsEqual(hello) && helloLine.hasSuffix(",\"label\":\"Demo App\"}"))
    }

    // MARK: - The project label

    @Test func theLabelIsTheWorkingDirectorysByTheLabelRuleAndNeverAFramesOwn() throws {
        let hello = try Self.hello()
        for (directory, label) in [("/Users/someone/Projects/Demo App", "Demo App"), ("/Users/someone/  a   b  /", "a b"),
                                   ("/Users/someone/caf\u{E9}", ""), ("", ""), ("/", ""), ("/Users/someone/x\"y", "")] {
            var relay = LinkRelay(workingDirectory: directory)
            let stamped = try #require(hello.stamped(label: label))
            #expect(relay.fromPipe(Self.escaped(.hello(hello)), now: 1) == Self.forwarded(.hello(stamped), to: .socket), "\(directory)")
        }
        // A `hello` that brings a label of its own on the session's form is
        // refused whole: its form has no label member.
        let withLabel = ReplyFrames.line(.hello(hello), form: .escaped).dropLast() + ",\"label\":\"Other\"}"
        var relay = LinkRelay(workingDirectory: Self.workingDirectory)
        #expect(relay.fromPipe(Array(withLabel.utf8), now: 1) == .end(.refused(.pipe, .members)))
        // The link form's line, label and all, is not the session's to send.
        var other = LinkRelay(workingDirectory: Self.workingDirectory)
        let linkHello = Self.link(.hello(try #require(hello.stamped(label: "Other"))))
        #expect(other.fromPipe(linkHello, now: 1) == .end(.refused(.pipe, .members)))
    }

    // MARK: - Refused lines end the link

    @Test func aFrameOfTheOtherDirectionEndsTheLink() throws {
        var socket = LinkRelay(workingDirectory: Self.workingDirectory)
        #expect(socket.fromSocket(Self.link(.busy), now: 1) == .end(.refused(.socket, .direction)))
        var pipe = LinkRelay(workingDirectory: Self.workingDirectory)
        #expect(pipe.fromPipe(Self.escaped(.tailRequest), now: 1) == .end(.refused(.pipe, .direction)))
        var commit = LinkRelay(workingDirectory: Self.workingDirectory)
        let slot = try Self.slot(1)
        #expect(commit.fromPipe(Self.escaped(.replyText(slot: slot, text: try Self.text("hi"))), now: 1)
                == .end(.refused(.pipe, .direction)))
    }

    @Test func anUnknownKindADuplicateKeyAndIllFormedBytesEndTheLink() {
        let rows: [(String, [UInt8], ReplyFrames.Refusal)] = [
            ("unknown kind", Array("{\"frame\":\"zz\"}".utf8), .kind),
            ("duplicate key", Array("{\"frame\":\"busy\",\"frame\":\"busy\"}".utf8), .shape),
            ("ill-formed UTF-8", Array("{\"frame\":\"".utf8) + [0xC3, 0x28] + Array("\"}".utf8), .shape),
            ("not an object", Array("[\"busy\"]".utf8), .shape),
            ("another spelling", Array("{ \"frame\":\"busy\"}".utf8), .spelling),
        ]
        for (name, line, reason) in rows {
            var socket = LinkRelay(workingDirectory: Self.workingDirectory)
            var pipe = LinkRelay(workingDirectory: Self.workingDirectory)
            let socketReason: ReplyFrames.Refusal = reason == .spelling ? .direction : reason
            #expect(socket.fromSocket(line, now: 1) == .end(.refused(.socket, socketReason)), "\(name)")
            #expect(pipe.fromPipe(line, now: 1) == .end(.refused(.pipe, reason)), "\(name)")
        }
    }

    @Test func aLineOverItsCapEndsTheLink() throws {
        var pipe = LinkRelay(workingDirectory: Self.workingDirectory)
        let long = [UInt8](repeating: UInt8(ascii: "a"), count: ReplyFrames.longestEscapedLine + 1)
        #expect(pipe.fromPipe(long, now: 1) == .end(.refused(.pipe, .length)))
        var socket = LinkRelay(workingDirectory: Self.workingDirectory)
        let longLink = [UInt8](repeating: UInt8(ascii: "a"), count: ReplyFrames.longestLinkLine + 1)
        #expect(socket.fromSocket(longLink, now: 1) == .end(.refused(.socket, .length)))
        // A tail one byte over its cap, on the session's form.
        let over = "{\"frame\":\"tail\",\"text\":\"" + String(repeating: "a", count: ReplyFrames.maxTailTextByteCount + 1) + "\"}"
        var tail = LinkRelay(workingDirectory: Self.workingDirectory)
        #expect(tail.fromPipe(Array(over.utf8), now: 1) == .end(.refused(.pipe, .members)))
        // A short kind padded past 512 bytes.
        let padded = "{\"frame\":\"busy\"" + String(repeating: " ", count: ReplyFrames.maxShortLineByteCount) + "}"
        var busy = LinkRelay(workingDirectory: Self.workingDirectory)
        #expect(busy.fromPipe(Array(padded.utf8), now: 1) == .end(.refused(.pipe, .length)))
    }

    /// A text in base64url that is padded or not canonical is refused.
    @Test func nonCanonicalBase64EndsTheLink() throws {
        let slot = try Self.slot(1)
        let hex = ApprovalSigning.lowercaseHex(slot.bytes)
        for text64 in ["QQ==", "QR", "Q", "QQ=", "Q Q", "QQ\\u003d"] {
            let line = "{\"frame\":\"commit\",\"slot\":\"" + hex + "\",\"text64\":\"" + text64 + "\"}"
            var relay = try Self.readyRelay(slot, digest: try Self.digest(of: Array("A".utf8)))
            let step = relay.fromSocket(Array(line.utf8), now: Self.readyAt + 1)
            guard case .end(.refused(.socket, _)) = step else {
                Issue.record("\(text64): \(step)")
                continue
            }
        }
        // The canonical spelling of the same text is handed on (control).
        var relay = try Self.readyRelay(slot, digest: try Self.digest(of: Array("A".utf8)))
        let canonical = "{\"frame\":\"commit\",\"slot\":\"" + hex + "\",\"text64\":\"QQ\"}"
        guard case .forward(_, .pipe, _) = relay.fromSocket(Array(canonical.utf8), now: Self.readyAt + 1) else {
            Issue.record("the canonical spelling was not handed on")
            return
        }
    }

    @Test func aHelloOfAnotherProtocolVersionEndsTheLink() throws {
        let line = ReplyFrames.line(.hello(try Self.hello()), form: .escaped)
        for version in ["2", "0", "9999"] {
            let other = line.replacingOccurrences(of: "\"v\":1,", with: "\"v\":" + version + ",")
            #expect(other != line)
            var relay = LinkRelay(workingDirectory: Self.workingDirectory)
            #expect(relay.fromPipe(Array(other.utf8), now: 1) == .end(.anotherVersion), "\(version)")
        }
    }

    // MARK: - The prepared slot, after its ready, its own digest

    @Test func aCommitForThePreparedSlotAfterItsReadyWithItsDigestIsHandedOn() throws {
        let slot = try Self.slot(1)
        let value = "Looks good, ship it."
        var relay = try Self.readyRelay(slot, digest: try Self.digest(of: Array(value.utf8)))
        let commit = ReplyFrame.replyText(slot: slot, text: try Self.text(value))
        #expect(relay.fromSocket(Self.link(commit), now: Self.readyAt + Self.second)
                == Self.forwarded(commit, to: .pipe, by: Self.readyAt + LinkRelay.commitWindow))
        #expect(relay.hold == .spent(slot: slot))
    }

    @Test func aCommitWithNoPrepareIsRefused() throws {
        var relay = LinkRelay(workingDirectory: Self.workingDirectory)
        let commit = ReplyFrame.replyText(slot: try Self.slot(1), text: try Self.text("yes"))
        #expect(relay.fromSocket(Self.link(commit), now: Self.readyAt) == .end(.reply(.unprepared)))
    }

    @Test func aCommitForAnotherSlotIsRefused() throws {
        let value = "yes"
        var relay = try Self.readyRelay(try Self.slot(1), digest: try Self.digest(of: Array(value.utf8)))
        let commit = ReplyFrame.replyText(slot: try Self.slot(2), text: try Self.text(value))
        #expect(relay.fromSocket(Self.link(commit), now: Self.readyAt + 1) == .end(.reply(.otherSlot)))
    }

    @Test func aCommitBeforeItsReadyIsRefused() throws {
        let slot = try Self.slot(1)
        let value = "yes"
        var relay = LinkRelay(workingDirectory: Self.workingDirectory)
        _ = relay.fromSocket(Self.link(.prepare(slot: slot, digest: try Self.digest(of: Array(value.utf8)))), now: 1)
        let commit = ReplyFrame.replyText(slot: slot, text: try Self.text(value))
        #expect(relay.fromSocket(Self.link(commit), now: 2) == .end(.reply(.early)))
    }

    /// A `ready` for another slot is handed on, and is not the prepared
    /// slot's `ready`.
    @Test func aReadyForAnotherSlotIsNotThePreparedSlots() throws {
        let slot = try Self.slot(1)
        let value = "yes"
        var relay = LinkRelay(workingDirectory: Self.workingDirectory)
        _ = relay.fromSocket(Self.link(.prepare(slot: slot, digest: try Self.digest(of: Array(value.utf8)))), now: 1)
        let other = ReplyFrame.ready(slot: try Self.slot(2), session: try Self.session())
        #expect(relay.fromPipe(Self.escaped(other), now: 2) == Self.forwarded(other, to: .socket))
        let commit = ReplyFrame.replyText(slot: slot, text: try Self.text(value))
        #expect(relay.fromSocket(Self.link(commit), now: 3) == .end(.reply(.early)))
    }

    @Test func aDigestOneBitAwayIsRefused() throws {
        let slot = try Self.slot(1)
        let value = "Ship it"
        let digest = Array(SHA256.hash(data: Array(value.utf8)))
        for index in [0, 15, 31] {
            for bit in [0, 7] {
                var flipped = digest
                flipped[index] ^= UInt8(1) << UInt8(bit)
                var relay = try Self.readyRelay(slot, digest: try #require(ReplyFrames.Digest(flipped)))
                let commit = ReplyFrame.replyText(slot: slot, text: try Self.text(value))
                #expect(relay.fromSocket(Self.link(commit), now: Self.readyAt + 1) == .end(.reply(.digest)), "byte \(index) bit \(bit)")
            }
        }
    }

    /// The digest is over the decoded bytes: the SHA-256 of either encoded
    /// form of the text is refused.
    @Test func theDigestOfAnEncodedFormIsRefused() throws {
        let slot = try Self.slot(1)
        let text = try Self.text("Fine \u{2192} go")
        let encodings: [[UInt8]] = [Array(ApprovalSigning.base64URL(text.bytes).utf8), ReplyFrames.escaped(text.bytes),
                                    Array(ReplyFrames.line(.replyText(slot: slot, text: text), form: .link).utf8)]
        for encoded in encodings {
            var relay = try Self.readyRelay(slot, digest: try Self.digest(of: encoded))
            #expect(relay.fromSocket(Self.link(.replyText(slot: slot, text: text)), now: Self.readyAt + 1) == .end(.reply(.digest)))
        }
    }

    // MARK: - Two seconds from ready, once

    @Test func aCommitAtTwoSecondsAfterItsReadyIsHandedOn() throws {
        let commit = ReplyFrame.replyText(slot: try Self.slot(1), text: try Self.text("ok"))
        #expect(try Self.commit("ok", after: 2_000_000_000) == Self.forwarded(commit, to: .pipe, by: Self.readyAt + LinkRelay.commitWindow))
        #expect(LinkRelay.commitWindow == 2 * Self.second)
    }

    @Test func aCommitAMillisecondLateIsRefused() throws {
        #expect(try Self.commit("ok", after: 2_001_000_000) == .end(.reply(.late)))
        #expect(try Self.commit("ok", after: 2_000_000_001) == .end(.reply(.late)))
    }

    @Test func aClockThatRanBackwardsIsRefused() throws {
        let slot = try Self.slot(1)
        var relay = try Self.readyRelay(slot, digest: try Self.digest(of: Array("ok".utf8)))
        #expect(relay.fromSocket(Self.link(.replyText(slot: slot, text: try Self.text("ok"))), now: Self.readyAt - 1)
                == .end(.reply(.backwards)))
    }

    @Test func aSecondCommitForTheSameReadyIsRefused() throws {
        let slot = try Self.slot(1)
        var relay = try Self.readyRelay(slot, digest: try Self.digest(of: Array("ok".utf8)))
        let commit = Self.link(.replyText(slot: slot, text: try Self.text("ok")))
        guard case .forward = relay.fromSocket(commit, now: Self.readyAt + 1) else {
            Issue.record("the first commit was not handed on")
            return
        }
        #expect(relay.hold == .spent(slot: slot))
        // A second `ready` for the spent slot does not open it again.
        _ = relay.fromPipe(Self.escaped(.ready(slot: slot, session: try Self.session())), now: Self.readyAt + 2)
        #expect(relay.hold == .spent(slot: slot))
        #expect(relay.fromSocket(commit, now: Self.readyAt + 3) == .end(.reply(.repeated)))
        #expect(relay.hold == .none)
    }

    /// A second `ready` for a prepared slot keeps the first one's time.
    @Test func aSecondReadyDoesNotMoveTheWindow() throws {
        let slot = try Self.slot(1)
        var relay = try Self.readyRelay(slot, digest: try Self.digest(of: Array("ok".utf8)))
        _ = relay.fromPipe(Self.escaped(.ready(slot: slot, session: try Self.session())), now: Self.readyAt + Self.second)
        #expect(relay.fromSocket(Self.link(.replyText(slot: slot, text: try Self.text("ok"))), now: Self.readyAt + 2_001_000_000)
                == .end(.reply(.late)))
    }

    // MARK: - The reply text rules, on the decoded bytes

    static let refusedTexts: [(String, String)] = [
        ("only spaces and line feeds", " \n  \n"), ("a leading slash", "/clear"), ("a leading bang", "!rm"),
        ("a leading number sign", "#memo"), ("a leading ampersand", "&background"),
        ("escape", "ok \u{1B}[2K"), ("zero-width joiner", "a\u{200D}b"), ("tag", "a\u{E0041}"),
        ("scalars at 2,001", String(repeating: "a", count: ReplyTextPolicy.maxScalarCount + 1)),
        ("lines at 41", String(repeating: "a\n", count: ReplyTextPolicy.maxLineCount) + "a"),
    ]

    @Test(arguments: refusedTexts)
    func aTextTheRulesRefuseIsNotHandedOn(_ row: (String, String)) throws {
        try #require(ReplyTextPolicy.replyRefusal(Array(row.1.utf8)) != nil, "vacuity: \(row.0)")
        #expect(try Self.commit(row.1) == .end(.reply(.text)), "\(row.0)")
    }

    /// A text of 8,193 bytes is no reply text at all: the frames' reader
    /// refuses its line first.
    @Test func aTextOverTheByteCapIsNotHandedOn() throws {
        let slot = try Self.slot(1)
        let bytes = [UInt8](repeating: UInt8(ascii: "a"), count: ReplyTextPolicy.maxByteCount + 1)
        let line = "{\"frame\":\"commit\",\"slot\":\"" + ApprovalSigning.lowercaseHex(slot.bytes) + "\",\"text64\":\""
            + ApprovalSigning.base64URL(bytes) + "\"}"
        var relay = try Self.readyRelay(slot, digest: try Self.digest(of: bytes))
        #expect(relay.fromSocket(Array(line.utf8), now: Self.readyAt + 1) == .end(.refused(.socket, .members)))
    }

    static let acceptedTexts: [(String, String)] = [
        ("2,000 four-byte scalars", String(repeating: "\u{1F600}", count: ReplyTextPolicy.maxScalarCount)),
        ("scalars at 2,000", String(repeating: "a", count: ReplyTextPolicy.maxScalarCount)),
        ("lines at 40", String(repeating: "a\n", count: ReplyTextPolicy.maxLineCount - 1) + "a"),
        ("plain", "Looks good to me."), ("a sigil later on", "ok /clear"), ("an emoji", "Yes \u{1F44D}"),
    ]

    @Test(arguments: acceptedTexts)
    func aTextTheRulesAcceptIsHandedOn(_ row: (String, String)) throws {
        try #require(ReplyTextPolicy.replyRefusal(Array(row.1.utf8)) == nil, "vacuity: \(row.0)")
        guard case .forward(_, .pipe, _) = try Self.commit(row.1) else {
            Issue.record("\(row.0) was not handed on")
            return
        }
    }

    /// A text of exactly 8,192 bytes is read as a reply text and judged by
    /// the rules: past 2,000 scalars, it is refused for them.
    @Test func aTextAtTheByteCapIsJudgedByTheRules() throws {
        let value = String(repeating: "\u{1F600}", count: 2_000) + String(repeating: "a", count: ReplyTextPolicy.maxByteCount - 8_000)
        #expect(value.utf8.count == ReplyTextPolicy.maxByteCount)
        #expect(ReplyTextPolicy.replyRefusal(Array(value.utf8)) == .tooManyScalars)
        #expect(try Self.commit(value) == .end(.reply(.text)))
        #expect(Self.acceptedTexts[0].1.utf8.count == 4 * ReplyTextPolicy.maxScalarCount, "the largest accepted text in the rows")
    }

    /// The rules run on the decoded bytes: a text whose link-form spelling
    /// looks clean but whose bytes begin with `/` is refused.
    @Test func aTextCleanWhenEncodedButASlashWhenDecodedIsRefused() throws {
        let value = "/compact now"
        #expect(!ApprovalSigning.base64URL(Array(value.utf8)).hasPrefix("/"), "vacuity: the encoded form does not begin with a slash")
        #expect(ReplyTextPolicy.replyRefusal(Array(ApprovalSigning.base64URL(Array(value.utf8)).utf8)) == nil,
                "vacuity: the encoded form alone passes the rules")
        #expect(try Self.commit(value) == .end(.reply(.text)))
    }

    // MARK: - Nothing is kept

    /// After a commit is handed on or refused, the relay holds no copy of
    /// the text: every value it stores, walked whole.
    @Test func theRelayKeepsNoTextAfterACommit() throws {
        let slot = try Self.slot(1)
        let value = "A reply nobody keeps"
        var forwarded = try Self.readyRelay(slot, digest: try Self.digest(of: Array(value.utf8)))
        _ = forwarded.fromSocket(Self.link(.replyText(slot: slot, text: try Self.text(value))), now: Self.readyAt + 1)
        var refused = try Self.readyRelay(slot, digest: try Self.digest(of: Array("other".utf8)))
        _ = refused.fromSocket(Self.link(.replyText(slot: slot, text: try Self.text(value))), now: Self.readyAt + 1)
        #expect(forwarded.hold == .spent(slot: slot) && refused.hold == .none)
        for relay in [forwarded, refused] {
            let stored = Self.storedValues(relay)
            #expect(stored.count >= 2, "vacuity: the walk reached the relay's members")
            #expect(!stored.contains { $0.contains(value) || $0.contains(ApprovalSigning.base64URL(Array(value.utf8))) }, "\(stored)")
        }
    }

    /// Every leaf value under `value`, described.
    static func storedValues(_ value: Any) -> [String] {
        let mirror = Mirror(reflecting: value)
        if mirror.children.isEmpty { return [String(describing: value)] }
        var leaves: [String] = []
        for child in mirror.children { leaves += storedValues(child.value) }
        if let bytes = value as? [UInt8] { leaves.append(String(decoding: bytes, as: UTF8.self)) }
        return leaves
    }

    // MARK: - Closed codes

    /// Every code an end can carry: closed, short, and free of any value of
    /// a frame.
    static var allEnds: [LinkEnd] {
        var ends: [LinkEnd] = [.place, .home, .output, .peer, .inputEnded, .inputFailed, .socketClosed, .bye, .anotherVersion, .label]
        for hop in LinkHop.allCases {
            ends += ReplyFrames.Refusal.allCases.map { LinkEnd.refused(hop, $0) }
            ends.append(.writeFailed(hop))
        }
        ends += LinkCommitRefusal.allCases.map { LinkEnd.reply($0) }
        return ends
    }

    @Test func everyEndHasItsOwnClosedCode() {
        let codes = Self.allEnds.map(\.code)
        #expect(Set(codes).count == codes.count, "\(codes)")
        #expect(codes.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isLowercase || $0 == "." } }, "\(codes)")
        #expect(Self.allEnds.filter { $0.status == 0 } == [.inputEnded, .socketClosed, .bye])
        #expect(LinkEnd.place.status != 0)
    }

    // MARK: - The fuzz: always an answer, never a trap

    /// The seed of the fuzz; change it to run another sequence.
    static let fuzzSeed: UInt64 = 0x5EED_8A11_0000_0001
    static let fuzzCount = 10_000

    @Test func tenThousandSeededLinesFromTheSocketAlwaysGetAnAnswer() throws {
        var generator = LinkFuzz(seed: Self.fuzzSeed)
        let tally = try Self.fuzz(.socket, &generator)
        #expect(tally.forwarded > 100 && tally.ended > 100, "vacuity: \(tally)")
    }

    @Test func tenThousandSeededLinesFromThePipeAlwaysGetAnAnswer() throws {
        var generator = LinkFuzz(seed: Self.fuzzSeed ^ 0xFFFF)
        let tally = try Self.fuzz(.pipe, &generator)
        #expect(tally.forwarded > 100 && tally.ended > 100, "vacuity: \(tally)")
    }

    /// Feeds `fuzzCount` lines from `hop`, valid and each with one
    /// corruption, to relays ready for a pool slot: a line the reader refuses
    /// ends the link with that reason; a forwarded line is one the other
    /// form reads back as a frame of this direction.
    static func fuzz(_ hop: LinkHop, _ generator: inout LinkFuzz) throws -> (forwarded: Int, ended: Int) {
        let pool = try (1...3).map { try Self.slot(UInt8($0)) }
        let primed = try Self.text("ok")
        var forwarded = 0
        var ended = 0
        for _ in 0..<Self.fuzzCount {
            var relay = try Self.readyRelay(pool[0], digest: try Self.digest(of: primed.bytes))
            let frame = generator.frame(from: hop, slots: pool, primed: primed)
            var line = Array(ReplyFrames.line(frame, form: hop == .socket ? .link : .escaped).utf8)
            if generator.below(10) < 7 { line = generator.corrupted(line) }
            let now = generator.below(4) == 0 ? generator.next() : Self.readyAt + generator.below(3 * Self.second)
            let step = hop == .socket ? relay.fromSocket(line, now: now) : relay.fromPipe(line, now: now)
            let reading = ReplyFrames.read(line, form: hop == .socket ? .link : .escaped, sentBy: hop == .socket ? .host : .session)
            switch (step, reading) {
            case (.end(.refused(let endHop, let reason)), .refused(let readReason)):
                #expect(endHop == hop && reason == readReason)
                ended += 1
            case (_, .refused(let reason)):
                Issue.record("a refused line (\(reason)) was answered \(step)")
            case (.forward(let out, let toward, _), .frame), (.forwardThenEnd(let out, let toward, _), .frame):
                #expect(toward != hop)
                let back = ReplyFrames.read(Array(out.utf8), form: toward == .pipe ? .escaped : .link,
                                            sentBy: hop == .socket ? .host : .session)
                guard case .frame = back else {
                    Issue.record("a forwarded line does not read back: \(out)")
                    continue
                }
                forwarded += 1
            case (.end, _):
                ended += 1
            default:
                Issue.record("a line read as \(reading) was answered \(step)")
            }
        }
        return (forwarded, ended)
    }
}

/// A seeded generator of frames and single corruptions (SplitMix64).
struct LinkFuzz: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A number in 0 ..< `bound` (bound > 0).
    mutating func below(_ bound: UInt64) -> UInt64 { next() % bound }

    static let scalars: [String] = ["a", "b", "Z", "0", " ", "\n", "\u{E9}", "\u{2192}", "\u{1F600}", "\u{1B}", "\"", "\\", "/", "!",
                                    "\u{200D}", "\t"]

    mutating func text(maxCount: UInt64) -> [UInt8] {
        let count = below(maxCount + 1)
        return Array((0..<count).map { _ in Self.scalars[Int(below(UInt64(Self.scalars.count)))] }.joined().utf8)
    }

    mutating func session() -> ReplyFrames.SessionID? {
        let count = 1 + below(40)
        return ReplyFrames.SessionID((0..<count).map { _ in UInt8(0x23 + below(0x7E - 0x23)) }.map { $0 == 0x5C ? 0x41 : $0 })
    }

    /// A valid frame of the kinds sent toward `hop`'s reader.
    mutating func frame(from hop: LinkHop, slots: [ReplyFrames.Slot], primed: ReplyFrames.ReplyText) -> ReplyFrame {
        let slot = slots[Int(below(UInt64(slots.count)))]
        if hop == .socket {
            switch below(6) {
            case 0: return .tailRequest
            case 1: return ReplyFrames.Digest((0..<32).map { _ in UInt8(truncatingIfNeeded: next()) }).map { .prepare(slot: slot, digest: $0) } ?? .bye
            case 2: return ReplyFrames.ReplyText(text(maxCount: 60)).map { .replyText(slot: slot, text: $0) } ?? .replyText(slot: slot, text: primed)
            case 3: return .replyText(slot: slot, text: primed)
            case 4: return .cancel(slot: slot)
            default: return .bye
            }
        }
        guard let session = session() else { return .busy }
        switch below(12) {
        case 0:
            let version = ReplyFrames.ClaudeVersion(major: Int(below(3)), minor: Int(below(9)), patch: Int(below(999)))
            return version.map { .hello(ReplyFrames.Hello(kind: .terminal, session: session, claude: $0)) } ?? .state
        case 1: return .turnEnd(session: session)
        case 2: return [ReplyFrame.state, .busy, .local, .command, .stop, .conversationSwap, .receive, .end][Int(below(8))]
        case 3: return ReplyFrames.TailText(text(maxCount: 80)).map { .tail($0) } ?? .end
        case 4, 5: return .ready(slot: slot, session: session)
        case 6: return .notReady(slot: slot)
        case 7: return .result(slot: slot, dropped: nil)
        case 8: return .result(slot: slot, dropped: ReplyFrames.DropReason.allCases[Int(below(9))])
        default: return .trip(ReplyFrames.TripCode.allCases[Int(below(4))])
        }
    }

    /// `line` with one corruption.
    mutating func corrupted(_ line: [UInt8]) -> [UInt8] {
        var copy = line
        let at = Int(below(UInt64(max(1, copy.count))))
        switch below(8) {
        case 0: if !copy.isEmpty { copy[at] ^= UInt8(1) << UInt8(below(8)) }
        case 1: if !copy.isEmpty { copy.remove(at: at) }
        case 2: copy.insert(UInt8(truncatingIfNeeded: next()), at: at)
        case 3: copy = Array(copy.prefix(at))
        case 4: if !copy.isEmpty { copy[at] = [0x80, 0xFF, 0xC0, 0x00, 0x22, 0x5C][Int(below(6))] }
        case 5: copy = Array("{\"frame\":\"x\",".utf8) + copy.dropFirst()
        case 6: copy += [UInt8(truncatingIfNeeded: next())]
        default: if copy.count > 1 { copy.swapAt(at, Int(below(UInt64(copy.count)))) }
        }
        return copy
    }
}
