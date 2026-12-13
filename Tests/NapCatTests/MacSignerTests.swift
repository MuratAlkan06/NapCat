// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

/// #355: the Mac's signer under pairing v2, over fakes: an in-memory slot,
/// record and live marker, and the enclave played with software keys (never
/// the Secure Enclave, never the keychain). It signs only on `.paired`, with
/// the restored key's public half equal to the stored Mac key; it reads the
/// slot at each signature; every other reading signs nothing, with a closed
/// code, and asks nothing of the enclave.
struct MacSignerTests {
    /// A slot over fakes, its parts, a log of the signer's refusals, and
    /// the signer.
    final class World: @unchecked Sendable {
        let items = FakeTopicStore()
        let recordFile = FakeTopicStore()
        let recordCopy = FakeTopicStore()
        let markerMedium = FakeTopicStore()
        let enclave: SoftwareMacEnclave
        private let lock = NSLock()
        private var lines: [MacSignerRefusal] = []

        init(enclave: SoftwareMacEnclave = SoftwareMacEnclave()) { self.enclave = enclave }

        /// A fresh handle on the same stores (a relaunch reads them anew).
        var keys: PairedKeyStore {
            PairedKeyStore(items: items, unpairs: UnpairRecord(medium: recordFile, preference: recordCopy),
                           liveMarker: PairingLiveMarker(medium: markerMedium))
        }
        var signer: MacSigner { MacSigner(keys: keys, enclave: enclave) { [self] in log($0) } }
        var refusals: [MacSignerRefusal] { locked { lines } }

        private func log(_ refusal: MacSignerRefusal) { locked { lines.append(refusal) } }
        private func locked<T>(_ body: () -> T) -> T {
            lock.lock()
            defer { lock.unlock() }
            return body()
        }
    }

    static let phoneKey = Array(P256.Signing.PrivateKey().publicKey.x963Representation)
    static let pairedAt = Date(timeIntervalSince1970: 1_800_000_000)

    static func phone(macKey: [UInt8] = PairingV2Fixture.macKey) throws -> PairedPhone {
        try #require(PairedPhone(publicKey: phoneKey, macKey: macKey, pairedAt: pairedAt))
    }

    /// A world whose slot holds a live pairing with the fixture Mac key.
    static func paired() throws -> World {
        let world = World()
        #expect(world.keys.commit(try phone(), block: PairingV2Fixture.macBlock, selfTest: PairingV2Fixture.selfTest))
        return world
    }

    /// Whether `signing` is a signature by the fixture Mac key over the
    /// self-test message for `nonce`.
    static func verifies(_ signing: MacSigning, nonce: [UInt8]) throws -> Bool {
        guard case .signed(let signature) = signing else { return false }
        let message = try #require(PairingV2.selfTestMessage(nonce: nonce))
        let parsed = try P256.Signing.ECDSASignature(rawRepresentation: signature)
        return PairingV2Fixture.macPrivateKey.publicKey.isValidSignature(parsed, for: SHA256.hash(data: message))
    }

    // MARK: - It signs on `.paired` alone

    @Test func aLivePairingSignsWithTheStoredKey() throws {
        let world = try Self.paired()
        let nonce = PairingV2Fixture.freshNonce()
        let signing = world.signer.sign(.selfTest(nonce: nonce))
        #expect(try Self.verifies(signing, nonce: nonce))
        #expect(world.refusals.isEmpty)
        #expect(world.enclave.restoreCount == 1 && world.enclave.signCount == 1, "restored once, signed once")
    }

    /// The slot is read at each signature (one item read each), and the
    /// signer keeps nothing: an Unpair between two signatures makes the
    /// second sign nothing, with the enclave not asked.
    @Test func theSlotIsReadAtEachSignature() throws {
        let world = try Self.paired()
        let signer = world.signer
        let reads = world.items.readCount
        let nonce = PairingV2Fixture.freshNonce()
        #expect(try Self.verifies(signer.sign(.selfTest(nonce: nonce)), nonce: nonce))
        #expect(world.items.readCount == reads + 1, "one item read per signature")
        #expect(world.keys.unpair())
        let restores = world.enclave.restoreCount
        #expect(signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.noPairing))
        #expect(world.items.readCount == reads + 3, "the first signature's read, Unpair's, then the next signature's")
        #expect(world.enclave.restoreCount == restores, "nothing is restored once the pairing is gone")
        #expect(world.refusals == [.noPairing])
    }

