import CryptoKit
import Foundation
import NapCatWire
import os

// #355 (Refs #161): the Mac's signing rule under pairing v2. Design:
// design/remote-approvals.md, "Pairing v2".
//
// Under pairing v2 the Mac has a signing key of its own, one per pairing: a
// P-256 key the Secure Enclave made, kept only as the block the enclave hands
// back (`MacKeyBlock`), which only this Mac's enclave can use. The enclave is
// reached through one seam (`MacEnclave`); its one live conformer,
// `MacEnclaveSigner`, is the only file that names the enclave.
//
// THE SIGNING RULE (`MacSigner.sign`): at each signature the slot is read
// fresh, through its signer-only read (`PairedKeyStore.macKeyRead()`, the
// same single item read that decides `.paired`); the reading must be
// `.paired` (the live marker names the item); the key is restored from the
// block that item holds; its public half must equal the stored Mac key; then
// it signs, and nothing is kept. Any other reading signs nothing and logs a
// closed code.
//
// TYPED MESSAGES ONLY: the signer signs a `MacSignable`, whose bytes come
// from a wire builder (`PairingV2`, `ReplySigning`), never bytes handed in.
// The self-test's signature never leaves the Mac; an offer's and a status's
// are written with their records.
//
// REPLIES (#371): an offer and a status are signed by the signer's own two
// entries alone (`signOffer`, `signStatus`), each called on one line of the
// reply sources (lint-locked). Each reads the slot ONCE, through the same
// signer-only read;
// on `.paired` alone it takes the pairing digest from the two public keys
// that same read holds (`SlotPairing`, made here alone: no caller hands a
// pairing, a key or a digest in); signs the wire's message of exactly the
// values through the one signing path; and only then builds the signed
// value (`SignedReplyOffer`, `SignedReplyStatus`), one site each, through an
// initializer private to this file, after it checked every value against
// its bound. The record builders take those values alone.
//
// THE BLOCK is never a member of a published, `Equatable` or printable value:
// the types that hold it print, debug-print, dump and reflect as a fixed word
// (PairingStructureTests), and none is `Equatable`, `Hashable` or `Codable`.
// UNPRIVILEGED — no sudo, no subprocess.

/// The Mac's per-pairing signing key, as the Secure Enclave's block of it,
/// with the public half it was made with.
struct MacKeyBlock: Sendable {
    /// The enclave's block: only this Mac's enclave can use it.
    let enclaveBlock: [UInt8]
    /// The key's public half, x9.63, 65 bytes (the Mac key the phone pins).
    let macKey: [UInt8]

    /// Whether the block's size is inside the pairing item's bound (1 to
    /// `PairedKeyStore.maxMacKeyBlockByteCount` bytes).
    var isWithinBound: Bool { (1...PairedKeyStore.maxMacKeyBlockByteCount).contains(enclaveBlock.count) }
}

/// What the signer's read of the slot found: on `.paired` alone, the Mac key
/// block that same item read holds, and the paired phone it holds (#371: the
/// two public keys a reply message's pairing digest is taken over);
/// otherwise the reading, under which nothing is signed.
enum MacKeyRead: Sendable {
    case paired(MacKeyBlock, PairedPhone)
    case unsigned(PairedPhoneRead)
}

/// A key the enclave restored from its block: its public half, and its
/// signature (ECDSA P-256 over SHA-256, raw: r then s) over a message. Held
/// for one signature, then dropped.
struct RestoredMacKey {
    let publicKey: [UInt8]
    let sign: ([UInt8]) -> [UInt8]?
}

/// THE seam over the Secure Enclave: make a key, restore one from its block.
/// The app's one conformer is `MacEnclaveSigner`; tests play the enclave with
/// software keys and never reach it.
protocol MacEnclave: Sendable {
    /// A new key under the pairing key's access control: its block and its
    /// public half. nil when this Mac has no enclave, or it refused.
    func makeKey() -> MacKeyBlock?
    /// The key `block` holds; nil when the enclave refused the block.
    func restore(_ block: MacKeyBlock) -> RestoredMacKey?
}

