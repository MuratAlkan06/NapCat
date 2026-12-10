// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import Testing
@testable import NapCatChannel
@testable import NapCatWire

/// A link to NapCat that records frames and lets the test answer.
final class FakeChannelLink: ChannelLink {
    var sent: [String] = []
    var failSends = false
    private(set) var closed = false
    var onFrame: (([UInt8]) -> Void)?
    var onClose: (() -> Void)?
    /// Runs inside `send`, after the frame is recorded: NapCat's answer
    /// arriving before the send returns.
    var duringSend: ((FakeChannelLink, String) -> Void)?

    func send(_ line: String) -> Bool {
        guard !closed, !failSends else {
            close()
            return false
        }
        sent.append(line)
        duringSend?(self, line)
        return true
    }

    func close() {
        guard !closed else { return }
        closed = true
        onClose?()
    }

    /// NapCat sends one frame.
    func deliver(_ line: String) { onFrame?(Array(line.utf8)) }
}

/// The relay with everything around it faked: Claude Code's stdout, the
/// connector and the notes.
final class RelayHarness {
    var emitted: [String] = []
    var notes: [ChannelNote] = []
    var links: [FakeChannelLink] = []
    var reachable = true
    var connectAttempts = 0
    var link: FakeChannelLink? { links.last }

    lazy var relay = ChannelRelay(emit: { [unowned self] in emitted.append($0) }, connect: { [unowned self] onFrame, onClose in
        connectAttempts += 1
        guard reachable else { return nil }
        let link = FakeChannelLink()
        link.onFrame = onFrame
        link.onClose = onClose
        links.append(link)
        return link
    }, note: { [unowned self] in notes.append($0) })

    func stdin(_ line: String) { relay.receive(stdinLine: Array(line.utf8)) }

    static let initializeLine = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"claude-code","version":"2.1.326"}}}"#

    /// A harness past the handshake, with its answer cleared.
    static func initialized() -> RelayHarness {
        let harness = RelayHarness()
        harness.stdin(initializeLine)
        harness.emitted.removeAll()
        return harness
    }

    static func quote(_ text: String) -> String { ApprovalChannel.quoted(text) }

    static func permissionRequest(_ id: String, tool: String = "Bash", preview: String = #"{"command":"git status"}"#,
                                  description: String = "List files") -> String {
        #"{"jsonrpc":"2.0","method":"notifications/claude/channel/permission_request","params":{"request_id":"#
            + quote(id) + #","tool_name":"# + quote(tool) + #","description":"# + quote(description)
            + #","input_preview":"# + quote(preview) + "}}"
    }

    static func verdict(_ id: String, _ verdict: ApprovalWire.Verdict) -> String {
        ApprovalChannel.verdictFrame(ChannelRequestID(id)!, verdict)
    }

    static func verdictLine(_ id: String, _ verdict: ApprovalWire.Verdict) -> String {
        ApprovalChannel.verdictNotification(requestID: ChannelRequestID(id)!, verdict: verdict)
    }
}

/// F4 slice S1: the channel server's behaviour (`ChannelRelay`), driven line
/// by line with no process, no socket and no Claude Code. The safety rules:
/// the handshake declares exactly the two channel capabilities; a verdict
/// goes back to Claude Code only for a request the server relayed, still
/// holds open and marked as a listed command, once (#326), and nothing
/// else ever produces one; every failure keeps the prompt local.
struct ChannelRelayTests {
    // MARK: - The handshake

    static func members(_ line: String) -> [PreviewMember]? { ApprovalPreview.parseObject(line) }

    static func field(_ path: [String], in line: String) -> PreviewValue? {
        guard var members = members(line) else { return nil }
        for (index, key) in path.enumerated() {
            guard let value = members.first(where: { $0.key == key })?.value else { return nil }
            if index == path.count - 1 { return value }
            guard case .object(let inner) = value else { return nil }
            members = inner
        }
        return nil
    }

