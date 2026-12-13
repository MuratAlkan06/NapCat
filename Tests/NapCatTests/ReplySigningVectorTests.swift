// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

// MARK: - BEGIN REPLY SIGNING VECTORS
// This region is byte-identical in Tests/NapCatTests/ReplySigningVectorTests.swift
// and ios/NapCatPhone/NapCatPhoneTests/ReplySigningVectorTests.swift: the Mac's
// `ReplySigningVectorTwinTests` compares the two, so both devices run these
// exact rows against the one shared builder (NapCatWire's `ReplySigning`).

/// The reply wire (#357): the canonical bytes of the offer, the offer as
/// shown, the reply and the status, pinned row for row on BOTH devices. The
/// pinned values come from an independent reference written from the
/// design's byte layouts (another byte assembler and SHA-256 over the same
/// bytes, and OpenSSL for the three signatures), not from the code under
/// test. The builders assemble bytes only; the digests and the signature
/// checks here are CryptoKit's, as each app will take them.
@Suite struct ReplySigningVectorTests {
    // MARK: Keys

    /// Two P-256 public keys in their x9.63 form, each the public half of a
    /// throwaway software key made once with OpenSSL for these rows: the
    /// phone's signs the reply, the Mac's the offer and the status. No
    /// private half is kept with the suite.
    static let phoneKey = "04c44766a168ec3342c6ca6c7c60bb03bc6a6e8905d78fea2f6dac3faaa52dd743b1fdad1536fc261bc2b9b93f617cea8021554bcc134821509aa61584a4d0440f"
    static let macKey = "04ba9d8242610234405bf7deb7327647087b5116e4d59f03018aadc82f88667b5ffe473099edc8b4a6d7132d7034ba60da8e586c7c4bc70019aa660d2cf42dacec"

    /// SHA-256 of the pairing v2 digest input over the two keys.
    static let pairing = "65cb70be2883d8f8307fe2aa1219302a65a67e00917355d4d19b29b22b0972b9"

    static let shownRows: [ShownRow] = [
        ShownRow(name: "plain", label: "6e6f746573", context: "416c6c20313220746573747320706173732e", state: .shown,
                 bytes: "6e61706361742d6f666665722d73686f776e2d76310a6c6162656c3a350a6e6f7465730a636f6e746578743a31380a416c6c20313220746573747320706173732e0a636f6e7465787453746174653a350a73686f776e0a",
                 digest: "9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d3"),
        ShownRow(name: "cut", label: "7765622d617070", context: "e280a6616e6420746865206275696c6420697320677265656e2e20e29c85", state: .cut,
                 bytes: "6e61706361742d6f666665722d73686f776e2d76310a6c6162656c3a370a7765622d6170700a636f6e746578743a33300ae280a6616e6420746865206275696c6420697320677265656e2e20e29c850a636f6e7465787453746174653a330a6375740a",
                 digest: "aea75f5a34c62bf7c7e47974c592d06dedc5538af325e1572cdc712f7d1a5c96"),
        ShownRow(name: "suppressed", label: "6e6f746573", context: "", state: .suppressed,
                 bytes: "6e61706361742d6f666665722d73686f776e2d76310a6c6162656c3a350a6e6f7465730a636f6e746578743a300a0a636f6e7465787453746174653a31300a737570707265737365640a",
                 digest: "86094fcc4a6f7e77da3725a11e4fb894227b9c02b46118bc94d767127df09f2d"),
        ShownRow(name: "tabAndLines", label: "", context: "6109620a63", state: .shown,
                 bytes: "6e61706361742d6f666665722d73686f776e2d76310a6c6162656c3a300a0a636f6e746578743a350a6109620a630a636f6e7465787453746174653a350a73686f776e0a",
                 digest: "d1ed22915dd8e05292ca2fbba40c5274d22408637d849c75b1ebca10992f14e1"),
        ShownRow(name: "composed", label: "6e6f746573", context: "636166c3a9", state: .shown,
                 bytes: "6e61706361742d6f666665722d73686f776e2d76310a6c6162656c3a350a6e6f7465730a636f6e746578743a350a636166c3a90a636f6e7465787453746174653a350a73686f776e0a",
                 digest: "85c8e07eb33e0172ccf9a657253acaf00d1b5fe7a92fea5704cd8afb431bd2ad"),
        ShownRow(name: "decomposed", label: "6e6f746573", context: "63616665cc81", state: .shown,
                 bytes: "6e61706361742d6f666665722d73686f776e2d76310a6c6162656c3a350a6e6f7465730a636f6e746578743a360a63616665cc810a636f6e7465787453746174653a350a73686f776e0a",
                 digest: "2025cc303f283ec5c5046d5082d9e1c249558752a0f9684e5bcdc09ae7a9891d"),
    ]

    static let offers: [OfferRow] = [
        OfferRow(name: "tenMinutes", wireVersion: 1, slot: "0123456789abcdeffedcba9876543210", minted: 1800000000, expires: 1800000600,
                 shown: "9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d3",
                 bytes: "6e61706361742d6f666665722d76310a776972653a310a310a70616972696e673a33320a65cb70be2883d8f8307fe2aa1219302a65a67e00917355d4d19b29b22b0972b90a736c6f743a31360a0123456789abcdeffedcba98765432100a6b696e643a340a69646c650a6d696e7465643a31300a313830303030303030300a657870697265733a31300a313830303030303630300a73686f776e3a33320a9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d30a",
                 digest: "fb5d1e5ae9b23f6068a2b5ded52ab1f1fd7547c514aee8dcee43610442b92834"),
        OfferRow(name: "oneSecond", wireVersion: 1, slot: "00000000000000000000000000000001", minted: 0, expires: 1,
                 shown: "86094fcc4a6f7e77da3725a11e4fb894227b9c02b46118bc94d767127df09f2d",
                 bytes: "6e61706361742d6f666665722d76310a776972653a310a310a70616972696e673a33320a65cb70be2883d8f8307fe2aa1219302a65a67e00917355d4d19b29b22b0972b90a736c6f743a31360a000000000000000000000000000000010a6b696e643a340a69646c650a6d696e7465643a310a300a657870697265733a310a310a73686f776e3a33320a86094fcc4a6f7e77da3725a11e4fb894227b9c02b46118bc94d767127df09f2d0a",
                 digest: "1d903dc893c42f3f296b39a180cbef048c7a0754443d8b701967317f0badfc40"),
        OfferRow(name: "otherVersion", wireVersion: 2, slot: "ffffffffffffffffffffffffffffffff", minted: 1800000000, expires: 1800000300,
                 shown: "9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d3",
                 bytes: "6e61706361742d6f666665722d76310a776972653a310a320a70616972696e673a33320a65cb70be2883d8f8307fe2aa1219302a65a67e00917355d4d19b29b22b0972b90a736c6f743a31360affffffffffffffffffffffffffffffff0a6b696e643a340a69646c650a6d696e7465643a31300a313830303030303030300a657870697265733a31300a313830303030303330300a73686f776e3a33320a9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d30a",
                 digest: "722151721612e28344d6e97b1dea0a26bd3a5617398cca878ffd74a00d98cf2a"),
    ]

