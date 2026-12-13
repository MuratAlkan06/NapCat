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
///    Markdown text, link, URL opener, data detector or web view.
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
    /// The reply path's own sources.
    static let replyFiles = [offerFile, signerFile, composerFile, screenFile, recordsFile, fixtureFile]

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
                                         "let status = ReplyStatusCheck.verify(claim, with: mac)": 1],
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
        failures += sites(#"\bremoteStop(?:Name)?\b"#, ["Live/CloudKitReplyRecords.swift": [
            "CKRecord(recordType: ReplyWire.RecordType.remoteStop.rawValue,": 1,
            "recordID: CKRecord.ID(recordName: ReplyWire.remoteStopName, zoneID: CloudKitAlertSource.approvalsZoneID))": 1]],
                          app, rule: "the stop's name and type appear on its record's lines alone")
        failures += sites(#"\bCloudKitReplyWriter\b"#, ["Live/CloudKitReplyRecords.swift": ["struct CloudKitReplyWriter: ReplyWriter {": 1]], app,
                          rule: "no app source builds the CloudKit reply writer")
        failures += sites(#"\bCloudKitStopWriter\b"#, ["Live/CloudKitReplyRecords.swift": ["struct CloudKitStopWriter {": 1]], app,
                          rule: "no app source builds the stop writer")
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
            $0.replacingOccurrences(of: "InputDrawing(input: offer.contextText, muted: false).equatable()\n                case .shown:",
                                    with: "Text(LocalizedStringKey(offer.contextText))\n                case .shown:") }))
        mutants.append(("the label through a key", Self.mutate(app, Self.screenFile) {
            $0.replacingOccurrences(of: "Text(verbatim: offer.label.isEmpty ? ReplyScreen.noLabel : offer.labelText)",
                                    with: "Text(offer.label.isEmpty ? ReplyScreen.noLabel : offer.labelText)") }))
        Self.checkCanaries(mutants, app, Self.screenFailures)
        #expect(Self.screenFailures(Self.mutate(app, Self.screenFile) {
            $0 + "\n/// never Text(\"x\"), never a Link or markdown\nlet spareTextual = Text(verbatim: \"x\")"
        }).isEmpty)
    }

    // MARK: 6. The board, built in the fixtures alone

    static let makeHead = "static func make(options: LaunchOptions) -> ReplyBoard? {"
    static let makeBody = "guard let state = options.reply, options.request == nil, options.pairing == nil else { return nil } "
        + "return board(state, now: Date(), biometrics: LocalAuthenticationGate())"
    static let boardLine = "return ReplyBoard(mac: MacSignature(keyring: keyring), keyring: keyring, biometrics: biometrics,"
    static let rootShape = "WindowGroup { if let replies { ReplyRoot(board: replies) } else { ReceiverRoot("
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
        for copy in CloudKitStructureTests.constructorScanCopies(code(app)) {
            failures += CloudKitStructureTests.appSiteFailures(#"\bReplyBoard\s*(?:\.\s*init\s*)?\("#, in: copy,
                                                               allowed: CloudKitStructureTests.appSites(["Fixtures/FixtureReplies.swift": [boardLine: 1]]),
                                                               rule: "the board is built in the fixtures alone")
        }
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
        let reply = #"(?i)repl(?:y|ies)"#
        for (path, head) in liveFactories {
            guard let body = CloudKitStructureTests.body(after: head, in: text(path, in: app)) else {
                failures.append("'\(head)' moved in \(path) (the lock would be vacuous)")
                continue
            }
            if CloudKitStructureTests.hits(reply, in: body) { failures.append("a live factory in \(path) names a reply") }
        }
        if CloudKitStructureTests.hits(reply, in: text(PushWiringTests.delegateFile, in: app)) {
            failures.append("the app delegate names a reply")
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
    static let sendBody = "guard let asked = answerable(slot, at: clock()), let draft = held[slot]?.composer, draft.canSend else { return } "
        + "held[slot]?.write = .confirming guard case .confirmed(let match) = await biometrics.confirm(reason: Self.reason) else { "
        + "held[slot]?.write = .notConfirmed log(.notConfirmed, 1) return } await deliver(slot, asked: asked, draft: draft.bytes, match: match)"
    static let deliverHead = "private func deliver(_ slot: [UInt8], asked: VerifiedOffer, draft: [UInt8], match: any BiometricMatch) async {"
    static let deliverBody = "defer { match.invalidate() } runChecks(slot) guard let entry = held[slot], let offer = entry.offer, offer == asked, "
        + "clock() < offer.expiresAt, entry.status == nil, entry.write == .confirming, entry.composer.bytes == draft, "
        + "entry.composer.canSend else { held[slot]?.write = .none log(.stale, 1) return } "
        + "let signing = ReplySigner.sign(draft, for: offer, at: clock(), with: keyring, match: match) "
        + "guard case .signed(let reply) = signing else { held[slot]?.write = signing == .notSigned ? .unsigned : .none log(.unsigned, 1) "
        + "return } held[slot]?.write = .sending let outcome = await writer.write(reply) log(ReplyLog.Code.written(outcome), 1) "
        + "switch outcome { case .saved: held[slot]?.write = .sent held[slot]?.sent = reply.textDigest case .taken, .unconfirmed: "
        + "held[slot]?.write = .mayHaveLanded held[slot]?.sent = reply.textDigest held[slot]?.composer.freeze() "
        + "case .failed: held[slot]?.write = .unsent }"
    static let backgroundHead = "func enteredBackground() {"
    static let backgroundBody = "for slot in held.keys { held[slot]?.offer = nil held[slot]?.status = nil } log(.dropped, held.count)"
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
                $0.replacingOccurrences(of: "        defer { match.invalidate() }\n        runChecks(slot)\n", with: "        runChecks(slot)\n") }),
            ("no check before the signature", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "        defer { match.invalidate() }\n        runChecks(slot)\n", with: "        defer { match.invalidate() }\n") }),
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
            ("Delivered without the digest", Self.mutate(app, Self.composerFile) {
                $0.replacingOccurrences(of: "if !status.reply.isEmpty && status.reply != sent { return .ended }\n", with: "") }),
            ("a signed reply built elsewhere", Self.mutate(app, Self.fixtureFile) {
                $0 + "\nlet spareReply = SignedReply(slot: [], decided: Date(), text: [], textDigest: [], signature: Data())" }),
        ], app, Self.signerFailures)
    }

    // MARK: 8. Nothing coded, stored or timed

    static let storeBans: [String] = [
        #"\b(?:Codable|Encodable|Decodable|NSCoding|NSSecureCoding|JSONEncoder|PropertyListEncoder|NSKeyedArchiver)\b"#,
        #"\b(?:UserDefaults|AppStorage|SceneStorage|NSUbiquitousKeyValueStore)\b"#, #"\b(?:FileManager|FileHandle|createFile)\b"#,
        #"\.\s*write\s*\(\s*to\s*:"#, #"\b(?:SecItem\w*|kSec\w*|KeychainSigningKeyStore|phoneKeychain)\b"#,
        #"\b(?:documentDirectory|cachesDirectory|applicationSupportDirectory|temporaryDirectory)\b"#,
        PushWiringTests.timerWords,
    ]

    static func storeFailures(_ app: [Source]) -> [String] {
        var failures: [String] = []
        for (path, text) in code(app) where replyFiles.contains(path) {
            for copy in CloudKitStructureTests.constructorScanCopies(text) {
                for pattern in storeBans where CloudKitStructureTests.hits(pattern, in: copy) {
                    failures.append("'\(pattern)' in \(path) — no reply value is coded, stored or kept on a timer")
                }
            }
        }
        if code(app).filter({ replyFiles.contains($0.path) }).count != replyFiles.count {
            failures.append("a reply source is not read (the lock would be vacuous)")
        }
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
        ]
        Self.checkCanaries(plants.map { path, plant in ("'\(plant)' in \(path)", Self.mutate(app, path) { $0 + "\n" + plant }) }, app,
                           Self.storeFailures)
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
            "Model/ReplyComposer.swift": ["clock: @escaping () -> Date = Date.init, log: @escaping (ReplyLog.Code, Int) -> Void = ReplyLog.record) {": 1],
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
            + [ReplyWire.remoteStopName] + ReplySigning.domains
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
}
