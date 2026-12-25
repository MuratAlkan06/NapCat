// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

/// What the reply tests share: the paired phone (a software key) and the
/// Mac key it is paired with, signed evidence and clock readings. The
/// phone's side is the suite's own: it assembles the pairing digest's input
/// and the reply message itself, from the documented byte layouts, and
/// calls no builder of the reply wire, so every reply the verifier accepts
/// here cross-checks the wire's bytes.
enum ReplyFixtures {
    /// The paired phone: the decision tests' software key, so a slot those
    /// tests pair holds it.
    static let phone = DecisionVerifierTests.phone
    /// The Mac key the decision tests' slot pairs that phone with.
    static let macKey: [UInt8] = PairingV2Fixture.macKey
    static let slotID = ReplySlotID(high: 0x0123_4567_89ab_cdef, low: 0xfedc_ba98_7654_3210)!
    static let otherSlotID = ReplySlotID(high: 0x8f14_e45f_ceea_167a, low: 0x5a36_dedd_4bea_2543)!
    static let shown: [UInt8] = Array(SHA256.hash(data: Array("the offer as shown".utf8)))
    static let decided = 1_763_942_400
    static let text: [UInt8] = Array("please run the tests again".utf8)

    /// The suite's own assembler: a domain line, then each field as
    /// `<name>:<byte count>`, a line feed, its bytes and a line feed.
    static func assembled(_ domain: String, _ fields: [(String, [UInt8])]) -> [UInt8] {
        var out = Array(domain.utf8) + [0x0a]
        for (name, bytes) in fields {
            out += Array("\(name):\(bytes.count)\n".utf8) + bytes + [0x0a]
        }
        return out
    }

    /// The pairing digest a phone holds: SHA-256 of the suite's own
    /// assembly of the digest input, the phone's key first, then the Mac's.
    static func pairingDigest(phone: [UInt8], mac: [UInt8]) -> [UInt8] {
        Array(SHA256.hash(data: assembled("napcat-pair-keys-v2", [("phoneKey", phone), ("macKey", mac)])))
    }

    /// The reply message, as the suite assembles it.
    static func message(wireVersion: Int, pairing: [UInt8], slot: [UInt8], kind: String, textDigest: [UInt8], decided: Int,
                        shown: [UInt8]) -> [UInt8] {
        assembled("napcat-reply-v1", [("wire", Array(String(wireVersion).utf8)), ("pairing", pairing), ("slot", slot),
                                      ("kind", Array(kind.utf8)), ("text", textDigest), ("decided", Array(String(decided).utf8)),
                                      ("shown", shown)])
    }

    /// The paired-key slot over in-memory fakes (never the keychain): `key`'s
    /// public half paired with `mac`'s, committed as a pairing is; with no
    /// key, a slot that holds no pairing. The verifier reads it once per
    /// verification.
    static func keys(_ key: P256.Signing.PrivateKey? = phone,
                     mac: P256.Signing.PrivateKey = PairingV2Fixture.macPrivateKey) throws -> PairedKeyStore {
        let keys = PairedKeyStore(items: FakeTopicStore(), unpairs: UnpairRecord(medium: FakeTopicStore()),
                                  liveMarker: PairingLiveMarker(medium: FakeTopicStore()))
        guard let key else { return keys }
        let block: MacKeyBlock = PairingV2Fixture.block(of: mac)
        let paired: PairedPhone = try #require(PairedPhone(publicKey: Array(key.publicKey.x963Representation), macKey: block.macKey,
                                                           pairedAt: Date(timeIntervalSince1970: 1_800_000_000)))
        guard keys.commit(paired, block: block, selfTest: PairingV2Fixture.selfTest) else { throw ReplyFixtureError.notPaired }
        return keys
    }

    /// What the phone does for one reply: the fields it signs over the text
    /// it sends, the offer it showed and the pairing it holds (`pairedAs`'s
    /// key with `macKey`).
    static func signed(text: [UInt8] = text, slot: ReplySlotID = slotID, shown: [UInt8] = shown, kind: String = "text",
                       decided: Int = decided, wireVersion: Int = 1, signedText: [UInt8]? = nil, pairedAs: P256.Signing.PrivateKey = phone,
                       macKey: [UInt8] = macKey, by key: P256.Signing.PrivateKey = phone) throws -> ReplyEvidence {
        let pairing = pairingDigest(phone: Array(pairedAs.publicKey.x963Representation), mac: macKey)
        let bytes = message(wireVersion: wireVersion, pairing: pairing, slot: slot.bytes, kind: kind,
                            textDigest: Array(SHA256.hash(data: signedText ?? text)), decided: decided, shown: shown)
        return ReplyEvidence(wireVersion: wireVersion, slot: slot.hex, kind: kind, text: text,
                             decided: Date(timeIntervalSince1970: TimeInterval(decided)), signature: try key.signature(for: bytes).rawRepresentation)
    }

    static func evidence(_ base: ReplyEvidence, wireVersion: Int? = nil, slot: String? = nil, kind: String? = nil, text: [UInt8]? = nil,
                         decided: Date? = nil, signature: Data? = nil) -> ReplyEvidence {
        ReplyEvidence(wireVersion: wireVersion ?? base.wireVersion, slot: slot ?? base.slot, kind: kind ?? base.kind, text: text ?? base.text,
                      decided: decided ?? base.decided, signature: signature ?? base.signature)
    }

    static let open = ReplyOpenSlot(id: slotID, shown: shown)

    /// A reply the verifier accepted, for `slot` (an open slot's ID and
    /// shown digest), through its one door over a fake slot: the one way a
    /// test holds a `VerifiedReply`.
    static func accepted(_ slot: ReplyOpenSlot = open, text: [UInt8] = text) throws -> VerifiedReply {
        let result = ReplyVerifier.verify(try signed(text: text, slot: slot.id, shown: slot.shown), slot: slot, keys: try keys()) { _ in }
        guard case .accepted(let reply) = result else { throw ReplyFixtureError.refused(result) }
        return reply
    }

    enum ReplyFixtureError: Error {
        case refused(ReplyVerification)
        case notPaired
    }

    // MARK: Clocks

    /// One base instant per monotonic clock, taken once.
    static let baseContinuous = ContinuousClock.now
    static let baseSuspending = SuspendingClock.now
    static let baseWall = 1_800_000_000

    /// The three clocks `seconds` after the base: the suspending clock
    /// `slept` seconds behind, the wall clock where it is given (else in
    /// step with the continuous clock).
    static func at(_ seconds: Double, slept: Double = 0, wall: Int? = nil) -> ReplyClockReading {
        ReplyClockReading(wall: wall ?? baseWall + Int(seconds.rounded(.down)),
                          continuous: baseContinuous.advanced(by: .milliseconds(Int64((seconds * 1_000).rounded()))),
                          suspending: baseSuspending.advanced(by: .milliseconds(Int64(((seconds - slept) * 1_000).rounded()))))
    }
}

/// The Mac's reply verifier over SOFTWARE keys and the reply wire itself: a
/// reply counts only when the paired key signed exactly what the Mac
/// rebuilds for an open slot; every other claim is refused with its own
/// closed code, the first failure winning.
struct ReplyVerifierTests {
    typealias Fixtures = ReplyFixtures

    /// The verifier's one door, over a fake slot: every row reaches the
    /// checks through it.
    static func verify(_ evidence: ReplyEvidence, slot: ReplyOpenSlot? = ReplyFixtures.open, keys: PairedKeyStore) -> ReplyVerification {
        ReplyVerifier.verify(evidence, slot: slot, keys: keys) { _ in }
    }

    static func reason(_ result: ReplyVerification) -> ReplyUnverifiedReason? {
        if case .refused(let reason) = result { return reason }
        return nil
    }

    // MARK: - What verifies

    @Test func thePairedPhonesSignatureForAnOpenSlotIsAccepted() throws {
        let result = Self.verify(try Fixtures.signed(), keys: try Fixtures.keys())
        guard case .accepted(let reply) = result else {
            Issue.record("a reply the paired key signed for the open slot must verify: \(result)")
            return
        }
        #expect(reply.slot == Fixtures.slotID && reply.text == Fixtures.text)
        #expect(reply.textDigest == Array(SHA256.hash(data: Fixtures.text)), "the digest is the Mac's own, over the bytes received")
    }

    /// Texts the policy takes, in both normalization forms: the bytes are
    /// signed as composed, so each verifies over its own bytes and the two
    /// digests differ.
    @Test func theTextIsTakenAsItsBytes() throws {
        let nfc = Array("caf\u{E9}".utf8)
        let nfd = Array("cafe\u{301}".utf8)
        let keys = try Fixtures.keys()
        var digests: [[UInt8]] = []
        for text in [nfc, nfd, Array("line one\nline two".utf8), Array("@notes and ? and :x:".utf8)] {
            let result = Self.verify(try Fixtures.signed(text: text), keys: keys)
            guard case .accepted(let reply) = result else {
                Issue.record("\(text): \(result)")
                continue
            }
            #expect(reply.text == text)
            digests.append(reply.textDigest)
        }
        #expect(digests.count == 4 && digests[0] != digests[1], "NFC and NFD hash differently")
        // Signed over the other form's digest: refused.
        #expect(Self.verify(try Fixtures.signed(text: nfc, signedText: nfd), keys: keys) == .refused(.signatureInvalid))
    }

    // MARK: - Every tampered field fails with its own code

    @Test func withoutAPairedKeyNothingVerifies() throws {
        #expect(Self.verify(try Fixtures.signed(), keys: try Fixtures.keys(nil)) == .refused(.noPairedKey))
    }

    @Test func theKindMustBeExactlyTheWires() throws {
        let base = try Fixtures.signed()
        let keys = try Fixtures.keys()
        for kind in ["", "TEXT", "Text", "text ", " text", "text\n", "te\u{301}xt", "chip", "idle"] {
            #expect(Self.verify(Fixtures.evidence(base, kind: kind), keys: keys) == .refused(.unknownKind), "'\(kind)'")
        }
    }

