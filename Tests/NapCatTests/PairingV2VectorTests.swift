// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

// MARK: - BEGIN PAIRING V2 VECTORS
// This region is byte-identical in Tests/NapCatTests/PairingV2VectorTests.swift
// and ios/NapCatPhone/NapCatPhoneTests/PairingV2VectorTests.swift: the Mac's
// `PairingV2VectorTwinTests` compares the two, so both devices run these
// exact rows against the one shared builder (NapCatWire's `PairingV2`).

/// Pairing v2 (#351): the canonical bytes of the ceremony over BOTH keys,
/// pinned row for row on BOTH devices. The pinned values come from an
/// independent reference written from the design's byte layouts (another
/// SHA-256, HMAC-SHA256 and base64url implementation over the same bytes,
/// and OpenSSL for the one signature), not from the code under test. The
/// builders assemble bytes only; the digests, MACs and the signature check
/// here are CryptoKit's, as each app will take them.
@Suite struct PairingV2VectorTests {
    // MARK: Keys

    /// Four P-256 public keys in their x9.63 form, each the public half of a
    /// throwaway software key made once with OpenSSL for these rows; no
    /// private half was kept. `phoneKey`'s made `signature` below.
    static let phoneKey = "0424661fdecf99f4b53bfb0fc8f644156e97cd45c6d7657954ecbb108ff4cb7a16b3e51ea2b950bbe47af91bf9bd643afd8a5b6c6da9e4d6a0dc18af3adbd7c2f9"
    static let macKey = "04b3d8750d894a7812002a7e1d82516f90ed135223acab5882de7423d7e0c213784520099d6504bb95d52d592990b68b4eb619850cf228cb27ffe0c84e6bb9f8f3"
    static let otherPhoneKey = "0400d447a2599954781996adf5c4526ba02df30e323340f823e4925563f4b745c76ed717df69d6f8d9f46a39025095cdf0f3de5c9f4c724506658265a799372421"
    static let otherMacKey = "049c72e63db56072e862503d41346d0ca38f0b6abd4b6bf4a467402630bbd4572f96428671abad571a26239e59c6f53f4df01f35247eb5f74e49405a29edfdcb55"

    static let countingNonce = "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"
    static let zerosNonce = "0000000000000000000000000000000000000000000000000000000000000000"
    static let onesNonce = "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"

    // MARK: Rows

    struct Payload: Sendable {
        let name: String
        let nonce: String
        let macKey: String
        let payload: String
    }

    struct RecordName: Sendable {
        let name: String
        let nonce: String
        let input: String
        let recordName: String
    }

    struct Confirmation: Sendable {
        let name: String
        let wireVersion: Int
        let nonce: String
        let phoneKey: String
        let macKey: String
        let message: String
        /// HMAC-SHA256 of the message, keyed by the nonce.
        let mac: String
    }

    struct Proof: Sendable {
        let name: String
        let nonce: String
        let phoneKey: String
        let macKey: String
        let message: String
        let digest: String
    }

    struct PairingDigest: Sendable {
        let name: String
        let phoneKey: String
        let macKey: String
        let input: String
        let digest: String
    }

    struct SelfTest: Sendable {
        let nonce: String
        let message: String
        let digest: String
    }

    struct Item: Sendable {
        let name: String
        let keyBlock: [UInt8]
        let byteCount: Int
        /// The whole item as hex (nil for the largest row: its count and its
        /// digest pin it).
        let bytes: String?
        let digest: String
    }

    static let payloads: [Payload] = [
        Payload(name: "counting", nonce: countingNonce, macKey: macKey,
                payload: "napcat-pair-v2:AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8.BLPYdQ2JSngSACp-HYJRb5DtE1IjrKtYgt50I9fgwhN4RSAJnWUEu5XVLVkpkLaLTrYZhQzyKMsn_-DITmu5-PM"),
        Payload(name: "ones", nonce: onesNonce, macKey: otherMacKey,
                payload: "napcat-pair-v2:__________________________________________8.BJxy5j21YHLoYlA9QTRtDKOPC2q9S2v0pGdAJjC71FcvlkKGcautVxomI55ZxvU_TfAfNSR-tfdOSUBaKe39y1U"),
        Payload(name: "dashUnderscore", nonce: "fbefbefffffffbefbefffffffbefbefffffffbefbefffffffbefbefffffffbef", macKey: otherPhoneKey,
                payload: "napcat-pair-v2:----____----____----____----____----____--8.BADUR6JZmVR4GZat9cRSa6At8w4yM0D4I-SSVWP0t0XHbtcX32nW-Nn0ajkCUJXN8PPeXJ9MckUGZYJlp5k3JCE"),
    ]

    static let recordNames: [RecordName] = [
        RecordName(name: "zeros", nonce: zerosNonce,
                   input: "6e61706361742d706169722d6e616d652d76320000000000000000000000000000000000000000000000000000000000000000",
                   recordName: "9e2a26bbb6706e6e44897d1ec188eefd90f1ccc5a266ab89e5dae638aee8ac39"),
        RecordName(name: "counting", nonce: countingNonce,
                   input: "6e61706361742d706169722d6e616d652d7632000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f",
                   recordName: "3a8e12848fc6e61ecfcb859943b731e3d154457b3247d2830c03b5486d911f32"),
    ]

    static let confirmations: [Confirmation] = [
        Confirmation(name: "counting", wireVersion: 1, nonce: countingNonce, phoneKey: phoneKey, macKey: macKey,
                     message: "6e61706361742d706169722d636f6e6669726d2d76320a7769726556657273696f6e3a310a310a70686f6e654b65793a36350a0424661fdecf99f4b53bfb0fc8f644156e97cd45c6d7657954ecbb108ff4cb7a16b3e51ea2b950bbe47af91bf9bd643afd8a5b6c6da9e4d6a0dc18af3adbd7c2f90a6d61634b65793a36350a04b3d8750d894a7812002a7e1d82516f90ed135223acab5882de7423d7e0c213784520099d6504bb95d52d592990b68b4eb619850cf228cb27ffe0c84e6bb9f8f30a",
                     mac: "61767c72443168226a79b5db05ef5e0f13d22b495e5361b83b7c517366bdf3ed"),
        Confirmation(name: "otherVersionAndNonce", wireVersion: 2, nonce: zerosNonce, phoneKey: phoneKey, macKey: macKey,
                     message: "6e61706361742d706169722d636f6e6669726d2d76320a7769726556657273696f6e3a310a320a70686f6e654b65793a36350a0424661fdecf99f4b53bfb0fc8f644156e97cd45c6d7657954ecbb108ff4cb7a16b3e51ea2b950bbe47af91bf9bd643afd8a5b6c6da9e4d6a0dc18af3adbd7c2f90a6d61634b65793a36350a04b3d8750d894a7812002a7e1d82516f90ed135223acab5882de7423d7e0c213784520099d6504bb95d52d592990b68b4eb619850cf228cb27ffe0c84e6bb9f8f30a",
                     mac: "6c6b69368dea5143a08f78ca2be50f80465d5d77ad6059e0be255a92d5246216"),
    ]

