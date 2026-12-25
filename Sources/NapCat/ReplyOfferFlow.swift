import Dispatch
import NapCatWire

// F4 replies: the offer flow (#388): what leads from one idle report of a
// session to at most one published offer, by one try at a time (#429), each
// at most one signed offer. Design: design/remote-approvals.md, "Replies:
// the Mac's records".
//
// From a report to its offer, in this order, each step from the one before:
//  1. the report, with the clocks as it was handed over and the count of
//     every stop read as it is taken in; it ends its link's older one;
//  2. the table's mint spacing since this link's last mint, waited out; then
//     the count, and whether the report's time is over;
//  3. what is owed: the deletion due first is submitted, not awaited;
//  4. the round: one fetch of the stop record, begun after the try by this
//     flow's own count of tries;
//  5. the end of the session's last message, asked for once, within 2 s; a
//     request the host refuses is told, and ends the try at once;
//  6. the context gate, over that tail and its label exactly as handed;
//  7. whether the report's time is over; the stops counts, kept with the
//     slot; and the stopped fact, last;
//  8. the host's mint door;
//  9. in a turn of its own: the stopped fact, the stops count, and whether
//     the slot ended meanwhile;
// 10. the Mac's signature, over the door's own answer and the gate's value;
// 11. the slot's names remembered, then its record saved, create-only;
// 12. what the save came to: published, or ended and its records deleted.
//
// Fail closed: a condition that does not hold ends the try with one closed
// code. A step that waited goes on only while no stop was asked since. After
// the last step nothing of the tail, the label or the context is held.
//
// One function reads each try's end (`isTriedAgain`): another try follows,
// 30, 60 and 120 s after the last one ended and every 300 s from then on, or
// none does. Every try takes all of the steps from 2 on anew. The report's
// time is one deadline of 600 s (`ReplyDeadline`), over too once the Mac has
// slept since the report. What a try needs of the session is asked of the
// host, at its doors, and never kept here.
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

/// What became of a try or of its offer, one closed code each.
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
    /// The report's time is over: no try begins and no offer is made for it.
    case timeOver
    /// The Mac slept since the report: the same.
    case slept
    /// A look came back with the stop not read, and no try waited for it.
    case lookUnread

    var code: String { "reply.flow." + rawValue }
}

/// How a try ended, as the flow heard it: its line; where one line stands for
/// more than one refusal, that refusal; or its slot's end, with the code the
/// table sent and the event the flow itself had raised for that slot.
enum ReplyTryEnd: Sendable {
    case told(ReplyOfferLine)
    case notAsked(ReplyNoTail)
    case notMinted(ReplyMintRefusal)
    case notSigned(MacSignerRefusal)
    case ended(ReplyStatusCode, raised: ReplyOfferEnd?)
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
    /// How long after a try ended the next one begins; the last from then on.
    static let tryWaits: [Duration] = [.seconds(30), .seconds(60), .seconds(120), .seconds(300)]
    /// How long after its report a try may begin and an offer may be made.
    static let reportSeconds = 600

    /// Where a report stands.
    private enum Step: Equatable {
        case spacing
        case forRound
        case forTail(asked: ContinuousClock.Instant)
        /// Its try's slot is minted.
        case offered
        /// Between two tries: when the last one ended.
        case resting(since: ContinuousClock.Instant)

        /// Whether a try stands before its mint: its end is one line.
        var isBeforeTheMint: Bool {
            switch self {
            case .spacing, .forRound, .forTail: true
            case .offered, .resting: false
            }
        }
    }

    /// A report on its way to its offer, across its tries: from one to the
    /// next it keeps its link, its episode, its count of stops, its deadline
    /// and how many tries have ended.
    private struct Attempt {
        /// Its try's place among all tries of the run.
        var number: Int
        let link: ReplyLinkID
        let episode: Int
        /// The count of every stop as the report was taken in.
        let stops: Int
        let deadline: ReplyDeadline
        var step = Step.spacing
        /// How many of its tries have ended.
        var ended = 0
        /// The slot its last try minted, until the next try begins, and the
        /// event the flow raised for that slot.
        var slot: ReplySlotID?
        var raised: ReplyOfferEnd?
    }

    /// The one round out: how many tries had begun when it did, the count of
    /// every stop then, and the slots whose reply it asked for.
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
    /// Read by the idle sink too, on the host's queue.
    let clock: @Sendable () -> ReplyClockReading
    private let after: ReplyFlowTimer.After
    private let isStopped: @Sendable () -> Bool
    private let stopIsThere: @Sendable () -> Void
    private let refused: @Sendable (MacSignerRefusal) -> Void
    private let audit: @Sendable (ReplyOfferLine) -> Void

    /// The tries begun: each report's first, and each one made again.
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

