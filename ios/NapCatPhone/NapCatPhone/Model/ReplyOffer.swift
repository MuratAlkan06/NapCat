import CryptoKit
import Foundation
import NapCatWire

// F4.1 replies on the phone (#362): the offers and statuses the Mac signs,
// read as claims, and drawn or acted on only once the Mac's signature over
// the message rebuilt from them checks. Design: design/remote-approvals.md,
// "Replies on the iPhone".

/// A time as the reply records carry it: whole seconds from 1970 to 2^53,
/// the form a decision's time takes. nil for a fraction, a negative time or
/// a later one.
enum ReplyTime {
    static func seconds(_ date: Date) -> Int? {
        let seconds = date.timeIntervalSince1970
        guard seconds.isFinite, seconds >= 0, seconds <= DecisionSigner.latestDecidedAt, seconds == seconds.rounded(.down) else {
            return nil
        }
        return Int(seconds)
    }
}

/// An offer as its record holds it: a CLAIM. Nothing draws, answers or
/// signs anything of it: only the `VerifiedOffer` the offer check makes from
/// it (`ReplyOfferCheck`). Its bytes are held to their bounds as it is
/// made, before anything is hashed: a slot, a 32-byte pairing, a label of at
/// most 64 bytes, a context of at most 4,096 bytes (none when it is
/// suppressed) and a 64-byte signature. It describes, prints and reflects as
/// its type's name alone.
struct ReplyOfferClaim: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let wireVersion: Int
    /// The slot, from the record's name alone.
    let slot: [UInt8]
    let kind: ReplyWire.OfferKind
    /// When the Mac minted the offer: unix seconds on the Mac's clock.
    let minted: Int
    /// When the offer ends: unix seconds on the Mac's clock.
    let expires: Int
    /// The pairing digest the offer names.
    let pairing: [UInt8]
    let label: [UInt8]
    /// The context's bytes.
    let contextBytes: [UInt8]
    let contextState: ReplyWire.ContextState
    let signature: Data

    /// nil for a value outside its bound.
    init?(wireVersion: Int, slot: [UInt8], kind: ReplyWire.OfferKind, minted: Int, expires: Int, pairing: [UInt8], label: [UInt8],
          context: [UInt8], contextState: ReplyWire.ContextState, signature: Data) {
        guard ReplyWire.isSlot(slot), pairing.count == ApprovalSigning.digestByteCount, label.count <= ApprovalProjectLabel.maxByteCount,
              context.count <= ReplyTextPolicy.maxShownContextByteCount, contextState != .suppressed || context.isEmpty,
              signature.count == ApprovalSigning.signatureByteCount else { return nil }
        self.wireVersion = wireVersion
        self.slot = slot
        self.kind = kind
        self.minted = minted
        self.expires = expires
        self.pairing = pairing
        self.label = label
        self.contextBytes = context
        self.contextState = contextState
        self.signature = signature
    }

    /// The offer message this claim's fields rebuild, and the shown digest
    /// in it: SHA-256 of the shown input over the label, the context and its
    /// state exactly as read; then the offer message over the wire's version
    /// (the constant, never the record's), the claim's pairing, the slot,
    /// the kind, the two times and that digest. nil when a builder refuses.
    var rebuilt: (message: [UInt8], shown: [UInt8])? {
        guard let input = ReplySigning.offerShownInput(label: label, context: contextBytes, contextState: contextState) else { return nil }
        let shown: [UInt8] = Array(SHA256.hash(data: input))
        guard let message = ReplySigning.offerMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing, slot: slot, kind: kind,
                                                      minted: minted, expires: expires, shown: shown) else { return nil }
        return (message, shown)
    }

    var description: String { "ReplyOfferClaim(redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// A status as its record holds it: a CLAIM, until the status check
/// (`ReplyStatusCheck`) has verified the Mac's signature over the message
/// rebuilt from it. Its bytes are held to their bounds as it is made: a
/// slot, a 32-byte pairing, a reply digest of 32 bytes or none, and a
/// 64-byte signature.
struct ReplyStatusClaim: Equatable, Sendable {
    let wireVersion: Int
    /// The slot, from the record's name alone.
    let slot: [UInt8]
    /// When the Mac ended the offer: unix seconds on the Mac's clock.
    let time: Int
    let pairing: [UInt8]
    let code: ReplyWire.StatusCode
    /// The SHA-256 of the reply the offer took, or no bytes.
    let reply: [UInt8]
    let signature: Data

    /// nil for a value outside its bound.
    init?(wireVersion: Int, slot: [UInt8], time: Int, pairing: [UInt8], code: ReplyWire.StatusCode, reply: [UInt8], signature: Data) {
        guard ReplyWire.isSlot(slot), pairing.count == ApprovalSigning.digestByteCount,
              reply.isEmpty || reply.count == ApprovalSigning.digestByteCount,
              signature.count == ApprovalSigning.signatureByteCount else { return nil }
        self.wireVersion = wireVersion
        self.slot = slot
        self.time = time
        self.pairing = pairing
        self.code = code
        self.reply = reply
        self.signature = signature
    }

    /// The status message this claim's fields rebuild: the wire's version
    /// (the constant), the claim's pairing, the slot, the code, the time and
    /// the reply digest. nil when the builder refuses (a digest the code
    /// does not allow among them).
    var rebuilt: [UInt8]? {
        ReplySigning.statusMessage(wireVersion: ReplyWire.wireVersion, pairing: pairing, slot: slot, code: code, time: time,
                                   replyDigest: reply)
    }
}

/// An offer the Mac signed for this pairing, as the offer check verified it:
/// the only offer anything draws or answers, and the only thing the reply
/// signer reads. Built in this file alone, by `ReplyOfferCheck.verify`, from
/// the check's `MacVerified` and the claim, only when the message rebuilt
/// from that claim is the verified message and the claim's pairing is the
/// verified pairing. It describes, prints and reflects as its type's name
/// alone.
struct VerifiedOffer: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let slot: [UInt8]
    let minted: Int
    let expires: Int
    /// This phone's own pairing digest, as the check verified it.
    let pairing: [UInt8]
    let label: [UInt8]
    /// The context's bytes.
    let contextBytes: [UInt8]
    let contextState: ReplyWire.ContextState
    /// The offer's `shown`: the digest of the label, the context and its
    /// state as read, which a reply to it signs.
    let shown: [UInt8]

    fileprivate init?(_ verified: MacVerified, _ claim: ReplyOfferClaim) {
        guard let rebuilt = claim.rebuilt, rebuilt.message == verified.message, claim.pairing == verified.pairing else { return nil }
        slot = claim.slot
        minted = claim.minted
        expires = claim.expires
        pairing = claim.pairing
        label = claim.label
        contextBytes = claim.contextBytes
        contextState = claim.contextState
        shown = rebuilt.shown
    }

    /// When the offer ends, on this phone's clock.
    var expiresAt: Date { Date(timeIntervalSince1970: TimeInterval(expires)) }

    /// When the Mac minted it.
    var mintedAt: Date { Date(timeIntervalSince1970: TimeInterval(minted)) }

    /// The label as drawn: its bytes are ASCII the label rule admits (the
    /// board holds no other offer).
    var labelText: String { String(decoding: label, as: UTF8.self) }

    /// The context as drawn: its bytes are UTF-8 the drawn context's rule
    /// accepts (the board holds no other offer).
    var contextText: String { String(decoding: contextBytes, as: UTF8.self) }

    var description: String { "VerifiedOffer(redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// A status the Mac signed for this pairing, as the status check verified
/// it: the only status anything shows. Built in this file alone, by
/// `ReplyStatusCheck.verify`, only when the message rebuilt from the claim
/// is the verified message, the claim's pairing is the verified pairing,
/// and its code allows its reply digest's length.
struct VerifiedStatus: Equatable, Sendable {
    let slot: [UInt8]
    let time: Int
    let code: ReplyWire.StatusCode
    /// The SHA-256 of the reply the offer took, or no bytes.
    let reply: [UInt8]

    fileprivate init?(_ verified: MacVerified, _ claim: ReplyStatusClaim) {
        guard let rebuilt = claim.rebuilt, rebuilt == verified.message, claim.pairing == verified.pairing,
              claim.code.allowsReply(byteCount: claim.reply.count) else { return nil }
        slot = claim.slot
        time = claim.time
        code = claim.code
        reply = claim.reply
    }
}

/// THE offer check (#362): rebuild, then check. The message is rebuilt from
/// the claim (`ReplyOfferClaim.rebuilt`), and the Mac-signature check gets
/// that message and the claim's own pairing, the value the message was
/// built with, and nothing else; the check compares that pairing with this
/// phone's own digest, read from the keyring at that moment, so a verified
/// offer is one built from this phone's own pairing. No other site reads
/// the pinned pairing. (Lint-locked: the check is called here and in the
/// status check alone.)
@MainActor
enum ReplyOfferCheck {
    /// Why an offer is not drawn, in the order the check takes them.
    enum Refusal: String, Error, CaseIterable, Sendable {
        /// Another wire version.
        case wireVersion
        /// A life of none, or longer than the cap.
        case lifetime
        /// The Mac's signature does not check over the rebuilt message, or
        /// names another pairing.
        case unverified
        /// A label that is not ASCII the label rule admits.
        case label
        /// A context the drawn context's rule refuses.
        case shownContext
    }

    /// `claim`, verified: the Mac's signature over the message rebuilt from
    /// it, for this phone's own pairing. nil otherwise.
    static func verify(_ claim: ReplyOfferClaim, with mac: MacSignature) -> VerifiedOffer? {
        guard let rebuilt = claim.rebuilt,
              let verified = mac.check(rebuilt.message, signature: claim.signature, pairing: claim.pairing) else { return nil }
        return VerifiedOffer(verified, claim)
    }

    /// The offer the board may draw, or the first reason it may not: the
    /// wire version; the kind (every kind decided here, so a new one does
    /// not compile until it is); a life the phone accepts; the Mac's
    /// signature (`verify`); a label that is ASCII the label rule admits; a
    /// context the drawn context's rule accepts. Not drawn means not
    /// answerable. The phone's clock before `expires` is read by the board,
    /// at each draw and before a signature.
    static func drawable(_ claim: ReplyOfferClaim, with mac: MacSignature) -> Result<VerifiedOffer, Refusal> {
        guard claim.wireVersion == ReplyWire.wireVersion else { return .failure(.wireVersion) }
        switch claim.kind {
        case .idle: break
        }
        guard ReplyWire.isOfferLifetimeValid(minted: claim.minted, expires: claim.expires) else { return .failure(.lifetime) }
        guard let offer = verify(claim, with: mac) else { return .failure(.unverified) }
        guard offer.label.allSatisfy({ $0 < 0x80 }), ApprovalProjectLabel.admitsOnTheWire(offer.labelText) else { return .failure(.label) }
        guard ReplyTextPolicy.shownContextRefusal(offer.contextBytes) == nil else { return .failure(.shownContext) }
        return .success(offer)
    }
}

/// THE status check (#362): rebuild, then check, as the offer's. Another
/// wire version is refused first.
@MainActor
enum ReplyStatusCheck {
    /// `claim`, verified; nil otherwise.
    static func verify(_ claim: ReplyStatusClaim, with mac: MacSignature) -> VerifiedStatus? {
        guard claim.wireVersion == ReplyWire.wireVersion, let rebuilt = claim.rebuilt,
              let verified = mac.check(rebuilt, signature: claim.signature, pairing: claim.pairing) else { return nil }
        return VerifiedStatus(verified, claim)
    }
}
