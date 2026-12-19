// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
@testable import NapCat
@testable import NapCatWire
import Testing

/// The reply link's frames (#377): the constants and closed lists, their
/// ties to the merged reply values, the member values, the writer against
/// lines written by hand, and the reader, which takes a line only in its one
/// spelling and otherwise answers with the first reason it is refused.
/// Every refusal names its reason. Pure: no clock, file, socket or process.
@Suite struct ReplyFramesTests {
    typealias Form = ReplyFrames.Form
    typealias Side = ReplyFrames.Side
    typealias Kind = ReplyFrames.Kind
    typealias Reading = ReplyFrames.Reading

    static let u: String = ReplyFramesVectors.u
    static let slotHex: String = ReplyFramesVectors.slotHex
    static let digestHex: String = ReplyFramesVectors.digestHex

    static func read(_ line: String, _ form: Form, _ side: Side) -> Reading {
        ReplyFrames.read(Array(line.utf8), form: form, sentBy: side)
    }

    static func read(_ bytes: [UInt8], _ form: Form, _ side: Side) -> Reading {
        ReplyFrames.read(bytes, form: form, sentBy: side)
    }

    /// Whether the reader took the line.
    static func isFrame(_ reading: Reading) -> Bool {
        if case .frame = reading { return true }
        return false
    }

    static func other(_ side: Side) -> Side {
        switch side {
        case .host: .session
        case .session: .host
        }
    }

    /// Any number up to 0x10FFFF as UTF-8 by its bit pattern, surrogates
    /// included, so ill-formed texts can be built too.
    static func utf8(_ value: UInt32) -> [UInt8] {
        if value < 0x80 { return [UInt8(value)] }
        if value < 0x800 { return [UInt8(0xC0 | value >> 6), UInt8(0x80 | value & 0x3F)] }
        if value < 0x10000 { return [UInt8(0xE0 | value >> 12), UInt8(0x80 | value >> 6 & 0x3F), UInt8(0x80 | value & 0x3F)] }
        return [UInt8(0xF0 | value >> 18), UInt8(0x80 | value >> 12 & 0x3F), UInt8(0x80 | value >> 6 & 0x3F), UInt8(0x80 | value & 0x3F)]
    }

    static func text(_ bytes: [UInt8]) -> String { String(decoding: bytes, as: UTF8.self) }

    /// One line per kind and form as its members, in order: each key and its
    /// JSON value as written. Each line is taken as it stands.
    static func pairs(_ kind: Kind, _ form: Form) -> [(key: String, value: String)] {
        let frame: (key: String, value: String) = ("frame", "\"" + kind.token + "\"")
        let slot: (key: String, value: String) = ("slot", "\"" + slotHex + "\"")
        let session: (key: String, value: String) = ("session", "\"abc123\"")
        let text: (key: String, value: String)
        switch form {
        case .link: text = ("text64", "\"YQ\"")
        case .escaped: text = ("text", "\"a\"")
        }
        switch kind {
        case .tailRequest, .bye, .state, .busy, .local, .command, .stop, .conversationSwap, .receive, .end:
            return [frame]
        case .prepare:
            return [frame, slot, ("digest", "\"" + digestHex + "\"")]
        case .replyText:
            return [frame, slot, text]
        case .cancel, .notReady:
            return [frame, slot]
        case .hello:
            let members: [(key: String, value: String)] = [frame, ("v", "1"), ("kind", "\"terminal\""), session, ("claude", "\"2.1.336\"")]
            switch form {
            case .link: return members + [("label", "\"someproject\"")]
            case .escaped: return members
            }
        case .turnEnd:
            return [frame, session]
        case .tail:
            return [frame, text]
        case .ready:
            return [frame, slot, session]
        case .result:
            return [frame, slot, ("outcome", "\"dropped\""), ("reason", "\"notIdle\"")]
        case .trip:
            return [frame, ("code", "\"kept\"")]
        }
    }

    static func object(_ pairs: [(key: String, value: String)]) -> String {
        let members: [String] = pairs.map { (pair: (key: String, value: String)) -> String in
            let name: String = "\"" + pair.key + "\":"
            return name + pair.value
        }
        return "{" + members.joined(separator: ",") + "}"
    }

    static func hello(v: String, form: Form) -> [(key: String, value: String)] {
        var members: [(key: String, value: String)] = pairs(.hello, form)
        members[1] = ("v", v)
        return members
    }

    // MARK: - Constants, lists, ties to the merged values

    @Test func theConstantsHoldTheirNumbers() throws {
        #expect(ReplyFrames.protocolVersion == 1)
        #expect(ReplyFrames.maxReplyTextByteCount == 8_192)
        #expect(ReplyFrames.maxReplyTextByteCount == ReplyTextPolicy.maxByteCount)
        #expect(ReplyFrames.maxTailTextByteCount == 16_384)
        #expect(ReplyFrames.maxShortLineByteCount == 512)
        #expect(ReplyFrames.minSessionByteCount == 1)
        #expect(ReplyFrames.maxSessionByteCount == 128)
        #expect(ReplyFrames.maxVersionPart == 99_999)
        #expect(ReplyFrames.longestLinkLine == 21_874)
        #expect(ReplyFrames.longestEscapedLine == 98_330)
        #expect(Form.link.longestLine == ReplyFrames.longestLinkLine && Form.escaped.longestLine == ReplyFrames.longestEscapedLine)
        // Each form's longest line is reached: a tail at its cap, on the link
        // form any bytes, on the escaped form control characters.
        let plain = try #require(ReplyFrames.TailText(Array(repeating: 0x61, count: 16_384)))
        let controls = try #require(ReplyFrames.TailText(Array(repeating: 0x01, count: 16_384)))
        #expect(ReplyFrames.line(.tail(plain), form: .link).utf8.count == ReplyFrames.longestLinkLine)
        #expect(ReplyFrames.line(.tail(controls), form: .escaped).utf8.count == ReplyFrames.longestEscapedLine)
        // And no seeded value's line is longer.
        var over: [String] = []
        for frame in Self.seeded {
            for form in Form.allCases where ReplyFrames.line(frame, form: form).utf8.count > form.longestLine {
                over.append("\(frame.kind) on \(form)")
            }
        }
        #expect(Self.seeded.count == 10_000 && over.isEmpty, "\(over.prefix(5))")
    }

    /// Tokens near `token`: the first letter a capital, a trailing space, a
    /// prefix and a longer word.
    static func nearTokens(_ token: String) -> [[UInt8]] {
        let bytes: [UInt8] = Array(token.utf8)
        var capital: [UInt8] = bytes
        if capital[0] >= 0x61 && capital[0] <= 0x7A { capital[0] -= 0x20 }
        return [capital, bytes + [0x20], Array(bytes.dropLast()), bytes + [0x78]]
    }