    static let proofs: [Proof] = [
        Proof(name: "counting", nonce: countingNonce, phoneKey: phoneKey, macKey: macKey,
              message: "6e61706361742d706169722d70726f6f662d76320a6e6f6e63653a33320a000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f0a70686f6e654b65793a36350a0424661fdecf99f4b53bfb0fc8f644156e97cd45c6d7657954ecbb108ff4cb7a16b3e51ea2b950bbe47af91bf9bd643afd8a5b6c6da9e4d6a0dc18af3adbd7c2f90a6d61634b65793a36350a04b3d8750d894a7812002a7e1d82516f90ed135223acab5882de7423d7e0c213784520099d6504bb95d52d592990b68b4eb619850cf228cb27ffe0c84e6bb9f8f30a",
              digest: "a167e84a00e70f3417e89de2b7a4338904e6ebddeccf74b2804797cd41e3342f"),
        Proof(name: "otherNonce", nonce: onesNonce, phoneKey: phoneKey, macKey: macKey,
              message: "6e61706361742d706169722d70726f6f662d76320a6e6f6e63653a33320affffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff0a70686f6e654b65793a36350a0424661fdecf99f4b53bfb0fc8f644156e97cd45c6d7657954ecbb108ff4cb7a16b3e51ea2b950bbe47af91bf9bd643afd8a5b6c6da9e4d6a0dc18af3adbd7c2f90a6d61634b65793a36350a04b3d8750d894a7812002a7e1d82516f90ed135223acab5882de7423d7e0c213784520099d6504bb95d52d592990b68b4eb619850cf228cb27ffe0c84e6bb9f8f30a",
              digest: "08296b3f78dc3bc6dd79aea29bdffb5b3218dde9affca8b3ab319ad1d01eccbf"),
        Proof(name: "keysSwapped", nonce: countingNonce, phoneKey: macKey, macKey: phoneKey,
              message: "6e61706361742d706169722d70726f6f662d76320a6e6f6e63653a33320a000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f0a70686f6e654b65793a36350a04b3d8750d894a7812002a7e1d82516f90ed135223acab5882de7423d7e0c213784520099d6504bb95d52d592990b68b4eb619850cf228cb27ffe0c84e6bb9f8f30a6d61634b65793a36350a0424661fdecf99f4b53bfb0fc8f644156e97cd45c6d7657954ecbb108ff4cb7a16b3e51ea2b950bbe47af91bf9bd643afd8a5b6c6da9e4d6a0dc18af3adbd7c2f90a",
              digest: "711d32d3d60e9ae2ea52534a730259feec6d808716e12cc64785dc9110e971d1"),
    ]

    /// `phoneKey`'s ECDSA signature over the `counting` proof, raw (r then s).
    static let signature = "91c24a13dc22bf51742a489172050a33d37fa0ba712617f000234cbcad52341f781b21c3496156ca91e0545f124e7dcaa03f9d1cbd5b1844c984bdd4febb8c0f"
    /// The same signature with s replaced by n - s (n the curve order): the
    /// other valid form of one ECDSA signature.
    static let signatureOtherForm = "91c24a13dc22bf51742a489172050a33d37fa0ba712617f000234cbcad52341f87e4de3bb69ea9366e1faba0edb182351ca75d90e9bc86402a350cedfda79942"

    static let pairingDigests: [PairingDigest] = [
        PairingDigest(name: "phoneAndMac", phoneKey: phoneKey, macKey: macKey,
                      input: "6e61706361742d706169722d6b6579732d76320a70686f6e654b65793a36350a0424661fdecf99f4b53bfb0fc8f644156e97cd45c6d7657954ecbb108ff4cb7a16b3e51ea2b950bbe47af91bf9bd643afd8a5b6c6da9e4d6a0dc18af3adbd7c2f90a6d61634b65793a36350a04b3d8750d894a7812002a7e1d82516f90ed135223acab5882de7423d7e0c213784520099d6504bb95d52d592990b68b4eb619850cf228cb27ffe0c84e6bb9f8f30a",
                      digest: "6e0871ce4d49f6a48f87cafb6d56a5ef45916f02498250b536eabf872bcc627c"),
        PairingDigest(name: "swapped", phoneKey: macKey, macKey: phoneKey,
                      input: "6e61706361742d706169722d6b6579732d76320a70686f6e654b65793a36350a04b3d8750d894a7812002a7e1d82516f90ed135223acab5882de7423d7e0c213784520099d6504bb95d52d592990b68b4eb619850cf228cb27ffe0c84e6bb9f8f30a6d61634b65793a36350a0424661fdecf99f4b53bfb0fc8f644156e97cd45c6d7657954ecbb108ff4cb7a16b3e51ea2b950bbe47af91bf9bd643afd8a5b6c6da9e4d6a0dc18af3adbd7c2f90a",
                      digest: "a03ee7d83747a65099f544e72ea46324bc23476e3841f6f56368121a68b1bc55"),
    ]

    static let selfTest = SelfTest(nonce: onesNonce,
                                   message: "6e61706361742d706169722d73656c66746573742d76320a6e6f6e63653a33320affffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff0a",
                                   digest: "2c459f34cd518e93fe9461e27a949204611929ededf00780041ccfb2a794edf3")

    static let items: [Item] = [
        Item(name: "oneByte", keyBlock: [0x01], byteCount: 102,
             bytes: "6e61706361742d706169722d70686f6e652d76320a6b65793a310a010a6d61633a36350a04b3d8750d894a7812002a7e1d82516f90ed135223acab5882de7423d7e0c213784520099d6504bb95d52d592990b68b4eb619850cf228cb27ffe0c84e6bb9f8f30a",
             digest: "89cb25518fed15957f4faac50f6ab52e8a6b85bd2ca2c6b352c73ff8f7ebd607"),
        Item(name: "softwareKey", keyBlock: Array(0...31), byteCount: 134,
             bytes: "6e61706361742d706169722d70686f6e652d76320a6b65793a33320a000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f0a6d61633a36350a04b3d8750d894a7812002a7e1d82516f90ed135223acab5882de7423d7e0c213784520099d6504bb95d52d592990b68b4eb619850cf228cb27ffe0c84e6bb9f8f30a",
             digest: "245b495ecfe05a01ff2058d05c9d687432e4ef0191fbbe76e3fed7add95fbd1a"),
        Item(name: "largest", keyBlock: (0..<4_096).map { UInt8(truncatingIfNeeded: $0) }, byteCount: 4_200, bytes: nil,
             digest: "e463ecc228651de8df74f2585418433830fbb13278bfac2982b85aa2e472fed5"),
    ]

