import CryptoKit
import Foundation

// F4 replies: the Mac's reply verifier. Unwired: nothing in the app builds
// its terms, reads a reply record or applies a result yet.
//
// THE ONE PLACE a reply record's reading becomes a reply the table may
// prepare (lint-locked: this file builds `VerifiedReply` once, after the
// signature check, and no other source can build one). A reading is a
// claim. It counts only when the paired phone's key signed exactly the
// reply message the Mac rebuilds from its own pairing digest, the slot, its
// own SHA-256 of the bytes it received, the decision time, and the digest
// of what its own offer showed for that slot, which it holds while the slot
// is open.
//
// The checks run in a fixed order and the first failure wins: the paired
// key; the claim's shape (a known kind, a whole-second decision time, a
// 64-byte signature before any cryptography, the wire version, the slot's
// one spelling); an open slot with that ID; the text policy (a text the
// policy refuses is refused, never repaired); the signature. A reply that
// does not verify is audited with a closed code (`reply.unverified.<reason>`)
// and counts for nothing: the table counts it against its slot, never
// prepares the slot for it, and ends an open slot as refused at the third.
//
// The reply wire's builders and tables (the wire version, the closed list of
// kinds, the text policy, the pairing digest and the message) are handed in
// as `ReplyWireTerms`; nothing in the app builds terms yet.
//
// SOFTWARE KEYS ONLY: the paired key comes from the slot through
// `PairedSignature`, read at each verification and kept nowhere; this file
// names nothing of the Secure Enclave, biometrics, the keychain's calls or
// iCloud. UNPRIVILEGED — no sudo, no privileged command, no subprocess.

/// A reply record's fields exactly as decoded, before any check: every one
/// of them is the writer's claim.
struct ReplyEvidence: Sendable {
    let wireVersion: Int
    /// The slot as the record's name spells it.
    let slot: String
    let kind: String
    /// The reply's exact bytes, as received: never normalised.
    let text: [UInt8]
    /// The `decided` field (the phone writes whole seconds).
    let decided: Date
    /// ECDSA P-256 in its raw form (r, then s).
    let signature: Data
}

/// The signed fields of one reply message, in their canonical order, as
/// the Mac rebuilds them.
struct ReplySignedFields: Equatable, Sendable {
    let wireVersion: Int
    /// The Mac's own pairing digest.
    let pairing: [UInt8]
    /// The slot's 16 raw bytes.
    let slot: [UInt8]
    let kind: String
    /// SHA-256 of the exact bytes received.
    let textDigest: [UInt8]
    let decided: Int
    /// The digest of what the offer showed, the Mac's own.
    let shown: [UInt8]
}

/// What the reply wire fixes, handed to the verifier.
struct ReplyWireTerms: Sendable {
    let wireVersion: Int
    /// The closed list of kinds, compared byte for byte.
    let kinds: [String]
    /// Whether the text policy refuses these bytes.
    let textRefused: @Sendable ([UInt8]) -> Bool
    /// The pairing digest of the pairing the slot holds.
    let pairing: @Sendable (PairedPhone) -> [UInt8]
    /// The canonical reply message; nil for a field outside its form.
    let message: @Sendable (ReplySignedFields) -> [UInt8]?
}

/// Why a reply did not verify: the closed audit vocabulary,
/// `reply.unverified.<rawValue>`.
enum ReplyUnverifiedReason: String, CaseIterable, Sendable {
    /// The slot reads no live pairing, so nothing can verify.
    case noPairedKey
    /// The kind is not exactly one of the wire's.
    case unknownKind
    /// The decision time is negative, not finite, or past 2^53 seconds.
    case decidedOutOfRange
    /// The decision time is not a whole second.
    case fractionalDecided
    /// The signature is not exactly 64 bytes.
    case signatureLength
    case wrongWireVersion
    /// The slot is not exactly 32 lowercase hex digits, or is zero.
    case malformedSlot
    /// The Mac holds no open slot with this ID.
    case noOpenSlot
    /// The text policy refuses the text.
    case textRefused
    /// The signature does not verify over the rebuilt message: another key,
    /// a forgery, or any changed field.
    case signatureInvalid
}

