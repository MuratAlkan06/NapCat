import CryptoKit
import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

// MARK: - BEGIN FINGERPRINT VECTORS
// This region is byte-identical in Tests/NapCatTests/PairingFingerprintVectorTests.swift
// and ios/NapCatPhone/NapCatPhoneTests/PairingFingerprintVectorTests.swift: the Mac's
// `PairingFingerprintVectorTwinTests` compares the two, so both devices run these
// exact rows against the one shared renderer (NapCatWire's `PairingFingerprint`).

/// F4 slice S-PAIR-C1 (#168): the code both devices show at the end of a
/// pairing, pinned row for row on BOTH devices. The pinned values come from
/// an independent reference (another SHA-256 implementation over the same
/// bytes, the first 12 hex digits uppercased and grouped by hand), not from
/// the code under test. The digest is CryptoKit's, as each app takes it;
/// the grouping and the spoken form are the shared renderer's.
@Suite struct PairingFingerprintVectorTests {
    struct KeyRow: Sendable {
        let name: String
        /// An x9.63 P-256 public key's bytes (0x04, then x and y).
        let key: [UInt8]
        /// SHA-256 of `key`, as 64 lowercase hex digits.
        let digest: String
        let grouped: String
        let spoken: String
    }

    static let keys: [KeyRow] = [
        KeyRow(name: "0x04 then 64 × 0xab", key: [0x04] + Array(repeating: 0xab, count: 64),
               digest: "8a2c854aa45ce7ef17ba7719a6f59010f549b0e66ad0343787e9381ce2b60248",
               grouped: "8A2C 854A A45C", spoken: "8 A 2 C, 8 5 4 A, A 4 5 C"),
        KeyRow(name: "0x04 then 1 … 64", key: [0x04] + Array(1...64),
               digest: "0ed3a6ab957ff6f59a9630a473d31a7d04fcb46548b89016196980c7e96584f6",
               grouped: "0ED3 A6AB 957F", spoken: "0 E D 3, A 6 A B, 9 5 7 F"),
        KeyRow(name: "0x04 then 64 zero bytes", key: [0x04] + Array(repeating: 0x00, count: 64),
               digest: "59ef1a5a00f35b1a722da56ca70b52a721f33998634d4fa4259301f170f7b6bd",
               grouped: "59EF 1A5A 00F3", spoken: "5 9 E F, 1 A 5 A, 0 0 F 3"),
        KeyRow(name: "0x04 then 64 × 0xff", key: [0x04] + Array(repeating: 0xff, count: 64),
               digest: "d58c8c884d9f4d5ff86dec198c55bb5896c6711453cc4a482c3cb21684dda1ec",
               grouped: "D58C 8C88 4D9F", spoken: "D 5 8 C, 8 C 8 8, 4 D 9 F"),
    ]

    struct TextRow: Sendable {
        let text: String
        /// nil: the text is refused.
        let grouped: String?
        let spoken: String?
    }

    /// The 12-digit text form, read strictly: exactly 12 of `0-9a-f`.
    static let texts: [TextRow] = [
        TextRow(text: "0123456789ab", grouped: "0123 4567 89AB", spoken: "0 1 2 3, 4 5 6 7, 8 9 A B"),
        TextRow(text: "a1b2c3d4e5f6", grouped: "A1B2 C3D4 E5F6", spoken: "A 1 B 2, C 3 D 4, E 5 F 6"),
        TextRow(text: "ffffffffffff", grouped: "FFFF FFFF FFFF", spoken: "F F F F, F F F F, F F F F"),
        TextRow(text: "000000000000", grouped: "0000 0000 0000", spoken: "0 0 0 0, 0 0 0 0, 0 0 0 0"),
        TextRow(text: "A1B2C3D4E5F6", grouped: nil, spoken: nil),
        TextRow(text: "a1b2c3d4e5f", grouped: nil, spoken: nil),
        TextRow(text: "a1b2c3d4e5f6a", grouped: nil, spoken: nil),
        TextRow(text: "a1b2 c3d4e5f", grouped: nil, spoken: nil),
        TextRow(text: "a1b2c3d4e5fg", grouped: nil, spoken: nil),
        TextRow(text: "a1b2c3d4e5f\u{0666}", grouped: nil, spoken: nil),
        TextRow(text: "", grouped: nil, spoken: nil),
    ]

    static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    @Test func aKeysCodeIsTheFirstSixBytesOfItsDigest() throws {
        for row in Self.keys {
            let digest = Array(SHA256.hash(data: row.key))
            #expect(Self.hex(digest) == row.digest, "\(row.name): the digest")
            let fingerprint = try #require(PairingFingerprint(digest: digest), "\(row.name)")
            #expect(fingerprint.lowercaseHex == String(row.digest.prefix(12)), "\(row.name): the first 48 bits")
            #expect(fingerprint.grouped == row.grouped, "\(row.name): shown")
            #expect(fingerprint.spoken == row.spoken, "\(row.name): spoken")
            #expect(fingerprint.groups == row.grouped.split(separator: " ").map(String.init), "\(row.name): the groups")
        }
    }