    static let replies: [ReplyRow] = [
        ReplyRow(name: "basic", slot: "0123456789abcdeffedcba9876543210", text: "52756e2074686520746573747320616761696e2c20706c656173652e", decided: 1800000123,
                 shown: "9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d3",
                 textDigest: "7e4df3e5ffadba2ae66b06020cad6569b47c9b5957f979dc2edf3138d9d6bc7d",
                 bytes: "6e61706361742d7265706c792d76310a776972653a310a310a70616972696e673a33320a65cb70be2883d8f8307fe2aa1219302a65a67e00917355d4d19b29b22b0972b90a736c6f743a31360a0123456789abcdeffedcba98765432100a6b696e643a340a746578740a746578743a33320a7e4df3e5ffadba2ae66b06020cad6569b47c9b5957f979dc2edf3138d9d6bc7d0a646563696465643a31300a313830303030303132330a73686f776e3a33320a9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d30a",
                 digest: "d4e132d83744300b285471a21ca0788d718e34436001eeaaf778163181b5ebfd"),
        ReplyRow(name: "composed", slot: "0123456789abcdeffedcba9876543210", text: "4d657263692c20636166c3a920c3a02063c3b474c3a920f09f918d", decided: 1800000123,
                 shown: "9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d3",
                 textDigest: "11a21f2e470df2f1193de35e917a5287bcf93f4b817090fdae1c6f5b850d254c",
                 bytes: "6e61706361742d7265706c792d76310a776972653a310a310a70616972696e673a33320a65cb70be2883d8f8307fe2aa1219302a65a67e00917355d4d19b29b22b0972b90a736c6f743a31360a0123456789abcdeffedcba98765432100a6b696e643a340a746578740a746578743a33320a11a21f2e470df2f1193de35e917a5287bcf93f4b817090fdae1c6f5b850d254c0a646563696465643a31300a313830303030303132330a73686f776e3a33320a9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d30a",
                 digest: "eb729eb937c79f0890d9501431cb4e2fa2c494a2a8067f906bad2dcaa2fb4c63"),
        ReplyRow(name: "decomposed", slot: "0123456789abcdeffedcba9876543210", text: "4d657263692c2063616665cc812061cc8020636fcc827465cc8120f09f918d", decided: 1800000123,
                 shown: "9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d3",
                 textDigest: "3585c28f1bf0cab3393902a00b422cf38deb9f37e8b396dd96550b546c5a8510",
                 bytes: "6e61706361742d7265706c792d76310a776972653a310a310a70616972696e673a33320a65cb70be2883d8f8307fe2aa1219302a65a67e00917355d4d19b29b22b0972b90a736c6f743a31360a0123456789abcdeffedcba98765432100a6b696e643a340a746578740a746578743a33320a3585c28f1bf0cab3393902a00b422cf38deb9f37e8b396dd96550b546c5a85100a646563696465643a31300a313830303030303132330a73686f776e3a33320a9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d30a",
                 digest: "032b513e82e41668349db337b34ab7687d3d8043c011de7ef81e21620c8d6d0b"),
        ReplyRow(name: "decidedZero", slot: "00000000000000000000000000000001", text: "52756e2074686520746573747320616761696e2c20706c656173652e", decided: 0,
                 shown: "9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d3",
                 textDigest: "7e4df3e5ffadba2ae66b06020cad6569b47c9b5957f979dc2edf3138d9d6bc7d",
                 bytes: "6e61706361742d7265706c792d76310a776972653a310a310a70616972696e673a33320a65cb70be2883d8f8307fe2aa1219302a65a67e00917355d4d19b29b22b0972b90a736c6f743a31360a000000000000000000000000000000010a6b696e643a340a746578740a746578743a33320a7e4df3e5ffadba2ae66b06020cad6569b47c9b5957f979dc2edf3138d9d6bc7d0a646563696465643a310a300a73686f776e3a33320a9cceef29535a1859f1d2e6a1fdd3c2f8814f51f68f5d8c0adb6f886d735942d30a",
                 digest: "6c575c291e9aeb238a236e3e856d5d5ea4d6f3b02238867ded8da21fe7157e24"),
    ]

    static let statuses: [StatusRow] = [
        StatusRow(name: "delivered", slot: "0123456789abcdeffedcba9876543210", code: .delivered, time: 1800000130, replyDigest: "7e4df3e5ffadba2ae66b06020cad6569b47c9b5957f979dc2edf3138d9d6bc7d",
                  bytes: "6e61706361742d7374617475732d76310a776972653a310a310a70616972696e673a33320a65cb70be2883d8f8307fe2aa1219302a65a67e00917355d4d19b29b22b0972b90a736c6f743a31360a0123456789abcdeffedcba98765432100a636f64653a390a64656c6976657265640a74696d653a31300a313830303030303133300a7265706c793a33320a7e4df3e5ffadba2ae66b06020cad6569b47c9b5957f979dc2edf3138d9d6bc7d0a",
                  digest: "87a2316787f16d667b1365e0c462f7b0c98a83ad740cd6f2c758149dcd76b679"),
        StatusRow(name: "refusedOpen", slot: "0123456789abcdeffedcba9876543210", code: .refused, time: 1800000200, replyDigest: "",
                  bytes: "6e61706361742d7374617475732d76310a776972653a310a310a70616972696e673a33320a65cb70be2883d8f8307fe2aa1219302a65a67e00917355d4d19b29b22b0972b90a736c6f743a31360a0123456789abcdeffedcba98765432100a636f64653a370a726566757365640a74696d653a31300a313830303030303230300a7265706c793a300a0a",
                  digest: "c72d642c5b23c573438d9700feac0df1279c9a8f38261806701821b3c740768b"),
        StatusRow(name: "expiredOpen", slot: "00000000000000000000000000000001", code: .expired, time: 1800000600, replyDigest: "",
                  bytes: "6e61706361742d7374617475732d76310a776972653a310a310a70616972696e673a33320a65cb70be2883d8f8307fe2aa1219302a65a67e00917355d4d19b29b22b0972b90a736c6f743a31360a000000000000000000000000000000010a636f64653a370a657870697265640a74696d653a31300a313830303030303630300a7265706c793a300a0a",
                  digest: "e169238f7bd5f21bdc75dee2d3e47a15d5c8a4c157a9f1244979e5c11267f323"),
        StatusRow(name: "withdrawnPreparing", slot: "ffffffffffffffffffffffffffffffff", code: .withdrawn, time: 1800000140, replyDigest: "7e4df3e5ffadba2ae66b06020cad6569b47c9b5957f979dc2edf3138d9d6bc7d",
                  bytes: "6e61706361742d7374617475732d76310a776972653a310a310a70616972696e673a33320a65cb70be2883d8f8307fe2aa1219302a65a67e00917355d4d19b29b22b0972b90a736c6f743a31360affffffffffffffffffffffffffffffff0a636f64653a390a77697468647261776e0a74696d653a31300a313830303030303134300a7265706c793a33320a7e4df3e5ffadba2ae66b06020cad6569b47c9b5957f979dc2edf3138d9d6bc7d0a",
                  digest: "052b3fc2481905afcc481ae027e8706b773cc8158aadee29a467959f5ecb591b"),
    ]

