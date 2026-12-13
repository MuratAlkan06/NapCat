import CryptoKit
import Foundation
import NapCatWire

/// THE one place a reply is signed (#362). Design:
/// design/remote-approvals.md, "Replies on the iPhone".
///
/// It reads a `VerifiedOffer`, never a claim, and builds the reply message
/// with the shared builder (`ReplySigning.replyMessage`): the wire version
/// (the constant), the offer's pairing and slot, the kind, the SHA-256 of
/// the reply's exact bytes (never the text, never a trimmed or normalised
/// form), the time in whole seconds, and the offer's own shown digest, the
/// one its Mac-signed message names. The committed key signs it once, with
/// one match, which is spent whatever happens. Lint-locked: no other app
/// source builds the reply message, takes the text digest or signs a reply.
@MainActor
enum ReplySigner {
    /// SHA-256 of a reply's exact bytes: the `text` its message signs.
    nonisolated static func textDigest(_ text: [UInt8]) -> [UInt8] {
        Array(SHA256.hash(data: text))
    }

    /// The reply message for the text whose digest is `textDigest`, to
    /// `offer`, sent at `decided`; nil for a time that is not a whole second
    /// from 1970 to 2^53.
    nonisolated static func message(textDigest: [UInt8], for offer: VerifiedOffer, decided: Date) -> [UInt8]? {
        guard let seconds = ReplyTime.seconds(decided) else { return nil }
        return ReplySigning.replyMessage(wireVersion: ReplyWire.wireVersion, pairing: offer.pairing, slot: offer.slot, kind: .text,
                                         textDigest: textDigest, decided: seconds, shown: offer.shown)
    }

    /// What signing one reply came to.
    enum Outcome: Equatable, Sendable {
        /// Ready to write.
        case signed(SignedReply)
        /// No paired key: nothing was signed.
        case unpaired
        /// Not signed; the key stays.
        case notSigned
        /// Not signed, and the phone unpaired itself (`PhoneKeyring`).
        case selfUnpaired
    }

    /// Signs `text`, the draft's exact bytes, as the reply to `offer`, sent
    /// `now` (in whole seconds), with the committed key, authorized by
    /// `match`, which is spent whatever happens.
    static func sign(_ text: [UInt8], for offer: VerifiedOffer, at now: Date, with keyring: PhoneKeyring,
                     match: any BiometricMatch) -> Outcome {
        let decided = DecisionSigner.wholeSecond(now)
        let digest = textDigest(text)
        guard let message = message(textDigest: digest, for: offer, decided: decided) else {
            match.invalidate()
            return .notSigned
        }
        switch keyring.sign(message, match: match) {
        case .signed(let signature):
            guard let reply = SignedReply(slot: offer.slot, decided: decided, text: text, textDigest: digest, signature: signature) else {
                return .notSigned
            }
            return .signed(reply)
        case .unpaired:
            return .unpaired
        case .notSigned:
            return .notSigned
        case .selfUnpaired:
            return .selfUnpaired
        }
    }
}

/// One reply as this phone signed it: what its record carries. Built in the
/// app by `ReplySigner` alone (lint-locked). Its text is the draft's exact
/// bytes; it describes, prints and reflects as its type's name alone.
struct SignedReply: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The offer's slot.
    let slot: [UInt8]
    /// This phone's clock, in whole seconds.
    let decided: Date
    /// The reply's exact bytes.
    let text: [UInt8]
    /// SHA-256 of `text`, as signed.
    let textDigest: [UInt8]
    /// ECDSA P-256 over SHA-256 of the reply message, raw: exactly 64 bytes.
    let signature: Data

    /// nil unless the slot is one, `decided` a whole second from 1970 to
    /// 2^53, the text 1 to 8,192 bytes, the digest 32 bytes and the
    /// signature 64.
    init?(slot: [UInt8], decided: Date, text: [UInt8], textDigest: [UInt8], signature: Data) {
        guard ReplyWire.isSlot(slot), ReplyTime.seconds(decided) != nil, !text.isEmpty, text.count <= ReplyTextPolicy.maxByteCount,
              textDigest.count == ApprovalSigning.digestByteCount, signature.count == ApprovalSigning.signatureByteCount else { return nil }
        self.slot = slot
        self.decided = decided
        self.text = text
        self.textDigest = textDigest
        self.signature = signature
    }

    var description: String { "SignedReply(redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// What writing one reply came to.
enum ReplyWriteOutcome: String, Equatable, Sendable, CaseIterable {
    /// iCloud saved it.
    case saved
    /// A reply for this offer is saved already (an earlier send from this
    /// phone landed): nothing new was written.
    case taken
    /// Nothing was saved.
    case failed
    /// It may or may not have been saved.
    case unconfirmed
}

/// THE seam behind Send: it writes a reply already signed, create-only. A
/// fixture launch writes to `FixtureReplyWriter`; the CloudKit one
/// (`CloudKitReplyWriter`) is built by no app source in this build, and the
/// live approvals database would refuse its save.
protocol ReplyWriter: Sendable {
    func write(_ reply: SignedReply) async -> ReplyWriteOutcome
}
