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
// from a `PairingV2` builder, never bytes handed in. In this build the one
// kind is the self-test, which nothing outside the Mac ever reads.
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
/// block that same item read holds; otherwise the reading, under which
/// nothing is signed.
enum MacKeyRead: Sendable {
    case paired(MacKeyBlock)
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

/// What the Mac signs: typed, each kind's bytes from a `PairingV2` builder.
enum MacSignable: Sendable {
    /// The self-test: a fresh 32-byte nonce from the system's random source,
    /// never the pairing's own nonce. Never written anywhere.
    case selfTest(nonce: [UInt8])

    /// The bytes to sign; nil when the builder refuses the value.
    var message: [UInt8]? {
        switch self {
        case .selfTest(let nonce): return PairingV2.selfTestMessage(nonce: nonce)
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
        case .paired(let block): Self.signature(of: signable, with: block, enclave: enclave)
        case .unsigned(let reading): .refused(Self.refusal(reading))
        }
        if case .refused(let refusal) = outcome { audit(refusal) }
        return outcome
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
