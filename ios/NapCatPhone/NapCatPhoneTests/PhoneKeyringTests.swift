import CryptoKit
import Foundation
import LocalAuthentication
import NapCatWire
@testable import NapCatPhone
import Testing

/// A biometric match played by a test: valid until invalidated, every
/// invalidation counted. Never a real context.
@MainActor
final class TestMatch: BiometricMatch {
    private(set) var invalidations = 0

    var isValid: Bool { invalidations == 0 }

    func invalidate() { invalidations += 1 }
}

/// The enclave seam over software keys, with what a test needs on top: it
/// can be made unavailable, a key can be "killed" the way an enrollment
/// change kills an enclave key, and an outcome can be forced. Every
/// signature request is counted. (Pairing v2: the next key made can be
/// forced, and a key's public half can be made unreadable.)
@MainActor
final class TestEnclave: SigningEnclave {
    var isAvailable = true
    /// Keys that no longer sign: `keyUnusable`, after a good match.
    var killed: Set<Data> = []
    /// Forced instead of a signature (after the match checks).
    var forced: SigningOutcome?
    /// Made instead of a new software key, once.
    var nextKey: MadeKey?
    /// No key's public half reads.
    var noPublicHalf = false
    private(set) var signed: [[UInt8]] = []
    private let software = SoftwareEnclave()

    func makeKey() -> MadeKey? {
        guard isAvailable else { return nil }
        defer { nextKey = nil }
        return nextKey ?? software.makeKey()
    }

    func publicKey(of keyData: Data) -> [UInt8]? { noPublicHalf ? nil : software.publicKey(of: keyData) }

    func sign(_ message: [UInt8], with keyData: Data, match: any BiometricMatch) -> SigningOutcome {
        signed.append(message)
        guard match.isValid else { return software.sign(message, with: keyData, match: match) }
        if killed.contains(keyData) {
            match.invalidate()
            return .keyUnusable
        }
        if let forced {
            match.invalidate()
            return forced
        }
        return software.sign(message, with: keyData, match: match)
    }
}

/// Signing checks as the Mac's verifier makes them: ECDSA P-256 over
/// SHA-256 of the canonical bytes, the signature in its 64-byte raw form,
/// the key in its x9.63 form.
enum SignatureCheck {
    static func verifies(_ signature: Data, over message: [UInt8], by publicKey: [UInt8]) -> Bool {
        guard signature.count == 64, let key = try? P256.Signing.PublicKey(x963Representation: publicKey),
              let parsed = try? P256.Signing.ECDSASignature(rawRepresentation: signature) else { return false }
        return key.isValidSignature(parsed, for: SHA256.hash(data: message))
    }
}

/// The phone's key slots and the rules over them (F4 slice S-PAIR-B):
/// provisional until the owner's confirm, the committed key the only one
/// that signs, and the phone unpairing itself only when the key fails
/// after a good match AND the enrollment changed. Software keys only: the
/// simulator has no Secure Enclave, so nothing here reaches one.
@MainActor
@Suite struct PhoneKeyringTests {
    static let before = Data("enrolled-before".utf8)
    static let after = Data("enrolled-after".utf8)
    static let message = Array("napcat-decision-v1\nwire:1\n".utf8)

    /// A keyring over memory and software keys, enrolled as `enrollment`,
    /// pairing with a software Mac key (`mac`, its private half `macSigner`).
    @MainActor
    final class World {
        let store = MemorySigningKeyStore()
        let enclave = TestEnclave()
        var enrolled: Data?
        let macSigner = P256.Signing.PrivateKey()
        private(set) lazy var mac: PinnedMacKey = PinnedMacKey(x963: Array(macSigner.publicKey.x963Representation))!
        private(set) lazy var keyring = PhoneKeyring(store: store, enclave: enclave, enrollment: Enrollment(world: self))

        init(enrolled: Data? = PhoneKeyringTests.before) {
            self.enrolled = enrolled
        }

        /// Pairs: a provisional key pinning the world's Mac key, committed.
        /// Its public half.
        func pair() throws -> [UInt8] {
            let publicKey = try #require(keyring.makeProvisional(pinning: mac))
            #expect(keyring.commitProvisional(pinning: mac))
            return publicKey
        }

        func committed() -> StoredSigningKey? {
            if case .found(let key) = store.read(.committed) { return key }
            return nil
        }

