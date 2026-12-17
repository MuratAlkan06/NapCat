// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

/// F4 replies on the Mac (#371): the signer's offer and status, over fakes
/// (an in-memory slot and the enclave played with software keys). Each
/// signature reads the slot once and takes the pairing digest from the two
/// keys of that read; the caller hands in none. The message is the wire's
/// own over exactly the values the signed value carries, as the phone
/// rebuilds it. A value off its bound is never signed, and nothing is
/// signed on any reading but `.paired`.
struct ReplyOfferSigningTests {
    typealias World = MacSignerTests.World
    static let slot = ReplySlotID(hex: "0123456789abcdeffedcba9876543210")!
    static let minted = 1_800_000_000

    /// The pairing digest of the fixture phone and Mac keys, taken here.
    static func pairingDigest() throws -> [UInt8] {
        let input = try #require(PairingV2.pairingDigestInput(phoneKey: MacSignerTests.phoneKey, macKey: PairingV2Fixture.macKey))
        return Array(SHA256.hash(data: input))
    }

    static func shown(label: String = "Project", tail: String = "All tests pass.") throws -> ReplyOfferShown {
        try #require(ReplyOfferContext.shown(label: Array(label.utf8), tail: Array(tail.utf8)))
    }

    static func offerTerms(minted: Int = minted, life: Int = ReplyWire.offerLifetimeCapSeconds,
                           shown: ReplyOfferShown? = nil) throws -> ReplyOfferTerms {
        ReplyOfferTerms(slot: slot, kind: .idle, minted: minted, expires: minted + life, shown: try shown ?? Self.shown())
    }

    static func statusTerms(code: ReplyWire.StatusCode = .delivered, time: Int = minted + 30,
                            reply: [UInt8] = [UInt8](repeating: 0x44, count: 32)) -> ReplyStatusTerms {
        ReplyStatusTerms(slot: slot, code: code, time: time, reply: reply)
    }

    /// Whether the fixture Mac key signed `message`.
    static func macSigned(_ message: [UInt8], _ signature: [UInt8]) -> Bool {
        guard let parsed = try? P256.Signing.ECDSASignature(rawRepresentation: signature) else { return false }
        return PairingV2Fixture.macPrivateKey.publicKey.isValidSignature(parsed, for: SHA256.hash(data: message))
    }

    // MARK: - Signed over the wire's message, under the slot's own pairing

