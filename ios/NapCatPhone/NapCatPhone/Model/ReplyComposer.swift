import Foundation
import NapCatWire
import Observation
import os

/// A reply as the owner types it (#362). Design: design/remote-approvals.md,
/// "Replies on the iPhone".
///
/// One bytes value, the draft's exact UTF-8, feeds everything: the wire's
/// reply rule (`ReplyTextPolicy.replyRefusal`, here and nowhere else in the
/// app), the preview, the SHA-256 the signer takes and the record's `text`.
/// Nothing is trimmed, filtered or repaired, and sending is off while the
/// rule refuses. Once a send may have landed (iCloud did not confirm it, or
/// a reply for the offer is saved already) the draft is frozen: only the
/// same bytes can be sent again. It describes, prints and reflects as its
/// type's name alone.
struct ReplyComposer: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// What the screen says about the draft, in closed words.
    enum Verdict: Equatable, Sendable, CaseIterable {
        /// The rule accepts it.
        case ready
        /// Nothing, or nothing but spaces and line breaks.
        case empty
        /// More bytes, characters or lines than a reply holds.
        case tooLong
        /// A character a reply may not hold.
        case refusedCharacter
        /// It opens with `/`, `!`, `#` or `&`.
        case leadingSymbol
        /// Not text (bytes a draft typed here never holds).
        case notText
    }

    /// The draft's exact bytes.
    private(set) var bytes: [UInt8] = []
    /// Whether a send of these bytes may have landed: they can no longer
    /// change.
    private(set) var isFrozen = false

    /// The draft as the field and the preview draw it: `bytes`, decoded.
    var text: String { String(decoding: bytes, as: UTF8.self) }

    /// The wire's verdict on exactly `bytes`.
    var verdict: Verdict {
        switch ReplyTextPolicy.replyRefusal(bytes) {
        case nil: .ready
        case .empty?: .empty
        case .tooManyBytes?, .tooManyScalars?, .tooManyLines?: .tooLong
        case .refusedScalar?: .refusedCharacter
        case .leading?: .leadingSymbol
        case .notUTF8?: .notText
        }
    }

    /// Whether these bytes may be sent: the rule accepts them.
    var canSend: Bool { verdict == .ready }

    /// The draft becomes `text`'s UTF-8, as typed; nothing once frozen.
    mutating func edit(_ text: String) {
        guard !isFrozen else { return }
        bytes = Array(text.utf8)
    }

    /// A send of these bytes may have landed.
    mutating func freeze() {
        isFrozen = true
    }

    var description: String { "ReplyComposer(redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// What the Mac offers, as claims: its offers and its statuses.
struct ReplyClaims: Equatable, Sendable {
    let offers: [ReplyOfferClaim]
    let statuses: [ReplyStatusClaim]
}

/// THE seam the board reads claims through, once per call. A fixture
/// launch's is `FixtureReplySource`; nothing live reads replies in this
/// build.
protocol ReplySource: Sendable {
    /// Every offer and status the Mac offers now; nil when the read failed.
    func read() async -> ReplyClaims?
}

/// Where this phone's reply to one offer stands.
enum ReplyWrite: Equatable, Sendable {
    case none
    /// Waiting for the biometric match.
    case confirming
    case sending
    /// iCloud saved it.
    case sent
    /// The match was not given: nothing was sent.
    case notConfirmed
    /// The paired key did not sign it: nothing was sent.
    case unsigned
    /// Nothing was saved.
    case unsent
    /// iCloud did not confirm it, or a reply for the offer is saved
    /// already: it may have landed, and only the same bytes can be sent
    /// again.
    case mayHaveLanded
}

/// What became of an offer, as a verified status tells it, in closed words.
enum ReplyStatusWord: Equatable, Sendable, CaseIterable {
    case delivered
    case sentNotConfirmed
    case notDelivered
    case answeredAtMac
    case expired
    case refused
    case withdrawn
    /// The status names a reply this phone did not send: the offer ended,
    /// and nothing more is said.
    case ended

    /// The word for `status`, given the digest of what this phone sent for
    /// its slot (`sent`, kept in memory only). A status that carries a reply
    /// digest other than the one sent is `ended`, never Delivered or Sent;
    /// `delivered` needs the digest sent.
    static func word(for status: VerifiedStatus, sent: [UInt8]?) -> ReplyStatusWord {
        if !status.reply.isEmpty && status.reply != sent { return .ended }
        switch status.code {
        case .delivered: return .delivered
        case .unconfirmed: return .sentNotConfirmed
        case .notDelivered: return .notDelivered
        case .answeredAtMac: return .answeredAtMac
        case .expired: return .expired
        case .refused: return .refused
        case .withdrawn: return .withdrawn
        }
    }
}

/// What the screen draws for one offer at a moment, from the board's
/// verified values alone. It describes, prints and reflects as its type's
/// name alone.
struct ReplyCard: Equatable, Identifiable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The offer's record name: the slot in hex.
    let id: String
    let slot: [UInt8]
    /// The offer, while it is drawn: verified now, and this phone's clock
    /// before its `expires`.
    let offer: VerifiedOffer?
    /// The draft, while a reply can be typed or sent again.
    let composer: ReplyComposer?
    /// Whether Send is on: the offer answerable now and the rule accepting
    /// the draft.
    let canSend: Bool
    /// Where this phone's reply stands; `.none` once a verified status
    /// says what became of the offer (the status word alone is shown).
    let write: ReplyWrite
    /// What became of the offer, from a verified status.
    let status: ReplyStatusWord?

    var description: String { "ReplyCard(redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// The reply path's log (#362): one fixed line, a closed code and a count,
/// nothing else. No text, context, label, digest, signature or key byte
/// reaches it.
enum ReplyLog {
    enum Code: String, CaseIterable, Sendable {
        case offersHeld = "reply.offers.held"
        case offerWireVersion = "reply.offer.refused.wireVersion"
        case offerLifetime = "reply.offer.refused.lifetime"
        case offerUnverified = "reply.offer.refused.unverified"
        case offerLabel = "reply.offer.refused.label"
        case offerContext = "reply.offer.refused.shownContext"
        case offerExpired = "reply.offer.expired"
        case statusRefused = "reply.status.refused"
        case readFailed = "reply.read.failed"
        case dropped = "reply.verified.dropped"
        case notConfirmed = "reply.send.notConfirmed"
        case stale = "reply.send.stale"
        case unsigned = "reply.send.unsigned"
        case saved = "reply.send.saved"
        case taken = "reply.send.taken"
        case failed = "reply.send.failed"
        case unconfirmed = "reply.send.unconfirmed"

        /// The code for an offer the check did not draw.
        static func refused(_ refusal: ReplyOfferCheck.Refusal) -> Code {
            switch refusal {
            case .wireVersion: .offerWireVersion
            case .lifetime: .offerLifetime
            case .unverified: .offerUnverified
            case .label: .offerLabel
            case .shownContext: .offerContext
            }
        }

        /// The code for a write's outcome.
        static func written(_ outcome: ReplyWriteOutcome) -> Code {
            switch outcome {
            case .saved: .saved
            case .taken: .taken
            case .failed: .failed
            case .unconfirmed: .unconfirmed
            }
        }
    }

    private static let logger = Logger(subsystem: "com.muratalkan.napcat.phone", category: "replies")

    /// The one line.
    static func record(_ code: Code, _ count: Int) {
        logger.notice("\(code.rawValue, privacy: .public) \(count, privacy: .public)")
    }
}

/// The reply board (#362): the offers this phone holds, each with its draft,
/// its write and its status. Built at one site, the fixture launch's
/// (`FixtureReplies.make`), over a software keyring: nothing live builds
/// one (lint-locked).
///
/// - Everything drawn or signed is read from a `VerifiedOffer` or a
///   `VerifiedStatus`. The checks run when claims arrive (`refresh`: at
///   launch, each time the app becomes active, on a pull) and right before a
///   signature; each run replaces what was held, nil included. Verified
///   values are dropped when the app enters the background; none is
///   stored, coded or kept across a relaunch. No timer, no retry. No view
///   runs a check.
/// - An offer is drawn and answered only while this phone's clock is before
///   its `expires`, and answered only until a verified status for it
///   arrives. A status for a slot with no verified offer shows nothing.
/// - One send: one biometric match, asked for once; then the check again,
///   the window, the offer asked about, the draft unchanged and accepted;
///   one signature (`ReplySigner`); one create-only write. The match is
///   spent on every path.
/// - Saved: sent. Not confirmed, or the name taken: the draft is frozen,
///   and only the same bytes can be sent again, with a new match and a new
///   signature. Failed: nothing was saved.
/// - The digest of what was sent is kept in memory only: "Delivered" needs
///   a verified `delivered` status carrying it.
///
/// It describes, prints and reflects as its type's name alone.
@MainActor
@Observable
final class ReplyBoard: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// One offer as this phone holds it. It describes, prints and reflects
    /// as its type's name alone.
    struct Held: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        /// The offer as received: a claim. A slot's claim is never replaced.
        let claim: ReplyOfferClaim
        /// The check's result; nil means not verified now.
        var offer: VerifiedOffer?
        /// Its status as received: a claim, the first one kept.
        var statusClaim: ReplyStatusClaim?
        /// The status check's result; nil means not verified now.
        var status: VerifiedStatus?
        var composer = ReplyComposer()
        var write = ReplyWrite.none
        /// The digest of the reply this phone sent for the slot.
        var sent: [UInt8]?

        var description: String { "Held(redacted)" }
        var debugDescription: String { description }
        var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
    }

    /// What the biometric prompt says a send is for (Touch ID shows it).
    /// Fixed words: nothing of the offer or the reply reaches the prompt.
    nonisolated static let reason = "Confirm it's you to send this reply to your Mac."

    private(set) var held: [[UInt8]: Held] = [:]
    /// Whether a send can be confirmed here, as last read.
    private(set) var biometry: BiometricAvailability
    @ObservationIgnored private let mac: MacSignature
    @ObservationIgnored private let keyring: PhoneKeyring
    @ObservationIgnored private let biometrics: any BiometricGate
    @ObservationIgnored private let source: any ReplySource
    @ObservationIgnored private let writer: any ReplyWriter
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let log: (ReplyLog.Code, Int) -> Void

    /// `clock` is this phone's wall clock and `log` the log line (test seams).
    init(mac: MacSignature, keyring: PhoneKeyring, biometrics: any BiometricGate, source: any ReplySource, writer: any ReplyWriter,
         clock: @escaping () -> Date = Date.init, log: @escaping (ReplyLog.Code, Int) -> Void = ReplyLog.record) {
        self.mac = mac
        self.keyring = keyring
        self.biometrics = biometrics
        self.source = source
        self.writer = writer
        self.clock = clock
        self.log = log
        self.biometry = biometrics.availability()
    }

    // MARK: Claims and checks

    /// One read of the source: what it offers is received, and every claim
    /// held is checked again. A failed read changes no claim, and still
    /// checks every one held.
    func refresh() async {
        let current = biometrics.availability()
        if current != biometry { biometry = current }
        guard let claims = await source.read() else {
            log(.readFailed, 1)
            checkAll()
            return
        }
        receive(claims)
    }

    /// Claims arrive: a new slot's offer is held, a held slot's first status
    /// is kept, and every claim held is checked.
    func receive(_ claims: ReplyClaims) {
        for claim in claims.offers where held[claim.slot] == nil {
            held[claim.slot] = Held(claim: claim)
        }
        for claim in claims.statuses where held[claim.slot] != nil && held[claim.slot]?.statusClaim == nil {
            held[claim.slot]?.statusClaim = claim
        }
        checkAll()
    }

    /// The app entered the background: every verified value is dropped.
    func enteredBackground() {
        for slot in held.keys {
            held[slot]?.offer = nil
            held[slot]?.status = nil
        }
        log(.dropped, held.count)
    }

    private func checkAll() {
        for slot in held.keys.sorted(by: { $0.lexicographicallyPrecedes($1) }) { runChecks(slot) }
        log(.offersHeld, held.values.filter { $0.offer != nil }.count)
    }

    /// The checks for one slot, run now; what they find replaces what was
    /// held, nil included. A status is checked only while its offer is
    /// verified: a slot with no verified offer holds no verified status.
    private func runChecks(_ slot: [UInt8]) {
        guard let entry = held[slot] else { return }
        let offer: VerifiedOffer?
        switch ReplyOfferCheck.drawable(entry.claim, with: mac) {
        case .success(let drawn):
            offer = drawn
            if clock() >= drawn.expiresAt { log(.offerExpired, 1) }
        case .failure(let refusal):
            offer = nil
            log(ReplyLog.Code.refused(refusal), 1)
        }
        held[slot]?.offer = offer
        guard offer != nil, let claim = entry.statusClaim else {
            held[slot]?.status = nil
            return
        }
        let status = ReplyStatusCheck.verify(claim, with: mac)
        held[slot]?.status = status
        if status == nil { log(.statusRefused, 1) }
    }

    // MARK: What the screen draws

    /// The offer `slot` can take a reply to now: verified now, the phone's
    /// clock before its `expires`, no verified status for it, no send under
    /// way or done.
    private func answerable(_ slot: [UInt8], at now: Date) -> VerifiedOffer? {
        guard let entry = held[slot], let offer = entry.offer, now < offer.expiresAt, entry.status == nil,
              ![.confirming, .sending, .sent].contains(entry.write) else { return nil }
        return offer
    }

    /// Each slot with a verified offer that is drawn now or has a verified
    /// status, newest first. A slot with a verified status shows its word
    /// alone: no draft, and no line of this phone's own write (a status
    /// naming another reply reads as ended, never as sent).
    func cards(at now: Date) -> [ReplyCard] {
        held.values.compactMap { entry -> ReplyCard? in
            guard let offer = entry.offer, let id = ReplyWire.name(of: .offer(slot: offer.slot)) else { return nil }
            let drawn: VerifiedOffer? = now < offer.expiresAt ? offer : nil
            let status: ReplyStatusWord? = entry.status.map { ReplyStatusWord.word(for: $0, sent: entry.sent) }
            guard drawn != nil || status != nil else { return nil }
            let answerable: Bool = answerable(offer.slot, at: now) != nil
            return ReplyCard(id: id, slot: offer.slot, offer: drawn, composer: answerable ? entry.composer : nil,
                             canSend: answerable && entry.composer.canSend, write: status == nil ? entry.write : .none, status: status)
        }
        .sorted { ($0.offer?.minted ?? 0, $0.id) > ($1.offer?.minted ?? 0, $1.id) }
    }

    /// The next moment after `now` at which a drawn offer ends; nil when
    /// none will.
    func nextClose(after now: Date) -> Date? {
        held.values.compactMap(\.offer?.expiresAt).filter { $0 > now }.min()
    }

    /// When each verified offer ends, in order: the screen's clock follows
    /// them afresh whenever they change.
    var expiries: [Date] {
        held.values.compactMap(\.offer?.expiresAt).sorted()
    }

    // MARK: Typing and sending

    /// The owner typed: `slot`'s draft becomes `text`, unless it is frozen.
    func edit(_ slot: [UInt8], text: String) {
        held[slot]?.composer.edit(text)
    }

    /// Send: only while the offer is answerable and the rule accepts the
    /// draft, and only after a biometric match asked for now.
    func send(_ slot: [UInt8]) async {
        guard let asked = answerable(slot, at: clock()), let draft = held[slot]?.composer, draft.canSend else { return }
        held[slot]?.write = .confirming
        guard case .confirmed(let match) = await biometrics.confirm(reason: Self.reason) else {
            held[slot]?.write = .notConfirmed
            log(.notConfirmed, 1)
            return
        }
        await deliver(slot, asked: asked, draft: draft.bytes, match: match)
    }

    /// Checks again, signs once and writes once, if the offer is still
    /// verified (checked now), still the one asked about, still before its
    /// `expires` with no status, still waiting for this match, and the
    /// draft is still the bytes asked about and accepted. The match ends
    /// here, whatever happens.
    private func deliver(_ slot: [UInt8], asked: VerifiedOffer, draft: [UInt8], match: any BiometricMatch) async {
        defer { match.invalidate() }
        runChecks(slot)
        guard let entry = held[slot], let offer = entry.offer, offer == asked, clock() < offer.expiresAt, entry.status == nil,
              entry.write == .confirming, entry.composer.bytes == draft, entry.composer.canSend else {
            held[slot]?.write = .none
            log(.stale, 1)
            return
        }
        let signing = ReplySigner.sign(draft, for: offer, at: clock(), with: keyring, match: match)
        guard case .signed(let reply) = signing else {
            held[slot]?.write = signing == .notSigned ? .unsigned : .none
            log(.unsigned, 1)
            return
        }
        held[slot]?.write = .sending
        let outcome = await writer.write(reply)
        log(ReplyLog.Code.written(outcome), 1)
        switch outcome {
        case .saved:
            held[slot]?.write = .sent
            held[slot]?.sent = reply.textDigest
        case .taken, .unconfirmed:
            held[slot]?.write = .mayHaveLanded
            held[slot]?.sent = reply.textDigest
            held[slot]?.composer.freeze()
        case .failed:
            held[slot]?.write = .unsent
        }
    }

    nonisolated var description: String { "ReplyBoard(redacted)" }
    nonisolated var debugDescription: String { description }
    nonisolated var customMirror: Mirror { Mirror(self, children: [], displayStyle: .class) }
}
