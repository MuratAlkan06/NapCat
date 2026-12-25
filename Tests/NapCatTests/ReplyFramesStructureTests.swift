// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing

/// The reply link's frames (#377) are dark and built one way. Four locks
/// over the sources, each a pure function over their text that catches its
/// canaries:
/// 1. dark: in the Mac targets the frames' own file, and the reply link
///    host and the link's helper at their pinned lines, alone name a
///    top-level type the file declares, however it is spelled, and no
///    source of the phone app does; the file declares types alone at its
///    top level;
/// 2. reuse: the file reads JSON with the approvals' one strict reader, at
///    one line, and base64url, UTF-8, slots and labels through the wire's
///    own rules, each at its pinned lines; it declares no reader type and
///    holds no alphabet;
/// 3. one way out: one line answers a frame, right after the byte
///    comparison with the writer's line, which is pinned whole; the file
///    holds no `default:` arm, no `extension`, no trap and no forced unwrap;
/// 4. words: the frames' source and tests hold none of five words for what
///    a side is, so each member stays a statement by the side that sent it.
struct ReplyFramesStructureTests {
    typealias Sources = [(name: String, text: String)]
    typealias RecordPath = ApprovalRecordPathStructureTests

    static let framesPath = "Sources/NapCatWire/ReplyFrames.swift"
    static let phoneDir = "ios/NapCatPhone/NapCatPhone"
    /// The frames' test files, by path.
    static let testPaths = ["Tests/NapCatTests/ReplyFramesTests.swift", "Tests/NapCatTests/ReplyFramesStructureTests.swift",
                            "Tests/NapCatTests/ReplyFramesVectors.swift", "Tests/NapCatTests/ReplyFramesEngineTests.swift"]

