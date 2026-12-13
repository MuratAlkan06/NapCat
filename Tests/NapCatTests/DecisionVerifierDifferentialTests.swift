// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

/// The decision verifier as it stood before its paired-key read and its
/// signature check moved to `PairedSignature`, kept here, in the test target
/// alone, as the oracle the differential below compares against: the
/// verifier's body word for word, under another name.
enum DecisionVerifierBeforeExtraction {
    static let latestDecidedAt: TimeInterval = 9_007_199_254_740_992

    static func verify(_ evidence: DecisionEvidence, copy: ForwardedCopy?, keys: PairedKeyStore,
                       audit: (DecisionVerifierAudit) -> Void = DecisionVerifierLog.record) -> DecisionVerification {
        let pairedKey: P256.Signing.PublicKey? = switch keys.read() {
        case .paired(let phone): try? P256.Signing.PublicKey(x963Representation: phone.publicKey)
        case .notPaired, .unreadable, .unpairOutstanding, .notLive: nil
        }
        let verification = verification(of: evidence, copy: copy, pairedKey: pairedKey)
        if case .unverified(let reason) = verification {
            audit(DecisionVerifierAudit(promptID: PromptID(hex: evidence.promptID), reason: reason))
        }
        return verification
    }

    static func verification(of evidence: DecisionEvidence, copy: ForwardedCopy?,
                             pairedKey: P256.Signing.PublicKey?) -> DecisionVerification {
        guard let pairedKey else { return .unverified(.noPairedKey) }
        guard let verdict = ApprovalWire.Verdict(rawValue: evidence.verdict) else { return .unverified(.unknownVerdict) }
        let seconds = evidence.decidedAt.timeIntervalSince1970
        guard seconds.isFinite, seconds >= 0, seconds <= latestDecidedAt else { return .unverified(.decidedAtOutOfRange) }
        guard seconds == seconds.rounded(.towardZero) else { return .unverified(.fractionalDecidedAt) }
        guard evidence.signature.count == ApprovalSigning.signatureByteCount else { return .unverified(.signatureLength) }
        guard evidence.wireVersion == ApprovalWire.wireVersion else { return .unverified(.wrongWireVersion) }
        guard let promptID = PromptID(hex: evidence.promptID) else { return .unverified(.malformedPromptID) }
        guard let copy, copy.promptID == promptID else { return .unverified(.noForwardedCopy) }
        let claimed = Claimed(wireVersion: evidence.wireVersion, promptID: promptID, verdict: verdict, decidedAt: Int(seconds))
        guard let message = message(claimed, shown: copy),
              let signature = try? P256.Signing.ECDSASignature(rawRepresentation: evidence.signature) else {
            return .unverified(.signatureInvalid)
        }
        guard pairedKey.isValidSignature(signature, for: SHA256.hash(data: message)) else {
            return .unverified(signedAnotherForm(claimed, of: copy, signature, pairedKey) ? .shownDigestMismatch : .signatureInvalid)
        }
        return .verified(ApprovalDecision(promptID: promptID, verdict: verdict, wireVersion: evidence.wireVersion, signatureVerified: true))
    }

    struct Claimed {
        let wireVersion: Int
        let promptID: PromptID
        let verdict: ApprovalWire.Verdict
        let decidedAt: Int
    }

    static func message(_ claimed: Claimed, shown copy: ForwardedCopy) -> [UInt8]? {
        let shown = SHA256.hash(data: ApprovalSigning.shownDigestInput(toolName: copy.toolName, inputPreview: copy.inputPreview,
                                                                       projectLabel: copy.projectLabel))
        return ApprovalSigning.decisionMessage(wireVersion: claimed.wireVersion, promptID: claimed.promptID, verdict: claimed.verdict,
                                               decidedAt: claimed.decidedAt, shownDigest: Array(shown))
    }

