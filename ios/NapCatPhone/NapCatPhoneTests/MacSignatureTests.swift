import CryptoKit
import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

/// Pairing v2 on the phone (#356): the Mac key it pins and the check of
/// what the Mac signs. `PinnedMacKey` is the only way a Mac key becomes
/// usable, and only a point on the curve is one; `MacSignature` reads the
/// committed item at each check and verifies a message only for the pinned
/// Mac key, over its exact bytes, naming this phone's own pairing. Software
/// keys and memory only: the Mac's key here is a test key.
@MainActor
@Suite struct MacSignatureTests {
    nonisolated static let vectorKeys: [String] = [PairingFingerprintVectorTests.phoneKey, PairingFingerprintVectorTests.macKey,
                                                   PairingFingerprintVectorTests.otherPhoneKey, PairingFingerprintVectorTests.otherMacKey]

    // MARK: The pinned key: a point on the curve, or nothing

    struct KeyRow: CustomTestStringConvertible, Sendable {
        let name: String
        let bytes: [UInt8]
        var testDescription: String { name }
    }

    nonisolated static let refusedKeys: [KeyRow] = {
        let good = PairingFingerprintVectorTests.bytes(PairingFingerprintVectorTests.macKey)
        var flipped = good
        flipped[64] ^= 0x01
        return [
            KeyRow(name: "no point: 0x04 then 64 zero bytes", bytes: [0x04] + Array(repeating: 0, count: 64)),
            KeyRow(name: "no point: 0x04 then 64 × 0xab", bytes: [0x04] + Array(repeating: 0xab, count: 64)),
            KeyRow(name: "no point: a real key with its last bit flipped", bytes: flipped),
            KeyRow(name: "64 bytes", bytes: Array(good.dropLast())),
            KeyRow(name: "66 bytes", bytes: good + [0]),
            KeyRow(name: "first byte 0x02", bytes: [0x02] + Array(good.dropFirst())),
            KeyRow(name: "first byte 0x03", bytes: [0x03] + Array(good.dropFirst())),
            KeyRow(name: "the compressed form", bytes: [0x02 | (good[64] & 1)] + Array(good[1...32])),
            KeyRow(name: "no bytes", bytes: []),
        ]
    }()

    @Test(arguments: refusedKeys)
    func aKeyThatIsNoPointIsNeverPinned(_ row: KeyRow) {
        #expect(PinnedMacKey(x963: row.bytes) == nil)
    }

    @Test func everyCurvePointIsPinned() throws {
        for hex in Self.vectorKeys {
            let key = try #require(PinnedMacKey(x963: PairingFingerprintVectorTests.bytes(hex)))
            #expect(key.isKey(PairingFingerprintVectorTests.bytes(hex)))
        }
        let made = Array(P256.Signing.PrivateKey().publicKey.x963Representation)
        #expect(PinnedMacKey(x963: made) != nil)
    }

