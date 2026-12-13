// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

/// What the reply tests share: the paired phone (a software key), stand-in
/// reply-wire terms, signed evidence and clock readings. The stand-in
/// message is a length-prefixed form like the wire's; the stand-in text
/// policy refuses an empty text, ill-formed UTF-8, control characters but
/// the line feed, and a leading `/`, `!`, `#` or `&`.
enum ReplyFixtures {
    /// The paired phone: the decision tests' software key, so a slot those
    /// tests pair holds it.
    static let phone = DecisionVerifierTests.phone
    static let slotID = ReplySlotID(high: 0x0123_4567_89ab_cdef, low: 0xfedc_ba98_7654_3210)!
    static let otherSlotID = ReplySlotID(high: 0x8f14_e45f_ceea_167a, low: 0x5a36_dedd_4bea_2543)!
    static let shown: [UInt8] = Array(SHA256.hash(data: Array("the offer as shown".utf8)))
    static let decided = 1_763_942_400
    static let text: [UInt8] = Array("please run the tests again".utf8)

    /// The stand-in message: a domain line, then each field as
    /// `<name>:<byte count>`, a line feed, its bytes and a line feed. nil for
    /// a field outside its form.
    static func message(_ fields: ReplySignedFields) -> [UInt8]? {
        guard fields.pairing.count == 32, fields.slot.count == 16, fields.textDigest.count == 32, fields.shown.count == 32,
              fields.wireVersion >= 0, fields.decided >= 0 else { return nil }
        var out = Array("napcat-reply-v1\n".utf8)
        let parts: [(String, [UInt8])] = [("wire", Array(String(fields.wireVersion).utf8)), ("pairing", fields.pairing),
                                          ("slot", fields.slot), ("kind", Array(fields.kind.utf8)), ("text", fields.textDigest),
                                          ("decided", Array(String(fields.decided).utf8)), ("shown", fields.shown)]
        for (name, bytes) in parts {
            out += Array("\(name):\(bytes.count)\n".utf8) + bytes + [0x0a]
        }
        return out
    }

    static func textRefused(_ bytes: [UInt8]) -> Bool {
        guard !bytes.isEmpty, Array(String(decoding: bytes, as: UTF8.self).utf8) == bytes else { return true }
        if bytes.contains(where: { ($0 < 0x20 && $0 != 0x0a) || $0 == 0x7f }) { return true }
        guard let first = bytes.first(where: { $0 != 0x20 && $0 != 0x0a }) else { return true }
        return [UInt8(ascii: "/"), UInt8(ascii: "!"), UInt8(ascii: "#"), UInt8(ascii: "&")].contains(first)
    }

    static func pairing(_ phone: PairedPhone) -> [UInt8] {
        Array(SHA256.hash(data: Array("stand-in pairing\n".utf8) + phone.publicKey))
    }

    static let terms = ReplyWireTerms(wireVersion: 1, kinds: ["text"], textRefused: { textRefused($0) }, pairing: { pairing($0) },
                                      message: { message($0) })

    /// The paired phone as one read of the slot gives it.
    static func paired(_ key: P256.Signing.PrivateKey = phone) throws -> PairedSignature.Paired {
        let paired: PairedPhone = try #require(PairedPhone(publicKey: Array(key.publicKey.x963Representation),
                                                           pairedAt: Date(timeIntervalSince1970: 1_800_000_000)))
        return PairedSignature.Paired(phone: paired, key: key.publicKey)
    }

    /// What the phone does for one reply: the fields it signs over the text
    /// it sends, the offer it showed and the pairing it holds.
    static func signed(text: [UInt8] = text, slot: ReplySlotID = slotID, shown: [UInt8] = shown, kind: String = "text",
                       decided: Int = decided, wireVersion: Int = 1, signedText: [UInt8]? = nil, pairedAs: P256.Signing.PrivateKey = phone,
                       by key: P256.Signing.PrivateKey = phone) throws -> ReplyEvidence {
        let pairingPhone: PairedPhone = try #require(PairedPhone(publicKey: Array(pairedAs.publicKey.x963Representation),
                                                                 pairedAt: Date(timeIntervalSince1970: 1_800_000_000)))
        let fields = ReplySignedFields(wireVersion: wireVersion, pairing: pairing(pairingPhone), slot: slot.bytes, kind: kind,
                                       textDigest: Array(SHA256.hash(data: signedText ?? text)), decided: decided, shown: shown)
        let bytes = try #require(message(fields))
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
    /// shown digest): the one way a test holds a `VerifiedReply`.
    static func accepted(_ slot: ReplyOpenSlot = open, text: [UInt8] = text) throws -> VerifiedReply {
        let result = ReplyVerifier.checks(of: try signed(text: text, slot: slot.id, shown: slot.shown), slot: slot, paired: try paired(),
                                          terms: terms)
        guard case .accepted(let reply) = result else { throw ReplyFixtureError.refused(result) }
        return reply
    }

    enum ReplyFixtureError: Error { case refused(ReplyVerification) }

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

