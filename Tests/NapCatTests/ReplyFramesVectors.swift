// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
@testable import NapCatWire

/// The reply link's frames as lines written by hand (#377), never made by
/// the writer: one per kind that is alike on both forms, `hello`, a reply's
/// text and a tail once per form, `result` once for `started` and once per
/// reason, and `trip` once per code. The base64url texts were made with
/// another tool. Test support only: `ReplyFramesTests` reads the table.
struct ReplyFramesVectors {
    /// A JSON escape's first two bytes, a backslash and `u`, so each escape
    /// below is spelled with its four hex digits after it.
    static let u = "\\u"

    /// The slot 00 01 ... 0f.
    static let slotBytes: [UInt8] = Array(0...15)
    static let slotHex = "000102030405060708090a0b0c0d0e0f"
    /// The digest 10 11 ... 2f.
    static let digestBytes: [UInt8] = Array(16...47)
    static let digestHex = "101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f"
    static let sessionBytes: [UInt8] = Array("abc123".utf8)
    static let label = "someproject"
    /// `a"b\c`, a line feed and U+00E9.
    static let replyTextBytes: [UInt8] = [0x61, 0x22, 0x62, 0x5C, 0x63, 0x0A, 0xC3, 0xA9]
    /// `ok`, a tab, U+1F600 and U+2028.
    static let tailTextBytes: [UInt8] = [0x6F, 0x6B, 0x09, 0xF0, 0x9F, 0x98, 0x80, 0xE2, 0x80, 0xA8]

    struct Row {
        let line: String
        /// nil: the line is alike on both forms.
        let form: ReplyFrames.Form?
        let frame: ReplyFrame

        /// The forms the line is read and written on.
        var forms: [ReplyFrames.Form] { form.map { [$0] } ?? ReplyFrames.Form.allCases }
    }

    let slot: ReplyFrames.Slot
    let digest: ReplyFrames.Digest
    let session: ReplyFrames.SessionID
    /// `hello` as the escaped form carries it (no label), and with the label.
    let hello: ReplyFrames.Hello
    let labelled: ReplyFrames.Hello
    let replyText: ReplyFrames.ReplyText
    let tailText: ReplyFrames.TailText

    init?() {
        guard let slot = ReplyFrames.Slot(Self.slotBytes), let digest = ReplyFrames.Digest(Self.digestBytes),
              let session = ReplyFrames.SessionID(Self.sessionBytes),
              let claude = ReplyFrames.ClaudeVersion(major: 2, minor: 1, patch: 336),
              let replyText = ReplyFrames.ReplyText(Self.replyTextBytes), let tailText = ReplyFrames.TailText(Self.tailTextBytes) else {
            return nil
        }
        let hello = ReplyFrames.Hello(kind: .terminal, session: session, claude: claude)
        guard let labelled = hello.stamped(label: Self.label) else { return nil }
        self.slot = slot
        self.digest = digest
        self.session = session
        self.hello = hello
        self.labelled = labelled
        self.replyText = replyText
        self.tailText = tailText
    }

    /// The pinned count of rows.
    static let rowCount = 35

