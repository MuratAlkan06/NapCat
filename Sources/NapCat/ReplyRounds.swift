import Dispatch

// F4 replies: the reply rounds (#395): what the offer flow's one round asks
// when it is due, which replies it names, and how each reply it brought back
// goes to the link's host. Design: design/remote-approvals.md, "Replies: how
// a reply reaches a session".
//
// - The rhythm is a function of one age: how long ago the newest published
//   offer's slot was minted.
// - iCloud's pause is held here as one instant, taken in as a round comes
//   back. No fetch begins before it is over.
// - The names a round asks for are those of the slots the flow hands over,
//   but for a slot whose reply name the names' store holds back.
// - Each reply is handed on by itself, and is read only once the count of
//   every stop still reads as it did when its round began and, last, the
//   stopped fact is clear. A record that reads as a reply goes to the host's
//   door for one, any other to the host's door for a record that is none,
//   with the slot it was asked for and nothing of the record. Then its
//   deletion is owed. Nothing of a record is kept here after that.
//
// Fail closed: a read that does not hold ends the hand-overs of that round,
// and what is left of the answer is not read. No door answers, and nothing
// here learns what became of a reply.
//
// Every call is made on the one serial queue handed in, by the offer flow
// alone. No lock is held here and nothing is waited for. The two doors are
// reached through the value the flow and the status desk share. It holds no
// slot, label, context or session of its own, and runs nothing a stop runs.

/// What the rounds did, one closed code each.
enum ReplyRoundLine: String, CaseIterable, Sendable {
    /// A record that reads as a reply was handed to the host.
    case replyHandedOn
    /// The host was told of a record that does not read as one.
    case notAReply
    /// The hand-overs ended: a stop was asked since the round began.
    case overtaken
    /// The hand-overs ended: the stopped fact is set.
    case stopInForce
    /// iCloud asked for a pause.
    case paused

    var code: String { "reply.round." + rawValue }
}

final class ReplyRounds: @unchecked Sendable {
    /// How long after the last round began the next one is due, by the age
    /// of the newest published slot's mint: each row for an age under its
    /// own, the last interval for every other.
    static let intervals: [(under: Duration, every: Duration)] = [(.seconds(120), .milliseconds(2_500)), (.seconds(600), .seconds(10))]
    static let lastInterval: Duration = .seconds(60)

    private let doors: ReplyOfferDoors
    private let names: ReplyRecordNames
    private let queue: DispatchQueue
    private let clock: @Sendable () -> ReplyClockReading
    private let isStopped: @Sendable () -> Bool
    private let audit: @Sendable (ReplyRoundLine) -> Void

    /// Until when iCloud asked for a pause, on the continuous clock.
    private var pausedUntil: ContinuousClock.Instant?

    /// `queue`: the flow's, for the check that every call comes on it.
    /// `isStopped`: the stopped fact, from any queue.
    init(doors: ReplyOfferDoors, names: ReplyRecordNames, queue: DispatchQueue, clock: @escaping @Sendable () -> ReplyClockReading,
         isStopped: @escaping @Sendable () -> Bool, audit: @escaping @Sendable (ReplyRoundLine) -> Void) {
        self.doors = doors
        self.names = names
        self.queue = queue
        self.clock = clock
        self.isStopped = isStopped
        self.audit = audit
    }

    // MARK: - When a round is due, and what it asks for

    static func interval(at age: Duration) -> Duration {
        intervals.first { age < $0.under }?.every ?? lastInterval
    }

    /// The rhythm now, for the newest published slot, minted at `minted`.
    func interval(sinceMintAt minted: ContinuousClock.Instant) -> Duration {
        dispatchPrecondition(condition: .onQueue(queue))
        return Self.interval(at: minted.duration(to: clock().continuous))
    }

    /// iCloud's pause, as its round came back: from now on.
    func pause(for pause: Duration) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard pause > .zero else { return }
        pausedUntil = clock().continuous + pause
        audit(.paused)
    }

    var isPaused: Bool {
        dispatchPrecondition(condition: .onQueue(queue))
        return pausedUntil.map { clock().continuous < $0 } ?? false
    }

    /// Of the `published` slots, in their order, those whose reply name a
    /// round may ask for.
    func due(_ published: [ReplySlotID]) -> [ReplySlotID] {
        dispatchPrecondition(condition: .onQueue(queue))
        return published.filter { !names.holdsBackReply(of: $0) }
    }

    // MARK: - What a round brought back

    /// The replies of `slots` in a round's answer, one by one and in their
    /// order, for a round begun under the count `stops`.
    func handOver(_ answer: ReplyRoundAnswer, for slots: [ReplySlotID], from stops: Int) {
        dispatchPrecondition(condition: .onQueue(queue))
        for slot in slots { guard handOnReply(slot, in: answer, from: stops) else { return } }
    }

    /// THE hand-over of one reply (pinned whole): the count of every stop;
    /// the stopped fact, last; the record under the slot's reply name, taken
    /// out of the answer and read there; its one door; its deletion owed. In
    /// that order, in one turn. False once a stop was asked or is in force.
    private func handOnReply(_ slot: ReplySlotID, in answer: ReplyRoundAnswer, from stops: Int) -> Bool {
        guard doors.stops?.all == stops else {
            audit(.overtaken)
            return false
        }
        guard !isStopped() else {
            audit(.stopInForce)
            return false
        }
        switch answer.take(slot) {
        case .evidence(let evidence)?:
            doors.host?.receive(evidence)
            audit(.replyHandedOn)
        case .malformed?:
            doors.host?.recordRefused(slot)
            audit(.notAReply)
        case nil:
            return true
        }
        names.replyRead(slot)
        return true
    }
}
