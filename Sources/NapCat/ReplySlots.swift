import Foundation

// F4 replies: the Mac's reply slots, a pure state machine. The reply link's
// host is the table's one owner, and the app builds a host behind the
// Replies switch alone (RepliesController).
//
// A slot is 128 random bits the Mac mints for one idle episode of one
// session's link, held in memory only: nothing reads a slot from disk, and
// this file names no coding, no file and no preferences. It is bound to the
// link, that link's conversation and episode counters and the session ID
// reported with them, and to a deadline fixed at the mint (`ReplyDeadline`:
// the lifetime is read once, then, and held to the cap). Every field that
// arrives on a link is that link's claim: the session ID is compared, byte
// for byte, at `ready` and never logged; a `result` is the link's report of
// what became of the text. `delivered` means the link reported a start in
// time after the text was committed to it.
//
// The table answers every event in every state; an event a state does not
// list ends the slot as a bad frame and closes the link, and a `result`
// outside a committed slot never yields `delivered`:
// - a verified reply moves an open slot to preparing (`prepare`, with the
//   text's digest, never the text); a second one changes nothing;
// - an unverified record never prepares a slot: an open slot counts it,
//   and the third ends it `refused`; a preparing or committed slot only
//   counts it for the log, and does not change;
// - `ready` commits a preparing slot only inside its window, with every
//   binding equal and the switch read on right then: `commit` carries the
//   text, once, and the slot keeps its digest alone. A late or mismatched
//   `ready`, `notReady` or the switch read off ends it `notDelivered` with a
//   `cancel`; a session ID that differs is a tripwire;
// - a committed slot ends by its result: `delivered` for a start inside the
//   start window, `notDelivered` for a drop, and `unconfirmed` for anything
//   else, a start reported late among them;
// - local input, the session moving on, the lifetime and the Mac having
//   slept end an open or preparing slot (a committed one waits for its
//   result); an offer that was not saved ends its open slot with no status,
//   and one not known to be saved ends it `withdrawn`: once the slot took a
//   reply, neither changes it; a closed link, a tripwire or a bad frame ends
//   any slot; `trip` does too and asks for the kill path; a kill ends every
//   slot, and asks for no status when its cause is an Unpair, a pairing that
//   is not live or a pairing that is being replaced.
// Any other end asks for one status, carrying the digest of the reply the
// slot took once it left `open`, and no digest when it ended open.
//
// Caps: one slot per link, eight in all, nothing displaced; mints on a link
// at least 30 s apart and at most 20 an hour, and at most 60 an hour in all.

/// A slot's random 128-bit ID, the name of its records: one spelling, 32
/// lowercase hex digits. Never zero.
struct ReplySlotID: Hashable, Sendable {
    let high: UInt64
    let low: UInt64

    /// nil for the all-zero ID, which marks an unset value.
    init?(high: UInt64, low: UInt64) {
        guard high != 0 || low != 0 else { return nil }
        self.high = high
        self.low = low
    }

    /// The record-name form: exactly 32 lowercase hex digits, nothing else.
    init?(hex: String) {
        let digits = Array(hex.utf8)
        guard digits.count == 32 else { return nil }
        var halves: [UInt64] = [0, 0]
        for (offset, byte) in digits.enumerated() {
            let value: UInt8
            if byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") {
                value = byte - UInt8(ascii: "0")
            } else if byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "f") {
                value = byte - UInt8(ascii: "a") + 10
            } else {
                return nil
            }
            halves[offset / 16] = halves[offset / 16] << 4 | UInt64(value)
        }
        self.init(high: halves[0], low: halves[1])
    }

    var hex: String { Self.padded(high) + Self.padded(low) }

    /// The 16 raw bytes, high half first, each half big-endian.
    var bytes: [UInt8] {
        [high, low].flatMap { half in (0..<8).map { UInt8(truncatingIfNeeded: half >> (56 - 8 * $0)) } }
    }

    /// A fresh ID from the system's random source.
    static func random() -> ReplySlotID? {
        var generator = SystemRandomNumberGenerator()
        return ReplySlotID(high: generator.next(), low: generator.next())
    }

    private static func padded(_ half: UInt64) -> String {
        let digits = String(half, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }
}

/// One link, as the link's host numbers it: a handle the host assigns,
/// never a value a peer sends.
struct ReplyLinkID: Hashable, Sendable {
    let value: UInt64
}

