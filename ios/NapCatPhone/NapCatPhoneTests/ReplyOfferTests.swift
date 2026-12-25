import CryptoKit
import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

/// A paired phone and its Mac, as the reply suites use them: the phone's key
/// in memory (software), committed and pinning a software Mac key, which
/// signs offers and statuses over the messages the phone rebuilds. Never a
/// real key, store or prompt.
@MainActor
final class ReplyWorld {
    static let slot: [UInt8] = Array(0x01...0x10)
    static let otherSlot: [UInt8] = Array(0x21...0x30)
    static let label: [UInt8] = Array("notes".utf8)
    static let context: [UInt8] = Array("All 12 tests pass.".utf8)
    static let minted = 1_800_000_000
    static let expires = 1_800_000_600

    let keys = PhoneKeyringTests.World()
    let phoneKey: [UInt8]
    let pairing: [UInt8]
    let mac: MacSignature
    let clock = TestClock(Date(timeIntervalSince1970: 1_800_000_100))

    init() throws {
        phoneKey = try keys.pair()
        pairing = try #require(keys.mac.pairingDigest(phoneKey: phoneKey))
        mac = MacSignature(keyring: keys.keyring)
    }

    /// The Mac's signature over `message` (another key's when given).
    func sign(_ message: [UInt8], by key: P256.Signing.PrivateKey? = nil) -> Data {
        (try? (key ?? keys.macSigner).signature(for: SHA256.hash(data: message)).rawRepresentation) ?? Data(count: 64)
    }

    /// An offer claim, signed by the Mac over the message the phone rebuilds
    /// from it, unless `signature` is given.
    func offer(wireVersion: Int = ReplyWire.wireVersion, slot: [UInt8] = ReplyWorld.slot, minted: Int = ReplyWorld.minted,
               expires: Int = ReplyWorld.expires, pairing: [UInt8]? = nil, label: [UInt8] = ReplyWorld.label,
               context: [UInt8] = ReplyWorld.context, state: ReplyWire.ContextState = .shown, signer: P256.Signing.PrivateKey? = nil,
               signature: Data? = nil) throws -> ReplyOfferClaim {
        let named: [UInt8] = pairing ?? self.pairing
        let blank = try #require(ReplyOfferClaim(wireVersion: wireVersion, slot: slot, kind: .idle, minted: minted, expires: expires,
                                                 pairing: named, label: label, context: context, contextState: state,
                                                 signature: Data(count: 64)))
        let signed: Data = signature ?? blank.rebuilt.map { sign($0.message, by: signer) } ?? Data(count: 64)
        return try #require(ReplyOfferClaim(wireVersion: wireVersion, slot: slot, kind: .idle, minted: minted, expires: expires,
                                            pairing: named, label: label, context: context, contextState: state, signature: signed))
    }

    /// A status claim, signed by the Mac over the message the phone rebuilds
    /// from it, unless `signature` is given.
    func status(_ code: ReplyWire.StatusCode, reply: [UInt8] = [], wireVersion: Int = ReplyWire.wireVersion,
                slot: [UInt8] = ReplyWorld.slot, time: Int = 1_800_000_200, pairing: [UInt8]? = nil,
                signature: Data? = nil) throws -> ReplyStatusClaim {
        let named: [UInt8] = pairing ?? self.pairing
        let blank = try #require(ReplyStatusClaim(wireVersion: wireVersion, slot: slot, time: time, pairing: named, code: code, reply: reply,
                                                  signature: Data(count: 64)))
        let message: [UInt8]? = ReplySigning.statusMessage(wireVersion: wireVersion, pairing: named, slot: slot, code: code, time: time,
                                                           replyDigest: reply) ?? blank.rebuilt
        let signed: Data = signature ?? message.map { sign($0) } ?? Data(count: 64)
        return try #require(ReplyStatusClaim(wireVersion: wireVersion, slot: slot, time: time, pairing: named, code: code, reply: reply,
                                             signature: signed))
    }

    /// The verified, drawable offer for `claim`.
    func verified(_ claim: ReplyOfferClaim) throws -> VerifiedOffer {
        try ReplyOfferCheck.drawable(claim, with: mac).get()
    }
}