/// What the Mac signs: typed, each kind's bytes from a wire builder.
enum MacSignable: Sendable {
    /// The self-test: a fresh 32-byte nonce from the system's random source,
    /// never the pairing's own nonce. Never written anywhere.
    case selfTest(nonce: [UInt8])
    /// #371: an offer, under the pairing digest of the signer's own read of
    /// the slot.
    case offer(ReplyOfferTerms, SlotPairing)
    /// #371: a status, under the pairing digest of the signer's own read of
    /// the slot.
    case status(ReplyStatusTerms, SlotPairing)

    /// The bytes to sign; nil when the builder refuses the value. A reply
    /// message names the wire's own version.
    var message: [UInt8]? {
        switch self {
        case .selfTest(let nonce): return PairingV2.selfTestMessage(nonce: nonce)
        case .offer(let terms, let pairing):
            return ReplySigning.offerMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing.digest, slot: terms.slot.bytes,
                                             kind: terms.kind, minted: terms.minted, expires: terms.expires, shown: terms.shown.digest)
        case .status(let terms, let pairing):
            return ReplySigning.statusMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing.digest, slot: terms.slot.bytes,
                                              code: terms.code, time: terms.time, replyDigest: terms.reply)
        }
    }
}

/// Why nothing was signed: a closed set, the log's `signer.refused.<code>`.
enum MacSignerRefusal: String, CaseIterable, Sendable {
    /// No item is stored.
    case noPairing
    /// The keychain refused, or the item is not a pairing this build reads.
    case unreadable
    /// An outstanding Unpair holds the item.
    case unpairOutstanding
    /// No live marker names the item.
    case notLive
    /// The builder refused the message.
    case messageRefused
    /// The enclave refused the stored block.
    case restoreRefused
    /// The restored key's public half is not the stored Mac key.
    case keyMismatch
    /// The enclave did not sign, or answered with no 64-byte signature.
    case signatureRefused

    var code: String { "signer.refused." + rawValue }
}

/// What one signature came to.
enum MacSigning: Equatable, Sendable {
    /// The signature, raw (r then s), 64 bytes.
    case signed([UInt8])
    case refused(MacSignerRefusal)
}

/// #371: what signing an offer or a status came to: the signed value, or why
/// nothing was signed.
enum MacSigned<Value: Sendable>: Sendable {
    case signed(Value)
    case refused(MacSignerRefusal)
}

/// The Mac's signer over the app's one slot and the enclave seam. Keeps no
/// key, no block and no reading between signatures.
struct MacSigner: Sendable {
    private let keys: PairedKeyStore
    private let enclave: any MacEnclave
    private let audit: @Sendable (MacSignerRefusal) -> Void

    init(keys: PairedKeyStore, enclave: any MacEnclave, audit: @escaping @Sendable (MacSignerRefusal) -> Void = MacSignerLog.record) {
        self.keys = keys
        self.enclave = enclave
        self.audit = audit
    }

    /// THE signature: the slot read now, through its signer-only read;
    /// `.paired` alone signs, through the one signing path. A refusal is
    /// logged by its code.
    func sign(_ signable: MacSignable) -> MacSigning {
        let outcome: MacSigning = switch keys.macKeyRead() {
        case .paired(let block, _): Self.signature(of: signable, with: block, enclave: enclave)
        case .unsigned(let reading): .refused(Self.refusal(reading))
        }
        if case .refused(let refusal) = outcome { audit(refusal) }
        return outcome
    }

    /// #371, THE offer's signature: the slot read once, through its
    /// signer-only read; on `.paired` alone, the pairing digest of the two
    /// keys that same read holds, then the signed offer (`offer`). The
    /// caller hands in no pairing, key or digest. A refusal is logged by its
    /// code.
    func signOffer(_ terms: ReplyOfferTerms) -> MacSigned<SignedReplyOffer> {
        let outcome: MacSigned<SignedReplyOffer> = switch keys.macKeyRead() {
        case .paired(let block, let phone): Self.offer(terms, under: SlotPairing(phone), with: block, enclave: enclave)
        case .unsigned(let reading): .refused(Self.refusal(reading))
        }
        if case .refused(let refusal) = outcome { audit(refusal) }
        return outcome
    }