    static func signedAnotherForm(_ claimed: Claimed, of copy: ForwardedCopy, _ signature: P256.Signing.ECDSASignature,
                                  _ pairedKey: P256.Signing.PublicKey) -> Bool {
        let forms: [(String) -> String] = [{ $0.precomposedStringWithCanonicalMapping }, { $0.decomposedStringWithCanonicalMapping }]
        let stored = ApprovalSigning.shownDigestInput(toolName: copy.toolName, inputPreview: copy.inputPreview,
                                                      projectLabel: copy.projectLabel)
        for form in forms {
            let other = ForwardedCopy(promptID: copy.promptID, toolName: form(copy.toolName), inputPreview: form(copy.inputPreview),
                                      projectLabel: form(copy.projectLabel))
            guard ApprovalSigning.shownDigestInput(toolName: other.toolName, inputPreview: other.inputPreview,
                                                   projectLabel: other.projectLabel) != stored,
                  let message = message(claimed, shown: other) else { continue }
            if pairedKey.isValidSignature(signature, for: SHA256.hash(data: message)) { return true }
        }
        return false
    }
}

/// The decision verifier before and after the extraction of
/// `PairedSignature`: over every input `DecisionVerifierTests` uses and
/// 10,000 seeded evidences (valid ones, each with one field changed, under
/// each reading of the slot), both return the same result and audit the
/// same line, and each reads the slot exactly once per verification.
struct DecisionVerifierDifferentialTests {
    typealias Vectors = DecisionVerifierTests

    /// One reading of the slot, named, over fakes only (never the keychain,
    /// the approvals folder or the preferences).
    struct Slot {
        let name: String
        let keys: PairedKeyStore
        let items: FakeTopicStore
    }

