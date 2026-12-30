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
/// launch's is `FixtureReplySource`; the live board's, `LiveReplySource`
/// (#368).
protocol ReplySource: Sendable {
    /// Every offer and status the Mac offers now; nil when the read failed.
    func read() async -> ReplyClaims?
}

/// The offer push subscription, as the live board makes sure of it and
/// removes it (#368): `LiveReplySource`. A fixture board has none.
protocol ReplyPushes: Sendable {
    /// Looked up first and created only when missing; whether it exists now.
    func ensureSubscription() async -> Bool
    /// Whether it is gone (one that was not there is gone).
    func removeSubscription() async -> Bool
}

/// Where this phone's reply to one offer stands.
enum ReplyWrite: Equatable, Sendable, CaseIterable {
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
/// verified values alone: the offer itself before its end, and what an ended
/// card keeps of it from its end on. It describes, prints and reflects as
/// its type's name alone.
struct ReplyCard: Equatable, Identifiable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Which of its two kinds a card is, by this phone's clock.
    enum Kind: Equatable {
        /// Before the offer's `expires`: the offer, verified now.
        case open(VerifiedOffer)
        /// From its `expires` on.
        case ended(Ended)
    }

    /// What a card keeps of an offer that has ended: its label and when it
    /// was minted, read from the verified offer and from nothing else, with
    /// no place for its message. It describes, prints and reflects as its
    /// type's name alone.
    struct Ended: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
        let label: [UInt8]
        let minted: Int

        init(_ offer: VerifiedOffer) {
            label = offer.label
            minted = offer.minted
        }

        /// When the Mac minted the offer.
        var mintedAt: Date { Date(timeIntervalSince1970: TimeInterval(minted)) }

        /// The label as drawn: its bytes are the verified offer's.
        var labelText: String { String(decoding: label, as: UTF8.self) }