    @Test func theClosedListsArePinnedWholeAndInOrder() {
        let host: [String] = Kind.allCases.filter { $0.side == .host }.map(\.token)
        let session: [String] = Kind.allCases.filter { $0.side == .session }.map(\.token)
        #expect(host == ["tail?", "prepare", "commit", "cancel", "bye"])
        #expect(session == ["hello", "turnEnd", "state", "busy", "local", "command", "stop", "load", "receive", "end", "tail",
                            "ready", "notReady", "result", "trip"])
        #expect(Kind.allCases.map(\.token) == host + session, "the host's five first")
        #expect(host.allSatisfy { !session.contains($0) }, "no token in both kind lists")
        #expect(ReplyFrames.SessionKind.allCases.map(\.token) == ["terminal"])
        #expect(ReplyFrames.Outcome.allCases.map(\.token) == ["started", "dropped"])
        #expect(ReplyFrames.DropReason.allCases.map(\.token) == ["slot", "notClean", "notIdle", "repeated", "stale", "unsettled",
                                                                "tripped", "refused", "failed"])
        #expect(ReplyFrames.TripCode.allCases.map(\.token) == ["command", "kept", "late", "mismatch"])
        #expect(ReplyFrames.Refusal.allCases.map(\.code) == ["length", "shape", "kind", "direction", "members", "spelling"])
        // Each list reads its tokens byte for byte, and no token near one.
        for kind in Kind.allCases {
            #expect(Kind.read(Array(kind.token.utf8)) == kind)
            for near in Self.nearTokens(kind.token) { #expect(Kind.read(near) != kind, "\(Self.text(near))") }
        }
        for kind in ReplyFrames.SessionKind.allCases {
            #expect(ReplyFrames.SessionKind.read(Array(kind.token.utf8)) == kind)
            for near in Self.nearTokens(kind.token) { #expect(ReplyFrames.SessionKind.read(near) == nil, "\(Self.text(near))") }
        }
        for outcome in ReplyFrames.Outcome.allCases {
            #expect(ReplyFrames.Outcome.read(Array(outcome.token.utf8)) == outcome)
            for near in Self.nearTokens(outcome.token) { #expect(ReplyFrames.Outcome.read(near) == nil, "\(Self.text(near))") }
        }
        for reason in ReplyFrames.DropReason.allCases {
            #expect(ReplyFrames.DropReason.read(Array(reason.token.utf8)) == reason)
            for near in Self.nearTokens(reason.token) { #expect(ReplyFrames.DropReason.read(near) == nil, "\(Self.text(near))") }
        }
        for code in ReplyFrames.TripCode.allCases {
            #expect(ReplyFrames.TripCode.read(Array(code.token.utf8)) == code)
            for near in Self.nearTokens(code.token) { #expect(ReplyFrames.TripCode.read(near) == nil, "\(Self.text(near))") }
        }
    }

    @Test func theTailCapIsTheOfferGatesCap() {
        #expect(ReplyFrames.maxTailTextByteCount == ReplyOfferContext.maxTailByteCount)
    }

    @Test func theOutcomesAreTheSlotTablesResults() {
        func outcome(_ result: ReplyLinkResult) -> ReplyFrames.Outcome {
            switch result {
            case .started: .started
            case .dropped: .dropped
            }
        }
        for result in [ReplyLinkResult.started, .dropped] {
            #expect(outcome(result).token == result.rawValue)
        }
        for outcome in ReplyFrames.Outcome.allCases {
            #expect(ReplyLinkResult(rawValue: outcome.token) != nil, "\(outcome.token)")
        }
    }

    @Test func aFramesSlotIsItsOffersRecordName() throws {
        let slots: [[UInt8]] = [Array(0...15), Array(repeating: 0xFF, count: 16), Array(repeating: 0, count: 15) + [1],
                                [0x80] + Array(repeating: 0, count: 15)]
        for bytes in slots {
            let slot = try #require(ReplyFrames.Slot(bytes))
            let name: String = try #require(ReplyWire.name(of: .offer(slot: bytes)))
            let line: String = ReplyFrames.line(.cancel(slot: slot), form: .link)
            #expect(line == "{\"frame\":\"cancel\",\"slot\":\"" + name + "\"}")
            let id = try #require(ReplySlotID(hex: name))
            #expect(id.bytes == bytes)
            #expect(Self.read(line, .link, .host) == .frame(.cancel(slot: slot)))
        }
    }

    /// The slot table's local actions and withdrawals, one observe kind each.
    static func observeKind(_ action: ReplyLocalAction) -> Kind {
        switch action {
        case .prompt: .local
        case .command: .command
        case .stop: .stop
        }
    }

    static func observeKind(_ withdrawal: ReplyWithdrawal) -> Kind {
        switch withdrawal {
        case .turnStarted: .busy
        case .deliveryReceived: .receive
        case .leftIdle: .state
        case .conversationSwapped: .conversationSwap
        case .sessionEnded: .end
        }
    }

    @Test func eachLocalActionAndWithdrawalHasOneObserveKind() throws {
        let actions: [ReplyLocalAction] = [.prompt, .command, .stop]
        let withdrawals: [ReplyWithdrawal] = [.turnStarted, .deliveryReceived, .leftIdle, .conversationSwapped, .sessionEnded]
        let reached: [Kind] = actions.map(Self.observeKind) + withdrawals.map(Self.observeKind)
        let all: [Kind] = Kind.allCases
        let first = try #require(all.firstIndex(of: .turnEnd))
        let last = try #require(all.firstIndex(of: .tail))
        let below: [Kind] = Array(all[(first + 1)..<last])
        #expect(below.map(\.token) == ["state", "busy", "local", "command", "stop", "load", "receive", "end"])
        #expect(reached.count == below.count && below.allSatisfy { kind in reached.filter { $0 == kind }.count == 1 })
        // Each observe kind is its token alone.
        for kind in below {
            #expect(Self.pairs(kind, .link).count == 1 && Self.isFrame(Self.read(Self.object(Self.pairs(kind, .link)), .link, .session)))
        }
    }

    @Test func aLabelIsStampedOnlyWhenTheWireRuleAdmitsIt() throws {
        let vectors = try #require(ReplyFramesVectors())
        let labels: [String] = ["someproject", "", "a b", "a  b", " a", "a ", String(repeating: "a", count: 64),
                                String(repeating: "a", count: 65), "a\"b", "a\\b", "..", "x.y_z-(1)&+,"]
        for label in labels {
            let stamped = vectors.hello.stamped(label: label)
            #expect((stamped != nil) == ApprovalProjectLabel.admitsOnTheWire(label), "'\(label)'")
            if let stamped { #expect(stamped.label == label && stamped.session == vectors.session) }
        }
        // The normalizing rule takes these; the wire rule does not.
        for label in ["a  b", " a"] {
            #expect(ApprovalProjectLabel.accepts(label) && vectors.hello.stamped(label: label) == nil, "'\(label)'")
        }
    }

    // MARK: - Values

    @Test func valuesAreBuiltOnlyInsideTheirRules() {
        let counting: [UInt8] = Array(0...15)
        #expect(ReplyFrames.Slot(Array(counting.prefix(15))) == nil)
        #expect(ReplyFrames.Slot(counting + [16]) == nil)
        #expect(ReplyFrames.Slot(Array(repeating: 0, count: 16)) == nil)
        #expect(ReplyFrames.Slot(counting) != nil)
        #expect(ReplyFrames.Digest(Array(repeating: 1, count: 31)) == nil)
        #expect(ReplyFrames.Digest(Array(repeating: 1, count: 33)) == nil)
        #expect(ReplyFrames.Digest(Array(repeating: 0, count: 32)) != nil)
        // The session ID.
        let refusedSessions: [[UInt8]] = [[], Array(repeating: 0x61, count: 129), Array("a b".utf8), Array("a\"b".utf8),
                                          Array("a\\b".utf8), [0x61, 0x7F], [0x61, 0x80], [0x61, 0xFF], [0x61, 0x09]]
        for bytes in refusedSessions { #expect(ReplyFrames.SessionID(bytes) == nil, "\(bytes)") }
        let takenSessions: [[UInt8]] = [[0x61], Array(repeating: 0x7E, count: 128), [0x21], Array("abc-123_x.y:z".utf8)]
        for bytes in takenSessions { #expect(ReplyFrames.SessionID(bytes) != nil, "\(bytes)") }
        // The Claude Code version, part by part.
        for bad in [-1, 100_000] {
            #expect(ReplyFrames.ClaudeVersion(major: bad, minor: 1, patch: 1) == nil)
            #expect(ReplyFrames.ClaudeVersion(major: 1, minor: bad, patch: 1) == nil)
            #expect(ReplyFrames.ClaudeVersion(major: 1, minor: 1, patch: bad) == nil)
        }
        #expect(ReplyFrames.ClaudeVersion(major: 0, minor: 0, patch: 0) != nil)
        #expect(ReplyFrames.ClaudeVersion(major: 99_999, minor: 99_999, patch: 99_999) != nil)
    }

    @Test func aLabelValueIsHeldToTheWireRule() throws {
        let vectors = try #require(ReplyFramesVectors())
        for label in ["some  project", String(repeating: "a", count: 65), "a\"b"] {
            #expect(vectors.hello.stamped(label: label) == nil, "'\(label)'")
        }
        for label in ["", String(repeating: "a", count: 64)] {
            #expect(vectors.hello.stamped(label: label) != nil, "'\(label)'")
        }
    }

    /// Texts no text value takes: an overlong form, an encoded surrogate, a
    /// code point above U+10FFFF, a cut sequence, U+0000.
    static let illFormedTexts: [[UInt8]] = [[0xC0, 0x80], [0x61, 0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80], [0x61, 0xE2, 0x82],
                                            [0x00], [0x61, 0x00, 0x62]]

    @Test func textValuesHoldTheirCapsAndAreWellFormed() {
        #expect(ReplyFrames.ReplyText([0x61]) != nil)
        #expect(ReplyFrames.ReplyText(Array(repeating: 0x61, count: 8_192)) != nil)
        #expect(ReplyFrames.ReplyText([]) == nil)
        #expect(ReplyFrames.ReplyText(Array(repeating: 0x61, count: 8_193)) == nil)
        #expect(ReplyFrames.TailText([]) != nil)
        #expect(ReplyFrames.TailText(Array(repeating: 0x61, count: 16_384)) != nil)
        #expect(ReplyFrames.TailText(Array(repeating: 0x61, count: 16_385)) == nil)
        for bytes in Self.illFormedTexts {
            #expect(ReplyFrames.ReplyText(bytes) == nil, "\(bytes)")
            #expect(ReplyFrames.TailText(bytes) == nil, "\(bytes)")
        }
        // Every well-formed code point but U+0000 is taken, as it is.
        let kept: [[UInt8]] = [[0x01], [0x7F], Self.utf8(0xFFFF), Self.utf8(0x10FFFF), Self.utf8(0x2028), Self.utf8(0xFEFF)]
        for bytes in kept { #expect(ReplyFrames.ReplyText(bytes)?.bytes == bytes && ReplyFrames.TailText(bytes)?.bytes == bytes) }
    }

    // MARK: - The writer

    @Test func theWriterGivesEachHandWrittenLine() throws {
        let vectors = try #require(ReplyFramesVectors())
        let rows: [ReplyFramesVectors.Row] = vectors.rows
        #expect(rows.count == ReplyFramesVectors.rowCount)
        for row in rows {
            for form in row.forms {
                let line: String = ReplyFrames.line(row.frame, form: form)
                #expect(line == row.line, "\(row.frame.kind) on \(form)")
            }
        }
        // Every kind has a line, and only hello, a reply's text and a tail
        // have one per form.
        let kinds: [Kind] = rows.map(\.frame.kind)
        #expect(Kind.allCases.allSatisfy { kinds.contains($0) })
        let perForm: [Kind] = rows.filter { $0.form != nil }.map(\.frame.kind)
        #expect(perForm == [.hello, .hello, .replyText, .replyText, .tail, .tail])
    }

    /// A `tail` line on `form` around `value`, the text's JSON value as
    /// written.
    static func tailLine(_ value: String, _ form: Form) -> String {
        switch form {
        case .link: "{\"frame\":\"tail\",\"text64\":\"" + value + "\"}"
        case .escaped: "{\"frame\":\"tail\",\"text\":\"" + value + "\"}"
        }
    }

    static func written(_ text: [UInt8], _ form: Form) throws -> String {
        ReplyFrames.line(.tail(try #require(ReplyFrames.TailText(text))), form: form)
    }

    @Test func textsAreSpelledAsPinnedOnEachForm() throws {
        // The link form: base64url, unpadded.
        let linkTexts: [(text: [UInt8], value: String)] = [
            (Array("a".utf8), "YQ"), (Array("ab".utf8), "YWI"), (Array("abc".utf8), "YWJj"), ([], ""), (Array("~~~".utf8), "fn5-"),
            (Array("???".utf8), "Pz8_"),
        ]
        for (text, value) in linkTexts { #expect(try Self.written(text, .link) == Self.tailLine(value, .link), "\(text)") }
        // At the caps, built by repeating a unit checked by hand.
        let tailCap: [UInt8] = Array([[UInt8]](repeating: Array("abc".utf8), count: 5_461).joined()) + Array("a".utf8)
        #expect(try Self.written(tailCap, .link) == Self.tailLine(String(repeating: "YWJj", count: 5_461) + "YQ", .link))
        let replyCap: [UInt8] = Array([[UInt8]](repeating: Array("abc".utf8), count: 2_730).joined()) + Array("ab".utf8)
        let slot = try #require(ReplyFrames.Slot(ReplyFramesVectors.slotBytes))
        let replyCapLine: String = ReplyFrames.line(.replyText(slot: slot, text: try #require(ReplyFrames.ReplyText(replyCap))), form: .link)
        let commitHead: String = "{\"frame\":\"commit\",\"slot\":\"" + Self.slotHex + "\","
        let replyCapValue: String = String(repeating: "YWJj", count: 2_730) + "YWI\"}"
        #expect(replyCapLine == commitHead + "\"text64\":\"" + replyCapValue)
        // The escaped form, one line per class.
        let u: String = Self.u
        let faceHigh: String = u + "d83d"
        let lastHigh: String = u + "dbff"
        let escapedTexts: [(text: [UInt8], value: String)] = [
            ([0x22], "\\\""), ([0x5C], "\\\\"), ([0x08], "\\b"), ([0x0C], "\\f"), ([0x0A], "\\n"), ([0x0D], "\\r"), ([0x09], "\\t"),
            ([0x1B], u + "001b"), ([0x7F], u + "007f"), (Self.utf8(0xE9), u + "00e9"), (Self.utf8(0x20AC), u + "20ac"),
            (Self.utf8(0x2028), u + "2028"), (Self.utf8(0x1F600), faceHigh + u + "de00"), (Array("a/b c~".utf8), "a/b c~"),
            (Self.utf8(0xFFFF), u + "ffff"), (Self.utf8(0x10FFFF), lastHigh + u + "dfff"),
        ]
        for (text, value) in escapedTexts { #expect(try Self.written(text, .escaped) == Self.tailLine(value, .escaped), "\(text)") }
        let controls: [UInt8] = Array(repeating: 0x01, count: 16_384)
        #expect(try Self.written(controls, .escaped) == Self.tailLine(String(repeating: u + "0001", count: 16_384), .escaped))
        let accents: [UInt8] = Array([[UInt8]](repeating: Self.utf8(0xE9), count: 4_096).joined())
        let accentLine: String = ReplyFrames.line(.replyText(slot: slot, text: try #require(ReplyFrames.ReplyText(accents))), form: .escaped)
        let accentEscape: String = u + "00e9"
        let accentValue: String = String(repeating: accentEscape, count: 4_096) + "\"}"
        #expect(accentLine == commitHead + "\"text\":\"" + accentValue)
    }

    @Test func everyLineIsPrintableASCIIWithinItsCaps() throws {
        let vectors = try #require(ReplyFramesVectors())
        let longest: [ReplyFrame] = try Self.longestOfEachKind()
        #expect(Set(longest.map(\.kind.token)) == Set(Kind.allCases.filter { !$0.carriesText }.map(\.token)))
        var failures: [String] = []
        for frame in vectors.rows.map(\.frame) + longest + Self.seeded {
            for form in Form.allCases {
                let line: [UInt8] = Array(ReplyFrames.line(frame, form: form).utf8)
                if !line.allSatisfy({ $0 >= 0x20 && $0 <= 0x7E }) { failures.append("not printable ASCII: \(frame.kind) on \(form)") }
                if line.count > form.longestLine { failures.append("over the longest line: \(frame.kind) on \(form)") }
                if !frame.kind.carriesText && line.count > ReplyFrames.maxShortLineByteCount {
                    failures.append("over 512 bytes: \(frame.kind) on \(form)")
                }
                if form == .link && line.contains(0x5C) { failures.append("a backslash on the link form: \(frame.kind)") }
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(5))")
    }

    /// The longest value of each kind that carries no text.
    static func longestOfEachKind() throws -> [ReplyFrame] {
        let slot = try #require(ReplyFrames.Slot(Array(repeating: 0xFF, count: 16)))
        let digest = try #require(ReplyFrames.Digest(Array(repeating: 0xFF, count: 32)))
        let session = try #require(ReplyFrames.SessionID(Array(repeating: 0x7E, count: 128)))
        let claude = try #require(ReplyFrames.ClaudeVersion(major: 99_999, minor: 99_999, patch: 99_999))
        let hello = try #require(ReplyFrames.Hello(kind: .terminal, session: session, claude: claude)
            .stamped(label: String(repeating: "a", count: 64)))
        let longestReason = try #require(ReplyFrames.DropReason.allCases.max { $0.token.utf8.count < $1.token.utf8.count })
        let longestCode = try #require(ReplyFrames.TripCode.allCases.max { $0.token.utf8.count < $1.token.utf8.count })
        let frames: [ReplyFrame] = [.tailRequest, .prepare(slot: slot, digest: digest), .cancel(slot: slot), .bye, .hello(hello),
                                    .turnEnd(session: session), .state, .busy, .local, .command, .stop, .conversationSwap, .receive, .end,
                                    .ready(slot: slot, session: session), .notReady(slot: slot),
                                    .result(slot: slot, dropped: longestReason), .trip(longestCode)]
        #expect(ReplyFrames.line(.hello(hello), form: .link).utf8.count == 286, "the longest hello")
        return frames
    }

    // MARK: - The reader: taken

    @Test func everyHandWrittenLineReadsAsItsValue() throws {
        let vectors = try #require(ReplyFramesVectors())
        for row in vectors.rows {
            for form in row.forms {
                let reading: Reading = Self.read(row.line, form, row.frame.kind.side)
                #expect(reading == .frame(row.frame), "\(row.line) on \(form)")
                if case .frame(let frame) = reading { #expect(ReplyFrames.line(frame, form: form) == row.line) }
            }
        }
    }

    @Test func aFrameCarriedAcrossFormsKeepsItsBytes() throws {
        let vectors = try #require(ReplyFramesVectors())
        let rows: [ReplyFramesVectors.Row] = vectors.rows
        func row(_ kind: Kind, _ form: Form) throws -> String {
            try #require(rows.first { $0.frame.kind == kind && $0.form == form }).line
        }
        // A reply's text, link form to escaped form.
        guard case .frame(let reply) = Self.read(try row(.replyText, .link), .link, .host),
              case .replyText(_, let replyText) = reply else {
            Issue.record("the link form's reply line was not read")
            return
        }
        let replyEscaped: String = try row(.replyText, .escaped)
        #expect(ReplyFrames.line(reply, form: .escaped) == replyEscaped)
        #expect(replyText.bytes == ReplyFramesVectors.replyTextBytes)
        // A tail, escaped form to link form.
        guard case .frame(let tail) = Self.read(try row(.tail, .escaped), .escaped, .session),
              case .tail(let tailText) = tail else {
            Issue.record("the escaped form's tail line was not read")
            return
        }
        let tailLink: String = try row(.tail, .link)
        #expect(ReplyFrames.line(tail, form: .link) == tailLink)
        #expect(tailText.bytes == ReplyFramesVectors.tailTextBytes)
        // A hello, escaped form, stamped, to link form.
        guard case .frame(.hello(let hello)) = Self.read(try row(.hello, .escaped), .escaped, .session) else {
            Issue.record("the escaped form's hello was not read")
            return
        }
        #expect(hello.label.isEmpty)
        let stamped = try #require(hello.stamped(label: ReplyFramesVectors.label))
        let helloLink: String = try row(.hello, .link)
        let helloEscaped: String = try row(.hello, .escaped)
        #expect(ReplyFrames.line(.hello(stamped), form: .link) == helloLink)
        #expect(ReplyFrames.line(.hello(stamped), form: .escaped) == helloEscaped, "the escaped form writes no label")
        // Every other kind is one line on both forms.
        for row in rows where row.form == nil {
            #expect(ReplyFrames.line(row.frame, form: .link) == ReplyFrames.line(row.frame, form: .escaped))
        }
    }

    @Test func aHelloOfAnotherVersionGetsAnAnswerOfItsOwn() {
        for form in Form.allCases {
            for v in ["0", "2", "9999"] {
                let members: [(key: String, value: String)] = Self.hello(v: v, form: form)
                let variants: [String] = [Self.object(members), Self.object(members.filter { $0.key != "claude" }),
                                          Self.object(members + [("zz", "\"x\"")])]
                for line in variants {
                    #expect(Self.read(line, form, .session) == .anotherVersion, "\(line)")
                    #expect(Self.read(line, form, .host) == .refused(.direction), "\(line)")
                }
            }
            // What does not get it.
            let refused: [(v: String?, reason: ReplyFrames.Refusal)] = [
                ("1.0", .members), ("1e0", .members), ("-1", .members), ("\"1\"", .members), ("\"2\"", .members), ("10000", .members),
                (String(repeating: "9", count: 32), .members), (nil, .members), ("01", .shape), ("02", .shape),
            ]
            for (v, reason) in refused {
                let members: [(key: String, value: String)] = v.map { Self.hello(v: $0, form: form) }
                    ?? Self.pairs(.hello, form).filter { $0.key != "v" }
                #expect(Self.read(Self.object(members), form, .session) == .refused(reason), "v \(v ?? "missing")")
            }
            #expect(Self.read(#"{"frame":"state","v":2}"#, form, .session) == .refused(.members))
            let base: String = Self.object(Self.hello(v: "2", form: form))
            let padded: String = String(base.dropLast()) + String(repeating: " ", count: 513 - base.utf8.count) + "}"
            #expect(padded.utf8.count == 513)
            #expect(Self.read(padded, form, .session) == .refused(.length))
        }
    }

    // MARK: - The reader: refused

    @Test func aLineLongerThanItsFormsLongestIsRefusedUnread() throws {
        let plain = try #require(ReplyFrames.TailText(Array(repeating: 0x61, count: 16_384)))
        let controls = try #require(ReplyFrames.TailText(Array(repeating: 0x01, count: 16_384)))
        let lines: [(line: String, form: Form)] = [(ReplyFrames.line(.tail(plain), form: .link), .link),
                                                   (ReplyFrames.line(.tail(controls), form: .escaped), .escaped)]
        for (line, form) in lines {
            #expect(line.utf8.count == form.longestLine)
            #expect(Self.read(line, form, .session) == .frame(.tail(form == .link ? plain : controls)))
            #expect(Self.read(line + " ", form, .session) == .refused(.length))
            #expect(Self.read(" " + line, form, .session) == .refused(.length))
        }
        // A line that carries no text: 512 bytes at most.
        for form in Form.allCases {
            let hello: String = Self.object(Self.pairs(.hello, form))
            let padded: String = String(hello.dropLast()) + String(repeating: " ", count: 513 - hello.utf8.count) + "}"
            #expect(padded.utf8.count == 513)
            #expect(Self.read(padded, form, .session) == .refused(.length))
            let fits: String = String(hello.dropLast()) + String(repeating: " ", count: 512 - hello.utf8.count) + "}"
            #expect(Self.read(fits, form, .session) == .refused(.spelling), "512 bytes pass the cap")
        }
    }

    @Test func aLineThatIsNotOneStrictObjectIsRefused() {
        let quote: UInt8 = 0x22
        for form in Form.allCases {
            let textKey: String
            switch form {
            case .link: textKey = "text64"
            case .escaped: textKey = "text"
            }
            // Typed values, at most two `+` each: a longer chain is slow to
            // type-check.
            let tailFrame: [UInt8] = Array(#"{"frame":"tail","#.utf8) + [quote]
            let tailKey: [UInt8] = Array(textKey.utf8) + [quote]
            let head: [UInt8] = tailFrame + tailKey + Array(#":"a"#.utf8)
            let tabInText: [UInt8] = head + [0x09] + Array(#"b"}"#.utf8)
            let byteAfterBye: [UInt8] = Array(#"{"frame":"bye""#.utf8) + [0xFF] + Array("}".utf8)
            let byteInText: [UInt8] = head + [0xFF] + Array(#""}"#.utf8)
            let overlongInText: [UInt8] = head + [0xC0, 0x80] + Array(#""}"#.utf8)
            let lines: [[UInt8]] = [
                [], Array("[]".utf8), Array("\"bye\"".utf8), Array(#"{"frame":"bye"}{"frame":"bye"}"#.utf8),
                Array(#"{"frame":"bye"}x"#.utf8), Array(#"{"frame":"bye","frame":"bye"}"#.utf8), Array(#"{"frame":"bye""#.utf8),
                tabInText, byteAfterBye, byteInText, overlongInText,
            ]
            #expect(lines.count == 11)
            for line in lines {
                for side in Side.allCases {
                    #expect(Self.read(line, form, side) == .refused(.shape), "\(Self.text(line)) on \(form)")
                }
            }
        }
    }

    @Test func aLineNamingNoKindIsRefused() {
        let lines: [String] = [
            #"{"slot":"000102030405060708090a0b0c0d0e0f"}"#, #"{"frame":1}"#, #"{"frame":null}"#, #"{"frame":["bye"]}"#,
            #"{"frame":"nope"}"#, #"{"frame":"Hello","v":1,"kind":"terminal","session":"abc123","claude":"2.1.336"}"#,
            #"{"frame":"tail ","text":"a"}"#, #"{"frame":"Bye"}"#, #"{"frame":""}"#, "{}",
        ]
        for form in Form.allCases {
            for side in Side.allCases {
                for line in lines { #expect(Self.read(line, form, side) == .refused(.kind), "\(line)") }
            }
        }
    }

    @Test func eachKindIsRefusedFromTheOtherSide() {
        var count = 0
        for form in Form.allCases {
            for kind in Kind.allCases {
                let line: String = Self.object(Self.pairs(kind, form))
                #expect(Self.read(line, form, kind.side) != .refused(.direction))
                #expect(Self.read(line, form, Self.other(kind.side)) == .refused(.direction), "\(line) on \(form)")
                count += 1
            }
        }
        #expect(count == 40)
    }

    /// A key no line of `kind` carries, to stand in another's place.
    static func foreignKey(_ kind: Kind, _ form: Form) -> String {
        let keys: [String] = pairs(kind, form).map(\.key)
        return ["code", "session", "slot", "digest"].first { !keys.contains($0) } ?? "outcome"
    }

    @Test func theMembersMustBeExactlyTheKinds() {
        var lines: [(line: String, form: Form, side: Side)] = []
        for form in Form.allCases {
            for kind in Kind.allCases {
                let members: [(key: String, value: String)] = Self.pairs(kind, form)
                #expect(Self.isFrame(Self.read(Self.object(members), form, kind.side)), "control: \(kind) on \(form)")
                func add(_ changed: [(key: String, value: String)]) { lines.append((Self.object(changed), form, kind.side)) }
                add(members + [("zz", "\"x\"")])
                add(members + [(Self.foreignKey(kind, form), "\"x\"")])
                for index in members.indices.dropFirst() {
                    var missing = members
                    missing.remove(at: index)
                    add(missing)
                    var replaced = members
                    replaced[index] = (Self.foreignKey(kind, form), members[index].value)
                    add(replaced)
                    let isString: Bool = members[index].value.hasPrefix("\"")
                    for wrong in ["1", "null", "true", "{}", "[]"] + (isString ? [] : ["\"1\""]) where wrong != members[index].value {
                        var typed = members
                        typed[index] = (members[index].key, wrong)
                        add(typed)
                    }
                }
            }
            let slot: String = "\"slot\":\"" + Self.slotHex + "\""
            lines.append(("{\"frame\":\"result\"," + slot + ",\"outcome\":\"started\",\"reason\":\"notIdle\"}", form, .session))
            lines.append(("{\"frame\":\"result\"," + slot + ",\"outcome\":\"dropped\"}", form, .session))
            lines.append((#"{"frame":"turnEnd"}"#, form, .session))
        }
        #expect(lines.count > 300, "vacuity: \(lines.count)")
        for (line, form, side) in lines {
            #expect(Self.read(line, form, side) == .refused(.members), "\(line) on \(form)")
        }
    }

    @Test func eachMemberIsHeldToItsGrammar() {
        var lines: [(line: String, side: Side, forms: [Form])] = []
        // Slots and digests.
        for slot in [String(Self.slotHex.dropLast()), Self.slotHex + "0", Self.slotHex.uppercased(), String(repeating: "0", count: 32),
                     "g" + Self.slotHex.dropFirst()] {
            lines.append(("{\"frame\":\"cancel\",\"slot\":\"" + slot + "\"}", .host, Form.allCases))
        }
        let prepareHead: String = "{\"frame\":\"prepare\",\"slot\":\"" + Self.slotHex + "\",\"digest\":\""
        for digest in [String(Self.digestHex.dropLast()), Self.digestHex + "0", Self.digestHex.uppercased(), "g" + Self.digestHex.dropFirst()] {
            lines.append((prepareHead + digest + "\"}", .host, Form.allCases))
        }
        // Session IDs, three of them a raw code point that looks like ASCII.
        for session in ["", String(repeating: "a", count: 129), "a b", "a" + Self.text(Self.utf8(0x212A)), "a" + Self.text(Self.utf8(0x037E)),
                        "a" + Self.text(Self.utf8(0x1FEF))] {
            lines.append(("{\"frame\":\"turnEnd\",\"session\":\"" + session + "\"}", .session, Form.allCases))
        }
        // The Claude Code version, the session kind and the label.
        for form in Form.allCases {
            for claude in ["2.1", "2.1.336.1", "02.1.336", "2.1.336-beta", "v2.1.336", "2.100000.336", "2." + String(repeating: "1", count: 40) + ".336",
                           "2..336", "", "2.1.", ".1.336", "2.1.3a6", "2.1.-1"] {
                var members: [(key: String, value: String)] = Self.pairs(.hello, form)
                members[4] = ("claude", "\"" + claude + "\"")
                lines.append((Self.object(members), .session, [form]))
            }
            for kind in ["desktop", "Terminal", "terminalx", "termina", ""] {
                var members: [(key: String, value: String)] = Self.pairs(.hello, form)
                members[2] = ("kind", "\"" + kind + "\"")
                lines.append((Self.object(members), .session, [form]))
            }
        }
        for label in ["some  project", String(repeating: "a", count: 65), " some", "some ", "a\\\"b"] {
            var members: [(key: String, value: String)] = Self.pairs(.hello, .link)
            members[5] = ("label", "\"" + label + "\"")
            lines.append((Self.object(members), .session, [.link]))
        }
        // An outcome, a reason or a code off its list.
        let slot: String = "\"slot\":\"" + Self.slotHex + "\""
        lines.append(("{\"frame\":\"result\"," + slot + ",\"outcome\":\"begun\"}", .session, Form.allCases))
        lines.append(("{\"frame\":\"result\"," + slot + ",\"outcome\":\"dropped\",\"reason\":\"late\"}", .session, Form.allCases))
        lines.append(("{\"frame\":\"result\"," + slot + ",\"outcome\":\"dropped\",\"reason\":\"NotIdle\"}", .session, Form.allCases))
        lines.append((#"{"frame":"trip","code":"other"}"#, .session, Form.allCases))
        lines.append((#"{"frame":"trip","code":"Kept"}"#, .session, Form.allCases))
        for (line, side, forms) in lines {
            for form in forms { #expect(Self.read(line, form, side) == .refused(.members), "\(line) on \(form)") }
        }
    }

    @Test func textsAreHeldToTheirCapsAndForm() throws {
        let u: String = Self.u
        let slot: String = "\"slot\":\"" + Self.slotHex + "\""
        func reply(_ key: String, _ value: String) -> String {
            let head: String = "{\"frame\":\"commit\"," + slot + ",\""
            let member: String = key + "\":\"" + value
            return head + member + "\"}"
        }
        // The link form.
        let replyOver: String = String(repeating: "YWJj", count: 2_731)
        let tailOver: String = String(repeating: "YWJj", count: 5_461) + "YWI"
        let linkRefused: [(line: String, side: Side)] = [
            (Self.tailLine("YQ=", .link), .session), (Self.tailLine("Y+Q", .link), .session), (Self.tailLine("Y/Q", .link), .session),
            (Self.tailLine("Y Q", .link), .session), (reply("text64", replyOver), .host),
            (Self.tailLine("_w", .link), .session), (Self.tailLine("AA", .link), .session), (Self.tailLine("YQAA", .link), .session),
            (reply("text64", ""), .host), (reply("text64", "_w"), .host), (reply("text64", "AA"), .host),
        ]
        for (line, side) in linkRefused { #expect(Self.read(line, .link, side) == .refused(.members), "\(line.prefix(80))") }
        // A tail one byte past its cap is past the link form's longest line.
        #expect(Self.tailLine(tailOver, .link).utf8.count == ReplyFrames.longestLinkLine + 1)
        #expect(Self.read(Self.tailLine(tailOver, .link), .link, .session) == .refused(.length))
        // The escaped form.
        let escapedRefused: [(line: String, side: Side)] = [
            (Self.tailLine(String(repeating: "a", count: 16_385), .escaped), .session), (reply("text", String(repeating: "a", count: 8_193)), .host),
            (reply("text", ""), .host),
        ]
        for (line, side) in escapedRefused {
            #expect(line.utf8.count < ReplyFrames.longestEscapedLine)
            #expect(Self.read(line, .escaped, side) == .refused(.members), "\(line.prefix(80))")
        }
        // Refused one step earlier, by the strict reader.
        let high: String = u + "d83d"
        let low: String = u + "de00"
        let strictRefused: [String] = [u + "0000", "a" + high, high + "a", low, low + high, high + u + "0041"]
        for value in strictRefused {
            #expect(Self.read(Self.tailLine(value, .escaped), .escaped, .session) == .refused(.shape), "\(value)")
        }
        // Controls: a text of exactly the cap on each form, one of them long
        // when escaped.
        #expect(Self.isFrame(Self.read(Self.tailLine(String(repeating: "YWJj", count: 5_461) + "YQ", .link), .link, .session)))
        #expect(Self.isFrame(Self.read(reply("text64", String(repeating: "YWJj", count: 2_730) + "YWI"), .link, .host)))
        #expect(Self.isFrame(Self.read(Self.tailLine(String(repeating: u + "0001", count: 16_384), .escaped), .escaped, .session)))
        #expect(Self.isFrame(Self.read(reply("text", String(repeating: "a", count: 8_192)), .escaped, .host)))
    }

    @Test func onlyTheOneSpellingIsTaken() {
        let u: String = Self.u
        var lines: [(line: String, form: Form, side: Side)] = []
        for form in Form.allCases {
            for kind in Kind.allCases {
                let members: [(key: String, value: String)] = Self.pairs(kind, form)
                let line: String = Self.object(members)
                lines.append((line.replacingOccurrences(of: "\"frame\":", with: "\"frame\": "), form, kind.side))
                lines.append((" " + line, form, kind.side))
                lines.append((line + " ", form, kind.side))
                lines.append((line.replacingOccurrences(of: "\"frame\"", with: "\"fr" + u + "0061me\""), form, kind.side))
                if members.count >= 2 {
                    lines.append((line.replacingOccurrences(of: ",", with: ", "), form, kind.side))
                    var swapped = members
                    swapped.swapAt(members.count - 2, members.count - 1)
                    lines.append((Self.object(swapped), form, kind.side))
                    lines.append((Self.object(Array(members.dropFirst()) + [members[0]]), form, kind.side))
                }
            }
            lines.append((#"{"frame":"b"# + u + #"0079e"}"#, form, .host))
            lines.append((#"{"frame":"turnEnd","session":"abc"# + u + #"0031"}"#, form, .session))
            lines.append((#"{"frame":"turnEnd","session":"a\/b"}"#, form, .session))
            lines.append((#"{"frame":"hello","v":1,"kind":"terminal","session":"abc123","claude":"2.1.336","label":"some"# + u
                + #"0070roject"}"#, .link, .session))
        }
        // The escaped form's text: one spelling.
        let upperHigh: String = u + "D83D"
        let otherSpellings: [String] = ["a\\/b", u + "000a", u + "00E9", u + "0061", u + "0009", upperHigh + u + "DE00"]
        for value in otherSpellings {
            lines.append((Self.tailLine(value, .escaped), .escaped, .session))
        }
        let rawAccent: String = Self.tailLine(Self.text(Self.utf8(0xE9)), .escaped)
        let rawDelete: String = Self.tailLine(Self.text([0x7F]), .escaped)
        lines.append((rawAccent, .escaped, .session))
        lines.append((rawDelete, .escaped, .session))
        // The link form's text: one spelling.
        for value in ["YR", "YWJjZ", "A", "YWJjA"] { lines.append((Self.tailLine(value, .link), .link, .session)) }
        #expect(lines.count > 200, "vacuity: \(lines.count)")
        for (line, form, side) in lines {
            #expect(Self.read(line, form, side) == .refused(.spelling), "\(line) on \(form)")
        }
    }

    @Test func theFormsStayApart() throws {
        let vectors = try #require(ReplyFramesVectors())
        for row in vectors.rows {
            guard let form = row.form else { continue }
            let other: Form = form == .link ? .escaped : .link
            #expect(Self.read(row.line, other, row.frame.kind.side) == .refused(.members), "\(row.line) on \(other)")
        }
        // A hello with a label on the escaped form, one without on the link
        // form.
        #expect(Self.read(Self.object(Self.pairs(.hello, .link)), .escaped, .session) == .refused(.members))
        #expect(Self.read(Self.object(Self.pairs(.hello, .escaped)), .link, .session) == .refused(.members))
    }

    @Test func theEarlierFaultWins() {
        for form in Form.allCases {
            let tooLong: String = String(repeating: "x", count: form.longestLine + 1)
            #expect(Self.read(tooLong, form, .session) == .refused(.length))
            #expect(Self.read(#"{"frame":"nope","slot":"zz"}"#, form, .host) == .refused(.kind))
            #expect(Self.read(#"{"frame":"cancel","slot":"zz"}"#, form, .session) == .refused(.direction))
            #expect(Self.read(#"{"frame":"cancel", "slot":"zz"}"#, form, .host) == .refused(.members))
            #expect(Self.read(#"{"frame":"cancel","slot":"zz"}"# + String(repeating: " ", count: 600), form, .host) == .refused(.length))
            #expect(Self.read(#"{"frame":"nope"}"# + String(repeating: " ", count: 600), form, .host) == .refused(.kind))
        }
    }

    // MARK: - Over seeded values and lines

    /// A small seeded generator, so a failure names the value that made it.
    struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// The pieces a seeded text is made of: ASCII, every escaped class and
    /// code points of two, three and four bytes, the ends of each range
    /// among them.
    static let textPieces: [[UInt8]] = {
        let scalars: [UInt32] = [0x61, 0x20, 0x2F, 0x22, 0x5C, 0x7E, 0x01, 0x08, 0x09, 0x0A, 0x0C, 0x0D, 0x1B, 0x1F, 0x7F, 0x80, 0xE9,
                                 0x7FF, 0x800, 0x2028, 0x2029, 0x20AC, 0xD7FF, 0xE000, 0xFEFF, 0xFFFD, 0xFFFE, 0xFFFF, 0x10000,
                                 0x1F600, 0x10FFFF]
        return scalars.map { utf8($0) } + [Array("word ".utf8)]
    }()

    /// A seeded text of `minimum` to `maximum` bytes: mostly short, some
    /// long, a few near the cap.
    static func seededText(_ random: inout SplitMix, minimum: Int, maximum: Int) -> [UInt8] {
        let roll: UInt64 = random.next() % 100
        let target: Int
        if roll < 90 {
            target = Int(random.next() % 200)
        } else if roll < 98 {
            target = 200 + Int(random.next() % 1_800)
        } else {
            target = maximum - Int(random.next() % 8)
        }
        var text: [UInt8] = []
        while text.count < max(target, minimum) {
            let piece: [UInt8] = textPieces[Int(random.next() % UInt64(textPieces.count))]
            if text.count + piece.count > maximum { break }
            text += piece
        }
        return text.count >= minimum ? text : Array(repeating: 0x61, count: minimum)
    }

    static func seededBytes(_ random: inout SplitMix, _ count: Int) -> [UInt8] {
        (0..<count).map { _ in UInt8(truncatingIfNeeded: random.next()) }
    }

    /// One seeded value of each kind in turn, every member drawn inside its
    /// rule.
    static func seededFrame(_ random: inout SplitMix, _ index: Int) -> ReplyFrame? {
        var slotBytes: [UInt8] = seededBytes(&random, 16)
        if slotBytes.allSatisfy({ $0 == 0 }) { slotBytes[15] = 1 }
        let sessionAlphabet: [UInt8] = (UInt8(0x21)...UInt8(0x7E)).filter { $0 != 0x22 && $0 != 0x5C }
        let sessionCount: Int = random.next() % 4 == 0 ? 128 : 1 + Int(random.next() % 128)
        let sessionBytes: [UInt8] = (0..<sessionCount).map { _ in sessionAlphabet[Int(random.next() % UInt64(sessionAlphabet.count))] }
        let parts: [Int] = (0..<3).map { _ in [0, 1, 9, 10, 99, 336, 99_999, Int(random.next() % 100_000)][Int(random.next() % 8)] }
        let labelAlphabet: [UInt8] = Array("abcXYZ019._-()&+,".utf8)
        var label: [UInt8] = []
        if random.next() % 4 != 0 {
            let count: Int = 1 + Int(random.next() % 64)
            label = [UInt8(ascii: "a")]
            while label.count < count {
                let spaced: Bool = random.next() % 6 == 0 && label.last != 0x20 && label.count < count - 1
                if spaced {
                    label.append(0x20)
                } else {
                    label.append(labelAlphabet[Int(random.next() % UInt64(labelAlphabet.count))])
                }
            }
        }
        guard let slot = ReplyFrames.Slot(slotBytes), let digest = ReplyFrames.Digest(seededBytes(&random, 32)),
              let session = ReplyFrames.SessionID(sessionBytes),
              let claude = ReplyFrames.ClaudeVersion(major: parts[0], minor: parts[1], patch: parts[2]),
              let hello = ReplyFrames.Hello(kind: .terminal, session: session, claude: claude).stamped(label: text(label)),
              let reply = ReplyFrames.ReplyText(seededText(&random, minimum: 1, maximum: ReplyFrames.maxReplyTextByteCount)),
              let tail = ReplyFrames.TailText(seededText(&random, minimum: 0, maximum: ReplyFrames.maxTailTextByteCount)) else { return nil }
        let reasons: [ReplyFrames.DropReason?] = [nil] + ReplyFrames.DropReason.allCases
        let codes: [ReplyFrames.TripCode] = ReplyFrames.TripCode.allCases
        let all: [ReplyFrame] = [
            .tailRequest, .prepare(slot: slot, digest: digest), .replyText(slot: slot, text: reply), .cancel(slot: slot), .bye,
            .hello(hello), .turnEnd(session: session), .state, .busy, .local, .command, .stop, .conversationSwap, .receive, .end, .tail(tail),
            .ready(slot: slot, session: session), .notReady(slot: slot),
            .result(slot: slot, dropped: reasons[Int(random.next() % UInt64(reasons.count))]),
            .trip(codes[Int(random.next() % UInt64(codes.count))]),
        ]
        return all[index % all.count]
    }

    /// The seed of the seeded values: 0x5B17_F2A3_0001.
    static let seeded: [ReplyFrame] = {
        var random = SplitMix(state: 0x5B17_F2A3_0001)
        return (0..<10_000).compactMap { seededFrame(&random, $0) }
    }()

    /// What the reader takes is what it writes: each seeded value, written
    /// on each form, reads back as itself (a hello on the escaped form
    /// without its label).
    @Test func eachSeededValueReadsBackAsItself() throws {
        var failures: [String] = []
        for frame in Self.seeded {
            for form in Form.allCases {
                let line: String = ReplyFrames.line(frame, form: form)
                var expected: ReplyFrame = frame
                if case .hello(let hello) = frame, !form.carriesLabel {
                    expected = .hello(ReplyFrames.Hello(kind: hello.kind, session: hello.session, claude: hello.claude))
                }
                if Self.read(line, form, frame.kind.side) != .frame(expected) { failures.append("\(frame.kind) on \(form): \(line.prefix(120))") }
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(5))")
    }

    /// The seed of the seeded lines: 0x5B17_F2A3_0002.
    @Test func theReaderAlwaysAnswersAndTakesOnlyWhatItWrites() throws {
        var random = SplitMix(state: 0x5B17_F2A3_0002)
        let vectors = try #require(ReplyFramesVectors())
        var valid: [[UInt8]] = vectors.rows.map { Array($0.line.utf8) }
        for frame in Self.seeded.prefix(400) where !frame.kind.carriesText {
            valid.append(Array(ReplyFrames.line(frame, form: .link).utf8))
        }
        for kind in Kind.allCases { for form in Form.allCases { valid.append(Array(Self.object(Self.pairs(kind, form)).utf8)) } }
        var lines: [[UInt8]] = valid
        while lines.count < 10_000 {
            var line: [UInt8] = valid[Int(random.next() % UInt64(valid.count))]
            let at: Int = line.isEmpty ? 0 : Int(random.next() % UInt64(line.count))
            switch random.next() % 9 {
            case 0: if !line.isEmpty { line[at] = UInt8(truncatingIfNeeded: random.next()) }
            case 1: if !line.isEmpty { line[at] = 0x20 + UInt8(random.next() % 95) }
            case 2: if !line.isEmpty { line.remove(at: at) }
            case 3: if !line.isEmpty { line.insert(line[at], at: at) }
            case 4: line = Array(line.prefix(at))
            case 5: line = (0..<Int(random.next() % 120)).map { _ in 0x20 + UInt8(random.next() % 95) }
            case 6: line = Self.seededBytes(&random, Int(random.next() % 120))
            case 7:
                let digits: String = String((0..<(1 + Int(random.next() % 40))).map { _ in Character(String(random.next() % 10)) })
                let form: Form = random.next() % 2 == 0 ? .link : .escaped
                var members: [(key: String, value: String)] = Self.pairs(.hello, form)
                if random.next() % 2 == 0 {
                    members[1] = ("v", digits)
                } else {
                    members[4] = ("claude", "\"2." + digits + ".336\"")
                }
                line = Array(Self.object(members).utf8)
            default: line = Array(repeating: UInt8(ascii: "["), count: 64)
            }
            lines.append(line)
        }
        var taken = 0
        var failures: [String] = []
        for line in lines {
            for form in Form.allCases {
                for side in Side.allCases {
                    let reading: Reading = Self.read(line, form, side)
                    if case .frame(let frame) = reading {
                        taken += 1
                        if !ReplyFrames.line(frame, form: form).utf8.elementsEqual(line) { failures.append(Self.text(line)) }
                    }
                }
            }
        }
        #expect(lines.count >= 10_000 && taken > 100, "vacuity: \(lines.count) lines, \(taken) taken")
        #expect(failures.isEmpty, "\(failures.prefix(5))")
    }
}