/// The Mac's reply verifier over SOFTWARE keys and stand-in wire terms: a
/// reply counts only when the paired key signed exactly what the Mac
/// rebuilds for an open slot; every other claim is refused with its own
/// closed code, the first failure winning.
struct ReplyVerifierTests {
    typealias Fixtures = ReplyFixtures

    static func checks(_ evidence: ReplyEvidence, slot: ReplyOpenSlot? = ReplyFixtures.open,
                       paired: PairedSignature.Paired?) -> ReplyVerification {
        ReplyVerifier.checks(of: evidence, slot: slot, paired: paired, terms: ReplyFixtures.terms)
    }

    static func reason(_ result: ReplyVerification) -> ReplyUnverifiedReason? {
        if case .refused(let reason) = result { return reason }
        return nil
    }

    // MARK: - What verifies

    @Test func thePairedPhonesSignatureForAnOpenSlotIsAccepted() throws {
        let result = Self.checks(try Fixtures.signed(), paired: try Fixtures.paired())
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
        var digests: [[UInt8]] = []
        for text in [nfc, nfd, Array("line one\nline two".utf8), Array("@notes and ? and :x:".utf8)] {
            let result = Self.checks(try Fixtures.signed(text: text), paired: try Fixtures.paired())
            guard case .accepted(let reply) = result else {
                Issue.record("\(text): \(result)")
                continue
            }
            #expect(reply.text == text)
            digests.append(reply.textDigest)
        }
        #expect(digests.count == 4 && digests[0] != digests[1], "NFC and NFD hash differently")
        // Signed over the other form's digest: refused.
        #expect(Self.checks(try Fixtures.signed(text: nfc, signedText: nfd), paired: try Fixtures.paired()) == .refused(.signatureInvalid))
    }

    // MARK: - Every tampered field fails with its own code

    @Test func withoutAPairedKeyNothingVerifies() throws {
        #expect(Self.checks(try Fixtures.signed(), paired: nil) == .refused(.noPairedKey))
    }

    @Test func theKindMustBeExactlyTheWires() throws {
        let base = try Fixtures.signed()
        for kind in ["", "TEXT", "Text", "text ", " text", "text\n", "te\u{301}xt", "chip", "idle"] {
            #expect(Self.checks(Fixtures.evidence(base, kind: kind), paired: try Fixtures.paired()) == .refused(.unknownKind), "'\(kind)'")
        }
    }

