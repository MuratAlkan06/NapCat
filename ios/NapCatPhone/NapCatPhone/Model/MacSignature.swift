import CryptoKit
import Foundation
import NapCatWire

/// The Mac's per-pairing key, as this phone pins it (pairing v2, #356).
/// Design: design/remote-approvals.md, "Pairing v2 on the phone".
///
/// THE ONLY WAY a Mac key becomes usable here: an x9.63 P-256 public key
/// (65 bytes, the first 0x04) that CryptoKit reads as a point on the curve.
/// NapCatWire checks a key's form only; this initializer checks the point,
/// at the scan before any key is made and at each read of a key item. The
/// pairing digest and its code, the confirmation, the proof, the key item
/// and the check of a Mac signature take this type, never raw bytes: its
/// bytes are private, and only its own methods hand them to the wire's
/// builders (lint-locked). It describes, prints and reflects as its type's
/// name alone.
struct PinnedMacKey: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    private let x963: [UInt8]

    /// nil unless `x963` is an x9.63 P-256 public key on the curve.
    init?(x963: [UInt8]) {
        guard x963.count == ApprovalSigning.publicKeyByteCount, x963.first == 0x04,
              (try? P256.Signing.PublicKey(x963Representation: x963)) != nil else { return nil }
        self.x963 = x963
    }

    /// Whether `phoneKey` is this very key: a phone key equal to the Mac
    /// key it pins is refused.
    func isKey(_ phoneKey: [UInt8]) -> Bool {
        phoneKey == x963
    }

    /// The pairing digest over `phoneKey` and this key: SHA-256 of the
    /// wire's digest input, 32 bytes. nil unless `phoneKey` is another
    /// x9.63 P-256 public key.
    func pairingDigest(phoneKey: [UInt8]) -> [UInt8]? {
        PairingV2.pairingDigestInput(phoneKey: phoneKey, macKey: x963).map { Array(SHA256.hash(data: $0)) }
    }

    /// The message the pairing response's confirmation is the HMAC of.
    func confirmationMessage(phoneKey: [UInt8]) -> [UInt8]? {
        PairingV2.confirmationMessage(wireVersion: ApprovalWire.wireVersion, phoneKey: phoneKey, macKey: x963)
    }

    /// The message the phone's new key signs as its proof.
    func proofMessage(nonce: [UInt8], phoneKey: [UInt8]) -> [UInt8]? {
        PairingV2.proofMessage(nonce: nonce, phoneKey: phoneKey, macKey: x963)
    }

    /// The data of a key item holding `keyBlock` and this key; nil for a
    /// block outside the item's bounds.
    func phoneItem(keyBlock: Data) -> [UInt8]? {
        PairingV2.phoneItem(keyBlock: Array(keyBlock), macKey: x963)
    }

    /// The pairing code that carries this key (fixture launches build their
    /// own code with it; only a Mac's screen shows a live one).
    func payload(nonce: [UInt8]) -> String? {
        PairingV2.payload(nonce: nonce, macKey: x963)
    }

    /// Whether `signature` is this key's ECDSA P-256 signature over SHA-256
    /// of exactly `message`: 64 raw bytes (r, then s), nothing else.
    fileprivate func verifies(_ signature: Data, over message: [UInt8]) -> Bool {
        guard signature.count == ApprovalSigning.signatureByteCount,
              let key = try? P256.Signing.PublicKey(x963Representation: x963),
              let parsed = try? P256.Signing.ECDSASignature(rawRepresentation: signature) else { return false }
        return key.isValidSignature(parsed, for: SHA256.hash(data: message))
    }

    var description: String { "PinnedMacKey(redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// THE check of what the Mac signs (pairing v2, #356): a message is acted on
/// only as a `MacVerified`, and only this check makes one.
///
/// At each check the committed key item is read afresh (nothing is kept
/// across a re-pair): the Mac key it pins, and the pairing digest taken over
/// this phone's own key and that Mac key. A message is verified only when
/// its signature is that Mac key's, over exactly its bytes, and the pairing
/// it names is this phone's own digest. No signature, a signature that is
/// not 64 bytes, no committed pairing, a pairing in an earlier form, another
/// key, another byte or another pairing: not verified, and nothing is shown
/// as actionable. There is no unsigned path.
@MainActor
struct MacSignature {
    let keyring: PhoneKeyring

    /// `message`, verified; nil otherwise.
    func check(_ message: [UInt8], signature: Data?, pairing: [UInt8]) -> MacVerified? {
        guard let signature, let pinned = keyring.pinnedPairing(), pinned.digest == pairing,
              pinned.mac.verifies(signature, over: message) else { return nil }
        return MacVerified(message: message, pairing: pairing)
    }
}

/// A message the Mac signed for this pairing, as `MacSignature` verified it:
/// the only value anything may act on. Built in this file alone.
struct MacVerified: Sendable {
    /// The exact bytes the signature covers.
    let message: [UInt8]
    /// The pairing digest the message names: this phone's own.
    let pairing: [UInt8]

    fileprivate init(message: [UInt8], pairing: [UInt8]) {
        self.message = message
        self.pairing = pairing
    }
}

/// The committed pairing as a Mac signature is checked against it, read
/// from the committed key item at the moment of the check.
struct PinnedPairing: Sendable {
    /// SHA-256 of the pairing digest input over this phone's key and the
    /// Mac key: the pairing every Mac-signed message names.
    let digest: [UInt8]
    /// The Mac key the item pins.
    let mac: PinnedMacKey
}