    /// `phoneKey`'s signature over the `basic` reply, raw (r then s).
    static let replySignature = "baa7d65202bf55dac751fb6dc1b7aa2c6dff1405d9e3fa626fa8f6003839c28485605532b31592845f629eb1b1e234c5d593e32b56b36e844cbce0c0230014fa"
    /// `macKey`'s signature over the `tenMinutes` offer, raw.
    static let offerSignature = "41ee129928413077bb71157cd890213f9139111c6be9f72a5d165cb23678e405e807becbdb15b0a6b9e88346264c4980dfa1e3110541efd6e426181b0a3055c4"
    /// `macKey`'s signature over the `delivered` status, raw.
    static let statusSignature = "4ad468525947932eb561a42e304a38d2390119a76de3724ac72f141902356e2445cbac47456e4754444661b067133ea7a303523c5b1697fe68d711fa9bde44ce"

    // MARK: Rows

    struct ShownRow: Sendable, CustomTestStringConvertible {
        let name: String
        let label: String
        let context: String
        let state: ReplyWire.ContextState
        let bytes: String
        let digest: String
        var testDescription: String { name }
    }

    struct OfferRow: Sendable, CustomTestStringConvertible {
        let name: String
        let wireVersion: Int
        let slot: String
        let minted: Int
        let expires: Int
        let shown: String
        let bytes: String
        let digest: String
        var testDescription: String { name }
    }

    struct ReplyRow: Sendable, CustomTestStringConvertible {
        let name: String
        let slot: String
        /// The reply's exact bytes, as hex.
        let text: String
        let decided: Int
        let shown: String
        let textDigest: String
        let bytes: String
        let digest: String
        var testDescription: String { name }
    }

    struct StatusRow: Sendable, CustomTestStringConvertible {
        let name: String
        let slot: String
        let code: ReplyWire.StatusCode
        let time: Int
        let replyDigest: String
        let bytes: String
        let digest: String
        var testDescription: String { name }
    }

    // MARK: Helpers (the suite's own hex and assembler: never the wire's)

    static func hex(_ bytes: some Sequence<UInt8>) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    static func bytes(_ hex: String) -> [UInt8] {
        let digits = Array(hex.utf8)
        return stride(from: 0, to: digits.count - 1, by: 2).map {
            UInt8(String(decoding: digits[$0...$0 + 1], as: UTF8.self), radix: 16) ?? 0
        }
    }

    static func sha256(_ bytes: [UInt8]) -> [UInt8] { Array(SHA256.hash(data: bytes)) }

    /// The suite's own assembler: the domain line, then each field as
    /// `<name>:<byte count>\n<bytes>\n`.
    static func assembled(_ domain: String, _ fields: [(String, [UInt8])]) -> [UInt8] {
        var message = Array(domain.utf8) + [0x0a]
        for (name, value) in fields { message += Array((name + ":" + String(value.count)).utf8) + [0x0a] + value + [0x0a] }
        return message
    }

    static func decimal(_ value: Int) -> [UInt8] { Array(String(value).utf8) }

    static func offer(_ row: OfferRow) -> [UInt8]? {
        ReplySigning.offerMessage(wireVersion: row.wireVersion, pairing: bytes(pairing), slot: bytes(row.slot), kind: .idle,
                                  minted: row.minted, expires: row.expires, shown: bytes(row.shown))
    }

    static func reply(_ row: ReplyRow) -> [UInt8]? {
        ReplySigning.replyMessage(wireVersion: 1, pairing: bytes(pairing), slot: bytes(row.slot), kind: .text,
                                  textDigest: sha256(bytes(row.text)), decided: row.decided, shown: bytes(row.shown))
    }

    static func status(_ row: StatusRow) -> [UInt8]? {
        ReplySigning.statusMessage(wireVersion: 1, pairing: bytes(pairing), slot: bytes(row.slot), code: row.code, time: row.time,
                                   replyDigest: bytes(row.replyDigest))
    }

    // MARK: The table itself