        func provisional() -> StoredSigningKey? {
            if case .found(let key) = store.read(.provisional) { return key }
            return nil
        }

        /// A fresh software key's public half.
        func pairKey() throws -> [UInt8] {
            try #require(SoftwareEnclave().makeKey()).publicKey
        }

        /// The enclave's block the committed item holds, read from its
        /// pairing v2 form.
        func committedBlock() -> Data? {
            committed().flatMap { PairingV2.readPhoneItem(Array($0.itemData)) }.map { Data($0.keyBlock) }
        }
    }

    @MainActor
    struct Enrollment: EnrollmentState {
        let world: World
        func current() -> Data? { world.enrolled }
    }

    // MARK: Provisional until the confirm

    /// A pairing's new key never signs a decision before the owner's
    /// confirm: the committed slot stays empty, and the phone unpaired.
    @Test func aProvisionalKeyNeverSignsADecision() throws {
        let world = World()
        let publicKey = try #require(world.keyring.makeProvisional(pinning: world.mac))
        #expect(publicKey.count == 65 && publicKey.first == 0x04)
        #expect(world.committed() == nil)
        #expect(world.keyring.health() == .unpaired(.neverPaired))
        let match = TestMatch()
        #expect(world.keyring.sign(Self.message, match: match) == .unpaired)
        #expect(!match.isValid, "the match is spent even when nothing could sign")
        #expect(world.enclave.signed.isEmpty)
    }

    /// The confirm moves the provisional key into the committed slot; it
    /// then signs, verifiably by the key the pairing showed.
    @Test func theConfirmCommitsTheProvisionalKey() throws {
        let world = World()
        let publicKey = try world.pair()
        #expect(world.provisional() == nil)
        #expect(world.keyring.health() == .paired)
        guard case .signed(let signature) = world.keyring.sign(Self.message, match: TestMatch()) else {
            Issue.record("the committed key did not sign")
            return
        }
        #expect(SignatureCheck.verifies(signature, over: Self.message, by: publicKey))
    }

    /// A cancelled or timed-out pairing discards its key and leaves the
    /// working one signing (S-PAIR amendment 3).
    @Test func aDiscardedPairingKeepsTheCommittedKey() throws {
        let world = World()
        let paired = try world.pair()
        let stray = try #require(world.keyring.makeProvisional(pinning: world.mac))
        world.keyring.discardProvisional()
        #expect(world.provisional() == nil)
        guard case .signed(let signature) = world.keyring.sign(Self.message, match: TestMatch()) else {
            Issue.record("the committed key stopped signing")
            return
        }
        #expect(SignatureCheck.verifies(signature, over: Self.message, by: paired))
        #expect(!SignatureCheck.verifies(signature, over: Self.message, by: stray))
    }

    /// One slot: a confirmed new pairing replaces the old key.
    @Test func aNewPairingReplacesTheOldKeyOnTheConfirm() throws {
        let world = World()
        let old = try world.pair()
        let new = try world.pair()
        guard case .signed(let signature) = world.keyring.sign(Self.message, match: TestMatch()) else {
            Issue.record("the new key did not sign")
            return
        }
        #expect(SignatureCheck.verifies(signature, over: Self.message, by: new))
        #expect(!SignatureCheck.verifies(signature, over: Self.message, by: old))
    }

    /// A second scan replaces an earlier provisional key, never the
    /// committed one.
    @Test func aNewProvisionalKeyReplacesOnlyTheProvisionalSlot() throws {
        let world = World()
        _ = try world.pair()
        let committed = world.committed()
        _ = try #require(world.keyring.makeProvisional(pinning: world.mac))
        let first = world.provisional()
        _ = try #require(world.keyring.makeProvisional(pinning: world.mac))
        #expect(world.provisional() != first)
        #expect(world.committed() == committed)
    }

    @Test func noEnclaveMeansNoKey() {
        let world = World()
        world.enclave.isAvailable = false
        #expect(world.keyring.makeProvisional(pinning: world.mac) == nil)
        #expect(world.provisional() == nil)
        #expect(!world.keyring.commitProvisional(pinning: world.mac), "nothing to commit")
    }