/// A link and its two counters as the host holds them: the conversation
/// counter (raised at every `load` and `end`) and the episode counter
/// (raised at every idle report).
struct ReplyLinkBinding: Equatable, Sendable {
    let link: ReplyLinkID
    let conversation: Int
    let episode: Int
}

/// The seven codes a slot ends with, each signed in its status.
enum ReplyStatusCode: String, CaseIterable, Sendable {
    /// The link reported a start inside the start window for the committed text.
    case delivered
    case unconfirmed
    case notDelivered
    case answeredAtMac
    case expired
    case refused
    case withdrawn
}

/// Local input at the Mac that ends an offer: answered at the Mac.
enum ReplyLocalAction: String, Equatable, Sendable {
    case prompt
    case command
    case stop
}

/// The session moving on: the offer is withdrawn.
enum ReplyWithdrawal: String, Equatable, Sendable {
    case turnStarted
    case deliveryReceived
    case leftIdle
    case conversationSwapped
    case sessionEnded
}

/// How a link ended, or why the table closes it.
enum ReplyLinkEnd: String, Equatable, Sendable {
    case closed
    case tripwire
    case badFrame
}

/// Why every slot ends at once. An Unpair, a pairing that is not live, or
/// one that is being replaced asks for no status: nothing is signed for
/// them.
enum ReplyKillCause: String, CaseIterable, Sendable {
    case repliesOff
    case remoteStop
    case quit
    case unpaired
    case pairingNotLive
    /// A pairing is about to be committed: what it replaces ends first.
    case pairingReplaced

    var asksForStatus: Bool {
        switch self {
        case .repliesOff, .remoteStop, .quit: true
        case .unpaired, .pairingNotLive, .pairingReplaced: false
        }
    }
}

/// What became of the saving of a slot's offer, when it did not succeed.
enum ReplyOfferEnd: String, CaseIterable, Sendable {
    case notSaved
    /// Whether it was saved is not known.
    case notConfirmed
}

/// What a link reported for a committed slot.
enum ReplyLinkResult: String, Equatable, Sendable {
    case started
    case dropped
}

/// One event for the table. A link's events touch that link's slot alone.
enum ReplySlotEvent: Sendable {
    /// A reply the verifier accepted, for its slot.
    case reply(VerifiedReply)
    /// A record that named this slot and did not verify.
    case unverified(ReplySlotID)
    /// The link's `ready` for a slot, with the link's counters as the host
    /// holds them and the session ID the link claims.
    case ready(ReplySlotID, ReplyLinkBinding, sessionID: String)
    case notReady(ReplySlotID, link: ReplyLinkID)
    case result(ReplySlotID, link: ReplyLinkID, ReplyLinkResult)
    case local(ReplyLinkID, ReplyLocalAction)
    case withdrawal(ReplyLinkID, ReplyWithdrawal)
    case linkEnded(ReplyLinkID, ReplyLinkEnd)
    /// The slot's offer was not saved, or is not known to be.
    case offerEnded(ReplySlotID, ReplyOfferEnd)
    /// The link's tripwire: the session's side sent `trip`, with one of its
    /// closed codes.
    case trip(ReplyLinkID)
    case kill(ReplyKillCause)
    case tick
}

/// The one payload that carries a reply's text out of the table: built in
/// this file alone, at the commit.
struct ReplyCommit: Equatable, Sendable {
    let slot: ReplySlotID
    let link: ReplyLinkID
    let text: [UInt8]

    fileprivate init(slot: ReplySlotID, link: ReplyLinkID, text: [UInt8]) {
        self.slot = slot
        self.link = link
        self.text = text
    }
}

/// What the table asks its owner to do.
enum ReplySlotEffect: Equatable, Sendable {
    /// `prepare{slot, hash}` to the link: the digest, never the text.
    case prepare(ReplySlotID, link: ReplyLinkID, textDigest: [UInt8])
    /// `commit{slot, text}` to the link: the one effect that carries text.
    case commitText(ReplyCommit)
    case cancel(ReplySlotID, link: ReplyLinkID)
    case closeLink(ReplyLinkID)
    /// One signed status for the slot: `reply` is the digest of the reply it
    /// verified (32 bytes) once it left `open`, and empty otherwise.
    case status(ReplySlotID, ReplyStatusCode, reply: [UInt8])
    /// `trip`: the kill path, for the table's owner to run.
    case killPath
}