    @Test func everyPinnedValueIsLowercaseHex() {
        var pinned: [String] = [Self.phoneKey, Self.macKey, Self.pairing, Self.replySignature, Self.offerSignature, Self.statusSignature]
        pinned += Self.shownRows.flatMap { [$0.label, $0.context, $0.bytes, $0.digest] }.filter { !$0.isEmpty }
        pinned += Self.offers.flatMap { [$0.slot, $0.shown, $0.bytes, $0.digest] }
        pinned += Self.replies.flatMap { [$0.slot, $0.text, $0.shown, $0.textDigest, $0.bytes, $0.digest] }
        pinned += Self.statuses.flatMap { [$0.slot, $0.replyDigest, $0.bytes, $0.digest] }.filter { !$0.isEmpty }
        #expect(pinned.count == 78, "vacuity: every row's values are checked (\(pinned.count))")
        for value in pinned {
            #expect(!value.isEmpty && value.count % 2 == 0 && value.allSatisfy { "0123456789abcdef".contains($0) },
                    "'\(value.prefix(16))…' is not lowercase hex")
        }
        for key in [Self.phoneKey, Self.macKey] {
            #expect(Self.bytes(key).count == 65 && Self.bytes(key).first == 0x04, "an x9.63 key")
            #expect((try? P256.Signing.PublicKey(x963Representation: Self.bytes(key))) != nil, "a P-256 point")
        }
        #expect(Self.phoneKey != Self.macKey)
    }

    /// The pairing every row names is pairing v2's digest of the two keys.
    @Test func thePairingIsThePairingDigestOfBothKeys() throws {
        let input = try #require(PairingV2.pairingDigestInput(phoneKey: Self.bytes(Self.phoneKey), macKey: Self.bytes(Self.macKey)))
        #expect(Self.hex(Self.sha256(input)) == Self.pairing)
    }

    /// The four domains, each a whole literal, distinct, none opening
    /// another, and none opening or opened by an earlier domain.
    @Test func theDomainsArePinned() {
        #expect(ReplySigning.offerDomain == "napcat-offer-v1")
        #expect(ReplySigning.offerShownDomain == "napcat-offer-shown-v1")
        #expect(ReplySigning.replyDomain == "napcat-reply-v1")
        #expect(ReplySigning.statusDomain == "napcat-status-v1")
        #expect(ReplySigning.domains == [ReplySigning.offerDomain, ReplySigning.offerShownDomain, ReplySigning.replyDomain,
                                         ReplySigning.statusDomain])
        let earlier: [String] = [ApprovalSigning.decisionDomain, ApprovalSigning.shownDomain, ApprovalSigning.pairDomain,
                                 ApprovalSigning.pairConfirmDomain, ApprovalSigning.pairProofDomain, ApprovalSigning.pairNameLabel]
            + PairingV2.domains
        let names: [String] = earlier + ReplySigning.domains
        #expect(names.count == 17 && Set(names).count == names.count)
        let opening: [String] = names.flatMap { first in names.filter { $0 != first && $0.hasPrefix(first) }.map { first + " opens " + $0 } }
        #expect(opening.isEmpty, "\(opening): a message of one could start like the other")
    }

    // MARK: The offer as shown (napcat-offer-shown-v1)

    @Test(arguments: ReplySigningVectorTests.shownRows)
    func theShownInputIsPinned(_ row: ShownRow) throws {
        let label = Self.bytes(row.label), context = Self.bytes(row.context)
        let input = try #require(ReplySigning.offerShownInput(label: label, context: context, contextState: row.state))
        #expect(Self.hex(input) == row.bytes, "\(row.name)")
        #expect(Self.hex(Self.sha256(input)) == row.digest, "\(row.name)")
        #expect(input == Self.assembled(ReplySigning.offerShownDomain, [("label", label), ("context", context),
                                                                        ("contextState", Array(row.state.token.utf8))]),
                "\(row.name): the suite's assembler")
    }

    /// A suppressed context is an empty one; the other two states take any
    /// bytes, none at all included.
    @Test func aSuppressedContextIsEmpty() {
        let label: [UInt8] = Array("notes".utf8)
        #expect(ReplySigning.offerShownInput(label: label, context: [], contextState: .suppressed) != nil)
        #expect(ReplySigning.offerShownInput(label: label, context: [0x78], contextState: .suppressed) == nil)
        #expect(ReplySigning.offerShownInput(label: label, context: [0x0a], contextState: .suppressed) == nil)
        for state in [ReplyWire.ContextState.shown, .cut] {
            #expect(ReplySigning.offerShownInput(label: label, context: [], contextState: state) != nil, "\(state.token)")
            #expect(ReplySigning.offerShownInput(label: label, context: [0xff, 0x00], contextState: state) != nil, "\(state.token)")
        }
    }

    // MARK: The offer (napcat-offer-v1)

    @Test(arguments: ReplySigningVectorTests.offers)
    func theOfferIsPinned(_ row: OfferRow) throws {
        let message = try #require(Self.offer(row), "\(row.name)")
        #expect(Self.hex(message) == row.bytes, "\(row.name)")
        #expect(Self.hex(Self.sha256(message)) == row.digest, "\(row.name)")
        let fields: [(String, [UInt8])] = [("wire", Self.decimal(row.wireVersion)), ("pairing", Self.bytes(Self.pairing)),
                                           ("slot", Self.bytes(row.slot)), ("kind", Array("idle".utf8)), ("minted", Self.decimal(row.minted)),
                                           ("expires", Self.decimal(row.expires)), ("shown", Self.bytes(row.shown))]
        #expect(message == Self.assembled(ReplySigning.offerDomain, fields), "\(row.name): the suite's assembler")
    }

    // MARK: The reply (napcat-reply-v1)

    @Test(arguments: ReplySigningVectorTests.replies)
    func theReplyIsPinned(_ row: ReplyRow) throws {
        #expect(Self.hex(Self.sha256(Self.bytes(row.text))) == row.textDigest, "\(row.name)")
        let message = try #require(Self.reply(row), "\(row.name)")
        #expect(Self.hex(message) == row.bytes, "\(row.name)")
        #expect(Self.hex(Self.sha256(message)) == row.digest, "\(row.name)")
        let fields: [(String, [UInt8])] = [("wire", Self.decimal(1)), ("pairing", Self.bytes(Self.pairing)), ("slot", Self.bytes(row.slot)),
                                           ("kind", Array("text".utf8)), ("text", Self.bytes(row.textDigest)),
                                           ("decided", Self.decimal(row.decided)), ("shown", Self.bytes(row.shown))]
        #expect(message == Self.assembled(ReplySigning.replyDomain, fields), "\(row.name): the suite's assembler")
        #expect(ReplyTextPolicy.replyRefusal(Self.bytes(row.text)) == nil, "\(row.name): a text the rules accept")
    }

    /// Text Swift calls equal (composed against decomposed accents) is
    /// other bytes: both are accepted, and they hash, and so sign,
    /// differently. Nothing is normalised.
    @Test func composedAndDecomposedTextAreBothAcceptedAndHashDifferently() throws {
        let composed = try #require(Self.replies.first { $0.name == "composed" })
        let decomposed = try #require(Self.replies.first { $0.name == "decomposed" })
        let one = Self.bytes(composed.text), other = Self.bytes(decomposed.text)
        #expect(String(decoding: one, as: UTF8.self) == String(decoding: other, as: UTF8.self), "Swift calls the two texts equal")
        #expect(one != other, "they are other bytes")
        #expect(ReplyTextPolicy.replyRefusal(one) == nil && ReplyTextPolicy.replyRefusal(other) == nil, "both are accepted")
        #expect(composed.textDigest != decomposed.textDigest && Self.sha256(one) != Self.sha256(other), "they hash differently")
        #expect(composed.bytes != decomposed.bytes, "and sign differently")
        let shownOne = try #require(Self.shownRows.first { $0.name == "composed" })
        let shownOther = try #require(Self.shownRows.first { $0.name == "decomposed" })
        #expect(String(decoding: Self.bytes(shownOne.context), as: UTF8.self) == String(decoding: Self.bytes(shownOther.context), as: UTF8.self))
        #expect(shownOne.digest != shownOther.digest, "a context's two forms are shown digests apart")
    }

    // MARK: The status (napcat-status-v1)

    @Test(arguments: ReplySigningVectorTests.statuses)
    func theStatusIsPinned(_ row: StatusRow) throws {
        let message = try #require(Self.status(row), "\(row.name)")
        #expect(Self.hex(message) == row.bytes, "\(row.name)")
        #expect(Self.hex(Self.sha256(message)) == row.digest, "\(row.name)")
        let fields: [(String, [UInt8])] = [("wire", Self.decimal(1)), ("pairing", Self.bytes(Self.pairing)), ("slot", Self.bytes(row.slot)),
                                           ("code", Array(row.code.token.utf8)), ("time", Self.decimal(row.time)),
                                           ("reply", Self.bytes(row.replyDigest))]
        #expect(message == Self.assembled(ReplySigning.statusDomain, fields), "\(row.name): the suite's assembler")
    }

    /// The status builder takes a reply digest exactly as the code allows:
    /// of the fourteen pairs of seven codes and two lengths, ten are built
    /// and four refused (`delivered`, `unconfirmed` and `notDelivered` with
    /// no digest, `refused` with one); 31 and 33 bytes are refused for
    /// every code.
    @Test func theStatusBuilderTakesTheReplyDigestAsTheCodeAllows() {
        let pairing = Self.bytes(Self.pairing), slot = Self.bytes(Self.offers[0].slot), digest = [UInt8](repeating: 0x7e, count: 32)
        var built: [String] = [], refused: [String] = []
        for code in ReplyWire.StatusCode.allCases {
            for reply in [[UInt8](), digest] {
                let message = ReplySigning.statusMessage(wireVersion: 1, pairing: pairing, slot: slot, code: code, time: 1, replyDigest: reply)
                if message == nil { refused.append(code.token + "/" + String(reply.count)) } else { built.append(code.token + "/" + String(reply.count)) }
            }
            for count in [1, 31, 33, 64] {
                #expect(ReplySigning.statusMessage(wireVersion: 1, pairing: pairing, slot: slot, code: code, time: 1,
                                                   replyDigest: [UInt8](repeating: 1, count: count)) == nil, "\(code.token), \(count) bytes")
            }
        }
        #expect(refused == ["delivered/0", "unconfirmed/0", "notDelivered/0", "refused/32"], "\(refused)")
        #expect(built.count == 10, "\(built)")
    }

    // MARK: The fixed signatures

    /// Each fixed signature verifies under its key over its own message,
    /// and over no other message, under no other key, with no bit changed.
    @Test func theFixedSignaturesVerifyOverTheirOwnMessagesOnly() throws {
        let phone = try P256.Signing.PublicKey(x963Representation: Self.bytes(Self.phoneKey))
        let mac = try P256.Signing.PublicKey(x963Representation: Self.bytes(Self.macKey))
        let reply = try #require(Self.reply(Self.replies[0]))
        let offer = try #require(Self.offer(Self.offers[0]))
        let status = try #require(Self.status(Self.statuses[0]))
        let rows: [(name: String, signature: String, key: P256.Signing.PublicKey, other: P256.Signing.PublicKey, message: [UInt8])] = [
            ("the reply", Self.replySignature, phone, mac, reply),
            ("the offer", Self.offerSignature, mac, phone, offer),
            ("the status", Self.statusSignature, mac, phone, status),
        ]
        let messages: [[UInt8]] = [reply, offer, status] + Self.replies.dropFirst().compactMap { Self.reply($0) }
            + Self.offers.dropFirst().compactMap { Self.offer($0) } + Self.statuses.dropFirst().compactMap { Self.status($0) }
        #expect(messages.count == 11, "vacuity: every message is tried")
        for row in rows {
            let raw = Self.bytes(row.signature)
            #expect(raw.count == ApprovalSigning.signatureByteCount, "\(row.name)")
            let signature = try P256.Signing.ECDSASignature(rawRepresentation: raw)
            #expect(row.key.isValidSignature(signature, for: row.message), "\(row.name): the fixed signature verifies")
            #expect(row.key.isValidSignature(signature, for: SHA256.hash(data: row.message)), "\(row.name): over its digest too")
            #expect(!row.other.isValidSignature(signature, for: row.message), "\(row.name): under another key")
            for message in messages where message != row.message {
                #expect(!row.key.isValidSignature(signature, for: message), "\(row.name): over another message")
            }
            for index in [0, 31, 32, 63] {
                var flipped = raw
                flipped[index] ^= 0x01
                if let changed = try? P256.Signing.ECDSASignature(rawRepresentation: flipped) {
                    #expect(!row.key.isValidSignature(changed, for: row.message), "\(row.name): bit flipped at \(index)")
                }
            }
            var changedMessage = row.message
            changedMessage[changedMessage.count - 2] ^= 0x01
            #expect(!row.key.isValidSignature(signature, for: changedMessage), "\(row.name): one changed byte")
        }
    }

    // MARK: Every builder's form

    /// Each length-prefixed message opens with its own domain and a line
    /// feed.
    @Test func everyMessageOpensWithItsOwnDomain() throws {
        let shown = try #require(ReplySigning.offerShownInput(label: [], context: [], contextState: .suppressed))
        let pairs: [([UInt8]?, String)] = [(Self.offer(Self.offers[0]), ReplySigning.offerDomain), (shown, ReplySigning.offerShownDomain),
                                          (Self.reply(Self.replies[0]), ReplySigning.replyDomain),
                                          (Self.status(Self.statuses[0]), ReplySigning.statusDomain)]
        for (message, domain) in pairs {
            #expect(message?.starts(with: Array((domain + "\n").utf8)) == true, "\(domain)")
        }
    }

    /// Values a builder refuses: a negative version or time, digests and
    /// pairings that are not 32 bytes, slots that are not 16 bytes or are
    /// zero, and an offer's times outside the life the phone accepts.
    static let formPairing: [UInt8] = bytes(pairing)
    static let formSlot: [UInt8] = bytes(offers[0].slot)
    static let formDigest: [UInt8] = [UInt8](repeating: 0x42, count: 32)

    static func formOffer(wire: Int = 1, pairing: [UInt8] = formPairing, slot: [UInt8] = formSlot, minted: Int = 1_800_000_000,
                      expires: Int = 1_800_000_600, shown: [UInt8] = formDigest) -> [UInt8]? {
        ReplySigning.offerMessage(wireVersion: wire, pairing: pairing, slot: slot, kind: .idle, minted: minted, expires: expires, shown: shown)
    }

    static func formReply(wire: Int = 1, pairing: [UInt8] = formPairing, slot: [UInt8] = formSlot, text: [UInt8] = formDigest, decided: Int = 1,
                      shown: [UInt8] = formDigest) -> [UInt8]? {
        ReplySigning.replyMessage(wireVersion: wire, pairing: pairing, slot: slot, kind: .text, textDigest: text, decided: decided, shown: shown)
    }

    static func formStatus(wire: Int = 1, pairing: [UInt8] = formPairing, slot: [UInt8] = formSlot, time: Int = 1) -> [UInt8]? {
        ReplySigning.statusMessage(wireVersion: wire, pairing: pairing, slot: slot, code: .delivered, time: time, replyDigest: formDigest)
    }

    @Test func theBuildersRefuseValuesOutsideTheirForm() {
        #expect(Self.formOffer() != nil, "vacuity: the defaults are built")
        #expect(Self.formReply() != nil, "vacuity: the defaults are built")
        #expect(Self.formStatus() != nil, "vacuity: the defaults are built")
        #expect(Self.formOffer(wire: 0) != nil, "zero is a value")
        #expect(Self.formReply(wire: 0, decided: 0) != nil, "zero is a value")
        #expect(Self.formStatus(wire: 0, time: 0) != nil, "zero is a value")
        #expect(Self.formOffer(wire: -1) == nil, "a negative version")
        #expect(Self.formReply(wire: -1) == nil, "a negative version")
        #expect(Self.formStatus(wire: -1) == nil, "a negative version")
        #expect(Self.formReply(decided: -1) == nil, "a negative time")
        #expect(Self.formStatus(time: -1) == nil, "a negative time")
        for count in [0, 31, 33, 64] {
            let wrong: [UInt8] = [UInt8](repeating: 0x42, count: count)
            #expect(Self.formOffer(pairing: wrong) == nil, "a \(count)-byte pairing")
            #expect(Self.formReply(pairing: wrong) == nil, "a \(count)-byte pairing")
            #expect(Self.formStatus(pairing: wrong) == nil, "a \(count)-byte pairing")
            #expect(Self.formOffer(shown: wrong) == nil, "a \(count)-byte shown digest")
            #expect(Self.formReply(shown: wrong) == nil, "a \(count)-byte shown digest")
            #expect(Self.formReply(text: wrong) == nil, "a \(count)-byte text digest")
        }
        let slots: [[UInt8]] = [[], [UInt8](repeating: 1, count: 15), [UInt8](repeating: 1, count: 17), [UInt8](repeating: 0, count: 16),
                                [UInt8](repeating: 1, count: 32)]
        for bad in slots {
            #expect(Self.formOffer(slot: bad) == nil, "a slot of \(bad.count) bytes")
            #expect(Self.formReply(slot: bad) == nil, "a slot of \(bad.count) bytes")
            #expect(Self.formStatus(slot: bad) == nil, "a slot of \(bad.count) bytes")
        }
        // The offer's life: 0 < expires - minted <= the cap.
        #expect(Self.formOffer(minted: 1_800_000_000, expires: 1_800_000_600) != nil, "600 s")
        #expect(Self.formOffer(minted: 1_800_000_000, expires: 1_800_000_601) == nil, "601 s")
        #expect(Self.formOffer(minted: 1_800_000_000, expires: 1_800_003_600) == nil, "3,600 s")
        #expect(Self.formOffer(minted: 1_800_000_000, expires: 1_800_000_000) == nil, "0 s")
        #expect(Self.formOffer(minted: 1_800_000_000, expires: 1_799_999_999) == nil, "a negative life")
        #expect(Self.formOffer(minted: -1, expires: 599) == nil, "a negative mint")
    }

    /// Every signed field is in the bytes: changing any one value changes
    /// the message.
    @Test func everyFieldIsSigned() throws {
        let row = Self.replies[0]
        let base = try #require(Self.reply(row))
        let pairing = Self.bytes(Self.pairing), slot = Self.bytes(row.slot), shown = Self.bytes(row.shown), text = Self.bytes(row.textDigest)
        let other = [UInt8](repeating: 0x5a, count: 32)
        let changed: [[UInt8]?] = [
            ReplySigning.replyMessage(wireVersion: 2, pairing: pairing, slot: slot, kind: .text, textDigest: text, decided: row.decided, shown: shown),
            ReplySigning.replyMessage(wireVersion: 1, pairing: other, slot: slot, kind: .text, textDigest: text, decided: row.decided, shown: shown),
            ReplySigning.replyMessage(wireVersion: 1, pairing: pairing, slot: Self.bytes(Self.offers[2].slot), kind: .text, textDigest: text,
                                      decided: row.decided, shown: shown),
            ReplySigning.replyMessage(wireVersion: 1, pairing: pairing, slot: slot, kind: .text, textDigest: other, decided: row.decided, shown: shown),
            ReplySigning.replyMessage(wireVersion: 1, pairing: pairing, slot: slot, kind: .text, textDigest: text, decided: row.decided + 1, shown: shown),
            ReplySigning.replyMessage(wireVersion: 1, pairing: pairing, slot: slot, kind: .text, textDigest: text, decided: row.decided, shown: other),
        ]
        for (index, message) in changed.enumerated() {
            let built = try #require(message, "change \(index)")
            #expect(built != base, "change \(index) is signed")
        }
        // The pairing and the slot never swap places with a value of the same
        // size in another message: each message holds its own domain.
        let offer = try #require(Self.offer(Self.offers[0]))
        let status = try #require(Self.status(Self.statuses[0]))
        #expect(Set([Self.hex(base), Self.hex(offer), Self.hex(status)]).count == 3)
    }
}
// MARK: - END REPLY SIGNING VECTORS