    @Test func theDecisionTimeMustBeAWholeSecondInRange() throws {
        let base = try Fixtures.signed()
        let signed = TimeInterval(Fixtures.decided)
        let keys = try Fixtures.keys()
        for fraction in [0.5, 0.001, 0.999, -0.25] {
            #expect(Self.verify(Fixtures.evidence(base, decided: Date(timeIntervalSince1970: signed + fraction)), keys: keys)
                    == .refused(.fractionalDecided), "+\(fraction)")
        }
        for seconds in [-1, -0.5, .infinity, -.infinity, .nan, ReplyVerifier.latestDecided + 2] {
            #expect(Self.verify(Fixtures.evidence(base, decided: Date(timeIntervalSince1970: seconds)), keys: keys)
                    == .refused(.decidedOutOfRange), "\(seconds)")
        }
        for seconds in [0, 1, Int(ReplyVerifier.latestDecided)] {
            #expect(Self.reason(Self.verify(try Fixtures.signed(decided: seconds), keys: keys)) == nil, "decided \(seconds)")
        }
        // Another whole second: the signature covers it.
        #expect(Self.verify(Fixtures.evidence(base, decided: Date(timeIntervalSince1970: signed + 1)), keys: keys)
                == .refused(.signatureInvalid))
    }

    @Test func theSignatureMustBeExactly64Bytes() throws {
        let base = try Fixtures.signed()
        let keys = try Fixtures.keys()
        for count in [0, 1, 32, 63, 65, 72, 128] {
            let resized = Data((Array(base.signature) + Array(repeating: 0x30, count: 128)).prefix(count))
            #expect(Self.verify(Fixtures.evidence(base, signature: resized), keys: keys) == .refused(.signatureLength),
                    "\(count) bytes")
        }
        let der = try P256.Signing.ECDSASignature(rawRepresentation: base.signature).derRepresentation
        #expect(Self.verify(Fixtures.evidence(base, signature: der), keys: keys) == .refused(.signatureLength))
        var flipped = Array(base.signature)
        flipped[40] ^= 0x01
        for wrong in [Data(flipped), Data(count: 64), Data(repeating: 0xff, count: 64)] {
            #expect(Self.verify(Fixtures.evidence(base, signature: wrong), keys: keys) == .refused(.signatureInvalid))
        }
    }

    @Test func theWireVersionMustBeTheWires() throws {
        let base = try Fixtures.signed()
        let keys = try Fixtures.keys()
        for version in [0, 2, -1, Int.max] {
            #expect(Self.verify(Fixtures.evidence(base, wireVersion: version), keys: keys) == .refused(.wrongWireVersion))
        }
    }

    @Test func theSlotHasOneSpelling() throws {
        let base = try Fixtures.signed()
        let keys = try Fixtures.keys()
        let hex = Fixtures.slotID.hex
        let uppercased: String = hex.uppercased()
        let short: String = String(hex.dropLast())
        let long: String = hex + "0"
        let zeros: String = String(repeating: "0", count: 32)
        let padded: String = " " + String(hex.dropFirst())
        let misdigit: String = String(hex.dropLast()) + "g"
        let prefixed: String = "0x" + String(hex.dropFirst(2))
        for spelled in [uppercased, short, long, zeros, padded, misdigit, prefixed, "", hex + "-reply"] {
            #expect(Self.verify(Fixtures.evidence(base, slot: spelled), keys: keys) == .refused(.malformedSlot), "'\(spelled)'")
        }
        #expect(ReplySlotID(hex: hex) == Fixtures.slotID && Fixtures.slotID.hex == "0123456789abcdeffedcba9876543210")
        #expect(Fixtures.slotID.bytes == [0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef, 0xfe, 0xdc, 0xba, 0x98, 0x76, 0x54, 0x32, 0x10])
        #expect(ReplySlotID(high: 0, low: 0) == nil && ReplySlotID(high: 0, low: 1)?.hex == String(repeating: "0", count: 31) + "1")
    }

    /// No open slot with that ID: none at all, or another one.
    @Test func theMacMustHoldThatSlotOpen() throws {
        let base = try Fixtures.signed()
        let keys = try Fixtures.keys()
        #expect(Self.verify(base, slot: nil, keys: keys) == .refused(.noOpenSlot))
        let another = ReplyOpenSlot(id: Fixtures.otherSlotID, shown: Fixtures.shown)
        #expect(Self.verify(base, slot: another, keys: keys) == .refused(.noOpenSlot))
        // Signed for the other slot, with that slot open: the signature binds it.
        let other = try Fixtures.signed(slot: Fixtures.otherSlotID)
        #expect(Self.reason(Self.verify(other, slot: another, keys: keys)) == nil, "vacuity: the other slot's reply verifies")
        #expect(Self.verify(Fixtures.evidence(other, slot: Fixtures.slotID.hex), keys: keys) == .refused(.signatureInvalid))
    }

    /// A text the policy refuses is refused, with a good signature or not,
    /// and never repaired.
    @Test func aTextThePolicyRefusesIsRefused() throws {
        let keys = try Fixtures.keys()
        for text in ["", " ", "\n", "/clear", "  /clear", "!touch x", "#x", "&x", "a\tb", "a\rb", "\u{1B}[2J", "a\u{7F}"].map({ Array($0.utf8) })
            + [[0xff, 0xfe], [0xc0, 0xaf], [0x61, 0x80]] {
            let signed = try Fixtures.signed(text: text)
            #expect(Self.verify(signed, keys: keys) == .refused(.textRefused), "\(text)")
            #expect(Self.verify(Fixtures.evidence(signed, signature: Data(count: 64)), keys: keys) == .refused(.textRefused),
                    "\(text): before the signature")
        }
    }

    /// The Mac rebuilds every signed field itself: the text's digest from the
    /// bytes it received, the slot's shown digest from its own slot, the
    /// pairing digest from both keys of the slot's pairing. Each changed
    /// field, and another key, fails the signature.
    @Test func everyFieldTheMacRebuildsIsCovered() throws {
        let paired = try Fixtures.keys()
        #expect(Self.reason(Self.verify(try Fixtures.signed(), keys: paired)) == nil, "vacuity: it verifies")
        let otherText = Array("please run the tests twice".utf8)
        let otherShown = Array(SHA256.hash(data: Array("another offer".utf8)))
        let stranger = P256.Signing.PrivateKey()
        let otherMacKey = P256.Signing.PrivateKey()
        let otherMac: [UInt8] = Array(otherMacKey.publicKey.x963Representation)
        let cases: [(String, ReplyEvidence, ReplyOpenSlot?, PairedKeyStore)] = [
            ("the text received differs", Fixtures.evidence(try Fixtures.signed(), text: otherText), Fixtures.open, paired),
            ("the phone saw another offer", try Fixtures.signed(shown: otherShown), Fixtures.open, paired),
            ("the Mac's slot showed another offer", try Fixtures.signed(), ReplyOpenSlot(id: Fixtures.slotID, shown: otherShown), paired),
            ("signed under another pairing", try Fixtures.signed(pairedAs: stranger), Fixtures.open, paired),
            ("the same phone key, another Mac key", try Fixtures.signed(), Fixtures.open, try Fixtures.keys(mac: otherMacKey)),
            ("signed under the same phone key with another Mac key", try Fixtures.signed(macKey: otherMac), Fixtures.open, paired),
            ("signed by a stranger", try Fixtures.signed(by: stranger), Fixtures.open, paired),
            ("the phone's signature, a stranger paired", try Fixtures.signed(), Fixtures.open, try Fixtures.keys(stranger)),
            ("another kind signed", Fixtures.evidence(try Fixtures.signed(kind: "chip"), kind: "text"), Fixtures.open, paired),
            ("another wire version signed", Fixtures.evidence(try Fixtures.signed(wireVersion: 2), wireVersion: 1), Fixtures.open, paired),
        ]
        for (name, evidence, slot, key) in cases {
            #expect(Self.verify(evidence, slot: slot, keys: key) == .refused(.signatureInvalid), "\(name)")
        }
    }

    /// A signature the paired key made over any other message — a decision
    /// above all — never verifies as a reply.
    @Test func nothingElseThePhoneSignsIsAReply() throws {
        let base = try Fixtures.signed()
        let keys = try Fixtures.keys()
        let digest = SHA256.hash(data: ApprovalSigning.shownDigestInput(toolName: "Bash", inputPreview: "ls", projectLabel: "p"))
        let promptID = try #require(PromptID(hex: Fixtures.slotID.hex))
        let decision = try #require(ApprovalSigning.decisionMessage(wireVersion: 1, promptID: promptID, verdict: .allow,
                                                                    decidedAt: Fixtures.decided, shownDigest: Array(digest)))
        let publicKey = Array(Fixtures.phone.publicKey.x963Representation)
        let nonce = [UInt8](repeating: 0x5a, count: ApprovalSigning.pairingNonceByteCount)
        let reply: [UInt8] = Fixtures.message(wireVersion: 1, pairing: Fixtures.pairingDigest(phone: publicKey, mac: Fixtures.macKey),
                                              slot: Fixtures.slotID.bytes, kind: "text", textDigest: Array(SHA256.hash(data: Fixtures.text)),
                                              decided: Fixtures.decided, shown: Fixtures.shown)
        let others: [(String, [UInt8])] = [
            ("a decision", decision),
            ("the pairing proof", try #require(ApprovalSigning.pairingProofMessage(nonce: nonce, publicKey: publicKey))),
            ("the reply's lines under another domain", Array("napcat-decision-v1".utf8) + reply.drop { $0 != 0x0a }),
            ("the reply without its domain line", Array(reply.drop { $0 != 0x0a }.dropFirst())),
            ("the text alone", Fixtures.text),
        ]
        for (name, message) in others {
            let signature = try Fixtures.phone.signature(for: message).rawRepresentation
            #expect(Self.verify(Fixtures.evidence(base, signature: signature), keys: keys) == .refused(.signatureInvalid),
                    "\(name)")
        }
        #expect(Self.reason(Self.verify(Fixtures.evidence(base, signature: try Fixtures.phone.signature(for: reply).rawRepresentation),
                                        keys: keys)) == nil, "vacuity: the reply message itself verifies")
    }

    // MARK: - Order: the first failure wins

    /// A claim wrong in every way at once, made right one field at a time:
    /// each step reports the next check in the fixed order, the slot and the
    /// text before the signature.
    @Test func theFirstFailureWins() throws {
        let good = try Fixtures.signed()
        var evidence = Fixtures.evidence(good, wireVersion: 2, slot: Fixtures.slotID.hex.uppercased(), kind: "chip",
                                         text: Array("/clear".utf8), decided: Date(timeIntervalSince1970: TimeInterval(Fixtures.decided) + 0.5),
                                         signature: good.signature.prefix(63))
        var keys: PairedKeyStore = try Fixtures.keys(nil)
        var slot: ReplyOpenSlot?
        var seen: [ReplyUnverifiedReason] = []
        let fixes: [() throws -> Void] = [
            { keys = try Fixtures.keys() },
            { evidence = Fixtures.evidence(evidence, kind: good.kind) },
            { evidence = Fixtures.evidence(evidence, decided: good.decided) },
            { evidence = Fixtures.evidence(evidence, signature: Data(count: 64)) },
            { evidence = Fixtures.evidence(evidence, wireVersion: good.wireVersion) },
            { evidence = Fixtures.evidence(evidence, slot: good.slot) },
            { slot = Fixtures.open },
            { evidence = Fixtures.evidence(evidence, text: good.text) },
            { evidence = Fixtures.evidence(evidence, signature: good.signature) },
        ]
        for fix in fixes {
            if let reason = Self.reason(Self.verify(evidence, slot: slot, keys: keys)) { seen.append(reason) }
            try fix()
        }
        #expect(seen == [.noPairedKey, .unknownKind, .fractionalDecided, .signatureLength, .wrongWireVersion, .malformedSlot, .noOpenSlot,
                         .textRefused, .signatureInvalid])
        #expect(Self.reason(Self.verify(evidence, slot: slot, keys: keys)) == nil, "all fixed")
    }

    // MARK: - The audit (closed vocabulary)

    @Test func theReasonsAreAClosedVocabulary() {
        #expect(ReplyUnverifiedReason.allCases.map(\.rawValue)
            == ["noPairedKey", "unknownKind", "decidedOutOfRange", "fractionalDecided", "signatureLength", "wrongWireVersion",
                "malformedSlot", "noOpenSlot", "textRefused", "signatureInvalid"])
        for reason in ReplyUnverifiedReason.allCases {
            #expect(ReplyVerifierAudit(slot: nil, reason: reason).code == "reply.unverified." + reason.rawValue)
            #expect(ReplyVerifierAudit(slot: ReplyFixtures.slotID, reason: reason).code
                    == "slot=0123456789abcdeffedcba9876543210 reply.unverified." + reason.rawValue)
        }
    }

    /// A refusal is audited once, by its code: nothing of the text, the key
    /// or the signature reaches the line; an accepted reply audits nothing.
    @Test func aRefusalIsAuditedOnlyByItsCode() throws {
        let keys = try DecisionVerifierTests.slot(paired: Fixtures.phone)
        let secret = Array("SECRET-REPLY please".utf8)
        // Signed over another offer: a real signature the Mac refuses.
        let refused = try Fixtures.signed(text: secret, shown: Array(SHA256.hash(data: Array("another offer".utf8))))
        var lines: [String] = []
        #expect(ReplyVerifier.verify(refused, slot: Fixtures.open, keys: keys) { lines.append($0.code) }
                == .refused(.signatureInvalid))
        #expect(ReplyVerifier.verify(Fixtures.evidence(refused, slot: "NOT-A-SLOT"), slot: Fixtures.open, keys: keys) { lines.append($0.code) }
                == .refused(.malformedSlot))
        #expect(lines == ["slot=\(Fixtures.slotID.hex) reply.unverified.signatureInvalid", "reply.unverified.malformedSlot"])
        let signature = refused.signature.map { String(format: "%02x", $0) }.joined()
        for line in lines {
            for leak in ["SECRET", String(signature.prefix(16)), "NOT-A-SLOT"] where line.contains(leak) {
                Issue.record("'\(leak)' reached the audit line \(line)")
            }
        }
        lines.removeAll()
        let result = ReplyVerifier.verify(try Fixtures.signed(text: secret), slot: Fixtures.open, keys: keys) {
            lines.append($0.code)
        }
        guard case .accepted(let reply) = result else {
            Issue.record("vacuity: the signed reply verifies through the slot: \(result)")
            return
        }
        #expect(reply.text == secret && lines.isEmpty)
    }

    // MARK: - The paired key is read at each verification

    /// The verifier reads the slot once per verification, through the
    /// paired-key check, and keeps nothing: an Unpair between two
    /// verifications makes the second refuse; a new pairing's key is the only
    /// one the next verification trusts.
    @Test func anUnpairBetweenTwoVerificationsMakesTheSecondRefuse() throws {
        let items = FakeTopicStore()
        let unpairs = UnpairRecord(medium: FakeTopicStore())
        let marker = PairingLiveMarker(medium: FakeTopicStore())
        let keys = try DecisionVerifierTests.slot(items, unpairs: unpairs, marker: marker, paired: Fixtures.phone)
        let evidence = try Fixtures.signed()
        var lines: [String] = []
        let reads = items.readCount
        #expect(Self.reason(ReplyVerifier.verify(evidence, slot: Fixtures.open, keys: keys) { lines.append($0.code) }) == nil)
        #expect(items.readCount == reads + 1, "the slot is read at the verification")
        #expect(keys.unpair())
        let unpaired = items.readCount
        #expect(ReplyVerifier.verify(evidence, slot: Fixtures.open, keys: keys) { lines.append($0.code) }
                == .refused(.noPairedKey))
        #expect(items.readCount == unpaired + 1, "and read again at the next one")
        #expect(lines == ["slot=\(Fixtures.slotID.hex) reply.unverified.noPairedKey"])
        let newPhone = P256.Signing.PrivateKey()
        let repaired = try DecisionVerifierTests.slot(items, unpairs: unpairs, marker: marker, paired: newPhone)
        #expect(ReplyVerifier.verify(evidence, slot: Fixtures.open, keys: repaired) { _ in } == .refused(.signatureInvalid))
        let newReply = try Fixtures.signed(pairedAs: newPhone, by: newPhone)
        #expect(Self.reason(ReplyVerifier.verify(newReply, slot: Fixtures.open, keys: keys) { _ in }) == nil,
                "every handle on the slot reads the slot")
    }

    /// No pairing, a keychain that refuses, a text this build does not read,
    /// an outstanding Unpair or a key no live marker names: no key, so
    /// nothing verifies, and the code says so first.
    @Test func aSlotWithNoLivePairingVerifiesNothing() throws {
        let differential = try DecisionVerifierDifferentialTests.slots()
        let evidence = try Fixtures.signed()
        for slot in differential.dropFirst(2) {
            #expect(ReplyVerifier.verify(evidence, slot: Fixtures.open, keys: slot.keys) { _ in } == .refused(.noPairedKey),
                    "\(slot.name)")
        }
        #expect(Self.reason(ReplyVerifier.verify(evidence, slot: Fixtures.open, keys: differential[0].keys) { _ in })
                == nil, "vacuity: the paired slot verifies")
    }

    // MARK: - Locks: one VerifiedReply site, the slot's readers, the reply wire's names at the verifier's lines

    typealias Sources = ApprovalChannelStructureTests.Sources
    typealias RecordPath = ApprovalRecordPathStructureTests

    static let verifierFile = "ReplyVerifier.swift"
    /// AMENDED (#379, deliberate): the reply link host joins, so the reply
    /// path's bans read it too.
    static let replyFiles = [verifierFile, "ReplySlots.swift", "ReplyClock.swift", RecordPath.signatureFile, hostFile]
    static let hostFile = "ReplyLinkHost.swift"
    /// #379: the link host is the seam's: of the bans it is exempt from the
    /// seam's own word alone, which it names at these lines and no other.
    static let hostSeamSites: [String: Int] = [
        "import NapCatSeam": 1, "let connection: SeamConnection": 1, "private let peerReader: (Int32) -> SeamPeer?": 1,
        "private var listener: SeamListener?": 1,
        "peerReader: @escaping (Int32) -> SeamPeer? = SeamSocket.peer(of:), limits: Limits = .standard) {": 2,
        "listener = SeamListener(socketPath: socketPath, queue: queue, peerReader: { [weak self] in self?.screened($0) })": 1,
        "private func screened(_ descriptor: Int32) -> SeamPeer? {": 1, "private func accept(_ connection: SeamConnection) {": 1,
        "private func writable(_ id: ReplyLinkID) -> SeamConnection? {": 1,
    ]

    /// The verifier's four lines that name the reply wire, as written: the
    /// kind read, the version check, the text rule and the message.
    static let kindRead: String = "guard let kind = ReplyWire.ReplyKind.read(evidence.kind) else { return .refused(.unknownKind) }"
    static let versionCheck: String = "guard evidence.wireVersion == ReplyWire.wireVersion else { return .refused(.wrongWireVersion) }"
    static let textRule: String = "guard ReplyTextPolicy.replyRefusal(evidence.text) == nil else { return .refused(.textRefused) }"
    static let messageBuilt: String = "guard let message = ReplySigning.replyMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing, "
        + "slot: id.bytes, kind: kind,"

    /// The reply verifier, whole, from the brace before it: every check in
    /// its order, the slot handed to the paired-key check on one line, the
    /// pairing digest taken from both keys of that one reading, the kind
    /// switched with no default, the message built from the Mac's own
    /// values, the signature checked by it, and the one construction right
    /// after.
    static let verifierWhole: String = [
        "} enum ReplyVerifier {",
        "static let latestDecided: TimeInterval = 9_007_199_254_740_992", "static let signatureByteCount = 64",
        "static func verify(_ evidence: ReplyEvidence, slot: ReplyOpenSlot?, keys: PairedKeyStore,",
        "audit: (ReplyVerifierAudit) -> Void) -> ReplyVerification {",
        "let paired = PairedSignature.paired(keys)",
        "let result = checks(of: evidence, slot: slot, paired: paired)",
        "if case .refused(let reason) = result {",
        "audit(ReplyVerifierAudit(slot: ReplySlotID(hex: evidence.slot), reason: reason))", "}",
        "return result", "}",
        // AMENDED (#379, deliberate): the checks are private; `verify` is
        // their one caller.
        "private static func checks(of evidence: ReplyEvidence, slot: ReplyOpenSlot?, paired: PairedSignature.Paired?) -> ReplyVerification {",
        "guard let paired,",
        "let pairingInput = PairingV2.pairingDigestInput(phoneKey: paired.phone.publicKey, macKey: paired.phone.macKey) else {",
        "return .refused(.noPairedKey)", "}",
        "let pairing = Array(SHA256.hash(data: pairingInput))",
        kindRead,
        "switch kind {", "case .text: break", "}",
        "let seconds = evidence.decided.timeIntervalSince1970",
        "guard seconds.isFinite, seconds >= 0, seconds <= latestDecided else { return .refused(.decidedOutOfRange) }",
        "guard seconds == seconds.rounded(.towardZero) else { return .refused(.fractionalDecided) }",
        "guard evidence.signature.count == signatureByteCount else { return .refused(.signatureLength) }",
        versionCheck,
        "guard let id = ReplySlotID(hex: evidence.slot) else { return .refused(.malformedSlot) }",
        "guard let slot, slot.id == id else { return .refused(.noOpenSlot) }",
        textRule,
        "let textDigest = Array(SHA256.hash(data: evidence.text))",
        messageBuilt,
        "textDigest: textDigest, decided: Int(seconds), shown: slot.shown),",
        "let signature = try? P256.Signing.ECDSASignature(rawRepresentation: evidence.signature) else {",
        "return .refused(.signatureInvalid)", "}",
        "guard PairedSignature.isValid(signature, over: message, by: paired.key) else {",
        "return .refused(.signatureInvalid)", "}",
        "return .accepted(VerifiedReply(slot: id, text: evidence.text, textDigest: textDigest))", "}", "}",
    ].joined(separator: " ")
    /// The verified reply's type, whole: three constants and one
    /// initializer no other file can call.
    static let verifiedWhole: String = [
        "} struct VerifiedReply: Equatable, Sendable {", "let slot: ReplySlotID", "let text: [UInt8]", "let textDigest: [UInt8]",
        "fileprivate init(slot: ReplySlotID, text: [UInt8], textDigest: [UInt8]) {",
        "self.slot = slot", "self.text = text", "self.textDigest = textDigest", "}", "}",
    ].joined(separator: " ")
    static let pins: [DecisionSinkStructureTests.WholePin] = [
        (verifierFile, #"\benum\s+ReplyVerifier\b"#, verifierWhole), (verifierFile, #"\bstruct\s+VerifiedReply\b"#, verifiedWhole),
    ]
    static let construction: String = "return .accepted(VerifiedReply(slot: id, text: evidence.text, textDigest: textDigest))"

    /// The paired-key check's callers, by name, in the four targets: the
    /// decision verifier's three lines and the reply verifier's three, and
    /// its own declaration. No other file reads the paired key. AMENDED
    /// (#379, deliberate): the reply verifier's checks are private.
    static let signatureSites: [String: [String: Int]] = [
        RecordPath.verifierFile: [RecordPath.slotRead: 1, "guard PairedSignature.isValid(signature, over: message, by: pairedKey) else {": 1,
                                  "if PairedSignature.isValid(signature, over: message, by: pairedKey) { return true }": 1],
        verifierFile: ["let paired = PairedSignature.paired(keys)": 1,
                       "private static func checks(of evidence: ReplyEvidence, slot: ReplyOpenSlot?, paired: PairedSignature.Paired?) -> ReplyVerification {": 1,
                       "guard PairedSignature.isValid(signature, over: message, by: paired.key) else {": 1],
        RecordPath.signatureFile: ["enum PairedSignature {": 1],
    ]

    /// A set of reply-wire rules handed to the verifier, and the signed
    /// fields such a set builds a message from: the verifier reads the wire
    /// itself, so no source of the four targets names either, as a whole
    /// word.
    static let handedRuleTypes = ["ReplyWireTerms", "ReplySignedFields"]

    static func handedRuleFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (name, uncut) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(uncut) {
                for type in handedRuleTypes where RecordPath.hits(#"\b"# + type + #"\b"#, in: copy) {
                    failures.append("'\(type)' in \(name) — the reply verifier reads the reply wire itself; no source hands it rules")
                }
            }
        }
        return RecordPath.unique(failures)
    }

    /// The reply wire's names, as whole words.
    static let wireNames = #"\b(?:ReplyWire|ReplySigning|ReplyTextPolicy)\b"#
    /// The wire's own target, as `uncutPathSources` names its files: exempt
    /// by its path.
    static let wireTarget = "Sources/NapCatWire/"

    /// AMENDED (#365, deliberate): one rule per name, for the reply records'
    /// file. Each name is held at its own sites, as often as written.
    static let recordFile = "CloudKitReplyRecords.swift"
    /// The record file's one line naming the text rules: the reply text's
    /// byte bound, read before anything is hashed.
    static let textBound: String = "text.count <= ReplyTextPolicy.maxByteCount else { return .malformed(.malformedText) }"
    /// AMENDED (#371, deliberate): the signing file and the offer's context
    /// gate name the wire too, each at its own lines.
    static let signerFile = "MacSigner.swift"
    static let gateFile = "ReplyOfferContext.swift"
    /// The signer's offer and status messages, one line each: the only app
    /// lines that name either builder.
    static let offerMessageLine: String =
        "return ReplySigning.offerMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing.digest, slot: terms.slot.bytes,"
    static let statusMessageLine: String =
        "return ReplySigning.statusMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing.digest, slot: terms.slot.bytes,"
    /// The shown input: the gate's, taken over the values it built, and the
    /// signed offer's check of that digest against the record's bytes.
    static let gateShownInputLine: String =
        "guard let input = ReplySigning.offerShownInput(label: kept, context: end.bytes, contextState: end.state) else { return nil }"
    static let signerShownInputLine: String =
        "guard let input = ReplySigning.offerShownInput(label: shown.label, context: shown.context, contextState: shown.contextState),"
    /// The gate's three lines naming the text rules: the context rule over
    /// the whole tail, the drawn context's rule at each halving, and once
    /// more on the end; and the signed offer's byte cap.
    static let gateWholeTailLine: String = "guard !tail.isEmpty, tail.count <= maxTailByteCount, ReplyTextPolicy.contextRefusal(tail) == nil,"
    static let gateHalvingLine: String = "if ReplyTextPolicy.shownContextRefusal(Array(tail[starts[middle]...])) == nil {"
    static let gateEndAgainLine: String =
        "let end = longestShownEnd(of: tail), ReplyTextPolicy.shownContextRefusal(end) == nil else { return ([], .suppressed) }"
    static let signerContextCapLine: String =
        "&& context.count <= ReplyTextPolicy.maxShownContextByteCount && (contextState != .suppressed || context.isEmpty)"
    /// The reply messages: on the verifier's message line alone; (#371) the
    /// offer's and the status's on the signer's two lines, the shown input
    /// on the gate's line and the signed offer's check.
    static let signingSites: [String: [String: Int]] = [
        verifierFile: [messageBuilt: 1],
        signerFile: [offerMessageLine: 1, statusMessageLine: 1, signerShownInputLine: 1],
        gateFile: [gateShownInputLine: 1],
    ]
    /// The link helper's relay, by path, and its one line naming the text
    /// rules: a reply's text judged on its decoded bytes before it is handed
    /// on.
    static let linkRelayPath = "Sources/NapCatLink/LinkRelay.swift"
    static let linkTextRule: String = "guard ReplyTextPolicy.replyRefusal(text.bytes) == nil else { return end(.reply(.text)) }"
    /// The text rules: on the verifier's text line and the record file's
    /// byte bound alone; (#371) the gate's three lines and the signed
    /// offer's byte cap. AMENDED (the reply link's helper, deliberate): and
    /// the helper's one line, in its relay alone.
    static let textPolicySites: [String: [String: Int]] = [
        verifierFile: [textRule: 1], recordFile: [textBound: 1],
        gateFile: [gateWholeTailLine: 1, gateHalvingLine: 1, gateEndAgainLine: 1],
        signerFile: [signerContextCapLine: 1],
        linkRelayPath: [linkTextRule: 1],
    ]
    /// The wire's records and tokens: on the verifier's three lines; in the
    /// record file, the signing file and the gate's file, by member
    /// (`wireMemberFiles`).
    // AMENDED (#388, deliberate): and on the live reply database's check's
    // four lines in the container's file, a name's reading and the zone (was:
    // the verifier's three lines alone). AMENDED (#388, deliberate): and on
    // the status desk's one line, the wire's code for the table's (was: none).
    static let wireSites: [String: [String: Int]] = [verifierFile: [kindRead: 1, versionCheck: 1, messageBuilt: 1],
                                                     "CloudKitMessageSender.swift": replyCheckWireLines,
                                                     "ReplyStatusDesk.swift": [deskCodeLine: 1]]
    static let deskCodeLine = "static func wireCode(_ code: ReplyStatusCode) -> ReplyWire.StatusCode {"
    static let replyCheckWireLines: [String: Int] = [
        "guard isInApprovalsZone(id), case .reply? = ReplyWire.readName(id.recordName) else { return false }": 1,
        "switch ReplyWire.readName(id.recordName) {": 1, "switch ReplyWire.readName(record.recordID.recordName) {": 1,
        "id.zoneID.zoneName == ReplyWire.zoneName && id.zoneID.ownerName == CKCurrentUserDefaultName": 1,
    ]
    /// What the record file may name of `ReplyWire`, each as
    /// `ReplyWire.<member>`, and nothing else of it: the record types, the
    /// zone, the version, the field tables and their encrypted lists, the
    /// reply's kinds, the names and the stop's name. AMENDED (#371,
    /// deliberate): the offer's kinds, the context's states and the status
    /// codes left with the plain field structs; the signed values hold them.
    static let recordFileWireMembers: Set<String> = [
        "RecordType", "zoneName", "wireVersion", "OfferField", "ReplyField", "StatusField",
        "encryptedOfferFields", "encryptedReplyFields", "encryptedStatusFields",
        "ReplyKind", "name", "readName", "remoteStopName",
    ]
    /// #371: what the signing file may name of `ReplyWire` (the version its
    /// messages name, the kinds, codes and states its values hold, the
    /// offer's life rule) and what the gate may (the context's states).
    static let wireMemberFiles: [String: Set<String>] = [
        recordFile: recordFileWireMembers,
        signerFile: ["wireVersion", "OfferKind", "StatusCode", "ContextState", "isOfferLifetimeValid"],
        gateFile: ["ContextState"],
    ]
    /// The offer's and the status's message builders: named by no app source
    /// but (#371) the signer's one line each.
    static let unsignedBuilders = #"\b(?:offerMessage|statusMessage)\b"#
    static let unsignedBuilderSites: [String: [String: Int]] = [signerFile: [offerMessageLine: 1, statusMessageLine: 1]]

    /// Each `ReplyWire` in `copy` with the member it names (empty: none).
    static func wireMembers(in copy: String) -> [String] {
        RecordPath.matches(#"\bReplyWire\b(?:\s*\.\s*\w+)?"#, in: copy).map { match in
            match.split(separator: ".", maxSplits: 1).dropFirst().first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        }
    }

    /// In every Mac target but the wire's own, one rule per name:
    /// `ReplySigning` on the verifier's message line alone; `ReplyTextPolicy`
    /// on the verifier's text line and the record file's byte bound alone;
    /// `ReplyWire` on the verifier's three lines and, in the record file, as
    /// a member on its list alone; the offer's and the status's builders
    /// nowhere. AMENDED (#371, deliberate): and in the signing file and the
    /// gate's file, each name on its pinned lines and `ReplyWire` by listed
    /// member; the offer's and the status's builders on the signer's one
    /// line each. AMENDED (the reply link's helper, deliberate): and in the
    /// helper's relay, `ReplyTextPolicy` on its one line.
    static func wireNameFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (name, uncut) in sources where !name.hasPrefix(wireTarget) {
            for copy in LidGuardStructureTests.constructorScanCopies(uncut) {
                failures += RecordPath.siteFailures(#"\bReplySigning\b"#, in: copy, file: name, allowed: signingSites[name] ?? [:],
                                                    rule: "the app names the reply messages on the reply verifier's message line alone")
                failures += RecordPath.siteFailures(#"\bReplyTextPolicy\b"#, in: copy, file: name, allowed: textPolicySites[name] ?? [:],
                                                    rule: "the reply text rules are named on the verifier's text line, the record file's bound and the link relay's line alone")
                failures += RecordPath.siteFailures(unsignedBuilders, in: copy, file: name, allowed: unsignedBuilderSites[name] ?? [:],
                                                    rule: "the app names the offer's and the status's message on the signer's one line each alone")
                guard let listed = wireMemberFiles[name] else {
                    failures += RecordPath.siteFailures(#"\bReplyWire\b"#, in: copy, file: name, allowed: wireSites[name] ?? [:],
                                                        rule: "the app names the reply wire on the verifier's, the live reply check's and the status desk's pinned lines and, by member, in its listed files alone")
                    continue
                }
                let members: [String] = wireMembers(in: copy)
                for member in Set(members).subtracting(listed).sorted() {
                    failures.append("'ReplyWire\(member.isEmpty ? "" : "." + member)' in \(name) — this file names the reply wire's listed members alone")
                }
                for member in listed.subtracting(members).sorted() {
                    failures.append("'ReplyWire.\(member)' is listed but unused in \(name) — the list stays exact")
                }
            }
        }
        for file in [verifierFile, recordFile, signerFile, gateFile, linkRelayPath] where !sources.contains(where: { $0.name == file }) {
            failures.append("\(file) is not where the reply wire's sites are — the rules would be vacuous")
        }
        return RecordPath.unique(failures)
    }

    /// The reply verifier's name, as a whole word: in the four targets it
    /// stands on its own declaration and on the link host's one call of
    /// `verify` alone, so no other source calls it.
    static let verifierName = #"\bReplyVerifier\b"#
    static let verifierDeclared: [String: Int] = ["enum ReplyVerifier {": 1]
    /// AMENDED (#379, deliberate): the link host's one call of `verify`, on
    /// its verifier's own queue.
    static let hostVerifyCall: [String: Int] = ["let result = ReplyVerifier.verify(evidence, slot: slot, keys: keys) { lines.append($0) }": 1]

    /// `sources`: `ApprovalRecordPathStructureTests.uncutPathSources()`.
    static func verifierNameFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (name, uncut) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(uncut) {
                failures += RecordPath.siteFailures(verifierName, in: copy, file: name,
                                                    allowed: name == verifierFile ? verifierDeclared : name == hostFile ? hostVerifyCall : [:],
                                                    rule: "no source but the link host calls the reply verifier, once: its name stands there and on its declaration alone")
            }
        }
        return RecordPath.unique(failures)
    }

    /// `sources`: `ApprovalRecordPathStructureTests.uncutPathSources()`
    /// (Sources/NapCat by file name, the other three targets by path).
    static func lockFailures(_ sources: Sources) -> [String] {
        guard RecordPath.text(verifierFile, in: sources).contains("enum ReplyVerifier {") else {
            return ["'enum ReplyVerifier {' not found in \(verifierFile) — the reply verifier's locks would be vacuous"]
        }
        var failures: [String] = DecisionSinkStructureTests.wholeFailures(sources, pins)
        for (name, uncut) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(uncut) {
                failures += RecordPath.siteFailures(RecordPath.constructionPattern("VerifiedReply"), in: copy, file: name,
                                                    allowed: name == verifierFile ? [construction: 1] : [:],
                                                    rule: "a verified reply is built by the reply verifier alone, once, after its signature check")
                failures += RecordPath.siteFailures(RecordPath.indirectConstructionPattern("VerifiedReply"), in: copy, file: name, allowed: [:],
                                                    rule: "no file reaches the verified reply's initializer unnamed")
                failures += RecordPath.siteFailures(#"\bPairedSignature\b"#, in: copy, file: name, allowed: signatureSites[name] ?? [:],
                                                    rule: "the paired key is read through the paired-key check by the two verifiers alone")
                if name == verifierFile && RecordPath.hits(RecordPath.implicitInit, in: copy) {
                    failures.append("an implicit `.init` in \(verifierFile) — every construction there names its type")
                }
            }
        }
        failures += verifierNameFailures(sources) + handedRuleFailures(sources) + wireNameFailures(sources)
        for file in replyFiles {
            let code = LidGuardStructureTests.codeOnly(RecordPath.text(file, in: sources))
            if code.isEmpty { failures.append("\(file) is not read — the reply path's bans would be vacuous") }
            for token in RecordPath.verifierBannedTokens + ["ApprovalDecision", "signatureVerified"] where code.contains(token) {
                if file == hostFile && token == "Seam" { continue }
                failures.append("'\(token)' in \(file) — the reply path answers no approval and holds a software public key only")
            }
            if file == hostFile {
                failures += RecordPath.siteFailures("Seam", in: code, file: file, allowed: hostSeamSites,
                                                    rule: "the link host names the seam at its listener's, its connections' and its peer reader's lines alone")
            }
            if RecordPath.hits(#"\bCK[A-Z]\w*"#, in: code) {
                failures.append("a CloudKit identifier in \(file) — the reply path reads no record")
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func oneSiteBuildsAVerifiedReplyAndTheTwoVerifiersAloneReadThePairedKey() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.lockFailures(sources).isEmpty, "\(Self.lockFailures(sources))")
        let verifier = Self.verifierFile
        let built: String = "        " + Self.construction + "\n"
        let checked: String = "        guard PairedSignature.isValid(signature, over: message, by: paired.key) else {\n"
            + "            return .refused(.signatureInvalid)\n        }\n"
        let textCheck: String = "        " + Self.textRule + "\n"
        let slotCheck: String = "        guard let slot, slot.id == id else { return .refused(.noOpenSlot) }\n"
        let head: String = "enum ReplyVerifier {\n"
        let kindArm: String = "        case .text: break\n"
        let digest: String = "        let pairing = Array(SHA256.hash(data: pairingInput))\n"
        for anchor in [built, checked, textCheck, slotCheck, head, kindArm, digest] {
            #expect(RecordPath.text(verifier, in: sources).contains(anchor), "vacuity: '\(anchor.prefix(50))' is in \(verifier)")
        }
        let mutants: [(String, Sources)] = [
            ("the table builds a reply", Self.mutate(sources, "ReplySlots.swift") {
                $0 + "\nenum ZZ { static let zz = VerifiedReply(slot: ReplySlotID(high: 1, low: 1)!, text: [], textDigest: []) }" }),
            ("the app builds one", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nlet zz = VerifiedReply.init(slot: s, text: t, textDigest: d)" }),
            ("an unapplied initializer", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nlet zz = VerifiedReply.init" }),
            ("an alias of the type", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\ntypealias ZZ = VerifiedReply" }),
            ("an extension of the type", Self.mutate(sources, "ReplySlots.swift") { $0 + "\nextension VerifiedReply { static let zz = 1 }" }),
            ("a second construction in the verifier", Self.mutate(sources, verifier) {
                $0.replacingOccurrences(of: built, with: "        _ = VerifiedReply(slot: id, text: [], textDigest: [])\n" + built) }),
            ("built before the signature check", Self.mutate(sources, verifier) {
                $0.replacingOccurrences(of: checked + built, with: built + checked) }),
            ("the signature checked before the slot", Self.mutate(sources, verifier) {
                $0.replacingOccurrences(of: slotCheck, with: "").replacingOccurrences(of: checked, with: checked + slotCheck) }),
            ("the signature checked before the text", Self.mutate(sources, verifier) {
                $0.replacingOccurrences(of: textCheck, with: "").replacingOccurrences(of: checked, with: checked + textCheck) }),
            ("the initializer opened", Self.mutate(sources, verifier) {
                $0.replacingOccurrences(of: "    fileprivate init(slot: ReplySlotID, text: [UInt8], textDigest: [UInt8]) {",
                                        with: "    init(slot: ReplySlotID, text: [UInt8], textDigest: [UInt8]) {") }),
            ("a member added to the verifier", Self.mutate(sources, verifier) {
                $0.replacingOccurrences(of: head, with: head + "    static func zz(_ e: ReplyEvidence) -> VerifiedReply? { nil }\n") }),
            ("a default arm in the kind switch", Self.mutate(sources, verifier) {
                $0.replacingOccurrences(of: kindArm, with: kindArm + "        default: break\n") }),
            ("a digest that cannot be taken read as an empty one", Self.mutate(sources, verifier) {
                $0.replacingOccurrences(of: digest, with: "        let pairing = [UInt8]()\n") }),
            ("the terms built in the app", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet zz = ReplyWireTerms(wireVersion: 1, kinds: [], textRefused: { _ in false }, pairing: { _ in [] }, message: { _ in nil })" }),
            ("the table reads the paired key", Self.mutate(sources, "ReplySlots.swift") {
                $0 + "\nenum ZZ { static func zz(_ k: PairedKeyStore) -> Bool { PairedSignature.paired(k) != nil } }" }),
            ("an alias of the paired-key check", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\ntypealias ZZ = PairedSignature" }),
            ("the reply path names the enclave", Self.mutate(sources, "ReplyClock.swift") {
                $0 + "\nlet zz = try? SecureEnclave.P256.Signing.PrivateKey()" }),
            ("the reply path reads a record", Self.mutate(sources, "ReplySlots.swift") { $0 + "\nfunc zz(r: CKRecord) {}" }),
            ("the reply path reaches the intake", Self.mutate(sources, verifier) { $0 + "\nfunc zz(i: ApprovalIntake) {}" }),
            ("the link host reaches the intake", Self.mutate(sources, Self.hostFile) { $0 + "\nfunc zz(i: ApprovalIntake) {}" }),
            ("the link host names the seam off its lines", Self.mutate(sources, Self.hostFile) { $0 + "\nlet zz: SeamClient.Type? = nil" }),
            ("the link host reads a record", Self.mutate(sources, Self.hostFile) { $0 + "\nfunc zz(r: CKRecord) {}" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.lockFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        // Over-match controls: the type named as a case's payload or a
        // parameter, names that only contain the pinned ones, and a
        // whole-line comment naming them.
        #expect(Self.lockFailures(Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nfunc zz(_ r: VerifiedReply?, _ all: [VerifiedReply]) {}\nlet verifiedReplyCount = 0, pairedSignatures = 1"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never VerifiedReply(…), never PairedSignature.paired")
        }).isEmpty)
    }

    /// The verifier reads the reply wire itself: no source names a set of
    /// rules handed to it. The app names the wire's types at their own
    /// sites, one rule per name (#365): the reply messages on the verifier's
    /// message line, the text rules on its text line and the record file's
    /// byte bound, the wire on the verifier's three lines and, in the record
    /// file, by listed member; the offer's and the status's builders nowhere.
    @Test func theAppNamesTheReplyWireAtItsPinnedSitesAlone() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.handedRuleFailures(sources).isEmpty, "\(Self.handedRuleFailures(sources))")
        #expect(Self.wireNameFailures(sources).isEmpty, "\(Self.wireNameFailures(sources))")
        // Vacuity: the wire's files and the channel's are read by path, and
        // the wire's own files name the types; the verifier and the record
        // file hold each pinned line, and the record file names the wire.
        let wireFiles: Sources = sources.filter { $0.name.hasPrefix(Self.wireTarget) }
        #expect(wireFiles.contains { RecordPath.hits(Self.wireNames, in: $0.text) }, "vacuity: the wire's files are read, by path")
        #expect(sources.contains { $0.name == ApprovalChannelStructureTests.serverPath }, "vacuity: the channel's files are read, by path")
        let verifier: String = RecordPath.text(Self.verifierFile, in: sources)
        let pinned: [[String: [String: Int]]] = [Self.signingSites, Self.textPolicySites, Self.wireSites]
        for sites in pinned {
            for (file, lines) in sites {
                for line in lines.keys {
                    #expect(RecordPath.text(file, in: sources).contains(line), "vacuity: '\(line.prefix(50))' is in \(file)")
                }
            }
        }
        let recordFile: String = RecordPath.text(Self.recordFile, in: sources)
        #expect(Set(Self.wireMembers(in: recordFile)) == Self.recordFileWireMembers, "vacuity: the record file names each listed member")
        let messageLine: String = "        " + Self.messageBuilt
        #expect(verifier.contains(messageLine), "vacuity: the message line is in \(Self.verifierFile)")
        let handed: [(String, Sources)] = [
            ("the terms built in the app", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet zz = ReplyWireTerms(wireVersion: 1, kinds: [], textRefused: { _ in false }, pairing: { _ in [] }, message: { _ in nil })" }),
            ("the signed fields declared again", Self.mutate(sources, "ReplySlots.swift") { $0 + "\nstruct ReplySignedFields {}" }),
            ("the terms named in a channel source", Self.mutate(sources, ApprovalChannelStructureTests.serverPath) {
                $0 + "\nlet zz: ReplyWireTerms? = nil" }),
        ]
        for (name, mutant) in handed {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.handedRuleFailures(mutant).isEmpty, "canary '\(name)' must fail the rule")
        }
        let named: [(String, Sources)] = [
            ("the reply message named in the table", Self.mutate(sources, "ReplySlots.swift") {
                $0 + "\nenum ZZ { static let zz = ReplySigning.replyMessage }" }),
            ("the offer message named in the signer", Self.mutate(sources, "MacSigner.swift") {
                $0 + "\nenum ZZ { static let zz = ReplySigning.offerMessage }" }),
            ("the text rule named in the app", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nlet zz = ReplyTextPolicy.replyRefusal([])" }),
            ("the wire version named in a channel source", Self.mutate(sources, ApprovalChannelStructureTests.serverPath) {
                $0 + "\nlet zz = ReplyWire.wireVersion" }),
            ("a second reply message in the verifier", Self.mutate(sources, Self.verifierFile) {
                $0.replacingOccurrences(of: messageLine, with: "        _ = ReplySigning.replyMessage(wireVersion: 1, pairing: [], slot: [], "
                                        + "kind: .text, textDigest: [], decided: 0, shown: [])\n" + messageLine) }),
            ("the version check naming the wire twice", Self.mutate(sources, Self.verifierFile) {
                $0.replacingOccurrences(of: Self.versionCheck, with: Self.versionCheck.replacingOccurrences(
                    of: "evidence.wireVersion ==", with: "evidence.wireVersion == ReplyWire.wireVersion, evidence.wireVersion ==")) }),
        ]
        for (name, mutant) in named {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.wireNameFailures(mutant).isEmpty, "canary '\(name)' must fail the rule")
        }
        // #365: one rule per name, in the record file and around it.
        let record = Self.recordFile
        let boundLine: String = "              " + Self.textBound + "\n"
        #expect(recordFile.contains(boundLine), "vacuity: the byte bound's line is in \(record)")
        let perName: [(String, Sources)] = [
            ("a wire member off the record file's list", Self.mutate(sources, record) {
                $0 + "\nenum ZZ { static let zz = ReplyWire.isOfferLifetimeValid(minted: 0, expires: 1) }" }),
            ("a name suffix spelled from the wire in the record file", Self.mutate(sources, record) {
                $0 + "\nenum ZZ { static let zz = ReplyWire.replyNameSuffix }" }),
            ("the wire itself aliased in the record file", Self.mutate(sources, record) { $0 + "\ntypealias ZZ = ReplyWire" }),
            ("the wire's metatype in the record file", Self.mutate(sources, record) { $0 + "\nlet zz = ReplyWire.self" }),
            ("a listed member left unused", Self.mutate(sources, record) {
                $0.replacingOccurrences(of: "ReplyWire.remoteStopName", with: "\"remote-stop\"") }),
            ("the reply messages named in the record file", Self.mutate(sources, record) {
                $0 + "\nenum ZZ { static let zz = ReplySigning.replyDomain }" }),
            ("a second text-rule line in the record file", Self.mutate(sources, record) {
                $0 + "\nenum ZZ { static let zz = ReplyTextPolicy.maxShownContextByteCount }" }),
            ("the text rule run in the record file", Self.mutate(sources, record) {
                $0.replacingOccurrences(of: boundLine, with: boundLine
                    + "        guard ReplyTextPolicy.replyRefusal(Array(text)) == nil else { return .malformed(.malformedText) }\n") }),
            ("the byte bound changed", Self.mutate(sources, record) {
                $0.replacingOccurrences(of: "<= ReplyTextPolicy.maxByteCount else", with: "<= ReplyTextPolicy.maxByteCount + 1 else") }),
            ("the record file's bound in another file", Self.mutate(sources, "ReplySlots.swift") { $0 + "\n" + Self.textBound }),
            ("the wire member list used in another file", Self.mutate(sources, "ReplySlots.swift") {
                $0 + "\nenum ZZ { static let zz = ReplyWire.zoneName }" }),
            ("a file of the record file's name in the channel's target",
             sources + [(name: "Sources/NapCatChannel/" + record, text: "enum ZZ { static let zz = ReplyWire.zoneName }\n")]),
            ("the offer message named in the app", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nfunc offerMessage() {}" }),
            ("the status message named in the record file", Self.mutate(sources, record) { $0 + "\nlet statusMessage = 0" }),
            ("the offer message reached as a member in the record file", Self.mutate(sources, record) {
                $0 + "\nlet zz: Any = (\\Box.offerMessage)" }),
            ("the status message named in a seam source", Self.mutate(sources, "Sources/NapCatSeam/SeamSocket.swift") {
                $0 + "\nlet zz = \"x\".statusMessage" }),
            // #388: the live reply check's lines in the container's file.
            ("a further wire name in the container's file", Self.mutate(sources, "CloudKitMessageSender.swift") {
                $0 + "\nenum ZZ { static let zz = ReplyWire.remoteStopName }" }),
            ("the live reply check reading a name otherwise", Self.mutate(sources, "CloudKitMessageSender.swift") {
                $0.replacingOccurrences(of: "case .reply? = ReplyWire.readName(id.recordName) else", with: "ReplyWire.readName(id.recordName) != nil else") }),
            ("a wire code read from a text in the status desk", Self.mutate(sources, "ReplyStatusDesk.swift") {
                $0 + "\nenum ZZ { static let zz = ReplyWire.StatusCode.read(\"withdrawn\") }" }),
            // #371: the signing file and the gate's file, each at its lines.
            ("a second offer message in the signer", Self.mutate(sources, Self.signerFile) {
                $0 + "\nenum ZZ { static let zz = ReplySigning.offerMessage }" }),
            ("the status message named in the gate", Self.mutate(sources, Self.gateFile) { $0 + "\nlet zz = 0.statusMessage" }),
            ("the reply message named in the signer", Self.mutate(sources, Self.signerFile) {
                $0 + "\nenum ZZ { static let zz = ReplySigning.replyMessage }" }),
            ("a drawn-context cap named in the gate", Self.mutate(sources, Self.gateFile) {
                $0 + "\nenum ZZ { static let zz = ReplyTextPolicy.maxShownContextScalarCount }" }),
            ("the line breaks named in the gate", Self.mutate(sources, Self.gateFile) {
                $0 + "\nenum ZZ { static let zz = ReplyTextPolicy.shownContextLineBreaks }" }),
            ("the reply rule run in the gate", Self.mutate(sources, Self.gateFile) {
                $0 + "\nenum ZZ { static let zz = ReplyTextPolicy.replyRefusal([]) }" }),
            ("a wire member off the gate's list", Self.mutate(sources, Self.gateFile) { $0 + "\nenum ZZ { static let zz = ReplyWire.zoneName }" }),
            ("a wire member off the signer's list", Self.mutate(sources, Self.signerFile) {
                $0 + "\nenum ZZ { static let zz = ReplyWire.isSlot([]) }" }),
            ("a listed member left unused in the signer", Self.mutate(sources, Self.signerFile) {
                $0.replacingOccurrences(of: "ReplyWire.isOfferLifetimeValid(", with: "isLifeValid(") }),
            ("the gate's whole-tail rule moved off its line", Self.mutate(sources, Self.gateFile) {
                $0.replacingOccurrences(of: "ReplyTextPolicy.contextRefusal(tail) == nil,", with: "true,") + "\nlet zz = ReplyTextPolicy.contextRefusal" }),
            // The link helper's relay: its one line, there alone.
            ("a second text-rule line in the link's relay", Self.mutate(sources, Self.linkRelayPath) {
                $0 + "\nenum ZZ { static let zz = ReplyTextPolicy.replyRefusal([]) }" }),
            ("the link's text rule gone", Self.mutate(sources, Self.linkRelayPath) { $0.replacingOccurrences(of: Self.linkTextRule, with: "") }),
            ("the link's text rule run on other bytes", Self.mutate(sources, Self.linkRelayPath) {
                $0.replacingOccurrences(of: "replyRefusal(text.bytes)", with: "replyRefusal(line)") }),
            ("the text rule run in the link's shell", Self.mutate(sources, "Sources/NapCatLink/LinkShell.swift") {
                $0 + "\nenum ZZ { static func zz() { " + Self.linkTextRule + " } }" }),
            ("the wire's records named in the link's relay", Self.mutate(sources, Self.linkRelayPath) {
                $0 + "\nenum ZZ { static let zz = ReplyWire.zoneName }" }),
        ]
        for (name, mutant) in perName {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.wireNameFailures(mutant).isEmpty, "canary '\(name)' must fail the rule")
        }
        // Over-match controls: identifiers that only contain a name, and a
        // whole-line comment naming them all.
        let controls: Sources = Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nlet zzReplyWire = 0, replySigningCount = 1, ReplyTextPolicyRows = 2, ReplyWireTermsCount = 3, replySignedFieldsNote = 4"
                + "\nlet offerMessages = 5, statusMessageCount = 6, zzofferMessage = 7"
                + LidGuardStructureTests.wholeLineCommentsRemoved(
                    "\n/// ReplySigning.replyMessage, ReplyWire.wireVersion, ReplyTextPolicy, ReplyWireTerms, ReplySignedFields"
                    + "\n/// never offerMessage, never statusMessage")
        }
        #expect(controls.map { $0.text } != sources.map { $0.text }, "the controls applied")
        #expect(Self.handedRuleFailures(controls).isEmpty, "over-match: \(Self.handedRuleFailures(controls))")
        #expect(Self.wireNameFailures(controls).isEmpty, "over-match: \(Self.wireNameFailures(controls))")
        // … and in the record file: a listed member named again, an
        // identifier that only contains a name, and a whole-line comment.
        let recordControls: Sources = Self.mutate(sources, record) {
            $0 + "\nenum ZZ { static let zz = ReplyWire.zoneName, zzReplyWireMembers = 0, replyTextPolicyNote = 1 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never ReplySigning, never ReplyWire.isSlot, never ReplyTextPolicy.decoded")
        }
        #expect(recordControls.map { $0.text } != sources.map { $0.text }, "the record file's controls applied")
        #expect(Self.wireNameFailures(recordControls).isEmpty, "over-match: \(Self.wireNameFailures(recordControls))")
    }

    /// The link host alone calls the reply verifier, once: its name stands
    /// on its own declaration and on that call alone in the four targets,
    /// so another call, a reference to its checks and an alias each fail.
    /// The verifier's file holds no implicit `.init`: every construction
    /// there names its type.
    @Test func theLinkHostAloneCallsTheReplyVerifierWhoseFileNamesEveryConstruction() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.verifierNameFailures(sources).isEmpty, "\(Self.verifierNameFailures(sources))")
        let verifier: String = RecordPath.text(Self.verifierFile, in: sources)
        #expect(verifier.contains("enum ReplyVerifier {\n"), "vacuity: the declaration is in \(Self.verifierFile)")
        let callers: [(String, Sources)] = [
            ("the app calls the verifier", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nenum ZZ { static func zz(_ e: ReplyEvidence, _ k: PairedKeyStore) -> ReplyVerification { "
                    + "ReplyVerifier.verify(e, slot: nil, keys: k) { _ in } } }" }),
            ("a call held in a closure", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nenum ZZ { static func zz(_ e: ReplyEvidence, _ s: ReplyOpenSlot?) -> Bool {\n"
                    + "    let call = { ReplyVerifier.verify(e, slot: s, keys: $0, audit: { _ in }) }\n    return zy(call)\n} }" }),
            ("the table names the checks", Self.mutate(sources, "ReplySlots.swift") { $0 + "\nenum ZZ { static let zz = ReplyVerifier.checks }" }),
            ("an alias of the verifier", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\ntypealias ZZ = ReplyVerifier" }),
            ("a second mention in its own file", Self.mutate(sources, Self.verifierFile) {
                $0 + "\nenum ZZ { static let zz = ReplyVerifier.signatureByteCount }" }),
            ("the verifier named in a seam source", Self.mutate(sources, "Sources/NapCatSeam/SeamSocket.swift") {
                $0 + "\nlet zz = \"x\".ReplyVerifier" }),
            ("a second call in the link host", Self.mutate(sources, Self.hostFile) {
                $0 + "\nenum ZZ { static func zz(_ e: ReplyEvidence, _ k: PairedKeyStore) -> ReplyVerification { "
                    + "ReplyVerifier.verify(e, slot: nil, keys: k) { _ in } } }" }),
        ]
        for (name, mutant) in callers {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.verifierNameFailures(mutant).isEmpty && !Self.lockFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        // An implicit `.init` in the verifier's file, inside a type: what
        // it builds is not in the text.
        let implicit: Sources = Self.mutate(sources, Self.verifierFile) {
            $0 + "\nenum ZZSecond {\n    static func make(_ id: ReplySlotID, _ bytes: [UInt8]) -> VerifiedReply {\n"
                + "        let made: VerifiedReply = .init(slot: id, text: bytes, textDigest: [])\n        return made\n    }\n}\n"
        }
        #expect(implicit.map { $0.text } != sources.map { $0.text }, "canary 'an implicit .init in the verifier's file' did not apply")
        #expect(Self.lockFailures(implicit).contains { $0.contains("an implicit `.init`") }, "an implicit .init in the verifier's file must fail")
        // Over-match controls: names that only contain the verifier's, a
        // construction that names its type, and a whole-line comment.
        let controls: Sources = Self.mutate(Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nlet replyVerifierCount = 0, zzReplyVerifier = 1, ReplyVerifierRows = 2"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never ReplyVerifier.verify, never typealias ZZ = ReplyVerifier")
        }, Self.verifierFile) { $0 + "\nenum ZZ { static let zz = Int.init(0), zy = [Int](repeating: 0, count: 1) }" }
        #expect(controls.map { $0.text } != sources.map { $0.text }, "the controls applied")
        #expect(Self.verifierNameFailures(controls).isEmpty && Self.lockFailures(controls).isEmpty, "over-match: \(Self.lockFailures(controls))")
    }

    /// The reply path's own types: named in the four targets by the three
    /// reply files, and outside them on today's lines alone, each as often
    /// as written (the link host's; the record file's reading of the
    /// evidence and its redaction; the latest wall time where a record or a
    /// signed value holds a time).
    static let replyTypeNames: String =
        #"\b(?:ReplyVerifier|ReplySlotTable|ReplyOpenSlot|ReplyEvidence|ReplySlotEvent|ReplyClock|VerifiedReply|ReplyCommit)\b"#
    static let replyHomes: [String] = [verifierFile, "ReplySlots.swift", "ReplyClock.swift"]
    static let replyTypeSites: [String: [String: Int]] = [
        // AMENDED (#379, deliberate): the link host's lines, one by one: its
        // one table, its clock's default, the evidence's two doors, the
        // events it applies, and its one call of the verifier.
        hostFile: [
            // AMENDED (#388, deliberate): the table reads the switch (was: the latch).
            "private lazy var table: ReplySlotTable = ReplySlotTable(repliesOn: { [weak self] in self?.isOn == true }, lifetime: lifetime)": 2,
            "now: @escaping () -> ReplyClockReading = ReplyClock.now,": 1, "func receive(_ evidence: ReplyEvidence) {": 1,
            "private func hand(_ evidence: ReplyEvidence) {": 1,
            "private func answered(_ event: ReplySlotEvent, on id: ReplyLinkID, at reading: ReplyClockReading) {": 1,
            "private func apply(_ event: ReplySlotEvent, at reading: ReplyClockReading, heard code: ReplyFrames.TripCode? = nil) -> ReplySlotStep {": 1,
            "let result = ReplyVerifier.verify(evidence, slot: slot, keys: keys) { lines.append($0) }": 1,
        ],
        recordFile: [
            "case evidence(ReplyEvidence)": 1,
            "return .evidence(ReplyEvidence(wireVersion: wireVersion, slot: ApprovalSigning.lowercaseHex(slot), kind: kind.token,": 1,
            "extension ReplyEvidence: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {": 1,
            #"var description: String { "ReplyEvidence" }"#: 1,
            "seconds >= 0 && seconds <= ReplyClock.latestWall": 1,
            "return seconds.isFinite && seconds >= 0 && seconds <= TimeInterval(ReplyClock.latestWall)": 1,
        ],
        signerFile: [
            "&& ReplyWire.isOfferLifetimeValid(minted: minted, expires: expires) && expires <= ReplyClock.latestWall": 1,
            "&& time <= ReplyClock.latestWall": 1,
        ],
        // AMENDED (the Replies switch, deliberate): the line that builds the
        // host reads the table's own cap as the lifetime.
        // AMENDED (#388, deliberate): and the three lines that hand the
        // names' store, the status desk and the offer flow the clock (was:
        // the host's line alone).
        // AMENDED (#395, deliberate): and the line that hands it to the reply
        // rounds, whose own file names none of these types (was: those four).
        ReplyLinkHostStructureTests.switchFile: [ReplyLinkHostStructureTests.construction: 1, RepliesStructureTests.namesLine: 1,
                                                 RepliesStructureTests.deskLine: 1, RepliesStructureTests.roundsLine: 1,
                                                 RepliesStructureTests.flowClockLine: 1],
        // AMENDED (#388, deliberate): and the offer flow's two lines that
        // read the table's own mint spacing (was: none).
        ReplyOfferFlowStructureTests.file: [
            "if let minted = mints[link], let rest = rest(of: ReplySlotTable.mintSpacing, since: minted) {": 1,
            "mints = mints.filter { rest(of: ReplySlotTable.mintSpacing, since: $0.value) != nil }": 1,
        ],
    ]

    /// `sources`: `ApprovalRecordPathStructureTests.uncutPathSources()`
    /// (Sources/NapCat by file name, the other three targets by path, so a
    /// reply file's name in another target is no home).
    static func replyTypeNameFailures(_ sources: Sources) -> [String] {
        var failures: [String] = []
        for (name, uncut) in sources where !replyHomes.contains(name) {
            for copy in LidGuardStructureTests.constructorScanCopies(uncut) {
                failures += RecordPath.siteFailures(replyTypeNames, in: copy, file: name, allowed: replyTypeSites[name] ?? [:],
                                                    rule: "the reply path's types are named by its three files, and elsewhere on today's lines alone")
            }
        }
        for file in replyHomes + replyTypeSites.keys.sorted() where !sources.contains(where: { $0.name == file }) {
            failures.append("\(file) is not where the reply path's types are — the rule would be vacuous")
        }
        return RecordPath.unique(failures)
    }

    /// Outside the reply path's own files its types are named on today's
    /// lines alone: the link host's, which build the one table and call the
    /// verifier once; the record file's reading of the evidence and its
    /// redaction; the latest wall time in the record file and the signer;
    /// the table's own cap on the line that builds the host; and its mint
    /// spacing on the offer flow's two.
    @Test func theReplyPathsTypesAreNamedInItsOwnFilesAndOnTodaysLinesAlone() throws {
        let sources = try RecordPath.uncutPathSources()
        #expect(Self.replyTypeNameFailures(sources).isEmpty, "\(Self.replyTypeNameFailures(sources))")
        for (file, lines) in Self.replyTypeSites {
            for line in lines.keys {
                #expect(RecordPath.text(file, in: sources).contains(line), "vacuity: '\(line.prefix(50))' is in \(file)")
            }
        }
        let recordClock: String = "        seconds >= 0 && seconds <= ReplyClock.latestWall\n"
        #expect(RecordPath.text(Self.recordFile, in: sources).contains(recordClock), "vacuity: the record file's clock line is where its canary plants")
        let mutants: [(String, Sources)] = [
            ("the app builds a table", Self.mutate(sources, "ConnectivitySimulator.swift") {
                $0 + "\nenum ZZTable {\n    static func run(_ link: ReplyLinkBinding, _ shown: [UInt8]) -> ReplyMint {\n"
                    + "        var table = ReplySlotTable(repliesOn: { true }, lifetime: { 600 })\n"
                    + "        return table.mint(on: link, sessionID: \"\", shown: shown, now: ReplyClock.now()).0\n    }\n}\n" }),
            ("the app verifies under a key of its own", Self.mutate(sources, "ConnectivitySimulator.swift") {
                $0 + "\nenum ZZOwnKey {\n    static func run(_ e: ReplyEvidence, _ id: ReplySlotID, _ k: PairedKeyStore) -> ReplyVerification {\n"
                    + "        ReplyVerifier.verify(e, slot: .init(id: id, shown: []), keys: k) { _ in }\n    }\n}\n" }),
            ("an open slot built in the app", Self.mutate(sources, "MenuStateModel.swift") {
                $0 + "\nenum ZZ { static func zz(_ s: ReplySlotID) -> Any { ReplyOpenSlot(id: s, shown: []) } }" }),
            ("a verified reply taken as a parameter", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\nfunc zz(_ r: VerifiedReply?) {}" }),
            ("a commit's payload named in the app", Self.mutate(sources, "NapCatApp.swift") { $0 + "\nlet zz: [ReplyCommit] = []" }),
            ("an event named in a seam source", Self.mutate(sources, "Sources/NapCatSeam/SeamSocket.swift") { $0 + "\nlet zz: ReplySlotEvent? = nil" }),
            ("a reply file's name in the wire's target",
             sources + [(name: "Sources/NapCatWire/ReplySlots.swift", text: "enum ZZ { static let zz: ReplySlotTable? = nil }\n")]),
            ("a third evidence line in the record file", Self.mutate(sources, Self.recordFile) {
                $0 + "\nenum ZZ { static let zz: ReplyEvidence? = nil }" }),
            ("the clock read in the signer", Self.mutate(sources, Self.signerFile) { $0 + "\nenum ZZ { static let zz = ReplyClock.now() }" }),
            ("a listed clock line changed", Self.mutate(sources, Self.recordFile) {
                $0.replacingOccurrences(of: recordClock, with: "        seconds >= 0 && seconds <= ReplyClock.latestWall + 1\n") }),
            ("the link host builds an open slot", Self.mutate(sources, Self.hostFile) {
                $0 + "\nenum ZZ { static func zz(_ s: ReplySlotID) -> Any { ReplyOpenSlot(id: s, shown: []) } }" }),
            ("a third evidence line in the link host", Self.mutate(sources, Self.hostFile) { $0 + "\nenum ZZ { static let zz: ReplyEvidence? = nil }" }),
            ("the Replies switch builds a table", Self.mutate(sources, ReplyLinkHostStructureTests.switchFile) {
                $0 + "\nenum ZZ { static let zz = ReplySlotTable(repliesOn: { true }, lifetime: { 600 }) }" }),
            ("the link host reads the clock itself", Self.mutate(sources, Self.hostFile) { $0 + "\nenum ZZ { static let zz = ReplyClock.now() }" }),
            ("a reply kept by the rounds", Self.mutate(sources, ReplyLinkHostStructureTests.roundsFile) {
                $0 + "\nenum ZZ { static let zz: [ReplyEvidence] = [] }" }),
            ("the offer flow builds a table", Self.mutate(sources, ReplyOfferFlowStructureTests.file) {
                $0 + "\nenum ZZ { static let zz = ReplySlotTable(repliesOn: { true }, lifetime: { 600 }) }" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.replyTypeNameFailures(mutant).isEmpty, "canary '\(name)' must fail the rule")
        }
        // Over-match controls: names that only contain the reply types',
        // the types named inside the reply files, and a whole-line comment.
        let controls: Sources = Self.mutate(Self.mutate(sources, "MenuStateModel.swift") {
            $0 + "\nlet replyClockCount = 0, zzReplyEvidence = 1, ReplySlotTableRows = 2, verifiedReplyNote = 3, ReplyCommitted = 4"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never ReplySlotTable(, never ReplyVerifier.verify, never ReplyClock.now()")
        }, "ReplySlots.swift") { $0 + "\nenum ZZ { static let zz: [ReplyEvidence] = [], zy = ReplyClock.readyWindow }" }
        #expect(controls.map { $0.text } != sources.map { $0.text }, "the controls applied")
        #expect(Self.replyTypeNameFailures(controls).isEmpty, "over-match: \(Self.replyTypeNameFailures(controls))")
    }

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        RecordPath.mutate(sources, name, transform)
    }
}