    // MARK: Helpers (the suite's own hex and base64url: never the wire's)

    static func hex(_ bytes: some Sequence<UInt8>) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    static func bytes(_ hex: String) -> [UInt8] {
        let digits = Array(hex.utf8)
        return stride(from: 0, to: digits.count - 1, by: 2).map {
            UInt8(String(decoding: digits[$0...$0 + 1], as: UTF8.self), radix: 16) ?? 0
        }
    }

    static func sha256(_ bytes: [UInt8]) -> [UInt8] { Array(SHA256.hash(data: bytes)) }

    static func hmacSHA256(_ message: [UInt8], key: [UInt8]) -> [UInt8] {
        Array(HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: key)))
    }

    /// RFC 4648 base64url without padding, by Foundation's encoder.
    static func base64URL(_ bytes: [UInt8]) -> String {
        Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")

    /// The character after `character` in the base64url alphabet: for the
    /// last character of a canonical part, the same bytes with a stray low
    /// bit set (a non-canonical spelling).
    static func next(_ character: Character?) -> String {
        guard let character, let index = alphabet.firstIndex(of: character), index + 1 < alphabet.count else { return "" }
        return String(alphabet[index + 1])
    }

    /// The suite's own item assembler: the domain line, then each field as
    /// `<name>:<count as written>\n<bytes>\n`.
    static func assembled(_ domain: String, _ fields: [(name: String, count: String, value: [UInt8])]) -> [UInt8] {
        var item = Array(domain.utf8) + [0x0a]
        for field in fields { item += Array((field.name + ":" + field.count).utf8) + [0x0a] + field.value + [0x0a] }
        return item
    }

    static func field(_ name: String, _ value: [UInt8]) -> (name: String, count: String, value: [UInt8]) {
        (name, String(value.count), value)
    }

    /// Whether the strict readers take a text or an item at all.
    static func reads(_ payload: String) -> Bool { PairingV2.readPayload(payload) != nil }
    static func reads(_ item: [UInt8]) -> Bool { PairingV2.readPhoneItem(item) != nil }

    /// A key's x9.63 bytes with the first byte replaced.
    static func withFirstByte(_ first: UInt8, _ key: String) -> [UInt8] { [first] + Array(bytes(key).dropFirst()) }

    // MARK: The table itself

    @Test func everyPinnedValueIsLowercaseHex() {
        let keys: [String] = [Self.phoneKey, Self.macKey, Self.otherPhoneKey, Self.otherMacKey]
        let nonces: [String] = Self.payloads.map(\.nonce) + Self.recordNames.map(\.nonce) + [Self.selfTest.nonce]
        var pinned: [String] = keys + nonces
        pinned += Self.recordNames.flatMap { [$0.input, $0.recordName] }
        pinned += Self.confirmations.flatMap { [$0.message, $0.mac] }
        pinned += Self.proofs.flatMap { [$0.message, $0.digest] }
        pinned += Self.pairingDigests.flatMap { [$0.input, $0.digest] }
        pinned += [Self.selfTest.message, Self.selfTest.digest, Self.signature, Self.signatureOtherForm]
        pinned += Self.items.compactMap(\.bytes) + Self.items.map(\.digest)
        #expect(pinned.count == 37, "vacuity: every row's values are checked")
        for value in pinned {
            #expect(!value.isEmpty && value.count % 2 == 0 && value.allSatisfy { "0123456789abcdef".contains($0) },
                    "'\(value.prefix(16))…' is not lowercase hex")
        }
        for key in keys {
            #expect(Self.bytes(key).count == 65 && Self.bytes(key).first == 0x04, "an x9.63 key")
            #expect((try? P256.Signing.PublicKey(x963Representation: Self.bytes(key))) != nil, "a P-256 point")
        }
        #expect(Set(keys).count == keys.count)
    }

    @Test func theSizesArePinned() {
        #expect(PairingV2.macKeyCharacterCount == 87, "65 bytes as unpadded base64url")
        #expect(Self.base64URL(Self.bytes(Self.macKey)).count == PairingV2.macKeyCharacterCount)
        #expect(PairingV2.payloadByteCount == 146, "15 + 43 + 1 + 87")
        #expect(PairingV2.maxKeyBlockByteCount == 4_096)
        #expect(PairingV2.maxPhoneItemByteCount == 4_200, "21 + 9 + 4,097 + 7 + 66")
    }

    // MARK: The pairing QR payload (napcat-pair-v2)

    @Test(arguments: PairingV2VectorTests.payloads)
    func thePayloadIsPinned(_ row: Payload) {
        let nonce = Self.bytes(row.nonce), key = Self.bytes(row.macKey)
        #expect(PairingV2.payload(nonce: nonce, macKey: key) == row.payload, "\(row.name)")
        #expect(row.payload == "napcat-pair-v2:" + Self.base64URL(nonce) + "." + Self.base64URL(key), "\(row.name): the suite's encoder")
        let read = PairingV2.readPayload(row.payload)
        #expect(read?.nonce == nonce && read?.macKey == key, "\(row.name): read back")
        #expect(row.payload.utf8.count == 146, "\(row.name)")
    }

    @Test func thePayloadIsReadStrictly() {
        let valid: String = Self.payloads[0].payload
        let prefix: String = "napcat-pair-v2:"
        let body: String = String(valid.dropFirst(prefix.count))
        let nonceText: String = String(body.prefix(43))
        let keyText: String = String(body.suffix(87))
        #expect(prefix + nonceText + "." + keyText == valid, "vacuity: the parts make the row")
        let nonceShort: String = String(nonceText.dropLast())
        let keyShort: String = String(keyText.dropLast())
        let lastNonce: String = String(nonceText.suffix(1))
        let firstKey: String = String(keyText.prefix(1))
        let keyTail: String = String(keyText.dropFirst())
        let nonceStray: String = Self.next(nonceText.last)
        let keyStray: String = Self.next(keyText.last)
        #expect(nonceStray.count == 1 && keyStray.count == 1, "vacuity: each part's last character has a next one")
        let dashed: String = Self.payloads[2].payload
        #expect(dashed.contains("-") && dashed.contains("_") && valid.contains("-") && valid.contains("_"),
                "vacuity: rows hold both URL-safe characters")
        let standard: String = dashed.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let shape: [(name: String, parts: [String])] = [
            ("empty", [""]),
            ("the prefix only", [prefix]),
            ("the prefix and the nonce only", [prefix, nonceText]),
            ("a v1 prefix", ["napcat-pair-v1:", nonceText, ".", keyText]),
            ("a v1 payload", ["napcat-pair-v1:", nonceText]),
            ("an uppercase prefix", ["NAPCAT-PAIR-V2:", nonceText, ".", keyText]),
            ("another version", ["napcat-pair-v3:", nonceText, ".", keyText]),
            ("no colon", ["napcat-pair-v2", nonceText, ".", keyText]),
            ("no dot", [prefix, nonceText, keyText]),
            ("a letter for the dot", [prefix, nonceText, "A", keyText]),
            ("a dash for the dot", [prefix, nonceText, "-", keyText]),
            ("a colon for the dot", [prefix, nonceText, ":", keyText]),
            ("two dots", [prefix, nonceText, "..", keyText]),
            ("a dot for the last key character", [prefix, nonceText, ".", keyShort, "."]),
            ("a dot for the first nonce character", [prefix, ".", String(nonceText.dropFirst()), ".", keyText]),
            ("the dot one place early", [prefix, nonceShort, ".", lastNonce, keyText]),
            ("the dot one place late", [prefix, nonceText, firstKey, ".", keyTail]),
            ("42 nonce characters", [prefix, nonceShort, ".", keyText]),
            ("44 nonce characters", [prefix, nonceText, "A", ".", keyText]),
            ("86 key characters", [prefix, nonceText, ".", keyShort]),
            ("88 key characters", [prefix, nonceText, ".", keyText, "A"]),
            ("the parts swapped", [prefix, keyText, ".", nonceText]),
            ("the payload twice", [valid, valid]),
            ("the prefix twice", [prefix, valid]),
            ("text before", ["x", valid]),
            ("text after", [valid, "x"]),
        ]
        let characters: [(name: String, parts: [String])] = [
            ("a non-canonical last nonce character", [prefix, nonceShort, nonceStray, ".", keyText]),
            ("a non-canonical last key character", [prefix, nonceText, ".", keyShort, keyStray]),
            ("a key starting 0x02", [prefix, nonceText, ".", Self.base64URL(Self.withFirstByte(0x02, Self.macKey))]),
            ("a key starting 0x03", [prefix, nonceText, ".", Self.base64URL(Self.withFirstByte(0x03, Self.macKey))]),
            ("a key starting 0x00", [prefix, nonceText, ".", Self.base64URL(Self.withFirstByte(0x00, Self.macKey))]),
            ("padding after the nonce", [prefix, nonceText, "=", ".", keyText]),
            ("padding at the end", [valid, "="]),
            ("padding for the last key character", [prefix, nonceText, ".", keyShort, "="]),
            ("standard base64", [standard]),
            ("a NUL", [prefix, nonceText, ".", keyShort, "\u{0}"]),
            ("a non-ASCII letter", [prefix, nonceText, ".", keyShort, "\u{E9}"]),
            ("a fullwidth letter", [prefix, "\u{FF21}", String(nonceText.dropFirst()), ".", keyText]),
            ("a byte order mark", ["\u{FEFF}", valid]),
        ]
        let spacing: [(name: String, parts: [String])] = [
            ("a leading space", [" ", valid]),
            ("a trailing space", [valid, " "]),
            ("a space after the colon", [prefix, " ", nonceText, ".", keyText]),
            ("a space before the dot", [prefix, nonceText, " .", keyText]),
            ("a space after the dot", [prefix, nonceText, ". ", keyText]),
            ("a space for a nonce character", [prefix, String(nonceText.prefix(20)), " ", String(nonceText.dropFirst(21)), ".", keyText]),
            ("a space for a key character", [prefix, nonceText, ".", String(keyText.prefix(40)), " ", String(keyText.dropFirst(41))]),
            ("a space for the dot", [prefix, nonceText, " ", keyText]),
            ("a leading line feed", ["\n", valid]),
            ("a trailing line feed", [valid, "\n"]),
            ("a trailing CRLF", [valid, "\r\n"]),
            ("a line feed for the dot", [prefix, nonceText, "\n", keyText]),
            ("a line feed inside the key", [prefix, nonceText, ".", String(keyText.prefix(40)), "\n", String(keyText.dropFirst(40))]),
            ("a tab inside the nonce", [prefix, String(nonceText.prefix(10)), "\t", String(nonceText.dropFirst(10)), ".", keyText]),
        ]
        for (name, parts) in shape + characters + spacing {
            #expect(!Self.reads(parts.joined()), "\(name) must be refused")
        }
        #expect(shape.count + characters.count + spacing.count == 53, "vacuity: every refusal row runs")
    }

    /// The reader never traps, and whatever it reads is its own one form:
    /// every one-byte change and every cut of a pinned payload is refused or
    /// rebuilds to exactly the text that was read.
    @Test func thePayloadReaderIsTotal() {
        let valid: [UInt8] = Array(Self.payloads[0].payload.utf8)
        let replacements: [UInt8] = [0x00, 0x09, 0x0a, 0x20, 0x2b, 0x2d, 0x2e, 0x2f, 0x3a, 0x3d, 0x41, 0x5f, 0x61, 0x7f, 0xc3, 0xff]
        for offset in valid.indices {
            for byte in replacements where byte != valid[offset] {
                var changed: [UInt8] = valid
                changed[offset] = byte
                let text = String(decoding: changed, as: UTF8.self)
                if let read = PairingV2.readPayload(text) {
                    #expect(PairingV2.payload(nonce: read.nonce, macKey: read.macKey) == text, "offset \(offset): read in one form only")
                }
            }
        }
        for count in 0..<valid.count {
            #expect(!Self.reads(String(decoding: valid.prefix(count), as: UTF8.self)), "the first \(count) bytes")
            #expect(!Self.reads(String(decoding: valid.suffix(count), as: UTF8.self)), "the last \(count) bytes")
        }
        // Vacuity: another nonce letter is another nonce, still read.
        var other: [UInt8] = valid
        other[15] = UInt8(ascii: "B")
        #expect(PairingV2.readPayload(String(decoding: other, as: UTF8.self))?.nonce.first == 0x04)
    }

    @Test func thePayloadBuilderTakesANonceAndAKeyOnly() {
        let nonce = Self.bytes(Self.countingNonce), key = Self.bytes(Self.macKey)
        #expect(PairingV2.payload(nonce: nonce, macKey: key) != nil)
        for count in [0, 16, 31, 33, 64] {
            #expect(PairingV2.payload(nonce: [UInt8](repeating: 7, count: count), macKey: key) == nil, "a \(count)-byte nonce")
        }
        for (name, bad) in Self.badKeys(key) {
            #expect(PairingV2.payload(nonce: nonce, macKey: bad) == nil, "\(name)")
        }
        for seed in 0..<64 {
            let seeded: [UInt8] = (0..<32).map { UInt8(truncatingIfNeeded: $0 * 37 + seed * 11) }
            let payload = PairingV2.payload(nonce: seeded, macKey: key)
            #expect(payload == "napcat-pair-v2:" + Self.base64URL(seeded) + "." + Self.base64URL(key), "seed \(seed): the suite's encoder")
            #expect(payload.flatMap(PairingV2.readPayload)?.nonce == seeded, "seed \(seed) round-trips")
        }
    }

    /// A v2 phone refuses a v1 payload, and a v1 phone's strict read refuses
    /// a v2 payload.
    @Test func aV1PayloadAndAV2PayloadAreNeverReadAsEachOther() throws {
        let nonce = Self.bytes(Self.countingNonce)
        let v1 = try #require(ApprovalSigning.pairingPayload(nonce: nonce))
        #expect(!Self.reads(v1))
        for row in Self.payloads {
            #expect(ApprovalSigning.pairingNonce(fromPayload: row.payload) == nil, "\(row.name)")
        }
    }

    // MARK: The record name (napcat-pair-name-v2)

    @Test(arguments: PairingV2VectorTests.recordNames)
    func theRecordNameIsPinned(_ row: RecordName) throws {
        let nonce = Self.bytes(row.nonce)
        let input = try #require(PairingV2.recordNameInput(nonce: nonce))
        #expect(Self.hex(input) == row.input, "\(row.name)")
        let name = try #require(ApprovalSigning.pairingRecordName(digest: Self.sha256(input)))
        #expect(name == row.recordName && name.count == 64, "\(row.name)")
        let v1Input = try #require(ApprovalSigning.pairingRecordNameInput(nonce: nonce))
        #expect(ApprovalSigning.pairingRecordName(digest: Self.sha256(v1Input)) != name, "\(row.name): never v1's name for the nonce")
    }

    // MARK: The confirmation (napcat-pair-confirm-v2)

    @Test(arguments: PairingV2VectorTests.confirmations)
    func theConfirmationIsPinned(_ row: Confirmation) throws {
        let message = try #require(PairingV2.confirmationMessage(wireVersion: row.wireVersion, phoneKey: Self.bytes(row.phoneKey),
                                                                 macKey: Self.bytes(row.macKey)))
        #expect(Self.hex(message) == row.message, "\(row.name)")
        #expect(Self.hex(Self.hmacSHA256(message, key: Self.bytes(row.nonce))) == row.mac, "\(row.name)")
    }

    /// The MAC covers both keys and its own domain: another phone key,
    /// another Mac key and the v1 message each give another MAC.
    @Test func theConfirmationCoversBothKeys() throws {
        let row = Self.confirmations[0]
        let nonce = Self.bytes(row.nonce)
        let messages: [(String, [UInt8]?)] = [
            ("another phone key", PairingV2.confirmationMessage(wireVersion: 1, phoneKey: Self.bytes(Self.otherPhoneKey),
                                                                macKey: Self.bytes(Self.macKey))),
            ("another Mac key", PairingV2.confirmationMessage(wireVersion: 1, phoneKey: Self.bytes(Self.phoneKey),
                                                              macKey: Self.bytes(Self.otherMacKey))),
            ("the keys swapped", PairingV2.confirmationMessage(wireVersion: 1, phoneKey: Self.bytes(Self.macKey),
                                                               macKey: Self.bytes(Self.phoneKey))),
            ("the v1 message", ApprovalSigning.pairingConfirmationMessage(wireVersion: 1, publicKey: Self.bytes(Self.phoneKey))),
        ]
        for (name, message) in messages {
            let built = try #require(message, "\(name)")
            #expect(Self.hex(Self.hmacSHA256(built, key: nonce)) != row.mac, "\(name) gives another MAC")
        }
        #expect(Self.confirmations[0].mac != Self.confirmations[1].mac, "another version and nonce give another MAC")
    }

    // MARK: The proof (napcat-pair-proof-v2)

    @Test(arguments: PairingV2VectorTests.proofs)
    func theProofIsPinned(_ row: Proof) throws {
        let message = try #require(PairingV2.proofMessage(nonce: Self.bytes(row.nonce), phoneKey: Self.bytes(row.phoneKey),
                                                          macKey: Self.bytes(row.macKey)))
        #expect(Self.hex(message) == row.message, "\(row.name)")
        #expect(Self.hex(Self.sha256(message)) == row.digest, "\(row.name)")
    }

    /// The fixed signature verifies under the phone key over its own proof,
    /// and over no other message, under no other key, with no bit changed.
    /// Both forms of one ECDSA signature verify, so signature bytes are
    /// never an identity.
    @Test func theFixedSignatureVerifiesOverItsOwnProofOnly() throws {
        let key = try P256.Signing.PublicKey(x963Representation: Self.bytes(Self.phoneKey))
        let row = Self.proofs[0]
        let proof = try #require(PairingV2.proofMessage(nonce: Self.bytes(row.nonce), phoneKey: Self.bytes(row.phoneKey),
                                                        macKey: Self.bytes(row.macKey)))
        let signature = try P256.Signing.ECDSASignature(rawRepresentation: Self.bytes(Self.signature))
        #expect(signature.rawRepresentation.count == ApprovalSigning.signatureByteCount)
        #expect(key.isValidSignature(signature, for: proof), "the fixed signature verifies")
        var flipped = Self.bytes(Self.signature)
        flipped[40] ^= 0x01
        let flippedSignature = try P256.Signing.ECDSASignature(rawRepresentation: flipped)
        #expect(!key.isValidSignature(flippedSignature, for: proof), "one flipped bit")
        for other in Self.proofs.dropFirst() {
            #expect(!key.isValidSignature(signature, for: Self.bytes(other.message)), "\(other.name)")
        }
        let v1 = try #require(ApprovalSigning.pairingProofMessage(nonce: Self.bytes(row.nonce), publicKey: Self.bytes(row.phoneKey)))
        #expect(!key.isValidSignature(signature, for: v1), "the v1 proof")
        let macKey = try P256.Signing.PublicKey(x963Representation: Self.bytes(Self.macKey))
        #expect(!macKey.isValidSignature(signature, for: proof), "another key")
        let otherForm = try P256.Signing.ECDSASignature(rawRepresentation: Self.bytes(Self.signatureOtherForm))
        #expect(Self.signatureOtherForm != Self.signature && key.isValidSignature(otherForm, for: proof), "the other form")
    }

    // MARK: The pairing digest (napcat-pair-keys-v2)

    @Test(arguments: PairingV2VectorTests.pairingDigests)
    func thePairingDigestInputIsPinned(_ row: PairingDigest) throws {
        let input = try #require(PairingV2.pairingDigestInput(phoneKey: Self.bytes(row.phoneKey), macKey: Self.bytes(row.macKey)))
        #expect(Self.hex(input) == row.input, "\(row.name)")
        #expect(Self.hex(Self.sha256(input)) == row.digest, "\(row.name)")
    }

    // MARK: The Mac's self-test (napcat-pair-selftest-v2)

    @Test func theSelfTestMessageIsPinned() throws {
        let message = try #require(PairingV2.selfTestMessage(nonce: Self.bytes(Self.selfTest.nonce)))
        #expect(Self.hex(message) == Self.selfTest.message)
        #expect(Self.hex(Self.sha256(message)) == Self.selfTest.digest)
    }

    // MARK: Every builder's form

    /// Keys a builder refuses: wrong sizes, other first bytes, the
    /// compressed form.
    static func badKeys(_ key: [UInt8]) -> [(String, [UInt8])] {
        var compressed: [UInt8] = Array(key.prefix(33))
        compressed[0] = 0x02 | (key[64] & 1)
        return [("no key", []), ("64 bytes", Array(key.dropLast())), ("66 bytes", key + [0]),
                ("first byte 0x02", [0x02] + Array(key.dropFirst())), ("first byte 0x03", [0x03] + Array(key.dropFirst())),
                ("first byte 0x00", [0x00] + Array(key.dropFirst())), ("the compressed form", compressed),
                ("x and y only", Array(key.dropFirst()))]
    }

    @Test func theBuildersRefuseValuesOutsideTheirForm() {
        let nonce = Self.bytes(Self.countingNonce), phone = Self.bytes(Self.phoneKey), mac = Self.bytes(Self.macKey)
        #expect(PairingV2.confirmationMessage(wireVersion: 0, phoneKey: phone, macKey: mac) != nil)
        #expect(PairingV2.confirmationMessage(wireVersion: -1, phoneKey: phone, macKey: mac) == nil, "a negative version")
        for count in [0, 31, 33, 64] {
            let wrong = [UInt8](repeating: 1, count: count)
            #expect(PairingV2.proofMessage(nonce: wrong, phoneKey: phone, macKey: mac) == nil, "a \(count)-byte nonce")
            #expect(PairingV2.recordNameInput(nonce: wrong) == nil, "a \(count)-byte nonce")
            #expect(PairingV2.selfTestMessage(nonce: wrong) == nil, "a \(count)-byte nonce")
        }
        for (name, bad) in Self.badKeys(phone) + Self.badKeys(mac) {
            #expect(PairingV2.confirmationMessage(wireVersion: 1, phoneKey: bad, macKey: mac) == nil, "phone key: \(name)")
            #expect(PairingV2.confirmationMessage(wireVersion: 1, phoneKey: phone, macKey: bad) == nil, "Mac key: \(name)")
            #expect(PairingV2.proofMessage(nonce: nonce, phoneKey: bad, macKey: mac) == nil, "phone key: \(name)")
            #expect(PairingV2.proofMessage(nonce: nonce, phoneKey: phone, macKey: bad) == nil, "Mac key: \(name)")
            #expect(PairingV2.pairingDigestInput(phoneKey: bad, macKey: mac) == nil, "phone key: \(name)")
            #expect(PairingV2.pairingDigestInput(phoneKey: phone, macKey: bad) == nil, "Mac key: \(name)")
            #expect(PairingV2.phoneItem(keyBlock: [1], macKey: bad) == nil, "Mac key: \(name)")
        }
        // The two keys of a pairing are two keys.
        for key in [phone, mac] {
            #expect(PairingV2.confirmationMessage(wireVersion: 1, phoneKey: key, macKey: key) == nil, "equal keys")
            #expect(PairingV2.proofMessage(nonce: nonce, phoneKey: key, macKey: key) == nil, "equal keys")
            #expect(PairingV2.pairingDigestInput(phoneKey: key, macKey: key) == nil, "equal keys")
        }
    }

    /// Each length-prefixed message opens with its own domain and a line
    /// feed, the payload with its domain and a colon, the record name's input
    /// with its label and then the nonce.
    @Test func everyMessageOpensWithItsOwnDomain() throws {
        func opens(_ message: [UInt8]?, _ head: String) -> Bool { message?.starts(with: Array(head.utf8)) == true }
        let nonce = Self.bytes(Self.countingNonce), phone = Self.bytes(Self.phoneKey), mac = Self.bytes(Self.macKey)
        #expect(opens(PairingV2.confirmationMessage(wireVersion: 1, phoneKey: phone, macKey: mac), PairingV2.confirmDomain + "\n"))
        #expect(opens(PairingV2.proofMessage(nonce: nonce, phoneKey: phone, macKey: mac), PairingV2.proofDomain + "\n"))
        #expect(opens(PairingV2.pairingDigestInput(phoneKey: phone, macKey: mac), PairingV2.keysDomain + "\n"))
        #expect(opens(PairingV2.selfTestMessage(nonce: nonce), PairingV2.selfTestDomain + "\n"))
        #expect(opens(PairingV2.phoneItem(keyBlock: [1], macKey: mac), PairingV2.phoneItemDomain + "\n"))
        #expect(opens(PairingV2.payload(nonce: nonce, macKey: mac).map { Array($0.utf8) }, PairingV2.payloadDomain + ":"))
        let nameInput = try #require(PairingV2.recordNameInput(nonce: nonce))
        #expect(nameInput == Array(PairingV2.nameLabel.utf8) + nonce, "the label, then the nonce")
        #expect(PairingV2.domains == [PairingV2.payloadDomain, PairingV2.nameLabel, PairingV2.confirmDomain, PairingV2.proofDomain,
                                      PairingV2.keysDomain, PairingV2.phoneItemDomain, PairingV2.selfTestDomain])
    }

    // MARK: The phone's key item (napcat-pair-phone-v2)

    @Test(arguments: PairingV2VectorTests.items)
    func thePhoneItemIsPinned(_ row: Item) throws {
        let item = try #require(PairingV2.phoneItem(keyBlock: row.keyBlock, macKey: Self.bytes(Self.macKey)), "\(row.name)")
        #expect(item.count == row.byteCount, "\(row.name)")
        if let pinned = row.bytes { #expect(Self.hex(item) == pinned, "\(row.name)") }
        #expect(Self.hex(Self.sha256(item)) == row.digest, "\(row.name)")
        let read = PairingV2.readPhoneItem(item)
        #expect(read?.keyBlock == row.keyBlock && read?.macKey == Self.bytes(Self.macKey), "\(row.name): read back")
        #expect(item == Self.assembled(PairingV2.phoneItemDomain, [Self.field("key", row.keyBlock), Self.field("mac", Self.bytes(Self.macKey))]),
                "\(row.name): the suite's assembler")
    }

    @Test func thePhoneItemBuilderTakesABlockOf1To4096Bytes() {
        let mac = Self.bytes(Self.macKey)
        for count in [1, 2, 4_095, 4_096] {
            #expect(PairingV2.phoneItem(keyBlock: [UInt8](repeating: 0x5a, count: count), macKey: mac) != nil, "\(count) bytes")
        }
        for count in [0, 4_097, 8_192] {
            #expect(PairingV2.phoneItem(keyBlock: [UInt8](repeating: 0x5a, count: count), macKey: mac) == nil, "\(count) bytes")
        }
        #expect(PairingV2.phoneItem(keyBlock: [1], macKey: mac)?.count == 102, "the shortest item")
    }

    @Test func thePhoneItemIsReadStrictly() {
        let domain: String = PairingV2.phoneItemDomain
        let mac: [UInt8] = Self.bytes(Self.macKey)
        let block: [UInt8] = Array(0...31)
        let one: [UInt8] = [0x01]
        let largest: [UInt8] = Self.items[2].keyBlock
        let good: [UInt8] = Self.assembled(domain, [Self.field("key", block), Self.field("mac", mac)])
        #expect(PairingV2.readPhoneItem(good)?.keyBlock == block, "vacuity: the suite's assembler makes an item")
        let counts: [(name: String, item: [UInt8])] = [
            ("a 0-byte block", Self.assembled(domain, [Self.field("key", []), Self.field("mac", mac)])),
            ("a 4,097-byte block", Self.assembled(domain, [Self.field("key", largest + [0]), Self.field("mac", mac)])),
            ("count 04096", Self.assembled(domain, [("key", "04096", largest), Self.field("mac", mac)])),
            ("count 01", Self.assembled(domain, [("key", "01", one), Self.field("mac", mac)])),
            ("count 4097 over one byte", Self.assembled(domain, [("key", "4097", one), Self.field("mac", mac)])),
            ("count 40960", Self.assembled(domain, [("key", "40960", one), Self.field("mac", mac)])),
            ("a 20-digit count", Self.assembled(domain, [("key", "99999999999999999999", one), Self.field("mac", mac)])),
            ("count +1", Self.assembled(domain, [("key", "+1", one), Self.field("mac", mac)])),
            ("count -1", Self.assembled(domain, [("key", "-1", one), Self.field("mac", mac)])),
            ("an empty count", Self.assembled(domain, [("key", "", one), Self.field("mac", mac)])),
            ("a space before the count", Self.assembled(domain, [("key", " 1", one), Self.field("mac", mac)])),
            ("a space after the count", Self.assembled(domain, [("key", "1 ", one), Self.field("mac", mac)])),
            ("a hex count", Self.assembled(domain, [("key", "a", [UInt8](repeating: 1, count: 10)), Self.field("mac", mac)])),
            ("a count above its bytes", Self.assembled(domain, [("key", "2", one), Self.field("mac", mac)])),
            ("a count below its bytes", Self.assembled(domain, [("key", "1", [1, 2]), Self.field("mac", mac)])),
            ("count 0 over one byte", Self.assembled(domain, [("key", "0", one), Self.field("mac", mac)])),
            ("mac count 065", Self.assembled(domain, [Self.field("key", block), ("mac", "065", mac)])),
            ("mac count 65 over 64 bytes", Self.assembled(domain, [Self.field("key", block), ("mac", "65", Array(mac.dropLast()))])),
            ("a 20-digit mac count", Self.assembled(domain, [Self.field("key", block), ("mac", "99999999999999999999", mac)])),
        ]
        let keys: [(name: String, item: [UInt8])] = [
            ("mac of 64 bytes", Self.assembled(domain, [Self.field("key", block), Self.field("mac", Array(mac.dropLast()))])),
            ("mac of 66 bytes", Self.assembled(domain, [Self.field("key", block), Self.field("mac", mac + [0])])),
            ("mac starting 0x02", Self.assembled(domain, [Self.field("key", block), Self.field("mac", Self.withFirstByte(0x02, Self.macKey))])),
            ("mac starting 0x03", Self.assembled(domain, [Self.field("key", block), Self.field("mac", Self.withFirstByte(0x03, Self.macKey))])),
            ("mac of no bytes", Self.assembled(domain, [Self.field("key", block), Self.field("mac", [])])),
        ]
        let shape: [(name: String, item: [UInt8])] = [
            ("empty", []),
            ("the domain line only", Array((domain + "\n").utf8)),
            ("the v1 form: the block alone", block),
            ("no domain line", Array(good.dropFirst(domain.utf8.count + 1))),
            ("another domain line", Self.assembled("napcat-pair-phone-v1", [Self.field("key", block), Self.field("mac", mac)])),
            ("an uppercase domain line", Self.assembled(domain.uppercased(), [Self.field("key", block), Self.field("mac", mac)])),
            ("the Mac item's header", Self.assembled("napcat-paired-v2", [Self.field("key", block), Self.field("mac", mac)])),
            ("a CRLF after the domain", Array((domain + "\r").utf8) + good.dropFirst(domain.utf8.count)),
            ("the two fields swapped", Self.assembled(domain, [Self.field("mac", mac), Self.field("key", block)])),
            ("the key field only", Self.assembled(domain, [Self.field("key", block)])),
            ("the mac field only", Self.assembled(domain, [Self.field("mac", mac)])),
            ("a third field", Self.assembled(domain, [Self.field("key", block), Self.field("mac", mac), Self.field("key", block)])),
            ("another field between", Self.assembled(domain, [Self.field("key", block), Self.field("x", one), Self.field("mac", mac)])),
            ("the key field named Key", Self.assembled(domain, [Self.field("Key", block), Self.field("mac", mac)])),
            ("the key field named block", Self.assembled(domain, [Self.field("block", block), Self.field("mac", mac)])),
            ("a space before a field's colon", Self.assembled(domain, [Self.field("key ", block), Self.field("mac", mac)])),
            ("a byte after the last line feed", good + [0x00]),
            ("a line feed after the last line feed", good + [0x0a]),
            ("the last line feed missing", Array(good.dropLast())),
            ("the item twice", good + good),
            ("one byte over the longest item", Self.assembled(domain, [Self.field("key", largest), Self.field("mac", mac)]) + [0x0a]),
        ]
        for (name, item) in counts + keys + shape {
            #expect(!Self.reads(item), "\(name) must be refused")
        }
        #expect(counts.count + keys.count + shape.count == 45, "vacuity: every refusal row runs")
    }

    /// The item reader never traps, and whatever it reads rebuilds to the
    /// same bytes: every one-byte change and every cut of a pinned item is
    /// refused or reads in its one form.
    @Test func thePhoneItemReaderIsTotal() throws {
        let valid: [UInt8] = try #require(PairingV2.phoneItem(keyBlock: [0x01], macKey: Self.bytes(Self.macKey)))
        let replacements: [UInt8] = [0x00, 0x0a, 0x0d, 0x20, 0x2b, 0x2d, 0x30, 0x31, 0x32, 0x36, 0x39, 0x3a, 0x41, 0x6b, 0xff]
        for offset in valid.indices {
            for byte in replacements where byte != valid[offset] {
                var changed: [UInt8] = valid
                changed[offset] = byte
                if let read = PairingV2.readPhoneItem(changed) {
                    #expect(PairingV2.phoneItem(keyBlock: read.keyBlock, macKey: read.macKey) == changed, "offset \(offset): one form only")
                }
            }
        }
        for count in 0..<valid.count {
            #expect(!Self.reads(Array(valid.prefix(count))), "the first \(count) bytes")
        }
        for byte in replacements {
            #expect(!Self.reads(valid + [byte]), "a byte \(byte) after the item")
        }
    }
}
// MARK: - END PAIRING V2 VECTORS