    @Test func theDecisionTimeMustBeAWholeSecondInRange() throws {
        let base = try Fixtures.signed()
        let signed = TimeInterval(Fixtures.decided)
        for fraction in [0.5, 0.001, 0.999, -0.25] {
            #expect(Self.checks(Fixtures.evidence(base, decided: Date(timeIntervalSince1970: signed + fraction)), paired: try Fixtures.paired())
                    == .refused(.fractionalDecided), "+\(fraction)")
        }
        for seconds in [-1, -0.5, .infinity, -.infinity, .nan, ReplyVerifier.latestDecided + 2] {
            #expect(Self.checks(Fixtures.evidence(base, decided: Date(timeIntervalSince1970: seconds)), paired: try Fixtures.paired())
                    == .refused(.decidedOutOfRange), "\(seconds)")
        }
        for seconds in [0, 1, Int(ReplyVerifier.latestDecided)] {
            #expect(Self.reason(Self.checks(try Fixtures.signed(decided: seconds), paired: try Fixtures.paired())) == nil, "decided \(seconds)")
        }
        // Another whole second: the signature covers it.
        #expect(Self.checks(Fixtures.evidence(base, decided: Date(timeIntervalSince1970: signed + 1)), paired: try Fixtures.paired())
                == .refused(.signatureInvalid))
    }

    @Test func theSignatureMustBeExactly64Bytes() throws {
        let base = try Fixtures.signed()
        for count in [0, 1, 32, 63, 65, 72, 128] {
            let resized = Data((Array(base.signature) + Array(repeating: 0x30, count: 128)).prefix(count))
            #expect(Self.checks(Fixtures.evidence(base, signature: resized), paired: try Fixtures.paired()) == .refused(.signatureLength),
                    "\(count) bytes")
        }
        let der = try P256.Signing.ECDSASignature(rawRepresentation: base.signature).derRepresentation
        #expect(Self.checks(Fixtures.evidence(base, signature: der), paired: try Fixtures.paired()) == .refused(.signatureLength))
        var flipped = Array(base.signature)
        flipped[40] ^= 0x01
        for wrong in [Data(flipped), Data(count: 64), Data(repeating: 0xff, count: 64)] {
            #expect(Self.checks(Fixtures.evidence(base, signature: wrong), paired: try Fixtures.paired()) == .refused(.signatureInvalid))
        }
    }

    @Test func theWireVersionMustBeTheWires() throws {
        let base = try Fixtures.signed()
        for version in [0, 2, -1, Int.max] {
            #expect(Self.checks(Fixtures.evidence(base, wireVersion: version), paired: try Fixtures.paired()) == .refused(.wrongWireVersion))
        }
    }

    @Test func theSlotHasOneSpelling() throws {
        let base = try Fixtures.signed()
        let hex = Fixtures.slotID.hex
        let uppercased: String = hex.uppercased()
        let short: String = String(hex.dropLast())
        let long: String = hex + "0"
        let zeros: String = String(repeating: "0", count: 32)
        let padded: String = " " + String(hex.dropFirst())
        let misdigit: String = String(hex.dropLast()) + "g"
        let prefixed: String = "0x" + String(hex.dropFirst(2))
        for spelled in [uppercased, short, long, zeros, padded, misdigit, prefixed, "", hex + "-reply"] {
            #expect(Self.checks(Fixtures.evidence(base, slot: spelled), paired: try Fixtures.paired()) == .refused(.malformedSlot), "'\(spelled)'")
        }
        #expect(ReplySlotID(hex: hex) == Fixtures.slotID && Fixtures.slotID.hex == "0123456789abcdeffedcba9876543210")
        #expect(Fixtures.slotID.bytes == [0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef, 0xfe, 0xdc, 0xba, 0x98, 0x76, 0x54, 0x32, 0x10])
        #expect(ReplySlotID(high: 0, low: 0) == nil && ReplySlotID(high: 0, low: 1)?.hex == String(repeating: "0", count: 31) + "1")
    }

    /// No open slot with that ID: none at all, or another one.
    @Test func theMacMustHoldThatSlotOpen() throws {
        let base = try Fixtures.signed()
        #expect(Self.checks(base, slot: nil, paired: try Fixtures.paired()) == .refused(.noOpenSlot))
        let another = ReplyOpenSlot(id: Fixtures.otherSlotID, shown: Fixtures.shown)
        #expect(Self.checks(base, slot: another, paired: try Fixtures.paired()) == .refused(.noOpenSlot))
        // Signed for the other slot, with that slot open: the signature binds it.
        let other = try Fixtures.signed(slot: Fixtures.otherSlotID)
        #expect(Self.reason(Self.checks(other, slot: another, paired: try Fixtures.paired())) == nil, "vacuity: the other slot's reply verifies")
        #expect(Self.checks(Fixtures.evidence(other, slot: Fixtures.slotID.hex), paired: try Fixtures.paired()) == .refused(.signatureInvalid))
    }

    /// A text the policy refuses is refused, with a good signature or not,
    /// and never repaired.
    @Test func aTextThePolicyRefusesIsRefused() throws {
        for text in ["", " ", "\n", "/clear", "  /clear", "!touch x", "#x", "&x", "a\tb", "a\rb", "\u{1B}[2J", "a\u{7F}"].map({ Array($0.utf8) })
            + [[0xff, 0xfe], [0xc0, 0xaf], [0x61, 0x80]] {
            let signed = try Fixtures.signed(text: text)
            #expect(Self.checks(signed, paired: try Fixtures.paired()) == .refused(.textRefused), "\(text)")
            #expect(Self.checks(Fixtures.evidence(signed, signature: Data(count: 64)), paired: try Fixtures.paired()) == .refused(.textRefused),
                    "\(text): before the signature")
        }
    }

    /// The Mac rebuilds every signed field itself: the text's digest from the
    /// bytes it received, the slot's shown digest from its own slot, the
    /// pairing digest from the slot's pairing. Each changed field, and
    /// another key, fails the signature.
    @Test func everyFieldTheMacRebuildsIsCovered() throws {
        let paired = try Fixtures.paired()
        #expect(Self.reason(Self.checks(try Fixtures.signed(), paired: paired)) == nil, "vacuity: it verifies")
        let otherText = Array("please run the tests twice".utf8)
        let otherShown = Array(SHA256.hash(data: Array("another offer".utf8)))
        let stranger = P256.Signing.PrivateKey()
        let cases: [(String, ReplyEvidence, ReplyOpenSlot?, PairedSignature.Paired)] = [
            ("the text received differs", Fixtures.evidence(try Fixtures.signed(), text: otherText), Fixtures.open, paired),
            ("the phone saw another offer", try Fixtures.signed(shown: otherShown), Fixtures.open, paired),
            ("the Mac's slot showed another offer", try Fixtures.signed(), ReplyOpenSlot(id: Fixtures.slotID, shown: otherShown), paired),
            ("signed under another pairing", try Fixtures.signed(pairedAs: stranger), Fixtures.open, paired),
            ("signed by a stranger", try Fixtures.signed(by: stranger), Fixtures.open, paired),
            ("the phone's signature, a stranger paired", try Fixtures.signed(), Fixtures.open, try Fixtures.paired(stranger)),
            ("another kind signed", Fixtures.evidence(try Fixtures.signed(kind: "chip"), kind: "text"), Fixtures.open, paired),
            ("another wire version signed", Fixtures.evidence(try Fixtures.signed(wireVersion: 2), wireVersion: 1), Fixtures.open, paired),
        ]
        for (name, evidence, slot, key) in cases {
            #expect(Self.checks(evidence, slot: slot, paired: key) == .refused(.signatureInvalid), "\(name)")
        }
    }

    /// A signature the paired key made over any other message — a decision
    /// above all — never verifies as a reply.
    @Test func nothingElseThePhoneSignsIsAReply() throws {
        let base = try Fixtures.signed()
        let digest = SHA256.hash(data: ApprovalSigning.shownDigestInput(toolName: "Bash", inputPreview: "ls", projectLabel: "p"))
        let promptID = try #require(PromptID(hex: Fixtures.slotID.hex))
        let decision = try #require(ApprovalSigning.decisionMessage(wireVersion: 1, promptID: promptID, verdict: .allow,
                                                                    decidedAt: Fixtures.decided, shownDigest: Array(digest)))
        let publicKey = Array(Fixtures.phone.publicKey.x963Representation)
        let nonce = [UInt8](repeating: 0x5a, count: ApprovalSigning.pairingNonceByteCount)
        let reply = try #require(Fixtures.message(ReplySignedFields(
            wireVersion: 1, pairing: Fixtures.pairing(try Fixtures.paired().phone), slot: Fixtures.slotID.bytes, kind: "text",
            textDigest: Array(SHA256.hash(data: Fixtures.text)), decided: Fixtures.decided, shown: Fixtures.shown)))
        let others: [(String, [UInt8])] = [
            ("a decision", decision),
            ("the pairing proof", try #require(ApprovalSigning.pairingProofMessage(nonce: nonce, publicKey: publicKey))),
            ("the reply's lines under another domain", Array("napcat-decision-v1".utf8) + reply.drop { $0 != 0x0a }),
            ("the reply without its domain line", Array(reply.drop { $0 != 0x0a }.dropFirst())),
            ("the text alone", Fixtures.text),
        ]
        for (name, message) in others {
            let signature = try Fixtures.phone.signature(for: message).rawRepresentation
            #expect(Self.checks(Fixtures.evidence(base, signature: signature), paired: try Fixtures.paired()) == .refused(.signatureInvalid),
                    "\(name)")
        }
        #expect(Self.reason(Self.checks(Fixtures.evidence(base, signature: try Fixtures.phone.signature(for: reply).rawRepresentation),
                                        paired: try Fixtures.paired())) == nil, "vacuity: the reply message itself verifies")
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
        var paired: PairedSignature.Paired?
        var slot: ReplyOpenSlot?
        var seen: [ReplyUnverifiedReason] = []
        let fixes: [() throws -> Void] = [
            { paired = try Fixtures.paired() },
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
            if let reason = Self.reason(ReplyVerifier.checks(of: evidence, slot: slot, paired: paired, terms: Fixtures.terms)) { seen.append(reason) }
            try fix()
        }
        #expect(seen == [.noPairedKey, .unknownKind, .fractionalDecided, .signatureLength, .wrongWireVersion, .malformedSlot, .noOpenSlot,
                         .textRefused, .signatureInvalid])
        #expect(Self.reason(ReplyVerifier.checks(of: evidence, slot: slot, paired: paired, terms: Fixtures.terms)) == nil, "all fixed")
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
        #expect(ReplyVerifier.verify(refused, slot: Fixtures.open, keys: keys, terms: Fixtures.terms) { lines.append($0.code) }
                == .refused(.signatureInvalid))
        #expect(ReplyVerifier.verify(Fixtures.evidence(refused, slot: "NOT-A-SLOT"), slot: Fixtures.open, keys: keys,
                                     terms: Fixtures.terms) { lines.append($0.code) } == .refused(.malformedSlot))
        #expect(lines == ["slot=\(Fixtures.slotID.hex) reply.unverified.signatureInvalid", "reply.unverified.malformedSlot"])
        let signature = refused.signature.map { String(format: "%02x", $0) }.joined()
        for line in lines {
            for leak in ["SECRET", String(signature.prefix(16)), "NOT-A-SLOT"] where line.contains(leak) {
                Issue.record("'\(leak)' reached the audit line \(line)")
            }
        }
        lines.removeAll()
        let result = ReplyVerifier.verify(try Fixtures.signed(text: secret), slot: Fixtures.open, keys: keys, terms: Fixtures.terms) {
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
        #expect(Self.reason(ReplyVerifier.verify(evidence, slot: Fixtures.open, keys: keys, terms: Fixtures.terms) { lines.append($0.code) }) == nil)
        #expect(items.readCount == reads + 1, "the slot is read at the verification")
        #expect(keys.unpair())
        let unpaired = items.readCount
        #expect(ReplyVerifier.verify(evidence, slot: Fixtures.open, keys: keys, terms: Fixtures.terms) { lines.append($0.code) }
                == .refused(.noPairedKey))
        #expect(items.readCount == unpaired + 1, "and read again at the next one")
        #expect(lines == ["slot=\(Fixtures.slotID.hex) reply.unverified.noPairedKey"])
        let newPhone = P256.Signing.PrivateKey()
        let repaired = try DecisionVerifierTests.slot(items, unpairs: unpairs, marker: marker, paired: newPhone)
        #expect(ReplyVerifier.verify(evidence, slot: Fixtures.open, keys: repaired, terms: Fixtures.terms) { _ in } == .refused(.signatureInvalid))
        let newReply = try Fixtures.signed(pairedAs: newPhone, by: newPhone)
        #expect(Self.reason(ReplyVerifier.verify(newReply, slot: Fixtures.open, keys: keys, terms: Fixtures.terms) { _ in }) == nil,
                "every handle on the slot reads the slot")
    }

    /// No pairing, a keychain that refuses, a text this build does not read,
    /// an outstanding Unpair or a key no live marker names: no key, so
    /// nothing verifies, and the code says so first.
    @Test func aSlotWithNoLivePairingVerifiesNothing() throws {
        let differential = try DecisionVerifierDifferentialTests.slots()
        let evidence = try Fixtures.signed()
        for slot in differential.dropFirst(2) {
            #expect(ReplyVerifier.verify(evidence, slot: Fixtures.open, keys: slot.keys, terms: Fixtures.terms) { _ in } == .refused(.noPairedKey),
                    "\(slot.name)")
        }
        #expect(Self.reason(ReplyVerifier.verify(evidence, slot: Fixtures.open, keys: differential[0].keys, terms: Fixtures.terms) { _ in })
                == nil, "vacuity: the paired slot verifies")
    }

    // MARK: - Locks: one VerifiedReply site, the slot's readers, the terms unwired

    typealias Sources = ApprovalChannelStructureTests.Sources
    typealias RecordPath = ApprovalRecordPathStructureTests

    static let verifierFile = "ReplyVerifier.swift"
    static let replyFiles = [verifierFile, "ReplySlots.swift", "ReplyClock.swift", RecordPath.signatureFile]

    /// The reply verifier, whole, from the brace before it: every check in
    /// its order, the slot handed to the paired-key check on one line, the
    /// signature checked by it, and the one construction right after.
    static let verifierWhole: String = [
        "} enum ReplyVerifier {",
        "static let latestDecided: TimeInterval = 9_007_199_254_740_992", "static let signatureByteCount = 64",
        "static func verify(_ evidence: ReplyEvidence, slot: ReplyOpenSlot?, keys: PairedKeyStore, terms: ReplyWireTerms,",
        "audit: (ReplyVerifierAudit) -> Void) -> ReplyVerification {",
        "let paired = PairedSignature.paired(keys)",
        "let result = checks(of: evidence, slot: slot, paired: paired, terms: terms)",
        "if case .refused(let reason) = result {",
        "audit(ReplyVerifierAudit(slot: ReplySlotID(hex: evidence.slot), reason: reason))", "}",
        "return result", "}",
        "static func checks(of evidence: ReplyEvidence, slot: ReplyOpenSlot?, paired: PairedSignature.Paired?,",
        "terms: ReplyWireTerms) -> ReplyVerification {",
        "guard let paired else { return .refused(.noPairedKey) }",
        "guard terms.kinds.contains(where: { $0.utf8.elementsEqual(evidence.kind.utf8) }) else { return .refused(.unknownKind) }",
        "let seconds = evidence.decided.timeIntervalSince1970",
        "guard seconds.isFinite, seconds >= 0, seconds <= latestDecided else { return .refused(.decidedOutOfRange) }",
        "guard seconds == seconds.rounded(.towardZero) else { return .refused(.fractionalDecided) }",
        "guard evidence.signature.count == signatureByteCount else { return .refused(.signatureLength) }",
        "guard evidence.wireVersion == terms.wireVersion else { return .refused(.wrongWireVersion) }",
        "guard let id = ReplySlotID(hex: evidence.slot) else { return .refused(.malformedSlot) }",
        "guard let slot, slot.id == id else { return .refused(.noOpenSlot) }",
        "guard !terms.textRefused(evidence.text) else { return .refused(.textRefused) }",
        "let textDigest = Array(SHA256.hash(data: evidence.text))",
        "let fields = ReplySignedFields(wireVersion: evidence.wireVersion, pairing: terms.pairing(paired.phone), slot: id.bytes,",
        "kind: evidence.kind, textDigest: textDigest, decided: Int(seconds), shown: slot.shown)",
        "guard let message = terms.message(fields),",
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
    /// its own declaration. No other file reads the paired key.
    static let signatureSites: [String: [String: Int]] = [
        RecordPath.verifierFile: [RecordPath.slotRead: 1, "guard PairedSignature.isValid(signature, over: message, by: pairedKey) else {": 1,
                                  "if PairedSignature.isValid(signature, over: message, by: pairedKey) { return true }": 1],
        verifierFile: ["let paired = PairedSignature.paired(keys)": 1,
                       "static func checks(of evidence: ReplyEvidence, slot: ReplyOpenSlot?, paired: PairedSignature.Paired?,": 1,
                       "guard PairedSignature.isValid(signature, over: message, by: paired.key) else {": 1],
        RecordPath.signatureFile: ["enum PairedSignature {": 1],
    ]

    /// `sources`: `ApprovalRecordPathStructureTests.uncutSources()`.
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
                failures += RecordPath.siteFailures(RecordPath.constructionPattern("ReplyWireTerms") + "|"
                                                    + RecordPath.indirectConstructionPattern("ReplyWireTerms"), in: copy, file: name, allowed: [:],
                                                    rule: "no source builds the reply wire's terms: the reply verifier is wired nowhere")
                failures += RecordPath.siteFailures(#"\bPairedSignature\b"#, in: copy, file: name, allowed: signatureSites[name] ?? [:],
                                                    rule: "the paired key is read through the paired-key check by the two verifiers alone")
            }
        }
        for file in replyFiles {
            let code = LidGuardStructureTests.codeOnly(RecordPath.text(file, in: sources))
            for token in RecordPath.verifierBannedTokens + ["ApprovalDecision", "signatureVerified"] where code.contains(token) {
                failures.append("'\(token)' in \(file) — the reply path answers no approval and holds a software public key only")
            }
            if RecordPath.hits(#"\bCK[A-Z]\w*"#, in: code) {
                failures.append("a CloudKit identifier in \(file) — the reply path reads no record")
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func oneSiteBuildsAVerifiedReplyAndTheTwoVerifiersAloneReadThePairedKey() throws {
        let sources = try RecordPath.uncutSources()
        #expect(Self.lockFailures(sources).isEmpty, "\(Self.lockFailures(sources))")
        let verifier = Self.verifierFile
        let built: String = "        " + Self.construction + "\n"
        let checked: String = "        guard PairedSignature.isValid(signature, over: message, by: paired.key) else {\n"
            + "            return .refused(.signatureInvalid)\n        }\n"
        let textCheck: String = "        guard !terms.textRefused(evidence.text) else { return .refused(.textRefused) }\n"
        let slotCheck: String = "        guard let slot, slot.id == id else { return .refused(.noOpenSlot) }\n"
        let head: String = "enum ReplyVerifier {\n"
        for anchor in [built, checked, textCheck, slotCheck, head] {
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
            ("the terms built in the app", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet zz = ReplyWireTerms(wireVersion: 1, kinds: [], textRefused: { _ in false }, pairing: { _ in [] }, message: { _ in nil })" }),
            ("the table reads the paired key", Self.mutate(sources, "ReplySlots.swift") {
                $0 + "\nenum ZZ { static func zz(_ k: PairedKeyStore) -> Bool { PairedSignature.paired(k) != nil } }" }),
            ("an alias of the paired-key check", Self.mutate(sources, "MenuStateModel.swift") { $0 + "\ntypealias ZZ = PairedSignature" }),
            ("the reply path names the enclave", Self.mutate(sources, "ReplyClock.swift") {
                $0 + "\nlet zz = try? SecureEnclave.P256.Signing.PrivateKey()" }),
            ("the reply path reads a record", Self.mutate(sources, "ReplySlots.swift") { $0 + "\nfunc zz(r: CKRecord) {}" }),
            ("the reply path reaches the intake", Self.mutate(sources, verifier) { $0 + "\nfunc zz(i: ApprovalIntake) {}" }),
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

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        RecordPath.mutate(sources, name, transform)
    }
}