    /// The enrollment the key was made under is stored with it, and travels
    /// with it into the committed slot.
    @Test func theKeyRemembersItsEnrollment() throws {
        let world = World()
        _ = try #require(world.keyring.makeProvisional(pinning: world.mac))
        #expect(world.provisional()?.enrollment == Self.before)
        world.enrolled = Self.after
        #expect(world.keyring.commitProvisional(pinning: world.mac))
        #expect(world.committed()?.enrollment == Self.before)
    }

    // MARK: Health, with no prompt

    @Test func healthReadsTheSlotAndTheEnrollment() throws {
        let world = World()
        #expect(world.keyring.health() == .unpaired(.neverPaired))
        _ = try world.pair()
        #expect(world.keyring.health() == .paired)
        world.enrolled = Self.after
        #expect(world.keyring.health() == .enrollmentChanged)
        world.enrolled = nil
        #expect(world.keyring.health() == .enrollmentChanged, "every face removed")
        #expect(world.enclave.signed.isEmpty, "reading health signs nothing")
    }

    @Test func anUnreadableKeychainIsNotAPairing() {
        let keyring = PhoneKeyring(store: FailingStore(), enclave: TestEnclave(), enrollment: FixedEnrollment(hash: Self.before))
        #expect(keyring.health() == .unpaired(.unreadable))
        #expect(keyring.sign(Self.message, match: TestMatch()) == .unpaired)
    }

    struct FailingStore: SigningKeyStore {
        func read(_ slot: KeySlot) -> SigningKeyRead { .failed(status: -34018) }
        func write(_ key: StoredSigningKey, to slot: KeySlot) -> Bool { false }
        func delete(_ slot: KeySlot) -> Bool { false }
    }

    /// Only a hash read at creation and reading differently now is a change.
    @Test func whatCountsAsAChangedEnrollment() {
        #expect(!PhoneKeyring.enrollmentChanged(from: Self.before, to: Self.before))
        #expect(PhoneKeyring.enrollmentChanged(from: Self.before, to: Self.after))
        #expect(PhoneKeyring.enrollmentChanged(from: Self.before, to: nil))
        #expect(!PhoneKeyring.enrollmentChanged(from: nil, to: Self.after), "unknown then proves nothing")
        #expect(!PhoneKeyring.enrollmentChanged(from: nil, to: nil))
    }

    // MARK: Unpairing itself: a dead key AND a changed enrollment, only

    struct UnpairRow: CustomTestStringConvertible, Sendable {
        let name: String
        let changed: Bool
        /// nil: the key is killed (an enrollment change's error class).
        let forced: SigningOutcome?
        let expected: PhoneKeyring.Signing
        let keyStays: Bool
        var testDescription: String { name }
    }

    nonisolated static let unpairRows: [UnpairRow] = [
        UnpairRow(name: "a dead key, the enrollment changed", changed: true, forced: nil, expected: .selfUnpaired, keyStays: false),
        UnpairRow(name: "a dead key, the enrollment unchanged", changed: false, forced: nil, expected: .notSigned, keyStays: true),
        UnpairRow(name: "a cancel or a lockout, the enrollment changed", changed: true, forced: .notAuthorized,
                  expected: .notSigned, keyStays: true),
        UnpairRow(name: "a cancel or a lockout, the enrollment unchanged", changed: false, forced: .notAuthorized,
                  expected: .notSigned, keyStays: true),
    ]

    @Test(arguments: unpairRows)
    func thePhoneUnpairsItselfOnlyForADeadKeyAndAChangedEnrollment(_ row: UnpairRow) throws {
        let world = World()
        _ = try world.pair()
        let block = try #require(world.committedBlock())
        if let forced = row.forced { world.enclave.forced = forced } else { world.enclave.killed = [block] }
        if row.changed { world.enrolled = Self.after }
        let match = TestMatch()
        #expect(world.keyring.sign(Self.message, match: match) == row.expected)
        #expect(!match.isValid)
        #expect((world.committed() != nil) == row.keyStays)
        if !row.keyStays {
            #expect(world.keyring.health() == .unpaired(.enrollmentChanged))
        }
    }

    /// A key that still signs after the hash changed (a system update can
    /// change it) is trusted: the enclave decides, and the stored hash is
    /// brought up to date, so the phone stops warning.
    @Test func aKeyThatStillSignsHealsAChangedHash() throws {
        let world = World()
        _ = try world.pair()
        world.enrolled = Self.after
        #expect(world.keyring.health() == .enrollmentChanged)
        guard case .signed = world.keyring.sign(Self.message, match: TestMatch()) else {
            Issue.record("the key did not sign")
            return
        }
        #expect(world.committed()?.enrollment == Self.after)
        #expect(world.keyring.health() == .paired)
    }

