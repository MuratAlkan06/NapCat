import CryptoKit
import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing

/// F4.1 replies on the phone (#362): the one place a reply is signed. It
/// reads a verified offer alone, signs the SHA-256 of the draft's exact
/// bytes with the offer's own shown digest, at a whole second, once per
/// match; the match is spent on every path. Software keys and memory only.
@MainActor
@Suite struct ReplySignerTests {
    static let basic: [UInt8] = ReplySigningVectorTests.bytes(ReplySigningVectorTests.replies[0].text)

    /// The vectors' `basic` reply to the `tenMinutes` offer at 1800000123:
    /// the signer's message is the pinned bytes, and the phone key's fixed
    /// signature over them is the one the reply carries.
    @Test func theSignersMessageIsTheVectorsReply() throws {
        let (keyring, enclave) = try VectorEnclave.keyring()
        let offer = try ReplyOfferCheck.drawable(try #require(VectorEnclave.tenMinutes()), with: MacSignature(keyring: keyring)).get()
        let row = ReplySigningVectorTests.replies[0]
        #expect(ReplySigner.textDigest(Self.basic) == ReplySigningVectorTests.bytes(row.textDigest))
        let message = ReplySigner.message(textDigest: ReplySigner.textDigest(Self.basic), for: offer,
                                          decided: Date(timeIntervalSince1970: 1_800_000_123))
        #expect(message == ReplySigningVectorTests.bytes(row.bytes))
        let match = TestMatch()
        let outcome = ReplySigner.sign(Self.basic, for: offer, at: Date(timeIntervalSince1970: 1_800_000_123.75), with: keyring, match: match)
        guard case .signed(let reply) = outcome else {
            Issue.record("not signed: \(outcome)")
            return
        }
        #expect(enclave.signed == [ReplySigningVectorTests.bytes(row.bytes)], "one signature, over the pinned bytes")
        #expect(reply.signature == Data(ReplySigningVectorTests.bytes(ReplySigningVectorTests.replySignature)))
        #expect(reply.text == Self.basic && reply.textDigest == ReplySigningVectorTests.bytes(row.textDigest))
        #expect(reply.decided == Date(timeIntervalSince1970: 1_800_000_123), "a whole second")
        #expect(reply.slot == offer.slot)
        #expect(!match.isValid, "the match is spent")
    }

    /// The text digest is over the exact bytes: composed and decomposed
    /// forms of one text are two digests, and nothing is trimmed.
    @Test func theTextDigestIsOverTheExactBytes() throws {
        let composed = ReplySigningVectorTests.bytes(ReplySigningVectorTests.replies[1].text)
        let decomposed = ReplySigningVectorTests.bytes(ReplySigningVectorTests.replies[2].text)
        #expect(ReplySigner.textDigest(composed) == ReplySigningVectorTests.bytes(ReplySigningVectorTests.replies[1].textDigest))
        #expect(ReplySigner.textDigest(decomposed) == ReplySigningVectorTests.bytes(ReplySigningVectorTests.replies[2].textDigest))
        #expect(ReplySigner.textDigest(Array(" yes ".utf8)) != ReplySigner.textDigest(Array("yes".utf8)))
        #expect(ReplySigner.textDigest(Array("yes\n".utf8)) == Array(SHA256.hash(data: Array("yes\n".utf8))))
    }

    /// The phone's own key signs, over the message with the offer's own
    /// shown digest: the Mac's checks, rebuilt from the wire alone, accept
    /// it, and refuse it for another text, time or shown digest.
    @Test func theMacsChecksAcceptTheSignedReply() throws {
        let world = try ReplyWorld()
        let offer = try world.verified(try world.offer())
        let text: [UInt8] = Array("Run the tests again, please.".utf8)
        let match = TestMatch()
        guard case .signed(let reply) = ReplySigner.sign(text, for: offer, at: world.clock.now, with: world.keys.keyring, match: match) else {
            Issue.record("not signed")
            return
        }
        let seconds = Int(world.clock.now.timeIntervalSince1970)
        func message(text: [UInt8], decided: Int, shown: [UInt8]) -> [UInt8]? {
            ReplySigning.replyMessage(wireVersion: 1, pairing: world.pairing, slot: ReplyWorld.slot, kind: .text,
                                      textDigest: Array(SHA256.hash(data: text)), decided: decided, shown: shown)
        }
        let own = try #require(message(text: text, decided: seconds, shown: offer.shown))
        #expect(SignatureCheck.verifies(reply.signature, over: own, by: world.phoneKey))
        let others: [[UInt8]?] = [message(text: text + [0x2E], decided: seconds, shown: offer.shown),
                                  message(text: text, decided: seconds + 1, shown: offer.shown),
                                  message(text: text, decided: seconds, shown: Array(SHA256.hash(data: Array("drawn".utf8))))]
        for other in others {
            #expect(!SignatureCheck.verifies(reply.signature, over: try #require(other), by: world.phoneKey))
        }
        #expect(world.keys.enclave.signed.count == 1 && !match.isValid)
    }

    /// One match signs one reply; a spent match, no pairing, a key that
    /// would not sign: nothing comes of it, and the match is spent.
    @Test func theMatchIsSpentOnEveryPath() throws {
        let world = try ReplyWorld()
        let offer = try world.verified(try world.offer())
        let text: [UInt8] = Array("yes".utf8)
        let spent = TestMatch()
        spent.invalidate()
        #expect(ReplySigner.sign(text, for: offer, at: world.clock.now, with: world.keys.keyring, match: spent) == .notSigned)
        let late = TestMatch()
        #expect(ReplySigner.sign(text, for: offer, at: Date(timeIntervalSince1970: 1.5e16), with: world.keys.keyring, match: late)
            == .notSigned, "a time past 2^53 seconds")
        #expect(!late.isValid)
        let unpairedWorld = PhoneKeyringTests.World()
        let none = TestMatch()
        #expect(ReplySigner.sign(text, for: offer, at: world.clock.now, with: unpairedWorld.keyring, match: none) == .unpaired)
        #expect(!none.isValid && unpairedWorld.enclave.signed.isEmpty)
        world.keys.enclave.forced = .notAuthorized
        let refused = TestMatch()
        #expect(ReplySigner.sign(text, for: offer, at: world.clock.now, with: world.keys.keyring, match: refused) == .notSigned)
        #expect(!refused.isValid)
    }

    /// A signed reply holds a slot, a whole second, 1 to 8,192 bytes of
    /// text, a 32-byte digest and a 64-byte signature, and nothing else.
    @Test func aSignedReplyIsBounded() {
        let digest = [UInt8](repeating: 1, count: 32)
        let signature = Data(count: 64)
        func reply(slot: [UInt8] = ReplyWorld.slot, decided: Date = Date(timeIntervalSince1970: 1), text: [UInt8] = [0x61],
                   digest: [UInt8] = digest, signature: Data = signature) -> SignedReply? {
            SignedReply(slot: slot, decided: decided, text: text, textDigest: digest, signature: signature)
        }
        #expect(reply() != nil && reply(text: [UInt8](repeating: 0x61, count: 8_192)) != nil)
        #expect(reply(text: []) == nil && reply(text: [UInt8](repeating: 0x61, count: 8_193)) == nil)
        #expect(reply(decided: Date(timeIntervalSince1970: 1.5)) == nil && reply(decided: Date(timeIntervalSince1970: -1)) == nil)
        #expect(reply(digest: [1]) == nil && reply(signature: Data(count: 63)) == nil)
        #expect(reply(slot: [UInt8](repeating: 0, count: 16)) == nil)
    }
}