/// Why a slot ended.
enum ReplyEndCause: Equatable, Sendable {
    case thirdUnverified, lifetime, slept, readyLate, readyMismatched, notReady, latchOff, sessionMismatch
    case started, dropped, startLate, trip
    case local(ReplyLocalAction)
    case withdrawal(ReplyWithdrawal)
    case linkEnd(ReplyLinkEnd)
    case offer(ReplyOfferEnd)
    case kill(ReplyKillCause)

    var code: String {
        switch self {
        case .thirdUnverified: "thirdUnverified"
        case .lifetime: "lifetime"
        case .slept: "slept"
        case .readyLate: "readyLate"
        case .readyMismatched: "readyMismatched"
        case .notReady: "notReady"
        case .latchOff: "latchOff"
        case .sessionMismatch: "sessionMismatch"
        case .started: "started"
        case .dropped: "dropped"
        case .startLate: "startLate"
        case .trip: "trip"
        case .local(let action): "local." + action.rawValue
        case .withdrawal(let withdrawal): "withdrawal." + withdrawal.rawValue
        case .linkEnd(let end): "link." + end.rawValue
        case .offer(let end): "offer." + end.rawValue
        case .kill(let cause): "kill." + cause.rawValue
        }
    }
}

/// Why a mint was refused: no offer, nothing displaced.
enum ReplyMintRefusal: String, CaseIterable, Sendable {
    case shownDigest, wallClock, linkHasSlot, tableFull, linkTooSoon, linkHourly, hourly, lifetime, slotID
}

/// Why an event changed nothing.
enum ReplyIgnoredReason: String, Equatable, Sendable {
    /// A verified reply for a slot that already took one.
    case secondReply
    /// Local input or the session moving on while the text is committed:
    /// the result decides.
    case resultDecides
    /// An offer's end for a slot that already took a reply.
    case notOpen
    /// An event for no live slot.
    case noSlot
}

/// One audit line: the slot's random ID, a closed code and counts. Never a
/// text, a digest, a session ID or a link's claim.
enum ReplySlotAudit: Equatable, Sendable {
    case minted(ReplySlotID)
    case mintRefused(ReplyMintRefusal)
    case prepared(ReplySlotID)
    case committed(ReplySlotID)
    case ended(ReplySlotID, ReplyStatusCode, ReplyEndCause)
    case unverifiedCounted(ReplySlotID, Int)
    case ignored(ReplySlotID?, ReplyIgnoredReason)
    case lateStart(ReplySlotID)
    case killPathAsked

    var code: String {
        switch self {
        case .minted(let slot): "slot=\(slot.hex) reply.slot.minted"
        case .mintRefused(let reason): "reply.mint.refused." + reason.rawValue
        case .prepared(let slot): "slot=\(slot.hex) reply.slot.prepared"
        case .committed(let slot): "slot=\(slot.hex) reply.slot.committed"
        case .ended(let slot, let code, let cause): "slot=\(slot.hex) reply.slot.ended.\(code.rawValue).\(cause.code)"
        case .unverifiedCounted(let slot, let count): "slot=\(slot.hex) reply.slot.unverified count=\(count)"
        case .ignored(let slot, let reason): (slot.map { "slot=\($0.hex) " } ?? "") + "reply.slot.ignored." + reason.rawValue
        case .lateStart(let slot): "slot=\(slot.hex) reply.lateStart"
        case .killPathAsked: "reply.slot.killPath"
        }
    }
}

/// What one event or mint did: the effects for the owner, in order, and the
/// audit lines.
struct ReplySlotStep: Equatable, Sendable {
    var effects: [ReplySlotEffect] = []
    var audit: [ReplySlotAudit] = []
}

/// A mint's answer: the slot and its signed times, or the refusal.
enum ReplyMint: Equatable, Sendable {
    case minted(ReplySlotID, minted: Int, expires: Int)
    case refused(ReplyMintRefusal)
}

/// An open slot as the verifier needs it: its ID and the digest of what
/// the offer showed (the Mac's own).
struct ReplyOpenSlot: Equatable, Sendable {
    let id: ReplySlotID
    let shown: [UInt8]
}