    /// Every reading but `.paired` signs nothing, with its closed code, and
    /// asks nothing of the enclave.
    @Test func everyOtherReadingSignsNothing() throws {
        var rows: [(String, World, MacSignerRefusal)] = []
        rows.append(("never paired", World(), .noPairing))
        let refused = World()
        refused.items.setReadAnswer(.failed(status: -25308))
        rows.append(("the keychain refused", refused, .unreadable))
        let missing = World()
        missing.items.setReadAnswer(.failed(status: -34018))
        rows.append(("the build has no keychain entitlement", missing, .unreadable))
        let junk = World()
        junk.items.replaceValue("napcat-paired-v2\nphone:04\n")
        rows.append(("an item not this build's", junk, .unreadable))
        let earlier = World()
        earlier.items.replaceValue("napcat-paired-v1\nkey:04\nfingerprint:000000000000\npaired:1\n")
        rows.append(("an item of the earlier form", earlier, .unreadable))
        let notLive = try Self.paired()
        notLive.markerMedium.replaceValue(nil)
        rows.append(("no live marker names the item", notLive, .notLive))
        let foreign = try Self.paired()
        foreign.markerMedium.replaceValue(PairingLiveMarker.text(naming: Array(repeating: 7, count: 32)))
        rows.append(("the marker names another item", foreign, .notLive))
        let outstanding = try Self.paired()
        outstanding.items.setFailDeletes(true)
        #expect(!outstanding.keys.unpair())
        rows.append(("an outstanding Unpair holds the item", outstanding, .unpairOutstanding))
        let unknown = try Self.paired()
        unknown.recordFile.replaceValue(UnpairRecord.text(of: UnpairRecord.Named(item: nil)))
        rows.append(("a record that names no item", unknown, .unpairOutstanding))
        for (name, world, refusal) in rows {
            let restores = world.enclave.restoreCount
            #expect(world.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(refusal), "\(name)")
            #expect(world.enclave.restoreCount == restores && world.enclave.signCount == 0, "\(name): the enclave was asked")
            #expect(world.refusals == [refusal], "\(name): logged by its code")
        }
    }

    /// The restored key's public half must be the stored Mac key: a block
    /// that restores to another key (a block restored on another Mac, or an
    /// item whose Mac key is not its block's) signs nothing.
    @Test func aRestoredKeyThatIsNotTheStoredMacKeySignsNothing() throws {
        let world = try Self.paired()
        world.enclave.setRestoresAs(P256.Signing.PrivateKey())
        #expect(world.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.keyMismatch))
        #expect(world.enclave.signCount == 0, "nothing is signed by a key that is not the stored one")
        #expect(world.refusals == [.keyMismatch])
    }

    @Test func theEnclaveRefusingTheBlockOrTheSignatureSignsNothing() throws {
        let restore = try Self.paired()
        restore.enclave.setRestoreFails(true)
        #expect(restore.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.restoreRefused))
        let sign = try Self.paired()
        sign.enclave.setSignFails(true)
        #expect(sign.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.signatureRefused))
        #expect(restore.refusals == [.restoreRefused] && sign.refusals == [.signatureRefused])
    }

    /// The message is typed: its bytes come from the wire's builder, and a
    /// value the builder refuses signs nothing (the enclave not asked).
    @Test func onlyTypedMessagesAreSigned() throws {
        let nonce = PairingV2Fixture.freshNonce()
        let message = try #require(MacSignable.selfTest(nonce: nonce).message)
        #expect(message == PairingV2.selfTestMessage(nonce: nonce))
        #expect(message.starts(with: Array("napcat-pair-selftest-v2\n".utf8)))
        let world = try Self.paired()
        #expect(world.signer.sign(.selfTest(nonce: [1, 2, 3])) == .refused(.messageRefused))
        #expect(world.enclave.restoreCount == 0)
    }