extension ReplyCard {
    /// An open card's offer; nil on an ended one.
    var openOffer: VerifiedOffer? {
        if case .open(let offer) = kind { offer } else { nil }
    }

    /// What an ended card keeps of its offer; nil on an open one.
    var endedOffer: Ended? {
        if case .ended(let ended) = kind { ended } else { nil }
    }
}

/// The phone's keyring over the reply vectors' keys: its committed item
/// pins the vectors' Mac key, and its enclave seam restores the vectors'
/// phone key, whose private half no suite keeps: the enclave answers the
/// one message the vectors sign with the vectors' fixed signature.
@MainActor
final class VectorEnclave: SigningEnclave {
    private(set) var signed: [[UInt8]] = []

    var isAvailable: Bool { true }

    func makeKey() -> MadeKey? { nil }

    func publicKey(of keyData: Data) -> [UInt8]? {
        ReplySigningVectorTests.bytes(ReplySigningVectorTests.phoneKey)
    }

    func sign(_ message: [UInt8], with keyData: Data, match: any BiometricMatch) -> SigningOutcome {
        defer { match.invalidate() }
        guard match.isValid else { return .notAuthorized }
        signed.append(message)
        let basic: [UInt8] = ReplySigningVectorTests.bytes(ReplySigningVectorTests.replies[0].bytes)
        return message == basic ? .signed(Data(ReplySigningVectorTests.bytes(ReplySigningVectorTests.replySignature))) : .keyUnusable
    }

    /// A keyring over this enclave, its committed item pinning the vectors'
    /// Mac key.
    static func keyring() throws -> (PhoneKeyring, VectorEnclave) {
        let mac = try #require(PinnedMacKey(x963: ReplySigningVectorTests.bytes(ReplySigningVectorTests.macKey)))
        let item = try #require(mac.phoneItem(keyBlock: Data([0x01, 0x02, 0x03])))
        let store = MemorySigningKeyStore([.committed: StoredSigningKey(itemData: Data(item), enrollment: PhoneKeyringTests.before)])
        let enclave = VectorEnclave()
        return (PhoneKeyring(store: store, enclave: enclave, enrollment: FixedEnrollment(hash: PhoneKeyringTests.before)), enclave)
    }

    /// The vectors' `tenMinutes` offer, as its record would read: the
    /// `plain` row's label and context, and the fixed offer signature.
    static func tenMinutes(slot: String? = nil, minted: Int? = nil, expires: Int? = nil, pairing: String? = nil, label: String? = nil,
                           context: String? = nil, state: ReplyWire.ContextState = .shown, signature: String? = nil) -> ReplyOfferClaim? {
        let row = ReplySigningVectorTests.offers[0]
        let shown = ReplySigningVectorTests.shownRows[0]
        return ReplyOfferClaim(wireVersion: ReplyWire.wireVersion, slot: ReplySigningVectorTests.bytes(slot ?? row.slot), kind: .idle,
                               minted: minted ?? row.minted, expires: expires ?? row.expires,
                               pairing: ReplySigningVectorTests.bytes(pairing ?? ReplySigningVectorTests.pairing),
                               label: ReplySigningVectorTests.bytes(label ?? shown.label),
                               context: ReplySigningVectorTests.bytes(context ?? shown.context), contextState: state,
                               signature: Data(ReplySigningVectorTests.bytes(signature ?? ReplySigningVectorTests.offerSignature)))
    }
}

/// F4.1 replies on the phone (#362): an offer and a status are drawn or
/// acted on only from the value the Mac-signature check makes, over the
/// message the phone rebuilds from the record's own fields and its own
/// pairing. Software keys and memory only.
@MainActor
@Suite struct ReplyOfferTests {
    // MARK: Known answers

