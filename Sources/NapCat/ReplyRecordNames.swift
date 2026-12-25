import Foundation

// F4 replies: the names of the reply records this Mac may have saved, kept
// until iCloud has confirmed them deleted (#388). Built on one line, in the
// Replies wiring (lint-locked). Design: design/remote-approvals.md,
// "Replies: the Mac's records".
//
// - A slot's three names (its offer's, its reply's, its status's) are the
//   wire's, spelled from the slot's ID alone. The store keeps the IDs of
//   slots this Mac minted and nothing else: no name comes from a record or
//   from a listing, and nothing is fetched before a deletion.
// - It holds no clock, no database and no preferences of its own: the
//   database's seam, the serial queue, the clock, the stored value as it was
//   read, the one keyed write of the whole value and the closure told how
//   many slots are still kept are handed in. That closure is told a number
//   alone. Every call is made on that queue and every step runs there; it
//   holds no lock and waits on nothing.

/// The slots whose reply records are still to be deleted, and their
/// deletions, each by the slot's own names through the reply seam:
/// - once a slot's reply was read (`replyRead`): the reply's name alone;
/// - at each end mark (`ended`): the offer's and the reply's names;
/// - 600 s after the slot's `expires`: all three names;
/// - at launch (`sweep`): all three names of every slot the stored value
///   names. That value holds no time, so each such slot is held from then on
///   as one whose `expires` is 600 s after the sweep began, and its three
///   names are deleted once more 600 s after that.
///
/// One deletion is out at a time, in the order they were owed: the next one
/// due goes out when the one before has answered, confirmed or not, also
/// when that one's entry was replaced meanwhile.
///
/// Nothing owed is dropped while NapCat runs. A deletion that is not
/// confirmed is made again after 10, 30 and 90 s, then every 600 s; one past
/// its 90 s is also due at once when the next slot is remembered. What is
/// still owed when NapCat ends is the next launch's sweep's.
///
/// From the moment a slot's reply was read until a deletion that names it is
/// confirmed the store holds that name back (`holdsBackReply`); it answers
/// that when it is asked and tells nobody.
///
/// A slot leaves the store by one thing alone: the confirmed deletion of its
/// three names made 600 s after its `expires` or later. A confirmed deletion
/// made sooner, of a read reply, at an end mark or by the sweep, forgets
/// nothing.
///
/// Times run on the continuous clock, which counts while the Mac sleeps,
/// from the reading taken when the slot was remembered or swept.
final class ReplyRecordNames: @unchecked Sendable {
    /// How long after a slot's `expires` its three names are deleted.
    static let graceSeconds = 600
    /// The life a slot found at launch is given: the longest a slot can have.
    static let foundLifeSeconds = 600
    /// The waits before a deletion not confirmed is made again, and the one
    /// before each time after those.
    static let retryWaits: [Duration] = [.seconds(10), .seconds(30), .seconds(90)]
    static let laterWait: Duration = .seconds(600)

    /// Which deletion of a slot's names one is.
    private enum Purpose {
        /// The slot's reply was read: the reply's name alone.
        case asRead
        /// At an end mark: the offer's and the reply's names.
        case atEnd
        /// By the launch's sweep: all three, at once.
        case found
        /// 600 s after `expires`: all three. Confirmed, the slot is forgotten.
        case last

        /// The names it deletes.
        var names: ReplySlotNames {
            switch self {
            case .asRead: .reply
            case .atEnd: .offerAndReply
            case .found, .last: .all
            }
        }

        /// Whether the reply's name is held back until it is confirmed.
        var holdsBack: Bool { self == .asRead || self == .atEnd }
    }

    /// A deletion still to be confirmed.
    private struct Owed {
        let slot: ReplySlotID
        let purpose: Purpose
        var due: ContinuousClock.Instant
        /// How often it was made and not confirmed.
        var tries = 0
    }

