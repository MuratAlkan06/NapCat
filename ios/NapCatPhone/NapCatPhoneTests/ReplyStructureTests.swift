import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

/// F4.1 replies on the phone (#362): the locks over the reply path, read
/// from the sources (the screen, the enclave and iCloud cannot be driven
/// here), each run against canaries so none can pass vacuously.
///
/// 1. The Mac-signature check is called at one site each, in the offer
///    check and the status check, each pinned whole: the message rebuilt
///    from the claim (the rebuild pinned whole), the claim's own pairing,
///    and nothing else; no other source reads the pinned pairing.
/// 2. Each verified type is built at one site, by its check, through its
///    one initializer, pinned whole (the rebuilt message equal to the
///    verified one, the claim's pairing equal to the verified pairing); no
///    view and not the signer names a claim.
/// 3. No phone source names the wire's row lookup (`refusingRow`); the
///    wire's text rules, the shown digest's input and the text digest are
///    named at their pinned sites alone, none in a screen or a fixture.
/// 4. The stop: its record holds no field, its save is create-only and one
///    there already reads as stopped; the reply records' file names no
///    deletion, no other save policy and nothing a conflict hands back; the
///    stop's name and type appear on its record's lines alone; and no app
///    source builds the CloudKit reply writer or the stop writer.
/// 5. The reply screen draws stored strings alone: every `Text` is
///    `Text(verbatim:)`, and it names no localized key, attributed or
///    Markdown text, link, URL opener, data detector or web view. (#381)
///    Each status line is drawn with its severity at one pinned site, as
///    the app's caption (`CaptionLine`, its words through
///    `Text(verbatim:)`), a good outcome's with its glyph in the accent and
///    its words in the ink, and each outcome is announced to VoiceOver (the
///    screen's one change handler and the announcement, pinned whole). The
///    reply field has its header's words as its name.
/// 6. The board is built in the fixtures alone, by the one factory pinned
///    whole (a recognised `-NapCatReply` value, and no request or pairing
///    fixture beside it), and the root shows it alone; no reply name in the
///    live inbox's factory, the app delegate or a live factory.
/// 7. The reply signer is the one source that builds a reply message,
///    takes a text digest or signs a reply; its pieces are pinned whole, and
///    the board's send (one match asked for, the check again, one
///    signature, one write) too.
/// 8. No reply type is coded, and the reply sources name no defaults, no
///    file and no keychain write, and no timer.
/// 9. The reply wire is spelled once: no app source spells a reply record
///    type, field, name suffix, the stop's name or a reply domain as a
///    literal.
/// 10. (#368) The live board, its switch and the stop: the Replies switch's
///    stored choice is read at one site and handed to the board at pinned
///    triggers alone; the board reads at those triggers (the scene triggers
///    pinned, the fixture root's and the live root's) and drops what it
///    verified in the background, as the live inbox tells it (#445), or the
///    fixture root; the stop is written by Settings' one
///    routine, which turns the two switches off, with no biometric match and
///    no key; the Stop button opens its confirmation alone, the
///    confirmation's destructive button is the one place that runs the
///    routine (the stop's section pinned whole: the button in the theme's
///    error ink, the outcome drawn with its severity), each outcome is
///    announced to VoiceOver with its severity first (pinned whole), and
///    the routine is the one caller of the model's stop; the reply sources
///    name no timer.
/// 11. (#416) An ended offer's card has no place for a message: its kind,
///    what it keeps of the offer (made from a verified offer, at one site)
///    and the part of the screen that draws it are each pinned whole. The
///    reply screens keep their one clock, and each draws the cards for that
///    clock's moment (lock 5's shapes).
/// 12. (#415) What the page knows of the keyboard is pinned whole: told by an
///    editable field's editing, its end and its removal, and by the one word
///    of the system that the keyboard has gone, of which nothing is taken;
///    it is made at one site and read at one, Send's second line. The draft's
///    part of the card is pinned whole: Send comes after the preview and the
///    verdict of the bytes it sends.
/// 13. (#449) The app gives no field the focus by code: no app source asks a
///    view to take it, holds a focus state or binds a field to one.
///
/// AMENDED (#368): the board is built at two sites, the fixture's and the
/// one live site (lock 6); the CloudKit reply writer and the stop writer
/// each at one live site (lock 4); the stop's type and name are read by the
/// live database's stop check too (lock 4); claims are checked as they
/// arrive (lock 1); the board reads again after a signature refused for
/// want of a key (lock 7); and the reply sources also name no other store
/// or coder, no pasteboard, no text selection, no share, no activity, no
/// search index and no notification content (lock 8).
///
/// AMENDED (#449, deliberate): text selection is named by one statement of
/// the reply sources, the one that turns it off for a field that has left the
/// page (was: by none; lock 8).
@MainActor
@Suite struct ReplyStructureTests {
    typealias Source = CloudKitStructureTests.Source

    static let appDir = CloudKitStructureTests.appDir
    static let offerFile = "\(appDir)/Model/ReplyOffer.swift"
    static let signerFile = "\(appDir)/Model/ReplySigner.swift"
    static let composerFile = "\(appDir)/Model/ReplyComposer.swift"
    static let screenFile = "\(appDir)/Screen/ReplyScreen.swift"
    static let recordsFile = "\(appDir)/Live/CloudKitReplyRecords.swift"
    static let fixtureFile = "\(appDir)/Fixtures/FixtureReplies.swift"
    static let rootFile = "\(appDir)/NapCatPhoneApp.swift"
    static let inboxFile = "\(appDir)/Model/RequestInbox.swift"
    /// #368: the live reply source, the Replies switch and the stop.
    static let sourceFile = "\(appDir)/Live/LiveReplySource.swift"
    static let switchFile = "\(appDir)/Model/RepliesSwitch.swift"
    static let stopFile = "\(appDir)/Model/RemoteStop.swift"
    static let settingsFile = "\(appDir)/Settings/SettingsScreen.swift"
    /// The reply path's own sources. AMENDED (#368): with the live reply
    /// source, the Replies switch and the stop, so none names a timer, a
    /// store or a log of its own. AMENDED (#413): with the haptic's file, which
    /// is handed the cards. AMENDED (#415, deliberate): with the file of the
    /// keyboard's row, eleven (was: ten, without it).
    static let replyFiles = [offerFile, signerFile, composerFile, screenFile, recordsFile, fixtureFile, sourceFile, switchFile, stopFile, feelFile,
                             fieldFile]
    static let feelFile = "\(appDir)/Screen/OutcomeFeel.swift"
    static let fieldFile = "\(appDir)/Screen/ReplyFieldParts.swift"

    static func app() throws -> [Source] {
        try CloudKitStructureTests.swiftFiles(under: appDir)
    }

    static func mutate(_ sources: [Source], _ path: String, _ transform: (String) -> String) -> [Source] {
        sources.map { $0.path == path ? ($0.path, transform($0.text)) : $0 }
    }

    /// Comments removed and one-line literals emptied: what runs.
    static func code(_ app: [Source]) -> [Source] {
        app.map { ($0.path, RecordPathStructureTests.literalsEmptied(CloudKitStructureTests.codeOnly($0.text))) }
    }

    static func text(_ path: String, in app: [Source]) -> String {
        CloudKitStructureTests.codeOnly(app.first { $0.path == path }?.text ?? "")
    }

    /// `head`'s body in `path`, whitespace collapsed, is exactly `body`.
    static func pinned(_ head: String, _ body: String, in path: String, _ app: [Source], what: String) -> [String] {
        guard let found = CloudKitStructureTests.body(after: head, in: text(path, in: app)) else {
            return ["\(what) moved (the lock would be vacuous)"]
        }
        return SettingsReachabilityTests.flat(found) == body ? [] : ["\(what) — exactly as pinned"]
    }

    static func sites(_ word: String, _ sites: [String: [String: Int]], _ app: [Source], rule: String) -> [String] {
        CloudKitStructureTests.appSiteFailures(word, in: code(app), allowed: CloudKitStructureTests.appSites(sites), rule: rule)
    }

