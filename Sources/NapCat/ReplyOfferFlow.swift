import Dispatch
import NapCatWire

// F4 replies: the offer flow (#388): what leads from one idle report of a
// session to at most one signed offer. Design: design/remote-approvals.md,
// "Replies: the Mac's records".
//
// From a report to its offer, in this order, each step from the one before:
//  1. the report, with the count of every stop read as it is taken in; it
//     replaces its link's older attempt;
//  2. the table's mint spacing since this link's last mint, waited out;
//  3. what is owed: the deletion due first is submitted, not awaited;
//  4. the round: one fetch of the stop record, begun after the report by
//     this flow's own count of reports;
//  5. the end of the session's last message, asked for once, within 2 s; a
//     request the host refuses is told, and ends the attempt at once;
//  6. the context gate, over that tail and its label exactly as handed;
//  7. the stops counts, kept with the slot, and the stopped fact, last;
//  8. the host's mint door;
//  9. in a turn of its own: the stopped fact, the stops count, and whether
//     the slot ended meanwhile;
// 10. the Mac's signature, over the door's own answer and the gate's value;
// 11. the slot's names remembered, then its record saved, create-only;
// 12. what the save came to: published, or ended and its records deleted.
//
// Fail closed: a condition that does not hold ends the attempt with one
// closed code. A step that waited goes on only while no stop was asked since.
// After the last step nothing of the tail, the label or the context is held.
//
// The same round looks for the replies to the offers published (#395), one
// fetch for both: it names the stop record, then the reply of each published
// slot the rounds (`ReplyRounds`) do not hold back. One is out at a time.
// Every look reads, in this order: the count of every stop, and marks ended
// each slot held under another; the stopped fact; iCloud's pause. As its
// answer comes back the count is read before the answer is looked at, then
// the stop's presence; only under `absent` are the replies handed to the
// rounds. The answer is emptied before that turn ends, whatever it found.
//
// - Every call is made on the one serial queue handed in and every step runs
//   there. The flow holds no lock. It stands behind the host's queue at the
//   mint door alone, and behind the signature itself.
// - The label, the tail and the context are the link's claims: they are
//   handed on and never compared, merged, ranked or logged.
// - Times are judged on the continuous clock, which counts while the Mac
//   sleeps. A pass that comes early asks again.
// - The host, the database's seam, the names' store, the signer, the writer,
//   the status desk, the rounds, the stopped fact's read, what a stop record
//   there runs, the refusal sink, the clock and the audit are handed in. It
//   decides nothing about the pairing: a refusal's value goes to the one sink.

/// What became of a report or of its offer, one closed code each.
enum ReplyOfferLine: String, CaseIterable, Sendable {
    /// Saved, its slot still open and no stop meanwhile.
    case published
    /// A newer report of the same link took its place.
    case replaced
    /// A stop was asked since.
    case overtaken
    /// The stopped fact is set.
    case stopInForce
    /// The round read the stop record there.
    case stopThere
    /// The round did not read the stop.
    case stopUnread
    /// No tail came in time.
    case noTail
    /// The host asked its session for no tail.
    case notAsked
    /// The gate built nothing to show.
    case nothingShown
    /// The host or its table refused the mint.
    case notMinted
    /// The slot ended before its offer was published.
    case endedFirst
    /// The signer refused.
    case notSigned
    /// The save is not known to have reached iCloud.
    case notConfirmed
    case notSaved
    /// A record was there already under the offer's name.
    case nameTaken

    var code: String { "reply.flow." + rawValue }
}

/// The host, as the flow and the status desk reach it: joined once, before
/// it listens, and not kept alive from here. With no host there, no count is
/// equal to one a step kept, no slot is minted and no tail comes.
final class ReplyOfferDoors: @unchecked Sendable {
    weak var host: ReplyLinkHost?

    /// The stops so far, read together, from any queue; never waits.
    var stops: (all: Int, withNoStatus: Int)? {
        guard let stops = host?.stops else { return nil }
        return (stops.all, stops.withNoStatus)
    }

    /// The stops that ask for no status, from any queue; below every count
    /// with no host there.
    var noStatusCount: Int { stops?.withNoStatus ?? -1 }
}