    /// A link's idle report, with the episode it raised and the clocks as the
    /// host handed it over: it takes the place of the link's older one, whose
    /// tries end.
    func reported(_ link: ReplyLinkID, _ episode: Int, at reading: ReplyClockReading) {
        dispatchPrecondition(condition: .onQueue(queue))
        reports += 1
        if attempts[link] != nil { end(link, .replaced) }
        guard let stops = doors.stops else { return audit(.overtaken) }
        attempts[link] = Attempt(number: reports, link: link, episode: episode, stops: stops.all,
                                 deadline: ReplyDeadline(minted: reading, lifetimeSeconds: Self.reportSeconds))
        space(link, reports)
    }

    /// What came of the tail asked of a link for the report of `episode`: the
    /// tail, with the label of the link's own `hello`, gated while a try
    /// waits for it and its time is not over; or `why` the host asked for
    /// none. That a request is still out ends the try that waits for a tail;
    /// that the report no longer stands or its link is gone ends the report's
    /// tries, also when it is told late.
    func tailed(_ link: ReplyLinkID, _ episode: Int, _ why: ReplyNoTail?, label: String, tail: [UInt8]) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let attempt = attempts[link], attempt.episode == episode else { return }
        if let why, why != .requestOut { return end(link, .notAsked, .notAsked(why)) }
        guard case .forTail(let asked) = attempt.step else { return }
        if let why { return end(link, .notAsked, .notAsked(why)) }
        guard rest(of: Self.tailLimit, since: asked) != nil else { return end(link, .noTail) }
        offer(on: link, showing: ReplyOfferContext.shown(label: Array(label.utf8), tail: tail))
    }

    /// The table's status for a slot that ended: the slot is marked ended,
    /// its report's tries end unless the code is the flow's own event's, and
    /// the desk judges the status.
    func ended(_ slot: ReplySlotID, _ code: ReplyStatusCode, reply: [UInt8]) {
        dispatchPrecondition(condition: .onQueue(queue))
        if slots[slot] != nil { mark(slot) }
        if let attempt = report(of: slot) { follow(attempt.link, .ended(code, raised: attempt.raised)) }
        desk.status(slot, code, reply: reply)
    }

    // MARK: - The tries

    /// THE one reading of a try's end (pinned whole): whether another try
    /// follows it. One arm for each end and no `default`; it reads no clock
    /// and no count and changes nothing. Of the signer's refusals the key that
    /// was not read alone is followed by one. That a session still waits is
    /// for the host's doors to say, at every try.
    static func isTriedAgain(after end: ReplyTryEnd) -> Bool {
        switch end {
        case .told(.stopUnread), .told(.noTail): true
        case .told(.notConfirmed), .told(.notSaved), .told(.nameTaken): true
        case .told(.published), .told(.replaced), .told(.overtaken), .told(.stopInForce), .told(.stopThere): false
        case .told(.notAsked), .told(.nothingShown), .told(.notMinted), .told(.endedFirst), .told(.notSigned): false
        case .told(.timeOver), .told(.slept), .told(.lookUnread): false
        case .notAsked(.requestOut): true
        case .notAsked(.movedOn), .notAsked(.linkGone): false
        case .notMinted(.shownDigest), .notMinted(.wallClock), .notMinted(.linkHasSlot), .notMinted(.tableFull): true
        case .notMinted(.linkTooSoon), .notMinted(.linkHourly), .notMinted(.hourly), .notMinted(.lifetime), .notMinted(.slotID): true
        case .notSigned(let refusal): refusal == .unreadable
        case .ended(.withdrawn, raised: .notConfirmed?): true
        case .ended(.withdrawn, raised: .notSaved?), .ended(.withdrawn, raised: nil): false
        case .ended(.delivered, raised: _), .ended(.unconfirmed, raised: _), .ended(.notDelivered, raised: _): false
        case .ended(.answeredAtMac, raised: _), .ended(.expired, raised: _), .ended(.refused, raised: _): false
        }
    }

    /// What follows a try's end: the report waits for its next try, or its
    /// tries are over and it is let go. None follows once a stop was asked
    /// since the report. One that waits already goes on waiting.
    private func follow(_ link: ReplyLinkID, _ end: ReplyTryEnd) {
        guard let attempt = attempts[link] else { return }
        guard Self.isTriedAgain(after: end), !hasMoved(from: attempt.stops) else {
            attempts[link] = nil
            return
        }
        if case .resting = attempt.step { return }
        attempts[link]?.step = .resting(since: clock().continuous)
        attempts[link]?.ended += 1
        awaitTry(link, attempt.number, under: attempt.stops)
    }

    /// The time from a try's end to the next one, which then begins under a
    /// number of its own. A pass that comes early asks again; one that finds
    /// another count of stops than it carries lets the report go.
    private func awaitTry(_ link: ReplyLinkID, _ number: Int, under count: Int) {
        guard let attempt = attempts[link], attempt.number == number, case .resting(let ended) = attempt.step else { return }
        guard !hasMoved(from: count) else {
            attempts[link] = nil
            return
        }
        if let rest = rest(of: Self.tryWaits[min(attempt.ended, Self.tryWaits.count) - 1], since: ended) {
            return after(rest) { [weak self] in self?.awaitTry(link, number, under: count) }
        }
        reports += 1
        attempts[link]?.number = reports
        attempts[link]?.step = .spacing
        attempts[link]?.slot = nil
        attempts[link]?.raised = nil
        space(link, reports)
    }

    /// The report whose last try minted `slot`.
    private func report(of slot: ReplySlotID) -> Attempt? {
        attempts.values.first { $0.slot == slot }
    }

    // MARK: - Before the round

    /// The spacing since the link's last mint, waited out. Then the stops
    /// count before anything else, the report's time, and what is owed.
    private func space(_ link: ReplyLinkID, _ number: Int) {
        guard let attempt = attempts[link], attempt.number == number, attempt.step == .spacing else { return }
        if let minted = mints[link], let rest = rest(of: ReplySlotTable.mintSpacing, since: minted) {
            return after(rest) { [weak self] in self?.space(link, number) }
        }
        guard doors.stops?.all == attempt.stops else { return end(link, .overtaken) }
        if let over = attempt.deadline.end(at: clock()) { return end(link, over == .slept ? .slept : .timeOver) }
        retract()
        attempts[link]?.step = .forRound
        beginRound()
    }

    /// Before a try goes on: the deletion due first is submitted, if
    /// none is out. The door does not wait for it, nor for those after it.
    private func retract() {
        markOthers(than: doors.stops?.all)
        names.deleteOwed()
    }

    // MARK: - The round

    /// The reports whose try waits for a round, oldest first.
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
    /// the stop's presence. Under `absent` alone the tries that began before
    /// the round did go on, and the replies of the slots it asked for that
    /// are still published are handed to the rounds; then the count is read
    /// once more. A stop not read, with no such try, is one line and changes
    /// nothing. The answer is let go on every path.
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
                if served.isEmpty { audit(.lookUnread) }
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

    /// The try ends once its tail's time is over.
    private func awaitTail(_ link: ReplyLinkID, _ number: Int) {
        guard let attempt = attempts[link], attempt.number == number, case .forTail(let asked) = attempt.step else { return }
        guard let rest = rest(of: Self.tailLimit, since: asked) else { return end(link, .noTail) }
        after(rest) { [weak self] in self?.awaitTail(link, number) }
    }

    /// Whether the report's time is over, then the last reads, then THE door
    /// call, one for each try. The turn ends when the door has answered.
    func offer(on link: ReplyLinkID, showing shown: ReplyOfferShown?) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let attempt = attempts[link], case .forTail = attempt.step else { return }
        guard let shown else { return end(link, .nothingShown) }
        if let over = attempt.deadline.end(at: clock()) { return end(link, over == .slept ? .slept : .timeOver) }
        guard let stops = doors.stops else { return end(link, .overtaken) }
        guard !isStopped() else { return end(link, .stopInForce) }
        switch doors.host?.mint(on: link, episode: attempt.episode, shown: shown.digest) {
        case .minted(let slot, let minted, let expires)?:
            attempts[link]?.step = .offered
            attempts[link]?.slot = slot
            mints = mints.filter { rest(of: ReplySlotTable.mintSpacing, since: $0.value) != nil }
            mints[link] = clock().continuous
            slots[slot] = Minted(stops: stops.all, heard: clock().continuous)
            desk.opened(slot, expires: expires, noStatusCount: stops.withNoStatus)
            queue.async { [weak self] in self?.signInTurn(slot, minted: minted, expires: expires, shown) }
        case .refused(let refusal)?:
            end(link, .notMinted, .notMinted(refusal))
        case nil:
            end(link, .notMinted)
        }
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
            drop(slot, .notSigned, .notSigned(refusal))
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
            follow(slot, .told(entry.isPublished ? .published : .stopInForce))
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

    /// The end of a report's try before its mint, with its one line. A report
    /// that stands elsewhere has had that line, or gets it from its slot:
    /// then its tries alone end. `how`: when the line does not say enough.
    private func end(_ link: ReplyLinkID, _ line: ReplyOfferLine, _ how: ReplyTryEnd? = nil) {
        let hasALine: Bool = attempts[link]?.step.isBeforeTheMint == true
        follow(link, how ?? .told(line))
        if hasALine { audit(line) }
    }

    /// The end of a slot nothing was stored or submitted for.
    private func drop(_ slot: ReplySlotID, _ line: ReplyOfferLine, _ how: ReplyTryEnd? = nil) {
        slots[slot] = nil
        follow(slot, how ?? .told(line))
        audit(line)
    }

    private func delete(_ slot: ReplySlotID, _ line: ReplyOfferLine) {
        names.ended(slot)
        follow(slot, .told(line))
        audit(line)
    }

    /// What follows the end of the try that minted `slot`, for its report.
    private func follow(_ slot: ReplySlotID, _ end: ReplyTryEnd) {
        if let attempt = report(of: slot) { follow(attempt.link, end) }
    }

    /// The table's event: the slot's offer was not saved, or is not known to
    /// be. Its report remembers which.
    private func tellTable(_ slot: ReplySlotID, _ how: ReplyOfferEnd) {
        if let attempt = report(of: slot) { attempts[attempt.link]?.raised = how }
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