    /// Every reading the slot can give: paired with the phone's key or a
    /// stranger's, never paired, the keychain refusing, a text this build
    /// does not read, an outstanding Unpair, and a stored key no live marker
    /// names.
    static func slots() throws -> [Slot] {
        var slots: [Slot] = []
        let pairedItems = FakeTopicStore()
        slots.append(Slot(name: "paired", keys: try Vectors.slot(pairedItems), items: pairedItems))
        let strangerItems = FakeTopicStore()
        slots.append(Slot(name: "a stranger paired", keys: try Vectors.slot(strangerItems, paired: P256.Signing.PrivateKey()),
                          items: strangerItems))
        let noneItems = FakeTopicStore()
        slots.append(Slot(name: "never paired", keys: try Vectors.slot(noneItems, paired: nil), items: noneItems))
        let refusing = FakeTopicStore()
        refusing.setReadAnswer(.failed(status: -25308))
        slots.append(Slot(name: "the keychain refused",
                          keys: PairedKeyStore(items: refusing, unpairs: UnpairRecord(medium: FakeTopicStore()),
                                               liveMarker: PairingLiveMarker(medium: FakeTopicStore())), items: refusing))
        let foreign = FakeTopicStore("napcat-paired-v1\nkey:04\n")
        slots.append(Slot(name: "a text not this build's",
                          keys: PairedKeyStore(items: foreign, unpairs: UnpairRecord(medium: FakeTopicStore()),
                                               liveMarker: PairingLiveMarker(medium: FakeTopicStore())), items: foreign))
        let outstanding = FakeTopicStore()
        let unpairing = try Vectors.slot(outstanding)
        outstanding.setFailDeletes(true)
        #expect(!unpairing.unpair(), "vacuity: the Unpair stays outstanding")
        slots.append(Slot(name: "an outstanding Unpair", keys: unpairing, items: outstanding))
        let paired: PairedPhone = try #require(PairedPhone(publicKey: Array(Vectors.phone.publicKey.x963Representation),
                                                           pairedAt: Date(timeIntervalSince1970: 1_800_000_000)))
        let unmarked = FakeTopicStore(PairedKeyStore.text(of: paired))
        slots.append(Slot(name: "no live marker",
                          keys: PairedKeyStore(items: unmarked, unpairs: UnpairRecord(medium: FakeTopicStore()),
                                               liveMarker: PairingLiveMarker(medium: FakeTopicStore())), items: unmarked))
        let expected: [PairedPhoneRead] = [.paired(paired), .notPaired, .unreadable, .unreadable, .unpairOutstanding, .notLive]
        let read: [PairedPhoneRead] = [slots[0], slots[2], slots[3], slots[4], slots[5], slots[6]].map { $0.keys.read() }
        #expect(read == expected, "vacuity: each slot reads as named")
        return slots
    }

    /// What both verifiers made of one input over one slot: the result, the
    /// audit lines, and how many times each read the slot.
    struct Outcome: Equatable {
        let result: DecisionVerification
        let lines: [String]
        let reads: Int
    }

    static func after(_ evidence: DecisionEvidence, _ copy: ForwardedCopy?, _ slot: Slot) -> Outcome {
        var lines: [String] = []
        let before = slot.items.readCount
        let result = DecisionVerifier.verify(evidence, copy: copy, keys: slot.keys) { lines.append($0.code) }
        return Outcome(result: result, lines: lines, reads: slot.items.readCount - before)
    }

    static func before(_ evidence: DecisionEvidence, _ copy: ForwardedCopy?, _ slot: Slot) -> Outcome {
        var lines: [String] = []
        let before = slot.items.readCount
        let result = DecisionVerifierBeforeExtraction.verify(evidence, copy: copy, keys: slot.keys) { lines.append($0.code) }
        return Outcome(result: result, lines: lines, reads: slot.items.readCount - before)
    }

    /// The outcome's name for the coverage tally: the reason, or "verified".
    static func label(_ outcome: Outcome) -> String {
        if case .unverified(let reason) = outcome.result { return reason.rawValue }
        return "verified"
    }

    // MARK: - Every input DecisionVerifierTests uses

    /// The inputs of `DecisionVerifierTests`, test by test, rebuilt with its
    /// own helpers: what verifies, each tampered field, the domain
    /// separation rows, the other normalization form and the first-failure
    /// order's steps; and the decision and shown rows of
    /// `ApprovalSigningVectorTests`.
    static func vectors() throws -> [(name: String, evidence: DecisionEvidence, copy: ForwardedCopy?)] {
        var rows: [(name: String, evidence: DecisionEvidence, copy: ForwardedCopy?)] = []
        let base = try Vectors.signed()
        let copy = Vectors.copy
        for verdict in ApprovalWire.Verdict.allCases { rows.append(("verdict \(verdict)", try Vectors.signed(verdict), copy)) }
        let previews = ["{\"file_path\":\"/Users/someone/Cafe\u{301}.md\"}", "{\"file_path\":\"/Users/someone/Caf\u{E9}.md\"}",
                        "a\u{301}\u{323}", "line1\r\nline2", "x\u{2028}y\u{2029}z", "echo \u{1F469}\u{200D}\u{1F4BB}",
                        "git  status\t\u{A0}", "", String(repeating: "x", count: ApprovalGate.maxPreviewBytes)]
        for preview in previews {
            let shown = ForwardedCopy(promptID: Vectors.promptID, toolName: "Read", inputPreview: preview, projectLabel: "Cafe\u{301}")
            rows.append(("preview \(preview.prefix(12))", try Vectors.signed(shown: shown), shown))
        }
        for seconds in [0, 1, Int(DecisionVerifier.latestDecidedAt)] {
            rows.append(("decided at \(seconds)", try Vectors.signed(decidedAt: seconds), copy))
        }
        let digest = SHA256.hash(data: ApprovalSigning.shownDigestInput(toolName: copy.toolName, inputPreview: copy.inputPreview,
                                                                        projectLabel: copy.projectLabel))
        let message = try #require(ApprovalSigning.decisionMessage(wireVersion: 1, promptID: Vectors.promptID, verdict: .allow,
                                                                   decidedAt: Vectors.decidedAt, shownDigest: Array(digest)))
        let overDigest = try Vectors.phone.signature(for: SHA256.hash(data: message)).rawRepresentation
        rows.append(("signed over the digest form", Vectors.evidence(base, signature: overDigest), copy))
        for verdict in ["", "ALLOW", "Allow", "allow ", " allow", "allow\n", "allow\u{301}", "maybe", "allowed", "deny,allow", "deny"] {
            rows.append(("verdict '\(verdict)'", Vectors.evidence(base, verdict: verdict), copy))
        }
        let signed = TimeInterval(Vectors.decidedAt)
        for seconds in [signed + 0.5, signed + 0.001, signed + 0.999, signed - 0.25, -1, -0.5, .infinity, -.infinity, .nan,
                        DecisionVerifier.latestDecidedAt + 2, signed + 1] {
            rows.append(("decided \(seconds)", Vectors.evidence(base, decidedAt: Date(timeIntervalSince1970: seconds)), copy))
        }
        for count in [0, 1, 32, 63, 65, 70, 72, 128] {
            let resized = Data((Array(base.signature) + Array(repeating: 0x30, count: 128)).prefix(count))
            rows.append(("\(count) signature bytes", Vectors.evidence(base, signature: resized), copy))
        }
        let der = try P256.Signing.ECDSASignature(rawRepresentation: base.signature).derRepresentation
        rows.append(("a DER signature", Vectors.evidence(base, signature: der), copy))
        var flipped = Array(base.signature)
        flipped[40] ^= 0x01
        for wrong in [Data(flipped), Data(count: 64), Data(repeating: 0xff, count: 64)] {
            rows.append(("64 wrong bytes", Vectors.evidence(base, signature: wrong), copy))
        }
        for version in [0, 2, -1, Int.max] { rows.append(("v\(version)", Vectors.evidence(base, wireVersion: version), copy)) }
        let hex = Vectors.promptID.hex
        let spellings: [String] = [hex.uppercased(), String(hex.dropLast()), hex + "0", String(repeating: "0", count: 32),
                                   " " + String(hex.dropFirst()), String(hex.dropLast()) + "g", "0x" + String(hex.dropFirst(2)), ""]
        for spelled in spellings { rows.append(("prompt '\(spelled)'", Vectors.evidence(base, promptID: spelled), copy)) }
        let other = ForwardedCopy(promptID: Vectors.otherPromptID, toolName: copy.toolName, inputPreview: copy.inputPreview,
                                  projectLabel: copy.projectLabel)
        rows.append(("another prompt, its copy held", Vectors.evidence(base, promptID: Vectors.otherPromptID.hex), other))
        rows.append(("no copy", base, nil))
        rows.append(("another prompt's copy", base, other))
        let shownOtherwise = [
            ForwardedCopy(promptID: Vectors.promptID, toolName: "Read", inputPreview: copy.inputPreview, projectLabel: copy.projectLabel),
            ForwardedCopy(promptID: Vectors.promptID, toolName: copy.toolName, inputPreview: "{\"command\":\"git status \"}",
                          projectLabel: copy.projectLabel),
            ForwardedCopy(promptID: Vectors.promptID, toolName: copy.toolName, inputPreview: copy.inputPreview, projectLabel: "NapCat2"),
            ForwardedCopy(promptID: Vectors.promptID, toolName: copy.toolName, inputPreview: copy.inputPreview + "\n",
                          projectLabel: copy.projectLabel),
        ]
        for shown in shownOtherwise { rows.append(("shown otherwise", try Vectors.signed(shown: shown), copy)) }
        let held = ForwardedCopy(promptID: Vectors.promptID, toolName: "Bash", inputPreview: "git  status\t\n", projectLabel: "Nap Cat")
        let drawn = ForwardedCopy(promptID: Vectors.promptID, toolName: "Bash", inputPreview: "git\u{B7}\u{B7}status\u{2192}\u{21B5}",
                                  projectLabel: "Nap\u{B7}Cat")
        rows.append(("the drawn form", try Vectors.signed(shown: drawn), held))
        rows.append(("the decoded form", try Vectors.signed(shown: held), held))
        rows.append(("a stranger's signature", try Vectors.signed(by: P256.Signing.PrivateKey()), copy))
        let publicKey = Array(Vectors.phone.publicKey.x963Representation)
        let nonce = [UInt8](repeating: 0x5a, count: ApprovalSigning.pairingNonceByteCount)
        let replyDomain = Array("napcat-reply-v1".utf8) + message.drop { $0 != 0x0a }
        let others: [[UInt8]] = [
            try #require(ApprovalSigning.pairingProofMessage(nonce: nonce, publicKey: publicKey)),
            try #require(ApprovalSigning.pairingConfirmationMessage(wireVersion: 1, publicKey: publicKey)),
            ApprovalSigning.shownDigestInput(toolName: copy.toolName, inputPreview: copy.inputPreview, projectLabel: copy.projectLabel),
            try #require(ApprovalSigning.pairingRecordNameInput(nonce: nonce)), replyDomain, Array(message.drop { $0 != 0x0a }.dropFirst()),
            message,
        ]
        for bytes in others {
            rows.append(("another message signed", Vectors.evidence(base, signature: try Vectors.phone.signature(for: bytes).rawRepresentation),
                         copy))
        }
        let nfd = ForwardedCopy(promptID: Vectors.promptID, toolName: "Read", inputPreview: "{\"file_path\":\"/Users/someone/Cafe\u{301}.md\"}",
                                projectLabel: "Cafe\u{301}")
        let nfc = ForwardedCopy(promptID: Vectors.promptID, toolName: "Read", inputPreview: "{\"file_path\":\"/Users/someone/Caf\u{E9}.md\"}",
                                projectLabel: "Caf\u{E9}")
        rows.append(("NFC signed, NFD held", try Vectors.signed(shown: nfc), nfd))
        rows.append(("NFD signed, NFC held", try Vectors.signed(shown: nfd), nfc))
        let unordered = ForwardedCopy(promptID: Vectors.promptID, toolName: "Bash", inputPreview: "a\u{301}\u{323}", projectLabel: "q")
        let ordered = ForwardedCopy(promptID: Vectors.promptID, toolName: "Bash", inputPreview: "a\u{323}\u{301}", projectLabel: "q")
        rows.append(("marks reordered", try Vectors.signed(shown: ordered), unordered))
        rows.append(("NFC signed by a stranger", try Vectors.signed(shown: nfc, by: P256.Signing.PrivateKey()), nfd))
        rows.append(("NFC signed, verdict changed", Vectors.evidence(try Vectors.signed(shown: nfc), verdict: "deny"), nfd))
        let ascii = ForwardedCopy(promptID: Vectors.promptID, toolName: "Bash", inputPreview: "ls", projectLabel: "p")
        rows.append(("other text, no form", try Vectors.signed(shown: ascii), copy))
        // The signing vectors (`ApprovalSigningVectorTests`): each pinned
        // decision message signed by the phone, with the Mac's copy of the
        // shown row it names (the ASCII row where none does) and that copy
        // in the other form; and each shown row signed and held both ways.
        let shownRows: [ApprovalSigningVectorTests.Shown] = ApprovalSigningVectorTests.shown + [ApprovalSigningVectorTests.maxLengths]
        for row in ApprovalSigningVectorTests.decisions {
            let id = try #require(PromptID(hex: row.promptID))
            let shown = shownRows.first { $0.digest == row.shown } ?? ApprovalSigningVectorTests.row("ascii")
            let held = ForwardedCopy(promptID: id, toolName: shown.toolName, inputPreview: shown.inputPreview,
                                     projectLabel: shown.projectLabel)
            let signature = try Vectors.phone.signature(for: ApprovalSigningVectorTests.bytes(row.message)).rawRepresentation
            let vector = DecisionEvidence(wireVersion: row.wireVersion, promptID: row.promptID, verdict: row.verdict.rawValue,
                                          decidedAt: Date(timeIntervalSince1970: TimeInterval(row.decidedAt)), signature: signature)
            rows.append(("decision vector \(row.name)", vector, held))
            rows.append(("decision vector \(row.name), the other form held", vector, Self.otherForm(of: held)))
        }
        for shown in shownRows {
            let held = ForwardedCopy(promptID: Vectors.promptID, toolName: shown.toolName, inputPreview: shown.inputPreview,
                                     projectLabel: shown.projectLabel)
            rows.append(("shown vector \(shown.name)", try Vectors.signed(shown: held), held))
            rows.append(("shown vector \(shown.name), the other form held", try Vectors.signed(shown: held), Self.otherForm(of: held)))
        }
        // The first-failure order's steps, wrong in every way, then right
        // one field at a time.
        var stepped = Vectors.evidence(base, wireVersion: 2, promptID: hex.uppercased(), verdict: "maybe",
                                       decidedAt: Date(timeIntervalSince1970: signed + 0.5), signature: base.signature.prefix(63))
        var steppedCopy: ForwardedCopy?
        let fixes: [() -> Void] = [
            { stepped = Vectors.evidence(stepped, verdict: base.verdict) },
            { stepped = Vectors.evidence(stepped, decidedAt: base.decidedAt) },
            { stepped = Vectors.evidence(stepped, signature: Data(count: 64)) },
            { stepped = Vectors.evidence(stepped, wireVersion: base.wireVersion) },
            { stepped = Vectors.evidence(stepped, promptID: base.promptID) },
            { steppedCopy = copy },
            { stepped = Vectors.evidence(stepped, signature: base.signature) },
        ]
        rows.append(("order step 0", stepped, steppedCopy))
        for (index, fix) in fixes.enumerated() {
            fix()
            rows.append(("order step \(index + 1)", stepped, steppedCopy))
        }
        return rows
    }

    @Test func everyExistingVectorGivesTheSameResultAndLine() throws {
        let slots = try Self.slots()
        let rows = try Self.vectors()
        #expect(rows.count >= 120, "vacuity: \(rows.count) vectors")
        var seen: Set<String> = []
        for row in rows {
            for slot in slots {
                let after = Self.after(row.evidence, row.copy, slot)
                let before = Self.before(row.evidence, row.copy, slot)
                #expect(after == before, "\(row.name), \(slot.name): after \(after), before \(before)")
                #expect(after.reads == 1, "\(row.name), \(slot.name): the slot is read once per verification")
                seen.insert(Self.label(after))
            }
            // The checks alone, handed a key or none, as the tests hand them.
            for key in [Vectors.phone.publicKey, nil] as [P256.Signing.PublicKey?] {
                #expect(DecisionVerifier.verification(of: row.evidence, copy: row.copy, pairedKey: key)
                        == DecisionVerifierBeforeExtraction.verification(of: row.evidence, copy: row.copy, pairedKey: key), "\(row.name)")
            }
        }
        let every: Set<String> = Set(DecisionUnverifiedReason.allCases.map(\.rawValue) + ["verified"])
        #expect(seen == every, "vacuity: every outcome is reached, missing \(every.subtracting(seen).sorted())")
    }

    // MARK: - 10,000 seeded evidences

    /// A seeded generator (SplitMix64), so every run draws the same inputs.
    struct Seeded: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    /// One signed decision and the copy its signer showed, and the Mac's copy
    /// (another normalization form of the same text, for some).
    struct Base {
        let evidence: DecisionEvidence
        let held: ForwardedCopy
    }

    /// The pool the seeded draws start from: decisions the phone (and, for
    /// some, a stranger) signed over assorted prompts, verdicts and times.
    static func bases(_ generator: inout Seeded) throws -> [Base] {
        // Five texts (so every fourth base meets each of them): each one
        // form throughout, as an honest phone signs it.
        let texts: [(String, String)] = [("{\"command\":\"git status\"}", "NapCat"), ("Caf\u{E9}", "Caf\u{E9}"),
                                         ("Cafe\u{301} a\u{323}\u{301}", "Cafe\u{301}"), ("", "x"),
                                         ("echo \u{1F469}\u{200D}\u{1F4BB}", "proj")]
        var pool: [Base] = []
        for index in 0..<48 {
            let id = try #require(PromptID(high: generator.next() | 1, low: generator.next()))
            let (preview, label) = texts[index % texts.count]
            let shown = ForwardedCopy(promptID: id, toolName: index % 3 == 0 ? "Bash" : "Read", inputPreview: preview, projectLabel: label)
            let verdict: ApprovalWire.Verdict = index % 2 == 0 ? .allow : .deny
            let decidedAt = Int(generator.next() % 4_000_000_000)
            let signer = index % 8 == 7 ? P256.Signing.PrivateKey() : Vectors.phone
            let evidence = try Vectors.signed(verdict, promptID: id, decidedAt: decidedAt, shown: shown, by: signer)
            // Every fourth: the Mac holds the other normalization form.
            let held = index % 4 == 1 ? Self.otherForm(of: shown) : shown
            pool.append(Base(evidence: evidence, held: held))
        }
        return pool
    }

    /// `copy` in the other normalization form, throughout: NFD when that
    /// changes it, NFC otherwise.
    static func otherForm(of copy: ForwardedCopy) -> ForwardedCopy {
        let nfd = ForwardedCopy(promptID: copy.promptID, toolName: copy.toolName,
                                inputPreview: copy.inputPreview.decomposedStringWithCanonicalMapping,
                                projectLabel: copy.projectLabel.decomposedStringWithCanonicalMapping)
        if nfd.inputPreview.unicodeScalars.elementsEqual(copy.inputPreview.unicodeScalars)
            && nfd.projectLabel.unicodeScalars.elementsEqual(copy.projectLabel.unicodeScalars) {
            return ForwardedCopy(promptID: copy.promptID, toolName: copy.toolName,
                                 inputPreview: copy.inputPreview.precomposedStringWithCanonicalMapping,
                                 projectLabel: copy.projectLabel.precomposedStringWithCanonicalMapping)
        }
        return nfd
    }

    /// `base` with at most one field changed, as the draw says.
    static func corrupted(_ base: Base, _ generator: inout Seeded) -> (DecisionEvidence, ForwardedCopy?) {
        let evidence = base.evidence
        let held = base.held
        let pick = Int(generator.next() % 22)
        let seconds = evidence.decidedAt.timeIntervalSince1970
        switch pick {
        case 0, 1, 2, 3: return (evidence, held)
        case 4: return (Vectors.evidence(evidence, wireVersion: [0, 2, -1, Int.max][Int(generator.next() % 4)]), held)
        case 5: return (Vectors.evidence(evidence, promptID: evidence.promptID.uppercased()), held)
        case 6: return (Vectors.evidence(evidence, promptID: String(evidence.promptID.dropLast()) + "g"), held)
        case 7: return (Vectors.evidence(evidence, verdict: evidence.verdict == "allow" ? "deny" : "allow"), held)
        case 8: return (Vectors.evidence(evidence, verdict: ["", "ALLOW", "maybe", "allow "][Int(generator.next() % 4)]), held)
        case 9: return (Vectors.evidence(evidence, decidedAt: Date(timeIntervalSince1970: seconds + 1)), held)
        case 10: return (Vectors.evidence(evidence, decidedAt: Date(timeIntervalSince1970: seconds + 0.5)), held)
        case 11:
            let wild: [TimeInterval] = [-1, .nan, .infinity, DecisionVerifier.latestDecidedAt + 2]
            return (Vectors.evidence(evidence, decidedAt: Date(timeIntervalSince1970: wild[Int(generator.next() % 4)])), held)
        case 12: return (Vectors.evidence(evidence, signature: evidence.signature.prefix(Int(generator.next() % 64))), held)
        case 13: return (Vectors.evidence(evidence, signature: evidence.signature + Data([0x30])), held)
        case 14:
            var bytes = Array(evidence.signature)
            bytes[Int(generator.next() % 64)] ^= UInt8(1 << (generator.next() % 8))
            return (Vectors.evidence(evidence, signature: Data(bytes)), held)
        case 15: return (Vectors.evidence(evidence, signature: Data(count: 64)), held)
        case 16: return (evidence, nil)
        case 17:
            let other = ForwardedCopy(promptID: Vectors.otherPromptID, toolName: held.toolName, inputPreview: held.inputPreview,
                                      projectLabel: held.projectLabel)
            return (evidence, other)
        case 18:
            return (evidence, ForwardedCopy(promptID: held.promptID, toolName: held.toolName, inputPreview: held.inputPreview + " ",
                                            projectLabel: held.projectLabel))
        case 19: return (evidence, Self.otherForm(of: held))
        case 20: return (evidence, ForwardedCopy(promptID: held.promptID, toolName: "Write", inputPreview: held.inputPreview,
                                                 projectLabel: held.projectLabel))
        default: return (Vectors.evidence(evidence, promptID: Vectors.promptID.hex), held)
        }
    }

    @Test func tenThousandSeededEvidencesGiveTheSameResultAndLine() throws {
        var generator = Seeded(state: 0x5EED_0006_D1FF_0001)
        let slots = try Self.slots()
        let pool = try Self.bases(&generator)
        var seen: Set<String> = []
        var perSlot: [String: Int] = [:]
        var differences = 0
        for draw in 0..<10_000 {
            let base = pool[Int(generator.next() % UInt64(pool.count))]
            let (evidence, copy) = Self.corrupted(base, &generator)
            let slot = slots[Int(generator.next() % UInt64(slots.count))]
            let after = Self.after(evidence, copy, slot)
            let before = Self.before(evidence, copy, slot)
            if after != before || after.reads != 1 {
                differences += 1
                if differences <= 5 { Issue.record("draw \(draw), \(slot.name): after \(after), before \(before)") }
            }
            seen.insert(Self.label(after))
            perSlot[slot.name, default: 0] += 1
        }
        #expect(differences == 0, "\(differences) of 10,000 draws differ")
        let every: Set<String> = Set(DecisionUnverifiedReason.allCases.map(\.rawValue) + ["verified"])
        #expect(seen == every, "vacuity: every outcome is drawn, missing \(every.subtracting(seen).sorted())")
        #expect(perSlot.count == slots.count && perSlot.values.allSatisfy { $0 > 500 }, "vacuity: every slot reading is drawn: \(perSlot)")
    }
}