/// The phone runs the very same suite: the region between the markers is
/// byte-identical in both files (like the signing vectors' twins), so a row
/// changed on one device alone fails here, and the phone's run of the rows
/// proves its CryptoKit takes the same digests, MACs and signature checks
/// of the same bytes.
struct PairingV2VectorTwinTests {
    static let macFile = "Tests/NapCatTests/PairingV2VectorTests.swift"
    static let phoneFile = "ios/NapCatPhone/NapCatPhoneTests/PairingV2VectorTests.swift"
    static let opening = "\n// MARK: - BEGIN PAIRING V2 VECTORS\n"
    static let closing = "\n// MARK: - END PAIRING V2 VECTORS\n"

    /// The one region from the opening marker line through the closing one,
    /// or nil when either marker is missing or doubled.
    static func region(_ text: String) -> String? {
        guard ApprovalChannelStructureTests.count(opening, in: text) == 1, ApprovalChannelStructureTests.count(closing, in: text) == 1,
              let start = text.range(of: opening), let end = text.range(of: closing, range: start.upperBound..<text.endIndex)
        else { return nil }
        return String(text[start.lowerBound..<end.upperBound])
    }

    static func file(_ path: String) throws -> String {
        try String(contentsOf: LidGuardStructureTests.repoRoot().appendingPathComponent(path), encoding: .utf8)
    }