final class ReplyOfferFlow: @unchecked Sendable {
    /// How long after the last round began the next one may.
    static let roundRhythm: Duration = .milliseconds(2_500)
    /// How long a tail may take from its request to its hand-over.
    static let tailLimit: Duration = .seconds(2)

    /// Where an attempt stands before its slot is minted.
    private enum Step: Equatable {
        case spacing
        case forRound
        case forTail(asked: ContinuousClock.Instant)
    }

    /// A report on its way to its offer, until its door call.
    private struct Attempt {
        /// The report's place among all reports of the run.
        let number: Int
        let link: ReplyLinkID
        let episode: Int
        /// The count of every stop as the report was taken in.
        let stops: Int
        var step = Step.spacing
    }

    /// The one round out: how many reports had come when it began, the count
    /// of every stop then, and the slots whose reply it asked for.
    private struct Round {
        let reports: Int
        let stops: Int
        let replies: [ReplySlotID]
    }

    /// A slot minted for a report, until it ended and its save is back.
    private struct Minted {
        /// The count of every stop before its mint.
        let stops: Int
        /// When the flow heard `minted` for it.
        let heard: ContinuousClock.Instant
        var hasEnded = false
        /// Whether its offer's save came back.
        var isBack = false
        var isPublished = false
    }

    private let doors: ReplyOfferDoors
    private let database: any ReplyRecordDatabase
    private let names: ReplyRecordNames
    private let signer: MacSigner
    private let writer: ReplyRecordWriter
    private let desk: ReplyStatusDesk
    private let rounds: ReplyRounds
    private let queue: DispatchQueue
    private let clock: @Sendable () -> ReplyClockReading
    private let after: ReplyFlowTimer.After
    private let isStopped: @Sendable () -> Bool
    private let stopIsThere: @Sendable () -> Void
    private let refused: @Sendable (MacSignerRefusal) -> Void
    private let audit: @Sendable (ReplyOfferLine) -> Void

    private var reports = 0
    private var attempts: [ReplyLinkID: Attempt] = [:]
    /// When the flow last heard `minted` for a link.
    private var mints: [ReplyLinkID: ContinuousClock.Instant] = [:]
    private var round: Round?
    private var roundBegan: ContinuousClock.Instant?
    /// For when the next look is asked for.
    private var lookAsked: ContinuousClock.Instant?
    private var slots: [ReplySlotID: Minted] = [:]

    /// `isStopped`: the stopped fact, and `stopIsThere`: what a stop record
    /// there runs, both from any queue. `refused`: the one refusal sink.
    /// `after`: one pass later, on `queue` (tests hand in their own).
    init(doors: ReplyOfferDoors, database: any ReplyRecordDatabase, names: ReplyRecordNames, signer: MacSigner, writer: ReplyRecordWriter,
         desk: ReplyStatusDesk, rounds: ReplyRounds, queue: DispatchQueue, clock: @escaping @Sendable () -> ReplyClockReading, after: ReplyFlowTimer.After? = nil,
         isStopped: @escaping @Sendable () -> Bool, stopIsThere: @escaping @Sendable () -> Void,
         refused: @escaping @Sendable (MacSignerRefusal) -> Void, audit: @escaping @Sendable (ReplyOfferLine) -> Void) {
        self.doors = doors
        self.database = database
        self.names = names
        self.signer = signer
        self.writer = writer
        self.desk = desk
        self.rounds = rounds
        self.queue = queue
        self.clock = clock
        self.after = after ?? ReplyFlowTimer.on(queue)
        self.isStopped = isStopped
        self.stopIsThere = stopIsThere
        self.refused = refused
        self.audit = audit
    }

    // MARK: - What the host hands over

    /// A link's idle report, with the episode it raised: it takes the place
    /// of the link's older one.
    func reported(_ link: ReplyLinkID, _ episode: Int) {
        dispatchPrecondition(condition: .onQueue(queue))
        reports += 1
        if attempts[link] != nil { end(link, .replaced) }
        guard let stops = doors.stops else { return audit(.overtaken) }
        attempts[link] = Attempt(number: reports, link: link, episode: episode, stops: stops.all)
        space(link, reports)
    }