    @Test func theHandshakeDeclaresTheTwoChannelCapabilitiesAndNothingElse() throws {
        let harness = RelayHarness()
        harness.stdin(RelayHarness.initializeLine)
        let answer = try #require(harness.emitted.first)
        #expect(harness.emitted.count == 1)
        #expect(Self.field(["id"], in: answer) == .number("1"))
        #expect(Self.field(["result", "protocolVersion"], in: answer) == .string("2025-06-18"))
        let capabilities = try #require(Self.field(["result", "capabilities"], in: answer))
        #expect(capabilities == .object([PreviewMember(key: "experimental", value: .object([
            PreviewMember(key: "claude/channel", value: .object([])),
            PreviewMember(key: "claude/channel/permission", value: .object([])),
        ]))]), "exactly the channel and relay capabilities: no tools, no other experimental key")
        #expect(Self.field(["result", "instructions"], in: answer) == nil, "nothing is put in front of Claude")
    }

    /// The requested revision when the server speaks it, otherwise its
    /// newest — never 2026-07-28.
    @Test(arguments: [
        ("2025-11-25", "2025-11-25"), ("2025-06-18", "2025-06-18"), ("2025-03-26", "2025-03-26"),
        ("2024-11-05", "2024-11-05"), ("2026-07-28", "2025-11-25"), ("1999-01-01", "2025-11-25"), ("", "2025-11-25"),
    ])
    func theRevisionIsNegotiatedAmongTheInitializeEraOnly(_ requested: String, _ answered: String) {
        let harness = RelayHarness()
        harness.stdin(#"{"jsonrpc":"2.0","id":7,"method":"initialize","params":{"protocolVersion":"# + RelayHarness.quote(requested) + "}}")
        #expect(harness.emitted.count == 1)
        #expect(Self.field(["result", "protocolVersion"], in: harness.emitted.first ?? "") == .string(answered))
        #expect(!ApprovalChannel.protocolVersions.contains("2026-07-28"))
    }

    @Test(arguments: [
        (#"{"jsonrpc":"2.0","id":"p-1","method":"ping"}"#, #"{"jsonrpc":"2.0","id":"p-1","result":{}}"#),
        (#"{"jsonrpc":"2.0","id":-3,"method":"ping","params":{}}"#, #"{"jsonrpc":"2.0","id":-3,"result":{}}"#),
        (#"{"jsonrpc":"2.0","id":0,"method":"server/discover","params":{"_meta":{}}}"#,
         #"{"jsonrpc":"2.0","id":0,"error":{"code":-32601,"message":"Method not found"}}"#),
        (#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#,
         #"{"jsonrpc":"2.0","id":2,"error":{"code":-32601,"message":"Method not found"}}"#),
        (#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"reply"}}"#,
         #"{"jsonrpc":"2.0","id":3,"error":{"code":-32601,"message":"Method not found"}}"#),
        (#"{"jsonrpc":"2.0","id":4,"method":"initialize","params":{}}"#,
         #"{"jsonrpc":"2.0","id":4,"error":{"code":-32602,"message":"Invalid params"}}"#),
        (#"{"jsonrpc":"2.0","id":5,"method":"initialize","params":{"protocolVersion":20250618}}"#,
         #"{"jsonrpc":"2.0","id":5,"error":{"code":-32602,"message":"Invalid params"}}"#),
        (#"{"jsonrpc":"2.0","id":6,"method":"ping","params":[]}"#,
         #"{"jsonrpc":"2.0","id":6,"error":{"code":-32602,"message":"Invalid params"}}"#),
    ])
    func requestsAreAnsweredOrRefused(_ line: String, _ answer: String) {
        let harness = RelayHarness()
        harness.stdin(line)
        #expect(harness.emitted == [answer])
        #expect(harness.connectAttempts == 0)
    }

    /// Notifications the server has no use for, responses it never asked for,
    /// and every line the strict reader refuses: no answer, no effect.
    static let silentLines: [String] = [
        #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
        #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":1}}"#,
        #"{"jsonrpc":"2.0","method":"notifications/claude/channel","params":{"content":"hi"}}"#,
        #"{"jsonrpc":"2.0","method":"notifications/claude/channel/permission","params":{"request_id":"abcde","behavior":"allow"}}"#,
        #"{"jsonrpc":"2.0","id":9,"result":{}}"#,
        #"{"jsonrpc":"2.0","id":9,"error":{"code":1,"message":"x"}}"#,
        #"{"jsonrpc":"1.0","id":1,"method":"ping"}"#,
        #"{"id":1,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","jsonrpc":"2.0","id":1,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":null,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":1.5,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":1e3,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":true,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":[1],"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":12345678901234567890,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":1,"method":"ping","extra":1}"#,
        #"{"jsonrpc":"2.0","id":1,"method":7}"#,
        #"[{"jsonrpc":"2.0","id":1,"method":"ping"}]"#,
        #"{"jsonrpc":"2.0","id":1,"method":"ping"} x"#,
        #"{"jsonrpc":"2.0","id":1,"method":"ping""#,
        "\u{FEFF}" + #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#,
        #"{"jsonrpc":"2.0","id":"\u0000","method":"ping"}"#,
        "",
        "ping",
    ]

    @Test(arguments: silentLines)
    func linesWithNoUseOrNoStrictReadingGetNoAnswer(_ line: String) {
        let harness = RelayHarness.initialized()
        harness.stdin(line)
        #expect(harness.emitted.isEmpty, "answered \(harness.emitted)")
        #expect(harness.connectAttempts == 0)
    }

    /// An invalid byte inside a string would decode leniently to U+FFFD and
    /// leave valid JSON behind; the line is refused before that can happen.
    @Test func invalidUTF8IsRefusedBeforeTheReaderSeesIt() {
        let harness = RelayHarness.initialized()
        let head = Array(#"{"jsonrpc":"2.0","id":"x"#.utf8)
        let tail = Array(#"","method":"ping"}"#.utf8)
        harness.relay.receive(stdinLine: head + tail)
        #expect(harness.emitted.count == 1, "baseline: the clean line is answered")
        for invalid: [UInt8] in [[0xFF], [0xC3], [0xED, 0xA0, 0x80], [0xC0, 0xAF]] {
            harness.relay.receive(stdinLine: head + invalid + tail)
        }
        harness.stdin(RelayHarness.initializeLine)
        harness.relay.receive(stdinLine: Array(RelayHarness.permissionRequest("abcde", preview: "{\"command\":\"ls X\"}").utf8)
            .split(separator: UInt8(ascii: "X")).joined(separator: [0xFF]).map { $0 })
        #expect(harness.emitted.count == 2, "only the clean ping and the handshake are answered")
        #expect(harness.connectAttempts == 0, "a request with an invalid byte in its preview is never relayed")
    }

    // MARK: - Relaying a prompt

    @Test func aPermissionRequestIsRelayedAsAPromptFrameWithoutTheDescription() throws {
        let harness = RelayHarness.initialized()
        let sentinel = "DESCRIPTION-SENTINEL"
        harness.stdin(RelayHarness.permissionRequest("abcde", tool: "Write",
                                                     preview: #"{"file_path":"/tmp/x","content":"hi"}"#, description: sentinel))
        let link = try #require(harness.link)
        let frame = try #require(link.sent.first)
        #expect(link.sent.count == 1)
        let request = ChannelPermissionRequest(requestID: ChannelRequestID("abcde")!, toolName: "Write",
                                               inputPreview: #"{"file_path":"/tmp/x","content":"hi"}"#)
        #expect(ApprovalChannel.frame(Array(frame.utf8)) == .prompt(request, server: ApprovalChannel.serverVersion,
                                                                     client: ChannelClient(name: "claude-code", version: "2.1.326")),
                "the frame names this server's version and the session's confirmed client (#150)")
        #expect(!frame.contains(sentinel), "the description never crosses the seam")
        #expect(!frame.contains("description"))
        #expect(harness.emitted.isEmpty, "a relayed prompt is never answered by the server itself")
        #expect(harness.notes == [.relayed])
    }

    @Test func beforeTheHandshakeNothingIsRelayed() {
        let harness = RelayHarness()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        #expect(harness.connectAttempts == 0)
        #expect(harness.notes == [.heldBeforeInitialize])
    }

    // MARK: - Only a confirmed client's prompts are relayed

    /// An `initialize` line whose params carry `clientInfo` as this raw JSON
    /// (none when nil).
    static func initializeLine(clientInfo: String?) -> String {
        #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{}"#
            + (clientInfo.map { #","clientInfo":"# + $0 } ?? "") + "}}"
    }

    @Test func theHarnessHandshakeNamesTheConfirmedClient() {
        #expect(RelayHarness.initializeLine == Self.initializeLine(clientInfo: #"{"name":"claude-code","version":"2.1.326"}"#))
    }

    /// Anything but exactly a confirmed name and version, as strings.
    static let unconfirmedClients: [String?] = [
        nil, "null", #""claude-code""#, "[]", "{}",
        #"{"name":"claude-code"}"#,
        #"{"version":"2.1.326"}"#,
        #"{"name":"claude-code","version":"2.1.327"}"#,
        #"{"name":"claude-code","version":"2.1.325"}"#,
        #"{"name":"claude-code","version":"2.1.32"}"#,
        #"{"name":"claude-code","version":"2.1.3260"}"#,
        #"{"name":"claude-code","version":"2.1.326.0"}"#,
        #"{"name":"claude-code","version":"2.1.326-beta"}"#,
        #"{"name":"claude-code","version":"v2.1.326"}"#,
        #"{"name":"claude-code","version":"2.1.326 "}"#,
        #"{"name":"claude-code","version":" 2.1.326"}"#,
        #"{"name":"claude-code","version":"2.1.326\n"}"#,
        #"{"name":"claude-code","version":"２.1.326"}"#,
        #"{"name":"claude-code","version":""}"#,
        #"{"name":"claude-code","version":2.1}"#,
        #"{"name":"claude-code","version":["2.1.326"]}"#,
        #"{"name":"claude-code","version":null}"#,
        #"{"name":"Claude-Code","version":"2.1.326"}"#,
        #"{"name":"claude-code ","version":"2.1.326"}"#,
        #"{"name":"claude","version":"2.1.326"}"#,
        #"{"name":"claude-code-x","version":"2.1.326"}"#,
        #"{"name":"other-client","version":"2.1.326"}"#,
        #"{"name":null,"version":"2.1.326"}"#,
        #"{"name":"2.1.326","version":"claude-code"}"#,
    ]

    /// The handshake is still answered (the session works as unwired), but
    /// no prompt is relayed, and the seam is never even reached.
    @Test(arguments: unconfirmedClients)
    func anUnconfirmedClientsPromptsStayLocal(_ clientInfo: String?) {
        let harness = RelayHarness()
        harness.stdin(Self.initializeLine(clientInfo: clientInfo))
        #expect(harness.emitted.count == 1, "the handshake is answered")
        #expect(Self.field(["result", "protocolVersion"], in: harness.emitted.first ?? "") == .string("2025-06-18"))
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        harness.stdin(RelayHarness.permissionRequest("bcdef"))
        #expect(harness.connectAttempts == 0)
        #expect(harness.notes == [.heldUnconfirmedClient, .heldUnconfirmedClient])
    }

    /// Exactly the confirmed name and version are read; other `clientInfo`
    /// members are ignored, and an escape decodes to the same text.
    @Test(arguments: [
        #"{"name":"claude-code","version":"2.1.326"}"#,
        #"{"version":"2.1.326","name":"claude-code"}"#,
        #"{"name":"claude-code","version":"2.1.326","title":"Claude Code"}"#,
        #"{"name":"claude-code","version":"2.1.326"}"#,
    ])
    func theConfirmedClientsPromptsAreRelayed(_ clientInfo: String) throws {
        let harness = RelayHarness()
        harness.stdin(Self.initializeLine(clientInfo: clientInfo))
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        let sent = try #require(harness.link).sent
        #expect(sent.count == 1)
        #expect(harness.notes == [.relayed])
        // The frame names the client as read: the confirmed one, decoded (#150).
        guard case .prompt(_, let server, let client)? = ApprovalChannel.frame(Array((sent.first ?? "").utf8)) else {
            Issue.record("no prompt frame in \(sent)")
            return
        }
        #expect(server == ApprovalChannel.serverVersion)
        #expect(client == ApprovalChannel.confirmedClients[0])
    }

    /// A later handshake can keep a session's prompts local, never release
    /// them again.
    @Test func aLaterHandshakeCanOnlyKeepPromptsLocal() throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        harness.stdin(Self.initializeLine(clientInfo: #"{"name":"claude-code","version":"2.1.327"}"#))
        harness.stdin(RelayHarness.permissionRequest("bcdef"))
        harness.stdin(RelayHarness.initializeLine)
        harness.stdin(RelayHarness.permissionRequest("cdefg"))
        #expect(try #require(harness.link).sent.count == 1)
        #expect(harness.notes == [.relayed, .heldUnconfirmedClient, .heldUnconfirmedClient])
        // The one frame names the confirmed client; none ever names another (#150).
        let frames: [SeamFrame?] = (harness.link?.sent ?? []).map { ApprovalChannel.frame(Array($0.utf8)) }
        let request = ChannelPermissionRequest(requestID: ChannelRequestID("abcde")!, toolName: "Bash", inputPreview: #"{"command":"git status"}"#)
        let relayed: SeamFrame = .prompt(request, server: ApprovalChannel.serverVersion, client: ApprovalChannel.confirmedClients[0])
        #expect(frames == [relayed])
    }

    /// The confirmed list is exactly the one checked build: a new build joins
    /// it only after its relay has been checked again.
    @Test func theConfirmedClientsAreExactlyTheCheckedBuild() {
        #expect(ApprovalChannel.confirmedClients == [ChannelClient(name: "claude-code", version: "2.1.326")])
        #expect(ApprovalChannel.confirms(ChannelClient(name: "claude-code", version: "2.1.326")))
        #expect(!ApprovalChannel.confirms(nil))
        #expect(!ApprovalChannel.confirms(ChannelClient(name: "claude-code", version: "2.1.327")))
    }

    static let malformedRequests: [String] = [
        RelayHarness.permissionRequest("abcdl"), RelayHarness.permissionRequest("ABCDE"),
        RelayHarness.permissionRequest("abcd"), RelayHarness.permissionRequest("abcdef"),
        RelayHarness.permissionRequest("abc1e"), RelayHarness.permissionRequest("abcdé"),
        #"{"jsonrpc":"2.0","method":"notifications/claude/channel/permission_request","params":{"request_id":"abcde","tool_name":"Bash","input_preview":"{}"}}"#,
        #"{"jsonrpc":"2.0","method":"notifications/claude/channel/permission_request","params":{"request_id":"abcde","tool_name":"Bash","description":"d","input_preview":"{}","session":"s"}}"#,
        #"{"jsonrpc":"2.0","method":"notifications/claude/channel/permission_request","params":{"request_id":"abcde","tool_name":"Bash","description":"d","input_preview":{}}}"#,
        #"{"jsonrpc":"2.0","method":"notifications/claude/channel/permission_request","params":{"request_id":"abcde","tool_name":1,"description":"d","input_preview":"{}"}}"#,
        #"{"jsonrpc":"2.0","method":"notifications/claude/channel/permission_request","params":"abcde"}"#,
        #"{"jsonrpc":"2.0","method":"notifications/claude/channel/permission_request"}"#,
        #"{"jsonrpc":"2.0","id":1,"method":"notifications/claude/channel/permission_request","params":{"request_id":"abcde","tool_name":"Bash","description":"d","input_preview":"{}"}}"#,
    ]

    @Test(arguments: malformedRequests)
    func aMalformedPermissionRequestIsNeverRelayed(_ line: String) {
        let harness = RelayHarness.initialized()
        harness.stdin(line)
        #expect(harness.connectAttempts == 0, "relayed: \(line)")
        #expect(harness.emitted.allSatisfy { !$0.contains(ApprovalChannel.verdictMethod) })
    }

    @Test func aRepeatedRequestIDIsNeverRelayedAgain() throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        harness.stdin(RelayHarness.permissionRequest("abcde", preview: #"{"command":"pwd"}"#))
        #expect(try #require(harness.link).sent.count == 1)
        #expect(harness.notes == [.relayed, .heldRepeatedID])
    }

    // MARK: - Relaying a verdict (#326)

    /// The answer switch is on: the relay passes a verdict back for a
    /// request it marked as a listed command alone. Each outcome of a
    /// verdict is logged by its closed code alone.
    @Test func theAnswerSwitchIsOnForMarkedRequestsOnly() {
        #expect(ApprovalChannel.passesAnswersBack == true, "on, for marked requests only")
        #expect(ChannelNote.verdictRelayed.rawValue == "verdictRelayed", "the server's log reads relay: verdictRelayed")
        #expect(ChannelNote.verdictIgnored.rawValue == "verdictIgnored", "the server's log reads relay: verdictIgnored")
        #expect(ChannelNote.verdictNotListed.rawValue == "verdictNotListed", "the server's log reads relay: verdictNotListed")
        #expect(ChannelNote.verdictWithheld.rawValue == "verdictWithheld", "the server's log would read relay: verdictWithheld")
    }

    /// A verdict for an open, marked request gives one notification, once: a
    /// second verdict for the same request, of either kind, does nothing.
    /// The link stays, and the server still relays the next prompt and
    /// answers a ping.
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func aVerdictForAnOpenRequestIsRelayedExactlyOnce(_ verdict: ApprovalWire.Verdict) throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("qwert"))
        #expect(harness.relay.listed == [ChannelRequestID("qwert")!], "vacuity: the request is marked")
        let link = try #require(harness.link)
        link.deliver(RelayHarness.verdict("qwert", verdict))
        #expect(harness.emitted == [RelayHarness.verdictLine("qwert", verdict)])
        link.deliver(RelayHarness.verdict("qwert", verdict == .allow ? .deny : .allow))
        link.deliver(RelayHarness.verdict("qwert", verdict))
        #expect(harness.emitted.count == 1, "one-shot: a later verdict for the same request does nothing")
        #expect(harness.notes == [.relayed, .verdictRelayed, .verdictIgnored, .verdictIgnored])
        #expect(!link.closed, "a well-formed verdict for nothing open is ignored, not punished")
        #expect(harness.relay.listed.isEmpty, "the answered request's mark is gone")
        harness.stdin(RelayHarness.permissionRequest("asdfg", preview: #"{"command":"git log"}"#))
        #expect(link.sent.count == 2, "the next prompt still reaches the seam")
        harness.stdin(#"{"jsonrpc":"2.0","id":"p-1","method":"ping"}"#)
        #expect(Array(harness.emitted.dropFirst()) == [#"{"jsonrpc":"2.0","id":"p-1","result":{}}"#], "a ping is answered, and only it")
        #expect(!link.closed)
    }

    /// The link closes (the session's NapCat went away, or let it go): the
    /// requests it held stay local, and a verdict for one of them, however
    /// it arrives, answers nothing.
    @Test func aVerdictAfterTheLinkClosedAnswersNothing() throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        let link = try #require(harness.link)
        link.close()
        #expect(harness.notes == [.relayed, .seamClosed])
        link.deliver(RelayHarness.verdict("abcde", .allow))
        #expect(harness.emitted.isEmpty, "a verdict that comes after the close answers nothing")
        harness.stdin(RelayHarness.permissionRequest("bcdef"))
        let next = try #require(harness.link)
        #expect(next !== link)
        next.deliver(RelayHarness.verdict("abcde", .allow))
        #expect(harness.emitted.isEmpty, "nor on the next link")
        #expect(harness.notes == [.relayed, .seamClosed, .verdictIgnored, .relayed, .verdictIgnored])
    }

    @Test func theVerdictLineIsTheDocumentedNotification() {
        #expect(RelayHarness.verdictLine("abcde", .allow)
            == #"{"jsonrpc":"2.0","method":"notifications/claude/channel/permission","params":{"request_id":"abcde","behavior":"allow"}}"#)
        #expect(RelayHarness.verdictLine("zyxwv", .deny)
            == #"{"jsonrpc":"2.0","method":"notifications/claude/channel/permission","params":{"request_id":"zyxwv","behavior":"deny"}}"#)
    }

    /// Nothing is written and the link stays; the open request still takes
    /// its own verdict.
    @Test func aVerdictForARequestNeverRelayedIsIgnored() throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        let link = try #require(harness.link)
        link.deliver(RelayHarness.verdict("zzzzz", .allow))
        #expect(harness.emitted.isEmpty)
        #expect(!link.closed, "a well-formed verdict for nothing open is ignored, not punished")
        #expect(harness.notes == [.relayed, .verdictIgnored])
        link.deliver(RelayHarness.verdict("abcde", .deny))
        #expect(harness.emitted == [RelayHarness.verdictLine("abcde", .deny)])
    }

    /// A repeated request ID is never relayed, and its arrival drops the
    /// ID's mark (#318), so no verdict answers either request: the first
    /// verdict ends as not listed, the next as ignored, and nothing is
    /// written.
    @Test func aVerdictForARepeatedRequestIDAnswersNothing() throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        harness.stdin(RelayHarness.permissionRequest("abcde", preview: #"{"command":"pwd"}"#))
        let link = try #require(harness.link)
        link.deliver(RelayHarness.verdict("abcde", .allow))
        link.deliver(RelayHarness.verdict("abcde", .allow))
        #expect(harness.emitted.isEmpty)
        #expect(harness.notes == [.relayed, .heldRepeatedID, .verdictNotListed, .verdictIgnored])
        #expect(link.sent.count == 1 && !link.closed)
    }

    static let refusedFrames: [String] = [
        "not json",
        "",
        #"{"frame":"verdict","v":2,"request":"abcde","verdict":"yes"}"#,
        #"{"frame":"verdict","v":2,"request":"abcde","verdict":"ALLOW"}"#,
        #"{"frame":"verdict","v":1,"request":"abcde","verdict":"allow"}"#,
        #"{"frame":"verdict","v":3,"request":"abcde","verdict":"allow"}"#,
        #"{"frame":"verdict","v":"2","request":"abcde","verdict":"allow"}"#,
        #"{"frame":"verdict","v":2.0,"request":"abcde","verdict":"allow"}"#,
        #"{"frame":"verdict","v":2,"request":"abcdl","verdict":"allow"}"#,
        #"{"frame":"verdict","v":2,"request":"abcde","verdict":"allow","always":true}"#,
        #"{"frame":"verdict","v":2,"request":"abcde"}"#,
        #"{"frame":"verdict","v":2,"request":"abcde","verdict":"allow","verdict":"deny"}"#,
        #"{"frame":"prompt","v":2,"request":"abcde","tool":"Bash","preview":"{}","server":2,"client":"claude-code","clientVersion":"2.1.326"}"#,
        #"{"frame":"decision","v":2,"request":"abcde","verdict":"allow"}"#,
        #"{"jsonrpc":"2.0","method":"notifications/claude/channel/permission","params":{"request_id":"abcde","behavior":"allow"}}"#,
    ]

    /// Anything the strict reader refuses (or a prompt frame from NapCat)
    /// closes the link; the open request stays local and can no longer be
    /// answered remotely, even after a reconnect. The new link's marked
    /// request takes its own verdict.
    @Test(arguments: refusedFrames)
    func aRefusedFrameClosesTheLinkAndOpenRequestsStayLocal(_ frame: String) throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        let first = try #require(harness.link)
        first.deliver(frame)
        #expect(first.closed, "the link must close on \(frame)")
        #expect(harness.emitted.isEmpty)
        #expect(harness.notes == [.relayed, .frameRefused, .seamClosed])
        harness.stdin(RelayHarness.permissionRequest("bcdef"))
        let second = try #require(harness.link)
        #expect(second !== first, "the next prompt reconnects")
        second.deliver(RelayHarness.verdict("abcde", .allow))
        #expect(harness.emitted.isEmpty, "a request open on a closed link stays local")
        second.deliver(RelayHarness.verdict("bcdef", .allow))
        #expect(harness.emitted == [RelayHarness.verdictLine("bcdef", .allow)], "the new link's marked request takes its verdict")
        #expect(harness.notes == [.relayed, .frameRefused, .seamClosed, .relayed, .verdictIgnored, .verdictRelayed])
        #expect(!second.closed)
    }

    // MARK: - Every failure keeps the prompt local

    @Test func withoutTheSeamPromptsStayLocalAndTheNextOneRetries() throws {
        let harness = RelayHarness.initialized()
        harness.reachable = false
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        #expect(harness.connectAttempts == 1)
        #expect(harness.emitted.isEmpty)
        harness.reachable = true
        harness.stdin(RelayHarness.permissionRequest("bcdef"))
        #expect(harness.connectAttempts == 2)
        #expect(try #require(harness.link).sent.count == 1)
        #expect(harness.notes == [.heldNoSeam, .relayed])
    }

    @Test func aFailedSendKeepsThePromptLocal() throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        let link = try #require(harness.link)
        link.failSends = true
        harness.stdin(RelayHarness.permissionRequest("bcdef"))
        #expect(link.closed)
        #expect(harness.notes == [.relayed, .seamClosed, .heldSendFailed])
        link.deliver(RelayHarness.verdict("bcdef", .allow))
        #expect(harness.emitted.isEmpty)
    }

    /// A verdict frees its request's slot, marked or not; the link's close
    /// frees them all.
    @Test(arguments: [true, false])
    func atMostMaxOpenRequestsWaitForAVerdict(_ marked: Bool) throws {
        let harness = RelayHarness.initialized()
        let preview: String = marked ? #"{"command":"git status"}"# : Self.unlisted
        let ids = Self.requestIDs(ApprovalChannel.maxOpenRequests + 1)
        for id in ids { harness.stdin(RelayHarness.permissionRequest(id, preview: preview)) }
        let link = try #require(harness.link)
        #expect(link.sent.count == ApprovalChannel.maxOpenRequests)
        #expect(harness.notes.last == .heldTooManyOpen)
        link.deliver(RelayHarness.verdict(ids[0], .deny))
        harness.stdin(RelayHarness.permissionRequest("zzzzz"))
        #expect(link.sent.count == ApprovalChannel.maxOpenRequests + 1, "a verdict frees a slot")
        #expect(Array(harness.notes.suffix(2)) == [marked ? .verdictRelayed : .verdictNotListed, .relayed])
        #expect(harness.emitted == (marked ? [RelayHarness.verdictLine(ids[0], .deny)] : []))
        link.close()
        harness.stdin(RelayHarness.permissionRequest("yyyyy"))
        let next = try #require(harness.link)
        #expect(next !== link && next.sent.count == 1, "the link's close frees every slot; the next prompt reconnects")
    }

    @Test func aPromptTooLargeForAFrameStaysLocal() {
        let harness = RelayHarness.initialized()
        let content = String(repeating: "x", count: ApprovalChannel.maxFrameBytes)
        harness.stdin(RelayHarness.permissionRequest("abcde", tool: "Write", preview: #"{"content":"# + RelayHarness.quote(content) + "}"))
        #expect(harness.connectAttempts == 0)
        #expect(harness.notes == [.heldTooLarge])
    }

    /// The property: across every line Claude Code could send and every frame
    /// NapCat could send, the only verdict emitted is the one NapCat's valid
    /// frame asked for, for a request the server relayed, still held open
    /// and marked as a listed command, once; the verdicts for an unmarked
    /// open request beside it produce none.
    @Test func nothingButAValidVerdictFrameEverProducesAVerdict() throws {
        let harness = RelayHarness.initialized()
        for line in Self.silentLines + Self.malformedRequests { harness.stdin(line) }
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        for frame in Self.refusedFrames.prefix(3) { harness.link?.deliver(frame) }
        harness.stdin(RelayHarness.permissionRequest("bcdef"))
        harness.stdin(RelayHarness.permissionRequest("cdefg", preview: Self.unlisted))
        #expect(harness.relay.listed == [ChannelRequestID("bcdef")!], "vacuity: one marked and one unmarked request open")
        harness.link?.deliver(RelayHarness.verdict("zzzzz", .allow))
        harness.link?.deliver(RelayHarness.verdict("abcde", .allow))
        #expect(harness.emitted.filter { $0.contains(ApprovalChannel.verdictMethod) }.isEmpty)
        for verdict in ApprovalWire.Verdict.allCases {
            harness.link?.deliver(RelayHarness.verdict("cdefg", verdict))
            harness.link?.deliver(RelayHarness.verdict("bcdef", verdict))
        }
        let verdicts: [String] = harness.emitted.filter { $0.contains(ApprovalChannel.verdictMethod) }
        #expect(verdicts == [RelayHarness.verdictLine("bcdef", .allow)])
        #expect(harness.notes.filter { $0 == .verdictRelayed }.count == 1 && harness.notes.filter { $0 == .verdictWithheld }.isEmpty)
        #expect(harness.notes.filter { $0 == .verdictNotListed }.count == 1, "the unmarked request's first verdict, alone")
    }

    // MARK: - The server's own reading of each prompt it relays (#314)

    /// A request for `tool` with `preview`, as Claude Code sends it.
    static func prompt(_ tool: String, _ preview: String) -> ChannelPermissionRequest {
        ChannelPermissionRequest(requestID: ChannelRequestID("abcde")!, toolName: tool, inputPreview: preview)
    }

    /// A Bash preview running `command`.
    static func bash(_ command: String) -> String { #"{"command":"# + RelayHarness.quote(command) + "}" }

    /// A listed command, described as `text`.
    static func described(_ text: String) -> String {
        #"{"command":"git status","description":"# + RelayHarness.quote(text) + "}"
    }

    typealias Row = (tool: String, preview: String)

    /// Every listed command, read from the gate's own table.
    static var listedCommands: [Row] { ApprovalGate.bashCommands.map { ("Bash", bash($0)) } }

    /// A listed command with each member the Bash row allows, members in
    /// another order, and JSON whitespace.
    static let listedWithMembers: [Row] = [
        ("Bash", #"{"command":"git status","timeout":1}"#),
        ("Bash", #"{"command":"git status","timeout":600000}"#),
        ("Bash", #"{"command":"git status","description":"Show the working tree"}"#),
        ("Bash", #"{"command":"git status","run_in_background":false}"#),
        ("Bash", #"{"command":"git status","dangerouslyDisableSandbox":false}"#),
        ("Bash", #"{"description":"Run the tests","timeout":120000,"command":"make test"}"#),
        ("Bash", #"{ "command": "git status" }"#),
    ]

    /// Commands of the shell kind: none is a listed command, byte for byte.
    static let shellCommands: [String] = [
        "ls", "git status --short", "git  status", "git status ", "GIT STATUS", "git status && git diff", "git status; git diff",
        "make test | cat", "echo $HOME", "git status\ngit diff",
    ]
    static let backgroundRun: String = #"{"command":"git status","run_in_background":true}"#
    static var shellPrompts: [Row] { shellCommands.map { ("Bash", bash($0)) } + [("Bash", backgroundRun)] }

    /// Well-formed prompts for every other tool, and names that only look
    /// like Bash's.
    static let otherTools: [Row] = [
        ("Write", #"{"file_path":"/Users/someone/notes.txt","content":"hi"}"#),
        ("Edit", #"{"file_path":"/Users/someone/notes.txt","old_string":"a","new_string":"b"}"#),
        ("NotebookEdit", #"{"notebook_path":"/Users/someone/book.ipynb","new_source":"x = 1"}"#),
        ("Read", #"{"file_path":"/Users/someone/notes.txt"}"#),
        ("mcp__zz__run", #"{"command":"git status"}"#),
        ("WebFetch", #"{"command":"git status"}"#),
        ("bash", #"{"command":"git status"}"#),
        ("Bash ", #"{"command":"git status"}"#),
        ("", #"{"command":"git status"}"#),
        (String(repeating: "B", count: ApprovalGate.maxToolNameBytes + 1), #"{"command":"git status"}"#),
    ]

    /// Previews the gate cannot read, holding an unknown or out-of-range
    /// member, a placeholder or hidden text, or over a size cap.
    static var unreadablePreviews: [String] {
        var previews: [String] = [
            #"{"command":"git status""#, #"{"command":"git status"} x"#, #"{"command":"git status","command":"git status"}"#,
            "{}", #"{"command":"git status","cwd":"/Users/someone/project"}"#, #"{"command":["git status"]}"#, #"{"command":7}"#,
            #"{"command":"git status","timeout":0}"#, #"{"command":"git status","timeout":600001}"#,
            described("a\u{200B}b"),
        ]
        previews += ApprovalGate.unfaithfulMarkers.map { described("see " + $0 + " here") }
        let empty: String = described("")
        previews.append(described(String(repeating: "x", count: ApprovalGate.maxPreviewBytes + 1 - empty.utf8.count)))
        previews.append(described(String(repeating: "x", count: ApprovalGate.maxPreviewScalars + 1 - empty.unicodeScalars.count)))
        return previews
    }

    /// Listed commands the gate keeps for what they hold: a floor table's
    /// word, the relay's credential mask, the sandbox turned off.
    static let keptPreviews: [String] = [
        described("then codesign the app"), described("token [REDACTED]"),
        #"{"command":"git status","dangerouslyDisableSandbox":true}"#,
    ]

    @Test func everyListedCommandIsMarked() {
        #expect(!Self.listedCommands.isEmpty, "vacuity: the table lists commands")
        for (tool, preview) in Self.listedCommands {
            #expect(ChannelRelay.isListed(Self.prompt(tool, preview)), "\(preview)")
        }
    }

    @Test(arguments: listedWithMembers)
    func aListedCommandWithItsAllowedMembersIsMarked(_ tool: String, _ preview: String) {
        #expect(ChannelRelay.isListed(Self.prompt(tool, preview)), "\(preview)")
    }

    /// Listed alone: a command of the shell kind, which a wider set
    /// forwards, is never marked.
    @Test func theShellKindIsNeverMarked() {
        for (tool, preview) in Self.shellPrompts {
            #expect(!ChannelRelay.isListed(Self.prompt(tool, preview)), "\(preview)")
        }
        let wider = ApprovalGateOracleTests.nineSets.dropFirst().map(\.set)
        #expect(wider.count == 8, "vacuity: the eight wider sets")
        for preview in [Self.bash("ls"), Self.bash("git status --short"), Self.bash("git status && git diff"), Self.backgroundRun] {
            let forwarded: Bool = wider.contains {
                ApprovalGate.classify(toolName: "Bash", inputPreview: preview, topic: .absent, policy: $0) == .forward(.bash)
            }
            #expect(forwarded, "vacuity: a wider set forwards \(preview), so only the listed set keeps it")
        }
    }

    @Test func noOtherToolIsMarked() {
        for (tool, preview) in Self.otherTools {
            #expect(!ChannelRelay.isListed(Self.prompt(tool, preview)), "'\(tool)'")
        }
    }

    @Test func anUnreadableOversizedOrUnknownPreviewIsNeverMarked() {
        let previews: [String] = Self.unreadablePreviews
        let overBytes: Int = previews.filter { $0.utf8.count == ApprovalGate.maxPreviewBytes + 1 }.count
        let overScalars: Int = previews.filter {
            $0.unicodeScalars.count == ApprovalGate.maxPreviewScalars + 1 && $0.utf8.count <= ApprovalGate.maxPreviewBytes
        }.count
        #expect(overBytes == 1 && overScalars == 1, "vacuity: one preview past each cap")
        for preview in previews {
            #expect(!ChannelRelay.isListed(Self.prompt("Bash", preview)), "\(preview.prefix(80))")
        }
        let atCap: String = Self.described(String(repeating: "x", count: ApprovalGate.maxPreviewScalars - Self.described("").unicodeScalars.count))
        #expect(atCap.unicodeScalars.count == ApprovalGate.maxPreviewScalars, "vacuity: the control is at the cap")
        #expect(ChannelRelay.isListed(Self.prompt("Bash", atCap)), "vacuity: the same shape at the cap is marked")
    }

    @Test func aPromptTheGateKeepsForWhatItHoldsIsNeverMarked() {
        for preview in Self.keptPreviews {
            #expect(!ChannelRelay.isListed(Self.prompt("Bash", preview)), "\(preview)")
        }
        #expect(ChannelRelay.isListed(Self.prompt("Bash", Self.described("then sign the app"))), "vacuity: a neutral description is marked")
    }

    /// The reading is the gate's, under the listed commands alone with no
    /// topic; and every prompt NapCat's own reading forwards (with a topic
    /// set) is marked.
    @Test func theReadingIsTheGatesAndMarksEveryForwardOfNapCat() {
        let rows: [Row] = Self.listedCommands + Self.listedWithMembers + Self.shellPrompts + Self.otherTools
            + Self.unreadablePreviews.map { ("Bash", $0) } + Self.keptPreviews.map { ("Bash", $0) }
        let topic: ApprovalFloorTopic = .value(Array("zz-stand-in".utf8))
        var forwarded = 0
        for (tool, preview) in rows {
            let marked: Bool = ChannelRelay.isListed(Self.prompt(tool, preview))
            let gate: ApprovalClassification = ApprovalGate.classify(toolName: tool, inputPreview: preview, topic: .absent, policy: .listedOnly)
            #expect(marked == (gate == .forward(.bash)), "\(tool) \(preview.prefix(80))")
            let napcat: ApprovalClassification = ApprovalGate.classify(toolName: tool, inputPreview: preview, topic: topic, policy: .listedOnly)
            if napcat == .forward(.bash) {
                forwarded += 1
                #expect(marked, "NapCat forwards it, so it is marked: \(preview.prefix(80))")
            }
        }
        #expect(forwarded == Self.listedCommands.count + Self.listedWithMembers.count, "vacuity: \(forwarded) forwarded")
    }

    // MARK: - The mark (#314)

    static let listedID: ChannelRequestID = ChannelRequestID("abcde")!
    static let unlisted: String = #"{"command":"ls"}"#

    @Test func aListedRequestIsRelayedAsAlwaysAndMarked() throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        let link = try #require(harness.link)
        let request = ChannelPermissionRequest(requestID: Self.listedID, toolName: "Bash", inputPreview: #"{"command":"git status"}"#)
        let frame: String = try #require(ApprovalChannel.promptFrame(request, client: ApprovalChannel.confirmedClients[0]))
        #expect(link.sent == [frame], "the frame is the one relayed before the mark")
        #expect(harness.notes == [.relayed])
        #expect(harness.relay.listed == [Self.listedID])
        #expect(harness.emitted.isEmpty)
    }

    @Test(arguments: [("Write", #"{"file_path":"/Users/someone/notes.txt","content":"hi"}"#), ("Bash", #"{"command":"ls"}"#)])
    func anUnlistedRequestIsRelayedAsAlwaysAndNotMarked(_ tool: String, _ preview: String) throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("bcdef", tool: tool, preview: preview))
        let link = try #require(harness.link)
        let request = ChannelPermissionRequest(requestID: ChannelRequestID("bcdef")!, toolName: tool, inputPreview: preview)
        let frame: String = try #require(ApprovalChannel.promptFrame(request, client: ApprovalChannel.confirmedClients[0]))
        #expect(link.sent == [frame])
        #expect(harness.notes == [.relayed])
        #expect(harness.relay.listed.isEmpty)
        #expect(harness.emitted.isEmpty)
    }

    /// A request held local is never read or marked, and its notes are
    /// the ones it always had.
    @Test func aHeldRequestIsNeverMarked() throws {
        let listed: String = RelayHarness.permissionRequest("abcde")
        let early = RelayHarness()
        early.stdin(listed)
        #expect(early.notes == [.heldBeforeInitialize])
        #expect(early.relay.listed.isEmpty, "before the handshake")
        let stranger = RelayHarness()
        stranger.stdin(Self.initializeLine(clientInfo: nil))
        stranger.stdin(listed)
        #expect(stranger.notes == [.heldUnconfirmedClient])
        #expect(stranger.relay.listed.isEmpty, "an unconfirmed client")
        let alone = RelayHarness.initialized()
        alone.reachable = false
        alone.stdin(listed)
        #expect(alone.notes == [.heldNoSeam])
        #expect(alone.relay.listed.isEmpty, "no seam")
        let large = RelayHarness.initialized()
        large.stdin(listed)
        large.stdin(RelayHarness.permissionRequest("bcdef", preview: Self.described(String(repeating: "x", count: ApprovalChannel.maxFrameBytes))))
        #expect(large.notes == [.relayed, .heldTooLarge])
        #expect(large.relay.listed == [Self.listedID], "too large for a frame")
        let failing = RelayHarness.initialized()
        failing.stdin(RelayHarness.permissionRequest("bcdef", preview: Self.unlisted))
        let failingLink = try #require(failing.link)
        failingLink.failSends = true
        failing.stdin(listed)
        #expect(failing.notes == [.relayed, .seamClosed, .heldSendFailed])
        #expect(failing.relay.listed.isEmpty, "a failed send")
        let full = RelayHarness.initialized()
        let ids: [String] = Self.requestIDs(ApprovalChannel.maxOpenRequests + 1)
        for id in ids.dropLast() { full.stdin(RelayHarness.permissionRequest(id, preview: Self.unlisted)) }
        let last: String = try #require(ids.last)
        full.stdin(RelayHarness.permissionRequest(last))
        #expect(full.notes.last == .heldTooManyOpen)
        #expect(full.relay.listed.isEmpty, "past the most open requests")
    }

    /// A request whose ID repeats is held (#318): nothing is relayed for
    /// it, and the ID's mark is dropped, whatever either prompt holds; a
    /// repeat of an unmarked request marks nothing. The first request stays
    /// open, unmarked: its first verdict ends as not listed, the next as
    /// ignored, and nothing is written (#326).
    @Test(arguments: [#"{"command":"git status"}"#, #"{"command":"ls"}"#, #"{"command":"make test"}"#])
    func aRepeatedIDDropsTheMark(_ repeated: String) throws {
        let listedFirst = RelayHarness.initialized()
        listedFirst.stdin(RelayHarness.permissionRequest("abcde"))
        #expect(listedFirst.relay.listed == [Self.listedID], "vacuity: the first request is marked")
        listedFirst.stdin(RelayHarness.permissionRequest("abcde", preview: repeated))
        let link = try #require(listedFirst.link)
        #expect(link.sent.count == 1, "nothing is relayed for the repeat")
        #expect(listedFirst.notes == [.relayed, .heldRepeatedID])
        #expect(listedFirst.relay.listed.isEmpty, "the repeat drops the mark")
        for verdict in ApprovalWire.Verdict.allCases { link.deliver(RelayHarness.verdict("abcde", verdict)) }
        #expect(listedFirst.emitted.isEmpty, "no answer is written to Claude Code")
        #expect(listedFirst.notes == [.relayed, .heldRepeatedID, .verdictNotListed, .verdictIgnored])
        #expect(!link.closed && listedFirst.relay.listed.isEmpty)
        let unlistedFirst = RelayHarness.initialized()
        unlistedFirst.stdin(RelayHarness.permissionRequest("abcde", preview: Self.unlisted))
        unlistedFirst.stdin(RelayHarness.permissionRequest("abcde", preview: repeated))
        #expect(unlistedFirst.notes == [.relayed, .heldRepeatedID])
        #expect(unlistedFirst.relay.listed.isEmpty, "a repeat of an unmarked request marks nothing")
        #expect(try #require(unlistedFirst.link).sent.count == 1)
    }

    /// A repeat drops its own ID's mark alone, whichever request came first;
    /// a fresh request after it is marked as always.
    @Test func aRepeatDropsOnlyItsOwnIDsMarkInEitherOrder() {
        let other: ChannelRequestID = ChannelRequestID("bcdef")!
        for order in [["abcde", "bcdef"], ["bcdef", "abcde"]] {
            let harness = RelayHarness.initialized()
            for id in order { harness.stdin(RelayHarness.permissionRequest(id)) }
            #expect(harness.relay.listed == [Self.listedID, other], "vacuity: both marked, \(order)")
            harness.stdin(RelayHarness.permissionRequest("abcde", preview: Self.unlisted))
            #expect(harness.relay.listed == [other], "only the repeated ID's mark goes, \(order)")
            harness.stdin(RelayHarness.permissionRequest("cdefg"))
            #expect(harness.relay.listed == [other, ChannelRequestID("cdefg")!], "a fresh request is marked, \(order)")
            #expect(harness.notes == [.relayed, .relayed, .heldRepeatedID, .relayed])
        }
    }

    /// A repeat, the link's close, then a fresh request on a new link and
    /// the same ID once more: the fresh request is marked as always, and
    /// the ID that repeated is held again and marks nothing.
    @Test func aRepeatedIDStaysUnmarkedOnANewLink() throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        let first = try #require(harness.link)
        #expect(harness.relay.listed.isEmpty)
        first.close()
        harness.stdin(RelayHarness.permissionRequest("bcdef", preview: Self.bash("swift build")))
        let second = try #require(harness.link)
        #expect(second !== first, "the fresh request reconnects")
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        #expect(second.sent.count == 1, "nothing is relayed for the ID that repeated")
        #expect(harness.relay.listed == [ChannelRequestID("bcdef")!], "only the fresh request is marked")
        #expect(harness.notes == [.relayed, .heldRepeatedID, .seamClosed, .relayed, .heldRepeatedID])
    }

    /// A marked request, a later handshake naming an unconfirmed client,
    /// then the same ID again (#318): its ID has arrived before, so it is
    /// held as a repeat and its mark is gone; another marked request keeps
    /// its own, and nothing is relayed or written: the ID's verdicts end as
    /// not listed, then ignored (#326). A fresh ID after that handshake
    /// is held for the client, as always.
    @Test(arguments: [#"{"command":"git status"}"#, #"{"command":"ls"}"#])
    func aMarkedIDAfterAnUnconfirmedHandshakeIsHeldAsARepeat(_ repeated: String) throws {
        let other: ChannelRequestID = ChannelRequestID("bcdef")!
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        harness.stdin(RelayHarness.permissionRequest("bcdef", preview: Self.bash("make test")))
        #expect(harness.relay.listed == [Self.listedID, other], "vacuity: both marked")
        harness.stdin(Self.initializeLine(clientInfo: #"{"name":"claude-code","version":"2.1.327"}"#))
        harness.emitted.removeAll()
        harness.stdin(RelayHarness.permissionRequest("abcde", preview: repeated))
        #expect(harness.notes == [.relayed, .relayed, .heldRepeatedID], "held as a repeat")
        #expect(harness.relay.listed == [other], "the ID's mark is gone; the other request keeps its own")
        harness.stdin(RelayHarness.permissionRequest("cdefg"))
        #expect(harness.notes.last == .heldUnconfirmedClient, "a fresh ID is held for the client")
        let link = try #require(harness.link)
        #expect(link.sent.count == 2 && !link.closed, "nothing is relayed for either")
        for verdict in ApprovalWire.Verdict.allCases { link.deliver(RelayHarness.verdict("abcde", verdict)) }
        #expect(harness.emitted.isEmpty, "no answer is written to Claude Code")
        #expect(harness.notes == [.relayed, .relayed, .heldRepeatedID, .heldUnconfirmedClient, .verdictNotListed, .verdictIgnored])
        #expect(harness.relay.listed == [other])
    }

    /// An ID first held before the handshake (#318): once the handshake
    /// names the confirmed client, the same ID has arrived before, so it is
    /// held as a repeat, whatever its prompt holds. Nothing is relayed or
    /// marked for it and the seam is not reached; a fresh listed request
    /// after it is relayed and marked as always. The ID was never relayed,
    /// so its verdicts are ignored (#326).
    @Test(arguments: [#"{"command":"git status"}"#, #"{"command":"ls"}"#, #"{"command":"make test"}"#])
    func anIDFirstHeldBeforeTheHandshakeIsHeldAsARepeatAfterIt(_ repeated: String) throws {
        let harness = RelayHarness()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        harness.stdin(RelayHarness.permissionRequest("abcde", preview: repeated))
        #expect(harness.notes == [.heldBeforeInitialize, .heldRepeatedID], "before the handshake too")
        harness.stdin(RelayHarness.initializeLine)
        harness.emitted.removeAll()
        harness.stdin(RelayHarness.permissionRequest("abcde", preview: repeated))
        #expect(harness.notes == [.heldBeforeInitialize, .heldRepeatedID, .heldRepeatedID], "held as a repeat after it")
        #expect(harness.connectAttempts == 0 && harness.links.isEmpty, "nothing is relayed for it")
        #expect(harness.relay.listed.isEmpty, "and nothing is marked")
        harness.stdin(RelayHarness.permissionRequest("bcdef", preview: Self.bash("swift build")))
        let link = try #require(harness.link)
        let request = ChannelPermissionRequest(requestID: ChannelRequestID("bcdef")!, toolName: "Bash", inputPreview: Self.bash("swift build"))
        let frame: String = try #require(ApprovalChannel.promptFrame(request, client: ApprovalChannel.confirmedClients[0]))
        #expect(link.sent == [frame], "only the fresh request is relayed")
        #expect(harness.relay.listed == [ChannelRequestID("bcdef")!], "and marked")
        for verdict in ApprovalWire.Verdict.allCases { link.deliver(RelayHarness.verdict("abcde", verdict)) }
        #expect(harness.emitted.isEmpty, "no answer is written to Claude Code")
        #expect(harness.notes == [.heldBeforeInitialize, .heldRepeatedID, .heldRepeatedID, .relayed, .verdictIgnored, .verdictIgnored])
    }

    /// Each other branch that holds a request (#318): before the handshake,
    /// for an unconfirmed client, past the most open requests, too large
    /// for a frame, with no seam, after a failed send. The held request is
    /// its ID's first arrival and keeps that branch's note; it is not
    /// marked and takes no other request's mark (only the link's close
    /// clears them). Its ID once more has arrived before, so it is held as
    /// a repeat: nothing is relayed for it and it stays unmarked.
    @Test(arguments: [ChannelNote.heldBeforeInitialize, .heldUnconfirmedClient, .heldTooManyOpen, .heldTooLarge, .heldNoSeam, .heldSendFailed])
    func aRequestHeldByAnotherBranchTakesNoMarkAndItsIDIsThenARepeat(_ branch: ChannelNote) throws {
        let held: String = "bcdef"
        let early: Bool = branch == .heldBeforeInitialize || branch == .heldUnconfirmedClient
        let harness: RelayHarness = early ? RelayHarness() : RelayHarness.initialized()
        if !early && branch != .heldNoSeam {
            harness.stdin(RelayHarness.permissionRequest("abcde"))
            #expect(harness.relay.listed == [Self.listedID], "vacuity: a marked request first, \(branch)")
        }
        switch branch {
        case .heldUnconfirmedClient:
            harness.stdin(Self.initializeLine(clientInfo: #"{"name":"claude-code","version":"2.1.327"}"#))
            harness.stdin(RelayHarness.permissionRequest(held))
            harness.stdin(RelayHarness.initializeLine)
        case .heldTooManyOpen:
            for id in Self.requestIDs(ApprovalChannel.maxOpenRequests - 1) {
                harness.stdin(RelayHarness.permissionRequest(id, preview: Self.unlisted))
            }
            harness.stdin(RelayHarness.permissionRequest(held))
        case .heldTooLarge:
            let large: String = Self.described(String(repeating: "x", count: ApprovalChannel.maxFrameBytes))
            harness.stdin(RelayHarness.permissionRequest(held, preview: large))
        case .heldNoSeam:
            harness.reachable = false
            harness.stdin(RelayHarness.permissionRequest(held))
            harness.reachable = true
        case .heldSendFailed:
            harness.link?.failSends = true
            harness.stdin(RelayHarness.permissionRequest(held))
        default:
            harness.stdin(RelayHarness.permissionRequest(held))
            harness.stdin(RelayHarness.initializeLine)
        }
        #expect(harness.notes.last == branch, "held as \(branch): \(harness.notes)")
        #expect(harness.notes.filter { $0 == branch }.count == 1, "\(branch): one first arrival")
        let kept: Set<ChannelRequestID> = branch == .heldTooManyOpen || branch == .heldTooLarge ? [Self.listedID] : []
        #expect(harness.relay.listed == kept, "\(branch): the held request is not marked and takes no other mark")
        let sent: Int = harness.links.map { $0.sent.count }.reduce(0, +)
        let attempts: Int = harness.connectAttempts
        harness.stdin(RelayHarness.permissionRequest(held))
        #expect(harness.notes.last == .heldRepeatedID, "\(branch): the same ID once more is held as a repeat")
        #expect(harness.links.map { $0.sent.count }.reduce(0, +) == sent && harness.connectAttempts == attempts,
                "\(branch): nothing is relayed for it")
        #expect(harness.relay.listed == kept, "\(branch): the same ID once more stays unmarked")
        #expect(harness.emitted.filter { $0.contains(ApprovalChannel.verdictMethod) }.isEmpty)
    }

    /// The drop and the record come before every other guard and the mark
    /// after the send (#318): a first, fresh, listed request is still
    /// relayed and marked, and so is every fresh listed request after it.
    @Test(arguments: ["git status", "make test", "swift build"])
    func aFreshListedRequestIsStillMarked(_ command: String) throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde", preview: Self.bash(command)))
        #expect(harness.notes == [.relayed])
        #expect(harness.relay.listed == [Self.listedID], "the first request is marked")
        let ids: [String] = Self.requestIDs(3)
        for id in ids { harness.stdin(RelayHarness.permissionRequest(id, preview: Self.bash(command))) }
        let all: Set<ChannelRequestID> = Set(ids.compactMap { ChannelRequestID($0) }).union([Self.listedID])
        #expect(all.count == 4, "vacuity: four fresh IDs")
        #expect(harness.relay.listed == all, "and so is every fresh one after it")
        #expect(try #require(harness.link).sent.count == 4)
        #expect(harness.notes == [.relayed, .relayed, .relayed, .relayed])
    }

    /// The link's close clears every mark with the open requests, whether
    /// it closes itself or a refused frame closes it.
    @Test func theLinksCloseClearsEveryMark() throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        harness.stdin(RelayHarness.permissionRequest("bcdef", preview: Self.bash("make test")))
        let first = try #require(harness.link)
        #expect(harness.relay.listed.count == 2, "vacuity: two marked requests")
        first.close()
        #expect(harness.relay.listed.isEmpty)
        #expect(harness.notes == [.relayed, .relayed, .seamClosed])
        harness.stdin(RelayHarness.permissionRequest("cdefg", preview: Self.bash("swift test")))
        let second = try #require(harness.link)
        #expect(second !== first, "the next prompt reconnects")
        #expect(harness.relay.listed == [ChannelRequestID("cdefg")!], "only the new request is marked")
        second.deliver("not json")
        #expect(second.closed && harness.relay.listed.isEmpty, "a refused frame's close clears the marks too")
    }

    /// A marked and an unmarked request open together (#326): `allow`
    /// and `deny` for each. The marked one is answered once; the unmarked
    /// one is never answered, its first verdict ends as not listed and is
    /// no longer open. The link stays, and the server still relays and
    /// answers a ping.
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func aMarkedAndAnUnmarkedRequestOpenTogether(_ verdict: ApprovalWire.Verdict) throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        harness.stdin(RelayHarness.permissionRequest("bcdef", preview: Self.unlisted))
        let link = try #require(harness.link)
        #expect(harness.relay.listed == [Self.listedID], "vacuity: one marked, one not")
        let other: ApprovalWire.Verdict = verdict == .allow ? .deny : .allow
        for id in ["bcdef", "abcde"] {
            link.deliver(RelayHarness.verdict(id, verdict))
            link.deliver(RelayHarness.verdict(id, other))
        }
        #expect(harness.emitted == [RelayHarness.verdictLine("abcde", verdict)], "the marked request alone is answered, once")
        #expect(harness.notes == [.relayed, .relayed, .verdictNotListed, .verdictIgnored, .verdictRelayed, .verdictIgnored])
        #expect(harness.relay.listed.isEmpty)
        #expect(!link.closed)
        harness.stdin(RelayHarness.permissionRequest("cdefg"))
        #expect(link.sent.count == 3, "the next prompt still reaches the seam")
        harness.stdin(#"{"jsonrpc":"2.0","id":"p-1","method":"ping"}"#)
        #expect(Array(harness.emitted.dropFirst()) == [#"{"jsonrpc":"2.0","id":"p-1","result":{}}"#], "a ping is answered, and only it")
    }

    /// The property, with a marked and an unmarked request open each round:
    /// across every line Claude Code could send and every frame NapCat could
    /// send, verdicts for both among them, each round's marked request is
    /// answered once, with its round's first verdict, and its unmarked one
    /// never; no verdict marks a request.
    @Test func everyRoundAnswersItsMarkedRequestOnceAndItsUnmarkedOneNever() throws {
        let harness = RelayHarness.initialized()
        for line in Self.silentLines + Self.malformedRequests { harness.stdin(line) }
        let frames: [String?] = Self.refusedFrames.map { $0 } + [nil]
        let ids: [String] = Self.requestIDs(2 * frames.count)
        var expected: [String] = []
        for (round, frame) in frames.enumerated() {
            let marked: String = ids[2 * round]
            let unmarked: String = ids[2 * round + 1]
            harness.stdin(RelayHarness.permissionRequest(marked))
            harness.stdin(RelayHarness.permissionRequest(unmarked, preview: Self.unlisted))
            #expect(harness.relay.listed == [ChannelRequestID(marked)!], "vacuity: round \(round) marks one of its two")
            for verdict in ApprovalWire.Verdict.allCases {
                for id in [unmarked, marked] { harness.link?.deliver(RelayHarness.verdict(id, verdict)) }
            }
            expected.append(RelayHarness.verdictLine(marked, ApprovalWire.Verdict.allCases[0]))
            #expect(harness.relay.listed.isEmpty, "round \(round): no verdict marks a request")
            if let frame { harness.link?.deliver(frame) }
        }
        #expect(harness.emitted.filter { $0.contains(ApprovalChannel.verdictMethod) } == expected)
        #expect(harness.notes.filter { $0 == .verdictRelayed }.count == frames.count)
        #expect(harness.notes.filter { $0 == .verdictNotListed }.count == frames.count)
        #expect(harness.notes.filter { $0 == .verdictWithheld }.isEmpty)
    }

    // MARK: - An unmarked request is never answered (#326)

    /// One request the server's reading does not mark, by kind.
    struct UnmarkedRow: Sendable, CustomTestStringConvertible {
        let note: String
        let tool: String
        let preview: String
        var testDescription: String { note }
    }

    /// Other tools; the shell kind; listed commands the gate keeps for what
    /// they hold; and previews the gate cannot read or finds too large.
    static var unmarkedRows: [UnmarkedRow] {
        let empty: String = described("")
        return [
            UnmarkedRow(note: "a Write", tool: "Write", preview: #"{"file_path":"/Users/someone/notes.txt","content":"hi"}"#),
            UnmarkedRow(note: "a Read", tool: "Read", preview: #"{"file_path":"/Users/someone/notes.txt"}"#),
            UnmarkedRow(note: "an MCP tool", tool: "mcp__zz__run", preview: #"{"command":"git status"}"#),
            UnmarkedRow(note: "an unknown tool", tool: "WebFetch", preview: #"{"command":"git status"}"#),
            UnmarkedRow(note: "ls", tool: "Bash", preview: bash("ls")),
            UnmarkedRow(note: "git status --short", tool: "Bash", preview: bash("git status --short")),
            UnmarkedRow(note: "git status && git diff", tool: "Bash", preview: bash("git status && git diff")),
            UnmarkedRow(note: "a background run", tool: "Bash", preview: backgroundRun),
            UnmarkedRow(note: "a floor word in the description", tool: "Bash", preview: described("then codesign the app")),
            UnmarkedRow(note: "the credential mask", tool: "Bash", preview: described("token [REDACTED]")),
            UnmarkedRow(note: "an unsandboxed run", tool: "Bash", preview: #"{"command":"git status","dangerouslyDisableSandbox":true}"#),
            UnmarkedRow(note: "a preview over the gate's size cap", tool: "Bash",
                        preview: described(String(repeating: "x", count: ApprovalGate.maxPreviewBytes + 1 - empty.utf8.count))),
            UnmarkedRow(note: "an unparseable preview", tool: "Bash", preview: #"{"command":"git status""#),
        ]
    }

    /// Each unmarked request is relayed as always; a verdict for it gives
    /// nothing, ends as not listed, and the request is no longer open (the
    /// next verdict is ignored). The link stays, and a marked request open
    /// beside it still takes its own verdict.
    @Test(arguments: unmarkedRows, ApprovalWire.Verdict.allCases)
    func aVerdictForAnUnmarkedOpenRequestAnswersNothing(_ row: UnmarkedRow, _ verdict: ApprovalWire.Verdict) throws {
        #expect(!ChannelRelay.isListed(Self.prompt(row.tool, row.preview)), "vacuity: \(row.note) is not marked")
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde", tool: row.tool, preview: row.preview))
        harness.stdin(RelayHarness.permissionRequest("bcdef"))
        let link = try #require(harness.link)
        #expect(link.sent.count == 2, "both are relayed: \(row.note)")
        #expect(harness.relay.listed == [ChannelRequestID("bcdef")!], "the marked one alone: \(row.note)")
        link.deliver(RelayHarness.verdict("abcde", verdict))
        #expect(harness.emitted.isEmpty, "nothing is written to Claude Code: \(row.note)")
        #expect(harness.notes == [.relayed, .relayed, .verdictNotListed], "\(row.note)")
        link.deliver(RelayHarness.verdict("abcde", verdict == .allow ? .deny : .allow))
        #expect(harness.notes.last == .verdictIgnored, "no longer open: \(row.note)")
        #expect(harness.emitted.isEmpty && !link.closed)
        link.deliver(RelayHarness.verdict("bcdef", verdict))
        #expect(harness.emitted == [RelayHarness.verdictLine("bcdef", verdict)], "the marked request beside it takes its own: \(row.note)")
    }

    // MARK: - Repeated IDs, with the switch on (#318, #326)

    /// An unmarked request, then its ID again with a listed command: the
    /// repeat is held and marks nothing, so the verdict ends as not listed.
    /// A marked request, then its ID again: the same. A repeat drops only
    /// its own ID's mark, in either order: the other marked request is
    /// answered once.
    @Test func aRepeatedIDIsNeverAnsweredAndTheOtherMarkedRequestIs() throws {
        let unmarkedFirst = RelayHarness.initialized()
        unmarkedFirst.stdin(RelayHarness.permissionRequest("abcde", preview: Self.unlisted))
        unmarkedFirst.stdin(RelayHarness.permissionRequest("abcde"))
        let link = try #require(unmarkedFirst.link)
        link.deliver(RelayHarness.verdict("abcde", .allow))
        #expect(unmarkedFirst.emitted.isEmpty)
        #expect(unmarkedFirst.notes == [.relayed, .heldRepeatedID, .verdictNotListed])
        for order in [["abcde", "bcdef"], ["bcdef", "abcde"]] {
            let harness = RelayHarness.initialized()
            for id in order { harness.stdin(RelayHarness.permissionRequest(id)) }
            harness.stdin(RelayHarness.permissionRequest("abcde", preview: Self.unlisted))
            let shared = try #require(harness.link)
            shared.deliver(RelayHarness.verdict("abcde", .allow))
            shared.deliver(RelayHarness.verdict("bcdef", .deny))
            #expect(harness.emitted == [RelayHarness.verdictLine("bcdef", .deny)], "order \(order)")
            #expect(harness.notes == [.relayed, .relayed, .heldRepeatedID, .verdictNotListed, .verdictRelayed], "order \(order)")
        }
    }

    /// A repeat, the link's close, then a fresh request on a new link and
    /// the same ID once more: the fresh request is answered once, and the
    /// repeated ID is held again and its verdict is ignored.
    @Test func aRepeatThenACloseThenTheSameIDOnANewLink() throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        let first = try #require(harness.link)
        first.close()
        harness.stdin(RelayHarness.permissionRequest("bcdef"))
        let second = try #require(harness.link)
        #expect(second !== first)
        harness.stdin(RelayHarness.permissionRequest("abcde"))
        second.deliver(RelayHarness.verdict("abcde", .allow))
        second.deliver(RelayHarness.verdict("bcdef", .allow))
        #expect(second.sent.count == 1)
        #expect(harness.emitted == [RelayHarness.verdictLine("bcdef", .allow)])
        #expect(harness.notes == [.relayed, .heldRepeatedID, .seamClosed, .relayed, .heldRepeatedID, .verdictIgnored, .verdictRelayed])
    }

    /// Each other branch that holds a request (#318): the held ID is never
    /// answered (it is not open: its verdict is ignored), its ID once more is
    /// held as a repeat, and a marked request answered beside it is answered
    /// once.
    @Test(arguments: [ChannelNote.heldBeforeInitialize, .heldUnconfirmedClient, .heldTooManyOpen, .heldTooLarge, .heldNoSeam, .heldSendFailed])
    func aRequestHeldByAnotherBranchIsNeverAnswered(_ branch: ChannelNote) throws {
        let held: String = "bcdef"
        switch branch {
        case .heldBeforeInitialize:
            let harness = RelayHarness()
            harness.stdin(RelayHarness.permissionRequest(held))
            harness.stdin(RelayHarness.initializeLine)
            harness.emitted.removeAll()
            harness.stdin(RelayHarness.permissionRequest(held))
            #expect(harness.links.isEmpty && harness.connectAttempts == 0)
            harness.stdin(RelayHarness.permissionRequest("cdefg"))
            let link = try #require(harness.link)
            link.deliver(RelayHarness.verdict(held, .allow))
            link.deliver(RelayHarness.verdict("cdefg", .deny))
            #expect(harness.emitted == [RelayHarness.verdictLine("cdefg", .deny)])
            #expect(harness.notes == [.heldBeforeInitialize, .heldRepeatedID, .relayed, .verdictIgnored, .verdictRelayed])
            #expect(link.sent.count == 1)
        case .heldUnconfirmedClient:
            let harness = RelayHarness()
            harness.stdin(Self.initializeLine(clientInfo: #"{"name":"claude-code","version":"2.1.327"}"#))
            harness.stdin(RelayHarness.permissionRequest(held))
            harness.stdin(RelayHarness.initializeLine)
            harness.stdin(RelayHarness.permissionRequest(held))
            harness.stdin(RelayHarness.permissionRequest("cdefg"))
            #expect(harness.notes == [.heldUnconfirmedClient, .heldRepeatedID, .heldUnconfirmedClient])
            #expect(harness.links.isEmpty && harness.connectAttempts == 0)
            #expect(harness.emitted.filter { $0.contains(ApprovalChannel.verdictMethod) }.isEmpty)
        case .heldTooManyOpen, .heldTooLarge:
            let harness = RelayHarness.initialized()
            harness.stdin(RelayHarness.permissionRequest("abcde"))
            if branch == .heldTooManyOpen {
                for id in Self.requestIDs(ApprovalChannel.maxOpenRequests - 1) {
                    harness.stdin(RelayHarness.permissionRequest(id, preview: Self.unlisted))
                }
                harness.stdin(RelayHarness.permissionRequest(held))
            } else {
                let large: String = Self.described(String(repeating: "x", count: ApprovalChannel.maxFrameBytes))
                harness.stdin(RelayHarness.permissionRequest(held, preview: large))
            }
            #expect(harness.notes.last == branch)
            harness.stdin(RelayHarness.permissionRequest(held))
            #expect(harness.notes.last == .heldRepeatedID, "\(branch)")
            let link = try #require(harness.link)
            link.deliver(RelayHarness.verdict(held, .allow))
            #expect(harness.notes.last == .verdictIgnored, "\(branch)")
            link.deliver(RelayHarness.verdict("abcde", .deny))
            #expect(harness.notes.last == .verdictRelayed, "\(branch)")
            #expect(harness.emitted == [RelayHarness.verdictLine("abcde", .deny)], "\(branch)")
        case .heldNoSeam:
            let harness = RelayHarness.initialized()
            harness.reachable = false
            harness.stdin(RelayHarness.permissionRequest(held))
            harness.reachable = true
            harness.stdin(RelayHarness.permissionRequest(held))
            harness.stdin(RelayHarness.permissionRequest("cdefg"))
            let link = try #require(harness.link)
            link.deliver(RelayHarness.verdict(held, .allow))
            link.deliver(RelayHarness.verdict("cdefg", .allow))
            #expect(harness.notes == [.heldNoSeam, .heldRepeatedID, .relayed, .verdictIgnored, .verdictRelayed])
            #expect(link.sent.count == 1)
            #expect(harness.emitted == [RelayHarness.verdictLine("cdefg", .allow)])
        default:
            let harness = RelayHarness.initialized()
            harness.stdin(RelayHarness.permissionRequest("abcde"))
            let first = try #require(harness.link)
            first.failSends = true
            harness.stdin(RelayHarness.permissionRequest(held))
            harness.stdin(RelayHarness.permissionRequest(held))
            harness.stdin(RelayHarness.permissionRequest("cdefg"))
            let second = try #require(harness.link)
            #expect(second !== first)
            #expect(second.sent.count == 1, "only the fresh request on the new link")
            second.deliver(RelayHarness.verdict(held, .allow))
            second.deliver(RelayHarness.verdict("abcde", .allow))
            second.deliver(RelayHarness.verdict("cdefg", .deny))
            #expect(harness.notes == [.relayed, .seamClosed, .heldSendFailed, .heldRepeatedID, .relayed, .verdictIgnored, .verdictIgnored,
                                      .verdictRelayed])
            #expect(harness.emitted == [RelayHarness.verdictLine("cdefg", .deny)])
        }
    }

    /// A first, fresh, listed request is marked and answered, once.
    @Test(arguments: ["git status", "make test", "swift build"])
    func aFreshListedRequestIsAnsweredOnce(_ command: String) throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("abcde", preview: Self.bash(command)))
        let link = try #require(harness.link)
        link.deliver(RelayHarness.verdict("abcde", .allow))
        link.deliver(RelayHarness.verdict("abcde", .deny))
        #expect(harness.emitted == [RelayHarness.verdictLine("abcde", .allow)])
        #expect(harness.notes == [.relayed, .verdictRelayed, .verdictIgnored])
    }

    /// An ID first held before the handshake, then sent after it with any
    /// prompt: held as a repeat, no link, never relayed, and its verdict is
    /// ignored; a fresh listed request after it is answered once.
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func anIDFirstHeldBeforeTheHandshakeIsNeverAnswered(_ verdict: ApprovalWire.Verdict) throws {
        for repeated in [#"{"command":"git status"}"#, Self.unlisted, #"{"command":"make test"}"#] {
            let harness = RelayHarness()
            harness.stdin(RelayHarness.permissionRequest("abcde"))
            harness.stdin(RelayHarness.initializeLine)
            harness.emitted.removeAll()
            harness.stdin(RelayHarness.permissionRequest("abcde", preview: repeated))
            #expect(harness.relay.listed.isEmpty && harness.links.isEmpty, "repeat \(repeated)")
            harness.stdin(RelayHarness.permissionRequest("bcdef"))
            let link = try #require(harness.link)
            link.deliver(RelayHarness.verdict("abcde", verdict))
            link.deliver(RelayHarness.verdict("bcdef", verdict))
            link.deliver(RelayHarness.verdict("bcdef", verdict == .allow ? .deny : .allow))
            #expect(harness.emitted == [RelayHarness.verdictLine("bcdef", verdict)], "repeat \(repeated)")
            #expect(harness.notes == [.heldBeforeInitialize, .heldRepeatedID, .relayed, .verdictIgnored, .verdictRelayed, .verdictIgnored],
                    "repeat \(repeated)")
            #expect(link.sent.count == 1)
        }
    }

    // MARK: - No moment open and unmarked, and a model (#326)

    /// NapCat's verdict arriving inside the send of its own prompt finds the
    /// request not yet open: it is ignored. The request is then open, and
    /// marked or not as its prompt reads: a later verdict answers a listed
    /// command once and an unlisted one never.
    @Test(arguments: [true, false])
    func aVerdictInsideTheSendFindsNothingOpen(_ listed: Bool) throws {
        let harness = RelayHarness.initialized()
        harness.stdin(RelayHarness.permissionRequest("zzzzz", preview: Self.unlisted))
        let link = try #require(harness.link)
        link.duringSend = { link, _ in
            link.duringSend = nil
            link.deliver(RelayHarness.verdict("abcde", .allow))
        }
        harness.stdin(RelayHarness.permissionRequest("abcde", preview: listed ? #"{"command":"git status"}"# : Self.unlisted))
        #expect(harness.notes == [.relayed, .verdictIgnored, .relayed], "the verdict inside the send finds nothing open")
        #expect(harness.emitted.isEmpty)
        #expect(harness.relay.listed == (listed ? [Self.listedID] : []))
        link.deliver(RelayHarness.verdict("abcde", .allow))
        #expect(harness.emitted == (listed ? [RelayHarness.verdictLine("abcde", .allow)] : []))
        #expect(harness.notes.last == (listed ? .verdictRelayed : .verdictNotListed))
    }

    /// A small deterministic generator for the model run.
    struct ModelSteps {
        var state: UInt64
        mutating func below(_ bound: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(bound))
        }
    }

    static let modelListed: [Row] = [
        ("Bash", #"{"command":"git status"}"#), ("Bash", #"{"command":"make test"}"#), ("Bash", #"{"command":"npm test","timeout":5}"#),
        ("Bash", #"{"command":"git diff","description":"Show changes"}"#),
    ]
    static let modelUnlisted: [Row] = [
        ("Bash", #"{"command":"ls"}"#), ("Bash", #"{"command":"git status --short"}"#), ("Bash", backgroundRun),
        ("Write", #"{"file_path":"/Users/someone/notes.txt","content":"hi"}"#), ("Read", #"{"file_path":"/Users/someone/notes.txt"}"#),
        ("Bash", #"{"command":"git status","command":"git status"}"#), ("Bash", #"{"command":"git status""#),
        ("Bash", described("then codesign the app")), ("Bash", #"{"command":"git status","dangerouslyDisableSandbox":true}"#),
        ("mcp__zz__run", #"{"command":"git status"}"#), ("bash", #"{"command":"git status"}"#), ("Bash", bash("git status\ngit diff")),
    ]

    /// The relay against a model over random steps: requests (fresh and
    /// repeated, listed and not), verdicts (for open, answered and unknown
    /// IDs), the link's close and refused frames. In the model a request is
    /// answerable only when its ID's first arrival was relayed with a listed
    /// command and no later arrival of that ID came; every verdict the relay
    /// writes is the model's, once, and every dropped verdict for an open,
    /// unanswerable request is logged as not listed.
    @Test func theRelayMatchesAModelOverRandomSteps() {
        var steps = ModelSteps(state: 0x0315_A0A5)
        let ids: [String] = Self.requestIDs(900)
        var totalAnswered = 0
        var totalNotListed = 0
        for round in 0..<30 {
            let harness = RelayHarness.initialized()
            var fresh = 0
            var seen: [String] = []
            var open: [String: Bool] = [:]
            var expected: [String] = []
            var notListed = 0
            var linkUp = false
            for _ in 0..<500 {
                let step: Int = steps.below(10)
                if step <= 4 {
                    let repeatIt: Bool = !seen.isEmpty && steps.below(5) == 0
                    guard repeatIt || fresh < 780 else { continue }
                    let id: String = repeatIt ? seen[steps.below(seen.count)] : ids[fresh]
                    if !repeatIt { fresh += 1 }
                    let fromListed: Bool = steps.below(2) == 0
                    let pool: [Row] = fromListed ? Self.modelListed : Self.modelUnlisted
                    let (tool, preview) = pool[steps.below(pool.count)]
                    harness.stdin(RelayHarness.permissionRequest(id, tool: tool, preview: preview))
                    if seen.contains(id) {
                        if open[id] != nil { open[id] = false }
                    } else {
                        seen.append(id)
                        if open.count < ApprovalChannel.maxOpenRequests {
                            open[id] = fromListed
                            linkUp = true
                        }
                    }
                } else if step <= 7 {
                    guard linkUp, let link = harness.link else { continue }
                    let known: Bool = !seen.isEmpty && steps.below(10) < 8
                    let id: String = known ? seen[steps.below(seen.count)] : ids[800 + steps.below(100)]
                    let verdict: ApprovalWire.Verdict = steps.below(2) == 0 ? .allow : .deny
                    link.deliver(RelayHarness.verdict(id, verdict))
                    if let answerable = open.removeValue(forKey: id) {
                        if answerable { expected.append(RelayHarness.verdictLine(id, verdict)) } else { notListed += 1 }
                    }
                } else if step == 8 {
                    guard linkUp, let link = harness.link, steps.below(4) == 0 else { continue }
                    link.close()
                    open.removeAll()
                    linkUp = false
                } else {
                    guard linkUp, let link = harness.link, steps.below(6) == 0 else { continue }
                    link.deliver(#"{"frame":"verdict"}"#)
                    open.removeAll()
                    linkUp = false
                }
            }
            let written: [String] = harness.emitted.filter { $0.contains(ApprovalChannel.verdictMethod) }
            #expect(written == expected, "round \(round): the relay wrote \(written.count), the model \(expected.count)")
            #expect(harness.notes.filter { $0 == .verdictNotListed }.count == notListed, "round \(round)")
            #expect(harness.notes.filter { $0 == .verdictRelayed }.count == expected.count, "round \(round)")
            totalAnswered += expected.count
            totalNotListed += notListed
        }
        #expect(totalAnswered > 100 && totalNotListed > 100, "vacuity: \(totalAnswered) answered, \(totalNotListed) not listed")
    }

    @Test func theNotListedCodeIsClosed() {
        #expect(ChannelNote.verdictNotListed.rawValue == "verdictNotListed", "the server's log reads relay: verdictNotListed")
    }

    static func requestIDs(_ count: Int) -> [String] { IntakeHarness.requestIDs(count) }
}
