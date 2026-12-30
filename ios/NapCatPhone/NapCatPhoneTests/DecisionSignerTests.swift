import CryptoKit
import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

/// What the Mac does with a decision, rebuilt here from the wire alone (the
/// phone cannot link the Mac's `DecisionVerifier`; this is its message and
/// its check, line for line): the canonical decision message over the
/// Mac's OWN copy of the prompt's three fields, and ECDSA P-256 over
/// SHA-256 of it.
enum MacCheck {
    static func message(_ verdict: ApprovalWire.Verdict, promptID: PromptID, decidedAt: Int, toolName: String,
                        inputPreview: String, projectLabel: String) -> [UInt8]? {
        let shown = SHA256.hash(data: ApprovalSigning.shownDigestInput(toolName: toolName, inputPreview: inputPreview,
                                                                       projectLabel: projectLabel))
        return ApprovalSigning.decisionMessage(wireVersion: ApprovalWire.wireVersion, promptID: promptID, verdict: verdict,
                                               decidedAt: decidedAt, shownDigest: Array(shown))
    }

    /// Whether the Mac, holding `copy` as it wrote it, would count
    /// `decision` as signed by `publicKey`.
    static func verifies(_ decision: PhoneDecision, copy: PendingRequest, publicKey: [UInt8]) -> Bool {
        let seconds = decision.decidedAt.timeIntervalSince1970
        guard seconds == seconds.rounded(.down), decision.promptID == copy.id,
              let message = message(decision.verdict, promptID: decision.promptID, decidedAt: Int(seconds),
                                    toolName: copy.toolName, inputPreview: copy.inputPreview, projectLabel: copy.projectLabel)
        else { return false }
        return SignatureCheck.verifies(decision.signature, over: message, by: publicKey)
    }
}