    private let database: any ReplyRecordDatabase
    private let queue: DispatchQueue
    private let clock: @Sendable () -> ReplyClockReading
    private let after: ReplyFlowTimer.After
    private let keep: @Sendable ([String]) -> Void
    private let stillKept: @Sendable (Int) -> Void
    /// The stored value as it was read, until the sweep takes it.
    private var stored: Any?
    private var isSwept = false
    /// The slots remembered, oldest first.
    private var slots: [ReplySlotID] = []
    /// The deletions owed, by the number each was given.
    private var owed: [Int: Owed] = [:]
    /// The number of the one deletion that is out, until it has answered,
    /// whatever became of its entry.
    private var out: Int?
    private var lastNumber = 0
    /// When the next pass is asked for.
    private var wake: ContinuousClock.Instant?

    /// `stored`: the value as the app's own domain holds it (nil: absent).
    /// `keep`: the one keyed write of the whole value. `stillKept`: told
    /// once for each slot let go, right after it, how many slots are still
    /// kept: that number alone. `after`: one pass later, on `queue` (tests
    /// hand in their own). Nothing is read, kept or deleted here.
    init(stored: Any?, database: any ReplyRecordDatabase, queue: DispatchQueue, clock: @escaping @Sendable () -> ReplyClockReading,
         after: ReplyFlowTimer.After? = nil, keep: @escaping @Sendable ([String]) -> Void,
         stillKept: @escaping @Sendable (Int) -> Void) {
        self.stored = stored
        self.database = database
        self.queue = queue
        self.clock = clock
        self.after = after ?? ReplyFlowTimer.on(queue)
        self.keep = keep
        self.stillKept = stillKept
    }

    /// What a stored value names: nothing, unless it is a list of strings;
    /// and each entry that is a slot ID's one spelling, once. With whether
    /// it held exactly that.
    static func reading(_ stored: Any?) -> (named: [ReplySlotID], isExact: Bool) {
        guard let stored else { return ([], true) }
        guard let entries = stored as? [String] else { return ([], false) }
        var seen: Set<ReplySlotID> = []
        let named: [ReplySlotID] = entries.compactMap { ReplySlotID(hex: $0) }.filter { seen.insert($0).inserted }
        return (named, named.map(\.hex) == entries)
    }

    /// The launch's sweep, once: every slot the stored value names is held,
    /// and the deletion of its three names is due now. An entry that names
    /// nothing is dropped from the stored value; no slot is.
    func sweep() {
        dispatchPrecondition(condition: .onQueue(queue))
        guard !isSwept else { return }
        isSwept = true
        let found = Self.reading(stored)
        stored = nil
        let began = clock()
        for slot in found.named {
            enter(slot, lasting: Self.foundLifeSeconds, from: began)
            owe(slot, .found, due: began.continuous)
        }
        if !found.isExact { keepSlots() }
        deleteOwed()
    }

    /// Remembers a minted slot, kept in the stored value before this
    /// returns: called before its offer is submitted. The sweep comes first,
    /// so no slot the stored value names is lost to this write. Every
    /// deletion that waits past its last short wait is due now.
    func add(_ slot: ReplySlotID, expires: Int) {
        dispatchPrecondition(condition: .onQueue(queue))
        sweep()
        guard !slots.contains(slot) else { return }
        let reading = clock()
        enter(slot, lasting: max(0, expires - reading.wall), from: reading)
        for (number, deletion) in owed where number != out && deletion.tries > Self.retryWaits.count { owed[number]?.due = reading.continuous }
        keepSlots()
        deleteOwed()
    }

