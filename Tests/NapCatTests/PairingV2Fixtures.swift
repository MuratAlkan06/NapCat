// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

/// The enclave, played with software keys (never the Secure Enclave): a
/// block is a software key's raw bytes, then any padding a test asks for.
/// Every call is counted; each can be made to fail; a restore can be made
/// to hand back another key's public half, or the block's own public half
/// with another key's signatures.
final class SoftwareMacEnclave: MacEnclave, @unchecked Sendable {
    private let lock = NSLock()
    private var queued: [P256.Signing.PrivateKey]
    private var padding = 0
    private var makeFails = false
    private var restoreFails = false
    private var signFails = false
    private var restoresAs: P256.Signing.PrivateKey?
    private var signsAs: P256.Signing.PrivateKey?
    private var makes = 0
    private var restores = 0
    private var signs = 0

    /// `keys`: what the next makes hand out, in order; then the fixture key.
    init(keys: [P256.Signing.PrivateKey] = []) { queued = keys }

    var makeCount: Int { locked { makes } }
    var restoreCount: Int { locked { restores } }
    var signCount: Int { locked { signs } }
    /// Each later block carries this many bytes after the key's.
    func setPadding(_ bytes: Int) { locked { padding = bytes } }
    func setMakeFails(_ fail: Bool) { locked { makeFails = fail } }
    func setRestoreFails(_ fail: Bool) { locked { restoreFails = fail } }
    func setSignFails(_ fail: Bool) { locked { signFails = fail } }
    /// Each later restore hands back `key` (its public half, its signatures).
    func setRestoresAs(_ key: P256.Signing.PrivateKey?) { locked { restoresAs = key } }
    /// Each later restore keeps the restored key's public half and signs
    /// with `key`: 64-byte signatures that the public half does not check.
    func setSignsAs(_ key: P256.Signing.PrivateKey?) { locked { signsAs = key } }

    func makeKey() -> MacKeyBlock? {
        locked {
            makes += 1
            guard !makeFails else { return nil }
            let key = queued.isEmpty ? PairingV2Fixture.macPrivateKey : queued.removeFirst()
            return PairingV2Fixture.block(of: key, padding: padding)
        }
    }