/// A reply the paired phone signed for an open slot, over exactly these
/// bytes: built by the verifier alone, after its signature check.
struct VerifiedReply: Equatable, Sendable {
    let slot: ReplySlotID
    let text: [UInt8]
    /// SHA-256 of `text`, as the Mac computed it.
    let textDigest: [UInt8]

    fileprivate init(slot: ReplySlotID, text: [UInt8], textDigest: [UInt8]) {
        self.slot = slot
        self.text = text
        self.textDigest = textDigest
    }
}

/// What the verifier made of one reply.
enum ReplyVerification: Equatable, Sendable {
    case accepted(VerifiedReply)
    case refused(ReplyUnverifiedReason)
}

/// One audit line: the slot's random ID when the claim spells one, and the
/// closed code. Never a text, a key or a signature.
struct ReplyVerifierAudit: Equatable, Sendable {
    let slot: ReplySlotID?
    let reason: ReplyUnverifiedReason

    var code: String { (slot.map { "slot=\($0.hex) " } ?? "") + "reply.unverified." + reason.rawValue }
}

enum ReplyVerifier {
    /// The latest decision time a Double still holds as an exact whole
    /// number of seconds (2^53).
    static let latestDecided: TimeInterval = 9_007_199_254_740_992
    static let signatureByteCount = 64

    /// THE verification: the paired key is the one the slot holds NOW, read
    /// at this verification and never kept. A refusal is audited by its code
    /// and counts for nothing.
    static func verify(_ evidence: ReplyEvidence, slot: ReplyOpenSlot?, keys: PairedKeyStore, terms: ReplyWireTerms,
                       audit: (ReplyVerifierAudit) -> Void) -> ReplyVerification {
        let paired = PairedSignature.paired(keys)
        let result = checks(of: evidence, slot: slot, paired: paired, terms: terms)
        if case .refused(let reason) = result {
            audit(ReplyVerifierAudit(slot: ReplySlotID(hex: evidence.slot), reason: reason))
        }
        return result
    }

    /// The checks, in order: the first failure wins.
    static func checks(of evidence: ReplyEvidence, slot: ReplyOpenSlot?, paired: PairedSignature.Paired?,
                       terms: ReplyWireTerms) -> ReplyVerification {
        guard let paired else { return .refused(.noPairedKey) }
        guard terms.kinds.contains(where: { $0.utf8.elementsEqual(evidence.kind.utf8) }) else { return .refused(.unknownKind) }
        let seconds = evidence.decided.timeIntervalSince1970
        guard seconds.isFinite, seconds >= 0, seconds <= latestDecided else { return .refused(.decidedOutOfRange) }
        guard seconds == seconds.rounded(.towardZero) else { return .refused(.fractionalDecided) }
        guard evidence.signature.count == signatureByteCount else { return .refused(.signatureLength) }
        guard evidence.wireVersion == terms.wireVersion else { return .refused(.wrongWireVersion) }
        guard let id = ReplySlotID(hex: evidence.slot) else { return .refused(.malformedSlot) }
        guard let slot, slot.id == id else { return .refused(.noOpenSlot) }
        guard !terms.textRefused(evidence.text) else { return .refused(.textRefused) }
        let textDigest = Array(SHA256.hash(data: evidence.text))
        let fields = ReplySignedFields(wireVersion: evidence.wireVersion, pairing: terms.pairing(paired.phone), slot: id.bytes,
                                       kind: evidence.kind, textDigest: textDigest, decided: Int(seconds), shown: slot.shown)
        guard let message = terms.message(fields),
              let signature = try? P256.Signing.ECDSASignature(rawRepresentation: evidence.signature) else {
            return .refused(.signatureInvalid)
        }
        guard PairedSignature.isValid(signature, over: message, by: paired.key) else {
            return .refused(.signatureInvalid)
        }
        return .accepted(VerifiedReply(slot: id, text: evidence.text, textDigest: textDigest))
    }
}