/// The phone runs the very same suite: the region between the markers is
/// byte-identical in both files (like the signing vectors' twins), so a row
/// changed on one device alone fails here, and the phone's run of the rows
/// proves its CryptoKit takes the same digests and signature checks of the
/// same bytes.
struct ReplySigningVectorTwinTests {
    static let macFile = "Tests/NapCatTests/ReplySigningVectorTests.swift"
    static let phoneFile = "ios/NapCatPhone/NapCatPhoneTests/ReplySigningVectorTests.swift"
    static let opening = "\n// MARK: - BEGIN REPLY SIGNING VECTORS\n"
    static let closing = "\n// MARK: - END REPLY SIGNING VECTORS\n"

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
        let whole: Bool = mac.contains("@Suite struct ReplySigningVectorTests {") && mac.contains("static let replies: [ReplyRow] = [")
            && mac.contains("func everyFieldIsSigned()")
        #expect(whole && mac.count > 20_000, "vacuity: the whole suite is compared (\(mac.count))")
        #expect(mac == phone, "the phone's reply signing vectors drifted from the Mac's — keep the twins alike")
        // The comparison bites: one changed digit, a dropped row, a second
        // region, a missing end.
        let digit = mac.replacingOccurrences(of: Self.firstDigits, with: Self.firstDigitsChanged)
        #expect(digit != mac && digit != phone)
        let dropped = mac.replacingOccurrences(of: "            ReplySigning.replyMessage(wireVersion: 2, ", with: "            //ReplySigning.replyMessage(wireVersion: 2, ")
        #expect(dropped != mac && dropped != phone)
        #expect(Self.region("x" + Self.opening + "a" + Self.closing + Self.opening + "b" + Self.closing) == nil)
        #expect(Self.region("x" + Self.opening + "a") == nil)
    }

    /// The first digits of the reply signature, and the same with one
    /// digit changed.
    static let firstDigits = "static let replySignature = \"" + String(ReplySigningVectorTests.replySignature.prefix(8))
    static let firstDigitsChanged = "static let replySignature = \"" + String(ReplySigningVectorTests.replySignature.prefix(7)) + "x"
}