    func restore(_ block: MacKeyBlock) -> RestoredMacKey? {
        let (fails, other, signer) = locked { () -> (Bool, P256.Signing.PrivateKey?, P256.Signing.PrivateKey?) in
            restores += 1
            return (restoreFails, restoresAs, signsAs)
        }
        guard !fails, block.enclaveBlock.count >= 32,
              let own = try? P256.Signing.PrivateKey(rawRepresentation: block.enclaveBlock.prefix(32)) else { return nil }
        let key = other ?? own
        let signing = signer ?? key
        return RestoredMacKey(publicKey: Array(key.publicKey.x963Representation)) { [self] message in
            let fails = locked { () -> Bool in
                signs += 1
                return signFails
            }
            guard !fails else { return nil }
            return (try? signing.signature(for: SHA256.hash(data: message))).map { Array($0.rawRepresentation) }
        }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

/// The pairing v2 item and keys the Mac tests share: a fixed software key
/// for the Mac (never the enclave), and the item's text built here, by the
/// test, from the documented form (never by the app's private builder).
enum PairingV2Fixture {
    static let macPrivateKey = P256.Signing.PrivateKey()
    static let macKey: [UInt8] = Array(macPrivateKey.publicKey.x963Representation)
    static let macBlock: MacKeyBlock = block(of: macPrivateKey)

    static func block(of key: P256.Signing.PrivateKey, padding: Int = 0) -> MacKeyBlock {
        MacKeyBlock(enclaveBlock: Array(key.rawRepresentation) + Array(repeating: 0xa5, count: padding),
                    macKey: Array(key.publicKey.x963Representation))
    }

    static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    /// The six lines of the item, as documented.
    static func itemText(phone: [UInt8], mac: [UInt8], block: [UInt8], code: String, paired: String) -> String {
        "napcat-paired-v2\n" + "phone:" + hex(phone) + "\n" + "mac:" + hex(mac) + "\n" + "mackey:" + hex(block) + "\n"
            + "fingerprint:" + code + "\n" + "paired:" + paired + "\n"
    }

    /// The code over both keys: the first six bytes of the pairing digest,
    /// as 12 lowercase hex digits.
    static func code(phone: [UInt8], mac: [UInt8]) -> String {
        guard let input = PairingV2.pairingDigestInput(phoneKey: phone, macKey: mac) else { return "" }
        return hex(Array(Array(SHA256.hash(data: input)).prefix(6)))
    }

    /// The item text for `phone`, holding `block`.
    static func itemText(_ phone: PairedPhone, block: MacKeyBlock = macBlock) -> String {
        itemText(phone: phone.publicKey, mac: phone.macKey, block: block.enclaveBlock,
                 code: code(phone: phone.publicKey, mac: phone.macKey), paired: String(Int(phone.pairedAt.timeIntervalSince1970)))
    }

    /// A fresh 32-byte self-test nonce (a test's own random bytes).
    static func freshNonce() -> [UInt8] { (0..<32).map { _ in UInt8.random(in: 0...255) } }

    /// The self-test over the software enclave.
    static func selfTest(_ block: MacKeyBlock) -> Bool {
        MacSigner.selfTest(block, nonce: freshNonce(), enclave: SoftwareMacEnclave())
    }
}

/// The slot's fixtures for the suites that pair a phone and do not care
/// which Mac key it is paired with: a phone paired with the fixture Mac key,
/// committed with the fixture block (self-tested over the software enclave),
/// and its item's text.
extension PairedPhone {
    init?(publicKey: [UInt8], pairedAt: Date) {
        self.init(publicKey: publicKey, macKey: PairingV2Fixture.macKey, pairedAt: pairedAt)
    }
}

extension PairedKeyStore {
    func commit(_ phone: PairedPhone) -> Bool {
        commit(phone, block: PairingV2Fixture.macBlock, selfTest: PairingV2Fixture.selfTest)
    }

    static func text(of phone: PairedPhone) -> String {
        PairingV2Fixture.itemText(phone)
    }
}

/// The fixtures themselves: the software enclave signs and restores as an
/// enclave would; a fixture commit pairs, and its item reads back as the
/// phone it was built from.
struct PairingV2FixtureTests {
    @Test func theSoftwareEnclaveMakesRestoresAndSigns() throws {
        let enclave = SoftwareMacEnclave()
        let block = try #require(enclave.makeKey())
        #expect(block.macKey == PairingV2Fixture.macKey && block.isWithinBound)
        let key = try #require(enclave.restore(block))
        #expect(key.publicKey == block.macKey)
        let signature = try #require(key.sign([1, 2, 3]))
        let parsed = try P256.Signing.ECDSASignature(rawRepresentation: signature)
        #expect(PairingV2Fixture.macPrivateKey.publicKey.isValidSignature(parsed, for: SHA256.hash(data: [1, 2, 3] as [UInt8])))
        #expect(PairingV2Fixture.selfTest(block))
        #expect(enclave.makeCount == 1 && enclave.restoreCount == 1 && enclave.signCount == 1)
    }

    @Test func aFixtureCommitPairsAndItsItemReadsBack() throws {
        let key = Array(P256.Signing.PrivateKey().publicKey.x963Representation)
        let phone = try #require(PairedPhone(publicKey: key, pairedAt: Date(timeIntervalSince1970: 1_800_000_000)))
        #expect(phone.macKey == PairingV2Fixture.macKey)
        #expect(PairedKeyStore.phone(from: PairedKeyStore.text(of: phone)) == phone)
        let store = PairedKeyStore(items: FakeTopicStore(), unpairs: UnpairRecord(medium: FakeTopicStore()),
                                   liveMarker: PairingLiveMarker(medium: FakeTopicStore()))
        #expect(store.commit(phone))
        #expect(store.read() == .paired(phone))
    }
}