    /// A new pairing after the phone unpaired itself reads as paired again.
    @Test func reparingAfterUnpairingItself() throws {
        let world = World()
        _ = try world.pair()
        world.enclave.killed = [try #require(world.committedBlock())]
        world.enrolled = Self.after
        #expect(world.keyring.sign(Self.message, match: TestMatch()) == .selfUnpaired)
        world.enclave.killed = []
        _ = try world.pair()
        #expect(world.keyring.health() == .paired)
    }

    // MARK: One match, one signature

    /// Every signature spends its match, and a spent match signs nothing.
    @Test func aMatchSignsOnce() throws {
        let world = World()
        _ = try world.pair()
        let match = TestMatch()
        guard case .signed = world.keyring.sign(Self.message, match: match) else {
            Issue.record("the first signature failed")
            return
        }
        #expect(match.invalidations == 1)
        #expect(world.keyring.sign(Self.message, match: match) == .notSigned, "a spent match authorizes nothing")
        #expect(world.committed() != nil, "and costs the pairing nothing")
    }

    /// The provisional key's proof spends its match too, and a pairing that
    /// lost its key signs nothing.
    @Test func theProvisionalKeySignsOncePerMatch() throws {
        let world = World()
        let publicKey = try #require(world.keyring.makeProvisional(pinning: world.mac))
        let match = TestMatch()
        guard case .signed(let signature) = world.keyring.signProvisional(Self.message, match: match) else {
            Issue.record("the provisional key did not sign")
            return
        }
        #expect(SignatureCheck.verifies(signature, over: Self.message, by: publicKey))
        #expect(!match.isValid)
        #expect(world.keyring.signProvisional(Self.message, match: match) == .notAuthorized)
        world.keyring.discardProvisional()
        let late = TestMatch()
        #expect(world.keyring.signProvisional(Self.message, match: late) == .keyUnusable)
        #expect(!late.isValid)
    }

    /// The software key's signature has the wire's shape: 64 raw bytes over
    /// SHA-256, as the Mac checks it.
    @Test func aSignatureHasTheWiresShape() throws {
        let world = World()
        let publicKey = try world.pair()
        guard case .signed(let signature) = world.keyring.sign(Self.message, match: TestMatch()) else {
            Issue.record("no signature")
            return
        }
        #expect(signature.count == 64)
        #expect(SignatureCheck.verifies(signature, over: Self.message, by: publicKey))
        #expect(!SignatureCheck.verifies(signature, over: Self.message + [0x0a], by: publicKey))
    }

    // MARK: Pairing v2: one item holds the key and the Mac key it pins

    /// Key items in memory that log every write and can refuse the
    /// committed slot's.
    final class LoggingStore: SigningKeyStore, @unchecked Sendable {
        private let lock = NSLock()
        private let memory = MemorySigningKeyStore()
        private var log: [(slot: KeySlot, key: StoredSigningKey)] = []
        private var refusing = false

        func read(_ slot: KeySlot) -> SigningKeyRead { memory.read(slot) }

        func write(_ key: StoredSigningKey, to slot: KeySlot) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            log.append((slot, key))
            return slot == .committed && refusing ? false : memory.write(key, to: slot)
        }

        func delete(_ slot: KeySlot) -> Bool { memory.delete(slot) }

        func refuseCommittedWrites() {
            lock.lock()
            defer { lock.unlock() }
            refusing = true
        }

        func writes(to slot: KeySlot) -> [StoredSigningKey] {
            lock.lock()
            defer { lock.unlock() }
            return log.filter { $0.slot == slot }.map(\.key)
        }
    }

    static func mac() -> PinnedMacKey {
        PinnedMacKey(x963: Array(P256.Signing.PrivateKey().publicKey.x963Representation))!
    }

    static func keyring(_ store: LoggingStore, _ enclave: TestEnclave) -> PhoneKeyring {
        PhoneKeyring(store: store, enclave: enclave, enrollment: FixedEnrollment(hash: before))
    }