    /// A pinned key, a scanned code, a read key item and a code describe,
    /// print and reflect as their type's name alone: no Mac key, no nonce
    /// and no key block reaches a line of text.
    @Test func noMacKeyNonceOrBlockIsEverPrinted() throws {
        let world = PhoneKeyringTests.World()
        let phoneKey = try world.pair()
        let mac = world.mac
        let scan = try #require(ScannedPairing(PairingCeremonyTests.code))
        let item = try #require(world.committed().flatMap(PhoneKeyItem.init))
        let block = try #require(world.committedBlock())
        let code = try #require(KeyFingerprint(phoneKey: phoneKey, mac: mac))
        let runs: [[UInt8]] = [Array(world.macSigner.publicKey.x963Representation), PairingCeremonyTests.macKey,
                               PairingCeremonyTests.nonce, Array(block)]
        let values: [Any] = [mac, scan, item, code, PinnedPairing(digest: [1], mac: mac)]
        for value in values {
            var dumped = ""
            dump(value, to: &dumped)
            let texts = [String(describing: value), String(reflecting: value), "\(value)", dumped]
            for text in texts {
                let squeezed = text.lowercased().replacingOccurrences(of: " ", with: "")
                for bytes in runs {
                    let hex = bytes.prefix(8).map { String(format: "%02x", $0) }.joined()
                    let decimal = bytes.prefix(6).map(String.init).joined(separator: ",")
                    #expect(!squeezed.contains(hex) && !squeezed.contains(decimal), "\(type(of: value)) printed bytes: \(text)")
                }
            }
        }
        #expect(Mirror(reflecting: mac).children.isEmpty && Mirror(reflecting: scan).children.isEmpty
                && Mirror(reflecting: item).children.isEmpty)
    }

    // MARK: The check of what the Mac signs

    /// A paired phone, its Mac's key, and a message the Mac signed for this
    /// pairing.
    @MainActor
    final class Paired {
        let world: PhoneKeyringTests.World
        let phoneKey: [UInt8]
        let pairing: [UInt8]
        let check: MacSignature

        init() throws {
            let world = PhoneKeyringTests.World()
            let phoneKey = try world.pair()
            self.world = world
            self.phoneKey = phoneKey
            pairing = try #require(world.mac.pairingDigest(phoneKey: phoneKey))
            check = MacSignature(keyring: world.keyring)
        }

        /// The fixture message: a domain line, then the pairing it names.
        func message(_ text: String) -> [UInt8] {
            Array("fixture-\(text)\n".utf8) + pairing
        }

        func macSignature(_ message: [UInt8], by key: P256.Signing.PrivateKey? = nil) throws -> Data {
            try (key ?? world.macSigner).signature(for: SHA256.hash(data: message)).rawRepresentation
        }
    }

    /// Verified only for the pinned Mac key, over exactly the signed bytes,
    /// naming this phone's own pairing: the value carries those bytes.
    @Test func aMessageTheMacSignedForThisPairingIsVerified() throws {
        let paired = try Paired()
        let message = paired.message("one")
        let verified = try #require(paired.check.check(message, signature: try paired.macSignature(message), pairing: paired.pairing))
        #expect(verified.message == message && verified.pairing == paired.pairing)
        #expect(paired.pairing == paired.world.keyring.pinnedPairing()?.digest)
        #expect(paired.world.enclave.signed.isEmpty, "checking signs nothing")
    }

    struct BadRow: CustomTestStringConvertible, Sendable {
        let name: String
        /// The signature to present (nil: none), given the message and a
        /// good signature.
        let signature: @Sendable (_ message: [UInt8], _ good: Data) throws -> Data?
        var testDescription: String { name }
    }

    nonisolated static let badSignatures: [BadRow] = [
        BadRow(name: "no signature") { _, _ in nil },
        BadRow(name: "an empty signature") { _, _ in Data() },
        BadRow(name: "63 bytes") { _, good in good.dropLast() },
        BadRow(name: "65 bytes") { _, good in good + [0] },
        BadRow(name: "128 bytes, twice over") { _, good in good + good },
        BadRow(name: "one bit flipped") { _, good in
            var bad = good
            bad[10] ^= 0x01
            return bad
        },
        BadRow(name: "r and s swapped") { _, good in good.suffix(32) + good.prefix(32) },
        BadRow(name: "64 zero bytes") { _, _ in Data(count: 64) },
        BadRow(name: "another key's signature") { message, _ in
            try P256.Signing.PrivateKey().signature(for: SHA256.hash(data: message)).rawRepresentation
        },
        BadRow(name: "the signature of another message") { message, _ in
            try P256.Signing.PrivateKey().signature(for: SHA256.hash(data: message + [0])).rawRepresentation
        },
    ]

    /// A fixture message the Mac signed with a bad or missing signature is
    /// never verified: nothing actionable comes of it.
    @Test(arguments: badSignatures)
    func aBadOrMissingSignatureIsNeverVerified(_ row: BadRow) throws {
        let paired = try Paired()
        for kind in ["first", "second"] {
            let message = paired.message(kind)
            let good = try paired.macSignature(message)
            let presented = try row.signature(message, good)
            #expect(paired.check.check(message, signature: presented, pairing: paired.pairing) == nil, "\(kind)")
            #expect(paired.check.check(message, signature: good, pairing: paired.pairing) != nil, "\(kind): the control verifies")
        }
    }

    /// One changed byte anywhere in the message, a byte added or a byte cut:
    /// not verified.
    @Test func everyChangedByteIsNotVerified() throws {
        let paired = try Paired()
        let message = paired.message("bytes")
        let good = try paired.macSignature(message)
        for offset in message.indices {
            var changed = message
            changed[offset] ^= 0x20
            #expect(paired.check.check(changed, signature: good, pairing: paired.pairing) == nil, "offset \(offset)")
        }
        #expect(paired.check.check(message + [0x0a], signature: good, pairing: paired.pairing) == nil)
        #expect(paired.check.check(Array(message.dropLast()), signature: good, pairing: paired.pairing) == nil)
    }

    /// The pairing named must be this phone's own: another pairing's digest,
    /// the phone key's own digest, or the digest of the keys swapped is not
    /// verified, however good the signature.
    @Test func anotherPairingIsNotVerified() throws {
        let paired = try Paired()
        let message = paired.message("pairing")
        let good = try paired.macSignature(message)
        let otherMac = try #require(PinnedMacKey(x963: Array(P256.Signing.PrivateKey().publicKey.x963Representation)))
        let macBytes = Array(paired.world.macSigner.publicKey.x963Representation)
        let others: [[UInt8]] = [
            try #require(otherMac.pairingDigest(phoneKey: paired.phoneKey)),
            Array(SHA256.hash(data: paired.phoneKey)),
            Array(SHA256.hash(data: try #require(PairingV2.pairingDigestInput(phoneKey: macBytes, macKey: paired.phoneKey)))),
            Array(paired.pairing.dropLast()), [], Array(repeating: 0, count: 32),
            // #362: the phone's own digest with one byte appended.
            paired.pairing + [0],
        ]
        for other in others {
            #expect(paired.check.check(message, signature: good, pairing: other) == nil)
        }
    }

    /// No pinned key: an unpaired phone, an item in an earlier form, a key
    /// whose public half doesn't read. Nothing is verified, and nothing
    /// falls back to "unsigned is fine".
    @Test func noPinnedKeyVerifiesNothing() throws {
        let paired = try Paired()
        let message = paired.message("unpinned")
        let good = try paired.macSignature(message)
        paired.world.enclave.noPublicHalf = true
        #expect(paired.check.check(message, signature: good, pairing: paired.pairing) == nil, "the public half doesn't read")
        paired.world.enclave.noPublicHalf = false
        let block = try #require(paired.world.committedBlock())
        #expect(paired.world.store.write(StoredSigningKey(itemData: block, enrollment: PhoneKeyringTests.before), to: .committed))
        #expect(paired.check.check(message, signature: good, pairing: paired.pairing) == nil, "the earlier form")
        _ = paired.world.store.delete(.committed)
        #expect(paired.check.check(message, signature: good, pairing: paired.pairing) == nil, "unpaired")
        let never = MacSignature(keyring: PhoneKeyringTests.World().keyring)
        #expect(never.check(message, signature: good, pairing: paired.pairing) == nil)
        #expect(never.check(message, signature: nil, pairing: paired.pairing) == nil)
    }

    /// The pinned key is read from the committed item at each check: after
    /// a re-pair, the earlier Mac key's signature verifies nothing and the
    /// new one's does, through the same check.
    @Test func thePinnedKeyIsNeverKeptAcrossARepair() throws {
        let paired = try Paired()
        let message = paired.message("repair")
        let earlier = try paired.macSignature(message)
        #expect(paired.check.check(message, signature: earlier, pairing: paired.pairing) != nil)
        let nextSigner = P256.Signing.PrivateKey()
        let next = try #require(PinnedMacKey(x963: Array(nextSigner.publicKey.x963Representation)))
        let phoneKey = try #require(paired.world.keyring.makeProvisional(pinning: next))
        #expect(paired.check.check(message, signature: earlier, pairing: paired.pairing) != nil, "provisional until the confirm")
        #expect(paired.world.keyring.commitProvisional(pinning: next))
        let pairing = try #require(next.pairingDigest(phoneKey: phoneKey))
        let renamed = Array("fixture-repair\n".utf8) + pairing
        #expect(paired.check.check(message, signature: earlier, pairing: paired.pairing) == nil, "the earlier pairing is gone")
        #expect(paired.check.check(renamed, signature: try paired.macSignature(renamed), pairing: pairing) == nil,
                "the earlier Mac key signs for no pairing now")
        let verified = paired.check.check(renamed, signature: try paired.macSignature(renamed, by: nextSigner), pairing: pairing)
        #expect(verified?.pairing == pairing)
    }

    /// Both forms of one ECDSA signature verify (the check is ECDSA's, not a
    /// comparison of signature bytes); nothing here keeps a signature.
    @Test func bothFormsOfOneSignatureVerify() throws {
        let paired = try Paired()
        let message = paired.message("forms")
        let good = try paired.macSignature(message)
        let order: [UInt8] = PairingFingerprintVectorTests.bytes("ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551")
        let s = Array(good.suffix(32))
        var other = [UInt8](repeating: 0, count: 32)
        var borrow = 0
        for index in stride(from: 31, through: 0, by: -1) {
            let difference = Int(order[index]) - Int(s[index]) - borrow
            other[index] = UInt8((difference + 256) % 256)
            borrow = difference < 0 ? 1 : 0
        }
        let twin = good.prefix(32) + Data(other)
        #expect(twin != good)
        #expect(paired.check.check(message, signature: twin, pairing: paired.pairing) != nil)
    }

    // MARK: The locks

    typealias Source = CloudKitStructureTests.Source
    static let appDir = CloudKitStructureTests.appDir
    static let signatureFile = "\(appDir)/Model/MacSignature.swift"
    static let keyringFile = "\(appDir)/Model/PhoneKeyring.swift"
    static let ceremonyFile = "\(appDir)/Model/PairingCeremony.swift"
    static let fixturesDir = "\(appDir)/Fixtures/"

    static func app() throws -> [Source] {
        try CloudKitStructureTests.swiftFiles(under: appDir)
    }

    static func mutate(_ sources: [Source], _ path: String, _ transform: (String) -> String) -> [Source] {
        sources.map { $0.path == path ? ($0.path, transform($0.text)) : $0 }
    }

    static func code(_ app: [Source], fixtures: Bool = true) -> [Source] {
        app.filter { fixtures || !$0.path.hasPrefix(fixturesDir) }.map { ($0.path, CloudKitStructureTests.codeOnly($0.text)) }
    }

    /// 1. A Mac key reaches the wire's builders and the signature check as a
    ///    `PinnedMacKey` alone. The label `macKey:` (a raw Mac key handed to
    ///    a `PairingV2` builder) is written in the pinned key's own methods
    ///    only; a reader's raw `macKey` goes straight into the pinned key's
    ///    initializer, at the two wrap sites; and CryptoKit's public key,
    ///    signature type and check are named in this one file only.
    ///    AMENDED (#362): the pinned key's own check (`verifies`) is named
    ///    at its declaration and its one call, in `MacSignature.check`, so no
    ///    second road reaches it with no pairing compared and no
    ///    `MacVerified`; and the `PairingV2` builders that take a Mac key
    ///    are named, as words, on the pinned key's own lines alone, so a
    ///    builder taken as a value (no `macKey:` label) is a site too.
    static let builderSites = CloudKitStructureTests.appSites([
        "Model/MacSignature.swift": [
            "PairingV2.pairingDigestInput(phoneKey: phoneKey, macKey: x963).map { Array(SHA256.hash(data: $0)) }": 1,
            "PairingV2.confirmationMessage(wireVersion: ApprovalWire.wireVersion, phoneKey: phoneKey, macKey: x963)": 1,
            "PairingV2.proofMessage(nonce: nonce, phoneKey: phoneKey, macKey: x963)": 1,
            "PairingV2.phoneItem(keyBlock: Array(keyBlock), macKey: x963)": 1,
            "PairingV2.payload(nonce: nonce, macKey: x963)": 1],
    ])
    static let readerSites = CloudKitStructureTests.appSites([
        "Model/PairingCeremony.swift": [
            "guard let read = PairingV2.readPayload(code.payload), let mac = PinnedMacKey(x963: read.macKey) else { return nil }": 1],
        "Model/PhoneKeyring.swift": [
            "guard let read = PairingV2.readPhoneItem(Array(stored.itemData)), let mac = PinnedMacKey(x963: read.macKey) else { return nil }": 1],
    ])
    static let checkSites = CloudKitStructureTests.appSites([
        "Model/MacSignature.swift": [
            "(try? P256.Signing.PublicKey(x963Representation: x963)) != nil else { return nil }": 1,
            "let key = try? P256.Signing.PublicKey(x963Representation: x963),": 1,
            "let parsed = try? P256.Signing.ECDSASignature(rawRepresentation: signature) else { return false }": 1,
            "return key.isValidSignature(parsed, for: SHA256.hash(data: message))": 1],
    ])
    static let checkAPI = #"\bP256\s*\.\s*Signing\s*\.\s*(?:PublicKey|ECDSASignature)\b|\bisValidSignature\b"#
    /// #362: the pinned key's own check, at its declaration and its one call.
    static let verifiesSites = CloudKitStructureTests.appSites([
        "Model/MacSignature.swift": ["fileprivate func verifies(_ signature: Data, over message: [UInt8]) -> Bool {": 1,
                                     "pinned.mac.verifies(signature, over: message) else { return nil }": 1],
    ])
    /// #362: the `PairingV2` builders that take a Mac key, as words.
    static let macKeyBuilders = #"\bPairingV2\s*\.\s*(?:pairingDigestInput|confirmationMessage|proofMessage|phoneItem|payload)\b"#

    static func rawKeyFailures(_ app: [Source]) -> [String] {
        let all = code(app)
        var failures: [String] = []
        failures += CloudKitStructureTests.appSiteFailures(#"\bmacKey\s*:"#, in: all, allowed: builderSites,
                                                           rule: "a raw Mac key reaches the wire's builders only inside the pinned key")
        failures += CloudKitStructureTests.appSiteFailures(#"\.\s*macKey\b"#, in: all, allowed: readerSites,
                                                           rule: "a reader's Mac key goes straight into the pinned key's initializer")
        failures += CloudKitStructureTests.appSiteFailures(checkAPI, in: all, allowed: checkSites,
                                                           rule: "a Mac key is read and a signature checked in the pinned key alone")
        failures += CloudKitStructureTests.appSiteFailures(#"\bverifies\b"#, in: all, allowed: verifiesSites,
                                                           rule: "the pinned key's check is reached by MacSignature.check alone")
        failures += CloudKitStructureTests.appSiteFailures(macKeyBuilders, in: all, allowed: builderSites,
                                                           rule: "a builder that takes a Mac key is named inside the pinned key alone")
        return failures
    }

    @Test func aMacKeyIsUsedAsThePinnedKeyAlone() throws {
        let app = try Self.app()
        #expect(app.contains { $0.path == Self.signatureFile }, "vacuity: the scan sees the pinned key's file")
        #expect(Self.rawKeyFailures(app).isEmpty, "\(Self.rawKeyFailures(app))")
        let mutants: [(String, [Source])] = [
            ("the proof built from the raw scanned key", Self.mutate(app, Self.ceremonyFile) {
                $0 + "\nfunc spare(r: (nonce: [UInt8], macKey: [UInt8]), p: [UInt8]) -> [UInt8]? "
                    + "{ PairingV2.proofMessage(nonce: r.nonce, phoneKey: p, macKey: r.macKey) }" }),
            ("the item built from a raw key", Self.mutate(app, Self.keyringFile) {
                $0 + "\nfunc spare(b: [UInt8], m: [UInt8]) -> [UInt8]? { PairingV2.phoneItem(keyBlock: b, macKey: m) }" }),
            ("the code taken over a raw key", Self.mutate(app, "\(Self.appDir)/Model/KeyFingerprint.swift") {
                $0 + "\nfunc spare(p: [UInt8], m: [UInt8]) -> [UInt8]? { PairingV2.pairingDigestInput(phoneKey: p, macKey: m) }" }),
            ("a reader's raw key kept", Self.mutate(app, Self.keyringFile) {
                $0 + "\nfunc spare(i: [UInt8]) -> [UInt8]? { PairingV2.readPhoneItem(i)?.macKey }" }),
            ("a signature checked elsewhere", Self.mutate(app, "\(Self.appDir)/Model/RequestInbox.swift") {
                $0 + "\nfunc spare(k: P256.Signing.PublicKey, s: P256.Signing.ECDSASignature, d: SHA256Digest) -> Bool "
                    + "{ k.isValidSignature(s, for: d) }" }),
            ("a fixture checking a raw key", Self.mutate(app, "\(Self.fixturesDir)FixturePairing.swift") {
                $0 + "\nfunc spare(m: [UInt8]) -> Bool { (try? P256.Signing.PublicKey(x963Representation: m)) != nil }" }),
            ("the pinned key's check without its curve read", Self.mutate(app, Self.signatureFile) {
                $0.replacingOccurrences(of: "              (try? P256.Signing.PublicKey(x963Representation: x963)) != nil else { return nil }",
                                        with: "              true else { return nil }") }),
            // #362: a second road to the pinned key's check, in its own file
            // and elsewhere, and a builder that takes a Mac key held as a
            // value (no label to read).
            ("a second caller of the pinned key's check", Self.mutate(app, Self.signatureFile) {
                $0 + "\n/// spare\nfunc spareSignatureCheck(_ mac: PinnedMacKey, _ signature: Data, _ message: [UInt8]) -> Bool {\n"
                    + "    mac.verifies(signature, over: message)\n}\n" }),
            ("the pinned key's check unapplied", Self.mutate(app, Self.signatureFile) {
                $0 + "\nfunc spare(_ mac: PinnedMacKey) -> Bool { let v = mac.verifies; return v(Data(), []) }" }),
            ("a builder taken as a value", Self.mutate(app, Self.keyringFile) {
                $0 + "\nfunc spare(b: [UInt8], m: [UInt8]) -> [UInt8]? { let make = PairingV2.phoneItem; return make(b, m) }" }),
            ("a builder taken as a value, spaced", Self.mutate(app, "\(Self.appDir)/Model/KeyFingerprint.swift") {
                $0 + "\nlet spare = PairingV2 . pairingDigestInput" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != app.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.rawKeyFailures(mutant).isEmpty, "canary '\(name)' did not bite")
        }
        // A doc comment may name the shapes.
        #expect(Self.rawKeyFailures(Self.mutate(app, Self.keyringFile) {
            $0 + "\n/// never PairingV2.phoneItem(keyBlock: b, macKey: m), never k.isValidSignature(s, for: d)"
        }).isEmpty)
    }

    /// 2. Built at pinned sites only: a pinned key outside Fixtures/ from the
    ///    two readers alone; a verified message by the check alone, once; a
    ///    scanned pairing by the ceremony's scan alone, from the camera's
    ///    code. None of them unnamed (the app has no implicit `.init(`).
    ///    AMENDED (#362): the verified message's one initializer is
    ///    `fileprivate`, on its pinned line; and the check is built at one
    ///    site, the fixture board's, over its software keyring.
    static let pinnedBuilt = CloudKitStructureTests.appSites([
        "Model/MacSignature.swift": ["var description: String { \"PinnedMacKey(redacted)\" }": 1],
        "Model/PairingCeremony.swift": [
            "guard let read = PairingV2.readPayload(code.payload), let mac = PinnedMacKey(x963: read.macKey) else { return nil }": 1],
        "Model/PhoneKeyring.swift": [
            "guard let read = PairingV2.readPhoneItem(Array(stored.itemData)), let mac = PinnedMacKey(x963: read.macKey) else { return nil }": 1],
    ])
    static let verifiedBuilt = CloudKitStructureTests.appSites([
        "Model/MacSignature.swift": ["return MacVerified(message: message, pairing: pairing)": 1],
    ])
    static let scanSites = CloudKitStructureTests.appSites([
        "Model/PairingCeremony.swift": [
            "guard let scan = ScannedPairing(code) else {": 1,
            "static func response(_ scan: ScannedPairing, publicKey: [UInt8], keyring: PhoneKeyring, match: any BiometricMatch) -> PairingResponse? {": 1,
            "struct ScannedPairing: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {": 1,
            "var description: String { \"ScannedPairing(redacted)\" }": 1],
    ])
    static let scanInit = "init?(_ code: ScannedCode) {"
    /// #362: the verified message's one initializer, private to the check's
    /// file; and the check itself built at one site, the fixture board's.
    /// AMENDED (#368): and at the one live site, the live board's
    /// (`RequestInbox.liveReplies`), over the live inbox's own keyring: two
    /// sites, each building it once for its board.
    static let verifiedInit = "fileprivate init(message: [UInt8], pairing: [UInt8]) {"
    static let liveBoardLine = "return ReplyBoard(mac: MacSignature(keyring: keyring), keyring: keyring, biometrics: biometrics, source: source,"
    static let signatureBuilt = CloudKitStructureTests.appSites([
        "Fixtures/FixtureReplies.swift": ["return ReplyBoard(mac: MacSignature(keyring: keyring), keyring: keyring, biometrics: biometrics,": 1],
        "Model/RequestInbox.swift": [liveBoardLine: 1],
    ])

    static func constructionFailures(_ app: [Source]) -> [String] {
        var failures: [String] = []
        for copy in CloudKitStructureTests.constructorScanCopies(code(app, fixtures: false)) {
            failures += CloudKitStructureTests.appSiteFailures(#"\bPinnedMacKey\s*(?:\.\s*init\s*)?\("#, in: copy, allowed: pinnedBuilt,
                                                               rule: "outside Fixtures/ a Mac key is pinned by the two strict readers alone")
        }
        for copy in CloudKitStructureTests.constructorScanCopies(code(app)) {
            failures += CloudKitStructureTests.appSiteFailures(#"\bMacVerified\s*(?:\.\s*init\s*)?\("#, in: copy, allowed: verifiedBuilt,
                                                               rule: "a verified message is made by the check alone")
            failures += CloudKitStructureTests.appSiteFailures(#"\bMacSignature\s*(?:\.\s*init\s*)?\("#, in: copy,
                                                               allowed: signatureBuilt,
                                                               rule: "the check is built for the fixture board and the live board alone")
        }
        let signature = CloudKitStructureTests.codeOnly(app.first { $0.path == signatureFile }?.text ?? "")
        if let verified = CloudKitStructureTests.body(after: "struct MacVerified: Sendable {", in: signature) {
            if CloudKitStructureTests.occurrences(of: verifiedInit, in: verified) != 1
                || CloudKitStructureTests.matchCount(#"\binit\s*[?!]?\s*\("#, in: verified) != 1 {
                failures.append("a verified message has one initializer, private to the check's file")
            }
        } else {
            failures.append("MacVerified moved (the lock would be vacuous)")
        }
        failures += CloudKitStructureTests.appSiteFailures(#"\bScannedPairing\b"#, in: code(app), allowed: scanSites,
                                                           rule: "a scanned pairing is made by the ceremony's scan alone")
        let ceremony = CloudKitStructureTests.codeOnly(app.first { $0.path == ceremonyFile }?.text ?? "")
        if CloudKitStructureTests.occurrences(of: scanInit, in: ceremony) != 1
            || CloudKitStructureTests.matchCount(#"\binit\s*[?!]?\s*\("#, in: ceremony) != 2 {
            failures.append("a scanned pairing has one initializer, over the camera's code")
        }
        for type in ["PinnedMacKey", "MacVerified", "ScannedPairing", "PhoneKeyItem"] {
            for (path, text) in code(app) {
                for copy in CloudKitStructureTests.constructorScanCopies(text)
                where CloudKitStructureTests.hits(RecordPathStructureTests.indirectConstructionPattern(type), in: copy) {
                    failures.append("\(path) reaches \(type)'s constructor unnamed")
                }
            }
        }
        failures += RecordPathStructureTests.implicitInitFailures(app, rule: "the pinned key's values are built by name only")
        return CloudKitStructureTests.unique(failures)
    }

    @Test func thePinnedValuesAreBuiltAtTheirSitesAlone() throws {
        let app = try Self.app()
        #expect(Self.constructionFailures(app).isEmpty, "\(Self.constructionFailures(app))")
        let inbox = "\(Self.appDir)/Model/RequestInbox.swift"
        let mutants: [(String, [Source])] = [
            ("a Mac key pinned from anywhere", Self.mutate(app, inbox) { $0 + "\nlet spare = PinnedMacKey(x963: [4])" }),
            ("a Mac key pinned unnamed", Self.mutate(app, inbox) { $0 + "\nlet spare = PinnedMacKey.init" }),
            ("a verified message made elsewhere", Self.mutate(app, inbox) {
                $0 + "\nlet spare = MacVerified(message: [], pairing: [])" }),
            ("a second verified message in the check's file", Self.mutate(app, Self.signatureFile) {
                $0 + "\nfunc spare() -> MacVerified { MacVerified(message: [], pairing: []) }" }),
            ("a verified message by an extension", Self.mutate(app, inbox) { $0 + "\nextension MacVerified {}" }),
            ("a scanned pairing from a string", Self.mutate(app, Self.ceremonyFile) {
                $0.replacingOccurrences(of: "    init?(_ code: ScannedCode) {",
                                        with: "    init?(text: String) { return nil }\n\n    init?(_ code: ScannedCode) {") }),
            ("a scanned pairing held elsewhere", Self.mutate(app, inbox) { $0 + "\nfunc spare(s: ScannedPairing) {}" }),
            ("a key item read unnamed", Self.mutate(app, inbox) { $0 + "\nlet spare = PhoneKeyItem.self" }),
            // #362: the verified message's initializer opened to the app, a
            // second one, and the check built a second time or outside
            // Fixtures/.
            ("the verified message's initializer not fileprivate", Self.mutate(app, Self.signatureFile) {
                $0.replacingOccurrences(of: "    fileprivate init(message: [UInt8], pairing: [UInt8]) {", with: "    init(message: [UInt8], pairing: [UInt8]) {") }),
            ("a second initializer for the verified message", Self.mutate(app, Self.signatureFile) {
                $0.replacingOccurrences(of: "    fileprivate init(message: [UInt8], pairing: [UInt8]) {",
                                        with: "    init(spare: Int) { message = []; pairing = [] }\n\n    fileprivate init(message: [UInt8], pairing: [UInt8]) {") }),
            ("a second check built in the fixtures", Self.mutate(app, "\(Self.fixturesDir)FixtureReplies.swift") {
                $0 + "\nfunc spare(k: PhoneKeyring) -> MacSignature { MacSignature(keyring: k) }" }),
            ("a check built outside the fixtures", Self.mutate(app, inbox) {
                $0 + "\nfunc spare(k: PhoneKeyring) -> MacSignature { MacSignature.init(keyring: k) }" }),
            // #368: a second check at the live site, or one built elsewhere
            // in the live inbox's file.
            ("a second check at the live site", Self.mutate(app, inbox) {
                $0.replacingOccurrences(of: Self.liveBoardLine,
                                        with: "_ = MacSignature(keyring: keyring)\n        " + Self.liveBoardLine) }),
            ("a check built in the live inbox's factory", Self.mutate(app, inbox) {
                $0.replacingOccurrences(of: "            let database = CloudKitAlertSource.makeLiveApprovalDatabase()\n",
                                        with: "            let database = CloudKitAlertSource.makeLiveApprovalDatabase()\n"
                                            + "            _ = MacSignature(keyring: keyring)\n") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != app.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.constructionFailures(mutant).isEmpty, "canary '\(name)' did not bite")
        }
        // A fixture pins its own Mac key (it does); a doc comment names the shapes.
        #expect(Self.constructionFailures(Self.mutate(app, "\(Self.fixturesDir)FixturePairing.swift") {
            $0 + "\nlet spareMac = PinnedMacKey(x963: [4])\n/// never MacVerified(message: m, pairing: p) elsewhere"
        }).isEmpty)
    }

    /// 3. Only the confirm introduces a Mac key into the committed item. The
    ///    key item is built at one site outside Fixtures/, the scan's
    ///    provisional item; the committed item is written at two, the
    ///    confirm's copy of the provisional item's bytes and the enrollment
    ///    refresh's same bytes; and the keyring keeps no pinned key.
    ///    AMENDED (#362): and the keyring writes its store on those three
    ///    lines alone, so a write to a slot handed in as a value is a site.
    static let itemBuilt = CloudKitStructureTests.appSites([
        "Model/MacSignature.swift": ["func phoneItem(keyBlock: Data) -> [UInt8]? {": 1,
                                     "PairingV2.phoneItem(keyBlock: Array(keyBlock), macKey: x963)": 1],
        "Model/PhoneKeyring.swift": ["let data = mac.phoneItem(keyBlock: made.keyData),": 1],
    ])
    static let committedWrites = CloudKitStructureTests.appSites([
        "Model/PhoneKeyring.swift": [
            "_ = store.write(StoredSigningKey(itemData: key.stored.itemData, enrollment: now), to: .committed)": 1,
            "guard case .found(let key) = item(.provisional), key.mac == mac, store.write(key.stored, to: .committed) else { return false }": 1],
    ])
    static let provisionalWrite = "store.write(StoredSigningKey(itemData: Data(data), enrollment: enrollment.current()), to: .provisional) else {"
    /// #362: every write the keyring makes to its store, on its three
    /// lines: the refresh's same bytes, the scan's provisional item and the
    /// confirm's copy. A write to a slot handed in as a value is a new site.
    static let storeWrites: [String: Int] = [
        "_ = store.write(StoredSigningKey(itemData: key.stored.itemData, enrollment: now), to: .committed)": 1,
        provisionalWrite: 1,
        "guard case .found(let key) = item(.provisional), key.mac == mac, store.write(key.stored, to: .committed) else { return false }": 1,
    ]
    static let keyringStored: [String: Int] = ["private let store: any SigningKeyStore": 1, "private let enclave: any SigningEnclave": 1,
                                               "private let enrollment: any EnrollmentState": 1, "private var unpairedItself = false": 1]

    static func committedItemFailures(_ app: [Source]) -> [String] {
        var failures: [String] = []
        let live = code(app, fixtures: false)
        failures += CloudKitStructureTests.appSiteFailures(#"\bphoneItem\s*\("#, in: live, allowed: itemBuilt,
                                                           rule: "a key item is built at the scan alone, as the provisional item")
        failures += CloudKitStructureTests.appSiteFailures(#"\bto:\s*\.committed\b"#, in: code(app).filter { !$0.path.hasPrefix(fixturesDir) },
                                                           allowed: committedWrites,
                                                           rule: "the committed item is written by the confirm's copy and the same-bytes refresh alone")
        let keyring = CloudKitStructureTests.codeOnly(app.first { $0.path == keyringFile }?.text ?? "")
        if CloudKitStructureTests.occurrences(of: provisionalWrite, in: keyring) != 1 {
            failures.append("the built item is written to the provisional slot")
        }
        failures += CloudKitStructureTests.siteFailures(#"\bstore\s*\.\s*write\s*\("#, in: keyring, file: keyringFile, allowed: storeWrites,
                                                       rule: "the keyring writes its store on its three lines alone")
        if let body = CloudKitStructureTests.body(after: "final class PhoneKeyring {", in: keyring) {
            let stored = CloudKitStructureTests.siteTally(#"(?m)^    (?:\w+ |\w+\(\w+\) )*(?:var|let) "#, in: "\n" + body)
            if stored != keyringStored {
                failures.append("the keyring keeps no pinned key or pairing: its stored properties are \(stored)")
            }
        } else {
            failures.append("the keyring moved (the lock would be vacuous)")
        }
        let signature = CloudKitStructureTests.codeOnly(app.first { $0.path == signatureFile }?.text ?? "")
        if let body = CloudKitStructureTests.body(after: "struct MacSignature {", in: signature) {
            let stored = CloudKitStructureTests.siteTally(#"(?m)^    (?:\w+ |\w+\(\w+\) )*(?:var|let) "#, in: "\n" + body)
            if stored != ["let keyring: PhoneKeyring": 1] {
                failures.append("the check keeps nothing but the keyring: \(stored)")
            }
        } else {
            failures.append("the check moved (the lock would be vacuous)")
        }
        return failures
    }

    @Test func onlyTheConfirmPutsAMacKeyInTheCommittedItem() throws {
        let app = try Self.app()
        #expect(Self.committedItemFailures(app).isEmpty, "\(Self.committedItemFailures(app))")
        let keyring = Self.keyringFile
        let mutants: [(String, [Source])] = [
            ("the scan writes the committed item", Self.mutate(app, keyring) {
                $0.replacingOccurrences(of: "enrollment: enrollment.current()), to: .provisional) else {",
                                        with: "enrollment: enrollment.current()), to: .committed) else {") }),
            ("the refresh rebuilds the item", Self.mutate(app, keyring) {
                $0.replacingOccurrences(of: "StoredSigningKey(itemData: key.stored.itemData, enrollment: now)",
                                        with: "StoredSigningKey(itemData: Data(key.mac.phoneItem(keyBlock: key.keyData) ?? []), enrollment: now)") }),
            ("a second committed write", Self.mutate(app, keyring) {
                $0 + "\nextension PhoneKeyring { func spare(s: any SigningKeyStore, k: StoredSigningKey) { _ = s.write(k, to: .committed) } }" }),
            ("an item built elsewhere", Self.mutate(app, Self.ceremonyFile) {
                $0 + "\nfunc spare(m: PinnedMacKey) -> [UInt8]? { m.phoneItem(keyBlock: Data([1])) }" }),
            ("the keyring keeps a pinned key", Self.mutate(app, keyring) {
                $0.replacingOccurrences(of: "    private var unpairedItself = false\n",
                                        with: "    private var unpairedItself = false\n    private var pinned: PinnedMacKey?\n") }),
            ("the check keeps a pairing", Self.mutate(app, Self.signatureFile) {
                $0.replacingOccurrences(of: "    let keyring: PhoneKeyring\n", with: "    let keyring: PhoneKeyring\n    var last: PinnedPairing?\n") }),
            // #362: a write to a slot handed in as a value, inside the
            // keyring's own body (no `.committed` literal to read).
            ("a write to a slot value", Self.mutate(app, keyring) {
                $0.replacingOccurrences(of: "    /// `slot`'s item, read strictly.\n    private func item(_ slot: KeySlot) -> ItemRead {\n",
                                        with: "    /// spare\n    func spareWrite(_ key: StoredSigningKey, _ slot: KeySlot) -> Bool { store.write(key, to: slot) }\n\n"
                                            + "    /// `slot`'s item, read strictly.\n    private func item(_ slot: KeySlot) -> ItemRead {\n") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != app.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.committedItemFailures(mutant).isEmpty, "canary '\(name)' did not bite")
        }
        // A fixture writes its own committed item (the request fixtures do).
        #expect(Self.committedItemFailures(Self.mutate(app, "\(Self.fixturesDir)FixtureRequests.swift") {
            $0 + "\nfunc spare(s: MemorySigningKeyStore, k: StoredSigningKey) { _ = s.write(k, to: .committed) }"
        }).isEmpty)
    }

    /// 4. No source of the phone app names the earlier version's pairing
    ///    builders, its payload reader or its pairing domains: a pairing is v2
    ///    or nothing.
    /// AMENDED (#362): `pairingNonce` as a word, so the reader named with no
    /// call after it (held as a value) is caught; the two size constants
    /// (`pairingNonceByteCount`, `pairingNonceCharacterCount`) are other
    /// words.
    static let earlierPairing = [#"\bpairingPayload\b"#, #"\bpairingNonce\b"#, #"\bpairingConfirmationMessage\b"#,
                                 #"\bpairingProofMessage\b"#, #"\bpairingRecordNameInput\b"#, #"\bpairDomain\b"#,
                                 #"\bpairConfirmDomain\b"#, #"\bpairProofDomain\b"#, #"\bpairNameLabel\b"#,
                                 #"napcat-pair-(?:name-|confirm-|proof-)?v1\b"#]

    static func earlierPairingFailures(_ app: [Source]) -> [String] {
        code(app).flatMap { path, text in
            earlierPairing.filter { CloudKitStructureTests.hits($0, in: text) }.map { "'\($0)' in \(path) — a pairing is v2 or nothing" }
        }
    }

    @Test func noSourceNamesTheEarlierPairing() throws {
        let app = try Self.app()
        #expect(app.count > 40, "vacuity: the scan sees the app")
        #expect(Self.earlierPairingFailures(app).isEmpty, "\(Self.earlierPairingFailures(app))")
        let plants = ["ApprovalSigning.pairingPayload(nonce: n)", "ApprovalSigning.pairingNonce(fromPayload: p)",
                      "ApprovalSigning.pairingConfirmationMessage(wireVersion: 1, publicKey: k)",
                      "ApprovalSigning.pairingProofMessage(nonce: n, publicKey: k)", "ApprovalSigning.pairingRecordNameInput(nonce: n)",
                      "ApprovalSigning.pairDomain", "ApprovalSigning.pairConfirmDomain", "ApprovalSigning.pairProofDomain",
                      "ApprovalSigning.pairNameLabel", "\"napcat-pair-v1\"", "\"napcat-pair-name-v1\"",
                      // #362: the reader named as a value, held in a local.
                      "{ (t: String) -> [UInt8]? in let read = ApprovalSigning.pairingNonce; return read(t) }"]
        for plant in plants {
            for file in [Self.ceremonyFile, "\(Self.fixturesDir)FixturePairing.swift"] {
                let mutant = Self.mutate(app, file) { $0 + "\nlet spare = \(plant)" }
                #expect(!Self.earlierPairingFailures(mutant).isEmpty, "canary '\(plant)' in \(file) did not bite")
            }
        }
        // The shared sizes and the record name's renderer are v2's too; a doc
        // comment may name the earlier version.
        #expect(Self.earlierPairingFailures(Self.mutate(app, Self.ceremonyFile) {
            $0 + "\nlet spare = ApprovalSigning.pairingNonceByteCount + ApprovalSigning.pairingNonceCharacterCount"
                + "\nlet spare2 = ApprovalSigning.pairingRecordName(digest: [])\n/// never ApprovalSigning.pairingPayload(nonce:)"
        }).isEmpty)
    }

    /// 5. Nothing of a pairing is logged by the files that hold the Mac key,
    ///    the nonce or the block: no logger, no print, no dump. AMENDED
    ///    (#362): and the key store's own logger, on its pinned lines alone.
    static let quietFiles = ["Model/MacSignature.swift", "Model/PhoneKeyring.swift", "Model/KeyFingerprint.swift", "Model/PairingCeremony.swift"]
    static let logging = [#"\bLogger\b"#, #"\blogger\b"#, #"\bos_log\b"#, #"\bNSLog\b"#, #"\b(?:print|debugPrint|dump)\s*\("#, #"\bOSLog\b"#]
    /// AMENDED (#362): the key store's file has a logger of its own and
    /// handles the item's bytes; its logger is named on its declaration and
    /// its five lines alone, each a slot's name or a status, nothing else.
    static let keyStoreFile = "\(appDir)/Live/KeychainSigningKeyStore.swift"
    static let keyStoreLoggerSites: [String: Int] = [
        "private static let logger = Logger(subsystem: \"com.muratalkan.napcat.phone\", category: \"signing\")": 1,
        "Self.logger.error(\"keychain: the \\(slot.rawValue, privacy: .public) item holds no key\")": 1,
        "Self.logger.error(\"keychain: read failed (OSStatus \\(answer.status, privacy: .public))\")": 1,
        "Self.logger.error(\"keychain: update failed (OSStatus \\(updated, privacy: .public))\")": 1,
        "Self.logger.error(\"keychain: add failed (OSStatus \\(added, privacy: .public))\")": 1,
        "Self.logger.error(\"keychain: delete failed (OSStatus \\(status, privacy: .public))\")": 1,
    ]

    static func loggingFailures(_ app: [Source]) -> [String] {
        let quiet: [String] = quietFiles.flatMap { file in
            let path = "\(appDir)/\(file)"
            let text = CloudKitStructureTests.codeOnly(app.first { $0.path == path }?.text ?? "")
            return logging.filter { CloudKitStructureTests.hits($0, in: text) }.map { "'\($0)' in \(path) — nothing of a pairing is logged" }
        }
        let store: String = CloudKitStructureTests.codeOnly(app.first { $0.path == keyStoreFile }?.text ?? "")
        return quiet + CloudKitStructureTests.siteFailures(#"\blogger\b"#, in: store, file: keyStoreFile, allowed: keyStoreLoggerSites,
                                                           rule: "the key store logs a slot's name or a status alone")
    }

    @Test func nothingOfAPairingIsLogged() throws {
        let app = try Self.app()
        #expect(Self.quietFiles.allSatisfy { file in app.contains { $0.path == "\(Self.appDir)/\(file)" } }, "vacuity: every file was read")
        #expect(Self.loggingFailures(app).isEmpty, "\(Self.loggingFailures(app))")
        for file in Self.quietFiles {
            for plant in ["print(mac)", "Logger(subsystem: \"x\", category: \"y\").error(\"\\(x)\")", "dump(scan)", "NSLog(\"%@\", x)"] {
                let mutant = Self.mutate(app, "\(Self.appDir)/\(file)") { $0 + "\nfunc spare() { \(plant) }" }
                #expect(!Self.loggingFailures(mutant).isEmpty, "canary '\(plant)' in \(file) did not bite")
            }
        }
        // #362: the key store's file logging the item it writes, and its
        // logger reached on another line.
        let store: String = try #require(app.first { $0.path == Self.keyStoreFile }).text
        #expect(store.contains("        let updated = calls.update(baseQuery(slot), changes(key))\n"), "vacuity: the plant's anchor")
        for (name, mutant) in [
            ("a line holding the item", Self.mutate(app, Self.keyStoreFile) {
                $0.replacingOccurrences(of: "        let updated = calls.update(baseQuery(slot), changes(key))\n",
                                        with: "        Self.logger.error(\"keychain: writing \\(String(describing: key), privacy: .public)\")\n"
                                            + "        let updated = calls.update(baseQuery(slot), changes(key))\n") }),
            ("the logger held elsewhere", Self.mutate(app, Self.keyStoreFile) { $0 + "\nlet spareLog = KeychainSigningKeyStore.logger" }),
        ] {
            #expect(mutant.map { $0.text } != app.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.loggingFailures(mutant).isEmpty, "canary '\(name)' did not bite")
        }
    }
}