    @Test func thePhoneRunsTheSameVectors() throws {
        let mac = try #require(Self.region(try Self.file(Self.macFile)))
        let phone = try #require(Self.region(try Self.file(Self.phoneFile)))
        let whole: Bool = mac.contains("@Suite struct PairingV2VectorTests {") && mac.contains("static let payloads: [Payload] = [")
            && mac.contains("static let items: [Item] = [") && mac.contains("func thePhoneItemReaderIsTotal()")
        #expect(whole && mac.count > 30_000, "vacuity: the whole suite is compared (\(mac.count))")
        #expect(mac == phone, "the phone's pairing v2 vectors drifted from the Mac's — keep the twins alike")
        // The comparison bites: one changed digit, a dropped row, a second
        // region, a missing end.
        let digit = mac.replacingOccurrences(of: "61767c72443168226a79", with: "61767c72443168226a7a")
        #expect(digit != mac && digit != phone)
        let dropped = mac.replacingOccurrences(of: "            (\"text after\", [valid, \"x\"]),\n", with: "")
        #expect(dropped != mac && dropped != phone)
        #expect(Self.region("x" + Self.opening + "a" + Self.closing + Self.opening + "b" + Self.closing) == nil)
        #expect(Self.region("x" + Self.opening + "a") == nil)
    }
}