/// The decision signer (F4 slice S-PAIR-B, CL-1): the phone signs the
/// canonical message over the prompt's fields AS RECEIVED, in whole
/// seconds, with the committed key and one match; and the locks that keep
/// it the one place that does.
@MainActor
@Suite struct DecisionSignerTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// A request whose fields hold what a display would change: spaces, a
    /// tab, a line break, a decomposed é (NFD) and a non-ASCII label.
    static let tricky = PendingRequest(id: RequestFixtures.id(0x51), toolName: "Write",
                                       inputPreview: "{\"file_path\":\"/tmp/cafe\u{0301}.txt\",\"content\":\"a b\tc\nd\"}",
                                       projectLabel: "naïve", createdAt: now, expiresAt: now.addingTimeInterval(600))!

    /// A paired software keyring and its public key.
    static func paired() -> (keys: PhoneKeyringTests.World, publicKey: [UInt8]) {
        let keys = PhoneKeyringTests.World()
        let publicKey = keys.keyring.makeProvisional(pinning: keys.mac) ?? []
        _ = keys.keyring.commitProvisional(pinning: keys.mac)
        return (keys, publicKey)
    }

    // MARK: The message

    /// The six pinned lines, with the digest of the fields as received.
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func theMessageIsTheWiresSixLines(_ verdict: ApprovalWire.Verdict) throws {
        let request = Self.tricky
        let message = try #require(DecisionSigner.message(verdict, for: request, decidedAt: Self.now))
        let shown = SHA256.hash(data: ApprovalSigning.shownDigestInput(toolName: request.toolName, inputPreview: request.inputPreview,
                                                                       projectLabel: request.projectLabel))
        let expected = "napcat-decision-v1\nwire:1\nprompt:\(request.id.hex)\nverdict:\(verdict.rawValue)\n"
            + "decided:1800000000\nshown:\(ApprovalSigning.lowercaseHex(Array(shown)))\n"
        #expect(message == Array(expected.utf8))
        #expect(DecisionSigner.shownDigest(of: request) == Array(shown))
    }

    /// A time that is not a whole second from 1970 has no line.
    @Test func onlyAWholeSecondHasALine() {
        #expect(DecisionSigner.message(.allow, for: Self.tricky, decidedAt: Self.now.addingTimeInterval(0.5)) == nil)
        #expect(DecisionSigner.message(.allow, for: Self.tricky, decidedAt: Date(timeIntervalSince1970: -1)) == nil)
        #expect(DecisionSigner.wholeSecond(Self.now.addingTimeInterval(0.999)) == Self.now)
        #expect(DecisionSigner.wholeSecond(Self.now) == Self.now)
    }

    /// The decision value refuses what the wire cannot carry.
    @Test func aDecisionHoldsAWholeSecondAndSixtyFourBytes() {
        let id = RequestFixtures.id(1)
        let good = Data(repeating: 7, count: 64)
        #expect(PhoneDecision(promptID: id, verdict: .deny, decidedAt: Self.now, signature: good) != nil)
        #expect(PhoneDecision(promptID: id, verdict: .deny, decidedAt: Self.now.addingTimeInterval(0.25), signature: good) == nil)
        #expect(PhoneDecision(promptID: id, verdict: .deny, decidedAt: Date(timeIntervalSince1970: -1), signature: good) == nil)
        for count in [0, 63, 65, 72] {
            #expect(PhoneDecision(promptID: id, verdict: .deny, decidedAt: Self.now, signature: Data(count: count)) == nil)
        }
    }

    // MARK: The signature

    /// The Mac counts it: the paired key signed exactly this decision over
    /// the Mac's own copy of the fields, Allow and Deny alike.
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func theMacCountsTheSignedDecision(_ verdict: ApprovalWire.Verdict) throws {
        let (keys, publicKey) = Self.paired()
        let outcome = DecisionSigner.sign(verdict, for: Self.tricky, at: Self.now.addingTimeInterval(0.7), with: keys.keyring,
                                          match: TestMatch())
        guard case .signed(let decision) = outcome else {
            Issue.record("not signed: \(outcome)")
            return
        }
        #expect(decision.promptID == Self.tricky.id && decision.verdict == verdict)
        #expect(decision.decidedAt == Self.now, "whole seconds, rounded down")
        #expect(decision.signature.count == 64)
        #expect(MacCheck.verifies(decision, copy: Self.tricky, publicKey: publicKey))
    }

    /// What-you-see-is-what-you-sign holds only over the RECEIVED bytes: the
    /// same decision does not verify over the screen's drawing of the input
    /// (whitespace marks), over the fields in another normalization form,
    /// or for another verdict, prompt or second.
    @Test func itSignsTheFieldsAsReceivedNotAsDrawn() throws {
        let (keys, publicKey) = Self.paired()
        guard case .signed(let decision) = DecisionSigner.sign(.allow, for: Self.tricky, at: Self.now, with: keys.keyring,
                                                               match: TestMatch()) else {
            Issue.record("not signed")
            return
        }
        let drawn = VisibleWhitespace.segments(Self.tricky.inputPreview).map(\.shown).joined()
        let others: [(String, PendingRequest)] = [
            ("the drawn input", Self.copy(inputPreview: drawn)),
            ("the input in NFC", Self.copy(inputPreview: Self.tricky.inputPreview.precomposedStringWithCanonicalMapping)),
            ("the label in NFD", Self.copy(projectLabel: Self.tricky.projectLabel.decomposedStringWithCanonicalMapping)),
            ("trimmed", Self.copy(inputPreview: Self.tricky.inputPreview.replacingOccurrences(of: "\t", with: " "))),
        ]
        for (name, copy) in others {
            #expect(Array(copy.inputPreview.utf8) != Array(Self.tricky.inputPreview.utf8)
                    || Array(copy.projectLabel.utf8) != Array(Self.tricky.projectLabel.utf8), "\(name) changed nothing")
            #expect(!MacCheck.verifies(decision, copy: copy, publicKey: publicKey), "\(name) verified")
        }
        #expect(MacCheck.verifies(decision, copy: Self.tricky, publicKey: publicKey))
        let deny = try #require(PhoneDecision(promptID: decision.promptID, verdict: .deny, decidedAt: decision.decidedAt,
                                              signature: decision.signature))
        #expect(!MacCheck.verifies(deny, copy: Self.tricky, publicKey: publicKey), "the verdict is signed")
        let later = try #require(PhoneDecision(promptID: decision.promptID, verdict: .allow, decidedAt: decision.decidedAt.addingTimeInterval(1),
                                               signature: decision.signature))
        #expect(!MacCheck.verifies(later, copy: Self.tricky, publicKey: publicKey), "the second is signed")
    }

    static func copy(inputPreview: String? = nil, projectLabel: String? = nil) -> PendingRequest {
        PendingRequest(id: tricky.id, toolName: tricky.toolName, inputPreview: inputPreview ?? tricky.inputPreview,
                       projectLabel: projectLabel ?? tricky.projectLabel, createdAt: tricky.createdAt, expiresAt: tricky.expiresAt)!
    }

    /// Another key's signature never passes for the paired one's.
    @Test func onlyThePairedKeysSignatureCounts() {
        let (keys, _) = Self.paired()
        let (_, stranger) = Self.paired()
        guard case .signed(let decision) = DecisionSigner.sign(.deny, for: Self.tricky, at: Self.now, with: keys.keyring,
                                                               match: TestMatch()) else {
            Issue.record("not signed")
            return
        }
        #expect(!MacCheck.verifies(decision, copy: Self.tricky, publicKey: stranger))
    }

    /// What the keyring says passes through, and the match is spent on
    /// every path.
    @Test func whatTheKeyringSaysPassesThrough() throws {
        let unpaired = PhoneKeyringTests.World()
        let match = TestMatch()
        #expect(DecisionSigner.sign(.allow, for: Self.tricky, at: Self.now, with: unpaired.keyring, match: match) == .unpaired)
        #expect(!match.isValid)
        let (keys, _) = Self.paired()
        keys.enclave.forced = .notAuthorized
        #expect(DecisionSigner.sign(.allow, for: Self.tricky, at: Self.now, with: keys.keyring, match: TestMatch()) == .notSigned)
        keys.enclave.forced = nil
        keys.enclave.killed = [try #require(keys.committedBlock())]
        keys.enrolled = PhoneKeyringTests.after
        #expect(DecisionSigner.sign(.allow, for: Self.tricky, at: Self.now, with: keys.keyring, match: TestMatch()) == .selfUnpaired)
        let spent = TestMatch()
        spent.invalidate()
        let (fresh, _) = Self.paired()
        #expect(DecisionSigner.sign(.allow, for: Self.tricky, at: Self.now, with: fresh.keyring, match: spent) == .notSigned,
                "a spent match signs nothing")
    }

    /// A time before 1970 signs nothing, and still spends the match.
    @Test func aTimeWithNoLineSignsNothing() {
        let (keys, _) = Self.paired()
        let match = TestMatch()
        #expect(DecisionSigner.sign(.allow, for: Self.tricky, at: Date(timeIntervalSince1970: -5), with: keys.keyring,
                                    match: match) == .notSigned)
        #expect(!match.isValid)
        #expect(keys.enclave.signed.isEmpty)
    }

    // MARK: The lock: one signer, over the fields as received

    typealias Source = CloudKitStructureTests.Source
    static let appDir = CloudKitStructureTests.appDir
    static let signerFile = "\(appDir)/Model/DecisionSigner.swift"
    static let inboxFile = "\(appDir)/Model/RequestInbox.swift"
    /// The inbox's one call to the signer. AMENDED (#327): over the request
    /// of the entry `send` re-checked (the one asked about).
    static let inboxSigning = "let signing = DecisionSigner.sign(verdict, for: entry.request, at: clock(), with: keyring, match: match)"
    static let digestInput = "Array(SHA256.hash(data: ApprovalSigning.shownDigestInput(toolName: request.toolName, "
        + "inputPreview: request.inputPreview, projectLabel: request.projectLabel)))"
    /// Anything that changes text or draws it: never between the record's
    /// fields and the digest.
    static let displayTokens = ["VisibleWhitespace", "PhoneLine", "AttributedString", "Text(", "precomposed", "decomposed",
                                "replacingOccurrences", "trimmingCharacters", "lowercased", "uppercased", "folding(",
                                "applyingTransform", "description", "inputDrawing", "InputDrawing"]

    /// Every site naming a method called `sign`, in the app (#166): the
    /// committed key's (`PhoneKeyring.sign`) is called once, by the signer;
    /// the enclave seam's is declared three times (the protocol, the live
    /// enclave, the software one) and called by the keyring twice; the
    /// signer's own is declared once and called once, by the inbox's write.
    /// The two lines of copy say "sign" in a string (a word in a string
    /// counts: reword it, or list its line here).
    static let signSites = CloudKitStructureTests.appSites([
        "Model/DecisionSigner.swift": ["static func sign(_ verdict: ApprovalWire.Verdict, for request: PendingRequest, at now: Date, "
                                       + "with keyring: PhoneKeyring,": 1, "switch keyring.sign(message, match: match) {": 1],
        "Model/PhoneKeyring.swift": ["func sign(_ message: [UInt8], match: any BiometricMatch) -> Signing {": 1,
                                     "switch enclave.sign(message, with: key.keyData, match: match) {": 1,
                                     "return enclave.sign(message, with: key.keyData, match: match)": 1],
        "Model/SigningKey.swift": ["func sign(_ message: [UInt8], with keyData: Data, match: any BiometricMatch) -> SigningOutcome": 1],
        "Live/SecureEnclaveSigner.swift": ["func sign(_ message: [UInt8], with keyData: Data, match: any BiometricMatch) -> SigningOutcome {": 1],
        "Fixtures/SoftwareEnclave.swift": ["func sign(_ message: [UInt8], with keyData: Data, match: any BiometricMatch) -> SigningOutcome {": 1],
        "Model/RequestInbox.swift": [inboxSigning: 1],
        // AMENDED (#453, deliberate): the sentence ends in what to do next, by
        // where the pairing stands (was: "try again" for every state).
        "Model/RequestStatus.swift": ["return PhoneLine(text: \"Unsigned — this iPhone couldn't sign your answer, so nothing was sent; "
                                      + "\\(Self.nextStep(with: key))\",": 1],
        "Screen/PairingScreen.swift": ["case .notSigned: \"Unsigned — this iPhone couldn't sign with its new key, so nothing was saved\"": 1],
        // AMENDED (#362): the reply signer, the one other signer of the
        // committed key (a reply is signed by the paired key, after one
        // match), declared once and called once, by the reply board's one
        // send.
        "Model/ReplySigner.swift": ["static func sign(_ text: [UInt8], for offer: VerifiedOffer, at now: Date, with keyring: PhoneKeyring,": 1,
                                    "switch keyring.sign(message, match: match) {": 1],
        "Model/ReplyComposer.swift": ["let signing = ReplySigner.sign(draft, for: offer, at: clock(), with: keyring, match: match)": 1],
    ])
    /// #362: the reply signer's file, the one other file where the committed
    /// key signs, once.
    static let replySignerFile = "\(appDir)/Model/ReplySigner.swift"

    /// The decision message, the shown digest and the decision value are
    /// built in the signer only; the digest is over the request's three
    /// fields as they are, and the signer names nothing that draws or
    /// changes text; the committed key signs only there; and the inbox's
    /// one write sends what the signer signed, after the window's re-check.
    ///
    /// AMENDED (#166, the S-PAIR-B security review): the committed key's
    /// signing is pinned by the METHOD'S NAME, not by a receiver spelled
    /// `keyring.` (B17 and B20 signed through `let s = k.sign` and a renamed
    /// receiver): every site naming `sign` is on `signSites`, so an
    /// unapplied reference, an alias or an implicit self is a new site. And
    /// no app source has an implicit `.init(` (B6 built an unsigned decision
    /// with `let d: PhoneDecision? = .init(…)`).
    ///
    /// AMENDED (#362): the reply signer (`ReplySigner.sign`) is the one other
    /// site where the committed key signs: once, in its own file, and called
    /// once, by the reply board's send. The decision's message, digest and
    /// value stay the decision signer's alone.
    static func signerFailures(_ app: [Source]) -> [String] {
        var failures: [String] = []
        for (path, text) in app {
            let code = RecordPathStructureTests.constructionSpelling(CloudKitStructureTests.codeOnly(text))
            let here = path == signerFile
            for (token, count) in [("ApprovalSigning.decisionMessage(", 1), ("ApprovalSigning.shownDigestInput(", 1),
                                   ("PhoneDecision(", 1), ("keyring.sign(", 1)] {
                let allowed: Int = here || (token == "keyring.sign(" && path == replySignerFile) ? count : 0
                if CloudKitStructureTests.occurrences(of: token, in: code) != allowed {
                    failures.append("'\(token)' in \(path) — only the decision signer (and, for a reply, the reply signer), once")
                }
            }
        }
        failures += CloudKitStructureTests.appSiteFailures(#"\bsign\b"#, in: app.map { ($0.path, CloudKitStructureTests.codeOnly($0.text)) },
                                                           allowed: signSites, rule: "the committed key signs once, in the signer")
        failures += RecordPathStructureTests.implicitInitFailures(app, rule: "a decision is built only by the signer")
        let signer = CloudKitStructureTests.codeOnly(app.first { $0.path == signerFile }?.text ?? "")
        if !SettingsReachabilityTests.flat(signer).contains(digestInput) {
            failures.append("the shown digest must be taken over the request's three fields as received")
        }
        for token in displayTokens where signer.contains(token) {
            failures.append("'\(token)' in the signer — the digest is over the fields as received, never a drawn form")
        }
        let inbox = SettingsReachabilityTests.flat(app.first { $0.path == inboxFile }?.text ?? "")
        // AMENDED (#445, deliberate): the re-check begins with the count of the
        // app's backgrounds (was: with the window).
        let order = ["guard backgrounds == count, phase(of: id)?.isPending == true, let entry = entries[id], entry.request == asked, "
                        + "entry.answer == .confirming(verdict) else {",
                     inboxSigning, "guard case .signed(let decision) = signing else {", "let outcome = await writer.write(decision)"]
        var cursor = inbox.startIndex
        for step in order {
            guard let found = inbox.range(of: step, range: cursor..<inbox.endIndex) else {
                failures.append("the inbox's write lost '\(step)', or it moved out of order")
                break
            }
            cursor = found.upperBound
        }
        return failures
    }

    @Test func oneSignerSignsTheFieldsAsReceived() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: Self.appDir)
        #expect(app.contains { $0.path == Self.signerFile }, "vacuity: the signer is where the lock looks")
        #expect(Self.signerFailures(app).isEmpty, "\(Self.signerFailures(app))")
        func mutate(_ path: String, _ transform: (String) -> String) -> [Source] {
            app.map { $0.path == path ? ($0.path, transform($0.text)) : $0 }
        }
        let mutants: [(String, [Source])] = [
            ("the digest over the drawn input", mutate(Self.signerFile) {
                $0.replacingOccurrences(of: "inputPreview: request.inputPreview,",
                                        with: "inputPreview: VisibleWhitespace.segments(request.inputPreview).map(\\.shown).joined(),") }),
            ("the digest over a normalized label", mutate(Self.signerFile) {
                $0.replacingOccurrences(of: "projectLabel: request.projectLabel)",
                                        with: "projectLabel: request.projectLabel.precomposedStringWithCanonicalMapping)") }),
            ("a second message builder", mutate(Self.inboxFile) {
                $0 + "\nlet spare = ApprovalSigning.decisionMessage(wireVersion: 1, promptID: p, verdict: .allow, decidedAt: 0, shownDigest: d)" }),
            ("an unsigned decision built elsewhere", mutate(Self.inboxFile) {
                $0 + "\nlet spare = PhoneDecision.init(promptID: p, verdict: .deny, decidedAt: d, signature: s)" }),
            ("the key used elsewhere", mutate(Self.inboxFile) { $0 + "\nfunc spare() { _ = keyring.sign(m, match: x) }" }),
            ("the write before the signature", mutate(Self.inboxFile) {
                $0.replacingOccurrences(of: "let outcome = await writer.write(decision)", with: "let outcome = await writer.write(spare)") }),
            // #166: the security review's B6, B17 and B20, as planted.
            ("B6: an unsigned decision by typed implicit init", mutate(Self.inboxFile) {
                $0 + "\nfunc forge(_ p: PromptID) -> PhoneDecision? { let d: PhoneDecision? = .init(promptID: p, verdict: .allow, "
                    + "decidedAt: Date(timeIntervalSince1970: 0), signature: Data(count: 64)); return d }" }),
            ("B17: the committed key signs through an unapplied reference", mutate(Self.inboxFile) {
                $0 + "\nextension RequestInbox { func sneak3(k: PhoneKeyring, m: any BiometricMatch) { let s = k.sign; _ = s([1], m) } }" }),
            ("B20: the committed key signs through a renamed receiver", mutate(Self.inboxFile) {
                $0 + "\nextension RequestInbox { func sneak6(_ m: any BiometricMatch) { let k = keyring; _ = k.sign([1], match: m) } }" }),
            // … and their neighbours: an implicit self, the signer's file
            // itself, a backticked name, the curried type member, and an
            // implicit init returned or handed on.
            ("the key signs on its implicit self", mutate("\(Self.appDir)/Model/PhoneKeyring.swift") {
                $0 + "\nextension PhoneKeyring { func spare(_ m: any BiometricMatch) -> Signing { sign([1], match: m) } }" }),
            ("a second signature in the signer", mutate(Self.signerFile) {
                $0 + "\nextension DecisionSigner { static func spare(k: PhoneKeyring, m: any BiometricMatch) { _ = k.sign([1], match: m) } }" }),
            ("a backticked call", mutate(Self.inboxFile) { $0 + "\nfunc spare(k: PhoneKeyring, m: any BiometricMatch) { _ = k.`sign`([1], match: m) }" }),
            ("the curried member", mutate(Self.inboxFile) { $0 + "\nlet spare = PhoneKeyring.sign" }),
            ("a decision returned by implicit init", mutate(Self.inboxFile) {
                $0 + "\nfunc spare(p: PromptID, d: Date, s: Data) -> PhoneDecision? {\n    return .init(promptID: p, verdict: .deny, decidedAt: d, signature: s)\n}" }),
            ("a decision handed to the writer by implicit init", mutate(Self.inboxFile) {
                $0 + "\nfunc spare(w: any DecisionWriter, p: PromptID, d: Date, s: Data) async { _ = await w.write(.init(promptID: p, "
                    + "verdict: .allow, decidedAt: d, signature: s)!) }" }),
            // #362: a second signature in the reply signer, the key used by the
            // reply board itself, and the reply signer called a second time.
            ("a second signature in the reply signer", mutate(Self.replySignerFile) {
                $0 + "\nextension ReplySigner { static func spare(k: PhoneKeyring, m: any BiometricMatch) { _ = k.sign([1], match: m) } }" }),
            ("the key used by the reply board", mutate("\(Self.appDir)/Model/ReplyComposer.swift") {
                $0 + "\nextension ReplyBoard { func spare(k: PhoneKeyring, m: any BiometricMatch) { _ = keyring.sign([1], match: m) } }" }),
            ("the reply signer called a second time", mutate("\(Self.appDir)/Model/ReplyComposer.swift") {
                $0 + "\nfunc spare(o: VerifiedOffer, k: PhoneKeyring, m: any BiometricMatch) { _ = ReplySigner.sign([1], for: o, at: Date(), with: k, match: m) }" }),
            ("a decision message in the reply signer", mutate(Self.replySignerFile) {
                $0 + "\nlet spare = ApprovalSigning.decisionMessage(wireVersion: 1, promptID: p, verdict: .allow, decidedAt: 0, shownDigest: d)" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != app.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.signerFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Over-match controls: a doc comment naming the shapes, and words
        // that only begin with "sign".
        #expect(Self.signerFailures(mutate(Self.inboxFile) {
            $0 + "\n/// never let s = keyring.sign, never let d: PhoneDecision? = .init(…)\nlet signal = 1, signs = 2, signed = 3"
        }).isEmpty)
    }
}