/// The Mac's reply verifier over the reply wire itself (Mac only: the phone
/// verifies no reply). The fixed reply above, signed by the rows' phone
/// key, verifies through `ReplyVerifier.verify` over a slot that pairs the
/// rows' two keys: the verifier takes the wire version, the reply kinds,
/// the text rules, pairing v2's digest of both keys and the reply message
/// from NapCatWire. Another Mac key, another phone key, a changed text,
/// time or shown digest, another kind or version, a text the rules refuse
/// and no pairing are each refused, with their own code.
struct ReplySigningMacVerifierTests {
    typealias Vectors = ReplySigningVectorTests

    static let phoneKey: [UInt8] = Vectors.bytes(Vectors.phoneKey)
    static let macKey: [UInt8] = Vectors.bytes(Vectors.macKey)
    static let basic: Vectors.ReplyRow = Vectors.replies[0]
    static let pairedAt = Date(timeIntervalSince1970: 1_800_000_000)

    /// A slot and its item over fakes (never the keychain, the approvals
    /// folder or the preferences), made live by the slot's own commit of
    /// the two keys named: any block within the bound, and a self-test that
    /// passes (the rows keep no private half). No phone key: a slot never
    /// paired.
    static func slot(phoneKey: [UInt8]? = phoneKey, macKey: [UInt8] = macKey) throws -> (keys: PairedKeyStore, items: FakeTopicStore) {
        let items = FakeTopicStore()
        let keys = PairedKeyStore(items: items, unpairs: UnpairRecord(medium: FakeTopicStore()),
                                  liveMarker: PairingLiveMarker(medium: FakeTopicStore()))
        if let phoneKey {
            let phone: PairedPhone = try #require(PairedPhone(publicKey: phoneKey, macKey: macKey, pairedAt: Self.pairedAt))
            let block = MacKeyBlock(enclaveBlock: [UInt8](repeating: 0x5a, count: 32), macKey: macKey)
            #expect(keys.commit(phone, block: block, selfTest: { _ in true }), "vacuity: the pairing is committed")
            #expect(keys.read() == .paired(phone), "vacuity: the slot reads the pairing")
        }
        return (keys, items)
    }