    /// An offer is signed over the offer message the phone rebuilds from the
    /// record's own values (the label, the context and the state hashed as
    /// the shown digest), under the pairing digest of the slot's two keys.
    @Test func anOfferIsSignedOverTheMessageThePhoneRebuilds() throws {
        let world = try MacSignerTests.paired()
        let terms = try Self.offerTerms()
        guard case .signed(let offer) = world.signer.signOffer(terms) else {
            Issue.record("the offer was not signed")
            return
        }
        let digest: [UInt8] = try Self.pairingDigest()
        #expect(offer.pairing == digest, "the slot's own pairing")
        #expect(offer.slot == Self.slot && offer.kind == .idle)
        #expect(offer.minted == terms.minted && offer.expires == terms.expires)
        #expect(offer.label == terms.shown.label && offer.context == terms.shown.context && offer.contextState == terms.shown.contextState)
        let input = try #require(ReplySigning.offerShownInput(label: offer.label, context: offer.context, contextState: offer.contextState))
        let shown: [UInt8] = Array(SHA256.hash(data: input))
        #expect(offer.shown == shown && shown == terms.shown.digest, "the digest covers the record's bytes")
        let message = try #require(ReplySigning.offerMessage(wireVersion: ReplyWire.wireVersion, pairing: offer.pairing, slot: offer.slot.bytes,
                                                             kind: offer.kind, minted: offer.minted, expires: offer.expires, shown: shown))
        #expect(Self.macSigned(message, offer.signature), "the Mac key signed the rebuilt message")
        #expect(world.refusals.isEmpty && world.enclave.restoreCount == 1 && world.enclave.signCount == 1)
    }

    /// A status is signed over the status message rebuilt from its values,
    /// under the slot's own pairing, for every code with a reply digest it
    /// allows.
    @Test func aStatusIsSignedOverTheMessageThePhoneRebuilds() throws {
        let world = try MacSignerTests.paired()
        let digest: [UInt8] = try Self.pairingDigest()
        for code in ReplyWire.StatusCode.allCases {
            let reply: [UInt8] = code.allowsReply(byteCount: 32) ? [UInt8](repeating: 0x44, count: 32) : []
            guard case .signed(let status) = world.signer.signStatus(Self.statusTerms(code: code, reply: reply)) else {
                Issue.record("\(code.token) was not signed")
                continue
            }
            #expect(status.pairing == digest && status.slot == Self.slot, "\(code.token)")
            #expect(status.code == code && status.reply == reply, "\(code.token)")
            let message = try #require(ReplySigning.statusMessage(wireVersion: ReplyWire.wireVersion, pairing: status.pairing,
                                                                  slot: status.slot.bytes, code: status.code, time: status.time,
                                                                  replyDigest: status.reply))
            #expect(Self.macSigned(message, status.signature), "\(code.token)")
        }
    }

    // MARK: - One read of the slot per signature

    /// Each signature reads the slot's item once: the key that signs and the
    /// pairing the message names come from that one read. A new pairing
    /// between two signatures is the next signature's pairing.
    @Test func eachSignatureReadsTheSlotOnce() throws {
        let world = try MacSignerTests.paired()
        let signer = world.signer
        let reads = world.items.readCount
        _ = signer.signOffer(try Self.offerTerms())
        #expect(world.items.readCount == reads + 1, "one item read for an offer")
        _ = signer.signStatus(Self.statusTerms())
        #expect(world.items.readCount == reads + 2, "one item read for a status")
        let otherPhone = Array(P256.Signing.PrivateKey().publicKey.x963Representation)
        let phone = try #require(PairedPhone(publicKey: otherPhone, macKey: PairingV2Fixture.macKey, pairedAt: MacSignerTests.pairedAt))
        #expect(world.keys.commit(phone, block: PairingV2Fixture.macBlock, selfTest: PairingV2Fixture.selfTest))
        guard case .signed(let offer) = signer.signOffer(try Self.offerTerms()) else {
            Issue.record("the offer under the new pairing was not signed")
            return
        }
        let input = try #require(PairingV2.pairingDigestInput(phoneKey: otherPhone, macKey: PairingV2Fixture.macKey))
        let first: [UInt8] = try Self.pairingDigest()
        let second: [UInt8] = Array(SHA256.hash(data: input))
        #expect(offer.pairing == second && offer.pairing != first, "the new pairing, read anew")
    }

    /// Every reading but `.paired` signs no offer and no status, with its
    /// closed code, and asks nothing of the enclave; an Unpair between two
    /// signatures makes the second refuse.
    @Test func everyOtherReadingSignsNoOfferAndNoStatus() throws {
        var rows: [(String, World, MacSignerRefusal)] = []
        rows.append(("never paired", World(), .noPairing))
        let refused = World()
        refused.items.setReadAnswer(.failed(status: -25308))
        rows.append(("the keychain refused", refused, .unreadable))
        let notLive = try MacSignerTests.paired()
        notLive.markerMedium.replaceValue(nil)
        rows.append(("no live marker names the item", notLive, .notLive))
        let outstanding = try MacSignerTests.paired()
        outstanding.items.setFailDeletes(true)
        #expect(!outstanding.keys.unpair())
        rows.append(("an outstanding Unpair holds the item", outstanding, .unpairOutstanding))
        for (name, world, refusal) in rows {
            guard case .refused(let offerRefusal) = world.signer.signOffer(try Self.offerTerms()),
                  case .refused(let statusRefusal) = world.signer.signStatus(Self.statusTerms()) else {
                Issue.record("\(name): signed")
                continue
            }
            #expect(offerRefusal == refusal && statusRefusal == refusal, "\(name)")
            #expect(world.enclave.restoreCount == 0 && world.enclave.signCount == 0, "\(name): the enclave was asked")
            #expect(world.refusals == [refusal, refusal], "\(name): logged by its code")
        }
        let world = try MacSignerTests.paired()
        #expect(world.keys.unpair())
        guard case .refused(.noPairing) = world.signer.signOffer(try Self.offerTerms()) else {
            Issue.record("an offer was signed after Unpair")
            return
        }
    }

    // MARK: - Values off their bound are never signed

    /// The offer's bounds, each at its edge: a pairing of 32 bytes; a label
    /// the gate keeps (64 bytes, not 65; admitted as it stands); a context
    /// of at most 4,096 bytes, none when suppressed; a life of more than
    /// none and at most the cap; both times from 0 to 2^53.
    @Test func anOfferOffItsBoundIsNeverSigned() throws {
        let cap = ReplyWire.offerLifetimeCapSeconds
        let latest = ReplyClock.latestWall
        let pairing = [UInt8](repeating: 0x11, count: 32)
        let label = Array("Project".utf8)
        let context = Array("done".utf8)
        func fits(pairing: [UInt8] = pairing, label: [UInt8] = label, context: [UInt8] = context, state: ReplyWire.ContextState = .shown,
                  minted: Int = 1_800_000_000, expires: Int = 1_800_000_600) -> Bool {
            SignedReplyOffer.fits(pairing: pairing, label: label, context: context, contextState: state, minted: minted, expires: expires)
        }
        let rows: [(String, Bool, Bool)] = [
            ("the control", fits(), true),
            ("a pairing of 31 bytes", fits(pairing: [UInt8](repeating: 1, count: 31)), false),
            ("a pairing of 33 bytes", fits(pairing: [UInt8](repeating: 1, count: 33)), false),
            ("no pairing", fits(pairing: []), false),
            ("a label of 64 bytes", fits(label: [UInt8](repeating: 0x61, count: 64)), true),
            ("a label of 65 bytes", fits(label: [UInt8](repeating: 0x61, count: 65)), false),
            ("a label not admitted as it stands", fits(label: Array("a  b".utf8)), false),
            ("a non-ASCII label", fits(label: Array("caf\u{E9}".utf8)), false),
            ("no label", fits(label: []), true),
            ("a context of 4,096 bytes", fits(context: [UInt8](repeating: 0x61, count: 4_096), state: .cut), true),
            ("a context of 4,097 bytes", fits(context: [UInt8](repeating: 0x61, count: 4_097), state: .cut), false),
            ("a suppressed context with bytes", fits(state: .suppressed), false),
            ("a suppressed context, empty", fits(context: [], state: .suppressed), true),
            ("a life at the cap", fits(minted: 1_000, expires: 1_000 + cap), true),
            ("a life one past the cap", fits(minted: 1_000, expires: 1_000 + cap + 1), false),
            ("no life", fits(minted: 1_000, expires: 1_000), false),
            ("a life before its mint", fits(minted: 1_000, expires: 999), false),
            ("a mint at 0", fits(minted: 0, expires: 1), true),
            ("a mint at -1", fits(minted: -1, expires: 1), false),
            ("an end at 2^53", fits(minted: latest - 1, expires: latest), true),
            ("an end past 2^53", fits(minted: latest, expires: latest + 1), false),
        ]
        for (name, fitted, expected) in rows {
            #expect(fitted == expected, "\(name)")
        }
        // Through the signer: an offer off its bound is refused as a message,
        // the enclave not asked.
        let world = try MacSignerTests.paired()
        for (name, terms) in [("a life one past the cap", try Self.offerTerms(life: cap + 1)), ("no life", try Self.offerTerms(life: 0)),
                              ("a mint before 0", try Self.offerTerms(minted: -cap))] {
            guard case .refused(.messageRefused) = world.signer.signOffer(terms) else {
                Issue.record("\(name): signed")
                continue
            }
        }
        #expect(world.enclave.restoreCount == 0 && world.refusals == [.messageRefused, .messageRefused, .messageRefused])
        guard case .signed = world.signer.signOffer(try Self.offerTerms(life: cap)) else {
            Issue.record("vacuity: a life at the cap is signed")
            return
        }
    }

    /// The status's bounds: a pairing of 32 bytes; a reply digest exactly as
    /// its code allows (none for `refused`, 32 bytes for `delivered`,
    /// `unconfirmed` and `notDelivered`, either for the other three); a time
    /// from 0 to 2^53.
    @Test func aStatusOffItsBoundIsNeverSigned() throws {
        let pairing = [UInt8](repeating: 0x11, count: 32)
        for code in ReplyWire.StatusCode.allCases {
            for count in [0, 31, 32, 33] {
                let fitted = SignedReplyStatus.fits(pairing: pairing, code: code, time: 0, reply: [UInt8](repeating: 1, count: count))
                #expect(fitted == code.allowsReply(byteCount: count), "\(code.token), \(count) bytes")
            }
        }
        #expect(!SignedReplyStatus.fits(pairing: pairing, code: .refused, time: 0, reply: [UInt8](repeating: 1, count: 32)), "a digest on refused")
        #expect(SignedReplyStatus.fits(pairing: pairing, code: .withdrawn, time: ReplyClock.latestWall, reply: []))
        #expect(!SignedReplyStatus.fits(pairing: pairing, code: .withdrawn, time: ReplyClock.latestWall + 1, reply: []))
        #expect(!SignedReplyStatus.fits(pairing: pairing, code: .withdrawn, time: -1, reply: []))
        #expect(!SignedReplyStatus.fits(pairing: [UInt8](repeating: 1, count: 31), code: .withdrawn, time: 0, reply: []))
        #expect(!SignedReplyStatus.fits(pairing: [UInt8](repeating: 1, count: 33), code: .withdrawn, time: 0, reply: []))
        let world = try MacSignerTests.paired()
        guard case .refused(.messageRefused) = world.signer.signStatus(Self.statusTerms(code: .refused)),
              case .refused(.messageRefused) = world.signer.signStatus(Self.statusTerms(code: .delivered, reply: [])) else {
            Issue.record("a digest its code does not allow was signed")
            return
        }
        #expect(world.enclave.restoreCount == 0)
    }

    /// The enclave's answer must be a 64-byte signature: 63 or 65 bytes, or
    /// none, builds no signed value.
    @Test func aSignatureThatIsNot64BytesBuildsNothing() throws {
        for (count, signs) in [(63, false), (64, true), (65, false)] {
            let world = MacSignerTests.World(enclave: SoftwareMacEnclave())
            #expect(world.keys.commit(try MacSignerTests.phone(), block: PairingV2Fixture.macBlock, selfTest: PairingV2Fixture.selfTest))
            let signer = MacSigner(keys: world.keys, enclave: FixedLengthEnclave(count: count)) { _ in }
            let offer = signer.signOffer(try Self.offerTerms())
            let status = signer.signStatus(Self.statusTerms())
            switch (offer, status) {
            case (.signed, .signed): #expect(signs, "\(count) bytes")
            case (.refused(.signatureRefused), .refused(.signatureRefused)): #expect(!signs, "\(count) bytes")
            default: Issue.record("\(count) bytes: \(offer), \(status)")
            }
        }
    }

    // MARK: - Never printed

    /// The terms, the signed values and the signer's answer print,
    /// debug-print, dump and reflect as type names: no byte of the label,
    /// the context, the pairing, a digest or the signature.
    @Test func theValuesPrintAsTheirTypeNames() throws {
        let world = try MacSignerTests.paired()
        let terms = try Self.offerTerms(shown: try Self.shown(label: "Neutral label", tail: "plain neutral words"))
        let signedOffer = world.signer.signOffer(terms)
        let signedStatus = world.signer.signStatus(Self.statusTerms())
        guard case .signed(let offer) = signedOffer, case .signed(let status) = signedStatus else {
            Issue.record("vacuity: both signed")
            return
        }
        func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }
        let secrets: [String] = ["neutral", "Neutral", hex(offer.pairing), hex(offer.signature), hex(offer.shown), hex(status.signature),
                                 hex(status.reply), "68, 68, 68"]
        let values: [(String, Any)] = [("the offer's terms", terms), ("the status's terms", Self.statusTerms()), ("the signed offer", offer),
                                       ("the signed status", status), ("the signer's answer", signedOffer), ("the status answer", signedStatus)]
        for (name, value) in values {
            var dumped = ""
            dump(value, to: &dumped)
            for text in [String(describing: value), String(reflecting: value), "\(value)", dumped] {
                #expect(!secrets.contains { text.contains($0) }, "\(name): \(text)")
            }
        }
        for (name, value) in values.prefix(4) {
            #expect(Mirror(reflecting: value).children.isEmpty, "\(name)")
        }
        #expect(String(describing: offer) == "SignedReplyOffer" && String(describing: status) == "SignedReplyStatus")
        #expect(String(describing: terms) == "ReplyOfferTerms" && String(describing: Self.statusTerms()) == "ReplyStatusTerms")
    }
}

/// An enclave whose restored key has the fixture Mac key's public half and
/// answers every message with `count` bytes.
struct FixedLengthEnclave: MacEnclave {
    let count: Int

    func makeKey() -> MacKeyBlock? { nil }

    func restore(_ block: MacKeyBlock) -> RestoredMacKey? {
        let key = PairingV2Fixture.macPrivateKey
        let count = count
        return RestoredMacKey(publicKey: Array(key.publicKey.x963Representation)) { message in
            guard let signature = try? key.signature(for: SHA256.hash(data: message)) else { return nil }
            let raw = Array(signature.rawRepresentation)
            return count <= raw.count ? Array(raw.prefix(count)) : raw + [UInt8](repeating: 0, count: count - raw.count)
        }
    }
}
