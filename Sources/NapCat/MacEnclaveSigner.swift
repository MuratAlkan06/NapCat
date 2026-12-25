import CryptoKit
import Foundation
import Security

// #355 (Refs #161): the Mac's Secure Enclave, behind the `MacEnclave` seam.
// THE ONLY Mac file that names the enclave, its access control or a private
// key (lint-locked). Design: design/remote-approvals.md, "Pairing v2".
//
// - A key is made under ONE access control: for signing (`.privateKeyUsage`)
//   and nothing else, so it signs with no prompt, also while the screen is
//   locked; usable once the Mac has been unlocked after it started, on this
//   Mac only (`AfterFirstUnlockThisDeviceOnly`). No biometry, presence or
//   passcode flag.
// - The key exists only as its block (`dataRepresentation`), which only this
//   Mac's enclave can use. It is restored from the block for one signature,
//   and nothing is kept: no key handle.
// - A Mac with no enclave makes no key, so it cannot pair (fail-closed).
// - The tests play the enclave with software keys through the seam; they
//   never reach this file's conformer (PairingStructureTests).
// UNPRIVILEGED — no sudo, no subprocess.

/// The live `MacEnclave`: this Mac's Secure Enclave. Built by the app's
/// pairing wiring and on the Replies wiring's one signer line, nowhere else
/// (lint-locked).
struct MacEnclaveSigner: MacEnclave {
    /// When the key can be used: after the first unlock since the Mac
    /// started, on this Mac only.
    static var accessibility: CFString { kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly }
    /// What the key's use asks for: signing, and nothing that prompts.
    static var flags: SecAccessControlCreateFlags { [.privateKeyUsage] }

    /// The one access control a key is made under.
    static func accessControl() -> SecAccessControl? {
        SecAccessControlCreateWithFlags(nil, accessibility, flags, nil)
    }

    func makeKey() -> MacKeyBlock? {
        guard SecureEnclave.isAvailable, let access = Self.accessControl(),
              let key = try? SecureEnclave.P256.Signing.PrivateKey(accessControl: access) else { return nil }
        return MacKeyBlock(enclaveBlock: Array(key.dataRepresentation), macKey: Array(key.publicKey.x963Representation))
    }

    func restore(_ block: MacKeyBlock) -> RestoredMacKey? {
        guard let key = try? SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: Data(block.enclaveBlock)) else { return nil }
        return RestoredMacKey(publicKey: Array(key.publicKey.x963Representation)) { message in
            (try? key.signature(for: SHA256.hash(data: message))).map { Array($0.rawRepresentation) }
        }
    }
}