    /// The vectors through the live chain: a keyring pinning the vectors'
    /// Mac key over the vectors' phone key reads the vectors' pairing; the
    /// `tenMinutes` offer with the `plain` row and its fixed signature is
    /// verified and drawable; any changed field is not.
    @Test func theVectorsOfferIsVerifiedThroughTheLiveChain() throws {
        let (keyring, _) = try VectorEnclave.keyring()
        #expect(keyring.pinnedPairing()?.digest == ReplySigningVectorTests.bytes(ReplySigningVectorTests.pairing))
        let mac = MacSignature(keyring: keyring)
        let claim = try #require(VectorEnclave.tenMinutes())
        let offer = try ReplyOfferCheck.drawable(claim, with: mac).get()
        #expect(offer.shown == ReplySigningVectorTests.bytes(ReplySigningVectorTests.shownRows[0].digest))
        #expect(offer.slot == claim.slot && offer.minted == 1_800_000_000 && offer.expires == 1_800_000_600)
        #expect(offer.labelText == "notes" && offer.contextText == "All 12 tests pass.")
        let changed: [ReplyOfferClaim?] = [
            VectorEnclave.tenMinutes(slot: "0123456789abcdeffedcba9876543211"), VectorEnclave.tenMinutes(minted: 1_800_000_001),
            VectorEnclave.tenMinutes(expires: 1_800_000_599), VectorEnclave.tenMinutes(pairing: String(repeating: "65", count: 32)),
            VectorEnclave.tenMinutes(label: "6e6f746574"), VectorEnclave.tenMinutes(context: "416c6c20313220746573747320706173732f"),
            VectorEnclave.tenMinutes(state: .cut),
            VectorEnclave.tenMinutes(signature: "40" + String(ReplySigningVectorTests.offerSignature.dropFirst(2))),
        ]
        #expect(changed.count == 8 && changed.allSatisfy { $0 != nil }, "vacuity: every changed claim is made")
        for other in changed.compactMap({ $0 }) {
            #expect(ReplyOfferCheck.verify(other, with: mac) == nil)
        }
    }