    /// A row's claim as its record would carry it, with the fixed signature
    /// unless another is given.
    static func evidence(_ row: Vectors.ReplyRow = basic, wireVersion: Int = 1, kind: String = "text", text: [UInt8]? = nil,
                         decided: Int? = nil, signature: [UInt8]? = nil) -> ReplyEvidence {
        ReplyEvidence(wireVersion: wireVersion, slot: row.slot, kind: kind, text: text ?? Vectors.bytes(row.text),
                      decided: Date(timeIntervalSince1970: TimeInterval(decided ?? row.decided)),
                      signature: Data(signature ?? Vectors.bytes(Vectors.replySignature)))
    }

    /// The row's slot, open, with what its offer showed (or `shown`).
    static func open(_ row: Vectors.ReplyRow = basic, shown: [UInt8]? = nil) throws -> ReplyOpenSlot {
        ReplyOpenSlot(id: try #require(ReplySlotID(hex: row.slot)), shown: shown ?? Vectors.bytes(row.shown))
    }

    /// One verification through `slot`: the result, the audit lines, and
    /// how many times the slot's item was read.
    static func verify(_ evidence: ReplyEvidence, _ open: ReplyOpenSlot,
                       _ slot: (keys: PairedKeyStore, items: FakeTopicStore)) -> (result: ReplyVerification, lines: [String], reads: Int) {
        var lines: [String] = []
        let before = slot.items.readCount
        let result = ReplyVerifier.verify(evidence, slot: open, keys: slot.keys) { lines.append($0.code) }
        return (result, lines, slot.items.readCount - before)
    }

    static let refusedLine = "slot=0123456789abcdeffedcba9876543210 reply.unverified."

    /// The suite's own assembly of the pairing digest's input: the domain
    /// line, the phone's key, then the Mac's.
    static func keysInput(phone: [UInt8], mac: [UInt8]) -> [UInt8] {
        Vectors.assembled("napcat-pair-keys-v2", [("phoneKey", phone), ("macKey", mac)])
    }

    /// The fixed reply, under the slot that pairs the rows' two keys: the
    /// row's own bytes, its digest, no audit line, one read of the item.
    @Test func theFixedReplyVerifiesThroughTheSlot() throws {
        let outcome = Self.verify(Self.evidence(), try Self.open(), try Self.slot())
        guard case .accepted(let reply) = outcome.result else {
            Issue.record("the fixed reply must verify: \(outcome.result)")
            return
        }
        #expect(reply.text == Vectors.bytes(Self.basic.text), "the row's text bytes")
        #expect(Vectors.hex(reply.textDigest) == Self.basic.textDigest && Self.basic.textDigest.hasPrefix("7e4d"))
        #expect(reply.slot == ReplySlotID(hex: Self.basic.slot))
        #expect(outcome.lines.isEmpty, "an accepted reply audits nothing")
        #expect(outcome.reads == 1, "the slot's item is read once")
    }

    /// One changed field of the fixed reply: one text byte, the time, the
    /// shown digest. Each is refused, with one audit line.
    @Test func aChangedFieldOfTheFixedReplyIsRefused() throws {
        var text = Vectors.bytes(Self.basic.text)
        text[0] ^= 0x01
        #expect(ReplyTextPolicy.replyRefusal(text) == nil, "vacuity: the rules take the changed text")
        let cases: [(String, ReplyEvidence, ReplyOpenSlot)] = [
            ("one changed byte of the text", Self.evidence(text: text), try Self.open()),
            ("one second later", Self.evidence(decided: Self.basic.decided + 1), try Self.open()),
            ("another shown digest", Self.evidence(), try Self.open(shown: [UInt8](repeating: 0x42, count: 32))),
        ]
        for (name, evidence, open) in cases {
            let outcome = Self.verify(evidence, open, try Self.slot())
            #expect(outcome.result == .refused(.signatureInvalid), "\(name)")
            #expect(outcome.lines == [Self.refusedLine + "signatureInvalid"], "\(name): one audit line")
        }
    }

    /// The fixed reply under a slot that pairs the rows' phone key with
    /// another Mac key, or another phone key with the rows' Mac key.
    @Test func anotherMacKeyOrAnotherPhoneKeyRefusesTheFixedReply() throws {
        let otherMac: [UInt8] = Vectors.bytes(PairingV2VectorTests.macKey)
        let otherPhone: [UInt8] = Vectors.bytes(PairingV2VectorTests.phoneKey)
        #expect(otherMac != Self.macKey && otherPhone != Self.phoneKey && otherMac != Self.phoneKey && otherPhone != Self.macKey)
        let sameMac = Self.verify(Self.evidence(), try Self.open(), try Self.slot(macKey: otherMac))
        #expect(sameMac.result == .refused(.signatureInvalid), "the same phone key, another Mac key")
        let samePhone = Self.verify(Self.evidence(), try Self.open(), try Self.slot(phoneKey: otherPhone))
        #expect(samePhone.result == .refused(.signatureInvalid), "another phone key, the same Mac key")
        #expect(Self.verify(Self.evidence(), try Self.open(), try Self.slot()).result != .refused(.signatureInvalid),
                "vacuity: the rows' own pairing verifies")
    }

