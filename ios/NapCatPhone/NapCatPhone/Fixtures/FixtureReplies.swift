import CryptoKit
import Foundation
import NapCatWire

/// Which fixture reply board a launch shows (`-NapCatReply`), so a simulator
/// run, a screenshot or a design review can see the reply screen in each of
/// its states (#362). Every state holds one offer, signed by the fixture's
/// own Mac key.
enum FixtureReplyState: String, CaseIterable, Sendable {
    /// An answerable offer, its context shown whole.
    case shown
    /// An answerable offer, its context cut to its end.
    case cut
    /// An answerable offer with no context shown.
    case suppressed
    /// An offer of another wire version: not drawn.
    case otherVersion
    /// An offer that signs a life longer than the cap: not drawn.
    case longLife
    /// An offer whose signature is another key's: not drawn.
    case badSignature
    /// An offer whose label the label rule refuses: not drawn.
    case badLabel
    /// An offer whose context the drawn context's rule refuses: not drawn.
    case badContext
    /// An offer whose end has passed on this phone's clock: drawn as its ended
    /// card.
    case pastExpiry
    /// An answerable offer; once a reply is sent, its status: delivered.
    case delivered
    /// An answerable offer; once a reply is sent, its status: sent, not
    /// confirmed.
    case unconfirmed
    /// An answerable offer; once a reply is sent, its status: not
    /// delivered.
    case notDelivered
    /// An offer the owner answered at the Mac.
    case answeredAtMac
    /// An offer whose life ended first.
    case expired
    /// An offer that replies which did not check ended.
    case refused
    /// An offer the Mac withdrew.
    case withdrawn
    /// An answerable offer whose saves iCloud never confirms.
    case saveUnconfirmed
}

/// The fixture launch's reply board (#362), and the only place in the app
/// one is built: a software key in a memory store, committed, pinning a
/// software Mac key made at launch (`FixtureReplyDesk`), which signs the
/// fixture's offers and statuses as a Mac would. Its source and its writer
/// are fixtures; the biometric gate is the real one (the simulator's Face
/// ID). Nothing leaves the phone, and nothing is kept past the launch.
@MainActor
enum FixtureReplies {
    /// The board for a recognised `-NapCatReply` value; nil without one, and
    /// nil beside a request or a pairing fixture (one fixture at a time).
    static func make(options: LaunchOptions) -> ReplyBoard? {
        guard let state = options.reply, options.request == nil, options.pairing == nil else { return nil }
        return board(state, now: Date(), biometrics: LocalAuthenticationGate())
    }

    /// A board over the fixture `state` at `now`, behind the given gate
    /// (and, for tests, a clock and a log of their own).
    static func board(_ state: FixtureReplyState, now: Date, biometrics: any BiometricGate, clock: @escaping () -> Date = Date.init,
                      log: @escaping (ReplyLog.Code, Int) -> Void = ReplyLog.record) -> ReplyBoard {
        let store = MemorySigningKeyStore()
        let enclave = SoftwareEnclave()
        let macSigner = P256.Signing.PrivateKey()
        var pairing: [UInt8] = []
        if let mac = PinnedMacKey(x963: Array(macSigner.publicKey.x963Representation)), let key = enclave.makeKey(),
           let item = mac.phoneItem(keyBlock: key.keyData), let digest = mac.pairingDigest(phoneKey: key.publicKey) {
            _ = store.write(StoredSigningKey(itemData: Data(item), enrollment: FixtureRequests.enrolledAtPairing), to: .committed)
            pairing = digest
        }
        let keyring = PhoneKeyring(store: store, enclave: enclave, enrollment: FixedEnrollment(hash: FixtureRequests.enrolledAtPairing))
        let desk = FixtureReplyDesk(state: state, signer: macSigner.rawRepresentation, pairing: pairing, now: now)
        return ReplyBoard(mac: MacSignature(keyring: keyring), keyring: keyring, biometrics: biometrics,
                          source: FixtureReplySource(desk: desk), writer: FixtureReplyWriter(desk: desk), clock: clock, log: log)
    }
}