    var rows: [Row] {
        let u: String = Self.u
        let alike: [Row] = [
            Row(line: #"{"frame":"tail?"}"#, form: nil, frame: .tailRequest),
            Row(line: #"{"frame":"prepare","slot":"000102030405060708090a0b0c0d0e0f","digest":"#
                + #""101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f"}"#,
                form: nil, frame: .prepare(slot: slot, digest: digest)),
            Row(line: #"{"frame":"cancel","slot":"000102030405060708090a0b0c0d0e0f"}"#, form: nil, frame: .cancel(slot: slot)),
            Row(line: #"{"frame":"bye"}"#, form: nil, frame: .bye),
            Row(line: #"{"frame":"turnEnd","session":"abc123"}"#, form: nil, frame: .turnEnd(session: session)),
            Row(line: #"{"frame":"state"}"#, form: nil, frame: .state),
            Row(line: #"{"frame":"busy"}"#, form: nil, frame: .busy),
            Row(line: #"{"frame":"local"}"#, form: nil, frame: .local),
            Row(line: #"{"frame":"command"}"#, form: nil, frame: .command),
            Row(line: #"{"frame":"stop"}"#, form: nil, frame: .stop),
            Row(line: #"{"frame":"load"}"#, form: nil, frame: .conversationSwap),
            Row(line: #"{"frame":"receive"}"#, form: nil, frame: .receive),
            Row(line: #"{"frame":"end"}"#, form: nil, frame: .end),
            Row(line: #"{"frame":"ready","slot":"000102030405060708090a0b0c0d0e0f","session":"abc123"}"#, form: nil,
                frame: .ready(slot: slot, session: session)),
            Row(line: #"{"frame":"notReady","slot":"000102030405060708090a0b0c0d0e0f"}"#, form: nil, frame: .notReady(slot: slot)),
        ]
        let results: [Row] = [
            Row(line: #"{"frame":"result","slot":"000102030405060708090a0b0c0d0e0f","outcome":"started"}"#, form: nil,
                frame: .result(slot: slot, dropped: nil)),
            Row(line: #"{"frame":"result","slot":"000102030405060708090a0b0c0d0e0f","outcome":"dropped","reason":"slot"}"#, form: nil,
                frame: .result(slot: slot, dropped: .slot)),
            Row(line: #"{"frame":"result","slot":"000102030405060708090a0b0c0d0e0f","outcome":"dropped","reason":"notClean"}"#,
                form: nil, frame: .result(slot: slot, dropped: .notClean)),
            Row(line: #"{"frame":"result","slot":"000102030405060708090a0b0c0d0e0f","outcome":"dropped","reason":"notIdle"}"#,
                form: nil, frame: .result(slot: slot, dropped: .notIdle)),
            Row(line: #"{"frame":"result","slot":"000102030405060708090a0b0c0d0e0f","outcome":"dropped","reason":"repeated"}"#,
                form: nil, frame: .result(slot: slot, dropped: .repeated)),
            Row(line: #"{"frame":"result","slot":"000102030405060708090a0b0c0d0e0f","outcome":"dropped","reason":"stale"}"#,
                form: nil, frame: .result(slot: slot, dropped: .stale)),
            Row(line: #"{"frame":"result","slot":"000102030405060708090a0b0c0d0e0f","outcome":"dropped","reason":"unsettled"}"#,
                form: nil, frame: .result(slot: slot, dropped: .unsettled)),
            Row(line: #"{"frame":"result","slot":"000102030405060708090a0b0c0d0e0f","outcome":"dropped","reason":"tripped"}"#,
                form: nil, frame: .result(slot: slot, dropped: .tripped)),
            Row(line: #"{"frame":"result","slot":"000102030405060708090a0b0c0d0e0f","outcome":"dropped","reason":"refused"}"#,
                form: nil, frame: .result(slot: slot, dropped: .refused)),
            Row(line: #"{"frame":"result","slot":"000102030405060708090a0b0c0d0e0f","outcome":"dropped","reason":"failed"}"#,
                form: nil, frame: .result(slot: slot, dropped: .failed)),
        ]
        let trips: [Row] = [
            Row(line: #"{"frame":"trip","code":"command"}"#, form: nil, frame: .trip(.command)),
            Row(line: #"{"frame":"trip","code":"kept"}"#, form: nil, frame: .trip(.kept)),
            Row(line: #"{"frame":"trip","code":"late"}"#, form: nil, frame: .trip(.late)),
            Row(line: #"{"frame":"trip","code":"mismatch"}"#, form: nil, frame: .trip(.mismatch)),
        ]
        let perForm: [Row] = [
            Row(line: #"{"frame":"hello","v":1,"kind":"terminal","session":"abc123","claude":"2.1.336","label":"someproject"}"#,
                form: .link, frame: .hello(labelled)),
            Row(line: #"{"frame":"hello","v":1,"kind":"terminal","session":"abc123","claude":"2.1.336"}"#,
                form: .escaped, frame: .hello(hello)),
            Row(line: #"{"frame":"commit","slot":"000102030405060708090a0b0c0d0e0f","text64":"YSJiXGMKw6k"}"#,
                form: .link, frame: .replyText(slot: slot, text: replyText)),
            Row(line: #"{"frame":"commit","slot":"000102030405060708090a0b0c0d0e0f","text":"a\"b\\c\n\#(u)00e9"}"#,
                form: .escaped, frame: .replyText(slot: slot, text: replyText)),
            Row(line: #"{"frame":"tail","text64":"b2sJ8J-YgOKAqA"}"#, form: .link, frame: .tail(tailText)),
            Row(line: #"{"frame":"tail","text":"ok\t\#(u)d83d\#(u)de00\#(u)2028"}"#, form: .escaped, frame: .tail(tailText)),
        ]
        return alike + results + trips + perForm
    }
}