    /// The fixed reply's claim outside the wire's rules: another spelling of
    /// the kind, another version, a text the rules refuse.
    @Test func aClaimOutsideTheWiresRulesIsRefusedWithItsOwnCode() throws {
        let cases: [(String, ReplyEvidence, ReplyUnverifiedReason)] = [
            ("another spelling of the kind", Self.evidence(kind: "Text"), .unknownKind),
            ("another wire version", Self.evidence(wireVersion: 2), .wrongWireVersion),
            ("a text the rules refuse", Self.evidence(text: Array("/clear".utf8)), .textRefused),
        ]
        for (name, evidence, reason) in cases {
            let outcome = Self.verify(evidence, try Self.open(), try Self.slot())
            #expect(outcome.result == .refused(reason), "\(name)")
            #expect(outcome.lines == [Self.refusedLine + reason.rawValue], "\(name): one audit line")
        }
    }

    /// No pairing: a slot never paired, and the rows' slot after Unpair.
    @Test func withoutAPairingTheFixedReplyIsRefused() throws {
        let never = Self.verify(Self.evidence(), try Self.open(), try Self.slot(phoneKey: nil))
        #expect(never.result == .refused(.noPairedKey), "a slot never paired")
        let slot = try Self.slot()
        #expect(Self.verify(Self.evidence(), try Self.open(), slot).result != .refused(.noPairedKey), "vacuity: paired, it verifies")
        #expect(slot.keys.unpair(), "vacuity: the Unpair went through")
        let unpaired = Self.verify(Self.evidence(), try Self.open(), slot)
        #expect(unpaired.result == .refused(.noPairedKey), "the slot after Unpair")
        #expect(unpaired.lines == [Self.refusedLine + "noPairedKey"])
    }

    /// Rows signed here by a test key over the suite's own assembly of each
    /// row's fields, under SHA-256 of its own assembly of the digest input
    /// for the test key and the rows' Mac key: each verifies, for its own
    /// bytes only. The composed and the decomposed text are other bytes.
    @Test func repliesSignedOverTheSuitesOwnBytesVerify() throws {
        let key = P256.Signing.PrivateKey()
        let phoneKey: [UInt8] = Array(key.publicKey.x963Representation)
        let pairing: [UInt8] = Vectors.sha256(Self.keysInput(phone: phoneKey, mac: Self.macKey))
        var signatures: [String: [UInt8]] = [:]
        for name in ["composed", "decomposed", "decidedZero"] {
            let row = try #require(Vectors.replies.first { $0.name == name })
            let fields: [(String, [UInt8])] = [("wire", Vectors.decimal(1)), ("pairing", pairing), ("slot", Vectors.bytes(row.slot)),
                                               ("kind", Array("text".utf8)), ("text", Vectors.sha256(Vectors.bytes(row.text))),
                                               ("decided", Vectors.decimal(row.decided)), ("shown", Vectors.bytes(row.shown))]
            let message: [UInt8] = Vectors.assembled("napcat-reply-v1", fields)
            let signature: [UInt8] = Array(try key.signature(for: message).rawRepresentation)
            signatures[name] = signature
            let outcome = Self.verify(Self.evidence(row, signature: signature), try Self.open(row),
                                      try Self.slot(phoneKey: phoneKey))
            guard case .accepted(let reply) = outcome.result else {
                Issue.record("\(name) must verify: \(outcome.result)")
                continue
            }
            #expect(reply.text == Vectors.bytes(row.text) && Vectors.hex(reply.textDigest) == row.textDigest, "\(name)")
        }
        let composed = try #require(Vectors.replies.first { $0.name == "composed" })
        let decomposed = try #require(Vectors.replies.first { $0.name == "decomposed" })
        let swapped = Self.verify(Self.evidence(composed, text: Vectors.bytes(decomposed.text), signature: signatures["composed"]),
                                  try Self.open(composed), try Self.slot(phoneKey: phoneKey))
        #expect(swapped.result == .refused(.signatureInvalid), "the decomposed text under the composed text's signature")
    }

    /// The code both devices showed is cut from the pinned pairing digest:
    /// its first 12 hex digits. One key twice is no pairing.
    @Test func thePairingsCodeIsCutFromThePinnedDigest() throws {
        let phone: PairedPhone = try #require(PairedPhone(publicKey: Self.phoneKey, macKey: Self.macKey, pairedAt: Self.pairedAt))
        #expect(phone.fingerprint.lowercaseHex == String(Vectors.pairing.prefix(12)))
        #expect(phone.fingerprint.lowercaseHex == "65cb70be2883")
        #expect(PairedPhone(publicKey: Self.phoneKey, macKey: Self.phoneKey, pairedAt: Self.pairedAt) == nil, "the two keys are one")
        #expect(Vectors.hex(Vectors.sha256(Self.keysInput(phone: Self.phoneKey, mac: Self.macKey))) == Vectors.pairing,
                "the suite's own assembly of the digest input gives the pinned digest")
    }
}