    /// The provisional item is the wire's item form: the new key's block and
    /// the scanned Mac key, together; its block is the key the pairing made.
    @Test func theProvisionalItemHoldsTheKeyAndTheScannedMacKey() throws {
        let world = World()
        let publicKey = try #require(world.keyring.makeProvisional(pinning: world.mac))
        let item = try #require(world.provisional())
        let read = try #require(PairingV2.readPhoneItem(Array(item.itemData)))
        #expect(item.itemData.starts(with: Array("napcat-pair-phone-v2\n".utf8)))
        #expect(read.macKey == Array(world.macSigner.publicKey.x963Representation), "the scanned Mac key")
        #expect(SoftwareEnclave().publicKey(of: Data(read.keyBlock)) == publicKey, "the key the pairing made")
        #expect(PairingV2.phoneItem(keyBlock: read.keyBlock, macKey: read.macKey) == Array(item.itemData), "one form only")
        #expect(world.committed() == nil)
    }

    /// The confirm copies the provisional item's bytes to the committed
    /// item in ONE write: the key and the Mac key it pins move together.
    @Test func theConfirmCopiesTheProvisionalItemInOneWrite() throws {
        let store = LoggingStore()
        let keyring = Self.keyring(store, TestEnclave())
        let mac = Self.mac()
        _ = try #require(keyring.makeProvisional(pinning: mac))
        guard case .found(let provisional) = store.read(.provisional) else {
            Issue.record("no provisional item")
            return
        }
        #expect(store.writes(to: .committed).isEmpty, "nothing reaches the committed item before the confirm")
        #expect(keyring.commitProvisional(pinning: mac))
        #expect(store.writes(to: .committed) == [provisional], "one write, the same bytes")
        #expect(store.read(.provisional) == .notFound)
        #expect(keyring.health() == .paired)
    }

    /// The confirm commits only an item that pins the Mac key the shown code
    /// was computed over: another Mac key, or an item changed meanwhile, is
    /// refused, and the earlier pairing stays whole.
    @Test func theConfirmCommitsOnlyTheMacKeyTheCodeWasComputedOver() throws {
        let world = World()
        _ = try world.pair()
        let earlier = try #require(world.committed())
        let shown = Self.mac()
        _ = try #require(world.keyring.makeProvisional(pinning: shown))
        #expect(!world.keyring.commitProvisional(pinning: Self.mac()), "another Mac key")
        #expect(world.committed() == earlier)
        let block = try #require(world.provisional().flatMap { PairingV2.readPhoneItem(Array($0.itemData)) }?.keyBlock)
        let swapped = try #require(Self.mac().phoneItem(keyBlock: Data(block)))
        #expect(world.store.write(StoredSigningKey(itemData: Data(swapped), enrollment: Self.before), to: .provisional))
        #expect(!world.keyring.commitProvisional(pinning: shown), "the item pins another Mac key now")
        #expect(world.committed() == earlier, "the earlier pairing, byte for byte")
        #expect(world.keyring.health() == .paired)
    }

    /// A refused write at the confirm keeps the earlier pairing whole.
    @Test func aRefusedWriteAtTheConfirmKeepsTheEarlierPairing() throws {
        let store = LoggingStore()
        let keyring = Self.keyring(store, TestEnclave())
        let mac = Self.mac()
        _ = try #require(keyring.makeProvisional(pinning: mac))
        #expect(keyring.commitProvisional(pinning: mac))
        guard case .found(let earlier) = store.read(.committed) else {
            Issue.record("no committed item")
            return
        }
        let next = Self.mac()
        _ = try #require(keyring.makeProvisional(pinning: next))
        store.refuseCommittedWrites()
        #expect(!keyring.commitProvisional(pinning: next))
        #expect(store.read(.committed) == .found(earlier))
        #expect(keyring.pinnedPairing()?.mac == mac, "the earlier Mac key is still the pinned one")
    }