    /// The vectors' `delivered` status with its fixed signature is
    /// verified; the board's word for it is Delivered exactly when the sent
    /// digest is the `basic` text's.
    @Test func theVectorsStatusIsVerifiedThroughTheLiveChain() throws {
        let (keyring, _) = try VectorEnclave.keyring()
        let mac = MacSignature(keyring: keyring)
        let row = ReplySigningVectorTests.statuses[0]
        let claim = try #require(ReplyStatusClaim(wireVersion: ReplyWire.wireVersion, slot: ReplySigningVectorTests.bytes(row.slot),
                                                  time: row.time, pairing: ReplySigningVectorTests.bytes(ReplySigningVectorTests.pairing),
                                                  code: row.code, reply: ReplySigningVectorTests.bytes(row.replyDigest),
                                                  signature: Data(ReplySigningVectorTests.bytes(ReplySigningVectorTests.statusSignature))))
        let status = try #require(ReplyStatusCheck.verify(claim, with: mac))
        #expect(status.code == .delivered && status.time == 1_800_000_130)
        let basic: [UInt8] = ReplySigner.textDigest(ReplySigningVectorTests.bytes(ReplySigningVectorTests.replies[0].text))
        #expect(ReplyStatusWord.word(for: status, sent: basic) == .delivered)
        let composed: [UInt8] = ReplySigner.textDigest(ReplySigningVectorTests.bytes(ReplySigningVectorTests.replies[1].text))
        #expect(ReplyStatusWord.word(for: status, sent: composed) == .ended)
        #expect(ReplyStatusWord.word(for: status, sent: nil) == .ended)
        let refused = try #require(ReplyStatusClaim(wireVersion: ReplyWire.wireVersion, slot: claim.slot, time: claim.time,
                                                    pairing: claim.pairing, code: .refused, reply: claim.reply, signature: claim.signature))
        #expect(ReplyStatusCheck.verify(refused, with: mac) == nil, "a code that does not allow the digest")
    }

    // MARK: Rebuild, then check

    /// The message is rebuilt from the claim, and the check gets it with the
    /// claim's own pairing: an offer the Mac signed for another pairing, or
    /// for this pairing with a byte added, is not verified, however good
    /// the signature.
    @Test func anotherPairingIsNeverVerified() throws {
        let world = try ReplyWorld()
        #expect(ReplyOfferCheck.verify(try world.offer(), with: world.mac) != nil, "the control verifies")
        let others: [[UInt8]] = [Array(SHA256.hash(data: world.phoneKey)), Array(repeating: 0, count: 32),
                                 Array(world.pairing.dropLast()) + [world.pairing.last! ^ 0x01]]
        for other in others {
            #expect(ReplyOfferCheck.verify(try world.offer(pairing: other), with: world.mac) == nil)
            #expect(ReplyStatusCheck.verify(try world.status(.expired, pairing: other), with: world.mac) == nil)
        }
        // The phone's own digest with one byte appended cannot even be held:
        // a pairing is 32 bytes.
        #expect(ReplyOfferClaim(wireVersion: 1, slot: ReplyWorld.slot, kind: .idle, minted: ReplyWorld.minted, expires: ReplyWorld.expires,
                                pairing: world.pairing + [0], label: [], context: [], contextState: .shown, signature: Data(count: 64)) == nil)
    }

    /// The version in the message is the wire's own constant, never the
    /// record's: a record claiming another version over a message the Mac
    /// signed with that version is not verified.
    @Test func theMessageNamesTheWiresOwnVersion() throws {
        let world = try ReplyWorld()
        let other: Int = ReplyWire.wireVersion + 1
        let shown: [UInt8] = Array(SHA256.hash(data: try #require(ReplySigning.offerShownInput(label: ReplyWorld.label,
                                                                                               context: ReplyWorld.context,
                                                                                               contextState: .shown))))
        let message = try #require(ReplySigning.offerMessage(wireVersion: other, pairing: world.pairing, slot: ReplyWorld.slot, kind: .idle,
                                                             minted: ReplyWorld.minted, expires: ReplyWorld.expires, shown: shown))
        let claim = try world.offer(wireVersion: other, signature: world.sign(message))
        #expect(ReplyOfferCheck.verify(claim, with: world.mac) == nil)
        #expect(ReplyOfferCheck.drawable(claim, with: world.mac) == .failure(.wireVersion))
    }

    /// The shown digest is over the label and the context exactly as read:
    /// the drawn form (whitespace marked) or a trimmed form signs nothing.
    @Test func theShownDigestIsOverTheBytesAsRead() throws {
        let world = try ReplyWorld()
        let context: [UInt8] = Array("  two  spaces\tand a tab\n".utf8)
        let offer = try world.verified(try world.offer(context: context))
        let expected: [UInt8] = Array(SHA256.hash(data: try #require(ReplySigning.offerShownInput(label: ReplyWorld.label, context: context,
                                                                                                  contextState: .shown))))
        #expect(offer.shown == expected && offer.contextBytes == context)
    }

    /// The pinned key is read at each check: after a re-pair the same claim
    /// verifies nothing.
    @Test func aRepairEndsEveryVerdict() throws {
        let world = try ReplyWorld()
        let claim = try world.offer()
        #expect(ReplyOfferCheck.verify(claim, with: world.mac) != nil)
        let next = try #require(PinnedMacKey(x963: Array(P256.Signing.PrivateKey().publicKey.x963Representation)))
        _ = try #require(world.keys.keyring.makeProvisional(pinning: next))
        #expect(world.keys.keyring.commitProvisional(pinning: next))
        #expect(ReplyOfferCheck.verify(claim, with: world.mac) == nil)
        #expect(ReplyStatusCheck.verify(try world.status(.expired), with: world.mac) == nil)
    }

    /// Over an item of the earlier form, an item to pair again, or no
    /// pairing at all: nothing is verified.
    @Test func noPairingVerifiesNothing() throws {
        let world = try ReplyWorld()
        let claim = try world.offer()
        let status = try world.status(.withdrawn)
        let block = try #require(world.keys.committedBlock())
        #expect(world.keys.store.write(StoredSigningKey(itemData: block, enrollment: PhoneKeyringTests.before), to: .committed))
        #expect(world.keys.keyring.health() == .unpaired(.pairAgain))
        #expect(ReplyOfferCheck.verify(claim, with: world.mac) == nil)
        #expect(ReplyStatusCheck.verify(status, with: world.mac) == nil)
        _ = world.keys.store.delete(.committed)
        #expect(ReplyOfferCheck.verify(claim, with: world.mac) == nil)
        #expect(ReplyStatusCheck.verify(status, with: world.mac) == nil)
    }

    // MARK: Drawable: the first failure wins

    /// Each reason an offer is not drawn, in the order the check takes them.
    @Test func eachRefusalIsTheFirstFailure() throws {
        let world = try ReplyWorld()
        let other = P256.Signing.PrivateKey()
        let rows: [(String, ReplyOfferClaim, ReplyOfferCheck.Refusal)] = [
            ("another version", try world.offer(wireVersion: 2), .wireVersion),
            ("another version, a long life too", try world.offer(wireVersion: 2, expires: ReplyWorld.minted + 601), .wireVersion),
            ("a life past the cap", try world.offer(expires: ReplyWorld.minted + 601, signature: Data(count: 64)), .lifetime),
            ("no life", try world.offer(expires: ReplyWorld.minted, signature: Data(count: 64)), .lifetime),
            ("the ceiling's life", try world.offer(expires: ReplyWorld.minted + 3_600, signature: Data(count: 64)), .lifetime),
            ("a negative mint", try world.offer(minted: -1, expires: 599, signature: Data(count: 64)), .lifetime),
            ("another key's signature", try world.offer(signer: other), .unverified),
            ("no signature to speak of", try world.offer(signature: Data(count: 64)), .unverified),
            ("a label with a slash", try world.offer(label: Array("notes/draft".utf8)), .label),
            ("a label not normalised", try world.offer(label: Array(" notes".utf8)), .label),
            ("a label that is not ASCII", try world.offer(label: Array("caf\u{E9}".utf8)), .label),
            ("a label of punctuation alone", try world.offer(label: Array("..".utf8)), .label),
            ("a context of 1,501 code points", try world.offer(context: Array(String(repeating: "a", count: 1_501).utf8)), .shownContext),
            ("a context of 31 lines", try world.offer(context: Array((String(repeating: "a\n", count: 30) + "a").utf8)), .shownContext),
            ("a context that is not UTF-8", try world.offer(context: [0x61, 0xC0, 0xAF]), .shownContext),
            ("a bad label and a bad context", try world.offer(label: Array("a/b".utf8), context: [0xFF]), .label),
        ]
        for (name, claim, refusal) in rows {
            #expect(ReplyOfferCheck.drawable(claim, with: world.mac) == .failure(refusal), "\(name)")
        }
        let accepted: [(String, ReplyOfferClaim)] = [
            ("the shown context", try world.offer()),
            ("no label", try world.offer(label: [])),
            ("a label of 64 bytes", try world.offer(label: Array(String(repeating: "a", count: 64).utf8))),
            ("a cut context", try world.offer(context: Array("\u{2026}and the build is green.".utf8), state: .cut)),
            ("a suppressed context", try world.offer(context: [], state: .suppressed)),
            ("a context with a tab", try world.offer(context: Array("a\tb".utf8))),
            ("a context of 30 lines", try world.offer(context: Array((String(repeating: "a\n", count: 29) + "a").utf8))),
            ("a context of 1,500 code points", try world.offer(context: Array(String(repeating: "a", count: 1_500).utf8))),
            ("the shortest life", try world.offer(expires: ReplyWorld.minted + 1)),
            ("the longest life", try world.offer(expires: ReplyWorld.minted + 600)),
        ]
        for (name, claim) in accepted {
            #expect((try? ReplyOfferCheck.drawable(claim, with: world.mac).get()) != nil, "\(name)")
        }
    }

    /// A context is drawn exactly as received: the drawn offer holds the
    /// claim's own context bytes, its text is those bytes, and its shown
    /// digest is over them. The drawn context's three caps and well-formed
    /// UTF-8 still hold, and a claim past the byte cap, or suppressed with
    /// a context, is not made.
    @Test func aContextIsDrawnAsReceived() throws {
        let world = try ReplyWorld()
        let drawn: [(String, [UInt8])] = [
            ("a context with a zero-width space", Array("All tests pass.\u{200B}".utf8)),
            ("a context with a direction override", Array("a\u{202E}b".utf8)),
            ("a context with an escape sequence", Array("a\u{1B}[2Jb".utf8)),
            ("a context with CR LF", Array("one\r\ntwo".utf8)),
            ("a context with NUL", Array("a\u{0}b".utf8)),
            ("a context with a byte order mark", Array("\u{FEFF}a".utf8)),
            ("a context with a tag character", Array("a\u{E0041}b".utf8)),
            ("a context opening with U+FE0F", Array("\u{FE0F}a".utf8)),
            ("a context with private use", Array("a\u{E000}b".utf8)),
            ("a context of 30 lines by line separators", Array((String(repeating: "a\u{2028}", count: 29) + "a").utf8)),
        ]
        for (name, context) in drawn {
            let claim = try world.offer(context: context)
            let offer = try #require(try? ReplyOfferCheck.drawable(claim, with: world.mac).get(), "\(name)")
            let input = try #require(ReplySigning.offerShownInput(label: ReplyWorld.label, context: claim.contextBytes, contextState: .shown))
            #expect(offer.contextBytes == claim.contextBytes && claim.contextBytes == context, "\(name): the claim's bytes")
            #expect(Array(offer.contextText.utf8) == offer.contextBytes, "\(name): the text is those bytes")
            #expect(offer.shown == Array(SHA256.hash(data: input)), "\(name): the digest is over those bytes")
        }
        let refused: [(String, ReplyOfferClaim)] = [
            ("1,501 code points", try world.offer(context: Array(("\u{202E}" + String(repeating: "a", count: 1_500)).utf8))),
            ("31 lines by line separators", try world.offer(context: Array((String(repeating: "a\u{2028}", count: 30) + "a").utf8))),
            ("31 lines by CR LF", try world.offer(context: Array((String(repeating: "a\r\n", count: 15) + "a").utf8))),
            ("ill-formed UTF-8", try world.offer(context: Array("a\u{202E}".utf8) + [0xFF])),
        ]
        for (name, claim) in refused {
            #expect(ReplyOfferCheck.drawable(claim, with: world.mac) == .failure(.shownContext), "\(name)")
        }
        let past: [UInt8] = Array(String(repeating: "\u{202E}", count: 1_365).utf8) + [0x61, 0x62]
        #expect(past.count == 4_097)
        #expect(ReplyOfferClaim(wireVersion: 1, slot: ReplyWorld.slot, kind: .idle, minted: 0, expires: 1, pairing: world.pairing,
                                label: ReplyWorld.label, context: past, contextState: .shown, signature: Data(count: 64)) == nil,
                "4,097 bytes")
        #expect(ReplyOfferClaim(wireVersion: 1, slot: ReplyWorld.slot, kind: .idle, minted: 0, expires: 1, pairing: world.pairing,
                                label: ReplyWorld.label, context: Array("\u{202E}".utf8), contextState: .suppressed,
                                signature: Data(count: 64)) == nil, "a suppressed context that is not empty")
    }

    /// A claim's bytes are bounded as it is made, before anything is hashed.
    @Test func aClaimIsBoundedBeforeAnythingIsHashed() {
        let pairing = [UInt8](repeating: 1, count: 32)
        let signature = Data(count: 64)
        func offer(slot: [UInt8] = ReplyWorld.slot, pairing: [UInt8] = pairing, label: [UInt8] = [], context: [UInt8] = [],
                   state: ReplyWire.ContextState = .shown, signature: Data = signature) -> ReplyOfferClaim? {
            ReplyOfferClaim(wireVersion: 1, slot: slot, kind: .idle, minted: 0, expires: 1, pairing: pairing, label: label, context: context,
                            contextState: state, signature: signature)
        }
        #expect(offer() != nil)
        #expect(offer(label: [UInt8](repeating: 0x61, count: 64)) != nil && offer(label: [UInt8](repeating: 0x61, count: 65)) == nil)
        #expect(offer(context: [UInt8](repeating: 0x61, count: 4_096)) != nil && offer(context: [UInt8](repeating: 0x61, count: 4_097)) == nil)
        for bad in [31, 33, 0] { #expect(offer(pairing: [UInt8](repeating: 1, count: bad)) == nil, "pairing \(bad)") }
        for bad in [63, 65, 0] { #expect(offer(signature: Data(count: bad)) == nil, "signature \(bad)") }
        #expect(offer(slot: [UInt8](repeating: 0, count: 16)) == nil && offer(slot: [UInt8](repeating: 1, count: 15)) == nil)
        #expect(offer(context: [0x61], state: .suppressed) == nil, "a suppressed context is empty")
        func status(reply: [UInt8], pairing: [UInt8] = pairing, signature: Data = signature) -> ReplyStatusClaim? {
            ReplyStatusClaim(wireVersion: 1, slot: ReplyWorld.slot, time: 1, pairing: pairing, code: .expired, reply: reply, signature: signature)
        }
        #expect(status(reply: []) != nil && status(reply: [UInt8](repeating: 2, count: 32)) != nil)
        for bad in [1, 31, 33] { #expect(status(reply: [UInt8](repeating: 2, count: bad)) == nil, "reply \(bad)") }
        #expect(status(reply: [], pairing: [UInt8](repeating: 1, count: 31)) == nil && status(reply: [], signature: Data(count: 63)) == nil)
    }

    // MARK: Statuses

    /// A status is verified only over its rebuilt message, for this pairing,
    /// at the wire's version, with a digest its code allows.
    @Test func aStatusIsVerifiedOnlyAsTheMacSignedIt() throws {
        let world = try ReplyWorld()
        let digest = [UInt8](repeating: 7, count: 32)
        for code in ReplyWire.StatusCode.allCases {
            for reply in [[], digest] where code.allowsReply(byteCount: reply.count) {
                let status = try #require(ReplyStatusCheck.verify(try world.status(code, reply: reply), with: world.mac), "\(code.token)")
                #expect(status.code == code && status.reply == reply && status.slot == ReplyWorld.slot)
            }
        }
        #expect(ReplyStatusCheck.verify(try world.status(.delivered, reply: digest, wireVersion: 2), with: world.mac) == nil)
        #expect(ReplyStatusCheck.verify(try world.status(.delivered, reply: digest, signature: Data(count: 64)), with: world.mac) == nil)
        let good = try world.status(.delivered, reply: digest)
        let moved = try #require(ReplyStatusClaim(wireVersion: 1, slot: ReplyWorld.otherSlot, time: good.time, pairing: good.pairing,
                                                  code: good.code, reply: good.reply, signature: good.signature))
        #expect(ReplyStatusCheck.verify(moved, with: world.mac) == nil, "another slot")
        let swapped = try #require(ReplyStatusClaim(wireVersion: 1, slot: good.slot, time: good.time, pairing: good.pairing,
                                                    code: .notDelivered, reply: good.reply, signature: good.signature))
        #expect(ReplyStatusCheck.verify(swapped, with: world.mac) == nil, "another code")
        let empty = try world.status(.delivered, reply: [], signature: good.signature)
        #expect(ReplyStatusCheck.verify(empty, with: world.mac) == nil, "a digest the code does not allow")
    }

    /// Delivered needs a verified `delivered` status carrying the digest of
    /// what this phone sent; a digest that is not the one sent ends the
    /// slot, never Delivered or Sent; a status with no digest says its code.
    @Test func theStatusWordsFollowTheSentDigest() throws {
        let world = try ReplyWorld()
        let sent = [UInt8](repeating: 7, count: 32)
        let other = [UInt8](repeating: 8, count: 32)
        let expected: [(ReplyWire.StatusCode, ReplyStatusWord)] = [(.delivered, .delivered), (.unconfirmed, .sentNotConfirmed),
                                                                    (.notDelivered, .notDelivered), (.answeredAtMac, .answeredAtMac),
                                                                    (.expired, .expired), (.withdrawn, .withdrawn)]
        for (code, word) in expected {
            let status = try #require(ReplyStatusCheck.verify(try world.status(code, reply: sent), with: world.mac))
            #expect(ReplyStatusWord.word(for: status, sent: sent) == word, "\(code.token)")
            #expect(ReplyStatusWord.word(for: status, sent: other) == .ended, "\(code.token), another digest")
            #expect(ReplyStatusWord.word(for: status, sent: nil) == .ended, "\(code.token), nothing sent")
        }
        for (code, word) in [(ReplyWire.StatusCode.refused, ReplyStatusWord.refused), (.expired, .expired), (.withdrawn, .withdrawn),
                             (.answeredAtMac, .answeredAtMac)] {
            let status = try #require(ReplyStatusCheck.verify(try world.status(code), with: world.mac))
            #expect(ReplyStatusWord.word(for: status, sent: nil) == word && ReplyStatusWord.word(for: status, sent: sent) == word)
        }
    }

    // MARK: Nothing printed

    /// Each reply value that holds a text, a context or a label describes,
    /// prints and reflects as its type's name alone.
    @Test func noTextContextOrLabelIsEverPrinted() throws {
        let world = try ReplyWorld()
        let context: [UInt8] = Array("Context words here".utf8)
        let label: [UInt8] = Array("labelword".utf8)
        let claim = try world.offer(label: label, context: context)
        let offer = try world.verified(claim)
        var composer = ReplyComposer()
        composer.edit("Reply words here")
        let reply = try #require(SignedReply(slot: ReplyWorld.slot, decided: Date(timeIntervalSince1970: 1), text: Array("Reply words here".utf8),
                                             textDigest: ReplySigner.textDigest(Array("Reply words here".utf8)), signature: Data(count: 64)))
        let held = ReplyBoard.Held(claim: claim, offer: offer, composer: composer, sent: reply.textDigest)
        let card = ReplyCard(id: "x", slot: ReplyWorld.slot, kind: .open(offer), composer: composer, canSend: true, write: .none, status: nil)
        // #416: an ended card, and what it keeps of the offer.
        let kept = ReplyCard.Ended(offer)
        #expect(kept.label == label && kept.labelText == "labelword", "vacuity: it holds the label")
        let ended = ReplyCard(id: "x", slot: ReplyWorld.slot, kind: .ended(kept), composer: nil, canSend: false, write: .none, status: .expired)
        let board = ReplyBoardTests.board(world)
        board.receive(ReplyClaims(offers: [claim], statuses: []))
        board.edit(ReplyWorld.slot, text: "Reply words here")
        for text in [String(describing: kept), String(reflecting: kept), "\(ended.kind)"] {
            #expect(!text.contains("labelword") && !text.contains("108, 97, 98"), "\(text)")
        }
        let values: [Any] = [claim, offer, composer, reply, held, card, ended, kept, board]
        for value in values {
            var dumped = ""
            dump(value, to: &dumped)
            for text in [String(describing: value), String(reflecting: value), "\(value)", dumped] {
                for secret in ["Context", "labelword", "Reply words", "67, 111, 110", "6c6162656c", "108, 97, 98"] {
                    #expect(!text.contains(secret), "\(type(of: value)) printed '\(secret)': \(text)")
                }
                let hex = reply.textDigest.prefix(6).map { String(format: "%02x", $0) }.joined()
                let decimal = reply.textDigest.prefix(4).map(String.init).joined(separator: ", ")
                #expect(!text.contains(hex) && !text.contains(decimal), "\(type(of: value)) printed a digest: \(text)")
            }
            #expect(Mirror(reflecting: value).children.isEmpty, "\(type(of: value)) reflects its parts")
        }
    }
}
