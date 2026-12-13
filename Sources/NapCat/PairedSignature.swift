import CryptoKit
import Foundation

// F4: the paired phone's signature check, shared by the decision verifier
// and the reply verifier. Design: design/remote-approvals.md.
//
// THE ONE PLACE a verifier reads the paired key (lint-locked): `paired(_:)`
// reads the slot (`PairedKeyStore.read()`) once per call, at the moment of
// the check, and keeps nothing, so no key outlives an Unpair. A slot that
// reads no pairing, an unreadable item, an outstanding Unpair (#247) or a
// stored key no live marker names (#339) gives no key, and then nothing
// verifies. `isValid` is the one signature check: ECDSA P-256 over SHA-256
// of the exact message bytes, against that key alone.
//
// SOFTWARE KEYS ONLY: this file verifies with CryptoKit's P-256 public key
// and names nothing of the Secure Enclave, biometrics, the keychain's calls
// or iCloud (lint-locked). UNPRIVILEGED — no sudo, no privileged command,
// no subprocess.

enum PairedSignature {
    /// The paired phone and its key, as one read of the slot gave them.
    /// Held for one check and dropped with it.
    struct Paired {
        let phone: PairedPhone
        let key: P256.Signing.PublicKey
    }

    /// The slot read NOW, once: the paired phone and its key, or nil when
    /// the slot reads anything but `.paired` or the stored key does not
    /// parse.
    static func paired(_ keys: PairedKeyStore) -> Paired? {
        let phone: PairedPhone? = switch keys.read() {
        case .paired(let phone): phone
        case .notPaired, .unreadable, .unpairOutstanding, .notLive: nil
        }
        guard let phone, let key = try? P256.Signing.PublicKey(x963Representation: phone.publicKey) else { return nil }
        return Paired(phone: phone, key: key)
    }

    /// Whether `signature` is `key`'s over exactly `message` (the signer may
    /// have signed the bytes or their SHA-256 digest: the same signature).
    static func isValid(_ signature: P256.Signing.ECDSASignature, over message: [UInt8], by key: P256.Signing.PublicKey) -> Bool {
        key.isValidSignature(signature, for: SHA256.hash(data: message))
    }
}