    /// A key that still signs after the hash changed is refreshed with the
    /// SAME item bytes: the pinned Mac key is never rewritten from anywhere.
    @Test func theRefreshWritesBackTheSameItemBytes() throws {
        let store = LoggingStore()
        let enclave = TestEnclave()
        let enrollment = Enrollment(world: World(enrolled: Self.before))
        let keyring = PhoneKeyring(store: store, enclave: enclave, enrollment: enrollment)
        let mac = Self.mac()
        _ = try #require(keyring.makeProvisional(pinning: mac))
        #expect(keyring.commitProvisional(pinning: mac))
        guard case .found(let committed) = store.read(.committed) else {
            Issue.record("no committed item")
            return
        }
        enrollment.world.enrolled = Self.after
        guard case .signed = keyring.sign(Self.message, match: TestMatch()) else {
            Issue.record("the key did not sign")
            return
        }
        let refreshed = store.writes(to: .committed).dropFirst()
        #expect(refreshed.count == 1)
        #expect(refreshed.first?.itemData == committed.itemData, "the same bytes")
        #expect(refreshed.first?.enrollment == Self.after)
        #expect(keyring.pinnedPairing()?.mac == mac)
    }

    struct FormRow: CustomTestStringConvertible, Sendable {
        let name: String
        let item: @Sendable (_ block: Data, _ mac: [UInt8]) -> Data
        var testDescription: String { name }
    }

    /// Items this version can't use: the earlier form (the block alone),
    /// another first line, a Mac key that is no point on the curve, and a
    /// damaged item.
    nonisolated static let otherForms: [FormRow] = [
        FormRow(name: "the earlier form: the block alone") { block, _ in block },
        FormRow(name: "another first line") { block, mac in
            Data(Array("napcat-pair-phone-v1\nkey:\(block.count)\n".utf8) + Array(block) + Array("\nmac:65\n".utf8) + mac + [0x0a])
        },
        FormRow(name: "a Mac key that is no point on the curve") { block, _ in
            Data(PairingV2.phoneItem(keyBlock: Array(block), macKey: [0x04] + Array(repeating: 0, count: 64)) ?? [])
        },
        FormRow(name: "the item cut short") { block, mac in
            Data((PairingV2.phoneItem(keyBlock: Array(block), macKey: mac) ?? []).dropLast())
        },
        FormRow(name: "empty") { _, _ in Data() },
    ]

    /// A committed item in any other form reads "pair again": no answer is
    /// on offer, nothing is signed (the match is spent), and no Mac key is
    /// pinned. The same item as the provisional one signs no proof and is
    /// never committed.
    @Test(arguments: otherForms)
    func anItemInAnyOtherFormReadsPairAgain(_ row: FormRow) throws {
        let world = World()
        let made = try #require(SoftwareEnclave().makeKey())
        let item = row.item(made.keyData, Array(world.macSigner.publicKey.x963Representation))
        #expect(world.store.write(StoredSigningKey(itemData: item, enrollment: Self.before), to: .committed))
        #expect(world.keyring.health() == .unpaired(.pairAgain))
        let match = TestMatch()
        #expect(world.keyring.sign(Self.message, match: match) == .unpaired)
        #expect(!match.isValid && world.enclave.signed.isEmpty, "nothing signed")
        #expect(world.keyring.pinnedPairing() == nil, "no Mac key pinned")
        let request = FixtureRequests.request(createdAt: Date())
        let offer = PendingRequestScreen.offer(for: .pending(until: request.expiresAt, note: nil), biometry: .available(.faceID),
                                               key: world.keyring.health())
        #expect(offer.answers == nil, "no answer on offer")
        #expect(offer.caption == PendingRequestScreen.unpaired(.pairAgain, .faceID))
        #expect(world.store.write(StoredSigningKey(itemData: item, enrollment: Self.before), to: .provisional))
        let proof = TestMatch()
        #expect(world.keyring.signProvisional(Self.message, match: proof) == .keyUnusable)
        #expect(!proof.isValid)
        #expect(!world.keyring.commitProvisional(pinning: world.mac))
        #expect(world.committed()?.itemData == item, "left as it was")
    }

    /// A new key equal to the Mac key it would pin is refused, and so is a
    /// key whose block is outside the item's bounds: nothing is stored.
    @Test func aKeyEqualToTheMacKeyOrOutOfBoundsIsRefused() throws {
        let world = World()
        world.enclave.nextKey = MadeKey(keyData: world.macSigner.rawRepresentation,
                                        publicKey: Array(world.macSigner.publicKey.x963Representation))
        #expect(world.keyring.makeProvisional(pinning: world.mac) == nil)
        #expect(world.provisional() == nil)
        for count in [0, PairingV2.maxKeyBlockByteCount + 1] {
            world.enclave.nextKey = MadeKey(keyData: Data(repeating: 0x5a, count: count), publicKey: try world.pairKey())
            #expect(world.keyring.makeProvisional(pinning: world.mac) == nil, "\(count) bytes")
            #expect(world.provisional() == nil)
        }
        world.enclave.nextKey = MadeKey(keyData: Data(repeating: 0x5a, count: PairingV2.maxKeyBlockByteCount), publicKey: try world.pairKey())
        #expect(world.keyring.makeProvisional(pinning: world.mac) != nil, "the largest block fits")
    }