    /// What came of the tail asked of a link for the report of `episode`,
    /// while the attempt it was asked for stands: the tail, with the label of
    /// the link's own `hello`, gated if its time is not over; or `why` the
    /// host asked for none, which ends the attempt.
    func tailed(_ link: ReplyLinkID, _ episode: Int, _ why: ReplyNoTail?, label: String, tail: [UInt8]) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let attempt = attempts[link], attempt.episode == episode, case .forTail(let asked) = attempt.step else { return }
        guard why == nil else { return end(link, .notAsked) }
        guard rest(of: Self.tailLimit, since: asked) != nil else { return end(link, .noTail) }
        offer(on: link, showing: ReplyOfferContext.shown(label: Array(label.utf8), tail: tail))
    }

    /// The table's status for a slot that ended: the slot is marked ended,
    /// and the desk judges the status.
    func ended(_ slot: ReplySlotID, _ code: ReplyStatusCode, reply: [UInt8]) {
        dispatchPrecondition(condition: .onQueue(queue))
        if slots[slot] != nil { mark(slot) }
        desk.status(slot, code, reply: reply)
    }

    // MARK: - Before the round

    /// The spacing since the link's last mint, waited out. Then the stops
    /// count before anything else, and what is owed.
    private func space(_ link: ReplyLinkID, _ number: Int) {
        guard let attempt = attempts[link], attempt.number == number, attempt.step == .spacing else { return }
        if let minted = mints[link], let rest = rest(of: ReplySlotTable.mintSpacing, since: minted) {
            return after(rest) { [weak self] in self?.space(link, number) }
        }
        guard doors.stops?.all == attempt.stops else { return end(link, .overtaken) }
        retract()
        attempts[link]?.step = .forRound
        beginRound()
    }

    /// Before an attempt goes on: the deletion due first is submitted, if
    /// none is out. The door does not wait for it, nor for those after it.
    private func retract() {
        markOthers(than: doors.stops?.all)
        names.deleteOwed()
    }

    // MARK: - The round

    /// The reports that wait for a round, oldest first.
    private var waiting: [Attempt] {
        attempts.values.filter { $0.step == .forRound }.sorted { $0.number < $1.number }
    }

    /// The slots published and not ended since, in the order of their names.
    var published: [ReplySlotID] {
        dispatchPrecondition(condition: .onQueue(queue))
        return slots.filter(\.value.isPublished).map(\.key).sorted { $0.hex < $1.hex }
    }

    /// How long after the last round began the next look is due: for a
    /// report that waits, the flow's own rhythm; else the newest published
    /// slot's. nil with neither: nothing is looked for.
    private var lookRhythm: Duration? {
        guard waiting.isEmpty else { return Self.roundRhythm }
        return slots.values.filter(\.isPublished).map(\.heard).max().map { rounds.interval(sinceMintAt: $0) }
    }

    /// THE look (pinned whole): with none out and one due, the count of every
    /// stop, by which every slot and report of another is ended; the stopped
    /// fact; iCloud's pause; the names; then the one fetch, for every report
    /// that waits and every published slot. A look not due yet, or one that
    /// began no fetch, asks for the next.
    private func beginRound() {
        guard round == nil, let rhythm = lookRhythm else { return }
        if let began = roundBegan, let rest = rest(of: rhythm, since: began) { return askLook(in: rest) }
        let count: Int? = doors.stops?.all
        markOthers(than: count)
        for attempt in waiting where attempt.stops != count { end(attempt.link, .overtaken) }
        guard let count, lookRhythm != nil else { return }
        defer { if round == nil, let rhythm = lookRhythm { askLook(in: rhythm) } }
        guard !isStopped() else { return waiting.forEach { end($0.link, .stopInForce) } }
        guard !rounds.isPaused else { return }
        let replies: [ReplySlotID] = rounds.due(published)
        round = Round(reports: reports, stops: count, replies: replies)
        roundBegan = clock().continuous
        database.submit(CloudKitReplyRecords.makeRoundFetchOperation(replies: replies) { [queue, weak self] stop, pause, answer in
            queue.async { [weak self] in self?.cameBack(stop, pause, answer) }
        })
    }

    /// One look later, unless one is asked for that comes sooner.
    private func askLook(in delay: Duration) {
        let instant: ContinuousClock.Instant = clock().continuous + delay
        guard lookAsked.map({ instant < $0 }) ?? true else { return }
        lookAsked = instant
        after(delay) { [weak self] in self?.look(askedFor: instant) }
    }

    /// The look asked for at `instant`, unless a sooner one took its place.
    private func look(askedFor instant: ContinuousClock.Instant) {
        guard lookAsked == instant else { return }
        lookAsked = nil
        beginRound()
    }

    /// THE return of the one round (pinned whole): iCloud's pause is taken
    /// in; then the count of every stop, before the answer is looked at; then
    /// the stop's presence. Under `absent` alone the reports that came before
    /// the round began go on, and the replies of the slots it asked for that
    /// are still published are handed to the rounds; then the count is read
    /// once more. The answer is let go on every path.
    func cameBack(_ stop: StopPresence, _ pause: Duration, _ answer: ReplyRoundAnswer) {
        dispatchPrecondition(condition: .onQueue(queue))
        defer { answer.letGo() }
        guard let began = round else { return }
        round = nil
        rounds.pause(for: pause)
        let served: [Attempt] = waiting.filter { $0.number <= began.reports }
        if hasMoved(from: began.stops) {
            served.forEach { end($0.link, .overtaken) }
        } else {
            switch stop {
            case .stopped:
                stopIsThere()
                served.forEach { end($0.link, .stopThere) }
            case .unreached:
                served.forEach { end($0.link, .stopUnread) }
            case .absent:
                served.forEach { askTail($0) }
                rounds.handOver(answer, for: began.replies.filter { slots[$0]?.isPublished == true }, from: began.stops)
                markOthers(than: doors.stops?.all)
            }
        }
        beginRound()
    }

    // MARK: - The tail, the gate and the door

    private func askTail(_ attempt: Attempt) {
        attempts[attempt.link]?.step = .forTail(asked: clock().continuous)
        doors.host?.askTail(on: attempt.link, episode: attempt.episode)
        awaitTail(attempt.link, attempt.number)
    }

    /// The attempt ends once its tail's time is over.
    private func awaitTail(_ link: ReplyLinkID, _ number: Int) {
        guard let attempt = attempts[link], attempt.number == number, case .forTail(let asked) = attempt.step else { return }
        guard let rest = rest(of: Self.tailLimit, since: asked) else { return end(link, .noTail) }
        after(rest) { [weak self] in self?.awaitTail(link, number) }
    }

    /// The last reads, then THE door call, the attempt's last step. The turn
    /// ends when the door has answered.
    func offer(on link: ReplyLinkID, showing shown: ReplyOfferShown?) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let attempt = attempts[link] else { return }
        guard let shown else { return end(link, .nothingShown) }
        guard let stops = doors.stops else { return end(link, .overtaken) }
        guard !isStopped() else { return end(link, .stopInForce) }
        attempts[link] = nil
        guard case .minted(let slot, let minted, let expires)? = doors.host?.mint(on: link, episode: attempt.episode, shown: shown.digest) else {
            return audit(.notMinted)
        }
        mints = mints.filter { rest(of: ReplySlotTable.mintSpacing, since: $0.value) != nil }
        mints[link] = clock().continuous
        slots[slot] = Minted(stops: stops.all, heard: clock().continuous)
        desk.opened(slot, expires: expires, noStatusCount: stops.withNoStatus)
        queue.async { [weak self] in self?.signInTurn(slot, minted: minted, expires: expires, shown) }
    }

    // MARK: - The offer

    /// In a turn of its own, so every status handed over before the door
    /// answered is in: the stopped fact, the stops count and the slot's own
    /// end; then THE offer's signature. The count is read again before what
    /// the signer answered is looked at.
    func signInTurn(_ slot: ReplySlotID, minted: Int, expires: Int, _ shown: ReplyOfferShown) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let entry = slots[slot] else { return }
        guard !isStopped() else { return drop(slot, .stopInForce) }
        guard !hasMoved(from: entry.stops) else { return drop(slot, .overtaken) }
        guard !entry.hasEnded else { return drop(slot, .endedFirst) }
        let answer = signer.signOffer(ReplyOfferTerms(slot: slot, kind: .idle, minted: minted, expires: expires, shown: shown))
        guard !hasMoved(from: entry.stops) else { return drop(slot, .overtaken) }
        switch answer {
        case .signed(let offer):
            submit(offer, from: entry.stops)
        case .refused(let refusal):
            tellTable(slot, .notSaved)
            drop(slot, .notSigned)
            refused(refusal)
        }
    }

    /// The stops count once more; the slot's names remembered; then the
    /// save. In that order.
    private func submit(_ offer: SignedReplyOffer, from count: Int) {
        let slot: ReplySlotID = offer.slot
        guard !hasMoved(from: count) else { return drop(slot, .overtaken) }
        names.add(slot, expires: offer.expires)
        desk.submitted(slot)
        writer.save(offer) { [queue, weak self] save in
            queue.async { [weak self] in self?.returned(slot, save) }
        }
    }

    /// What the save came to. A slot that is not published has its offer's
    /// and its reply's names deleted, by a deletion submitted after the
    /// save's return; one saved with a stop found, at its end. For one that
    /// is published the looks for its reply begin.
    private func returned(_ slot: ReplySlotID, _ save: ReplyRecordSave) {
        guard var entry = slots.removeValue(forKey: slot) else { return }
        let isOvertaken: Bool = hasMoved(from: entry.stops)
        desk.saved(slot, save)
        guard !isOvertaken else { return delete(slot, .overtaken) }
        switch save {
        case .saved:
            guard !entry.hasEnded else { return delete(slot, .endedFirst) }
            entry.isBack = true
            entry.isPublished = !isStopped()
            slots[slot] = entry
            audit(entry.isPublished ? .published : .stopInForce)
            if entry.isPublished { beginRound() }
        case .unconfirmed:
            tellTable(slot, .notConfirmed)
            delete(slot, .notConfirmed)
        case .failed:
            tellTable(slot, .notSaved)
            delete(slot, .notSaved)
        case .taken:
            tellTable(slot, .notSaved)
            delete(slot, .nameTaken)
        }
    }

    // MARK: - Ends

    private func end(_ link: ReplyLinkID, _ line: ReplyOfferLine) {
        attempts[link] = nil
        audit(line)
    }

    /// A slot nothing was stored or submitted for.
    private func drop(_ slot: ReplySlotID, _ line: ReplyOfferLine) {
        slots[slot] = nil
        audit(line)
    }

    private func delete(_ slot: ReplySlotID, _ line: ReplyOfferLine) {
        names.ended(slot)
        audit(line)
    }

    /// The table's event: the slot's offer was not saved, or is not known to
    /// be.
    private func tellTable(_ slot: ReplySlotID, _ how: ReplyOfferEnd) {
        doors.host?.offerEnded(slot, how)
    }

    /// An end mark: the deletion of the slot's offer's and reply's names is
    /// due now. A slot whose save is still out is held until it is back, and
    /// its names are deleted then once more.
    private func mark(_ slot: ReplySlotID) {
        names.ended(slot)
        slots[slot]?.hasEnded = true
        if slots[slot]?.isBack == true { slots[slot] = nil }
    }

    /// Whether the count of every stop is another than `count`, read now. If
    /// it is, every slot held under another that has no end mark yet is
    /// marked ended.
    private func hasMoved(from count: Int) -> Bool {
        let now: Int? = doors.stops?.all
        guard now != count else { return false }
        markOthers(than: now)
        return true
    }

    private func markOthers(than count: Int?) {
        for slot in slots.filter({ $0.value.stops != count && !$0.value.hasEnded }).keys.sorted(by: { $0.hex < $1.hex }) { mark(slot) }
    }

    /// What is left of `window` since `instant` on the continuous clock; nil
    /// once it is over. A clock that ran backwards counts as over.
    private func rest(of window: Duration, since instant: ContinuousClock.Instant) -> Duration? {
        let elapsed: Duration = instant.duration(to: clock().continuous)
        return elapsed >= .zero && elapsed < window ? window - elapsed : nil
    }
}