        var description: String { "Ended(redacted)" }
        var debugDescription: String { description }
        var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
    }

    /// The offer's record name: the slot in hex.
    let id: String
    let slot: [UInt8]
    /// The offer while it is open, or what is kept of it once it has ended.
    let kind: Kind
    /// The draft, while a reply can be typed or sent again.
    let composer: ReplyComposer?
    /// Whether Send is on: the offer answerable now and the rule accepting
    /// the draft.
    let canSend: Bool
    /// Where this phone's reply stands; `.none` once a verified status
    /// says what became of the offer (that status's word stands in its place).
    let write: ReplyWrite
    /// What became of the offer, from a verified status and from nothing else;
    /// nil while none is held, on a card of an ended offer too (#452).
    let status: ReplyStatusWord?
    /// Whether a draft was left unsent (#452): the card can take no reply any
    /// more, a draft was typed, no send is under way, and neither this phone nor
    /// a verified status knows of a reply sent for the offer. Set where the
    /// board builds the card (`ReplyBoard.leftUnsent`) and nowhere else.
    private(set) var draftUnsent = false

    /// When the offer was minted: what the cards are ordered by.
    var minted: Int {
        switch kind {
        case .open(let offer): offer.minted
        case .ended(let ended): ended.minted
        }
    }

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
        case readNotTaken = "reply.read.notTaken"
        case notHeld = "reply.claim.notHeld"
        case pruned = "reply.held.pruned"
        case dropped = "reply.verified.dropped"
        case notConfirmed = "reply.send.notConfirmed"
        case spent = "reply.send.spentAfterBackground"
        case stale = "reply.send.stale"
        case unsigned = "reply.send.unsigned"
        case signed = "reply.send.signed"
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
/// its write and its status. Built at two sites (lint-locked): the fixture
/// launch's (`FixtureReplies.make`), over a software keyring, and since
/// #368 the one live site (`RequestInbox.liveReplies`), over the live
/// inbox's own keyring and live approvals database.
///
/// - Everything drawn or signed is read from a `VerifiedOffer` or a
///   `VerifiedStatus`. The checks run when claims arrive (`refresh`: at
///   launch, each time the app becomes active, on a pull, on an offer push,
///   after a pairing is committed or removed in the app) and right before a
///   signature; each run replaces what was held, nil included. One refresh
///   runs at a time and one more may wait, never more. Verified values are
///   dropped when the app enters the background; none is stored, coded or
///   kept across a relaunch. No timer, no retry. No view runs a check.
/// - The board counts the app's backgrounds (#445). A read that began before
///   the count moved and ends after it is not taken, a failed one included;
///   and a biometric match that arrives after it moved signs nothing: no
///   claim is checked, no key is read, and the draft stays.
/// - What is held is bounded (#368): a claim that does not verify as it
///   arrives is counted, in one log line, and not held, so it never blocks a
///   later record of its name; a held claim is never replaced. At most
///   `capacity` entries are held, those that ended longest ago going first,
///   and an entry goes once its offer's `expires` plus `keptPastExpiry` has
///   passed on this phone's clock.
/// - The live board reads only while the owner's Replies switch takes
///   effect (`RepliesSwitch`, handed in by `sync`): on, the offer push
///   subscription is made sure of, then one read is received; off, nothing
///   is read, the board is emptied, and a subscription this launch may have
///   left is removed. A fixture board has no switch.
/// - An offer's message is drawn, and the offer answered, only while this
///   phone's clock is before its `expires`, and it is answered only until a
///   verified status for it arrives. From its `expires` on, until
///   `keptPastExpiry` later, its card stays as an ended one (#452): the
///   offer's label and mint time, with a verified status's word, or, while
///   there is none, with how this phone's own reply stands. A card that can
///   take no reply any more says whether a draft was left unsent. A status
///   for a slot with no verified offer shows nothing.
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
        /// The offer as received: a claim that verified as it arrived. A
        /// slot's claim is never replaced.
        let claim: ReplyOfferClaim
        /// The check's result; nil means not verified now.
        var offer: VerifiedOffer?
        /// Its status as received: a claim that verified as it arrived, the
        /// first one kept.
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
    /// The most entries held at once (#368).
    nonisolated static let capacity = 24
    /// How long an entry is kept past its offer's `expires`, on this phone's
    /// clock: ten minutes (#368).
    nonisolated static let keptPastExpiry: TimeInterval = 600
    /// The last minute in which a reply to an offer can be sent (#446).
    nonisolated static let lastMinute: TimeInterval = 60

    private(set) var held: [[UInt8]: Held] = [:]
    /// Whether a send can be confirmed here, as last read.
    private(set) var biometry: BiometricAvailability
    /// Whether the main screen opens the replies next, once: an offer push
    /// the owner tapped (`opened()` clears it).
    private(set) var opening = false
    /// Whether a sheet is up on the main screen (`sheetIs(up:)`): an offer
    /// push tapped meanwhile opens nothing, then or later (#422).
    @ObservationIgnored private var sheetIsUp = false
    @ObservationIgnored private let mac: MacSignature
    @ObservationIgnored private let keyring: PhoneKeyring
    @ObservationIgnored private let biometrics: any BiometricGate
    @ObservationIgnored private let source: any ReplySource
    @ObservationIgnored private let writer: any ReplyWriter
    /// The offer push subscription: the live board's. nil for a fixture
    /// board, which has no switch and reads at every refresh.
    @ObservationIgnored private let pushes: (any ReplyPushes)?
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let log: (ReplyLog.Code, Int) -> Void
    /// The owner's Replies switch as last handed in (`sync`); nil until the
    /// root first hands it in, at launch. Until then a live board reads
    /// nothing and clears nothing (a cold launch from an offer push).
    @ObservationIgnored private var switchedOn: Bool?
    /// Whether the offer subscription is known to exist (made or found).
    @ObservationIgnored private var subscribed = false
    /// Whether this launch may have left an offer subscription on the
    /// server: set as the switch takes effect, cleared once it is removed.
    @ObservationIgnored private var mayHoldSubscription = false
    /// How often the app has entered the background (`enteredBackground`).
    @ObservationIgnored private var backgrounds = 0
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var refreshAgain = false

    /// `clock` is this phone's wall clock and `log` the log line (test seams).
    init(mac: MacSignature, keyring: PhoneKeyring, biometrics: any BiometricGate, source: any ReplySource, writer: any ReplyWriter,
         pushes: (any ReplyPushes)? = nil, clock: @escaping () -> Date = Date.init,
         log: @escaping (ReplyLog.Code, Int) -> Void = ReplyLog.record) {
        self.mac = mac
        self.keyring = keyring
        self.biometrics = biometrics
        self.source = source
        self.writer = writer
        self.pushes = pushes
        self.clock = clock
        self.log = log
        self.biometry = biometrics.availability()
    }

    // MARK: Claims and checks

    /// The owner's Replies switch, as the root hands it in (the live board:
    /// at launch, on every return to the foreground, on a pull, whenever it
    /// changes, and as Settings closes), then a refresh.
    func sync(switchedOn stored: Bool) async {
        switchedOn = stored
        await refresh()
    }

    /// One pass over the source, at most one running and one waiting: a call
    /// made while one runs makes the running one go round once more, and
    /// nothing else. What the source offers is received, and every claim held
    /// is checked again. A failed read changes no claim, and still checks
    /// every one held. The live board reads only while the switch takes
    /// effect, and drops a read that lands after it stopped taking effect.
    func refresh() async {
        if refreshing {
            refreshAgain = true
            return
        }
        refreshing = true
        repeat {
            refreshAgain = false
            await refreshOnce()
        } while refreshAgain
        refreshing = false
    }

    private func refreshOnce() async {
        let current = biometrics.availability()
        if current != biometry { biometry = current }
        guard let pushes else {
            await readAndReceive()
            return
        }
        guard switchedOn != nil else { return }
        guard readsNow else {
            await switchOff(pushes)
            return
        }
        mayHoldSubscription = true
        if !subscribed { subscribed = await pushes.ensureSubscription() }
        guard readsNow else {
            await switchOff(pushes)
            return
        }
        await readAndReceive()
    }

    /// One read, received; dropped if the switch stopped taking effect while
    /// it was out (the next round empties the board). First of all, a read
    /// that ends once the app has entered the background since it began is
    /// not taken, whatever it came to (#445): nothing is received or checked,
    /// and no read follows it by itself.
    private func readAndReceive() async {
        let count = backgrounds
        let claims = await source.read()
        guard backgrounds == count else {
            log(.readNotTaken, 1)
            return
        }
        guard readsNow else {
            refreshAgain = true
            return
        }
        guard let claims else {
            log(.readFailed, 1)
            checkAll()
            return
        }
        receive(claims)
    }

    /// Whether this board reads now: a fixture board always; the live one
    /// only while the switch as last handed in takes effect on this phone's
    /// pairing as it stands now.
    private var readsNow: Bool {
        pushes == nil || RepliesSwitch.effective(stored: switchedOn == true, keyHealth: keyring.health())
    }

    /// The switch does not take effect: nothing is read, the board is
    /// emptied, and a subscription this launch may have left is removed
    /// (until that is done, each refresh tries again).
    private func switchOff(_ pushes: any ReplyPushes) async {
        if !held.isEmpty { held.removeAll() }
        guard mayHoldSubscription else { return }
        if await pushes.removeSubscription() {
            mayHoldSubscription = false
            subscribed = false
        }
    }

    /// Claims arrive: a new slot's offer is held only if it verifies now, and
    /// a held slot's first status only if it verifies now; a claim that does
    /// not is counted, in one log line, and not held, so it never blocks a
    /// later record of its name. A held claim is never replaced. Then every
    /// claim held is checked.
    func receive(_ claims: ReplyClaims) {
        var notHeld = 0
        for claim in claims.offers where held[claim.slot] == nil {
            guard case .success = ReplyOfferCheck.drawable(claim, with: mac) else {
                notHeld += 1
                continue
            }
            held[claim.slot] = Held(claim: claim)
        }
        for claim in claims.statuses where held[claim.slot] != nil && held[claim.slot]?.statusClaim == nil {
            guard ReplyStatusCheck.verify(claim, with: mac) != nil else {
                notHeld += 1
                continue
            }
            held[claim.slot]?.statusClaim = claim
        }
        if notHeld > 0 { log(.notHeld, notHeld) }
        checkAll()
    }

    /// An offer push the owner tapped: the main screen opens the replies.
    /// With a sheet up the tap is over: nothing opens, now or later (#422).
    func open() {
        guard !sheetIsUp else { return }
        opening = true
    }

    /// The main screen opened the replies.
    func opened() {
        if opening { opening = false }
    }

    /// The main screen says whether a sheet is up (#422). Any sheet that
    /// opens ends the wait of a push tapped before it.
    func sheetIs(up isUp: Bool) {
        sheetIsUp = isUp
        if isUp { opened() }
    }

    /// The app entered the background: counted (#445), and every verified
    /// value is dropped.
    func enteredBackground() {
        backgrounds += 1
        for slot in held.keys {
            held[slot]?.offer = nil
            held[slot]?.status = nil
        }
        log(.dropped, held.count)
    }

    private func checkAll() {
        prune()
        for slot in held.keys.sorted(by: { $0.lexicographicallyPrecedes($1) }) { runChecks(slot) }
        log(.offersHeld, held.values.filter { $0.offer != nil }.count)
    }

    /// The bounds: an entry goes once its offer's `expires` plus
    /// `keptPastExpiry` has passed on this phone's clock; past `capacity`,
    /// the entries that ended longest ago go first. An entry ends at its
    /// status's time or its offer's `expires`, whichever is earlier.
    private func prune() {
        let now = clock()
        let before = held.count
        for (slot, entry) in held where now >= Date(timeIntervalSince1970: TimeInterval(entry.claim.expires)).addingTimeInterval(Self.keptPastExpiry) {
            held[slot] = nil
        }
        if held.count > Self.capacity {
            let byEnd = held.values.sorted { first, second in
                let ends = (Self.end(of: first), Self.end(of: second))
                return ends.0 != ends.1 ? ends.0 < ends.1 : first.claim.slot.lexicographicallyPrecedes(second.claim.slot)
            }
            for entry in byEnd.prefix(held.count - Self.capacity) { held[entry.claim.slot] = nil }
        }
        if held.count < before { log(.pruned, before - held.count) }
    }

    /// When an entry ended, on the Mac's clock: its status's time or its
    /// offer's `expires`, whichever is earlier.
    private static func end(of entry: Held) -> Int {
        min(entry.claim.expires, entry.statusClaim?.time ?? entry.claim.expires)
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

    /// A card for each slot with a verified offer, newest first: the offer
    /// itself before its `expires`; from then on, with a verified status or
    /// without one and until `leaves`, what an ended card keeps of it (#452). A
    /// slot with a verified status shows its word: no draft, and no line of this
    /// phone's own write (a status naming another reply reads as ended, never
    /// as sent). Each card says whether its draft was left unsent.
    func cards(at now: Date) -> [ReplyCard] {
        held.values.compactMap { entry -> ReplyCard? in
            guard let offer = entry.offer, now < Self.leaves(offer), let id = ReplyWire.name(of: .offer(slot: offer.slot)) else { return nil }
            let isOpen: Bool = now < offer.expiresAt
            let status: ReplyStatusWord? = entry.status.map { ReplyStatusWord.word(for: $0, sent: entry.sent) }
            let answerable: Bool = answerable(offer.slot, at: now) != nil
            return ReplyCard(id: id, slot: offer.slot, kind: isOpen ? .open(offer) : .ended(ReplyCard.Ended(offer)),
                             composer: answerable ? entry.composer : nil, canSend: answerable && entry.composer.canSend,
                             write: status == nil ? entry.write : .none, status: status,
                             draftUnsent: Self.leftUnsent(entry, isOpen: isOpen))
        }
        .sorted { ($0.minted, $0.id) > ($1.minted, $1.id) }
    }

    /// Whether `entry`'s draft was left unsent (#452). All five hold: a verified
    /// status is held or the offer is past its end, so no reply can go out any
    /// more; a draft was typed; no digest of a sent reply is held; no send is
    /// under way; and no verified status held names a reply. What was sent is
    /// read from the digest, never from the write.
    private static func leftUnsent(_ entry: Held, isOpen: Bool) -> Bool {
        let isOver: Bool = !isOpen || entry.status != nil
        guard isOver, !entry.composer.bytes.isEmpty, entry.sent == nil else { return false }
        return ![.confirming, .sending].contains(entry.write) && entry.status?.reply.isEmpty != false
    }

    /// The moment from which no card of `offer`'s slot is drawn:
    /// `keptPastExpiry` past its `expires`, on this phone's clock.
    private static func leaves(_ offer: VerifiedOffer) -> Date {
        offer.expiresAt.addingTimeInterval(keptPastExpiry)
    }

    /// The next moment after `now` at which a verified offer's last minute
    /// begins (#446), the offer ends or its card leaves, with a status or
    /// without one: a status may come after the end. nil when none will.
    func nextClose(after now: Date) -> Date? {
        held.values.compactMap(\.offer).flatMap { [$0.expiresAt.addingTimeInterval(-Self.lastMinute), $0.expiresAt, Self.leaves($0)] }
            .filter { $0 > now }.min()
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
    /// draft, and only after a biometric match asked for now. The count of
    /// the app's backgrounds is read before the match is asked for (`count`).
    func send(_ slot: [UInt8]) async {
        guard let asked = answerable(slot, at: clock()), let draft = held[slot]?.composer, draft.canSend else { return }
        let count = backgrounds
        held[slot]?.write = .confirming
        guard case .confirmed(let match) = await biometrics.confirm(reason: Self.reason) else {
            held[slot]?.write = .notConfirmed
            log(.notConfirmed, 1)
            return
        }
        await deliver(slot, asked: asked, draft: draft.bytes, count: count, match: match)
    }

    /// Checks again, signs once and writes once, if the offer is still
    /// verified (checked now), still the one asked about, still before its
    /// `expires` with no status, still waiting for this match, and the
    /// draft is still the bytes asked about and accepted. The match ends
    /// here, whatever happens. First of all, where the app has entered the
    /// background since the match was asked for (`count`), the send ends not
    /// confirmed: nothing is checked and nothing signed, and the draft stays
    /// (#445).
    private func deliver(_ slot: [UInt8], asked: VerifiedOffer, draft: [UInt8], count: Int, match: any BiometricMatch) async {
        defer { match.invalidate() }
        guard backgrounds == count else {
            held[slot]?.write = .notConfirmed
            log(.spent, 1)
            return
        }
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
            // No committed key, or the phone unpaired itself: a pairing
            // removed in the app, so everything held is checked again now.
            if signing != .notSigned { await refresh() }
            return
        }
        log(.signed, 1)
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