    /// The pinned pairing is read from the committed item at each call: the
    /// digest over this phone's own key and the pinned Mac key, never kept
    /// across a re-pair, and none when the key's public half doesn't read.
    @Test func thePinnedPairingIsReadAtEachCall() throws {
        let world = World()
        #expect(world.keyring.pinnedPairing() == nil)
        let first = try world.pair()
        let digest = try #require(PairingV2.pairingDigestInput(phoneKey: first, macKey: Array(world.macSigner.publicKey.x963Representation)))
        #expect(world.keyring.pinnedPairing()?.digest == Array(SHA256.hash(data: digest)))
        #expect(world.keyring.pinnedPairing()?.mac == world.mac)
        let other = Self.mac()
        let second = try #require(world.keyring.makeProvisional(pinning: other))
        #expect(world.keyring.pinnedPairing()?.mac == world.mac, "provisional until the confirm")
        #expect(world.keyring.commitProvisional(pinning: other))
        #expect(world.keyring.pinnedPairing()?.mac == other)
        #expect(world.keyring.pinnedPairing()?.digest == other.pairingDigest(phoneKey: second))
        world.enclave.noPublicHalf = true
        #expect(world.keyring.pinnedPairing() == nil)
        world.enclave.noPublicHalf = false
        _ = world.store.delete(.committed)
        #expect(world.keyring.pinnedPairing() == nil)
        #expect(world.enclave.signed.isEmpty, "reading it signs nothing")
    }

    // MARK: The live enclave's error classes (pure)

    struct ErrorRow: CustomTestStringConvertible, Sendable {
        let name: String
        let error: @Sendable () -> any Error
        let expected: SigningOutcome
        var testDescription: String { name }
    }

    nonisolated static let errorRows: [ErrorRow] = [
        ErrorRow(name: "user cancel", error: { NSError(domain: LAError.errorDomain, code: LAError.Code.userCancel.rawValue) },
                 expected: .notAuthorized),
        ErrorRow(name: "system cancel", error: { NSError(domain: LAError.errorDomain, code: LAError.Code.systemCancel.rawValue) },
                 expected: .notAuthorized),
        ErrorRow(name: "lockout", error: { NSError(domain: LAError.errorDomain, code: LAError.Code.biometryLockout.rawValue) },
                 expected: .notAuthorized),
        ErrorRow(name: "authentication failed",
                 error: { NSError(domain: LAError.errorDomain, code: LAError.Code.authenticationFailed.rawValue) },
                 expected: .keyUnusable),
        ErrorRow(name: "invalid context", error: { NSError(domain: LAError.errorDomain, code: LAError.Code.invalidContext.rawValue) },
                 expected: .keyUnusable),
        ErrorRow(name: "OSStatus user canceled", error: { NSError(domain: NSOSStatusErrorDomain, code: Int(errSecUserCanceled)) },
                 expected: .notAuthorized),
        ErrorRow(name: "OSStatus auth failed", error: { NSError(domain: NSOSStatusErrorDomain, code: Int(errSecAuthFailed)) },
                 expected: .keyUnusable),
        ErrorRow(name: "CryptoKit over a cancel", error: { CryptoKitError.underlyingCoreCryptoError(error: errSecUserCanceled) },
                 expected: .notAuthorized),
        ErrorRow(name: "CryptoKit over anything else", error: { CryptoKitError.underlyingCoreCryptoError(error: errSecAuthFailed) },
                 expected: .keyUnusable),
        ErrorRow(name: "another domain", error: { NSError(domain: "x", code: 1) }, expected: .keyUnusable),
    ]

    /// A cancel or a lockout is never the key's fault; anything else after a
    /// good match is.
    @Test(arguments: errorRows)
    func theLiveEnclavesErrorsAreClassed(_ row: ErrorRow) {
        #expect(SecureEnclaveSigner.outcome(of: row.error()) == row.expected)
    }
}