    static func checkCanaries(_ mutants: [(String, [Source])], _ app: [Source], _ failures: ([Source]) -> [String]) {
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != app.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!failures(mutant).isEmpty, "canary '\(name)' did not bite")
        }
    }

    // MARK: 1. The check, at one site each, over the rebuilt message

    static let offerVerifyHead = "static func verify(_ claim: ReplyOfferClaim, with mac: MacSignature) -> VerifiedOffer? {"
    static let offerVerifyBody = "guard let rebuilt = claim.rebuilt, let verified = mac.check(rebuilt.message, signature: claim.signature, "
        + "pairing: claim.pairing) else { return nil } return VerifiedOffer(verified, claim)"
    static let statusVerifyHead = "static func verify(_ claim: ReplyStatusClaim, with mac: MacSignature) -> VerifiedStatus? {"
    static let statusVerifyBody = "guard claim.wireVersion == ReplyWire.wireVersion, let rebuilt = claim.rebuilt, let verified = mac.check(rebuilt, "
        + "signature: claim.signature, pairing: claim.pairing) else { return nil } return VerifiedStatus(verified, claim)"
    static let offerRebuildHead = "var rebuilt: (message: [UInt8], shown: [UInt8])? {"
    static let offerRebuildBody = "guard let input = ReplySigning.offerShownInput(label: label, context: contextBytes, contextState: contextState) "
        + "else { return nil } let shown: [UInt8] = Array(SHA256.hash(data: input)) guard let message = "
        + "ReplySigning.offerMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing, slot: slot, kind: kind, minted: minted, "
        + "expires: expires, shown: shown) else { return nil } return (message, shown)"
    static let statusRebuildHead = "var rebuilt: [UInt8]? {"
    static let statusRebuildBody = "ReplySigning.statusMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing, slot: slot, code: code, "
        + "time: time, replyDigest: reply)"
    static let offerCheckLine = "let verified = mac.check(rebuilt.message, signature: claim.signature, pairing: claim.pairing) else { return nil }"
    static let statusCheckLine = "let verified = mac.check(rebuilt, signature: claim.signature, pairing: claim.pairing) else { return nil }"

    static func checkFailures(_ app: [Source]) -> [String] {
        var failures: [String] = []
        failures += pinned(offerVerifyHead, offerVerifyBody, in: offerFile, app, what: "the offer check: rebuild, then check")
        failures += pinned(statusVerifyHead, statusVerifyBody, in: offerFile, app, what: "the status check: rebuild, then check")
        failures += pinned(offerRebuildHead, offerRebuildBody, in: offerFile, app, what: "the offer message rebuilt from the claim")
        failures += pinned(statusRebuildHead, statusRebuildBody, in: offerFile, app, what: "the status message rebuilt from the claim")
        failures += sites(#"\bcheck\b"#, [
            "Model/MacSignature.swift": ["func check(_ message: [UInt8], signature: Data?, pairing: [UInt8]) -> MacVerified? {": 1],
            "Model/ReplyOffer.swift": [offerCheckLine: 1, statusCheckLine: 1],
        ], app, rule: "the Mac-signature check is called in the offer and status checks alone")
        failures += sites(#"\bpinnedPairing\b"#, [
            "Model/PhoneKeyring.swift": ["func pinnedPairing() -> PinnedPairing? {": 1],
            "Model/MacSignature.swift": ["guard let signature, let pinned = keyring.pinnedPairing(), pinned.digest == pairing,": 1],
        ], app, rule: "the pinned pairing is read by the check alone")
        failures += sites(#"\b(?:ReplyOfferCheck|ReplyStatusCheck)\b"#, [
            "Model/ReplyOffer.swift": ["enum ReplyOfferCheck {": 1, "enum ReplyStatusCheck {": 1],
            "Model/ReplyComposer.swift": ["static func refused(_ refusal: ReplyOfferCheck.Refusal) -> Code {": 1,
                                         "switch ReplyOfferCheck.drawable(entry.claim, with: mac) {": 1,
                                         "let status = ReplyStatusCheck.verify(claim, with: mac)": 1,
                                         // #368: each claim checked as it arrives.
                                         "guard case .success = ReplyOfferCheck.drawable(claim, with: mac) else {": 1,
                                         "guard ReplyStatusCheck.verify(claim, with: mac) != nil else {": 1],
        ], app, rule: "the board alone runs the checks; no view does")
        return failures
    }

    @Test func theMacSignatureCheckIsCalledInThePinnedFunctionsAlone() throws {
        let app = try Self.app()
        #expect(Self.checkFailures(app).isEmpty, "\(Self.checkFailures(app))")
        Self.checkCanaries([
            ("a second caller", Self.mutate(app, Self.composerFile) {
                $0 + "\nfunc spare(m: MacSignature, b: [UInt8]) -> Bool { m.check(b, signature: nil, pairing: b) != nil }" }),
            ("a call from a screen file", Self.mutate(app, Self.screenFile) {
                $0 + "\nfunc spare(m: MacSignature, b: [UInt8]) -> MacVerified? { m.check(b, signature: nil, pairing: b) }" }),
            ("the check unapplied", Self.mutate(app, Self.composerFile) { $0 + "\nfunc spare(m: MacSignature) { let c = m.check; _ = c }" }),
            ("the message from another value", Self.mutate(app, Self.offerFile) {
                $0.replacingOccurrences(of: "mac.check(rebuilt.message, signature:", with: "mac.check(claim.label + claim.contextBytes, signature:") }),
            ("the pairing from another value", Self.mutate(app, Self.offerFile) {
                $0.replacingOccurrences(of: Self.offerCheckLine,
                                        with: "let verified = mac.check(rebuilt.message, signature: claim.signature, pairing: rebuilt.shown) "
                                            + "else { return nil }") }),
            ("the version from the record", Self.mutate(app, Self.offerFile) {
                $0.replacingOccurrences(of: "ReplySigning.offerMessage(wireVersion: ReplyWire.wireVersion,",
                                        with: "ReplySigning.offerMessage(wireVersion: wireVersion,") }),
            ("a second read of the pinned pairing", Self.mutate(app, Self.composerFile) {
                $0 + "\nextension ReplyBoard { func spare(k: PhoneKeyring) -> [UInt8]? { k.pinnedPairing()?.digest } }" }),
            ("the status check skips its version", Self.mutate(app, Self.offerFile) {
                $0.replacingOccurrences(of: "guard claim.wireVersion == ReplyWire.wireVersion, let rebuilt = claim.rebuilt,",
                                        with: "guard let rebuilt = claim.rebuilt,") }),
            ("a view runs the check", Self.mutate(app, Self.screenFile) {
                $0 + "\nfunc spare(c: ReplyOfferClaim, m: MacSignature) -> VerifiedOffer? { ReplyOfferCheck.verify(c, with: m) }" }),
        ], app, Self.checkFailures)
        // A doc comment may name the shapes; words that only contain them pass.
        #expect(Self.checkFailures(Self.mutate(app, Self.composerFile) {
            $0 + "\n/// never mac.check(bytes, signature: s, pairing: p) here\nlet spareChecks = 1, checked = true"
        }).isEmpty)
    }

    // MARK: 2. One construction site for each verified type

    static let offerInitHead = "fileprivate init?(_ verified: MacVerified, _ claim: ReplyOfferClaim) {"
    static let offerInitBody = "guard let rebuilt = claim.rebuilt, rebuilt.message == verified.message, claim.pairing == verified.pairing "
        + "else { return nil } slot = claim.slot minted = claim.minted expires = claim.expires pairing = claim.pairing label = claim.label "
        + "contextBytes = claim.contextBytes contextState = claim.contextState shown = rebuilt.shown"
    static let statusInitHead = "fileprivate init?(_ verified: MacVerified, _ claim: ReplyStatusClaim) {"
    static let statusInitBody = "guard let rebuilt = claim.rebuilt, rebuilt == verified.message, claim.pairing == verified.pairing, "
        + "claim.code.allowsReply(byteCount: claim.reply.count) else { return nil } slot = claim.slot time = claim.time code = claim.code "
        + "reply = claim.reply"
    /// Read by no screen and not by the signer: a claim, and the board's
    /// holding of one.
    static let claimWords = #"\b(?:ReplyOfferClaim|ReplyStatusClaim|claim|statusClaim|held|Held|rebuilt)\b"#

    static func constructionFailures(_ app: [Source]) -> [String] {
        var failures: [String] = []
        failures += pinned(offerInitHead, offerInitBody, in: offerFile, app, what: "a verified offer: the rebuilt message and the pairing equal")
        failures += pinned(statusInitHead, statusInitBody, in: offerFile, app, what: "a verified status: the rebuilt message and the pairing equal")
        for copy in CloudKitStructureTests.constructorScanCopies(code(app)) {
            failures += CloudKitStructureTests.appSiteFailures(#"\bVerifiedOffer\s*(?:\.\s*init\s*)?\("#, in: copy,
                                                               allowed: CloudKitStructureTests.appSites(["Model/ReplyOffer.swift": [
                                                                   "return VerifiedOffer(verified, claim)": 1]]),
                                                               rule: "a verified offer is built by the offer check alone")
            failures += CloudKitStructureTests.appSiteFailures(#"\bVerifiedStatus\s*(?:\.\s*init\s*)?\("#, in: copy,
                                                               allowed: CloudKitStructureTests.appSites(["Model/ReplyOffer.swift": [
                                                                   "return VerifiedStatus(verified, claim)": 1]]),
                                                               rule: "a verified status is built by the status check alone")
        }
        failures += sites(#"\binit\s*[?!]?\s*\(\s*_\s+verified\b"#, ["Model/ReplyOffer.swift": [offerInitHead: 1, statusInitHead: 1]], app,
                          rule: "each verified type has one initializer, private to its file")
        for (path, text) in code(app) where path.hasPrefix("\(appDir)/Screen/") || path == signerFile {
            if CloudKitStructureTests.hits(claimWords, in: text) {
                failures.append("\(path) reads a claim — what is drawn or signed is read from a verified value alone")
            }
        }
        failures += RecordPathStructureTests.implicitInitFailures(app, rule: "the verified types are built by name only")
        return CloudKitStructureTests.unique(failures)
    }

    @Test func eachVerifiedTypeIsBuiltAtOneSiteAndNoViewReadsAClaim() throws {
        let app = try Self.app()
        #expect(Self.constructionFailures(app).isEmpty, "\(Self.constructionFailures(app))")
        Self.checkCanaries([
            ("a second site", Self.mutate(app, Self.composerFile) {
                $0 + "\nfunc spare(v: MacVerified, c: ReplyOfferClaim) -> VerifiedOffer? { VerifiedOffer(v, c) }" }),
            ("a second site in the offer's file", Self.mutate(app, Self.offerFile) {
                $0 + "\nfunc spare(v: MacVerified, c: ReplyOfferClaim) -> VerifiedOffer? { VerifiedOffer.init(v, c) }" }),
            ("a verified offer without the equality", Self.mutate(app, Self.offerFile) {
                $0.replacingOccurrences(of: "rebuilt.message == verified.message, claim.pairing == verified.pairing else { return nil }",
                                        with: "claim.pairing == verified.pairing else { return nil }") }),
            ("a verified status without the pairing's equality", Self.mutate(app, Self.offerFile) {
                $0.replacingOccurrences(of: "rebuilt == verified.message, claim.pairing == verified.pairing,", with: "rebuilt == verified.message,") }),
            ("the initializer not private", Self.mutate(app, Self.offerFile) {
                $0.replacingOccurrences(of: Self.offerInitHead, with: "init?(_ verified: MacVerified, _ claim: ReplyOfferClaim) {") }),
            ("a second initializer", Self.mutate(app, Self.offerFile) {
                $0.replacingOccurrences(of: Self.statusInitHead,
                                        with: "init?(_ verified: MacVerified) { return nil }\n\n    " + Self.statusInitHead) }),
            ("a claim drawn directly", Self.mutate(app, Self.screenFile) {
                $0 + "\nfunc spare(b: ReplyBoard, s: [UInt8]) -> [UInt8]? { b.held[s]?.claim.contextBytes }" }),
            ("the signer reads a claim", Self.mutate(app, Self.signerFile) {
                $0 + "\nfunc spare(c: ReplyOfferClaim) -> [UInt8] { c.label }" }),
            ("a verified offer by an implicit init", Self.mutate(app, Self.composerFile) {
                $0 + "\nfunc spare(v: MacVerified, c: ReplyOfferClaim) -> VerifiedOffer? { let o: VerifiedOffer? = .init(v, c); return o }" }),
        ], app, Self.constructionFailures)
        #expect(Self.constructionFailures(Self.mutate(app, Self.screenFile) {
            $0 + "\n/// never board.held[slot]?.claim here\nlet spareHeldOver = 1"
        }).isEmpty)
    }

    // MARK: 3. The text rules and the digests, at their pinned sites

    static func textRuleFailures(_ app: [Source]) -> [String] {
        var failures: [String] = []
        failures += sites(#"\brefusingRow\b"#, [:], app, rule: "no phone source names the wire's row lookup; drafts and contexts are judged as bytes")
        failures += sites(#"\bReplyTextPolicy\b"#, [
            "Model/ReplyOffer.swift": [
                "context.count <= ReplyTextPolicy.maxShownContextByteCount, contextState != .suppressed || context.isEmpty,": 1,
                "guard ReplyTextPolicy.shownContextRefusal(offer.contextBytes) == nil else { return .failure(.shownContext) }": 1],
            "Model/ReplySigner.swift": [
                "guard ReplyWire.isSlot(slot), ReplyTime.seconds(decided) != nil, !text.isEmpty, text.count <= ReplyTextPolicy.maxByteCount,": 1],
            "Model/ReplyComposer.swift": ["switch ReplyTextPolicy.replyRefusal(bytes) {": 1],
        ], app, rule: "the wire's text rules are named at their pinned sites alone")
        failures += sites(#"\bofferShownInput\b"#, ["Model/ReplyOffer.swift": [
            "guard let input = ReplySigning.offerShownInput(label: label, context: contextBytes, contextState: contextState) else { return nil }": 1]],
                          app, rule: "the shown digest's input is built in the offer's rebuild alone")
        failures += sites(#"\btextDigest\s*\("#, ["Model/ReplySigner.swift": [
            "nonisolated static func textDigest(_ text: [UInt8]) -> [UInt8] {": 1, "let digest = textDigest(text)": 1]],
                          app, rule: "the text digest is taken by the signer alone")
        let digests = code(app).filter { Self.replyFiles.contains($0.path) }
        failures += CloudKitStructureTests.appSiteFailures(#"\bSHA256\b"#, in: digests, allowed: CloudKitStructureTests.appSites([
            "Model/ReplyOffer.swift": ["let shown: [UInt8] = Array(SHA256.hash(data: input))": 1],
            "Model/ReplySigner.swift": ["Array(SHA256.hash(data: text))": 1],
        ]), rule: "on the reply path the shown digest and the text digest are taken at their pinned sites alone")
        return failures
    }

    @Test func theTextRulesAndTheDigestsArePinned() throws {
        let app = try Self.app()
        #expect(Self.textRuleFailures(app).isEmpty, "\(Self.textRuleFailures(app))")
        var mutants: [(String, [Source])] = [
            ("the composer judging units through the row lookup", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "switch ReplyTextPolicy.replyRefusal(bytes) {",
                                        with: "switch text.utf16.compactMap({ ReplyTextPolicy.refusingRow(UInt32($0), after: nil, "
                                            + "acceptingTab: false) }).first.map({ ReplyTextPolicy.Refusal.refusedScalar(row: $0) }) {") }),
            ("a context drawn without the rule", Self.mutate(app, Self.offerFile) {
                $0.replacingOccurrences(of: "guard ReplyTextPolicy.shownContextRefusal(offer.contextBytes) == nil else { return .failure(.shownContext) }\n",
                                        with: "") }),
        ]
        for path in [Self.screenFile, Self.fixtureFile] {
            mutants += [
                ("the text rules named in \(path)", Self.mutate(app, path) { $0 + "\nlet spare = ReplyTextPolicy.maxByteCount" }),
                ("the shown digest's input in \(path)", Self.mutate(app, path) {
                    $0 + "\nlet spare = ReplySigning.offerShownInput(label: [], context: [], contextState: .shown)" }),
                ("a digest taken in \(path)", Self.mutate(app, path) { $0 + "\nimport CryptoKit\nlet spare = Array(SHA256.hash(data: [1]))" }),
                ("the text digest taken in \(path)", Self.mutate(app, path) { $0 + "\nlet spare = ReplySigner.textDigest([1])" }),
            ]
        }
        Self.checkCanaries(mutants, app, Self.textRuleFailures)
        #expect(Self.textRuleFailures(Self.mutate(app, Self.screenFile) {
            $0 + "\n/// never ReplyTextPolicy.refusingRow here\nlet spareRefusingRows = 1"
        }).isEmpty)
    }

    // MARK: 4. The stop, create-only, never deleted or overwritten

    static let stopRecordHead = "static func makeStopRecord() -> CKRecord {"
    static let stopRecordBody = "CKRecord(recordType: ReplyWire.RecordType.remoteStop.rawValue, recordID: CKRecord.ID(recordName: "
        + "ReplyWire.remoteStopName, zoneID: CloudKitAlertSource.approvalsZoneID))"
    static let createHead = "static func makeCreateOperation(_ record: CKRecord,"
    static let createBody = "completion: @escaping @Sendable (DecisionWriteOutcome) -> Void) -> CKModifyRecordsOperation { "
        + "let operation = CKModifyRecordsOperation(recordsToSave: [record], recordIDsToDelete: nil) "
        + "operation.savePolicy = .ifServerRecordUnchanged operation.isAtomic = true let configuration = CKOperation.Configuration() "
        + "configuration.qualityOfService = .userInitiated configuration.timeoutIntervalForRequest = 30 "
        + "configuration.timeoutIntervalForResource = 60 operation.configuration = configuration let saved = CreateResult() "
        + "operation.perRecordSaveBlock = { _, result in saved.note(result.map { _ in () }) } "
        + "operation.modifyRecordsResultBlock = { batch in guard let outcome = saved.finish(batch: batch) else { return } "
        + "completion(outcome) } return operation"
    static let stopOutcomeHead = "static func stopOutcome(_ outcome: DecisionWriteOutcome) -> StopOutcome {"
    static let stopOutcomeBody = "switch outcome { case .saved, .alreadyAnswered: return .stopped case .failed: return .failed "
        + "case .unconfirmed: return .unconfirmed }"
    static let replyOutcomeHead = "static func replyOutcome(_ outcome: DecisionWriteOutcome) -> ReplyWriteOutcome {"
    static let replyOutcomeBody = "switch outcome { case .saved: return .saved case .alreadyAnswered: return .taken case .failed: return .failed "
        + "case .unconfirmed: return .unconfirmed }"
    static let replyRecordHead = "static func makeReplyRecord(_ reply: SignedReply) -> CKRecord? {"
    static let replyRecordBody = "guard let name = ReplyWire.name(of: .reply(slot: reply.slot)) else { return nil } "
        + "let record = CKRecord(recordType: ReplyWire.RecordType.reply.rawValue, recordID: CKRecord.ID(recordName: name, "
        + "zoneID: CloudKitAlertSource.approvalsZoneID)) for field in ReplyWire.ReplyField.allCases { let value = replyValue(field, of: reply) "
        + "if ReplyWire.encryptedReplyFields.contains(field) { record.encryptedValues[field.rawValue] = value } "
        + "else { record[field.rawValue] = value } } return record"
    static let replyValueHead = "static func replyValue(_ field: ReplyWire.ReplyField, of reply: SignedReply) -> CKRecordValue {"
    static let replyValueBody = "switch field { case .wireVersion: return ReplyWire.wireVersion as NSNumber case .decided: return reply.decided "
        + "as NSDate case .kind: return ReplyWire.ReplyKind.text.token as NSString case .text: return Data(reply.text) as NSData "
        + "case .signature: return reply.signature as NSData }"
    static let replyWriteHead = "func write(_ reply: SignedReply) async -> ReplyWriteOutcome {"
    static let replyWriteBody = "guard let record = CloudKitReplyRecords.makeReplyRecord(reply) else { return .failed } "
        + "let outcome: DecisionWriteOutcome = await withCheckedContinuation { continuation in "
        + "database.submit(CloudKitReplyRecords.makeCreateOperation(record) { continuation.resume(returning: $0) }) } "
        + "return CloudKitReplyRecords.replyOutcome(outcome)"
    static let stopWriteHead = "func stop() async -> StopOutcome {"
    static let stopWriteBody = "let record = CloudKitReplyRecords.makeStopRecord() "
        + "let outcome: DecisionWriteOutcome = await withCheckedContinuation { continuation in "
        + "database.submit(CloudKitReplyRecords.makeCreateOperation(record) { continuation.resume(returning: $0) }) } "
        + "return CloudKitReplyRecords.stopOutcome(outcome)"
    static let createLine = "let operation = CKModifyRecordsOperation(recordsToSave: [record], recordIDsToDelete: nil)"
    /// #368: the stop check's two lines that read the stop's type and name.
    static let stopCheckTypeLine = "record.recordType == ReplyWire.RecordType.remoteStop.rawValue, record.recordChangeTag == nil,"
    static let stopCheckNameLine = "case .remoteStop? = ReplyWire.readName(record.recordID.recordName) else { return false }"
    /// #368: the two writers' one live construction each.
    static let replyWriterBuilt = "writer: CloudKitReplyWriter(database: database), pushes: source)"
    static let stopWriterBuilt = "stop: database.map { RemoteStop(writer: CloudKitStopWriter(database: $0)) },"
    static let submitLine = "database.submit(CloudKitReplyRecords.makeCreateOperation(record) { continuation.resume(returning: $0) })"

    static func stopFailures(_ app: [Source]) -> [String] {
        var failures: [String] = []
        for (head, body, what) in [(stopRecordHead, stopRecordBody, "the stop record: its one name, no field"),
                                   (createHead, createBody, "the create-only save of one record, nothing deleted"),
                                   (stopOutcomeHead, stopOutcomeBody, "the stop's outcome: one there already reads as stopped"),
                                   (replyOutcomeHead, replyOutcomeBody, "the reply's outcome: the name taken is taken"),
                                   (replyRecordHead, replyRecordBody, "the reply record, through the wire's tables alone"),
                                   (replyValueHead, replyValueBody, "the reply record's values, the reply's own"),
                                   (replyWriteHead, replyWriteBody, "the reply writer: one record, one create-only save"),
                                   (stopWriteHead, stopWriteBody, "the stop writer: one record, one create-only save")] {
            failures += pinned(head, body, in: recordsFile, app, what: what)
        }
        let records = code(app).filter { $0.path == recordsFile }
        let rule = "the reply records' file deletes nothing, overwrites nothing and reads nothing a refusal hands back"
        failures += CloudKitStructureTests.appSiteFailures(#"(?i)delet"#, in: records,
                                                           allowed: CloudKitStructureTests.appSites(["Live/CloudKitReplyRecords.swift": [createLine: 1]]),
                                                           rule: rule)
        failures += CloudKitStructureTests.appSiteFailures(#"\bsavePolicy\b"#, in: records, allowed: CloudKitStructureTests.appSites([
            "Live/CloudKitReplyRecords.swift": ["operation.savePolicy = .ifServerRecordUnchanged": 1]]), rule: rule)
        for (path, text) in records {
            for pattern in [#"\.\s*(?:changedKeys|allKeys)\b(?!\s*\()"#, RecordPathStructureTests.serverRecordReads, #"\bremove\w*"#]
            where CloudKitStructureTests.hits(pattern, in: text) {
                failures.append("'\(pattern)' in \(path) — \(rule)")
            }
        }
        // AMENDED (#368): and on the live database's stop check, which reads
        // them and builds nothing (`RecordPathStructureTests` lock 6c pins it
        // whole).
        failures += sites(#"\bremoteStop(?:Name)?\b"#, [
            "Live/CloudKitReplyRecords.swift": [
                "CKRecord(recordType: ReplyWire.RecordType.remoteStop.rawValue,": 1,
                "recordID: CKRecord.ID(recordName: ReplyWire.remoteStopName, zoneID: CloudKitAlertSource.approvalsZoneID))": 1],
            "Live/CloudKitAlertSource.swift": [Self.stopCheckTypeLine: 1, Self.stopCheckNameLine: 1],
        ], app, rule: "the stop's name and type appear on its record's lines and the stop check's alone")
        // AMENDED (#368): each writer built at its one live site.
        failures += sites(#"\bCloudKitReplyWriter\b"#, ["Live/CloudKitReplyRecords.swift": ["struct CloudKitReplyWriter: ReplyWriter {": 1],
                                                       "Model/RequestInbox.swift": [Self.replyWriterBuilt: 1]], app,
                          rule: "the CloudKit reply writer is built at the live board's site alone")
        failures += sites(#"\bCloudKitStopWriter\b"#, ["Live/CloudKitReplyRecords.swift": ["struct CloudKitStopWriter: StopWriter {": 1],
                                                      "Model/RequestInbox.swift": [Self.stopWriterBuilt: 1]], app,
                          rule: "the stop writer is built at the live inbox's site alone")
        failures += sites(#"\b(?:makeStopRecord|makeReplyRecord|makeCreateOperation)\b"#, ["Live/CloudKitReplyRecords.swift": [
            stopRecordHead: 1, replyRecordHead: 1, createHead: 1, "let record = CloudKitReplyRecords.makeStopRecord()": 1,
            "guard let record = CloudKitReplyRecords.makeReplyRecord(reply) else { return .failed }": 1, submitLine: 2]], app,
                          rule: "each record and the save are built for their one writer alone")
        return failures
    }

    @Test func theStopIsCreatedOnceAndNeverDeletedOrOverwritten() throws {
        let app = try Self.app()
        #expect(Self.stopFailures(app).isEmpty, "\(Self.stopFailures(app))")
        let records = Self.recordsFile
        Self.checkCanaries([
            ("a deletion", Self.mutate(app, records) {
                $0.replacingOccurrences(of: "recordIDsToDelete: nil)", with: "recordIDsToDelete: [record.recordID])") }),
            ("a deletion set on the save", Self.mutate(app, records) {
                $0.replacingOccurrences(of: "        operation.isAtomic = true\n",
                                        with: "        operation.isAtomic = true\n        operation.recordIDsToDelete = [record.recordID]\n") }),
            ("a deletion operation of its own", Self.mutate(app, records) {
                $0 + "\nfunc spare(i: CKRecord.ID) -> CKModifyRecordsOperation { CKModifyRecordsOperation(recordsToSave: nil, "
                    + "recordIDsToDelete: [i]) }" }),
            ("another save policy", Self.mutate(app, records) {
                $0.replacingOccurrences(of: "operation.savePolicy = .ifServerRecordUnchanged", with: "operation.savePolicy = .allKeys") }),
            ("a second save policy line", Self.mutate(app, records) {
                $0.replacingOccurrences(of: "        operation.isAtomic = true\n",
                                        with: "        operation.isAtomic = true\n        operation.savePolicy = .changedKeys\n") }),
            ("the stop record given a field", Self.mutate(app, records) {
                $0.replacingOccurrences(of: Self.stopRecordHead, with: Self.stopRecordHead + "\n        let spare = 1") }),
            ("one there already read as failed", Self.mutate(app, records) {
                $0.replacingOccurrences(of: "case .saved, .alreadyAnswered: return .stopped", with: "case .saved: return .stopped case .alreadyAnswered: return .failed") }),
            ("a conflict's record read", Self.mutate(app, records) {
                $0 + "\nfunc spare(e: CKError) -> CKRecord? { e.serverRecord }" }),
            ("the stop's name elsewhere", Self.mutate(app, Self.composerFile) { $0 + "\nlet spare = ReplyWire.remoteStopName" }),
            ("the stop's type elsewhere", Self.mutate(app, Self.composerFile) { $0 + "\nlet spare = ReplyWire.RecordType.remoteStop" }),
            ("the stop writer built in the app", Self.mutate(app, Self.composerFile) {
                $0 + "\nfunc spare(d: any CloudKitApprovalDatabase) async { _ = await CloudKitStopWriter(database: d).stop() }" }),
            ("the reply writer built in the app", Self.mutate(app, Self.fixtureFile) {
                $0 + "\nfunc spare(d: any CloudKitApprovalDatabase) -> any ReplyWriter { CloudKitReplyWriter(database: d) }" }),
            // #368: a second live writer, the stop's name in another check,
            // and a deletion of the stop built beside its save.
            ("a second stop writer in the live inbox", Self.mutate(app, Self.inboxFile) {
                $0 + "\nfunc spare(d: any CloudKitApprovalDatabase) -> RemoteStop { RemoteStop(writer: CloudKitStopWriter(database: d)) }" }),
            ("a second reply writer in the live inbox", Self.mutate(app, Self.inboxFile) {
                $0 + "\nfunc spare(d: any CloudKitApprovalDatabase) -> any ReplyWriter { CloudKitReplyWriter(database: d) }" }),
            ("the stop's name in a second check", Self.mutate(app, CloudKitStructureTests.cloudKitFile) {
                $0 + "\nfunc spare(n: String) -> Bool { n == ReplyWire.remoteStopName }" }),
            ("the stop deleted by a check's file", Self.mutate(app, CloudKitStructureTests.cloudKitFile) {
                $0 + "\nfunc spare() -> CKModifyRecordsOperation { CKModifyRecordsOperation(recordsToSave: nil, recordIDsToDelete: "
                    + "[CKRecord.ID(recordName: ReplyWire.remoteStopName, zoneID: CloudKitAlertSource.approvalsZoneID)]) }" }),
            ("the save submitted twice", Self.mutate(app, records) {
                $0.replacingOccurrences(of: "            " + Self.submitLine + "\n        }\n        return CloudKitReplyRecords.stopOutcome",
                                        with: "            " + Self.submitLine + "\n            " + Self.submitLine
                                            + "\n        }\n        return CloudKitReplyRecords.stopOutcome") }),
            ("a field written outside the wire's table", Self.mutate(app, records) {
                $0.replacingOccurrences(of: "if ReplyWire.encryptedReplyFields.contains(field) {", with: "if field != .text {") }),
        ], app, Self.stopFailures)
        #expect(Self.stopFailures(Self.mutate(app, records) {
            $0 + "\n/// never deleted, never .allKeys, never error.serverRecord\nlet spareStopped = 1"
        }).isEmpty)
    }

    // MARK: 5. The reply screen draws stored strings alone

    static let screenBans: [String] = [
        #"\bLocalizedStringKey\b"#, #"\b(?:NS)?AttributedString\b"#, #"\battributed\w*"#, #"(?i)markdown"#, #"\bLink\b"#, #"\bopenURL\b"#,
        #"(?i)dataDetector"#, #"\b(?:WKWebView|WebView|WebPage|SFSafariViewController)\b"#, #"\bText\s*\((?!\s*verbatim\s*:)"#,
        #"\bLabel\s*\("#, #"\bButton\s*\((?!\s*action\s*:)"#, #"\bnavigationTitle\b"#, #"\b(?:TextField|TextEditor|SecureField)\b"#,
    ]

    static func screenFailures(_ app: [Source]) -> [String] {
        let screen = CloudKitStructureTests.constructorScanCopies(text(screenFile, in: app))
        var failures: [String] = screen.isEmpty || screen[0].isEmpty ? ["\(screenFile) is not read (the lock would be vacuous)"] : []
        for copy in screen {
            for pattern in screenBans where CloudKitStructureTests.hits(pattern, in: copy) {
                failures.append("'\(pattern)' in \(screenFile) — the reply screen draws stored strings through Text(verbatim:) or the marks")
            }
        }
        if CloudKitStructureTests.matchCount(#"\bText\s*\(\s*verbatim\s*:"#, in: screen.first ?? "") < 5 {
            failures.append("the reply screen draws its words through Text(verbatim:) (the lock would be vacuous)")
        }
        return CloudKitStructureTests.unique(failures)
    }

    @Test func theReplyScreenDrawsStoredStringsAlone() throws {
        let app = try Self.app()
        #expect(Self.screenFailures(app).isEmpty, "\(Self.screenFailures(app))")
        let plants: [String] = [
            "let spare = Text(LocalizedStringKey(\"x\"))", "let spare = AttributedString(\"x\")", "let spare = NSAttributedString(string: \"x\")",
            "let spare = try? AttributedString(markdown: \"x\")", "let spare = Link(\"x\", destination: u)",
            "@Environment(\\.openURL) private var spare", "let spare: UIDataDetectorTypes = .all", "func spare(v: UITextView) { v.dataDetectorTypes = .link }",
            "let spare = WKWebView()", "let spare = Text(\"x\")", "let spare = Text(words)", "let spare = Label(\"x\", systemImage: \"y\")",
            "let spare = Button(\"x\") {}", "func spare(v: UITextView) { v.attributedText = nil }", "let spare = TextField(\"x\", text: t)",
            "let spare = Text(\"x\").navigationTitle(\"y\")",
        ]
        var mutants: [(String, [Source])] = plants.map { plant in (plant, Self.mutate(app, Self.screenFile) { $0 + "\n" + plant }) }
        mutants.append(("the context through a localized key", Self.mutate(app, Self.screenFile) {
            // AMENDED (#442, deliberate): cut again on the call with its tone
            // (was: on the text alone).
            $0.replacingOccurrences(of: "marked(offer.contextText, muted: muted)\n                case .shown:",
                                    with: "Text(LocalizedStringKey(offer.contextText))\n                case .shown:") }))
        // AMENDED (#416, deliberate): the label's one drawing, in the heading
        // both kinds of card share (was: in the open card alone).
        mutants.append(("the label through a key", Self.mutate(app, Self.screenFile) {
            $0.replacingOccurrences(of: "Text(verbatim: label.isEmpty ? ReplyScreen.noLabel : label)",
                                    with: "Text(label.isEmpty ? ReplyScreen.noLabel : label)") }))
        Self.checkCanaries(mutants, app, Self.screenFailures)
        #expect(Self.screenFailures(Self.mutate(app, Self.screenFile) {
            $0 + "\n/// never Text(\"x\"), never a Link or markdown\nlet spareTextual = Text(verbatim: \"x\")"
        }).isEmpty)
    }

    // MARK: 5b. Each status line drawn with its severity, each outcome announced (#381)

    static let captionFile = "\(appDir)/Screen/CaptionLine.swift"
    /// Every status line the screen draws, each at its one site.
    /// AMENDED (#422, deliberate): nine lines, with how many prompts wait
    /// under the last card (was: eight).
    /// AMENDED (#446, deliberate): ten lines, with the last minute's under Send
    /// (was: nine).
    /// AMENDED (#452, deliberate): twelve lines, with an ended card's time that ran
    /// out here and a draft that was not sent (was: ten).
    static let captionSites: [String: Int] = CloudKitStructureTests.appSites(["Screen/ReplyScreen.swift": [
        "CaptionLine(line: Self.emptyLine)": 1,
        "CaptionLine(line: line)": 1,
        "CaptionLine(line: ReplyScreen.suppressedLine)": 1,
        "CaptionLine(line: ReplyScreen.cutLine)": 1,
        "CaptionLine(line: ReplyScreen.verdictLine(composer.verdict))": 1,
        "CaptionLine(line: ReplyScreen.frozenLine)": 1,
        "CaptionLine(line: ReplyScreen.lastMinuteLine)": 1,
        "CaptionLine(line: ReplyScreen.unavailableLine(biometry.kind))": 1,
        "CaptionLine(line: write, confirmation: ReplyScreen.confirmationSymbol(card.write))": 1,
        "CaptionLine(line: ReplyScreen.statusLine(status), confirmation: ReplyScreen.confirmationSymbol(status))": 1,
        "CaptionLine(line: ReplyScreen.timeOverLine)": 1,
        "CaptionLine(line: ReplyScreen.draftUnsentLine)": 1,
    ]])
    static let writeDrawn = "if let write = ReplyScreen.drawnWriteLine(card) { "
        + "CaptionLine(line: write, confirmation: ReplyScreen.confirmationSymbol(card.write)) }"
    /// The caption's glyph and words: a severity's glyph in its tint, a good
    /// outcome's in the accent with its words in the ink.
    /// AMENDED (#413): a line that says how things stand or ended has its
    /// words in the ink too, whatever it says; the glyph's rule is the same.
    static let captionDrawn = "if let glyph = line.severity.symbol ?? confirmation { Image(systemName: glyph) "
        + ".symbolVariant(theme.symbolVariant) .fontWeight(theme.symbolWeight) "
        + ".foregroundStyle(line.severity.symbol == nil ? theme.accent : theme.tint(for: line.severity)) } "
        + "Text(verbatim: line.text) .foregroundStyle(confirmation == nil && !isOutcome ? theme.inkSecondary : theme.ink)"
    /// The reply field, named by its header's words.
    static let fieldNamed = "ReplyTextInput(text: composer.text, editable: !composer.isFrozen, ink: theme.ink, changed: { edit(card.slot, $0) }) "
        + ".accessibilityLabel(Text(verbatim: ReplyScreen.draftHeader))"
    static let outcomeAnnouncedHead = ".onChange(of: cards) { old, new in"
    static let outcomeAnnouncedBody = "guard let text = Self.announcement(from: old, to: new) else { return } "
        + "AccessibilityNotification.Announcement(outcome: text).post()"
    static let outcomeSpokenHead = "init(outcome text: String) {"
    static let outcomeSpokenBody = "var spoken = AttributedString(text) spoken.accessibilitySpeechAnnouncementPriority = .high self.init(spoken)"

    /// The message and the preview, marked, each read by VoiceOver as the
    /// plain text, and an empty one no element.
    /// AMENDED (#442, deliberate): drawn in the tone it is handed, which the
    /// message's two calls hand in, the card's own; the preview hands in none,
    /// and is in the ink (was: in the ink for both).
    static let markedHead = "private func marked(_ text: String, muted: Bool = false) -> some View {"
    static let markedBody = "InputDrawing(input: text, muted: muted).equatable() .accessibilityElement(children: .ignore) "
        + ".accessibilityLabel(Text(verbatim: text)) .accessibilityHidden(text.isEmpty)"
    static let markedSites: [String: Int] = CloudKitStructureTests.appSites(["Screen/ReplyScreen.swift": [
        "marked(offer.contextText, muted: muted)": 2, "marked(composer.text)": 1, markedHead: 1,
    ]])

    static func statusLineFailures(_ app: [Source]) -> [String] {
        var failures = CloudKitStructureTests.appSiteFailures(#"\bCaptionLine\b"#, in: code(app).filter { $0.path == screenFile },
                                                              allowed: captionSites, rule: "each status line is drawn with its severity")
        if !SettingsReachabilityTests.flat(text(screenFile, in: app)).contains(writeDrawn) {
            failures.append("where the reply stands is drawn from its line")
        }
        if CloudKitStructureTests.matchCount(#"\bText\s*\("#, in: text(captionFile, in: app)) != 1
            || !text(captionFile, in: app).contains("Text(verbatim: line.text)") {
            failures.append("the caption draws its line's words through one Text(verbatim:)")
        }
        if !SettingsReachabilityTests.flat(text(captionFile, in: app)).contains(captionDrawn) {
            failures.append("the caption draws a severity in its tint and a good outcome in the accent and the ink")
        }
        if CloudKitStructureTests.matchCount(#"\bReplyTextInput\s*\("#, in: text(screenFile, in: app)) != 1
            || !SettingsReachabilityTests.flat(text(screenFile, in: app)).contains(fieldNamed) {
            failures.append("the one reply field is named by its header's words")
        }
        failures += pinned(markedHead, markedBody, in: screenFile, app, what: "the marked text, read plain")
        failures += CloudKitStructureTests.appSiteFailures(#"\bmarked\s*\("#, in: code(app).filter { $0.path == screenFile }, allowed: markedSites,
                                                           rule: "the message and the preview are drawn marked and read plain")
        failures += pinned(outcomeAnnouncedHead, outcomeAnnouncedBody, in: screenFile, app, what: "each outcome announced")
        failures += pinned(outcomeSpokenHead, outcomeSpokenBody, in: captionFile, app, what: "an outcome spoken over other speech")
        return failures
    }

    @Test func eachStatusLineIsDrawnWithItsSeverityAndEachOutcomeAnnounced() throws {
        let app = try Self.app()
        #expect(Self.statusLineFailures(app).isEmpty, "\(Self.statusLineFailures(app))")
        func screen(_ old: String, _ new: String) -> [Source] {
            Self.mutate(app, Self.screenFile) { $0.replacingOccurrences(of: old, with: new) }
        }
        var mutants: [(String, [Source])] = Self.captionSites.keys.sorted().map { site in
            let drawn = String(site.dropFirst("\(Self.screenFile): ".count))
            let words = drawn.dropFirst("CaptionLine(line: ".count).dropLast().components(separatedBy: ", confirmation: ")[0]
            return ("'\(drawn)' as plain words", screen(drawn, "Text(verbatim: \(words).text)"))
        }
        mutants += [
            ("where the reply stands not drawn", screen("if let write = ReplyScreen.drawnWriteLine(card) {", "if let write = ReplyScreen.outcome(card) {")),
            ("an unconfirmed send warned of twice", screen("if let write = ReplyScreen.drawnWriteLine(card) {",
                                                          "if let write = ReplyScreen.writeLine(card.write) {")),
            ("a sent reply drawn as any line", screen("CaptionLine(line: write, confirmation: ReplyScreen.confirmationSymbol(card.write))",
                                                      "CaptionLine(line: write)")),
            ("a delivered reply drawn as any line", screen(", confirmation: ReplyScreen.confirmationSymbol(status))", ")")),
            ("the reply field unnamed", screen("            .accessibilityLabel(Text(verbatim: ReplyScreen.draftHeader))\n", "")),
            ("the reply field named by the draft", screen(".accessibilityLabel(Text(verbatim: ReplyScreen.draftHeader))",
                                                          ".accessibilityLabel(Text(verbatim: composer.text))")),
            ("the marks read aloud", screen("            .accessibilityElement(children: .ignore)\n            .accessibilityLabel(Text(verbatim: text))\n", "")),
            ("an empty text read as an element", screen("            .accessibilityHidden(text.isEmpty)\n", "")),
            ("the preview's marks read aloud", screen("        marked(composer.text)\n", "        InputDrawing(input: composer.text, muted: false).equatable()\n")),
            ("a second reply field", screen("        header(ReplyScreen.previewHeader)\n",
                                            "        ReplyTextInput(text: composer.text, editable: true, ink: theme.ink, changed: { _ in })\n"
                                                + "        header(ReplyScreen.previewHeader)\n")),
            ("an outcome not announced", screen("            AccessibilityNotification.Announcement(outcome: text).post()\n", "")),
            ("an outcome announced as other speech", screen("Announcement(outcome: text)", "Announcement(text)")),
            ("an outcome other speech cuts off", Self.mutate(app, Self.captionFile) {
                $0.replacingOccurrences(of: "accessibilitySpeechAnnouncementPriority = .high", with: "accessibilitySpeechAnnouncementPriority = .low") }),
            ("a good outcome's words in the quiet ink", Self.mutate(app, Self.captionFile) {
                $0.replacingOccurrences(of: "confirmation == nil && !isOutcome ? theme.inkSecondary : theme.ink", with: "theme.inkSecondary") }),
            ("a state's words in the quiet ink", Self.mutate(app, Self.captionFile) {
                $0.replacingOccurrences(of: "confirmation == nil && !isOutcome ?", with: "confirmation == nil ?") }),
            ("every outcome's glyph a good one's", Self.mutate(app, Self.captionFile) {
                $0.replacingOccurrences(of: "line.severity.symbol == nil ? theme.accent", with: "isOutcome ? theme.accent") }),
            ("a good outcome's glyph not drawn", Self.mutate(app, Self.captionFile) {
                $0.replacingOccurrences(of: "line.severity.symbol ?? confirmation {", with: "line.severity.symbol {") }),
            ("the caption's words through a key", Self.mutate(app, Self.captionFile) {
                $0.replacingOccurrences(of: "Text(verbatim: line.text)", with: "Text(LocalizedStringKey(line.text))") }),
        ]
        Self.checkCanaries(mutants, app, Self.statusLineFailures)
        #expect(Self.statusLineFailures(Self.mutate(app, Self.screenFile) {
            $0 + "\n/// never a bare CaptionLine here\nlet spareCaptionLines = 1"
        }).isEmpty)
    }

    // MARK: 5c. The field above the keyboard, the headings and a button that is off (#392)

    static let buttonFile = "\(appDir)/Screen/RequestButtonStyle.swift"
    /// The field's part of the page, from its making to its removal: the
    /// keyboard followed for this view alone, one turn of the main queue
    /// after the system says it is up, and let go of with it; the space
    /// around it from the theme and Reduce Motion from the environment, read
    /// at every update; the focus asked for first; the page's end over the
    /// keyboard reckoned in one place; one scroll, the system's own; and at
    /// the removal the keyboard's row hidden, and a field without the focus no
    /// longer typed in or selected.
    static let keyboardPins: [(head: String, body: String, what: String)] = [
        ("func makeUIView(context: Context) -> UITextView {",
         "let view = UITextView() Self.configure(view) view.font = UIFont.preferredFont(forTextStyle: .body) "
            + "view.adjustsFontForContentSizeCategory = true view.backgroundColor = .clear view.delegate = context.coordinator "
            // AMENDED (#415, deliberate): the keyboard's row, handed to a field
            // that can be typed in alone (was: no row).
            + "if editable { view.inputAccessoryView = KeyboardDoneBar(for: view, theme: context.environment.theme) } "
            + "context.coordinator.followKeyboard(for: view) return view", "the field's making"),
        ("func updateUIView(_ view: UITextView, context: Context) {",
         // AMENDED (#415, deliberate): the page's word on the keyboard and
         // the height of what stays with the field, read from the environment
         // (was: neither read).
         "context.coordinator.changed = changed context.coordinator.margin = context.environment.theme.rowGap "
            + "context.coordinator.reduceMotion = context.environment.accessibilityReduceMotion "
            + "context.coordinator.cover = context.environment.keyboardCover context.coordinator.part = context.environment.draftPart "
            + "if view.text != text { view.text = text } "
            // AMENDED (#439, deliberate): the whole text laid out once the ink
            // is written on it (was: the ink last).
            + "view.isEditable = editable view.textColor = UIColor(ink) "
            + "if let layout = view.textLayoutManager { layout.ensureLayout(for: layout.documentRange) }", "the field's update"),
        // AMENDED (#415, deliberate): the removal told to the page too (was:
        // the keyboard let go of alone).
        // AMENDED (#449, deliberate): then the field's row hidden, whether the
        // field has the focus or not, and after that a field without the focus
        // neither editable nor selectable (was: the keyboard let go of, and the
        // page told).
        ("static func dismantleUIView(_ view: UITextView, coordinator: Coordinator) {",
         "coordinator.stopFollowingKeyboard() coordinator.cover?.ends(view) view.inputAccessoryView?.isHidden = true "
            + "if !view.isFirstResponder { view.isEditable = false view.isSelectable = false }", "the field's removal"),
        // AMENDED (#415, deliberate): the beginning and the end of the editing
        // are told to the page, the beginning by a field that can be typed in
        // alone; and between them what is under the field is followed (was:
        // neither read).
        ("func textViewDidBeginEditing(_ textView: UITextView) {",
         "if textView.isEditable { cover?.begins(textView) } part?.grown = { [weak self, weak textView] in DispatchQueue.main.async { "
            + "guard let self, let textView else { return } self.reveal(textView, typing: true) } }", "the beginning of the editing told"),
        ("func textViewDidEndEditing(_ textView: UITextView) {", "cover?.ends(textView) part?.grown = nil", "the end of the editing told"),
        ("func textViewDidChange(_ textView: UITextView) {", "changed(textView.text ?? \"\") reveal(textView, typing: true)", "a change handed on"),
        ("func followKeyboard(for view: UITextView, center: NotificationCenter = .default) {",
         "keyboard = center.publisher(for: UIResponder.keyboardDidShowNotification).receive(on: DispatchQueue.main) "
            + ".sink { [weak self, weak view] _ in guard let self, let view else { return } self.reveal(view, typing: false) }", "the keyboard followed"),
        ("func stopFollowingKeyboard() {", "keyboard?.cancel() keyboard = nil", "the keyboard let go of"),
        ("private func reveal(_ view: UITextView, typing: Bool) {",
         "guard view.isFirstResponder else { return } var parent = view.superview "
            + "while let next = parent, !(next is UIScrollView) { parent = next.superview } guard let page = parent as? UIScrollView else { return } "
            + "let caret = view.selectedTextRange.map { view.caretRect(for: $0.end) } ?? view.bounds "
            // AMENDED (#415, deliberate): the height of what stays with the
            // field handed on, and no animation over more than one page (was:
            // the field alone, animated however far).
            // AMENDED (#415, deliberate): the page's end taken from the
            // keyboard's own row where it stands over the page, and as much
            // more asked of the system (was: the inset's end, and the target
            // as it is).
            + "let shown = page.bounds.inset(by: page.adjustedContentInset) var edge: CGFloat? if let row = view.inputAccessoryView, let screen = row.window?.screen { "
            + "edge = page.convert(row.convert(row.bounds, to: screen.coordinateSpace), from: screen.coordinateSpace).minY } "
            + "let (visible, past) = ReplyTextInput.space(page: page.bounds, shown: shown, row: edge) "
            + "guard var target = ReplyTextInput.target(field: view.convert(view.bounds, to: page), line: view.convert(caret, to: page), "
            + "part: part?.height ?? 0, visible: visible, margin: margin, typing: typing) else { return } "
            + "let isFar = max(visible.minY - target.minY, target.maxY - visible.maxY) > page.bounds.height "
            + "target = ReplyTextInput.asked(target, past: past) "
            + "page.scrollRectToVisible(target, animated: !reduceMotion && !isFar)", "the page's one scroll"),
        // #415: the page's end over the keyboard, whole.
        ("nonisolated static func space(page: CGRect, shown: CGRect, row: CGFloat?) -> (visible: CGRect, past: CGFloat) {",
         "guard let row else { return (shown, 0) } let past = row < page.maxY ? shown.maxY - row : 0 var visible = shown "
            + "visible.size.height = max(0, shown.height - past) return (visible, past)", "the page's end over the keyboard"),
        ("nonisolated static func asked(_ target: CGRect, past: CGFloat) -> CGRect {",
         "var asked = target asked.size.height = max(1, target.height + past) return asked", "the page's end over the keyboard, asked of the system"),
    ]
    /// The keyboard's row is named three times in the app: where it is handed
    /// to its field, where the page's one scroll reads its place (#415), and
    /// where it is hidden as its field is removed.
    /// AMENDED (#449, deliberate): three sites, the third the row hidden at the
    /// removal (was: two, handed and read).
    static let rowSites: [String: Int] = CloudKitStructureTests.appSites(["Screen/ReplyScreen.swift": [
        "if editable { view.inputAccessoryView = KeyboardDoneBar(for: view, theme: context.environment.theme) }": 1,
        "if let row = view.inputAccessoryView, let screen = row.window?.screen {": 1,
        rowHidden: 1,
    ]])
    /// The one statement that hides a field's row.
    static let rowHidden = "view.inputAccessoryView?.isHidden = true"
    /// The app's one naming of UIKit's hidden switch (#449): the row's, set to
    /// hidden at its field's removal. None in the row's own file.
    static let hiddenSites: [String: Int] = CloudKitStructureTests.appSites(["Screen/ReplyScreen.swift": [rowHidden: 1]])
    /// A text view's two switches (#449): editable, set by the field's update
    /// and at its removal and read as its editing begins; selectable, set at
    /// the removal alone.
    static let switchSites: [String: Int] = CloudKitStructureTests.appSites(["Screen/ReplyScreen.swift": [
        "view.isEditable = editable": 1, "if textView.isEditable { cover?.begins(textView) }": 1,
        "view.isEditable = false": 1, selectionOff: 1,
    ]])
    /// The app's one follower of the keyboard and its one scroll by code.
    /// AMENDED (#415, deliberate): and the page's one reading of the word that
    /// the keyboard has gone, in the turn it is said (was: the follower alone).
    static let keyboardSites: [String: Int] = CloudKitStructureTests.appSites(["Screen/ReplyScreen.swift": [
        "keyboard = center.publisher(for: UIResponder.keyboardDidShowNotification).receive(on: DispatchQueue.main)": 1,
    ], "Screen/ReplyFieldParts.swift": [
        "word = center.publisher(for: UIResponder.keyboardDidHideNotification).sink { [weak self] _ in self?.keyboardHasGone() }": 1,
    ]])
    /// AMENDED (#415, deliberate): the one scroll, without animation where it
    /// goes far too (was: under Reduce Motion alone).
    static let scrollSites: [String: Int] = CloudKitStructureTests.appSites(["Screen/ReplyScreen.swift": [
        "page.scrollRectToVisible(target, animated: !reduceMotion && !isFar)": 1,
    ]])

    /// The screen's title, in both roots under an inline bar, each offer's
    /// label and each section's header are headings; the field's least
    /// height follows the text; an empty draft leaves no row under the
    /// preview's header, whose place is kept and which is neither drawn nor
    /// read then (#446). Each as often as it stands. AMENDED (#413): the title
    /// in the sheets' one title font, a section's header in the main screen's.
    static let screenShapes: [(shape: String, count: Int)] = [
        (".navigationBarTitleDisplayMode(.inline) .toolbar { ToolbarItem(placement: .principal) { Text(verbatim: ReplyScreen.title) "
            + ".font(theme.sheetTitleFont) .foregroundStyle(theme.ink) .accessibilityAddTraits(.isHeader) }", 2),
        // AMENDED (#416, deliberate): the label's one drawing, a heading on
        // both kinds of card, and the open card's call of it with its offer's
        // own label and age (was: drawn in the open card alone). The ended
        // card's call is pinned in lock 11.
        // AMENDED (#442, deliberate): in the secondary ink on a finished card
        // (was: in the ink on every card).
        ("Text(verbatim: label.isEmpty ? ReplyScreen.noLabel : label) .font(theme.metaFont) .foregroundStyle(muted ? theme.inkSecondary : theme.ink) "
            + ".accessibilityAddTraits(.isHeader)", 1),
        // #442: and a finished card lies flat, by the one function.
        (".themedCard(castsShadow: !muted) } private var muted: Bool { ReplyScreen.mutesCard(card) }", 1),
        ("case .open(let offer): heading(offer.labelText, ReplyScreen.ageLine(minted: offer.mintedAt, now: now)) "
            + "header(ReplyScreen.contextHeader)", 1),
        ("private func header(_ words: String) -> some View { Text(verbatim: words) .font(theme.shelfFont) "
            + ".foregroundStyle(theme.inkSecondary) .accessibilityAddTraits(.isHeader) }", 1),
        (".isHeader", 4),
        // AMENDED (#416, deliberate): the shared heading, declared once and
        // called once by each kind of card (was: the label's drawing, once).
        ("heading(", 3),
        ("@ScaledMetric(relativeTo: .body) private var fieldHeight: CGFloat = 88", 1),
        (".frame(minHeight: max(theme.minTouchTarget * 2, fieldHeight))", 1),
        // AMENDED (#446, deliberate): the preview's header is drawn and read
        // under the preview's own condition, and its place is kept (was: drawn
        // and read for every draft).
        (previewDrawn, 1),
        // #416: the one clock, in both roots, and the cards drawn for its
        // moment.
        (".task(id: board.expiries) { await PendingRequestSheet.follow(clock: clock, closes: { board.nextClose(after: $0) }, "
            + "redraw: { now = $0 }) }", 2),
        ("board.cards(at: now)", 2),
    ]
    /// A button that is off: its ink by its state, and no shadow.
    static let buttonShapes: [String] = [
        "@Environment(\\.isEnabled) private var isEnabled",
        ".foregroundStyle(RequestButtonStyle.ink(emphasis, isEnabled: isEnabled, in: theme))",
        "ThemedSurface(fill: theme.surface, cornerRadius: theme.cornerRadius, castsShadow: isEnabled)",
    ]

    static func layoutFailures(_ app: [Source]) -> [String] {
        var failures: [String] = keyboardPins.flatMap { pinned($0.head, $0.body, in: screenFile, app, what: $0.what) }
        failures += CloudKitStructureTests.appSiteFailures(#"\bkeyboard\w*Notification\b"#, in: code(app), allowed: keyboardSites,
                                                           rule: "one field follows the keyboard up, and the page reads that it has gone")
        failures += CloudKitStructureTests.appSiteFailures(#"\b(?:scrollRectToVisible|setContentOffset|contentOffset|scrollTo)\b"#, in: code(app),
                                                           allowed: scrollSites, rule: "one scroll by code, without animation under Reduce Motion")
        failures += CloudKitStructureTests.appSiteFailures(#"\binputAccessoryView\b"#, in: code(app), allowed: rowSites,
                                                           rule: "the keyboard's row is handed to its field, its place is read by the one scroll, and it is hidden at its field's removal")
        failures += CloudKitStructureTests.appSiteFailures(#"\bisHidden\b"#, in: code(app), allowed: hiddenSites,
                                                           rule: "a field's row is hidden as the field is removed, and nothing shows it again")
        failures += CloudKitStructureTests.appSiteFailures(#"\bis(?:Editable|Selectable)\b"#, in: code(app), allowed: switchSites,
                                                           rule: "a field is made editable by its update alone, and neither editable nor selectable at its removal")
        let screen = SettingsReachabilityTests.flat(text(screenFile, in: app))
        for (shape, count) in screenShapes where CloudKitStructureTests.occurrences(of: shape, in: screen) != count {
            failures.append("the reply screen holds '\(shape)' \(count) times")
        }
        let button = SettingsReachabilityTests.flat(text(buttonFile, in: app))
        failures += buttonShapes.filter { !button.contains($0) }.map { "the button lost '\($0)'" }
        return failures
    }

    @Test func theFieldFollowsTheKeyboardAndTheHeadingsStand() throws {
        let app = try Self.app()
        #expect(Self.layoutFailures(app).isEmpty, "\(Self.layoutFailures(app))")
        func screen(_ old: String, _ new: String) -> [Source] {
            Self.mutate(app, Self.screenFile) { $0.replacingOccurrences(of: old, with: new) }
        }
        func button(_ old: String, _ new: String) -> [Source] {
            Self.mutate(app, Self.buttonFile) { $0.replacingOccurrences(of: old, with: new) }
        }
        /// `old` changed at its last site alone: the sheet's, after the
        /// fixture root's.
        func sheet(_ old: String, _ new: String) -> [Source] {
            Self.mutate(app, Self.screenFile) { text in
                guard let last = text.range(of: old, options: .backwards) else { return text }
                return text.replacingCharacters(in: last, with: new)
            }
        }
        /// The open card with one heading more, above its draft.
        func secondHeading(_ words: String) -> [Source] {
            let draft = "                if let composer = card.composer {\n"
            return screen(draft, "                heading(\(words), ReplyScreen.ageLine(minted: offer.mintedAt, now: now))\n" + draft)
        }
        let title = "                            .foregroundStyle(theme.ink)\n                            .accessibilityAddTraits(.isHeader)\n"
        /// The removal's own lines (#449).
        let hide = "        \(Self.rowHidden)\n"
        let locked = "        if !view.isFirstResponder {\n            view.isEditable = false\n            \(Self.selectionOff)\n        }\n"
        func settings(_ line: String) -> [Source] {
            Self.mutate(app, Self.settingsFile) { $0 + "\nfunc spare(view: UITextView) { \(line) }" }
        }
        let mutants: [(String, [Source])] = [
            ("the focus not asked for", screen("            guard view.isFirstResponder else { return }\n", "")),
            ("the page moved with animation under Reduce Motion", screen("animated: !reduceMotion && !isFar)", "animated: !isFar)")),
            ("Reduce Motion not read", screen("        context.coordinator.reduceMotion = context.environment.accessibilityReduceMotion\n", "")),
            ("the space around the field not the theme's", screen("context.environment.theme.rowGap", "0")),
            ("the line being typed not followed", screen("            reveal(textView, typing: true)\n", "")),
            ("the keyboard not followed", screen("        context.coordinator.followKeyboard(for: view)\n", "")),
            ("the keyboard followed past the field", screen("        coordinator.stopFollowingKeyboard()\n", "")),
            // AMENDED (#415, deliberate): sixteen new (was: none).
            ("a long way with animation", screen("animated: !reduceMotion && !isFar)", "animated: !reduceMotion)")),
            ("the verdict left out of the scroll", screen("part: part?.height ?? 0, ", "")),
            ("the verdict followed past the focus", screen("            part?.grown = nil\n", "")),
            ("the field held by the verdict's follower", screen("part?.grown = { [weak self, weak textView] in", "part?.grown = { [self, textView] in")),
            ("the beginning of the editing not told", screen("            if textView.isEditable { cover?.begins(textView) }\n", "")),
            ("the beginning told by a field that is read only", screen("if textView.isEditable { cover?.begins(textView) }", "cover?.begins(textView)")),
            ("the removal not told", screen("        coordinator.cover?.ends(view)\n", "")),
            ("the row handed to every field", screen("        if editable { view.inputAccessoryView = KeyboardDoneBar(for: view, theme: context.environment.theme) }\n",
                                                     "        view.inputAccessoryView = KeyboardDoneBar(for: view, theme: context.environment.theme)\n")),
            ("the page's end left to the inset", screen("shown: shown, row: edge)", "shown: shown, row: nil)")),
            ("the row counted where it stands under the page", screen("row < page.maxY ? shown.maxY - row : 0", "shown.maxY - row")),
            ("what is asked of the system not made longer", screen("            target = ReplyTextInput.asked(target, past: past)\n", "")),
            ("the three judged to fit by the inset", screen("visible: visible, margin: margin", "visible: shown, margin: margin")),
            ("the row's place read in a second place", Self.mutate(app, Self.settingsFile) {
                $0 + "\nfunc spare(v: UITextView) -> CGFloat? { v.inputAccessoryView?.frame.minY }" }),
            ("a second reading of the word that the keyboard has gone", Self.mutate(app, Self.screenFile) {
                $0 + "\nlet spare = NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)" }),
            ("the word that the keyboard has come up read by the page", Self.mutate(app, Self.fieldFile) {
                $0 + "\nlet spare = NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)" }),
            ("the word put off to a later turn", Self.mutate(app, Self.fieldFile) {
                $0.replacingOccurrences(of: "keyboardDidHideNotification).sink", with: "keyboardDidHideNotification).receive(on: DispatchQueue.main).sink") }),
            ("the field held by its follower", screen("[weak self, weak view]", "[self, view]")),
            ("the page moved before it knows the keyboard's height", screen(".receive(on: DispatchQueue.main)\n", "\n")),
            ("a second follower of the keyboard", Self.mutate(app, Self.settingsFile) {
                $0 + "\nlet spare = NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)" }),
            ("a second scroll by code", Self.mutate(app, Self.settingsFile) {
                $0 + "\nfunc spare(v: UIScrollView) { v.setContentOffset(.zero, animated: true) }" }),
            ("the title no heading, in one root", sheet(title, "                            .foregroundStyle(theme.ink)\n")),
            ("the large title's band, in one root", sheet("                .navigationBarTitleDisplayMode(.inline)\n", "")),
            // AMENDED (#416, deliberate): the label in the shared heading
            // (was: in the open card).
            // AMENDED (#442, deliberate): cut again on the label's two inks (was:
            // on its one).
            ("the label no heading", screen("            .foregroundStyle(muted ? theme.inkSecondary : theme.ink)\n            .accessibilityAddTraits(.isHeader)\n",
                                            "            .foregroundStyle(muted ? theme.inkSecondary : theme.ink)\n")),
            ("a finished card's label in the ink", screen(".foregroundStyle(muted ? theme.inkSecondary : theme.ink)", ".foregroundStyle(theme.ink)")),
            ("a finished card still raised", screen(".themedCard(castsShadow: !muted)", ".themedCard()")),
            ("every card finished", screen("private var muted: Bool { ReplyScreen.mutesCard(card) }", "private var muted: Bool { true }")),
            ("the open card named by its message", screen("heading(offer.labelText, ", "heading(offer.contextText, ")),
            ("a second heading on the open card, its label", secondHeading("offer.labelText")),
            ("a second heading on the open card, its message", secondHeading("offer.contextText")),
            ("the clock's line taken out of the sheet", sheet("        .task(id: board.expiries) {\n            await PendingRequestSheet.follow("
                + "clock: clock, closes: { board.nextClose(after: $0) }, redraw: { now = $0 })\n        }\n", "")),
            ("the sheet's cards for another moment", sheet("board.cards(at: now)", "board.cards(at: .now)")),
            ("a section's header no heading", screen("            .foregroundStyle(theme.inkSecondary)\n            .accessibilityAddTraits(.isHeader)\n",
                                                     "            .foregroundStyle(theme.inkSecondary)\n")),
            ("the field's height fixed", screen("max(theme.minTouchTarget * 2, fieldHeight)", "theme.minTouchTarget * 2")),
            ("an empty row under the preview's header", screen("        if !composer.text.isEmpty {\n            marked(composer.text)\n        }\n",
                                                               "        marked(composer.text)\n")),
            ("a button that is off in its own ink", button("isEnabled: isEnabled,", "isEnabled: true,")),
            ("a button that is off with its shadow", button(", castsShadow: isEnabled)", ")")),
        ]
        Self.checkCanaries(mutants, app, Self.layoutFailures)
        // #449: a field that has left the page.
        let leaving: [(String, [Source])] = [
            ("the row left shown at the removal", screen(hide, "")),
            ("the row hidden only where the field has no focus", screen(hide + "        if !view.isFirstResponder {\n",
                                                                       "        if !view.isFirstResponder {\n    " + hide)),
            ("the focus read before the row is hidden", screen(hide + "        if !view.isFirstResponder {\n",
                                                              "        let hasFocus = view.isFirstResponder\n" + hide + "        if !hasFocus {\n")),
            ("the switches set for a field with the focus too", screen(locked, "        view.isEditable = false\n        \(Self.selectionOff)\n")),
            ("a field that has left still editable", screen("            view.isEditable = false\n", "")),
            ("a field that has left still selectable", screen("            \(Self.selectionOff)\n", "")),
            ("the row set back to shown through its field", settings("view.inputAccessoryView?.isHidden = false")),
            ("the row set back to shown in its own file", Self.mutate(app, Self.fieldFile) {
                $0 + "\nextension KeyboardDoneBar { func spare() { isHidden = false } }" }),
            ("the row hidden by its opacity", screen(hide, "        view.inputAccessoryView?.alpha = 0\n")),
            ("the row taken out of its holder", screen(hide, "        view.inputAccessoryView?.removeFromSuperview()\n")),
            ("the field's row set to nil", screen(hide, "        view.inputAccessoryView = nil\n")),
            ("the row hidden at a second site", settings(Self.rowHidden)),
            ("a field made editable at one site more", settings("view.isEditable = true")),
            ("a field made selectable at one site more", settings("view.isSelectable = true")),
            ("the removal's lines in the field's update", Self.mutate(app, Self.screenFile) {
                $0.replacingOccurrences(of: hide + locked, with: "")
                    .replacingOccurrences(of: "        view.isEditable = editable\n", with: "        view.isEditable = editable\n" + hide + locked) }),
            ("selection turned off on a condition of the line after it", screen("            \(Self.selectionOff)\n",
                                                                               "            \(Self.selectionOff)\n                || true\n")),
        ]
        Self.checkCanaries(leaving, app, Self.layoutFailures)
        #expect(Self.layoutFailures(Self.mutate(app, Self.screenFile) {
            $0 + "\n/// never a second keyboardWillShowNotification, never setContentOffset\nlet spareKeyboard = 1"
        }).isEmpty)
    }

    // MARK: 5d. The keyboard over the page, and what stands above Send (#415)

    /// What the page knows of the keyboard, whole: no frame, no time, no text
    /// and no slot, and nothing taken from the system's word.
    static let coverHead = "final class KeyboardCover {"
    static let coverBody = "private(set) var isUp = false @ObservationIgnored private var edited: Set<ObjectIdentifier> = [] "
        + "@ObservationIgnored private var word: AnyCancellable? init(center: NotificationCenter = .default) { "
        + "word = center.publisher(for: UIResponder.keyboardDidHideNotification).sink { [weak self] _ in self?.keyboardHasGone() } } "
        + "func begins(_ field: UITextView) { edited.insert(ObjectIdentifier(field)) isUp = true } "
        + "func ends(_ field: UITextView) { edited.remove(ObjectIdentifier(field)) } "
        + "private func keyboardHasGone() { if edited.isEmpty { isUp = false } }"
    /// Where it is made, handed down and told outside its own file, each line
    /// with how often it names it; and the one line that reads it, Send's
    /// second.
    static let coverSites: [String: [String: Int]] = ["Screen/ReplyScreen.swift": [
        "@State var cover = KeyboardCover()": 2, ".environment(\\.keyboardCover, cover)": 2,
        "@Environment(\\.keyboardCover) private var keyboardCover": 2, sendWaits: 1,
        "context.coordinator.cover = context.environment.keyboardCover": 2, "var cover: KeyboardCover?": 2,
        "coordinator.cover?.ends(view)": 1, "if textView.isEditable { cover?.begins(textView) }": 1, "cover?.ends(textView)": 1,
    ]]
    static let sendWaits = ".disabled(keyboardCover?.isUp != false)"
    /// The draft's part of a card, whole: the field, the preview and the
    /// verdict of one draft, measured together, at most the frozen line, and
    /// then Send, handed that draft's bytes and on offer by two lines.
    /// AMENDED (#415, deliberate): the line in Send's place in Send's least
    /// height (was: at its own height), and the height measured with the draft
    /// it is of (was: the height alone).
    /// AMENDED (#446, deliberate): the preview's header is drawn and read with
    /// the preview (was: for every draft); Send's label is its words with the
    /// biometric's glyph (was: its words alone); and after the two lines that say
    /// when Send is on offer, in Send's own branch, the last minute's line (was:
    /// nothing).
    static let draftHead = "@ViewBuilder private func draft(_ composer: ReplyComposer) -> some View {"
    static let draftBody = "header(ReplyScreen.draftHeader) VStack(alignment: .leading, spacing: theme.innerGap * 2) { written(composer) } "
        + ".environment(\\.draftPart, part) .onGeometryChange(for: DraftPart.Measure.self) { [text = composer.text] three in "
        + "DraftPart.Measure(height: three.size.height, draft: text) } action: { part.measure = $0 } "
        + "if composer.isFrozen { CaptionLine(line: ReplyScreen.frozenLine) .outcomeLines() } " + sendDrawn
    static let writtenHead = "@ViewBuilder private func written(_ composer: ReplyComposer) -> some View {"
    /// The preview's header and the preview, under one condition: the header's
    /// place is kept where neither is drawn.
    static let previewDrawn = "header(ReplyScreen.previewHeader) .opacity(composer.text.isEmpty ? 0 : 1) "
        + ".accessibilityHidden(composer.text.isEmpty) if !composer.text.isEmpty { marked(composer.text) }"
    static let writtenBody = fieldNamed
        + " .frame(minHeight: max(theme.minTouchTarget * 2, fieldHeight)) "
        + ".background { ThemedSurface(fill: theme.surface, cornerRadius: theme.cornerRadius, castsShadow: false) } "
        + previewDrawn + " "
        + "CaptionLine(line: ReplyScreen.verdictLine(composer.verdict))"
    /// Under Send: only on an open card, from its own offer's end, by the open
    /// prompt's minutes.
    static let lastMinuteDrawn = "if case .open(let offer) = card.kind, "
        + "RequestStatus.minutesLeft(until: offer.expiresAt, now: now) < 1 { "
        + "CaptionLine(line: ReplyScreen.lastMinuteLine) .outcomeLines() }"
    static let sendDrawn = "if case .available(let kind) = biometry { "
        + "GatedButton(target: card.slot, bytes: composer.bytes, terms: terms, action: { send(card.slot) }) { "
        + "Label { Text(verbatim: ReplyScreen.sendTitle(kind, again: composer.isFrozen)) } icon: { Image(systemName: kind.symbol) } } "
        + ".buttonStyle(RequestButtonStyle(emphasis: .accent)) "
        + ".disabled(!card.canSend) " + sendWaits + " " + lastMinuteDrawn + " } else { "
        + "CaptionLine(line: ReplyScreen.unavailableLine(biometry.kind)) .frame(minHeight: theme.minTouchTarget) .padding(.vertical, theme.innerGap) }"

    static func coverFailures(_ app: [Source]) -> [String] {
        var failures: [String] = pinned(coverHead, coverBody, in: fieldFile, app, what: "what the page knows of the keyboard")
        failures += sites(#"\b(?:KeyboardCover|keyboardCover|cover)\b"#, coverSites, app.filter { $0.path != fieldFile },
                          rule: "the keyboard is told by its field")
        failures += sites(#"\.\s*isUp\b"#, ["Screen/ReplyScreen.swift": [sendWaits: 1]], app, rule: "the keyboard is read by Send's one line")
        failures += pinned(draftHead, draftBody, in: screenFile, app, what: "the draft's part of a card")
        failures += pinned(writtenHead, writtenBody, in: screenFile, app, what: "what stays together over the keyboard")
        let screen: String = code(app).first { $0.path == screenFile }?.text ?? ""
        if CloudKitStructureTests.hits(#"\b(?:lineLimit|truncationMode|minimumScaleFactor|allowsTightening)\b"#, in: screen) {
            failures.append("the reply screen cuts what is drawn")
        }
        return failures
    }

    @Test func sendWaitsForTheKeyboardUnderThePreviewAndTheVerdict() throws {
        let app = try Self.app()
        #expect(Self.coverFailures(app).isEmpty, "\(Self.coverFailures(app))")
        func screen(_ old: String, _ new: String) -> [Source] {
            Self.mutate(app, Self.screenFile) { $0.replacingOccurrences(of: old, with: new) }
        }
        func field(_ old: String, _ new: String) -> [Source] {
            Self.mutate(app, Self.fieldFile) { $0.replacingOccurrences(of: old, with: new) }
        }
        let line = "            .disabled(keyboardCover?.isUp != false)\n"
        let verdict = "        CaptionLine(line: ReplyScreen.verdictLine(composer.verdict))\n"
        /// The room of the line in Send's place, and the end of the branch it
        /// stands in.
        let room = "                .frame(minHeight: theme.minTouchTarget)\n                .padding(.vertical, theme.innerGap)\n"
        let end = room + "        }\n"
        /// The last minute's line as it stands under Send, and the header with
        /// what decides whether it is drawn and read.
        let last = "            if case .open(let offer) = card.kind, RequestStatus.minutesLeft(until: offer.expiresAt, now: now) < 1 {\n"
            + "                CaptionLine(line: ReplyScreen.lastMinuteLine)\n                    .outcomeLines()\n            }\n"
        let send = "            GatedButton(target: card.slot, "
        let header = "        header(ReplyScreen.previewHeader)\n"
        let (drawn, heard) = ("            .opacity(composer.text.isEmpty ? 0 : 1)\n", "            .accessibilityHidden(composer.text.isEmpty)\n")
        let preview = "        if !composer.text.isEmpty {\n"
        func moved(_ text: String, before place: String) -> [Source] {
            Self.mutate(app, Self.screenFile) { $0.replacingOccurrences(of: text, with: "").replacingOccurrences(of: place, with: text + place) }
        }
        Self.checkCanaries([
            ("Send on offer whatever the keyboard", screen(line, "")),
            ("nothing known counts as gone", screen("keyboardCover?.isUp != false", "keyboardCover?.isUp == true")),
            ("the keyboard told to the gate's terms", screen("isActive: scenePhase == .active", "isActive: scenePhase == .active && !cover.isUp")),
            ("the keyboard read in a second place", Self.mutate(app, Self.settingsFile) { $0 + "\nfunc spare(c: KeyboardCover) -> Bool { c.isUp }" }),
            ("away as the editing ends", field("        edited.remove(ObjectIdentifier(field))\n", "        edited.remove(ObjectIdentifier(field))\n        isUp = false\n")),
            ("a word counted while a field is edited", field("if edited.isEmpty { isUp = false }", "isUp = false")),
            ("the keyboard's frame read", field("{ [weak self] _ in self?.keyboardHasGone() }",
                                                "{ [weak self] in if $0.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] != nil { self?.keyboardHasGone() } }")),
            ("Send above the verdict", screen(verdict, "").map { $0.path == Self.screenFile
                ? ($0.path, $0.text.replacingOccurrences(of: end, with: end + verdict)) : $0 }),
            ("the verdict of another draft", screen("verdictLine(composer.verdict)", "verdictLine(ReplyComposer().verdict)")),
            ("a line limit on the preview", screen("            marked(composer.text)\n", "            marked(composer.text).lineLimit(3)\n")),
            ("the line in Send's place at its own height", screen(room, "")),
            ("the height measured without its draft", screen("draft: text)", "draft: \"\")")),
            // #446: six new.
            ("the preview's header drawn for an empty draft", screen(drawn, "")),
            ("the preview's header read for an empty draft", screen(heard, "")),
            ("the header's place given up for an empty draft", screen(header + drawn + heard + preview, preview + "    " + header)),
            ("the last-minute line over Send", moved(last, before: send)),
            ("the last-minute line where Send is not drawn", Self.mutate(app, Self.screenFile) {
                $0.replacingOccurrences(of: last, with: "").replacingOccurrences(of: end, with: end + last) }),
            ("the last-minute line by another time", screen("until: offer.expiresAt, now: now) < 1 {", "until: offer.expiresAt, now: .now) < 1 {")),
        ], app, Self.coverFailures)
        #expect(Self.coverFailures(Self.mutate(app, Self.screenFile) { $0 + "\n/// the keyboardCover, never read here\nlet coverless = 1" }).isEmpty)
    }

    // MARK: 6. The board, built in the fixtures alone

    static let makeHead = "static func make(options: LaunchOptions) -> ReplyBoard? {"
    static let makeBody = "guard let state = options.reply, options.request == nil, options.pairing == nil else { return nil } "
        + "return board(state, now: Date(), biometrics: LocalAuthenticationGate())"
    static let boardLine = "return ReplyBoard(mac: MacSignature(keyring: keyring), keyring: keyring, biometrics: biometrics,"
    /// AMENDED (#368): the one live site, `RequestInbox.liveReplies`, pinned
    /// whole: over the live inbox's own keyring and gate and the live
    /// approvals database it is handed (never an optional one), read through
    /// the live reply source, written through the CloudKit reply writer. The
    /// live inbox's factory names replies on its one line, which calls it
    /// with the database it reached; the app delegate on its one line, an
    /// offer push's.
    static let liveBoardLine = MacSignatureTests.liveBoardLine
    static let liveRepliesHead = "static func liveReplies(keyring: PhoneKeyring, biometrics: any BiometricGate, "
        + "database: any CloudKitApprovalDatabase) -> ReplyBoard {"
    static let liveRepliesBody = "let source = LiveReplySource(database: database) " + liveBoardLine + " "
        + "writer: CloudKitReplyWriter(database: database), pushes: source)"
    static let liveRepliesCall = "replies: database.map { liveReplies(keyring: keyring, biometrics: biometrics, database: $0) },"
    static let delegateReplyLine = "guard let board = inbox.replies else { return }"
    // AMENDED (#445, deliberate): and the main screen's arguments, the
    // delegate's own feed and inbox, on a line of their own, count 1 (was: up to
    // `ReceiverRoot(`).
    static let rootShape = "WindowGroup { if let replies { ReplyRoot(board: replies) } else { " + receiverLine + " } }"
    static let receiverLine = "ReceiverRoot(feed: appDelegate.feed, inbox: appDelegate.inbox, pairing: pairing, opensSettings: opensSettings)"
    static let previewLine = "ReceiverRoot(feed: AlertFeed.make(options: LaunchOptions(), now: .now, liveCapable: false),"
    /// The live factories that must name nothing of replies.
    static let liveFactories: [(path: String, head: String)] = [
        (inboxFile, SigningKeyStructureTests.makeHead),
        (CloudKitStructureTests.cloudKitFile, CloudKitStructureTests.factoryHeads[0]),
        (CloudKitStructureTests.cloudKitFile, CloudKitStructureTests.factoryHeads[1]),
        (RecordPathStructureTests.livePairingFile, "static func make("),
    ]

    static func boardFailures(_ app: [Source]) -> [String] {
        var failures: [String] = pinned(makeHead, makeBody, in: fixtureFile, app,
                                        what: "the board's one factory: a recognised value, and no other fixture beside it")
        failures += pinned(liveRepliesHead, liveRepliesBody, in: inboxFile, app,
                           what: "the one live board: the inbox's own keyring and database, the live source and the CloudKit writer")
        for copy in CloudKitStructureTests.constructorScanCopies(code(app)) {
            failures += CloudKitStructureTests.appSiteFailures(#"\bReplyBoard\s*(?:\.\s*init\s*)?\("#, in: copy,
                                                               allowed: CloudKitStructureTests.appSites([
                                                                   "Fixtures/FixtureReplies.swift": [boardLine: 1],
                                                                   "Model/RequestInbox.swift": [liveBoardLine: 1]]),
                                                               rule: "the board is built in the fixtures and at the one live site alone")
        }
        failures += sites(#"\bliveReplies\b"#, ["Model/RequestInbox.swift": [liveRepliesHead: 1, liveRepliesCall: 1]], app,
                          rule: "the live board is built once, by the live inbox's factory, over the database it reached")
        failures += sites(#"\bFixtureReplies\b"#, [
            "Fixtures/FixtureReplies.swift": ["enum FixtureReplies {": 1],
            "NapCatPhoneApp.swift": ["private let replies = FixtureReplies.make(options: LaunchOptions.fromLaunchArguments())": 1],
        ], app, rule: "the fixture board is made by the root's one launch read alone")
        failures += sites(#"\bReplyRoot\b"#, [
            "Screen/ReplyScreen.swift": ["struct ReplyRoot: View {": 1], "NapCatPhoneApp.swift": ["ReplyRoot(board: replies)": 1],
        ], app, rule: "the reply screen opens for the fixture board alone")
        if !SettingsReachabilityTests.flat(text(rootFile, in: app)).contains(rootShape) {
            failures.append("the root shows the reply screen for the fixture board alone, else the receiver")
        }
        failures += sites(#"\bReceiverRoot\s*\("#, ["NapCatPhoneApp.swift": [receiverLine: 1, previewLine: 1]], app,
                          rule: "the main screen is built over the delegate's feed and inbox")
        let reply = #"(?i)repl(?:y|ies)"#
        for (path, head) in liveFactories {
            guard var body = CloudKitStructureTests.body(after: head, in: text(path, in: app)) else {
                failures.append("'\(head)' moved in \(path) (the lock would be vacuous)")
                continue
            }
            // #368: the live inbox's factory names replies on its one line.
            if path == inboxFile {
                if CloudKitStructureTests.occurrences(of: liveRepliesCall, in: body) != 1 {
                    failures.append("the live inbox's factory builds the live board once, over the database it reached")
                }
                body = body.replacingOccurrences(of: liveRepliesCall, with: "")
            }
            if CloudKitStructureTests.hits(reply, in: body) { failures.append("a live factory in \(path) names a reply") }
        }
        let delegate = text(PushWiringTests.delegateFile, in: app)
        if CloudKitStructureTests.occurrences(of: delegateReplyLine, in: delegate) != 1
            || CloudKitStructureTests.hits(reply, in: delegate.replacingOccurrences(of: delegateReplyLine, with: "")) {
            failures.append("the app delegate names a reply on its one line, an offer push's, alone")
        }
        return CloudKitStructureTests.unique(failures)
    }

    @Test func theBoardIsBuiltInTheFixturesAlone() throws {
        let app = try Self.app()
        #expect(Self.boardFailures(app).isEmpty, "\(Self.boardFailures(app))")
        Self.checkCanaries([
            ("the board built by the live inbox's factory", Self.mutate(app, Self.inboxFile) {
                $0.replacingOccurrences(of: "        return FixtureRequests.inbox(state, now: now, biometrics: biometrics)\n",
                                        with: "        _ = FixtureReplies.board(.shown, now: now, biometrics: biometrics)\n"
                                            + "        return FixtureRequests.inbox(state, now: now, biometrics: biometrics)\n") }),
            ("a board built in the live inbox", Self.mutate(app, Self.inboxFile) {
                $0 + "\nfunc spare(m: MacSignature, k: PhoneKeyring, g: any BiometricGate, s: any ReplySource, w: any ReplyWriter) -> ReplyBoard "
                    + "{ ReplyBoard(mac: m, keyring: k, biometrics: g, source: s, writer: w) }" }),
            ("a reply name in the app delegate", Self.mutate(app, PushWiringTests.delegateFile) { $0 + "\nlet spareReplies = 1" }),
            // (No test spells the container's constructor: its name is split.)
            ("a reply name in a live factory", Self.mutate(app, CloudKitStructureTests.cloudKitFile) {
                $0.replacingOccurrences(of: Self.approvalsContainer, with: Self.approvalsContainer + "        _ = ReplyWire.zoneName\n") }),
            ("the fixture beside a request fixture", Self.mutate(app, Self.fixtureFile) {
                $0.replacingOccurrences(of: "options.request == nil, options.pairing == nil", with: "options.pairing == nil") }),
            ("the fixture with no recognised value", Self.mutate(app, Self.fixtureFile) {
                $0.replacingOccurrences(of: "guard let state = options.reply, options.request", with: "guard let state = options.reply ?? .shown, options.request") }),
            ("a second launch read", Self.mutate(app, Self.rootFile) {
                $0 + "\nlet spareBoard = FixtureReplies.make(options: LaunchOptions())" }),
            ("the reply screen over the receiver", Self.mutate(app, Self.rootFile) {
                $0.replacingOccurrences(of: "            if let replies {\n                ReplyRoot(board: replies)\n            } else {\n",
                                        with: "            if let replies {\n                ReplyRoot(board: replies)\n            }\n            do {\n") }),
            // #445: the main screen over an inbox the delegate does not tell.
            ("the main screen over another inbox", Self.mutate(app, Self.rootFile) {
                $0.replacingOccurrences(of: "inbox: appDelegate.inbox, pairing",
                                        with: "inbox: RequestInbox.make(options: LaunchOptions.fromLaunchArguments(), now: .now), pairing") }),
            ("a second main screen", Self.mutate(app, Self.rootFile) {
                $0 + "\n@MainActor func spare(f: AlertFeed, i: RequestInbox) -> some View { ReceiverRoot(feed: f, inbox: i) }" }),
            // #368: the live site widened: a fixture's keyring, no CloudKit
            // writer, a second live board, the live board without the live
            // database.
            ("the live board over a second keyring", Self.mutate(app, Self.inboxFile) {
                $0.replacingOccurrences(of: Self.liveBoardLine,
                                        with: "return ReplyBoard(mac: MacSignature(keyring: keyring), keyring: FixtureReplies.spareKeyring(), "
                                            + "biometrics: biometrics, source: source,") }),
            ("the live board with another writer", Self.mutate(app, Self.inboxFile) {
                $0.replacingOccurrences(of: "writer: CloudKitReplyWriter(database: database), pushes: source)",
                                        with: "writer: FixtureReplyWriter(desk: spare), pushes: source)") }),
            ("the live board without its subscription", Self.mutate(app, Self.inboxFile) {
                $0.replacingOccurrences(of: "writer: CloudKitReplyWriter(database: database), pushes: source)",
                                        with: "writer: CloudKitReplyWriter(database: database))") }),
            ("a second live board", Self.mutate(app, Self.inboxFile) {
                $0.replacingOccurrences(of: "        " + Self.liveRepliesCall + "\n",
                                        with: "        " + Self.liveRepliesCall + "\n        _ = database.map { liveReplies(keyring: keyring, "
                                            + "biometrics: biometrics, database: $0) }\n") }),
            ("a second reply line in the app delegate", Self.mutate(app, PushWiringTests.delegateFile) {
                $0.replacingOccurrences(of: "        if opens { board.open() }\n",
                                        with: "        if opens { board.open() }\n        _ = inbox.replies?.held\n") }),
            ("a board through an implicit init", Self.mutate(app, Self.fixtureFile) {
                $0.replacingOccurrences(of: "        return ReplyBoard(mac:", with: "        let made: ReplyBoard = .init(mac:")
                    .replacingOccurrences(of: "clock: clock, log: log)\n", with: "clock: clock, log: log)\n        return made\n") }),
        ], app, Self.boardFailures)
    }

    static let approvalsContainer = "        let container = " + CloudKitStructureTests.container + "(identifier: ApprovalWire.containerIdentifier)\n"

    /// The board's factory makes nothing beside another fixture, and
    /// nothing with no recognised value.
    @Test func aReplyFixtureIsNeverCombined() {
        #expect(FixtureReplies.make(options: LaunchOptions()) == nil)
        var withRequest = LaunchOptions()
        withRequest.reply = .shown
        withRequest.request = .pending
        #expect(FixtureReplies.make(options: withRequest) == nil)
        var withPairing = LaunchOptions()
        withPairing.reply = .delivered
        withPairing.pairing = .scan
        #expect(FixtureReplies.make(options: withPairing) == nil)
    }

    // MARK: 7. The one signer, and the board's one send

    static let messageHead = "nonisolated static func message(textDigest: [UInt8], for offer: VerifiedOffer, decided: Date) -> [UInt8]? {"
    static let messageBody = "guard let seconds = ReplyTime.seconds(decided) else { return nil } return ReplySigning.replyMessage("
        + "wireVersion: ReplyWire.wireVersion, pairing: offer.pairing, slot: offer.slot, kind: .text, textDigest: textDigest, "
        + "decided: seconds, shown: offer.shown)"
    static let signHead = "static func sign(_ text: [UInt8], for offer: VerifiedOffer, at now: Date, with keyring: PhoneKeyring,"
    static let signBody = "match: any BiometricMatch) -> Outcome { let decided = DecisionSigner.wholeSecond(now) let digest = textDigest(text) "
        + "guard let message = message(textDigest: digest, for: offer, decided: decided) else { match.invalidate() return .notSigned } "
        + "switch keyring.sign(message, match: match) { case .signed(let signature): guard let reply = SignedReply(slot: offer.slot, "
        + "decided: decided, text: text, textDigest: digest, signature: signature) else { return .notSigned } return .signed(reply) "
        + "case .unpaired: return .unpaired case .notSigned: return .notSigned case .selfUnpaired: return .selfUnpaired }"
    static let digestHead = "nonisolated static func textDigest(_ text: [UInt8]) -> [UInt8] {"
    static let digestBody = "Array(SHA256.hash(data: text))"
    static let sendHead = "func send(_ slot: [UInt8]) async {"
    // AMENDED (#445, deliberate): the count of the app's backgrounds is read
    // before the match is asked for and handed on, `deliver` compares it first of
    // all after the `defer`, and a signed reply has its log line (was: no count
    // in `sendBody`, `deliverHead` and `deliverBody`, no such line).
    static let sendBody = "guard let asked = answerable(slot, at: clock()), let draft = held[slot]?.composer, draft.canSend else { return } "
        + "let count = backgrounds held[slot]?.write = .confirming guard case .confirmed(let match) = await biometrics.confirm(reason: Self.reason) else { "
        + "held[slot]?.write = .notConfirmed log(.notConfirmed, 1) return } "
        + "await deliver(slot, asked: asked, draft: draft.bytes, count: count, match: match)"
    static let deliverHead = "private func deliver(_ slot: [UInt8], asked: VerifiedOffer, draft: [UInt8], count: Int, match: any BiometricMatch) async {"
    static let deliverBody = "defer { match.invalidate() } "
        + "guard backgrounds == count else { held[slot]?.write = .notConfirmed log(.spent, 1) return } "
        + "runChecks(slot) guard let entry = held[slot], let offer = entry.offer, offer == asked, "
        + "clock() < offer.expiresAt, entry.status == nil, entry.write == .confirming, entry.composer.bytes == draft, "
        + "entry.composer.canSend else { held[slot]?.write = .none log(.stale, 1) return } "
        + "let signing = ReplySigner.sign(draft, for: offer, at: clock(), with: keyring, match: match) "
        + "guard case .signed(let reply) = signing else { held[slot]?.write = signing == .notSigned ? .unsigned : .none log(.unsigned, 1) "
        + "if signing != .notSigned { await refresh() } "
        + "return } log(.signed, 1) held[slot]?.write = .sending let outcome = await writer.write(reply) log(ReplyLog.Code.written(outcome), 1) "
        + "switch outcome { case .saved: held[slot]?.write = .sent held[slot]?.sent = reply.textDigest case .taken, .unconfirmed: "
        + "held[slot]?.write = .mayHaveLanded held[slot]?.sent = reply.textDigest held[slot]?.composer.freeze() "
        + "case .failed: held[slot]?.write = .unsent }"
    static let backgroundHead = "func enteredBackground() {"
    // AMENDED (#445, deliberate): the count moves, then the drop, then the log
    // (was: the drop and the log).
    static let backgroundBody = "backgrounds += 1 for slot in held.keys { held[slot]?.offer = nil held[slot]?.status = nil } log(.dropped, held.count)"
    /// One read, whole (#445): the count read before it, and compared first of
    /// all after it, so a read that ends once the count has moved is not taken.
    static let readHead = "private func readAndReceive() async {"
    static let readBody = "let count = backgrounds let claims = await source.read() "
        + "guard backgrounds == count else { log(.readNotTaken, 1) return } guard readsNow else { refreshAgain = true return } "
        + "guard let claims else { log(.readFailed, 1) checkAll() return } receive(claims)"
    static let runHead = "private func runChecks(_ slot: [UInt8]) {"
    static let runBody = "guard let entry = held[slot] else { return } let offer: VerifiedOffer? "
        + "switch ReplyOfferCheck.drawable(entry.claim, with: mac) { case .success(let drawn): offer = drawn "
        + "if clock() >= drawn.expiresAt { log(.offerExpired, 1) } case .failure(let refusal): offer = nil "
        + "log(ReplyLog.Code.refused(refusal), 1) } held[slot]?.offer = offer guard offer != nil, let claim = entry.statusClaim else { "
        + "held[slot]?.status = nil return } let status = ReplyStatusCheck.verify(claim, with: mac) "
        + "held[slot]?.status = status if status == nil { log(.statusRefused, 1) }"
    static let wordHead = "static func word(for status: VerifiedStatus, sent: [UInt8]?) -> ReplyStatusWord {"
    static let wordBody = "if !status.reply.isEmpty && status.reply != sent { return .ended } switch status.code { case .delivered: "
        + "return .delivered case .unconfirmed: return .sentNotConfirmed case .notDelivered: return .notDelivered case .answeredAtMac: "
        + "return .answeredAtMac case .expired: return .expired case .refused: return .refused case .withdrawn: return .withdrawn }"
    static let signingLine = "let signing = ReplySigner.sign(draft, for: offer, at: clock(), with: keyring, match: match)"

    static func signerFailures(_ app: [Source]) -> [String] {
        var failures: [String] = []
        for (path, head, body, what) in [(signerFile, messageHead, messageBody, "the reply message: the wire's version, the offer's own shown digest"),
                                         (signerFile, signHead, signBody, "the signer: one message, one signature, a whole second"),
                                         (signerFile, digestHead, digestBody, "the text digest: over the exact bytes"),
                                         (composerFile, sendHead, sendBody, "the send: one match, asked for once"),
                                         (composerFile, deliverHead, deliverBody,
                                          "the send's check again, then one signature and one write, the match spent on every path"),
                                         (composerFile, backgroundHead, backgroundBody, "every verified value dropped in the background"),
                                         (composerFile, readHead, readBody, "a read taken only where the count has not moved since it began"),
                                         (composerFile, runHead, runBody, "each run of the checks replaces what was held"),
                                         (composerFile, wordHead, wordBody, "Delivered needs the sent digest")] {
            failures += pinned(head, body, in: path, app, what: what)
        }
        failures += sites(#"\breplyMessage\b"#, ["Model/ReplySigner.swift": [
            "return ReplySigning.replyMessage(wireVersion: ReplyWire.wireVersion, pairing: offer.pairing, slot: offer.slot, kind: .text,": 1]],
                          app, rule: "the signer alone builds a reply message")
        failures += sites(#"\bReplySigner\s*\.\s*sign\b"#, ["Model/ReplyComposer.swift": [signingLine: 1]], app,
                          rule: "the board's one send signs a reply, once")
        failures += sites(#"\.\s*sign\b"#, [
            "Model/DecisionSigner.swift": ["switch keyring.sign(message, match: match) {": 1],
            "Model/ReplySigner.swift": ["switch keyring.sign(message, match: match) {": 1],
            "Model/PhoneKeyring.swift": ["switch enclave.sign(message, with: key.keyData, match: match) {": 1,
                                        "return enclave.sign(message, with: key.keyData, match: match)": 1],
            "Model/RequestInbox.swift": ["let signing = DecisionSigner.sign(verdict, for: entry.request, at: clock(), with: keyring, match: match)": 1],
            "Model/ReplyComposer.swift": [signingLine: 1],
        ], app, rule: "the decision signer and the reply signer alone sign with the committed key, each called once")
        for copy in CloudKitStructureTests.constructorScanCopies(code(app)) {
            failures += CloudKitStructureTests.appSiteFailures(#"\bSignedReply\s*(?:\.\s*init\s*)?\("#, in: copy,
                                                               allowed: CloudKitStructureTests.appSites(["Model/ReplySigner.swift": [
                                                                   "guard let reply = SignedReply(slot: offer.slot, decided: decided, text: text, "
                                                                       + "textDigest: digest, signature: signature) else {": 1]]),
                                                               rule: "a signed reply is built by the signer alone")
        }
        failures += sites(#"\bconfirm\s*\("#, [
            "Model/BiometricGate.swift": ["func confirm(reason: String) async -> BiometricResult": 1],
            "Live/LocalAuthenticationGate.swift": ["func confirm(reason: String) async -> BiometricResult {": 1],
            "Model/RequestInbox.swift": ["guard case .confirmed(let match) = await biometrics.confirm(reason: Self.reason(for: verdict)) else {": 1],
            "Model/PairingCeremony.swift": ["guard case .confirmed(let match) = await biometrics.confirm(reason: Self.reason) else {": 1],
            "Model/ReplyComposer.swift": ["guard case .confirmed(let match) = await biometrics.confirm(reason: Self.reason) else {": 1],
        ], app, rule: "the gate is asked at its pinned sites alone, once per send")
        return failures
    }

    @Test func theReplySignerIsTheOneSigner() throws {
        let app = try Self.app()
        #expect(Self.signerFailures(app).isEmpty, "\(Self.signerFailures(app))")
        Self.checkCanaries([
            ("a second message site", Self.mutate(app, Self.composerFile) {
                $0 + "\nfunc spare(p: [UInt8], s: [UInt8]) -> [UInt8]? { ReplySigning.replyMessage(wireVersion: 1, pairing: p, slot: s, "
                    + "kind: .text, textDigest: p, decided: 1, shown: p) }" }),
            ("a second signature", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "        " + Self.signingLine + "\n",
                                        with: "        _ = ReplySigner.sign(draft, for: offer, at: clock(), with: keyring, match: match)\n"
                                            + "        " + Self.signingLine + "\n") }),
            ("a signature in the board by the key", Self.mutate(app, Self.composerFile) {
                $0 + "\nfunc spare(k: PhoneKeyring, m: any BiometricMatch) -> PhoneKeyring.Signing { k.sign([1], match: m) }" }),
            ("the text digest over a trimmed form", Self.mutate(app, Self.signerFile) {
                $0.replacingOccurrences(of: "Array(SHA256.hash(data: text))",
                                        with: "Array(SHA256.hash(data: Array(String(decoding: text, as: UTF8.self).utf8)))") }),
            ("shown over the drawn text", Self.mutate(app, Self.signerFile) {
                $0.replacingOccurrences(of: "decided: seconds, shown: offer.shown)",
                                        with: "decided: seconds, shown: Array(SHA256.hash(data: Array(offer.contextText.utf8))))") }),
            ("the time with its fraction", Self.mutate(app, Self.signerFile) {
                $0.replacingOccurrences(of: "let decided = DecisionSigner.wholeSecond(now)", with: "let decided = now") }),
            ("the match kept", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "        defer { match.invalidate() }\n        guard backgrounds", with: "        guard backgrounds") }),
            ("no check before the signature", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "        runChecks(slot)\n        guard let entry", with: "        guard let entry") }),
            // #445: the count, out of its place.
            ("the count read after the match", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "        let count = backgrounds\n        held[slot]?.write = .confirming\n", with: "        held[slot]?.write = .confirming\n")
                    .replacingOccurrences(of: "        await deliver(", with: "        let count = backgrounds\n        await deliver(") }),
            ("the check before the count is compared", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "        defer { match.invalidate() }\n        guard backgrounds",
                                        with: "        defer { match.invalidate() }\n        runChecks(slot)\n        guard backgrounds") }),
            ("the count compared by the caller", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "        await deliver(", with: "        guard backgrounds == count else { return }\n        await deliver(") }),
            ("the count not moved in the background", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "        backgrounds += 1\n", with: "") }),
            ("a read taken whatever the count", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "        guard backgrounds == count else {\n            log(.readNotTaken, 1)\n            return\n        }\n", with: "") }),
            ("the gate asked twice", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "        held[slot]?.write = .confirming\n",
                                        with: "        held[slot]?.write = .confirming\n        _ = await biometrics.confirm(reason: Self.reason)\n") }),
            ("the draft not checked unchanged", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "entry.composer.bytes == draft, ", with: "") }),
            ("the restriction lifted after a failure", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "        case .failed:\n            held[slot]?.write = .unsent\n",
                                        with: "        case .failed:\n            held[slot]?.write = .unsent\n            held[slot]?.composer = ReplyComposer()\n") }),
            ("the verdict kept in the background", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "            held[slot]?.offer = nil\n            held[slot]?.status = nil\n",
                                        with: "            held[slot]?.status = nil\n") }),
            // #368: no read again after the pairing was removed in the app.
            ("an offer still answerable after the pairing was removed", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "            if signing != .notSigned { await refresh() }\n", with: "") }),
            ("Delivered without the digest", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "if !status.reply.isEmpty && status.reply != sent { return .ended }\n", with: "") }),
            ("a signed reply built elsewhere", Self.mutate(app, Self.fixtureFile) {
                $0 + "\nlet spareReply = SignedReply(slot: [], decided: Date(), text: [], textDigest: [], signature: Data())" }),
        ], app, Self.signerFailures)
    }

    // MARK: 8. Nothing coded, stored, handed on or timed

    /// AMENDED (#368): and nothing that keeps or hands on a value: no other
    /// store or coder, no pasteboard, no text selection, no share, no
    /// activity, no search index and no notification content.
    /// AMENDED (#449, deliberate): text selection is named by one statement,
    /// the one that turns it off for a field that has left the page
    /// (`selectionOff`), once and in the screen's file (was: by none).
    static let storeBans: [String] = [
        #"\b(?:Codable|Encodable|Decodable|NSCoding|NSSecureCoding|JSONEncoder|PropertyListEncoder|NSKeyedArchiver)\b"#,
        #"\b(?:UserDefaults|AppStorage|SceneStorage|NSUbiquitousKeyValueStore)\b"#, #"\b(?:FileManager|FileHandle|createFile)\b"#,
        #"\.\s*write\s*\(\s*to\s*:"#, #"\b(?:SecItem\w*|kSec\w*|KeychainSigningKeyStore|phoneKeychain)\b"#,
        #"\b(?:documentDirectory|cachesDirectory|applicationSupportDirectory|temporaryDirectory)\b"#,
        PushWiringTests.timerWords,
        #"\b(?:JSONDecoder|PropertyListDecoder|NSKeyedUnarchiver|JSONSerialization|PropertyListSerialization)\b"#,
        #"\b(?:SwiftData|CoreData|ModelContainer|ModelContext|NSPersistentContainer|NSManagedObject\w*|NSCache|URLCache)\b|@Model\b"#,
        #"[Pp]asteboard|\b(?:PasteButton|copyable|onCopyCommand|onCutCommand|onPasteCommand|pasteDestination)\b"#,
        selectionBan,
        #"\b(?:ShareLink|UIActivityViewController|UIActivityItemSource|Transferable|NSItemProvider|draggable|onDrag|SharePlay)\b"#,
        #"\b(?:NSUserActivity|userActivity|onContinueUserActivity|ActivityKit|ActivityAttributes|ActivityContent|GroupActivit\w*)\b"#,
        #"\b(?:CoreSpotlight|CSSearchable\w*|CSSearchQuery|IndexedEntity|indexAppEntities)\b"#,
        #"\bUN\w*Notification\w*"#,
    ]

    /// Every naming of text selection, in any letter case.
    static let selectionBan = #"(?i)select(?:ion|able)"#
    /// The one statement that names it: selection turned off.
    static let selectionOff = "view.isSelectable = false"

    /// `copy` without each line that is `selectionOff` and nothing else, spaces
    /// and tabs around it apart, and how many such lines it holds. A line ends
    /// where the compiler ends one.
    static func withoutSelectionOff(_ copy: String) -> (rest: String, count: Int) {
        let isLineEnd: (Character) -> Bool = { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }
        let blanks = CharacterSet(charactersIn: " \t")
        let lines: [Substring] = copy.split(omittingEmptySubsequences: false, whereSeparator: isLineEnd)
        let rest: [Substring] = lines.filter { $0.trimmingCharacters(in: blanks) != selectionOff }
        return (rest.joined(separator: "\n"), lines.count - rest.count)
    }

    static func storeFailures(_ app: [Source]) -> [String] {
        var failures: [String] = []
        for (path, text) in code(app) where replyFiles.contains(path) {
            for copy in CloudKitStructureTests.constructorScanCopies(text) {
                // AMENDED (#449, deliberate): the statement that turns selection
                // off is excepted from the entry on text selection, in the
                // screen's file alone and there exactly once in each copy read
                // (was: every entry over every file as it is).
                let (rest, count): (String, Int) = path == screenFile ? withoutSelectionOff(copy) : (copy, 1)
                if count != 1 { failures.append("\(path) turns selection off once, by the one statement — found \(count) times") }
                for pattern in storeBans where CloudKitStructureTests.hits(pattern, in: pattern == selectionBan ? rest : copy) {
                    failures.append("'\(pattern)' in \(path) — no reply value is coded, stored or kept on a timer")
                }
            }
        }
        if code(app).filter({ replyFiles.contains($0.path) }).count != replyFiles.count {
            failures.append("a reply source is not read (the lock would be vacuous)")
        }
        // AMENDED (#415, deliberate): every file named after replies is one of
        // them (was: the list alone).
        let named: [Source] = app.filter { CloudKitStructureTests.hits(#"Repl(?:y|ies)\w*\.swift$"#, in: $0.path) }
        failures += named.filter { !replyFiles.contains($0.path) }.map { "\($0.path) is not read as a reply source" }
        return CloudKitStructureTests.unique(failures)
    }

    @Test func noReplyTypeIsCodedOrStored() throws {
        let app = try Self.app()
        #expect(Self.storeFailures(app).isEmpty, "\(Self.storeFailures(app))")
        let plants: [(String, String)] = [
            (Self.offerFile, "extension VerifiedOffer: Codable {}"), (Self.composerFile, "struct Spare: Encodable { let x: Int }"),
            (Self.composerFile, "func spare() { UserDefaults.standard.set(1, forKey: \"x\") }"),
            (Self.screenFile, "@AppStorage(\"x\") var spare = 1"), (Self.signerFile, "func spare(d: Data, u: URL) throws { try d.write(to: u) }"),
            (Self.fixtureFile, "let spare = FileManager.default"), (Self.recordsFile, "let spare = kSecClassGenericPassword"),
            (Self.composerFile, "func spare(q: CFDictionary) { _ = SecItemAdd(q, nil) }"), (Self.composerFile, "let spare = JSONEncoder()"),
            (Self.composerFile, "let spare = Timer.publish(every: 1, on: .main, in: .common)"),
            (Self.composerFile, "func spare() async { try? await Task.sleep(for: .seconds(1)) }"),
            (Self.switchFile, "let spare = JSONDecoder()"), (Self.recordsFile, "let spare: ModelContainer? = nil"),
            (Self.screenFile, "func spare(t: String) { UIPasteboard.general.string = t }"),
            (Self.screenFile, "let spare = Text(verbatim: \"x\").textSelection(.enabled)"),
            (Self.screenFile, "let spare = ShareLink(item: \"x\")"), (Self.sourceFile, "let spare = NSUserActivity(activityType: \"x\")"),
            (Self.composerFile, "let spare = CSSearchableItem()"), (Self.stopFile, "let spare = UNMutableNotificationContent()"),
            (Self.fieldFile, "func spare(f: UITextView) { UserDefaults.standard.set(f.text, forKey: \"x\") }"),
            (Self.fieldFile, "func spare() { DispatchQueue.main.asyncAfter(deadline: .now() + 1) {} }"),
        ]
        Self.checkCanaries(plants.map { path, plant in ("'\(plant)' in \(path)", Self.mutate(app, path) { $0 + "\n" + plant }) }, app,
                           Self.storeFailures)
        // #449: the one statement that turns selection off is excepted by its
        // exact line, once, in the screen's file. Each plant stands on a line of
        // its own beside it, and is refused by the entry on text selection.
        let named: [(String, String, String)] = [
            ("selection turned on", Self.screenFile, "view.isSelectable = true"),
            ("selection set from a value", Self.screenFile, "view.isSelectable = editable"),
            ("the statement with more after it", Self.screenFile, "\(Self.selectionOff) || true"),
            ("the switch read", Self.screenFile, "_ = view.isSelectable"),
            ("the statement in another reply source", Self.fieldFile, Self.selectionOff),
            ("the statement's value in backticks", Self.screenFile, "view.isSelectable = `false`"),
        ]
        let selecting: [(String, [Source])] = named.map { name, path, line in
            (name, Self.mutate(app, path) { $0 + "\nfunc spare(view: UITextView, editable: Bool) {\n    \(line)\n}" })
        }
        Self.checkCanaries(selecting, app, Self.storeFailures)
        for (name, mutant) in selecting {
            #expect(Self.storeFailures(mutant).contains { $0.hasPrefix("'\(Self.selectionBan)'") }, "\(name): refused by the entry on text selection")
        }
        Self.checkCanaries([
            ("the statement a second time", Self.mutate(app, Self.screenFile) {
                $0 + "\nfunc spare(view: UITextView) {\n    \(Self.selectionOff)\n}" }),
            ("the statement in one copy alone", Self.mutate(app, Self.screenFile) {
                $0.replacingOccurrences(of: "            \(Self.selectionOff)\n", with: "            /*\n            \(Self.selectionOff)\n            */\n") }),
        ], app, Self.storeFailures)
        #expect(!Self.storeFailures(app + [("\(Self.appDir)/Screen/ReplySpare.swift", "enum ReplySpare {}")]).isEmpty, "a reply source left out of the list")
        #expect(Self.storeFailures(Self.mutate(app, Self.composerFile) {
            $0 + "\n/// never UserDefaults, never a file\nlet spareWritten = 1, decodableCount = 2"
        }).isEmpty)
    }

    // MARK: 8b. One log line

    /// The reply sources' one log line, on its two pinned lines: a closed
    /// code and a count. Nothing else in them logs, prints or dumps.
    static let loggingWords = #"\b(?:Logger|logger|os_log|NSLog|OSLog)\b|\b(?:print|debugPrint|dump)\s*\("#
    static let logLines: [String: Int] = [
        "private static let logger = Logger(subsystem: \"com.muratalkan.napcat.phone\", category: \"replies\")": 2,
        "logger.notice(\"\\(code.rawValue, privacy: .public) \\(count, privacy: .public)\")": 1,
    ]

    static func logFailures(_ app: [Source]) -> [String] {
        let sources: [Source] = app.filter { replyFiles.contains($0.path) }.map { ($0.path, CloudKitStructureTests.codeOnly($0.text)) }
        var failures = CloudKitStructureTests.appSiteFailures(loggingWords, in: sources,
                                                              allowed: CloudKitStructureTests.appSites(["Model/ReplyComposer.swift": logLines]),
                                                              rule: "the reply path logs a closed code and a count, on its one line")
        failures += sites(#"\bReplyLog\s*\.\s*record\b"#, [
            "Model/ReplyComposer.swift": ["log: @escaping (ReplyLog.Code, Int) -> Void = ReplyLog.record) {": 1],
            "Fixtures/FixtureReplies.swift": ["log: @escaping (ReplyLog.Code, Int) -> Void = ReplyLog.record) -> ReplyBoard {": 1],
        ], app, rule: "the log line is the board's default alone")
        return failures
    }

    @Test func theReplyPathLogsAClosedCodeAndACountAlone() throws {
        let app = try Self.app()
        #expect(Self.logFailures(app).isEmpty, "\(Self.logFailures(app))")
        Self.checkCanaries([
            ("a text logged", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "        held[slot]?.write = .sending\n",
                                        with: "        held[slot]?.write = .sending\n        Logger(subsystem: \"x\", category: \"y\")"
                                            + ".notice(\"\\(String(decoding: draft, as: UTF8.self), privacy: .public)\")\n") }),
            ("the log line given the context", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "logger.notice(\"\\(code.rawValue, privacy: .public) \\(count, privacy: .public)\")",
                                        with: "logger.notice(\"\\(code.rawValue, privacy: .public) \\(count, privacy: .public) \\(Spare.last)\")") }),
            ("a print in the screen", Self.mutate(app, Self.screenFile) { $0 + "\nfunc spare(c: ReplyCard) { print(c.offer?.contextText ?? \"\") }" }),
            ("a dump in the fixtures", Self.mutate(app, Self.fixtureFile) { $0 + "\nfunc spare(c: ReplyOfferClaim) { dump(c) }" }),
            ("the log line called from the signer", Self.mutate(app, Self.signerFile) { $0 + "\nfunc spare() { ReplyLog.record(.saved, 1) }" }),
        ], app, Self.logFailures)
    }

    // MARK: 9. The reply wire, spelled once

    static var wireLiterals: [String] {
        let words: [String] = ReplyWire.RecordType.allCases.map(\.rawValue) + ReplyWire.OfferField.allCases.map(\.rawValue)
            + ReplyWire.ReplyField.allCases.map(\.rawValue) + ReplyWire.StatusField.allCases.map(\.rawValue)
            + [ReplyWire.remoteStopName, ReplyWire.offerSubscriptionID] + ReplySigning.domains
            + ReplyWire.OfferKind.allCases.map(\.token) + ReplyWire.ReplyKind.allCases.map(\.token)
            + ReplyWire.ContextState.allCases.map(\.token) + ReplyWire.StatusCode.allCases.map(\.token)
        return words.map { "\"\($0)\"" } + [ReplyWire.replyNameSuffix + "\"", ReplyWire.statusNameSuffix + "\""]
    }

    static func wireFailures(_ app: [Source]) -> [String] {
        app.flatMap { path, text in
            let code = CloudKitStructureTests.codeOnly(text)
            return wireLiterals.filter { code.contains($0) }.map { "\(path) spells the reply wire's \($0); use ReplyWire or ReplySigning" }
        }
    }

    @Test func theReplyWireIsSpelledOnce() throws {
        let app = try Self.app()
        #expect(Self.wireLiterals.count > 30, "vacuity: \(Self.wireLiterals.count) spellings")
        #expect(Self.wireFailures(app).isEmpty, "\(Self.wireFailures(app))")
        let plants: [(String, String)] = [
            (Self.recordsFile, "let spare = CKRecord(recordType: \"Reply\")"), (Self.recordsFile, "let spare = record[\"text\"]"),
            (Self.composerFile, "let spare = slot + \"-reply\""), (Self.fixtureFile, "let spare = \"remote-stop\""),
            (Self.offerFile, "let spare = \"napcat-offer-v1\""), (Self.screenFile, "let spare = \"delivered\""),
            (Self.recordsFile, "let spare = \"\\(hex)-status\""),
        ]
        Self.checkCanaries(plants.map { path, plant in ("'\(plant)' in \(path)", Self.mutate(app, path) { $0 + "\n" + plant }) }, app,
                           Self.wireFailures)
        #expect(Self.wireFailures(Self.mutate(app, Self.composerFile) {
            $0 + "\n/// named <slot>-reply, by the wire\nlet spare = \"Your reply\""
        }).isEmpty)
    }

    // MARK: 10. The live board, its switch and the stop (#368)

    /// The Replies switch: its key spelled on its own line alone, its stored
    /// choice kept by the root's one `@AppStorage` and named by the root on
    /// these lines alone (handed to the board at its triggers, bound for
    /// Settings), and its effect read by the board and Settings' row alone.
    /// AMENDED (#422, deliberate): the read as Settings closes is on the line
    /// of the root's one sheet, here and in `readSites` (was: a second line
    /// like the scene's).
    static let switchKeyLine = "static let storageKey = \"repliesEnabled\""
    static let switchKeeper = "@AppStorage(RepliesSwitch.storageKey) private var repliesOn = false"
    static let repliesOnSites: [String: Int] = CloudKitStructureTests.appSites(["NapCatPhoneApp.swift": [
        switchKeeper: 1, "await inbox.replies?.sync(switchedOn: repliesOn)": 1, "replies: $repliesOn, stop: inbox.stop,": 1,
        ".task { await inbox.replies?.sync(switchedOn: repliesOn) }": 1, "Task { await inbox.replies?.sync(switchedOn: repliesOn) }": 1,
        ".onChange(of: repliesOn) { _, on in": 1, PushWiringTests.closeRepliesSync: 1,
    ]])
    static let effectSites: [String: Int] = CloudKitStructureTests.appSites([
        "Model/ReplyComposer.swift": ["pushes == nil || RepliesSwitch.effective(stored: switchedOn == true, keyHealth: keyring.health())": 1],
        "Settings/SettingsScreen.swift": ["Binding(get: { RepliesSwitch.effective(stored: stored.wrappedValue, keyHealth: keyHealth) },": 1],
    ])
    /// The scene triggers, the fixture root's and the live root's, each
    /// pinned whole; the board dropped in the background, by the inbox or the
    /// fixture root, and read at these sites alone.
    static let sceneHead = ".onChange(of: scenePhase) { _, phase in"
    static let fixtureSceneBody = "switch phase { case .active: Task { await board.refresh() } case .background: board.enteredBackground() "
        + "default: break }"
    /// AMENDED (#435, deliberate): entering the background, the one sheet hears
    /// of it once the verified values are dropped (was: the drop, the guard and
    /// the three reads).
    // AMENDED (#445, deliberate): the inbox tells the board, so the root's
    // handler does not (was: the board's line first).
    static let liveSceneBody = #"if phase == .background { withTransaction(\.disablesAnimations, true) { hear(.left) } } guard phase == .active else { return } "#
        + "Task { await feed.refresh() } Task { await inbox.syncPrompts(switchedOn: approvals) } "
        + "Task { await inbox.replies?.sync(switchedOn: repliesOn) }"
    /// The live root's other triggers, each whole: a pairing changed in the
    /// inbox, Settings closing, the switch changing, a tapped offer push.
    /// AMENDED (#422, deliberate): Settings' close is the root's one value
    /// leaving Settings, on the line that reads the prompts too, and the
    /// tapped push an event of the root's one function (was: a flag of its
    /// own for each); the reads are the same.
    static let rootTriggers: [(head: String, body: String, what: String)] = [
        (".onChange(of: inbox.keyHealth) { _, _ in", "Task { await inbox.replies?.refresh() }", "the board read as the pairing changes"),
        (PushWiringTests.closeHead, PushWiringTests.closeBody, "the board read as Settings closes"),
        (PushWiringTests.closeReads[1].head, PushWiringTests.closeReads[1].body, "the board read as no other sheet closes"),
        (".onChange(of: repliesOn) { _, on in", "Task { await inbox.replies?.sync(switchedOn: on) }", "the board handed the switch as it changes"),
        (".onChange(of: inbox.replies?.opening == true, initial: true) { _, opens in",
         "guard opens else { return } hear(.tapped(.replies)) inbox.replies?.opened()", "the replies opened for a tapped offer push, once"),
    ]
    // AMENDED (#445, deliberate): the delegate's hearing tells the inbox, and
    // the inbox the board, each on its one line; none in the root (was: the
    // root's line for the board).
    static let backgroundSites: [String: Int] = CloudKitStructureTests.appSites([
        "Model/ReplyComposer.swift": ["func enteredBackground() {": 1],
        "Screen/ReplyScreen.swift": ["case .background: board.enteredBackground()": 1],
        "Model/RequestInbox.swift": ["func enteredBackground() {": 1, "replies?.enteredBackground()": 1],
        "PhoneAppDelegate.swift": [PushWiringTests.hearingLine: 1],
    ])
    static let readSites: [String: Int] = CloudKitStructureTests.appSites([
        "Screen/ReplyScreen.swift": [".refreshable { await board.refresh() }": 2, ".task { await board.refresh() }": 1,
                                     "case .active: Task { await board.refresh() }": 1],
        "NapCatPhoneApp.swift": ["Task { await inbox.replies?.refresh() }": 1, "await inbox.replies?.sync(switchedOn: repliesOn)": 1,
                                 ".task { await inbox.replies?.sync(switchedOn: repliesOn) }": 1,
                                 "Task { await inbox.replies?.sync(switchedOn: repliesOn) }": 1, PushWiringTests.closeRepliesSync: 1,
                                 "Task { await inbox.replies?.sync(switchedOn: on) }": 1],
        "PhoneAppDelegate.swift": ["await board.refresh()": 1],
    ])
    /// The stop: Settings' one routine, whole (the stop first, then both
    /// switches off, only if it saved or may have); the model's stop and its
    /// rule, whole; the stop built at the live inbox's site alone; its row
    /// shown whenever a stop exists, paired or not; and no match, no gate and
    /// no key anywhere in the stop's file.
    static let stopRoutineHead = "private func stopRemoteControl(_ stop: RemoteStop) async {"
    static let stopRoutineBody = "guard await stop.stop() else { return } approvals = false replies.wrappedValue = false"
    static let stopHead = "func stop() async -> Bool {"
    static let stopBody = "guard phase != .stopping else { return false } phase = .stopping let outcome = await writer.stop() "
        + "phase = switch outcome { case .stopped: .stopped case .failed: .failed case .unconfirmed: .unconfirmed } "
        + "return Self.switchesOff(after: outcome)"
    static let switchesOffHead = "nonisolated static func switchesOff(after outcome: StopOutcome) -> Bool {"
    static let switchesOffBody = "switch outcome { case .stopped, .unconfirmed: true case .failed: false }"
    /// The stop's section in Settings, whole: the Stop button opens its
    /// confirmation alone, and the confirmation's destructive button is the
    /// one place that runs the routine. The button is drawn in the theme's
    /// error ink (the secondary ink while a stop is out), and the outcome
    /// with its severity's glyph and words (`CaptionLine`). AMENDED (#413):
    /// its row stands on a block's ground, between the block's two empty
    /// rows, and the outcome is drawn as the sheets draw one.
    static let stopSectionHead = "private func stopSection(_ stop: RemoteStop) -> some View {"
    static let stopSectionBody = "Section { BlockEdge() Button(role: .destructive, action: { confirmsStop = true }) { Text(Self.stopTitle) "
        + ".foregroundStyle(stop.phase == .stopping ? theme.inkSecondary : theme.error) } "
        + ".disabled(stop.phase == .stopping) BlockEdge() } header: { header(Self.stopHeader) } footer: { "
        + "if let line = Self.stopLine(stop.phase) { CaptionLine(line: line) .outcomeLines() .besideBlock(.bottom, in: theme) } "
        + "else { footer(Self.stopFooter) } } .blockRow(in: theme) "
        + ".confirmationDialog(Self.stopConfirmTitle, isPresented: $confirmsStop, titleVisibility: .visible) { "
        + "Button(Self.stopConfirmAction, role: .destructive) { Task { await stopRemoteControl(stop) } } }"
    /// Each outcome announced to VoiceOver as it comes, its severity first,
    /// both pieces whole: the screen's one change handler, and the words.
    static let stopAnnouncedHead = ".onChange(of: stop?.phase) { old, new in"
    static let stopAnnouncedBody = "guard let old, let new, let text = Self.stopAnnouncement(from: old, to: new) else { return } "
        + "var spoken = AttributedString(text) spoken.accessibilitySpeechAnnouncementPriority = .high "
        + "AccessibilityNotification.Announcement(spoken).post()"
    static let stopAnnouncementHead = "nonisolated static func stopAnnouncement(from old: RemoteStop.Phase, to new: RemoteStop.Phase) -> String? {"
    static let stopAnnouncementBody = "guard old != new else { return nil } switch new { "
        + "case .stopped, .failed, .unconfirmed: return stopLine(new)?.spoken case .idle, .stopping: return nil }"
    /// The model's stop is called by Settings' routine alone, and the stop
    /// writer by the model's stop alone.
    static let stopCallSites: [String: [String: Int]] = [
        "Settings/SettingsScreen.swift": ["guard await stop.stop() else { return }": 1],
        "Model/RemoteStop.swift": ["let outcome = await writer.stop()": 1],
    ]
    static let stopRow = "if let stop { stopSection(stop) }"
    static let stopBans: [String] = [#"\b(?:BiometricGate|BiometricMatch|confirm|match|LocalAuthentication\w*|LAContext)\b"#,
                                     #"\b(?:PhoneKeyring|keyring|SigningEnclave|SecureEnclave\w*|KeychainSigningKeyStore)\b"#]

    static func liveFailures(_ app: [Source]) -> [String] {
        var failures: [String] = []
        let stripped: [Source] = app.map { ($0.path, CloudKitStructureTests.codeOnly($0.text)) }
        failures += CloudKitStructureTests.appSiteFailures(#"repliesEnabled"#, in: stripped,
                                                           allowed: CloudKitStructureTests.appSites(["Model/RepliesSwitch.swift": [switchKeyLine: 1]]),
                                                           rule: "the Replies switch's key is spelled by RepliesSwitch alone")
        failures += sites(#"\bRepliesSwitch\s*\.\s*storageKey\b"#, ["NapCatPhoneApp.swift": [switchKeeper: 1]], app,
                          rule: "one place keeps the Replies switch")
        let code: [Source] = Self.code(app)
        failures += CloudKitStructureTests.appSiteFailures(#"\brepliesOn\b"#, in: code, allowed: repliesOnSites,
                                                           rule: "the stored choice is handed to the board at its triggers and bound for Settings alone")
        failures += CloudKitStructureTests.appSiteFailures(#"\bRepliesSwitch\s*\.\s*effective\b"#, in: code, allowed: effectSites,
                                                           rule: "the switch's effect is read by the board and Settings' row alone")
        failures += pinned(sceneHead, fixtureSceneBody, in: screenFile, app, what: "the fixture root's scene triggers")
        failures += pinned(sceneHead, liveSceneBody, in: rootFile, app, what: "the live root's scene triggers")
        for (head, body, what) in rootTriggers {
            failures += pinned(head, body, in: head.hasPrefix("var ") ? PushWiringTests.sheetFile : rootFile, app, what: what)
        }
        failures += CloudKitStructureTests.appSiteFailures(#"\benteredBackground\b"#, in: code, allowed: backgroundSites,
                                                           rule: "the background goes from the delegate to the inbox, and from the inbox to the board, alone")
        failures += CloudKitStructureTests.appSiteFailures(#"\b(?:board|replies\?)\s*\.\s*(?:refresh|sync)\b"#, in: code, allowed: readSites,
                                                           rule: "the board reads at its pinned triggers alone")
        failures += pinned(stopRoutineHead, stopRoutineBody, in: settingsFile, app, what: "the stop, then both switches off")
        failures += pinned(stopHead, stopBody, in: stopFile, app, what: "one stop at a time, its outcome kept")
        failures += pinned(switchesOffHead, switchesOffBody, in: stopFile, app, what: "the switches off unless nothing was saved")
        failures += sites(#"\bstopRemoteControl\b"#, ["Settings/SettingsScreen.swift": [stopRoutineHead: 1, "Task { await stopRemoteControl(stop) }": 1]],
                          app, rule: "the stop runs from its confirmation alone")
        failures += pinned(stopSectionHead, stopSectionBody, in: settingsFile, app,
                           what: "the Stop button opens its confirmation, and the confirmation alone runs the stop")
        failures += pinned(stopAnnouncedHead, stopAnnouncedBody, in: settingsFile, app, what: "each stop's outcome announced")
        failures += pinned(stopAnnouncementHead, stopAnnouncementBody, in: settingsFile, app,
                           what: "an outcome announced with its severity, nothing as a stop starts")
        failures += sites(#"\.\s*stop\s*\("#, stopCallSites, app, rule: "the stop is started by Settings' routine alone")
        for copy in CloudKitStructureTests.constructorScanCopies(code) {
            failures += CloudKitStructureTests.appSiteFailures(#"\bRemoteStop\s*(?:\.\s*init\s*)?\("#, in: copy,
                                                               allowed: CloudKitStructureTests.appSites(["Model/RequestInbox.swift": [stopWriterBuilt: 1]]),
                                                               rule: "the stop is built at the live inbox's site alone")
        }
        if !SettingsReachabilityTests.flat(text(settingsFile, in: app)).contains(stopRow) {
            failures.append("the stop's row is shown whenever a stop exists, paired or not")
        }
        let stopCode = text(stopFile, in: app)
        if stopCode.isEmpty { failures.append("\(stopFile) is not read (the lock would be vacuous)") }
        for pattern in stopBans where CloudKitStructureTests.hits(pattern, in: stopCode) {
            failures.append("'\(pattern)' in \(stopFile) — the stop asks for no match and needs no key")
        }
        return CloudKitStructureTests.unique(failures)
    }

    @Test func theLiveBoardItsSwitchAndTheStopArePinned() throws {
        let app = try Self.app()
        #expect(Self.liveFailures(app).isEmpty, "\(Self.liveFailures(app))")
        let root = Self.rootFile
        let settings = Self.settingsFile
        let feed = "\(Self.appDir)/Model/AlertFeed.swift"
        Self.checkCanaries([
            ("a second keeper of the switch", Self.mutate(app, feed) { $0 + "\nenum Spare { static let key = RepliesSwitch.storageKey }" }),
            ("the switch's key spelled elsewhere", Self.mutate(app, Self.composerFile) { $0 + "\nlet spare = \"repliesEnabled\"" }),
            ("the switch on by default", Self.mutate(app, root) {
                $0.replacingOccurrences(of: "private var repliesOn = false", with: "private var repliesOn = true") }),
            ("the board read with the switch on regardless", Self.mutate(app, root) {
                $0.replacingOccurrences(of: ".task { await inbox.replies?.sync(switchedOn: repliesOn) }",
                                        with: ".task { await inbox.replies?.sync(switchedOn: true) }") }),
            ("the switch's effect skipped by the board", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "pushes == nil || RepliesSwitch.effective(stored: switchedOn == true, keyHealth: keyring.health())",
                                        with: "pushes == nil || switchedOn == true") }),
            // AMENDED (#445, deliberate): the inbox's call of the board, and
            // the delegate's of the inbox (was: the root's line).
            ("the verified values kept in the background", Self.mutate(app, Self.inboxFile) {
                $0.replacingOccurrences(of: "        replies?.enteredBackground()\n", with: "") }),
            ("the inbox not told of the background", Self.mutate(app, PushWiringTests.delegateFile) {
                $0.replacingOccurrences(of: "inbox.enteredBackground()", with: "_ = inbox") }),
            ("the board told by the root too", Self.mutate(app, root) {
                $0.replacingOccurrences(of: "            if phase == .background {", with: "            if phase == .background { inbox.replies?.enteredBackground() }\n"
                    + "            if phase == .background {") }),
            ("the fixture root's background drop left out", Self.mutate(app, Self.screenFile) {
                $0.replacingOccurrences(of: "            case .background: board.enteredBackground()\n", with: "") }),
            ("no read on becoming active", Self.mutate(app, root) {
                $0.replacingOccurrences(of: "            Task { await inbox.syncPrompts(switchedOn: approvals) }\n            Task { await inbox.replies?.sync(switchedOn: repliesOn) }\n",
                                        with: "            Task { await inbox.syncPrompts(switchedOn: approvals) }\n") }),
            // #422: Settings' close, and no other's.
            ("no read as Settings closes", Self.mutate(app, root) {
                $0.replacingOccurrences(of: "            " + PushWiringTests.closeRepliesSync + "\n", with: "") }),
            ("a read as the replies close", Self.mutate(app, PushWiringTests.sheetFile) {
                $0.replacingOccurrences(of: "case .settings: true\n        case .pairing, .prompt, .replies: false",
                                        with: "case .settings, .replies: true\n        case .pairing, .prompt: false") }),
            ("no read as the pairing changes", Self.mutate(app, root) {
                $0.replacingOccurrences(of: "            Task { await inbox.replies?.refresh() }\n", with: "") }),
            ("a read on a timer", Self.mutate(app, root) {
                $0 + "\nfunc spare(i: RequestInbox) { Task { while true { await i.replies?.refresh() } } }" }),
            ("a refresh from the delegate on every push", Self.mutate(app, PushWiringTests.delegateFile) {
                $0.replacingOccurrences(of: "        if feed.isLive { UNUserNotificationCenter.current().delegate = self }\n",
                                        with: "        if feed.isLive { UNUserNotificationCenter.current().delegate = self }\n"
                                            + "        Task { await inbox.replies?.refresh() }\n") }),
            ("the stop turning only approvals off", Self.mutate(app, settings) {
                $0.replacingOccurrences(of: "        replies.wrappedValue = false\n", with: "") }),
            ("the switches off before the stop", Self.mutate(app, settings) {
                $0.replacingOccurrences(of: "        guard await stop.stop() else { return }\n        approvals = false\n",
                                        with: "        approvals = false\n        guard await stop.stop() else { return }\n") }),
            ("the switches off after a failed stop", Self.mutate(app, Self.stopFile) {
                $0.replacingOccurrences(of: "        case .failed: false\n", with: "        case .failed: true\n") }),
            ("a second stop while one is out", Self.mutate(app, Self.stopFile) {
                $0.replacingOccurrences(of: "        guard phase != .stopping else { return false }\n", with: "") }),
            ("a match asked for the stop", Self.mutate(app, Self.stopFile) {
                $0.replacingOccurrences(of: "    @ObservationIgnored private let writer: any StopWriter\n",
                                        with: "    @ObservationIgnored private let writer: any StopWriter\n    @ObservationIgnored private let gate: any BiometricGate\n") }),
            ("the stop's row shown with the pairing alone", Self.mutate(app, settings) {
                $0.replacingOccurrences(of: "                if let stop {\n                    stopSection(stop)\n                }\n", with: "") }),
            ("a second stop built", Self.mutate(app, feed) { $0 + "\nfunc spare(w: any StopWriter) -> RemoteStop { RemoteStop(writer: w) }" }),
            ("the Stop button stopping without its confirmation", Self.mutate(app, settings) {
                $0.replacingOccurrences(of: "            Button(role: .destructive, action: { confirmsStop = true }) {\n",
                                        with: "            Button(role: .destructive, action: {\n                Task { await stopRemoteControl(stop) }\n            }) {\n")
                    .replacingOccurrences(of: "            Button(Self.stopConfirmAction, role: .destructive) {\n                Task { await stopRemoteControl(stop) }\n",
                                          with: "            Button(Self.stopConfirmAction, role: .destructive) {\n                confirmsStop = false\n") }),
            ("the confirmation left out", Self.mutate(app, settings) {
                $0.replacingOccurrences(of: "action: { confirmsStop = true }", with: "action: { Task { await stopRemoteControl(stop) } }")
                    .replacingOccurrences(of: "        .confirmationDialog(Self.stopConfirmTitle, isPresented: $confirmsStop, titleVisibility: .visible) {\n"
                                            + "            Button(Self.stopConfirmAction, role: .destructive) {\n"
                                            + "                Task { await stopRemoteControl(stop) }\n            }\n        }\n", with: "") }),
            ("the stop started outside its routine", Self.mutate(app, settings) { $0 + "\nfunc spare(s: RemoteStop) async { _ = await s.stop() }" }),
            ("the Stop button in the system's red", Self.mutate(app, settings) {
                $0.replacingOccurrences(of: "                    .foregroundStyle(stop.phase == .stopping ? theme.inkSecondary : theme.error)\n",
                                        with: "") }),
            ("the Stop button not dimmed while a stop is out", Self.mutate(app, settings) {
                $0.replacingOccurrences(of: ".foregroundStyle(stop.phase == .stopping ? theme.inkSecondary : theme.error)",
                                        with: ".foregroundStyle(theme.error)") }),
            ("the outcome drawn as plain words", Self.mutate(app, settings) {
                $0.replacingOccurrences(of: "                CaptionLine(line: line)\n", with: "                footer(line.text)\n") }),
            ("the outcome not announced", Self.mutate(app, settings) {
                $0.replacingOccurrences(of: "            AccessibilityNotification.Announcement(spoken).post()\n", with: "") }),
            ("the outcome announced without its severity", Self.mutate(app, settings) {
                $0.replacingOccurrences(of: "return stopLine(new)?.spoken", with: "return stopLine(new)?.text") }),
            ("a stop's start announced", Self.mutate(app, settings) {
                $0.replacingOccurrences(of: "        case .idle, .stopping: return nil\n",
                                        with: "        case .idle: return nil\n        case .stopping: return stopLine(new)?.spoken\n") }),
        ], app, Self.liveFailures)
        #expect(Self.liveFailures(Self.mutate(app, feed) {
            $0 + "\n/// never repliesEnabled, never RepliesSwitch.storageKey, never stopRemoteControl, never stop.stop()\nlet spareRepliesOnCount = 1"
        }).isEmpty)
    }

    // MARK: 11. An ended card has no place for a message (#416)

    static let cardKindHead = "enum Kind: Equatable {"
    static let cardKindBody = "case open(VerifiedOffer) case ended(Ended)"
    /// What an ended card keeps, whole: the label's bytes and the mint time,
    /// filled from a verified offer.
    static let endedHead = "struct Ended: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, "
        + "CustomReflectable {"
    static let endedBody = "let label: [UInt8] let minted: Int init(_ offer: VerifiedOffer) { label = offer.label minted = offer.minted } "
        + "var mintedAt: Date { Date(timeIntervalSince1970: TimeInterval(minted)) } "
        + "var labelText: String { String(decoding: label, as: UTF8.self) } var description: String { \"Ended(redacted)\" } "
        + "var debugDescription: String { description } " + RecordPathStructureTests.redactionLine
    /// Its part of the screen, whole: from its case to the end of the switch.
    static let endedDrawnHead = "case .ended(let ended):"
    static let endedDrawnBody = "heading(ended.labelText, ReplyScreen.endedAgeLine(minted: ended.mintedAt, now: now))"
    static let endedSites: [String: [String: Int]] = ["Model/ReplyComposer.swift": [
        "case ended(Ended)": 1, endedHead: 1,
        "return ReplyCard(id: id, slot: offer.slot, kind: isOpen ? .open(offer) : .ended(ReplyCard.Ended(offer)),": 1,
    ]]

    static func endedCardFailures(_ app: [Source]) -> [String] {
        var failures = pinned(cardKindHead, cardKindBody, in: composerFile, app, what: "a card's two kinds")
        failures += pinned(endedHead, endedBody, in: composerFile, app, what: "what an ended card keeps of its offer")
        failures += pinned(endedDrawnHead, endedDrawnBody, in: screenFile, app, what: "what the screen draws of an ended offer")
        failures += sites(#"\bEnded\b"#, endedSites, app, rule: "an ended card is made by the board, from the verified offer it holds")
        return failures
    }

    @Test func anEndedCardHasNoPlaceForAMessage() throws {
        let app = try Self.app()
        #expect(Self.endedCardFailures(app).isEmpty, "\(Self.endedCardFailures(app))")
        func composer(_ old: String, _ new: String) -> [Source] {
            Self.mutate(app, Self.composerFile) { $0.replacingOccurrences(of: old, with: new) }
        }
        func drawn(_ new: String) -> [Source] {
            Self.mutate(app, Self.screenFile) { $0.replacingOccurrences(of: Self.endedDrawnBody, with: new) }
        }
        Self.checkCanaries([
            ("a message on the ended kind", composer("        let minted: Int\n\n        init(_ offer: VerifiedOffer) {\n",
                                                     "        let minted: Int\n        let contextBytes: [UInt8]\n\n"
                                                         + "        init(_ offer: VerifiedOffer) {\n            contextBytes = offer.contextBytes\n")),
            ("the whole offer on the ended kind", composer("case ended(Ended)", "case ended(VerifiedOffer)")),
            ("a third kind", composer("        case ended(Ended)\n", "        case ended(Ended)\n        case over(VerifiedOffer)\n")),
            ("an ended card filled from a claim", Self.mutate(app, Self.composerFile) {
                $0 + "\nextension ReplyCard.Ended { init(claim: ReplyOfferClaim) { label = claim.label; minted = claim.minted } }" }),
            ("the ended card's label from elsewhere", composer("            label = offer.label\n", "            label = offer.contextBytes\n")),
            ("the open card's time line on an ended card", drawn(Self.endedDrawnBody.replacingOccurrences(of: "endedAgeLine", with: "ageLine"))),
            ("a text of its own on an ended card", drawn(Self.endedDrawnBody + "\n                marked(ended.labelText)")),
            ("a draft on an ended card", drawn(Self.endedDrawnBody + "\n                if let composer = card.composer { draft(composer) }")),
        ], app, Self.endedCardFailures)
        #expect(Self.endedCardFailures(Self.mutate(app, Self.composerFile) {
            $0 + "\n/// never an Ended with a context here\nlet spareEndedCards = 1"
        }).isEmpty)
    }

    // MARK: 13. No field is given the focus by code (#449)

    /// UIKit's word to take the focus, SwiftUI's state that moves it, and the
    /// modifier that binds a field to that state. None has a site in the app.
    static let focusWords: [String] = [#"\bbecomeFirstResponder\b"#, #"\bFocusState\b"#, #"\.\s*focused\s*\("#]

    /// Read with the string literals in: at no site at all, a word in a
    /// literal can only over-match.
    static func focusFailures(_ app: [Source]) -> [String] {
        let code: [Source] = app.map { ($0.path, CloudKitStructureTests.codeOnly($0.text)) }
        var failures: [String] = []
        for copy in CloudKitStructureTests.constructorScanCopies(code) {
            for word in focusWords {
                failures += CloudKitStructureTests.appSiteFailures(word, in: copy, allowed: [:], rule: "the app gives no field the focus by code")
            }
        }
        return CloudKitStructureTests.unique(failures)
    }

    @Test func noFieldIsGivenTheFocusByCode() throws {
        let app = try Self.app()
        #expect(app.contains { $0.path == Self.screenFile }, "vacuity: the app's sources are read")
        #expect(Self.focusFailures(app).isEmpty, "\(Self.focusFailures(app))")
        /// Each plant, and the one word that refuses it.
        let plants: [(name: String, path: String, line: String, word: String)] = [
            ("a field asked to take the focus", Self.screenFile, "@MainActor func spare(field: UITextView) { field.becomeFirstResponder() }", Self.focusWords[0]),
            ("the focus asked for by name", Self.fieldFile, "@MainActor let spare = #selector(UIResponder.becomeFirstResponder)", Self.focusWords[0]),
            ("a focus state", Self.settingsFile, "struct Spare { @FocusState var isTypedIn: Bool }", Self.focusWords[1]),
            ("a field bound to a focus state", Self.settingsFile, "extension View { func spare(_ on: Spare) -> some View { self.focused(on.state) } }", Self.focusWords[2]),
            ("the binding in backticks", Self.screenFile, "extension View { func spare(_ on: Spare) -> some View { self.`focused`(on.state) } }", Self.focusWords[2]),
            ("the binding around a comment", Self.screenFile, "extension View { func spare(_ on: Spare) -> some View { self.focused/* on */(on.state) } }", Self.focusWords[2]),
        ]
        #expect(Set(plants.map(\.word)) == Set(Self.focusWords), "vacuity: a plant for each word")
        let mutants: [(String, [Source])] = plants.map { plant in (plant.name, Self.mutate(app, plant.path) { $0 + "\n" + plant.line }) }
        Self.checkCanaries(mutants, app, Self.focusFailures)
        for ((name, mutant), plant) in zip(mutants, plants) {
            let failures: [String] = Self.focusFailures(mutant)
            #expect(!failures.isEmpty && failures.allSatisfy { $0.hasPrefix("'\(plant.word)'") }, "\(name): refused by its own word: \(failures)")
        }
        #expect(Self.focusFailures(Self.mutate(app, Self.screenFile) {
            $0 + "\n/// never becomeFirstResponder, never a FocusState, never .focused(\nlet isFocused = 1, focusStateless = 2"
        }).isEmpty)
    }
}