    /// #371, THE status's signature: as the offer's, over a status.
    func signStatus(_ terms: ReplyStatusTerms) -> MacSigned<SignedReplyStatus> {
        let outcome: MacSigned<SignedReplyStatus> = switch keys.macKeyRead() {
        case .paired(let block, let phone): Self.status(terms, under: SlotPairing(phone), with: block, enclave: enclave)
        case .unsigned(let reading): .refused(Self.refusal(reading))
        }
        if case .refused(let refusal) = outcome { audit(refusal) }
        return outcome
    }

    /// The offer under one read's pairing: its values checked against their
    /// bounds first (a value off its bound is refused as a message, and the
    /// enclave is not asked); its message signed through the one signing
    /// path; then the signed offer, built with that signature, here alone.
    private static func offer(_ terms: ReplyOfferTerms, under pairing: SlotPairing?, with block: MacKeyBlock,
                              enclave: any MacEnclave) -> MacSigned<SignedReplyOffer> {
        guard let pairing, SignedReplyOffer.fits(terms, pairing: pairing) else { return .refused(.messageRefused) }
        switch signature(of: .offer(terms, pairing), with: block, enclave: enclave) {
        case .signed(let signature):
            guard let offer = SignedReplyOffer(terms, pairing: pairing, signature: signature) else { return .refused(.signatureRefused) }
            return .signed(offer)
        case .refused(let refusal):
            return .refused(refusal)
        }
    }

    /// The status under one read's pairing: as the offer's.
    private static func status(_ terms: ReplyStatusTerms, under pairing: SlotPairing?, with block: MacKeyBlock,
                               enclave: any MacEnclave) -> MacSigned<SignedReplyStatus> {
        guard let pairing, SignedReplyStatus.fits(terms, pairing: pairing) else { return .refused(.messageRefused) }
        switch signature(of: .status(terms, pairing), with: block, enclave: enclave) {
        case .signed(let signature):
            guard let status = SignedReplyStatus(terms, pairing: pairing, signature: signature) else { return .refused(.signatureRefused) }
            return .signed(status)
        case .refused(let refusal):
            return .refused(refusal)
        }
    }

    /// The one signing path: the typed message's bytes, the key restored
    /// from `block`, its public half equal to the block's Mac key, then the
    /// signature. Nothing is kept.
    static func signature(of signable: MacSignable, with block: MacKeyBlock, enclave: any MacEnclave) -> MacSigning {
        guard let message = signable.message else { return .refused(.messageRefused) }
        guard let key = enclave.restore(block) else { return .refused(.restoreRefused) }
        guard key.publicKey == block.macKey else { return .refused(.keyMismatch) }
        guard let signature = key.sign(message), signature.count == ApprovalSigning.signatureByteCount else {
            return .refused(.signatureRefused)
        }
        return .signed(signature)
    }

    /// The self-test: the self-test message over `nonce`, signed through the
    /// one signing path and checked with the block's own Mac key, a P-256
    /// point. The signature is checked, then dropped: never stored, logged
    /// or sent.
    static func selfTest(_ block: MacKeyBlock, nonce: [UInt8], enclave: any MacEnclave) -> Bool {
        guard case .signed(let signature) = signature(of: .selfTest(nonce: nonce), with: block, enclave: enclave),
              let message = MacSignable.selfTest(nonce: nonce).message,
              let key = try? P256.Signing.PublicKey(x963Representation: block.macKey),
              let parsed = try? P256.Signing.ECDSASignature(rawRepresentation: signature) else { return false }
        return key.isValidSignature(parsed, for: SHA256.hash(data: message))
    }