/// Where a slot stands.
enum ReplySlotPhase: Sendable {
    case open(unverified: Int)
    /// The verified reply is held until `ready`; `prepared` is when
    /// `prepare` went out.
    case preparing(VerifiedReply, prepared: ReplyClockReading, unverified: Int)
    /// Only the digest is held; `committed` is when `commit` went out.
    case committed(textDigest: [UInt8], committed: ReplyClockReading, unverified: Int)
}

/// One slot, in memory only.
struct ReplySlot: Sendable {
    let id: ReplySlotID
    let binding: ReplyLinkBinding
    /// The session ID the link claimed at the idle report: compared at
    /// `ready`, never logged.
    let sessionID: String
    /// The digest of what the offer showed, the Mac's own.
    let shown: [UInt8]
    let deadline: ReplyDeadline
    var phase: ReplySlotPhase
}

struct ReplySlotTable {
    /// The lifetime's floor, cap and ceiling, in seconds: the setting is
    /// held to the cap and the ceiling and read once, at the mint; one below
    /// the floor mints nothing.
    static let lifetimeFloorSeconds = 300
    static let lifetimeCapSeconds = 600
    static let lifetimeCeilingSeconds = 3_600
    static let maxSlots = 8
    static let unverifiedToRefuse = 3
    static let mintSpacing: Duration = .seconds(30)
    static let linkMintsPerHour = 20
    static let mintsPerHour = 60
    static let hour: Duration = .seconds(3_600)

    /// The open slots, oldest first.
    private(set) var slots: [ReplySlot] = []
    private var linkMints: [ReplyLinkID: [ContinuousClock.Instant]] = [:]
    private var mints: [ContinuousClock.Instant] = []
    /// The Replies switch, read at each `ready`, right before a commit.
    private let repliesOn: () -> Bool
    /// The lifetime setting in seconds, read once per mint.
    private let lifetime: () -> Int
    private let newSlotID: () -> ReplySlotID?

    init(repliesOn: @escaping () -> Bool, lifetime: @escaping () -> Int, newSlotID: @escaping () -> ReplySlotID? = ReplySlotID.random) {
        self.repliesOn = repliesOn
        self.lifetime = lifetime
        self.newSlotID = newSlotID
    }

    /// The slot `id` while it is open, as the verifier needs it.
    func openSlot(_ id: ReplySlotID) -> ReplyOpenSlot? {
        guard let slot = slots.first(where: { $0.id == id }), case .open = slot.phase else { return nil }
        return ReplyOpenSlot(id: slot.id, shown: slot.shown)
    }

    /// Mints a slot for `binding`'s idle episode, or refuses and displaces
    /// nothing. Every slot's clocks are read first.
    mutating func mint(on binding: ReplyLinkBinding, sessionID: String, shown: [UInt8],
                       now: ReplyClockReading) -> (ReplyMint, ReplySlotStep) {
        var step = ReplySlotStep()
        sweep(now, &step)
        let refusal: ReplyMintRefusal? = mintRefusal(on: binding.link, shown: shown, now: now)
        if let refusal {
            step.audit.append(.mintRefused(refusal))
            return (.refused(refusal), step)
        }
        let seconds = min(lifetime(), Self.lifetimeCapSeconds, Self.lifetimeCeilingSeconds)
        guard seconds >= Self.lifetimeFloorSeconds else {
            step.audit.append(.mintRefused(.lifetime))
            return (.refused(.lifetime), step)
        }
        guard let id = newSlotID(), !slots.contains(where: { $0.id == id }) else {
            step.audit.append(.mintRefused(.slotID))
            return (.refused(.slotID), step)
        }
        let deadline = ReplyDeadline(minted: now, lifetimeSeconds: seconds)
        slots.append(ReplySlot(id: id, binding: binding, sessionID: sessionID, shown: shown, deadline: deadline, phase: .open(unverified: 0)))
        linkMints[binding.link, default: []].append(now.continuous)
        mints.append(now.continuous)
        step.audit.append(.minted(id))
        return (.minted(id, minted: now.wall, expires: deadline.expires), step)
    }