    @Test func theTextFormIsReadStrictly() {
        for row in Self.texts {
            let fingerprint = PairingFingerprint(lowercaseHex: row.text)
            #expect(fingerprint?.grouped == row.grouped, "'\(row.text)' shown")
            #expect(fingerprint?.spoken == row.spoken, "'\(row.text)' spoken")
            if row.grouped != nil { #expect(fingerprint?.lowercaseHex == row.text) }
        }
    }

    @Test func onlyAWholeDigestHasACode() {
        let digest = Array(SHA256.hash(data: Self.keys[0].key))
        #expect(PairingFingerprint(digest: Array(digest.dropLast())) == nil)
        #expect(PairingFingerprint(digest: digest + [0]) == nil)
        #expect(PairingFingerprint(digest: Array(digest.prefix(6))) == nil)
        #expect(PairingFingerprint(digest: []) == nil)
        #expect(PairingFingerprint.byteCount == 6 && PairingFingerprint.hexDigitCount == 12 && PairingFingerprint.groupLength == 4)
    }

    /// Never a wrap inside a group: the shown form has exactly two spaces,
    /// between the groups, and the spoken form one pause per group boundary.
    @Test func theShownAndSpokenShapesAreFixed() throws {
        for row in Self.keys {
            let fingerprint = try #require(PairingFingerprint(digest: Array(SHA256.hash(data: row.key))))
            #expect(fingerprint.grouped.count == 14 && fingerprint.grouped.filter { $0 == " " }.count == 2)
            #expect(fingerprint.spoken.filter { $0 == "," }.count == 2)
            // Typed lets keep this quick to type-check.
            let spokenCharacters: [String] = fingerprint.spoken.replacingOccurrences(of: ", ", with: " ").split(separator: " ")
                .map(String.init)
            let shownCharacters: [String] = fingerprint.grouped.replacingOccurrences(of: " ", with: "").map(String.init)
            #expect(spokenCharacters == shownCharacters, "every character on its own")
        }
    }

    // MARK: Pairing v2: the code over both keys

    /// A pairing v2 row: the code is cut from SHA-256 of
    /// `PairingV2.pairingDigestInput` over the phone key AND the Mac key.
    struct PairRow: Sendable {
        let name: String
        /// x9.63 P-256 public keys, as hex.
        let phoneKey: String
        let macKey: String
        /// SHA-256 of the pairing digest input, as 64 lowercase hex digits.
        let digest: String
        let grouped: String
        let spoken: String
    }

    /// The public halves of throwaway software keys made once with OpenSSL
    /// for these rows (the pairing v2 vectors use the same four); no private
    /// half was kept.
    static let phoneKey = "0424661fdecf99f4b53bfb0fc8f644156e97cd45c6d7657954ecbb108ff4cb7a16b3e51ea2b950bbe47af91bf9bd643afd8a5b6c6da9e4d6a0dc18af3adbd7c2f9"
    static let macKey = "04b3d8750d894a7812002a7e1d82516f90ed135223acab5882de7423d7e0c213784520099d6504bb95d52d592990b68b4eb619850cf228cb27ffe0c84e6bb9f8f3"
    static let otherPhoneKey = "0400d447a2599954781996adf5c4526ba02df30e323340f823e4925563f4b745c76ed717df69d6f8d9f46a39025095cdf0f3de5c9f4c724506658265a799372421"
    static let otherMacKey = "049c72e63db56072e862503d41346d0ca38f0b6abd4b6bf4a467402630bbd4572f96428671abad571a26239e59c6f53f4df01f35247eb5f74e49405a29edfdcb55"

    static let pairs: [PairRow] = [
        PairRow(name: "phone and Mac", phoneKey: phoneKey, macKey: macKey,
                digest: "6e0871ce4d49f6a48f87cafb6d56a5ef45916f02498250b536eabf872bcc627c",
                grouped: "6E08 71CE 4D49", spoken: "6 E 0 8, 7 1 C E, 4 D 4 9"),
        PairRow(name: "another phone key", phoneKey: otherPhoneKey, macKey: macKey,
                digest: "9877f0d586d969596e3636b61b362c7d218ff1fb3f18c92433847e81ed1a2efa",
                grouped: "9877 F0D5 86D9", spoken: "9 8 7 7, F 0 D 5, 8 6 D 9"),
        PairRow(name: "another Mac key", phoneKey: phoneKey, macKey: otherMacKey,
                digest: "e742ba710f0bc252aabf963550582c7166f612789ba7a2bf69c0e8c5cc5a7f69",
                grouped: "E742 BA71 0F0B", spoken: "E 7 4 2, B A 7 1, 0 F 0 B"),
        PairRow(name: "the keys swapped", phoneKey: macKey, macKey: phoneKey,
                digest: "a03ee7d83747a65099f544e72ea46324bc23476e3841f6f56368121a68b1bc55",
                grouped: "A03E E7D8 3747", spoken: "A 0 3 E, E 7 D 8, 3 7 4 7"),
    ]

    static func bytes(_ hex: String) -> [UInt8] {
        let digits = Array(hex.utf8)
        return stride(from: 0, to: digits.count - 1, by: 2).map {
            UInt8(String(decoding: digits[$0...$0 + 1], as: UTF8.self), radix: 16) ?? 0
        }
    }

    @Test func aPairingsCodeIsTheFirstSixBytesOfTheDigestOverBothKeys() throws {
        for row in Self.pairs {
            let input = try #require(PairingV2.pairingDigestInput(phoneKey: Self.bytes(row.phoneKey), macKey: Self.bytes(row.macKey)),
                                     "\(row.name)")
            let digest = Array(SHA256.hash(data: input))
            #expect(Self.hex(digest) == row.digest, "\(row.name): the digest")
            let fingerprint = try #require(PairingFingerprint(digest: digest), "\(row.name)")
            #expect(fingerprint.lowercaseHex == String(row.digest.prefix(12)), "\(row.name): the first 48 bits")
            #expect(fingerprint.grouped == row.grouped, "\(row.name): shown")
            #expect(fingerprint.spoken == row.spoken, "\(row.name): spoken")
        }
    }