    /// The closed code of a reading that signs nothing.
    static func refusal(_ reading: PairedPhoneRead) -> MacSignerRefusal {
        switch reading {
        case .paired, .notPaired: return .noPairing
        case .unreadable: return .unreadable
        case .unpairOutstanding: return .unpairOutstanding
        case .notLive: return .notLive
        }
    }
}

/// The signer's log lines: closed codes only (`MacSignerRefusal.code`),
/// never a key, a block, a message or a signature.
enum MacSignerLog {
    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "pairing")

    static func record(_ refusal: MacSignerRefusal) {
        logger.notice("\(refusal.code, privacy: .public)")
    }
}

// MARK: - Replies: the values the Mac signs (#371)

/// The pairing digest a reply message names: SHA-256 of pairing v2's digest
/// input over the two public keys ONE read of the slot holds, the phone's
/// key first, then the Mac's own pairing key; all 32 bytes, as the reply
/// verifier takes it. Made in this file alone, from the signer's own read.
struct SlotPairing: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let digest: [UInt8]

    /// nil when pairing v2's digest input refuses the two keys.
    fileprivate init?(_ phone: PairedPhone) {
        guard let input = PairingV2.pairingDigestInput(phoneKey: phone.publicKey, macKey: phone.macKey) else { return nil }
        digest = Array(SHA256.hash(data: input))
    }

    var description: String { "SlotPairing" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// An offer as its caller hands it to the signer: the slot, the kind, the
/// two times, whole seconds on the Mac's clock, and what the offer shows,
/// as the gate built it. No pairing: the signer takes it from its own read.
struct ReplyOfferTerms: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let slot: ReplySlotID
    let kind: ReplyWire.OfferKind
    let minted: Int
    let expires: Int
    let shown: ReplyOfferShown

    var description: String { "ReplyOfferTerms" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// A status as its caller hands it to the signer: the slot, the code, the
/// time, whole seconds on the Mac's clock, and the SHA-256 of the reply the
/// offer took, or no bytes. No pairing: the signer takes it from its own
/// read.
struct ReplyStatusTerms: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let slot: ReplySlotID
    let code: ReplyWire.StatusCode
    let time: Int
    let reply: [UInt8]

    var description: String { "ReplyStatusTerms" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// An offer the Mac signed: exactly the values its record carries. Built
/// here alone, at one site (`MacSigner.offer`), only after the Mac's
/// signature over the offer message of exactly these values, through an
/// initializer private to this file that checks each against its bound
/// again. Not `Codable`; it prints and reflects as its type's name alone.
struct SignedReplyOffer: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let slot: ReplySlotID
    let kind: ReplyWire.OfferKind
    /// Whole seconds since 1970 on the Mac's clock.
    let minted: Int
    /// Whole seconds since 1970 on the Mac's clock.
    let expires: Int
    /// The pairing digest of both keys, from the signer's own read.
    let pairing: [UInt8]
    /// The label's bytes; empty: none.
    let label: [UInt8]
    /// The context's bytes; empty: none.
    let context: [UInt8]
    let contextState: ReplyWire.ContextState
    /// The shown digest the signed message names: SHA-256 of the shown
    /// input over exactly `label`, `context` and `contextState`.
    let shown: [UInt8]
    /// The Mac's signature, raw (r then s), 64 bytes.
    let signature: [UInt8]

    /// Whether an offer of these values may be signed and written: a
    /// pairing of 32 bytes; a label the gate keeps (ASCII the label rule
    /// admits, at most 64 bytes) or none; a context of at most the drawn
    /// context's byte cap, and none when it is suppressed; a life the phone
    /// accepts (`ReplyWire.isOfferLifetimeValid`); both times whole seconds
    /// from 0 to 2^53.
    static func fits(pairing: [UInt8], label: [UInt8], context: [UInt8], contextState: ReplyWire.ContextState, minted: Int,
                     expires: Int) -> Bool {
        pairing.count == ApprovalSigning.digestByteCount && ReplyOfferContext.keeps(label: label)
            && context.count <= ReplyTextPolicy.maxShownContextByteCount && (contextState != .suppressed || context.isEmpty)
            && ReplyWire.isOfferLifetimeValid(minted: minted, expires: expires) && expires <= ReplyClock.latestWall
    }

    /// `fits` over `terms` under `pairing`, and the shown digest the
    /// message names taken over exactly the label, the context and the
    /// state the record carries.
    static func fits(_ terms: ReplyOfferTerms, pairing: SlotPairing) -> Bool {
        let shown: ReplyOfferShown = terms.shown
        guard let input = ReplySigning.offerShownInput(label: shown.label, context: shown.context, contextState: shown.contextState),
              Array(SHA256.hash(data: input)) == shown.digest else { return false }
        return fits(pairing: pairing.digest, label: shown.label, context: shown.context, contextState: shown.contextState,
                    minted: terms.minted, expires: terms.expires)
    }

    /// nil for values off their bound, or a signature that is not 64 bytes.
    fileprivate init?(_ terms: ReplyOfferTerms, pairing: SlotPairing, signature: [UInt8]) {
        guard Self.fits(terms, pairing: pairing), signature.count == ApprovalSigning.signatureByteCount else { return nil }
        slot = terms.slot
        kind = terms.kind
        minted = terms.minted
        expires = terms.expires
        self.pairing = pairing.digest
        label = terms.shown.label
        context = terms.shown.context
        contextState = terms.shown.contextState
        shown = terms.shown.digest
        self.signature = signature
    }

    var description: String { "SignedReplyOffer" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// A status the Mac signed: exactly the values its record carries. Built
/// here alone, at one site (`MacSigner.status`), only after the Mac's
/// signature over the status message of exactly these values, through an
/// initializer private to this file that checks each against its bound
/// again. Not `Codable`; it prints and reflects as its type's name alone.
struct SignedReplyStatus: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let slot: ReplySlotID
    /// Whole seconds since 1970 on the Mac's clock.
    let time: Int
    /// The pairing digest of both keys, from the signer's own read.
    let pairing: [UInt8]
    let code: ReplyWire.StatusCode
    /// The SHA-256 of the reply the offer took; empty: none.
    let reply: [UInt8]
    /// The Mac's signature, raw (r then s), 64 bytes.
    let signature: [UInt8]

    /// Whether a status of these values may be signed and written: a
    /// pairing of 32 bytes; a reply digest exactly as its code allows
    /// (`ReplyWire.StatusCode.allowsReply`); a time of whole seconds from 0
    /// to 2^53.
    static func fits(pairing: [UInt8], code: ReplyWire.StatusCode, time: Int, reply: [UInt8]) -> Bool {
        pairing.count == ApprovalSigning.digestByteCount && code.allowsReply(byteCount: reply.count) && time >= 0
            && time <= ReplyClock.latestWall
    }

    /// `fits` over `terms` under `pairing`.
    static func fits(_ terms: ReplyStatusTerms, pairing: SlotPairing) -> Bool {
        fits(pairing: pairing.digest, code: terms.code, time: terms.time, reply: terms.reply)
    }

    /// nil for values off their bound, or a signature that is not 64 bytes.
    fileprivate init?(_ terms: ReplyStatusTerms, pairing: SlotPairing, signature: [UInt8]) {
        guard Self.fits(terms, pairing: pairing), signature.count == ApprovalSigning.signatureByteCount else { return nil }
        slot = terms.slot
        time = terms.time
        self.pairing = pairing.digest
        code = terms.code
        reply = terms.reply
        self.signature = signature
    }

    var description: String { "SignedReplyStatus" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

// MARK: - Never printed, dumped or reflected

/// The values that hold the block, or a key restored from it, print,
/// debug-print, dump and reflect as a fixed word and nothing more
/// (PairingStructureTests).
extension MacKeyBlock: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String { "mac key block (redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

extension MacKeyRead: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String { "mac key read (redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .enum) }
}

extension RestoredMacKey: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String { "restored mac key (redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