    /// The caps and rates, in order.
    private mutating func mintRefusal(on link: ReplyLinkID, shown: [UInt8], now: ReplyClockReading) -> ReplyMintRefusal? {
        guard shown.count == 32 else { return .shownDigest }
        guard now.wall >= 0, now.wall <= ReplyClock.latestWall - Self.lifetimeCeilingSeconds else { return .wallClock }
        guard !slots.contains(where: { $0.binding.link == link }) else { return .linkHasSlot }
        guard slots.count < Self.maxSlots else { return .tableFull }
        let recent: (ContinuousClock.Instant) -> Bool = { mint in
            let since = mint.duration(to: now.continuous)
            return since < .zero || since < Self.hour
        }
        mints = mints.filter(recent)
        let onLink = (linkMints[link] ?? []).filter(recent)
        linkMints[link] = onLink.isEmpty ? nil : onLink
        if let last = onLink.last {
            let since = last.duration(to: now.continuous)
            guard since >= .zero, since >= Self.mintSpacing else { return .linkTooSoon }
        }
        guard onLink.count < Self.linkMintsPerHour else { return .linkHourly }
        guard mints.count < Self.mintsPerHour else { return .hourly }
        return nil
    }

    /// Applies one event. Every slot's clocks are read after it.
    mutating func apply(_ event: ReplySlotEvent, now: ReplyClockReading) -> ReplySlotStep {
        var step = ReplySlotStep()
        switch event {
        case .reply(let reply): take(reply, now, &step)
        case .unverified(let id): count(id, now, &step)
        case .ready(let id, let binding, let sessionID): ready(id, binding, sessionID, now, &step)
        case .notReady(let id, let link): notReady(id, link, now, &step)
        case .result(let id, let link, let outcome): reported(outcome, id, link, now, &step)
        case .local(let link, let action): moveOn(link, .answeredAtMac, .local(action), now, &step)
        case .withdrawal(let link, let withdrawal): moveOn(link, .withdrawn, .withdrawal(withdrawal), now, &step)
        case .linkEnded(let link, let end): linkEnded(link, end, now, &step)
        case .offerEnded(let id, let end): offerEnded(id, end, now, &step)
        case .trip(let link): trip(link, now, &step)
        case .kill(let cause): kill(cause, &step)
        case .tick: break
        }
        sweep(now, &step)
        return step
    }

    // MARK: - The events

    /// A verified reply: an open slot prepares; any other takes nothing.
    private mutating func take(_ reply: VerifiedReply, _ now: ReplyClockReading, _ step: inout ReplySlotStep) {
        guard let index = live(reply.slot, now, &step) else { return step.audit.append(.ignored(reply.slot, .noSlot)) }
        switch slots[index].phase {
        case .open(let unverified):
            slots[index].phase = .preparing(reply, prepared: now, unverified: unverified)
            step.effects.append(.prepare(reply.slot, link: slots[index].binding.link, textDigest: reply.textDigest))
            step.audit.append(.prepared(reply.slot))
        case .preparing, .committed:
            step.audit.append(.ignored(reply.slot, .secondReply))
        }
    }

    /// An unverified record: counted; the third ends an open slot.
    private mutating func count(_ id: ReplySlotID, _ now: ReplyClockReading, _ step: inout ReplySlotStep) {
        guard let index = live(id, now, &step) else { return step.audit.append(.ignored(id, .noSlot)) }
        switch slots[index].phase {
        case .open(let unverified):
            guard unverified + 1 < Self.unverifiedToRefuse else { return end(index, .refused, .thirdUnverified, &step) }
            slots[index].phase = .open(unverified: unverified + 1)
            step.audit.append(.unverifiedCounted(id, unverified + 1))
        case .preparing(let reply, let prepared, let unverified):
            slots[index].phase = .preparing(reply, prepared: prepared, unverified: unverified + 1)
            step.audit.append(.unverifiedCounted(id, unverified + 1))
        case .committed(let textDigest, let committed, let unverified):
            slots[index].phase = .committed(textDigest: textDigest, committed: committed, unverified: unverified + 1)
            step.audit.append(.unverifiedCounted(id, unverified + 1))
        }
    }