    static func file(_ path: String) throws -> String {
        try String(contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent(path), encoding: .utf8)
    }

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        ApprovalChannelStructureTests.mutate(sources, name, transform)
    }

    /// Every Swift source of the phone app, by path, whole-line comments
    /// removed.
    static func phoneSources() throws -> Sources {
        try LidGuardStructureTests.rawScanSources([phoneDir]).map { ($0.name, LidGuardStructureTests.wholeLineCommentsRemoved($0.text)) }
    }

    /// `text` with every comment and literal blanked, its line ends kept,
    /// so its braces, keywords and operators are code alone.
    static func skeleton(_ text: String) -> String {
        let scalars: [Unicode.Scalar] = Array(text.unicodeScalars)
        let kinds: [LidGuardStructureTests.Lexeme] = LidGuardStructureTests.lexemes(scalars)
        var out = String.UnicodeScalarView()
        for index in scalars.indices {
            out.append(kinds[index] == .code || scalars[index] == "\n" ? scalars[index] : " ")
        }
        return String(out)
    }

    // MARK: - 1. Dark

    /// The file's top-level declarations, each its keyword and its name.
    static let topLevelDeclarations = ["enum ReplyFrames", "enum ReplyFrame"]
    static let topLevelTypes = ["ReplyFrames", "ReplyFrame"]

    /// The code of `text` outside every brace.
    static func topLevel(_ text: String) -> String {
        var depth = 0
        var out = ""
        for character in skeleton(text) {
            if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
            } else if depth == 0 {
                out.append(character)
            }
        }
        return out
    }

    /// Each declaration at the top level of `text`: its keyword and name.
    static func declarations(_ text: String) -> [String] {
        let keywords = "func|var|let|typealias|enum|struct|class|actor|protocol|extension|subscript|init|deinit|macro|operator|"
            + "precedencegroup|import"
        return RecordPath.matches(#"\b(?:"# + keywords + #")\b\s*\w*"#, in: topLevel(text))
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    }

    /// AMENDED (#379, deliberate): the reply link host names the frames at
    /// these lines and no other, each as often as written: its reader's one
    /// call, its five writes and the claim's one line, the values its writes
    /// build, its frame switch's head, `hello`'s reading and rule, a trip's
    /// code, a refusal's and a drop's codes, and the types of its own steps.
    static let hostFile = "ReplyLinkHost.swift"
    static let hostSites: [String: Int] = [
        "static func heard(_ code: ReplyFrames.TripCode) -> Halt {": 1,
        "case lineRefused(ReplyFrames.Refusal)": 1,
        "case dropped(ReplyFrames.DropReason)": 1,
        "var claim: ReplyFrames.SessionID?": 1,
        "let read = ReplyFrames.read(line, form: .link, sentBy: .session)": 1,
        "private func greet(_ read: ReplyFrames.Reading, on id: ReplyLinkID, at reading: ReplyClockReading) {": 1,
        "writable(id)?.send(ReplyFrames.line(.bye, form: .link))": 1,
        // AMENDED (#388, deliberate): the tail request's write joins.
        "writable(id)?.send(ReplyFrames.line(.tailRequest, form: .link))": 1,
        "static func admits(_ hello: ReplyFrames.Hello, lowest: [Int], refused: [[Int]]) -> Bool {": 1,
        "private func handle(_ frame: ReplyFrame, on id: ReplyLinkID, at reading: ReplyClockReading) {": 1,
        "private static func claimText(_ claim: ReplyFrames.SessionID) -> String {": 1,
        "ReplyFrames.line(.turnEnd(session: claim), form: .link)": 1,
        "private static func slotID(_ slot: ReplyFrames.Slot) -> ReplySlotID? {": 1,
        "private func apply(_ event: ReplySlotEvent, at reading: ReplyClockReading, heard code: ReplyFrames.TripCode? = nil) -> ReplySlotStep {": 1,
        "static func repliesOffRule(_ step: ReplySlotStep, heard code: ReplyFrames.TripCode?) -> Halt? {": 1,
        "private func execute(_ step: ReplySlotStep, at reading: ReplyClockReading, heard code: ReplyFrames.TripCode? = nil) {": 1,
        "guard let slot = ReplyFrames.Slot(slotID.bytes), let sum = ReplyFrames.Digest(digest) else { unwritable(id, at: reading); continue }": 2,
        "writable(id)?.send(ReplyFrames.line(.prepare(slot: slot, digest: sum), form: .link))": 1,
        "guard let slot = ReplyFrames.Slot(payload.slot.bytes), let text = ReplyFrames.ReplyText(payload.text) else {": 2,
        "writable(payload.link)?.send(ReplyFrames.line(.replyText(slot: slot, text: text), form: .link))": 1,
        "guard let slot = ReplyFrames.Slot(slotID.bytes) else { unwritable(id, at: reading); continue }": 1,
        "writable(id)?.send(ReplyFrames.line(.cancel(slot: slot), form: .link))": 1,
    ]

    /// AMENDED (the reply link's helper, deliberate): the helper names the
    /// frames at these lines and no other, each as often as written, its
    /// files by path. The relay: the types its closed codes and its hold are
    /// made of, its two readers (the socket's in the link form, the pipe's
    /// in the escaped form), its two frame switches' heads, its five writes
    /// and the heads of the text's one site and its refusal. The shell: the
    /// pipe's longest line.
    static let linkRelayPath = "Sources/NapCatLink/LinkRelay.swift"
    static let linkShellPath = "Sources/NapCatLink/LinkShell.swift"
    static let linkSites: [String: [String: Int]] = [
        linkRelayPath: [
            "case refused(LinkHop, ReplyFrames.Refusal)": 1,
            "case prepared(slot: ReplyFrames.Slot, digest: ReplyFrames.Digest)": 2,
            "case ready(slot: ReplyFrames.Slot, digest: ReplyFrames.Digest, at: UInt64)": 2,
            "case spent(slot: ReplyFrames.Slot)": 1,
            "switch ReplyFrames.read(line, form: .link, sentBy: .host) {": 1,
            "switch ReplyFrames.read(line, form: .escaped, sentBy: .session) {": 1,
            "mutating func hostFrame(_ frame: ReplyFrame, now: UInt64) -> LinkStep {": 1,
            "return .forwardThenEnd(ReplyFrames.line(.bye, form: .escaped), to: .pipe, .bye)": 1,
            "return .forward(ReplyFrames.line(frame, form: .escaped), to: .pipe, by: nil)": 1,
            "mutating func sessionFrame(_ frame: ReplyFrame, now: UInt64) -> LinkStep {": 1,
            "return .forward(ReplyFrames.line(.hello(stamped), form: .link), to: .socket, by: nil)": 1,
            "return .forward(ReplyFrames.line(frame, form: .link), to: .socket, by: nil)": 1,
            "mutating func handOn(slot: ReplyFrames.Slot, text: ReplyFrames.ReplyText, now: UInt64) -> LinkStep {": 2,
            "return .forward(ReplyFrames.line(.replyText(slot: slot, text: text), form: .escaped), to: .pipe,": 1,
            "static func refusal(_ held: LinkHold, _ slot: ReplyFrames.Slot) -> LinkCommitRefusal {": 1,
        ],
        linkShellPath: ["var reader = ChannelLineReader(limit: ReplyFrames.longestEscapedLine)": 1],
    ]

    static func darkFailures(_ sources: Sources, phone: Sources) -> [String] {
        guard let frames = sources.first(where: { $0.name == framesPath }) else {
            return ["\(framesPath) is not read: the lock would be vacuous"]
        }
        var failures: [String] = []
        let declared: [String] = declarations(frames.text)
        if declared != topLevelDeclarations {
            failures.append("the frames' file declares \(declared) at its top level: types alone, exactly \(topLevelDeclarations)")
        }
        if phone.isEmpty { failures.append("no source of the phone app is read: the lock would be vacuous") }
        for file in [hostFile] + linkSites.keys.sorted() where !sources.contains(where: { $0.name == file }) {
            failures.append("\(file) is not read: its sites would be vacuous")
        }
        let pattern: String = #"\b(?:"# + topLevelTypes.joined(separator: "|") + #")\b"#
        for (name, text) in sources + phone where name != framesPath {
            for copy in LidGuardStructureTests.constructorScanCopies(text) {
                if name == hostFile {
                    failures += RecordPath.siteFailures(pattern, in: copy, file: name, allowed: hostSites,
                                                        rule: "the reply link host names the frames at its pinned lines alone")
                } else if let sites = linkSites[name] {
                    failures += RecordPath.siteFailures(pattern, in: copy, file: name, allowed: sites,
                                                        rule: "the reply link's helper names the frames at its pinned lines alone")
                } else if RecordPath.hits(pattern, in: copy) {
                    failures.append("\(name) names the reply link's frames: their own file, the reply link host and the link's helper alone do")
                }
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func theirOwnFileAndTheLinksPinnedLinesAloneNameTheFrames() throws {
        let sources: Sources = try RecordPath.uncutPathSources()
        let phone: Sources = try Self.phoneSources()
        let failures: [String] = Self.darkFailures(sources, phone: phone)
        #expect(failures.isEmpty, "\(failures)")
        #expect(phone.count > 20 && phone.allSatisfy { $0.name.hasPrefix(Self.phoneDir + "/") }, "vacuity: \(phone.count) phone sources")
        let app = "MenuStateModel.swift"
        let server = "Sources/NapCatChannel/ChannelServer.swift"
        let seam = "Sources/NapCatSeam/SeamSocket.swift"
        for name in [app, server, seam, Self.framesPath] { #expect(sources.contains { $0.name == name }, "vacuity: \(name) is read") }
        let phoneFile: String = try #require(phone.first?.name)
        let canaries: [(name: String, sources: Sources, phone: Sources)] = [
            ("the app calls the reader", Self.mutate(sources, app) { $0 + "\nlet zz = ReplyFrames.read([], form: .link, sentBy: .host)" }, phone),
            ("the channel server names the value", Self.mutate(sources, server) { $0 + "\nlet zz: ReplyFrame? = nil" }, phone),
            ("an alias", Self.mutate(sources, app) { $0 + "\ntypealias Zz = ReplyFrame" }, phone),
            ("an extension", Self.mutate(sources, seam) { $0 + "\nextension ReplyFrames {}" }, phone),
            ("a backticked name", Self.mutate(sources, app) { $0 + "\nlet zz = `ReplyFrames`.protocolVersion" }, phone),
            ("a phone source names it", sources, Self.mutate(phone, phoneFile) { $0 + "\nlet zz = ReplyFrames.protocolVersion" }),
            ("a top-level function, called from an app source", Self.mutate(Self.mutate(sources, Self.framesPath) {
                $0 + "\npublic func zzRead() -> Int { 1 }\n" }, app) { $0 + "\nlet zz = zzRead()" }, phone),
            ("a top-level constant", Self.mutate(sources, Self.framesPath) { $0 + "\npublic let zzVersion = 1\n" }, phone),
            ("a top-level alias", Self.mutate(sources, Self.framesPath) { $0 + "\npublic typealias ZzLine = String\n" }, phone),
            ("a third top-level type", Self.mutate(sources, Self.framesPath) { $0 + "\npublic struct ZzFrame {}\n" }, phone),
            ("no phone source read", sources, []),
            ("the link host names them off its lines", Self.mutate(sources, Self.hostFile) {
                $0 + "\nenum ZZ { static let zz = ReplyFrames.protocolVersion }" }, phone),
            ("a link host's line changed", Self.mutate(sources, Self.hostFile) {
                $0.replacingOccurrences(of: "ReplyFrames.line(.turnEnd(session: claim), form: .link)",
                                        with: "ReplyFrames.line(.turnEnd(session: claim), form: .escaped)") }, phone),
            ("the link's relay names them off its lines", Self.mutate(sources, Self.linkRelayPath) {
                $0 + "\nenum ZZ { static let zz = ReplyFrames.protocolVersion }" }, phone),
            ("the link's relay reads the pipe in the other form", Self.mutate(sources, Self.linkRelayPath) {
                $0.replacingOccurrences(of: "form: .escaped, sentBy: .session", with: "form: .link, sentBy: .session") }, phone),
            ("a sixth write in the link's relay", Self.mutate(sources, Self.linkRelayPath) {
                $0 + "\nenum ZZ { static let zz = ReplyFrames.line(.bye, form: .link) }" }, phone),
            ("the link's shell reads a frame", Self.mutate(sources, Self.linkShellPath) {
                $0 + "\nenum ZZ { static let zz = ReplyFrames.read([], form: .link, sentBy: .host) }" }, phone),
            ("the link helper's main names one", Self.mutate(sources, "Sources/NapCatLinkTool/main.swift") { $0 + "\nlet zz: ReplyFrame? = nil" }, phone),
            ("a namesake of the link's relay in the app", sources + [(name: "LinkRelay.swift", text: "let zz: ReplyFrame? = nil\n")], phone),
            ("a namesake of the link host in the seam", sources + [(name: "Sources/NapCatSeam/" + Self.hostFile, text: "let zz: ReplyFrame? = nil\n")], phone),
        ]
        for canary in canaries {
            let applied: Bool = canary.sources.map(\.text) != sources.map(\.text) || canary.phone.map(\.text) != phone.map(\.text)
            #expect(applied, "canary '\(canary.name)' did not apply")
            #expect(!Self.darkFailures(canary.sources, phone: canary.phone).isEmpty, "canary '\(canary.name)' must fail the lock")
        }
        // Over-match control: names that only contain one.
        let control: Sources = Self.mutate(sources, app) { $0 + "\nlet zzReplyFramesCount = 1, ReplyFramed = 2, replyFrame = 3" }
        #expect(Self.darkFailures(control, phone: phone).isEmpty)
    }

    // MARK: - 2. Reuse

    static let parseLine = "guard let members = ApprovalPreview.parseObject(String(decoding: bytes, as: UTF8.self)) else { return .refused(.shape) }"
    static let lineCheckLine = "guard ReplyTextPolicy.decoded(bytes) != nil else { return .refused(.shape) }"

    /// Each reuse of the wire's own rules, at its pinned lines.
    static let reusePins: [(pattern: String, sites: [String: Int], rule: String)] = [
        (#"\bparseObject\b"#, [parseLine: 1], "JSON is read by the approvals' one strict reader, at one line"),
        (#"\bbase64URLDecoded\b"#, ["case .link: return ApprovalSigning.base64URLDecoded(characters)": 1],
         "base64url is read by the signing file's codec, at one line"),
        (#"\bbase64URL\b"#, ["case .link: return quoted(ApprovalSigning.base64URL(text))": 1],
         "base64url is written by the signing file's codec, at one line"),
        (#"\bdecoded\b"#, [lineCheckLine: 1, "guard let scalars = ReplyTextPolicy.decoded(bytes) else { return false }": 1,
                           "for scalar in ReplyTextPolicy.decoded(text) ?? [] {": 1],
         "UTF-8 is read by the text rules' decoder, at its three lines"),
        (#"\bReplyWire\b"#, ["guard ReplyWire.isSlot(bytes) else { return nil }": 1,
                             "guard let digits = string(.slot, in: members), let bytes = ReplyWire.slot(hex: digits[...]) else { return nil }": 1],
         "a slot is held to the reply wire's rule"),
        (#"\badmitsOnTheWire\b"#, ["guard ApprovalProjectLabel.admitsOnTheWire(label) else { return nil }": 1],
         "a label is held to the label rule's check for frames"),
    ]

    /// A type of its own that reads text, or the state one keeps.
    static let readerPattern = #"\b(?:struct|class|actor|enum)\s+\w*(?:Reader|Parser|Scanner|Lexer|Decoder|Tokenizer)\b|\bmutating\b|\bPreviewReader\b"#
    /// An alphabet: a run of sixteen letters, digits or base64 extras in a
    /// string literal, or the start of one anywhere.
    static let alphabetRun = #"[A-Za-z0-9+/_\-]{16}"#
    static let alphabetStart = #"ABCDEFGHIJ|abcdefghij|0123456789"#

    /// The text of each string literal in `text`.
    static func literals(_ text: String) -> [String] {
        let scalars: [Unicode.Scalar] = Array(text.unicodeScalars)
        let kinds: [LidGuardStructureTests.Lexeme] = LidGuardStructureTests.lexemes(scalars)
        var found: [String] = []
        var current = String.UnicodeScalarView()
        for index in scalars.indices {
            if kinds[index] == .literal {
                current.append(scalars[index])
            } else if !current.isEmpty {
                found.append(String(current))
                current = String.UnicodeScalarView()
            }
        }
        if !current.isEmpty { found.append(String(current)) }
        return found
    }

    static func reuseFailures(_ text: String) -> [String] {
        var failures: [String] = []
        for copy in LidGuardStructureTests.constructorScanCopies(LidGuardStructureTests.codeOnly(text)) {
            for pin in reusePins {
                failures += RecordPath.siteFailures(pin.pattern, in: copy, file: framesPath, allowed: pin.sites, rule: pin.rule)
            }
            if RecordPath.hits(readerPattern, in: copy) { failures.append("the frames declare a reader of their own") }
            if RecordPath.hits(alphabetStart, in: copy) || literals(copy).contains(where: { RecordPath.hits(alphabetRun, in: $0) }) {
                failures.append("the frames hold an alphabet of their own")
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func theFramesReuseTheWiresOwnReaders() throws {
        let frames: String = try Self.file(Self.framesPath)
        #expect(Self.reuseFailures(frames).isEmpty, "\(Self.reuseFailures(frames))")
        #expect(frames.contains(Self.parseLine) && frames.contains(Self.lineCheckLine), "vacuity: the pinned lines as written")
        let labelLine = "guard ApprovalProjectLabel.admitsOnTheWire(label) else { return nil }"
        let canaries: [(name: String, text: String)] = [
            ("a second parse", frames + "\nlet zz = ApprovalPreview.parseObject(\"{}\")\n"),
            ("the parse moved off its line", frames.replacingOccurrences(of: Self.parseLine,
                with: "let text = String(decoding: bytes, as: UTF8.self)\n        guard let members = ApprovalPreview.parseObject(text) else { return .refused(.shape) }")),
            ("a reader of its own", frames + "\nstruct ZzLineReader { var index = 0 }\n"),
            ("a mutating step", frames + "\nstruct ZzCursor { var index = 0; mutating func next() { index += 1 } }\n"),
            ("an alphabet literal", frames + "\nlet zz = Array(\"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_\".utf8)\n"),
            ("a hex alphabet", frames + "\nlet zz = Array(\"0123456789abcdef\".utf8)\n"),
            ("a second decode", frames + "\nlet zz = ReplyTextPolicy.decoded([])\n"),
            ("the UTF-8 check dropped", frames.replacingOccurrences(of: Self.lineCheckLine + "\n", with: "")),
            ("the label held to the normalizing rule", frames.replacingOccurrences(of: labelLine,
                with: "guard ApprovalProjectLabel.accepts(label) else { return nil }")),
            ("a second encode", frames + "\nlet zz = ApprovalSigning.base64URL([])\n"),
        ]
        for canary in canaries {
            #expect(canary.text != frames, "canary '\(canary.name)' did not apply")
            #expect(!Self.reuseFailures(canary.text).isEmpty, "canary '\(canary.name)' must fail the lock")
        }
        // Over-match controls: names that only contain a pinned one, and a
        // comment naming the reader.
        #expect(Self.reuseFailures(frames + "\nlet zzparseObjects = 1, decodedCount = 2 // ApprovalPreview.parseObject(x)\n").isEmpty)
    }

    // MARK: - 3. One way out

    static let comparisonLine = "guard line(frame, form: form).utf8.elementsEqual(bytes) else { return .refused(.spelling) }"
    static let answerLine = "return .frame(frame)"
    static let trapPattern = #"\b(?:fatalError|precondition|preconditionFailure|assert|assertionFailure|unsafeBitCast|unsafeDowncast)\b"#
        + #"|\btry\s*!|\bas\s*!"#

    static func wayOutFailures(_ text: String) -> [String] {
        var failures: [String] = []
        for copy in LidGuardStructureTests.constructorScanCopies(LidGuardStructureTests.codeOnly(text)) {
            failures += RecordPath.siteFailures(#"\.\s*frame\s*\("#, in: copy, file: framesPath, allowed: [answerLine: 1],
                                                rule: "one line answers a frame")
            failures += RecordPath.siteFailures(#"\belementsEqual\b"#, in: copy, file: framesPath,
                                                allowed: [comparisonLine: 1, "allCases.first { $0.token.utf8.elementsEqual(token) }": 5,
                                                          "members.first { $0.key.utf8.elementsEqual(member.key.utf8) }?.value": 1],
                                                rule: "a line is compared with the writer's line once, and tokens and keys by their bytes")
            let lines: [String] = copy.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if let index = lines.firstIndex(of: answerLine), index > 0, lines[index - 1] == comparisonLine {
                // The comparison stands right before the one answer.
            } else {
                failures.append("the byte comparison with the writer's line must stand right before the one answer")
            }
            failures += RecordPath.siteFailures(#"\bdefault\s*:"#, in: copy, file: framesPath, allowed: [:],
                                                rule: "no switch of the frames has a default arm")
            failures += RecordPath.siteFailures(#"\bextension\b"#, in: copy, file: framesPath, allowed: [:], rule: "the frames hold no extension")
            failures += RecordPath.siteFailures(trapPattern, in: copy, file: framesPath, allowed: [:], rule: "the frames hold no trap")
        }
        failures += RecordPath.siteFailures(#"[A-Za-z0-9_)\]]!(?!=)"#, in: skeleton(text), file: framesPath, allowed: [:],
                                            rule: "the frames hold no forced unwrap")
        return RecordPath.unique(failures)
    }

    @Test func oneLineAnswersAFrameRightAfterTheComparison() throws {
        let frames: String = try Self.file(Self.framesPath)
        #expect(Self.wayOutFailures(frames).isEmpty, "\(Self.wayOutFailures(frames))")
        let pair: String = Self.comparisonLine + "\n        " + Self.answerLine
        #expect(frames.contains(pair), "vacuity: the pair as written")
        let canaries: [(name: String, text: String)] = [
            ("a second accepting line", frames.replacingOccurrences(of: pair,
                with: "if kind == .bye { return .frame(.bye) }\n        " + pair)),
            ("the comparison moved after the answer", frames.replacingOccurrences(of: pair,
                with: "if kind == .bye { return .frame(frame) }\n        " + Self.comparisonLine + "\n        return .refused(.spelling)")),
            ("the comparison made on a prefix", frames.replacingOccurrences(of: Self.comparisonLine,
                with: "guard line(frame, form: form).utf8.starts(with: bytes) else { return .refused(.spelling) }")),
            ("the comparison made on two strings", frames.replacingOccurrences(of: Self.comparisonLine,
                with: "guard line(frame, form: form) == String(decoding: bytes, as: UTF8.self) else { return .refused(.spelling) }")),
            ("a default arm in the kind switch", frames.replacingOccurrences(of: "            case .trip: \"trip\"\n",
                with: "            default: \"trip\"\n")),
            ("an extension", frames + "\nextension ReplyFrames.Kind {}\n"),
            ("a forced unwrap", frames + "\nlet zz = Int(\"1\")!\n"),
            ("a forced cast", frames + "\nlet zz = x as! Int\n"),
            ("a trap", frames + "\nlet zz: Int = { fatalError() }()\n"),
        ]
        for canary in canaries {
            #expect(canary.text != frames, "canary '\(canary.name)' did not apply")
            #expect(!Self.wayOutFailures(canary.text).isEmpty, "canary '\(canary.name)' must fail the lock")
        }
        // Over-match controls: a negation, an inequality and a comment.
        #expect(Self.wayOutFailures(frames + "\nlet zz = !flag && a != b // default: never; fatalError() x!\n").isEmpty)
    }

    // MARK: - 4. Words

    /// Five words, and one plural, for what a side or a member is: spelled
    /// split, so this file holds none of them.
    static let sideWords: [String] = ["veri" + "fied", "trus" + "ted", "authenti" + "cated", "genu" + "ine", "iden" + "tity",
                                      "iden" + "tities"]

    /// Each of `sideWords` in `text` as a word, a camel-case part included,
    /// in any case.
    static func wordHits(_ text: String) -> [String] {
        let split: String = text.replacingOccurrences(of: #"(?<=[a-z0-9])(?=[A-Z])"#, with: " ", options: .regularExpression)
        return RecordPath.matches(#"(?i)(?<![a-z])(?:"# + sideWords.joined(separator: "|") + #")(?![a-z])"#, in: split)
    }

    @Test func theFramesFilesHoldNoWordForWhatASideIs() throws {
        for path in [Self.framesPath] + Self.testPaths {
            let text: String = try Self.file(path)
            #expect(text.count > 1_000, "vacuity: \(path) is read")
            #expect(Self.wordHits(text).isEmpty, "\(path): \(Self.wordHits(text))")
        }
        for word in Self.sideWords {
            let capital: String = word.prefix(1).uppercased() + word.dropFirst()
            for line in ["// a " + word + " side", "let is" + capital + " = true", "@Test func a" + capital + "Link() {}", word.uppercased()] {
                #expect(!Self.wordHits(line).isEmpty, "'\(line)' must be seen")
            }
            // Over-match controls: words that only contain one.
            let inside: String = "zz" + word + "zz z"
            let joined: String = inside + word + " "
            #expect(Self.wordHits(joined + word + "z").isEmpty, "\(word)")
        }
    }
}