/// The Mac's own names beside the registry (Mac only: the phone has none of
/// these records). The registry test's list of stored records' first lines
/// is the app's own three headers — the pairing item's, the live marker's
/// and the outstanding-Unpair record's; with the live marker's earlier
/// header added, every name is still distinct and none begins another; and
/// the `napcat-` strings of `PairingV2.swift` are exactly the seven domains
/// it builds.
struct PairingV2MacNameTests {
    @Test func theRegistryMeetsTheMacsOwnNames() throws {
        #expect(ApprovalSigningVectorTests.storedHeaders == [PairedKeyStore.header, PairingLiveMarker.header, UnpairRecord.header])
        let v1: [String] = [ApprovalSigning.decisionDomain, ApprovalSigning.shownDomain, ApprovalSigning.pairDomain,
                            ApprovalSigning.pairConfirmDomain, ApprovalSigning.pairProofDomain, ApprovalSigning.pairNameLabel]
        let registry: [String] = v1 + PairingV2.domains + ApprovalSigningVectorTests.reservedNames + ApprovalSigningVectorTests.storedHeaders
        let names: [String] = registry + [PairingLiveMarker.earlierHeader]
        #expect(registry.count == 22 && names.count == 23 && Set(names).count == names.count, "\(names)")
        let opening: [String] = names.flatMap { first in names.filter { $0 != first && $0.hasPrefix(first) }.map { first + " opens " + $0 } }
        #expect(opening.isEmpty, "\(opening): a record of one could start like the other")
        let code = try WireContractTests.wireCode("PairingV2.swift")
        let literals = try ApprovalFloorTests.napCatLiterals(in: code)
        #expect(literals == PairingV2.domains && literals.count == 7, "\(literals)")
        // The check can fail: one more string added to the file is seen.
        let withExtra = try ApprovalFloorTests.napCatLiterals(in: code + "\nlet zz = \"napcat-zz-v1\"\n")
        #expect(withExtra == PairingV2.domains + ["napcat-zz-v1"] && withExtra != PairingV2.domains, "\(withExtra)")
    }
}