    /// `ready`: the one road to a commit.
    private mutating func ready(_ id: ReplySlotID, _ binding: ReplyLinkBinding, _ sessionID: String, _ now: ReplyClockReading,
                                _ step: inout ReplySlotStep) {
        guard let index = live(on: binding.link, now, &step) else { return step.audit.append(.ignored(id, .noSlot)) }
        guard case .preparing(let reply, _, let unverified) = slots[index].phase else { return badFrame(index, &step) }
        let slot = slots[index]
        guard id == slot.id else { return end(index, .notDelivered, .readyMismatched, &step) }
        guard binding == slot.binding else { return end(index, .notDelivered, .readyMismatched, &step) }
        guard sessionID.utf8.elementsEqual(slot.sessionID.utf8) else {
            step.effects.append(.closeLink(slot.binding.link))
            return endByLink(index, .sessionMismatch, &step)
        }
        guard repliesOn() else { return end(index, .notDelivered, .latchOff, &step) }
        step.effects.append(.commitText(ReplyCommit(slot: slot.id, link: slot.binding.link, text: reply.text)))
        slots[index].phase = .committed(textDigest: reply.textDigest, committed: now, unverified: unverified)
        step.audit.append(.committed(slot.id))
    }

    /// `notReady`: a preparing slot ends undelivered.
    private mutating func notReady(_ id: ReplySlotID, _ link: ReplyLinkID, _ now: ReplyClockReading, _ step: inout ReplySlotStep) {
        guard let index = live(on: link, now, &step) else { return step.audit.append(.ignored(id, .noSlot)) }
        guard case .preparing = slots[index].phase else { return badFrame(index, &step) }
        end(index, .notDelivered, .notReady, &step)
    }

    /// `result`: a committed slot ends by it; a start reported after the
    /// start window is logged and ends it unconfirmed.
    private mutating func reported(_ result: ReplyLinkResult, _ id: ReplySlotID, _ link: ReplyLinkID, _ now: ReplyClockReading,
                                   _ step: inout ReplySlotStep) {
        guard let found = slots.firstIndex(where: { $0.binding.link == link }) else { return step.audit.append(.ignored(id, .noSlot)) }
        guard case .committed(_, let committed, _) = slots[found].phase else {
            // Open or preparing: its clocks first, then a result there is a
            // bad frame, and never `delivered`.
            guard let index = live(on: link, now, &step) else { return }
            return badFrame(index, &step)
        }
        guard id == slots[found].id else { return badFrame(found, &step) }
        if ReplyClock.isOver(ReplyClock.startWindow, since: committed, at: now) {
            if result == .started { step.audit.append(.lateStart(id)) }
            return end(found, .unconfirmed, .startLate, &step)
        }
        switch result {
        case .started: end(found, .delivered, .started, &step)
        case .dropped: end(found, .notDelivered, .dropped, &step)
        }
    }

    /// Local input or the session moving on: an open or preparing slot ends
    /// with `code`; a committed one waits for its result.
    private mutating func moveOn(_ link: ReplyLinkID, _ code: ReplyStatusCode, _ cause: ReplyEndCause, _ now: ReplyClockReading,
                                 _ step: inout ReplySlotStep) {
        guard let index = live(on: link, now, &step) else { return }
        if case .committed = slots[index].phase { return step.audit.append(.ignored(slots[index].id, .resultDecides)) }
        end(index, code, cause, &step)
    }

    /// A link that closed, or that the table closes: its slot ends.
    private mutating func linkEnded(_ link: ReplyLinkID, _ how: ReplyLinkEnd, _ now: ReplyClockReading, _ step: inout ReplySlotStep) {
        if how != .closed { step.effects.append(.closeLink(link)) }
        linkMints[link] = nil
        guard let index = live(on: link, now, &step) else { return }
        endByLink(index, .linkEnd(how), &step)
    }

    /// An offer that was not saved, or is not known to be: its open slot
    /// ends `withdrawn`, with a status only when it is not known; a slot
    /// that took a reply does not change.
    private mutating func offerEnded(_ id: ReplySlotID, _ how: ReplyOfferEnd, _ now: ReplyClockReading, _ step: inout ReplySlotStep) {
        guard let index = live(id, now, &step) else { return step.audit.append(.ignored(id, .noSlot)) }
        guard case .open = slots[index].phase else { return step.audit.append(.ignored(id, .notOpen)) }
        end(index, .withdrawn, .offer(how), &step, status: how == .notConfirmed)
    }

    /// `trip`: the tripwire row, and the kill path asked for.
    private mutating func trip(_ link: ReplyLinkID, _ now: ReplyClockReading, _ step: inout ReplySlotStep) {
        step.effects.append(.closeLink(link))
        linkMints[link] = nil
        if let index = live(on: link, now, &step) { endByLink(index, .trip, &step) }
        step.effects.append(.killPath)
        step.audit.append(.killPathAsked)
    }