    /// Another phone key, another Mac key and the two keys in the other
    /// order each give another code; the code over both keys is never the
    /// code over the phone key alone; and one key twice has no code.
    @Test func eachKeyAndTheirOrderChangeTheCode() throws {
        #expect(Set(Self.pairs.map(\.grouped)).count == Self.pairs.count)
        #expect(Set(Self.pairs.map(\.digest)).count == Self.pairs.count)
        let phone = Self.bytes(Self.phoneKey)
        let phoneAlone = try #require(PairingFingerprint(digest: Array(SHA256.hash(data: phone))))
        #expect(phoneAlone.grouped == "514E 2B0B E086", "the code over the phone key alone")
        #expect(!Self.pairs.contains { $0.grouped == phoneAlone.grouped })
        #expect(PairingV2.pairingDigestInput(phoneKey: phone, macKey: phone) == nil, "one key twice")
    }
}
// MARK: - END FINGERPRINT VECTORS

/// The phone's own code is the shared one (F4 slice S-PAIR-C1, #168;
/// pairing v2, #356). The phone computes its code in `KeyFingerprint`, over
/// its own key and the Mac key it pins, the Mac with NapCatWire's
/// `PairingFingerprint` over the same pairing digest; for the owner's
/// comparison to mean anything the two must render every pair of keys byte
/// for byte alike, shown and spoken, and never as the phone key's code
/// alone. Outside the twin region: the Mac has no `KeyFingerprint`.
struct PhoneFingerprintParityTests {
    @Test func thePhonesCodeIsTheSharedRenderersOverBothKeys() throws {
        for row in PairingFingerprintVectorTests.pairs {
            let mac = try #require(PinnedMacKey(x963: PairingFingerprintVectorTests.bytes(row.macKey)), "\(row.name)")
            let phone = try #require(KeyFingerprint(phoneKey: PairingFingerprintVectorTests.bytes(row.phoneKey), mac: mac), "\(row.name)")
            let input = try #require(PairingV2.pairingDigestInput(phoneKey: PairingFingerprintVectorTests.bytes(row.phoneKey),
                                                                  macKey: PairingFingerprintVectorTests.bytes(row.macKey)), "\(row.name)")
            let shared = try #require(PairingFingerprint(digest: Array(SHA256.hash(data: input))), "\(row.name)")
            #expect(phone.grouped == row.grouped && phone.grouped == shared.grouped, "\(row.name): shown")
            #expect(phone.spoken == row.spoken && phone.spoken == shared.spoken, "\(row.name): spoken")
            #expect(phone.groups == shared.groups, "\(row.name): the groups")
            #expect(phone.digits == shared.lowercaseHex.uppercased(), "\(row.name): the digits")
            let alone = try #require(PairingFingerprint(digest: Array(SHA256.hash(data: PairingFingerprintVectorTests.bytes(row.phoneKey)))))
            #expect(phone.grouped != alone.grouped, "\(row.name): never the phone key's code alone")
        }
    }
}
