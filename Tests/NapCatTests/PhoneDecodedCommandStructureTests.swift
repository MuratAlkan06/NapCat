// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing

/// The phone draws a prompt's command decoded from the record's copy
/// (#334), and these locks over the phone app's sources run here, in the
/// Mac's suite: the inbox builds an entry at one site, after the one decode
/// of the request's own three fields; the fixtures decode once; the copy as
/// received is named only by the record type, its reader, the signer, the
/// inbox's decode and the fixtures, so no screen names it; the signer names
/// nothing of the decoded form; and no app source holds a second parser.
/// Each lock is a pure function over the comment-stripped sources, and each
/// catches a canary.
struct PhoneDecodedCommandStructureTests {
    typealias Sources = [(name: String, text: String)]

    static let appDir = "ios/NapCatPhone/NapCatPhone"
    static let inboxPath = appDir + "/Model/RequestInbox.swift"
    static let fixturePath = appDir + "/Fixtures/FixtureRequests.swift"
    static let signerPath = appDir + "/Model/DecisionSigner.swift"
    static let screenPath = appDir + "/Screen/PendingRequestScreen.swift"
    static let receiverPath = appDir + "/Screen/ReceiverScreen.swift"

    /// Every Swift source of the phone app, by path, comment-stripped.
    static func appSources() throws -> Sources {
        try LidGuardStructureTests.rawScanSources([appDir]).map { ($0.name, LidGuardStructureTests.codeOnly($0.text)) }
    }

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        ApprovalChannelStructureTests.mutate(sources, name, transform)
    }

    /// Whitespace runs as one space.
    static func flat(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    // MARK: - The one decode and the one entry

    /// The inbox's one construction, whole: the guard on the decode of the
    /// request's own three fields, then the entry.
    static let inboxLoop = "for request in offered where entries[request.id] == nil { "
        + "guard let decoded = ApprovalDecodedCommand.decode(toolName: request.toolName, inputPreview: request.inputPreview, "
        + "projectLabel: request.projectLabel) else { continue } "
        + "entries[request.id] = Entry(request: request, decoded: decoded, firstSeen: now) }"

    static let decodeSites: [String: [String: Int]] = [
        inboxPath: ["guard let decoded = ApprovalDecodedCommand.decode(toolName: request.toolName, inputPreview: request.inputPreview,": 1],
        fixturePath: ["static let decoded = ApprovalDecodedCommand.decode(toolName: toolName, inputPreview: inputPreview, "
            + "projectLabel: projectLabel)!": 1],
    ]

    static let entrySites: [String: [String: Int]] = [
        inboxPath: ["entries[request.id] = Entry(request: request, decoded: decoded, firstSeen: now)": 1],
    ]

    static func decodeFailures(_ sources: Sources) -> [String] {
        var failures = PairingStructureTests.appSiteFailures(#"\bApprovalDecodedCommand\s*\.\s*decode\b"#, in: sources,
                                                             allowed: decodeSites,
                                                             rule: "the inbox decodes a request once, and the fixtures once")
        failures += PairingStructureTests.appSiteFailures(ApprovalRecordPathStructureTests.constructionPattern("Entry"), in: sources,
                                                          allowed: entrySites,
                                                          rule: "the inbox builds an entry at one site, after the decode")
        let inbox = flat(ApprovalChannelStructureTests.text(inboxPath, in: sources))
        if ApprovalChannelStructureTests.count(inboxLoop, in: inbox) != 1 {
            failures.append("the inbox's one construction must be the guard on the decode of the request's fields, then the entry")
        }
        return failures
    }

    @Test func theInboxBuildsAnEntryOnlyAfterTheOneDecode() throws {
        let sources = try Self.appSources()
        #expect(Self.decodeFailures(sources).isEmpty, "\(Self.decodeFailures(sources))")
        for path in [Self.inboxPath, Self.fixturePath, Self.screenPath, Self.signerPath, Self.receiverPath] {
            #expect(sources.contains { $0.name == path }, "vacuity: \(path) is read")
        }
        let guardLine = "guard let decoded = ApprovalDecodedCommand.decode(toolName: request.toolName, inputPreview: request.inputPreview,"
        let mutants: [(String, Sources)] = [
            ("a second decode in the screen", Self.mutate(sources, Self.screenPath) {
                $0 + "\nlet zz = ApprovalDecodedCommand.decode(toolName: t, inputPreview: p, projectLabel: l)" }),
            ("an entry built from a decode of constants", Self.mutate(sources, Self.inboxPath) {
                $0.replacingOccurrences(of: guardLine, with: "guard let decoded = ApprovalDecodedCommand.decode(toolName: \"Bash\", "
                    + "inputPreview: \"{\\\"command\\\":\\\"x\\\"}\",") }),
            ("the label handed in empty", Self.mutate(sources, Self.inboxPath) {
                $0.replacingOccurrences(of: "projectLabel: request.projectLabel) else { continue }",
                                        with: "projectLabel: \"\") else { continue }") }),
            ("a held record that did not decode", Self.mutate(sources, Self.inboxPath) {
                $0.replacingOccurrences(of: "projectLabel: request.projectLabel) else { continue }",
                                        with: "projectLabel: request.projectLabel) ?? FixtureRequests.decoded") }),
            ("a second entry", Self.mutate(sources, Self.inboxPath) {
                $0 + "\nfunc zz(r: PendingRequest, d: ApprovalDecodedCommand) -> RequestInbox.Entry { .init(request: r, decoded: d, "
                    + "firstSeen: .now) }\nlet zy = RequestInbox.Entry(request: r, decoded: d, firstSeen: .now)" }),
            ("a decode behind backticks", Self.mutate(sources, Self.screenPath) {
                $0 + "\nlet zz = `ApprovalDecodedCommand`.decode(toolName: t, inputPreview: p, projectLabel: l)" }),
        ]
        #expect(ApprovalChannelStructureTests.count(guardLine, in: ApprovalChannelStructureTests.text(Self.inboxPath, in: sources)) == 1,
                "vacuity: the guard as written")
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.decodeFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
    }

    // MARK: - The copy as received, named in five files

    /// The files that name the copy as received: the record type, the
    /// record's reader, the signer, the inbox's decode and the fixtures. No
    /// screen does.
    static let copyFiles: Set<String> = [
        appDir + "/Model/PendingRequest.swift", appDir + "/Live/CloudKitAlertSource.swift", signerPath, inboxPath, fixturePath,
    ]

    /// The tokens of another parser of the copy.
    static let parserTokens = ["JSONSerialization", "JSONDecoder"]

    static func copyFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        var naming: Set<String> = []
        for (name, text) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(text)
            where !ApprovalRecordPathStructureTests.matches(#"\binputPreview\b"#, in: copy).isEmpty {
                naming.insert(name)
            }
            for token in parserTokens where text.contains(token) {
                failures.append("'\(token)' in \(name) — the phone reads the copy with the wire's one reader alone")
            }
        }
        if naming != copyFiles {
            failures.append("the copy as received is named in \(naming.sorted()), not exactly \(copyFiles.sorted())")
        }
        let signer = ApprovalChannelStructureTests.text(signerPath, in: sources)
        for copy in LidGuardStructureTests.constructorScanCopies(signer) {
            let named = ApprovalRecordPathStructureTests.matches(#"\b(?:decoded|ApprovalDecodedCommand)\b"#, in: copy)
            if !named.isEmpty { failures.append("the signer names \(named) — it signs the record's fields as received") }
        }
        if !signer.contains("inputPreview: request.inputPreview") {
            failures.append("the signer no longer reads the copy as received (the lock would be vacuous)")
        }
        return ApprovalRecordPathStructureTests.unique(failures)
    }

    @Test func noScreenNamesTheCopyAndTheSignerNamesNothingDecoded() throws {
        let sources = try Self.appSources()
        #expect(Self.copyFailures(sources).isEmpty, "\(Self.copyFailures(sources))")
        #expect(sources.count > 40, "vacuity: the phone app is read (\(sources.count) files)")
        let mutants: [(String, Sources)] = [
            ("the copy drawn in the screen", Self.mutate(sources, Self.screenPath) {
                $0 + "\nlet zz = Text(verbatim: request.inputPreview)" }),
            ("the copy on the waiting list", Self.mutate(sources, Self.receiverPath) {
                $0 + "\nfunc zz(_ request: PendingRequest) -> String { request.inputPreview }" }),
            ("the signer names the decoded form", Self.mutate(sources, Self.signerPath) {
                $0 + "\nfunc zz(_ decoded: String) {}" }),
            ("the signer names the reader", Self.mutate(sources, Self.signerPath) {
                $0 + "\nlet zz: ApprovalDecodedCommand? = nil" }),
            ("a Foundation JSON call in the inbox", Self.mutate(sources, Self.inboxPath) {
                $0 + "\nlet zz = try? JSONSerialization.jsonObject(with: Data())" }),
            ("a JSON decoder in the screen", Self.mutate(sources, Self.screenPath) {
                $0 + "\nlet zz = JSONDecoder()" }),
            ("the copy behind backticks in the sheet", Self.mutate(sources, Self.appDir + "/Screen/PendingRequestSheet.swift") {
                $0 + "\nfunc zz(_ r: PendingRequest) -> String { r.`inputPreview` }" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.copyFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        // Over-match control: a comment naming the copy in the screen.
        let control = try LidGuardStructureTests.rawScanSources([Self.appDir]).map { source -> (name: String, text: String) in
            let text: String = source.name == Self.screenPath ? source.text + "\n/// never request.inputPreview here\n" : source.text
            return (source.name, LidGuardStructureTests.codeOnly(text))
        }
        #expect(Self.copyFailures(control).isEmpty, "over-match: \(Self.copyFailures(control))")
    }
}