    /// A kill: every slot ends, with a status only when its cause asks for
    /// one. No clock is read.
    private mutating func kill(_ cause: ReplyKillCause, _ step: inout ReplySlotStep) {
        while !slots.isEmpty {
            if case .committed = slots[0].phase {
                end(0, .unconfirmed, .kill(cause), &step, status: cause.asksForStatus)
            } else {
                end(0, .withdrawn, .kill(cause), &step, status: cause.asksForStatus)
            }
        }
    }

    // MARK: - Ends

    /// The bad-frame row: a frame or event the slot's state does not list.
    private mutating func badFrame(_ index: Int, _ step: inout ReplySlotStep) {
        step.effects.append(.closeLink(slots[index].binding.link))
        endByLink(index, .linkEnd(.badFrame), &step)
    }

    /// The link row: `withdrawn`, or `unconfirmed` once committed. No
    /// `cancel`: the link is closing.
    private mutating func endByLink(_ index: Int, _ cause: ReplyEndCause, _ step: inout ReplySlotStep) {
        if case .committed = slots[index].phase {
            end(index, .unconfirmed, cause, &step, cancel: false)
        } else {
            end(index, .withdrawn, cause, &step, cancel: false)
        }
    }

    /// Ends the slot at `index`: a `cancel` when it was preparing (unless
    /// its link is closing), and its one status unless the cause asks for
    /// none.
    private mutating func end(_ index: Int, _ code: ReplyStatusCode, _ cause: ReplyEndCause, _ step: inout ReplySlotStep,
                              cancel: Bool = true, status: Bool = true) {
        let slot = slots.remove(at: index)
        let reply: [UInt8]
        switch slot.phase {
        case .open:
            reply = []
        case .preparing(let verified, _, _):
            reply = verified.textDigest
            if cancel { step.effects.append(.cancel(slot.id, link: slot.binding.link)) }
        case .committed(let textDigest, _, _):
            reply = textDigest
        }
        if status { step.effects.append(.status(slot.id, code, reply: reply)) }
        step.audit.append(.ended(slot.id, code, cause))
    }

    // MARK: - Clocks

    /// The slot `id`'s index once its clocks are read, nil when it is gone.
    private mutating func live(_ id: ReplySlotID, _ now: ReplyClockReading, _ step: inout ReplySlotStep) -> Int? {
        guard let index = slots.firstIndex(where: { $0.id == id }) else { return nil }
        return over(index, now, &step) ? nil : index
    }

    /// The slot on `link`'s index once its clocks are read, nil when none.
    private mutating func live(on link: ReplyLinkID, _ now: ReplyClockReading, _ step: inout ReplySlotStep) -> Int? {
        guard let index = slots.firstIndex(where: { $0.binding.link == link }) else { return nil }
        return over(index, now, &step) ? nil : index
    }

    /// Ends every slot whose time is up.
    private mutating func sweep(_ now: ReplyClockReading, _ step: inout ReplySlotStep) {
        var index = 0
        while index < slots.count {
            if !over(index, now, &step) { index += 1 }
        }
    }

    /// Whether the slot at `index` is over at `now`, ending it if so: its
    /// deadline (open or preparing: `expired`), the `ready` window
    /// (preparing: `notDelivered`) and the start window (committed:
    /// `unconfirmed`).
    private mutating func over(_ index: Int, _ now: ReplyClockReading, _ step: inout ReplySlotStep) -> Bool {
        switch slots[index].phase {
        case .open, .preparing:
            if let end = slots[index].deadline.end(at: now) {
                self.end(index, .expired, end == .slept ? .slept : .lifetime, &step)
                return true
            }
            if case .preparing(_, let prepared, _) = slots[index].phase, ReplyClock.isOver(ReplyClock.readyWindow, since: prepared, at: now) {
                self.end(index, .notDelivered, .readyLate, &step)
                return true
            }
            return false
        case .committed(_, let committed, _):
            guard ReplyClock.isOver(ReplyClock.startWindow, since: committed, at: now) else { return false }
            self.end(index, .unconfirmed, .startLate, &step)
            return true
        }
    }
}