    // MARK: - The self-test

    @Test func theSelfTestChecksTheSignatureWithTheBlocksOwnMacKey() throws {
        let enclave = SoftwareMacEnclave()
        #expect(MacSigner.selfTest(PairingV2Fixture.macBlock, nonce: PairingV2Fixture.freshNonce(), enclave: enclave))
        // Another key behind the block, a Mac key that is no point, a
        // refused restore or signature, a nonce of another size: each fails.
        let other = SoftwareMacEnclave()
        other.setRestoresAs(P256.Signing.PrivateKey())
        #expect(!MacSigner.selfTest(PairingV2Fixture.macBlock, nonce: PairingV2Fixture.freshNonce(), enclave: other))
        let noPoint = MacKeyBlock(enclaveBlock: PairingV2Fixture.macBlock.enclaveBlock, macKey: [0x04] + Array(repeating: 0xab, count: 64))
        #expect(!MacSigner.selfTest(noPoint, nonce: PairingV2Fixture.freshNonce(), enclave: SoftwareMacEnclave()))
        let refusing = SoftwareMacEnclave()
        refusing.setRestoreFails(true)
        #expect(!MacSigner.selfTest(PairingV2Fixture.macBlock, nonce: PairingV2Fixture.freshNonce(), enclave: refusing))
        let silent = SoftwareMacEnclave()
        silent.setSignFails(true)
        #expect(!MacSigner.selfTest(PairingV2Fixture.macBlock, nonce: PairingV2Fixture.freshNonce(), enclave: silent))
        #expect(!MacSigner.selfTest(PairingV2Fixture.macBlock, nonce: [0, 1], enclave: SoftwareMacEnclave()))
    }

    /// The self-test checks the signature itself: a restored key whose
    /// public half is the block's own Mac key and whose 64-byte signature
    /// that key does not check passes the signing path and fails the
    /// self-test.
    @Test func aSignatureTheMacKeyDoesNotCheckFailsTheSelfTest() throws {
        let enclave = SoftwareMacEnclave()
        enclave.setSignsAs(P256.Signing.PrivateKey())
        let nonce = PairingV2Fixture.freshNonce()
        let signing = MacSigner.signature(of: .selfTest(nonce: nonce), with: PairingV2Fixture.macBlock, enclave: enclave)
        guard case .signed(let signature) = signing else {
            Issue.record("vacuity: the signing path signs, \(signing)")
            return
        }
        #expect(signature.count == ApprovalSigning.signatureByteCount, "vacuity: a signature of the right size")
        #expect(try !Self.verifies(signing, nonce: nonce), "vacuity: the Mac key does not check it")
        #expect(!MacSigner.selfTest(PairingV2Fixture.macBlock, nonce: nonce, enclave: enclave))
        #expect(enclave.restoreCount == 2 && enclave.signCount == 2, "the self-test signed through the one path")
    }

    // MARK: - Unpair: the marker first; nothing signs after it