/// The fixture's Mac (#362): a software P-256 key made at launch, in memory,
/// that signs the fixture's offer and statuses over the messages the phone
/// rebuilds, and the replies the board writes, kept in memory as their
/// digests. A status that names a sent reply is signed once one was
/// written. Nothing leaves the phone.
actor FixtureReplyDesk {
    /// The fixture's slot.
    static let slot: [UInt8] = Array(1...16)
    static let label: [UInt8] = Array("notes".utf8)
    static let cutLabel: [UInt8] = Array("web-app".utf8)
    static let refusedLabel: [UInt8] = Array("notes/draft".utf8)
    static let shownContext: [UInt8] = Array("All 12 tests pass.".utf8)
    static let cutContext: [UInt8] = Array("\u{2026}and the build is green.".utf8)
    static let refusedContext: [UInt8] = Array("All tests pass.".utf8) + [0xC0, 0xAF]

    private let state: FixtureReplyState
    private let key: P256.Signing.PrivateKey?
    private let pairing: [UInt8]
    private let now: Int
    /// The digests of the replies written, in order.
    private var written: [[UInt8]] = []

    init(state: FixtureReplyState, signer: Data, pairing: [UInt8], now: Date) {
        self.state = state
        key = try? P256.Signing.PrivateKey(rawRepresentation: signer)
        self.pairing = pairing
        self.now = Int(max(0, now.timeIntervalSince1970.rounded(.down)))
    }

    /// The offer, and its status when there is one.
    func claims() -> ReplyClaims {
        let minted = now - 60
        let life = ReplyWire.offerLifetimeCapSeconds
        let offer: ReplyOfferClaim? = switch state {
        case .cut: signedOffer(label: Self.cutLabel, context: Self.cutContext, contextState: .cut, minted: minted, expires: minted + life)
        case .suppressed: signedOffer(label: Self.label, context: [], contextState: .suppressed, minted: minted, expires: minted + life)
        case .otherVersion:
            signedOffer(wireVersion: ReplyWire.wireVersion + 1, label: Self.label, context: Self.shownContext, contextState: .shown, minted: minted,
                        expires: minted + life)
        case .longLife: signedOffer(label: Self.label, context: Self.shownContext, contextState: .shown, minted: minted, expires: minted + life + 1)
        case .badSignature:
            signedOffer(label: Self.label, context: Self.shownContext, contextState: .shown, minted: minted, expires: minted + life,
                        signer: P256.Signing.PrivateKey())
        case .badLabel:
            signedOffer(label: Self.refusedLabel, context: Self.shownContext, contextState: .shown, minted: minted, expires: minted + life)
        case .badContext:
            signedOffer(label: Self.label, context: Self.refusedContext, contextState: .shown, minted: minted, expires: minted + life)
        case .pastExpiry: signedOffer(label: Self.label, context: Self.shownContext, contextState: .shown, minted: now - 700, expires: now - 100)
        case .shown, .delivered, .unconfirmed, .notDelivered, .answeredAtMac, .expired, .refused, .withdrawn, .saveUnconfirmed:
            signedOffer(label: Self.label, context: Self.shownContext, contextState: .shown, minted: minted, expires: minted + life)
        }
        let status: ReplyStatusClaim? = switch state {
        case .delivered: written.last.flatMap { signedStatus(.delivered, reply: $0) }
        case .unconfirmed: written.last.flatMap { signedStatus(.unconfirmed, reply: $0) }
        case .notDelivered: written.last.flatMap { signedStatus(.notDelivered, reply: $0) }
        case .answeredAtMac: signedStatus(.answeredAtMac, reply: [])
        case .expired: signedStatus(.expired, reply: [])
        case .refused: signedStatus(.refused, reply: [])
        case .withdrawn: signedStatus(.withdrawn, reply: [])
        case .shown, .cut, .suppressed, .otherVersion, .longLife, .badSignature, .badLabel, .badContext, .pastExpiry, .saveUnconfirmed: nil
        }
        return ReplyClaims(offers: offer.map { [$0] } ?? [], statuses: status.map { [$0] } ?? [])
    }

    /// A reply is written: its digest is kept, and iCloud's answer is the
    /// fixture's.
    func write(_ reply: SignedReply) -> ReplyWriteOutcome {
        written.append(reply.textDigest)
        return state == .saveUnconfirmed ? .unconfirmed : .saved
    }

    /// The offer, signed by `signer` (the fixture's Mac key unless another
    /// is given) over the message the phone rebuilds from it; unsigned (64
    /// zero bytes) when the wire's builders refuse its fields.
    private func signedOffer(wireVersion: Int = ReplyWire.wireVersion, label: [UInt8], context: [UInt8],
                             contextState: ReplyWire.ContextState, minted: Int, expires: Int,
                             signer: P256.Signing.PrivateKey? = nil) -> ReplyOfferClaim? {
        let blank = Data(count: ApprovalSigning.signatureByteCount)
        guard let draft = ReplyOfferClaim(wireVersion: wireVersion, slot: Self.slot, kind: .idle, minted: minted, expires: expires,
                                          pairing: pairing, label: label, context: context, contextState: contextState, signature: blank)
        else { return nil }
        guard let message = draft.rebuilt?.message, let signature = try? (signer ?? key)?.signature(for: message).rawRepresentation else {
            return draft
        }
        return ReplyOfferClaim(wireVersion: wireVersion, slot: Self.slot, kind: .idle, minted: minted, expires: expires, pairing: pairing,
                               label: label, context: context, contextState: contextState, signature: signature)
    }

    /// The offer's status, signed by the fixture's Mac key over the message
    /// the phone rebuilds from it.
    private func signedStatus(_ code: ReplyWire.StatusCode, reply: [UInt8]) -> ReplyStatusClaim? {
        let blank = Data(count: ApprovalSigning.signatureByteCount)
        guard let draft = ReplyStatusClaim(wireVersion: ReplyWire.wireVersion, slot: Self.slot, time: now, pairing: pairing, code: code,
                                           reply: reply, signature: blank),
              let message = draft.rebuilt, let signature = try? key?.signature(for: message).rawRepresentation else { return nil }
        return ReplyStatusClaim(wireVersion: ReplyWire.wireVersion, slot: Self.slot, time: now, pairing: pairing, code: code, reply: reply,
                                signature: signature)
    }
}

/// The fixture `ReplySource`: the fixture Mac's claims, in memory.
struct FixtureReplySource: ReplySource {
    let desk: FixtureReplyDesk

    func read() async -> ReplyClaims? {
        await desk.claims()
    }
}

/// The fixture `ReplyWriter`: hands each reply to the fixture Mac, in
/// memory. Touches neither iCloud nor anything else.
struct FixtureReplyWriter: ReplyWriter {
    let desk: FixtureReplyDesk

    func write(_ reply: SignedReply) async -> ReplyWriteOutcome {
        await desk.write(reply)
    }
}