    /// An end mark of a slot: the deletion of its offer's and its reply's
    /// names is due now, one submitted after this mark whatever was
    /// submitted before it. It takes the place of an earlier mark's and of a
    /// read reply's. A slot not remembered has no record: nothing is deleted.
    func ended(_ slot: ReplySlotID) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard slots.contains(slot) else { return }
        for (number, deletion) in owed where deletion.slot == slot && deletion.purpose.holdsBack { owed[number] = nil }
        owe(slot, .atEnd, due: clock().continuous)
        deleteOwed()
    }

    /// The reply record of a slot was read: the deletion of the reply's name
    /// alone is due now, and the name is held back from this call on.
    func replyRead(_ slot: ReplySlotID) {
        dispatchPrecondition(condition: .onQueue(queue))
        owe(slot, .asRead, due: clock().continuous)
        deleteOwed()
    }

    /// Whether a slot's reply name is held back: its reply was read, or the
    /// slot ended, and no deletion since is confirmed.
    func holdsBackReply(of slot: ReplySlotID) -> Bool {
        dispatchPrecondition(condition: .onQueue(queue))
        return owed.values.contains { $0.slot == slot && $0.purpose.holdsBack }
    }

    /// With none out, submits the deletion due by now that was owed first;
    /// its answer sends the next. Then asks for a pass when one not due yet
    /// falls due. A pass that comes early submits nothing and asks again.
    func deleteOwed() {
        dispatchPrecondition(condition: .onQueue(queue))
        let instant = clock().continuous
        if out == nil, let number = owed.filter({ $0.value.due <= instant }).keys.min() { submit(number) }
        guard let next = owed.values.map(\.due).filter({ $0 > instant }).min(), wake.map({ next < $0 }) ?? true else { return }
        wake = next
        after(instant.duration(to: next)) { [weak self] in self?.passed(next) }
    }

    /// The pass asked for at `instant`, unless a sooner one replaced it.
    private func passed(_ instant: ContinuousClock.Instant) {
        guard wake == instant else { return }
        wake = nil
        deleteOwed()
    }

    private func enter(_ slot: ReplySlotID, lasting seconds: Int, from reading: ReplyClockReading) {
        slots.append(slot)
        owe(slot, .last, due: reading.continuous + .seconds(seconds) + .seconds(Self.graceSeconds))
    }

    private func owe(_ slot: ReplySlotID, _ purpose: Purpose, due: ContinuousClock.Instant) {
        lastNumber += 1
        owed[lastNumber] = Owed(slot: slot, purpose: purpose, due: due)
    }

    /// THE deletion's one call: by the slot's own names, those its purpose
    /// says.
    private func submit(_ number: Int) {
        guard let deletion = owed[number] else { return }
        out = number
        database.submit(CloudKitReplyRecords.makeSlotDeletionOperation(deletion.slot, deletion.purpose.names) { [queue, weak self] confirmed in
            queue.async { [weak self] in self?.answered(number, confirmed) }
        })
    }

    /// What the one deletion out came to. Its entry may have been replaced
    /// meanwhile: then nothing is left of it but its turn.
    private func answered(_ number: Int, _ isConfirmed: Bool) {
        guard out == number else { return }
        out = nil
        if var deletion = owed[number] {
            if isConfirmed {
                owed[number] = nil
                if deletion.purpose == .last { letGo(deletion.slot) }
            } else {
                deletion.due = clock().continuous + (deletion.tries < Self.retryWaits.count ? Self.retryWaits[deletion.tries] : Self.laterWait)
                deletion.tries += 1
                owed[number] = deletion
            }
        }
        deleteOwed()
    }

    /// THE one way a slot leaves the store.
    private func letGo(_ slot: ReplySlotID) {
        slots.removeAll { $0 == slot }
        owed = owed.filter { $0.value.slot != slot }
        keepSlots()
        stillKept(slots.count)
    }

    private func keepSlots() {
        keep(slots.map(\.hex))
    }
}

/// One pass later on a serial queue, for what waits there without holding
/// it.
enum ReplyFlowTimer {
    typealias After = @Sendable (Duration, @escaping @Sendable () -> Void) -> Void

    static func on(_ queue: DispatchQueue) -> After {
        { delay, pass in
            let (seconds, attoseconds) = delay.components
            queue.asyncAfter(deadline: .now() + Double(seconds) + Double(attoseconds) / 1e18, execute: pass)
        }
    }
}