    /// Unpair removes the marker before anything else, asks the enclave for
    /// nothing, and once the marker is gone nothing is signed — also when
    /// the keychain refused the deletion, and after a relaunch.
    @Test func afterUnpairNothingSignsEvenWhenTheDeletionWasRefused() throws {
        let world = try Self.paired()
        world.items.setFailDeletes(true)
        let order = OrderLog()
        world.markerMedium.setObserver { order.append("marker." + $0) }
        world.items.setObserver { order.append("keychain." + $0) }
        let made = world.enclave.makeCount
        let restores = world.enclave.restoreCount
        #expect(!world.keys.unpair())
        #expect(order.all.first == "marker.delete", "the marker goes first: \(order.all)")
        #expect(world.enclave.makeCount == made && world.enclave.restoreCount == restores, "Unpair asks the enclave for nothing")
        #expect(world.items.storedValue != nil && world.markerMedium.storedValue == nil, "vacuity: the item stays, the marker is gone")
        #expect(world.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.unpairOutstanding))
        world.recordFile.replaceValue(nil)
        world.recordCopy.replaceValue(nil)
        #expect(world.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.notLive),
                "with no record left, the marker's removal alone holds")
        #expect(world.enclave.restoreCount == restores && world.enclave.signCount == 0)
    }

    // MARK: - The state rows: the signer signs nothing in any state but `.paired`

    /// A pairing of the earlier form under this build: its marker reads as
    /// no marker, no item of this build's is stored, the slot reads no
    /// pairing, and nothing is signed.
    @Test func anEarlierPairingSignsNothing() throws {
        let world = World()
        world.markerMedium.replaceValue("napcat-pairing-live-v1\nitem:" + String(repeating: "ab", count: 32) + "\n")
        #expect(world.keys.read() == .notPaired)
        #expect(world.keys.holdsEarlierPairing, "the pane can say to pair again")
        #expect(world.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.noPairing))
    }

    /// An earlier version's outstanding Unpair: one that names the earlier
    /// item holds nothing of this build's; one that names no item holds any
    /// item, this build's included, until a commit clears it — and a commit
    /// whose clearing is refused reads the Unpair as outstanding.
    @Test func anEarlierOutstandingUnpairStaysFailClosed() throws {
        let earlierItem = Array(SHA256.hash(data: Data("napcat-paired-v1\nkey:04\n".utf8)))
        let naming = World()
        naming.recordFile.replaceValue(UnpairRecord.text(of: UnpairRecord.Named(item: earlierItem)))
        #expect(naming.keys.read() == .notPaired)
        #expect(naming.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.noPairing))
        #expect(naming.keys.commit(try Self.phone(), block: PairingV2Fixture.macBlock, selfTest: PairingV2Fixture.selfTest))
        #expect(naming.recordFile.storedValue == nil, "the commit clears the record last")
        #expect(naming.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) != .refused(.noPairing))

        let none = World()
        none.items.replaceValue(PairingV2Fixture.itemText(try Self.phone()))
        none.recordFile.replaceValue(UnpairRecord.text(of: UnpairRecord.Named(item: nil)))
        #expect(none.keys.read() == .unpairOutstanding, "a record that names no item holds this build's item")
        #expect(none.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.unpairOutstanding))

        let stuck = World()
        stuck.recordFile.replaceValue(UnpairRecord.text(of: UnpairRecord.Named(item: nil)))
        stuck.recordFile.setFailDeletes(true)
        #expect(stuck.keys.commit(try Self.phone(), block: PairingV2Fixture.macBlock, selfTest: PairingV2Fixture.selfTest))
        #expect(stuck.keys.read() == .unpairOutstanding, "a refused clearing leaves the Unpair outstanding")
        #expect(stuck.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.unpairOutstanding))
    }

    /// A commit cut short: the item written and no marker (the marker write
    /// refused, or the self-test over the stored block failed) — not live,
    /// nothing signed; the next pairing replaces the item in one write.
    @Test func aCommitCutShortSignsNothingAndTheNextPairingReplacesIt() throws {
        let refusedMarker = World()
        refusedMarker.markerMedium.setFailWrites(true)
        #expect(!refusedMarker.keys.commit(try Self.phone(), block: PairingV2Fixture.macBlock, selfTest: PairingV2Fixture.selfTest))
        #expect(refusedMarker.items.storedValue != nil && refusedMarker.markerMedium.storedValue == nil)
        #expect(refusedMarker.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.notLive))

        let failedSelfTest = World()
        #expect(!failedSelfTest.keys.commit(try Self.phone(), block: PairingV2Fixture.macBlock, selfTest: { _ in false }))
        #expect(failedSelfTest.items.storedValue != nil && failedSelfTest.markerMedium.storedValue == nil)
        #expect(failedSelfTest.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.notLive))
        let writes = failedSelfTest.items.writeCount
        #expect(failedSelfTest.keys.commit(try Self.phone(), block: PairingV2Fixture.macBlock, selfTest: PairingV2Fixture.selfTest))
        #expect(failedSelfTest.items.writeCount == writes + 1, "one write replaces it")
        #expect(try Self.verifies(failedSelfTest.signer.sign(.selfTest(nonce: [UInt8](repeating: 9, count: 32))),
                                  nonce: [UInt8](repeating: 9, count: 32)))
    }

    /// The phone's key reads and the Mac's block does not restore (an item
    /// restored on another Mac): the pairing reads `.paired` for approvals,
    /// and nothing is signed.
    @Test func aBlockThisEnclaveCannotUseSignsNothingWhileTheReadingStaysPaired() throws {
        let world = try Self.paired()
        world.enclave.setRestoreFails(true)
        guard case .paired = world.keys.read() else {
            Issue.record("the pairing reads \(world.keys.read())")
            return
        }
        #expect(world.signer.sign(.selfTest(nonce: PairingV2Fixture.freshNonce())) == .refused(.restoreRefused))
    }

    // MARK: - Closed codes, and nothing printed

    @Test func theCodesAreClosedAndNameNoSecret() throws {
        let codes = MacSignerRefusal.allCases.map(\.code)
        #expect(Set(codes).count == codes.count)
        let secrets = [PairingV2Fixture.hex(PairingV2Fixture.macBlock.enclaveBlock), PairingV2Fixture.hex(PairingV2Fixture.macKey)]
        for code in codes {
            #expect(code.range(of: #"^signer\.refused\.[A-Za-z]+$"#, options: .regularExpression) != nil, "'\(code)'")
            for secret in secrets { #expect(!code.contains(secret)) }
        }
    }

    /// The block, a read that holds it and a restored key print,
    /// debug-print, dump and reflect as a fixed word: no byte of the block,
    /// no key.
    @Test func theBlockIsNeverPrintedDumpedOrReflected() throws {
        let world = try Self.paired()
        let read = world.keys.macKeyRead()
        guard case .paired = read else {
            Issue.record("vacuity: the slot hands out the block")
            return
        }
        let restored = try #require(SoftwareMacEnclave().restore(PairingV2Fixture.macBlock))
        let hex = PairingV2Fixture.hex(PairingV2Fixture.macBlock.enclaveBlock)
        let values: [(String, Any)] = [("the block", PairingV2Fixture.macBlock), ("the read", read), ("the restored key", restored)]
        for (name, value) in values {
            #expect(Mirror(reflecting: value).children.isEmpty, "\(name)")
            #expect(Mirror(reflecting: value).descendant("enclaveBlock") == nil && Mirror(reflecting: value).descendant(0) == nil, "\(name)")
            var dumped = ""
            dump(value, to: &dumped)
            for text in [String(describing: value), String(reflecting: value), "\(value)", dumped] {
                #expect(text.contains("(redacted)") && !text.contains(hex) && !text.contains(PairingV2Fixture.hex(PairingV2Fixture.macKey)),
                        "\(name): \(text)")
            }
        }
        #expect([PairingV2Fixture.macBlock].customMirror.descendant(0, "enclaveBlock") == nil)
        #expect(Optional(read).customMirror.descendant("some", 0) == nil)
        struct Unredacted { let enclaveBlock: [UInt8] }
        #expect(Mirror(reflecting: Unredacted(enclaveBlock: [1])).descendant("enclaveBlock") != nil, "vacuity: an unredacted holder is reached")
    }

    // MARK: - The enclave's access control

    /// The key is made for signing and nothing else — no biometry,
    /// presence, passcode or other prompting flag — usable after the first
    /// unlock, on this Mac only.
    @Test func theKeysAccessControlIsSigningAloneOnThisMacOnly() {
        #expect(MacEnclaveSigner.flags == [.privateKeyUsage])
        let prompting: [SecAccessControlCreateFlags] = [.userPresence, .biometryAny, .biometryCurrentSet, .devicePasscode, .watch,
                                                        .applicationPassword, .or, .and]
        for flag in prompting {
            #expect(!MacEnclaveSigner.flags.contains(flag), "\(flag.rawValue)")
        }
        #expect(MacEnclaveSigner.accessibility == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly)
        #expect(MacEnclaveSigner.accessibility != kSecAttrAccessibleAfterFirstUnlock)
    }
}
