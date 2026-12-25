// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import NapCatWire
import Testing
@testable import NapCat

/// The reply records' seam, held by a test: it keeps every operation it is
/// handed, and the test plays CloudKit's part on each when it chooses.
/// Nothing reaches iCloud.
final class HeldReplyDatabase: ReplyRecordDatabase, @unchecked Sendable {
    private let lock = NSLock()
    private var changes: [CKModifyRecordsOperation] = []
    private var fetches: [CKFetchRecordsOperation] = []

    func submit(_ operation: CKModifyRecordsOperation) { lock.lock(); changes.append(operation); lock.unlock() }
    func submit(_ operation: CKFetchRecordsOperation) { lock.lock(); fetches.append(operation); lock.unlock() }

    var submitted: [CKModifyRecordsOperation] { lock.lock(); defer { lock.unlock() }; return changes }
    var fetched: [CKFetchRecordsOperation] { lock.lock(); defer { lock.unlock() }; return fetches }
}

/// The clocks and the passes asked for later, moved by a test: `advance`
/// runs each pass at its time, in order, on the queue handed in.
final class ReplyFlowTime: @unchecked Sendable {
    private let lock = NSLock()
    private let queue: DispatchQueue
    private let base = ContinuousClock.now
    private let suspendingBase = SuspendingClock.now
    private var elapsed: Duration = .zero
    private var wall: Int
    private var passes: [(at: Duration, pass: @Sendable () -> Void)] = []

    init(queue: DispatchQueue, wall: Int = 1_800_000_000) {
        self.queue = queue
        self.wall = wall
    }

    var reading: ReplyClockReading {
        lock.lock()
        defer { lock.unlock() }
        return ReplyClockReading(wall: wall + Int(elapsed.components.seconds), continuous: base + elapsed, suspending: suspendingBase + elapsed)
    }

    func after(_ wait: Duration, _ pass: @escaping @Sendable () -> Void) {
        lock.lock()
        passes.append((elapsed + max(wait, .zero), pass))
        lock.unlock()
    }

    /// Sets the wall clock alone forward (or back).
    func setWall(by seconds: Int) { lock.lock(); wall += seconds; lock.unlock() }

    /// The clocks run on with no pass run: the Mac slept.
    func sleep(_ wait: Duration) { lock.lock(); elapsed += wait; lock.unlock() }

    var waiting: Int { lock.lock(); defer { lock.unlock() }; return passes.count }

    func advance(_ wait: Duration) {
        lock.lock()
        let end = elapsed + wait
        lock.unlock()
        while let pass = next(by: end) { queue.sync { pass() } }
        lock.lock()
        elapsed = max(elapsed, end)
        lock.unlock()
    }

    /// The next pass asked for comes before its time: no clock moves.
    func early() {
        lock.lock()
        let next: Int? = passes.indices.min { passes[$0].at < passes[$1].at }
        let pass: (@Sendable () -> Void)? = next.map { passes.remove(at: $0).pass }
        lock.unlock()
        queue.sync { pass?() }
    }

    private func next(by end: Duration) -> (@Sendable () -> Void)? {
        lock.lock()
        defer { lock.unlock() }
        guard let index = passes.indices.min(by: { passes[$0].at < passes[$1].at }), passes[index].at <= end else { return nil }
        let (at, pass) = passes.remove(at: index)
        elapsed = max(elapsed, at)
        return pass
    }
}

/// F4 replies: the remembered reply record names (#388), over a held
/// database, clocks and passes the tests move, and a stored value kept in
/// memory: what is remembered and when it is let go, each deletion's names
/// and time, one deletion out at a time, the waits, a read reply's name held
/// back (#395), and the launch's sweep. No preferences, no container,
/// nothing leaves the process.
@Suite struct ReplyRecordNamesTests {
    static let first = ReplySlotID(hex: "0123456789abcdeffedcba9876543210")!
    static let second = ReplySlotID(hex: "00000000000000000000000000000abc")!

    final class World: @unchecked Sendable {
        let queue = DispatchQueue(label: "reply-record-names-tests")
        let time: ReplyFlowTime
        let database = HeldReplyDatabase()
        private let keptValues = ApprovalsInbox<[String]>()
        private let toldNumbers = ApprovalsInbox<Int>()
        private(set) var names: ReplyRecordNames!

        init(stored: Any? = nil) {
            let time = ReplyFlowTime(queue: queue)
            let kept = keptValues
            let told = toldNumbers
            self.time = time
            names = ReplyRecordNames(stored: stored, database: database, queue: queue, clock: { time.reading },
                                     after: { time.after($0, $1) }, keep: { kept.put($0) }, stillKept: { told.put($0) })
        }

        /// Every value written, in order.
        var kept: [[String]] { keptValues.all }

        /// Every number of slots still kept the store told, in order.
        var told: [Int] { toldNumbers.all }

        func on(_ step: (ReplyRecordNames) -> Void) { queue.sync { step(names) } }

        /// The record names of each deletion submitted, in order.
        var deletions: [[String]] { database.submitted.map { ($0.recordIDsToDelete ?? []).map(\.recordName) } }

        /// CloudKit's part on the `index`th deletion, then every step it led to.
        func answer(_ index: Int, _ steps: [ModifyOperationScript.Step]) {
            ModifyOperationScript(steps).run(on: database.submitted[index])
            queue.sync {}
        }

        func confirm(_ index: Int) { answer(index, deletions[index].indices.map { .deleted($0) } + [.batchSucceeded]) }
        func fail(_ index: Int) { answer(index, [.batchFailed(ModifyOperationScript.ck(.networkFailure))]) }
    }

    static func reply(_ slot: ReplySlotID) -> [String] { [slot.hex + "-reply"] }
    static func offerAndReply(_ slot: ReplySlotID) -> [String] { [slot.hex, slot.hex + "-reply"] }
    static func allThree(_ slot: ReplySlotID) -> [String] { offerAndReply(slot) + [slot.hex + "-status"] }

    /// The values written when the first slot is remembered, and when it is
    /// then let go.
    static let firstKept: [[String]] = [[first.hex]]
    static let firstLetGo: [[String]] = [[first.hex], []]

    // MARK: Remembering

    /// A minted slot is in the stored value before `add` returns, each
    /// once, oldest first; nothing is deleted or fetched on its account.
    @Test func aSlotIsKeptBeforeItsOfferCouldBeSubmitted() {
        let world = World()
        world.on { names in
            names.add(Self.first, expires: 1_800_000_600)
            #expect(world.kept == Self.firstKept, "written before the call returns")
            names.add(Self.second, expires: 1_800_000_600)
            names.add(Self.first, expires: 1_800_000_900)
        }
        let each: [[String]] = [[Self.first.hex], [Self.first.hex, Self.second.hex]]
        #expect(world.kept == each, "a known slot is not written again")
        #expect(world.deletions.isEmpty && world.database.fetched.isEmpty)
    }

    /// 600 s after its `expires`, not sooner, a slot's three names are
    /// deleted, each on its own; confirmed, the slot leaves the stored
    /// value, and nothing more is asked for it.
    @Test func theThreeNamesAreDeletedTenMinutesAfterTheEnd() {
        let world = World()
        world.on { $0.add(Self.first, expires: 1_800_000_598) }
        world.time.advance(.seconds(1_197))
        #expect(world.deletions.isEmpty, "599 s after the end")
        world.time.advance(.seconds(1))
        #expect(world.deletions == [Self.allThree(Self.first)])
        #expect(world.database.submitted.first?.isAtomic == false && world.database.submitted.first?.recordsToSave?.isEmpty ?? true)
        #expect(world.kept == Self.firstKept, "not let go before it is confirmed")
        world.confirm(0)
        #expect(world.kept == Self.firstLetGo)
        world.time.advance(.seconds(100_000))
        #expect(world.deletions.count == 1 && world.kept.count == 2 && world.time.waiting == 0)
    }

    // MARK: End marks

    /// At a slot's end its offer's and its reply's names are deleted at
    /// once, and not its status's. Confirmed, the slot still stands in the
    /// stored value; 600 s after its `expires` all three names are deleted,
    /// the first two again, and that confirmation lets it go.
    @Test func anEndMarkDeletesTheOfferAndTheReplyAndForgetsNothing() {
        let world = World()
        world.on { names in
            names.add(Self.first, expires: 1_800_000_600)
            names.ended(Self.first)
        }
        #expect(world.deletions == [Self.offerAndReply(Self.first)], "at once, by its own two names")
        world.confirm(0)
        #expect(world.kept == Self.firstKept, "a deletion confirmed at an end mark forgets nothing")
        world.time.advance(.seconds(1_199))
        #expect(world.deletions.count == 1)
        world.time.advance(.seconds(1))
        #expect(world.deletions == [Self.offerAndReply(Self.first), Self.allThree(Self.first)])
        world.confirm(1)
        #expect(world.kept == Self.firstLetGo)
    }

    /// Each end mark gets a deletion submitted after it, though one made
    /// before it is out or confirmed; the older one's answer sends the
    /// newer.
    // AMENDED (#395, deliberate): one deletion is out at a time, so the
    // second goes out when the first has answered (was: at once).
    @Test func eachEndMarkIsFollowedByADeletion() {
        let world = World()
        world.on { names in
            names.add(Self.first, expires: 1_800_000_600)
            names.ended(Self.first)
            names.ended(Self.first)
        }
        #expect(world.deletions == [Self.offerAndReply(Self.first)])
        world.fail(0)
        #expect(world.deletions == [Self.offerAndReply(Self.first), Self.offerAndReply(Self.first)])
        world.confirm(1)
        world.time.advance(.seconds(1_000))
        #expect(world.deletions.count == 2, "the older one is not made again")
        world.on { $0.ended(Self.first) }
        #expect(world.deletions.count == 3)
        #expect(world.kept == Self.firstKept)
    }

    /// An end mark of a slot not remembered deletes nothing: no offer of
    /// it was submitted. Nor does one of a slot only the stored value
    /// names, before the sweep has taken it.
    @Test func anEndMarkOfASlotNotRememberedDeletesNothing() {
        let world = World(stored: [Self.second.hex])
        world.on { names in
            names.ended(Self.first)
            names.ended(Self.second)
        }
        #expect(world.deletions.isEmpty && world.kept.isEmpty)
    }

    // MARK: Not confirmed

    /// A deletion that is not confirmed is made again 10, 30 and 90 s after
    /// each answer, with the same names, then every 600 s: one at an end
    /// mark, and the one 600 s after the end, with which the slot stays in
    /// the stored value for as long as it fails.
    // AMENDED (#395, deliberate): the fourth wait and each after it is 600 s
    // (was: no fifth try, and the slot left to the next launch).
    @Test func aDeletionIsMadeAgainAfterThreeWaitsAndThenEveryTenMinutes() {
        for isAtEnd in [true, false] {
            let names: [String] = isAtEnd ? Self.offerAndReply(Self.first) : Self.allThree(Self.first)
            let world = World()
            world.on { $0.add(Self.first, expires: isAtEnd ? 1_800_100_000 : 1_800_000_600) }
            if isAtEnd { world.on { $0.ended(Self.first) } } else { world.time.advance(.seconds(1_200)) }
            #expect(world.deletions == [names])
            var made = 1
            for wait in [10, 30, 90, 600, 600] {
                world.fail(made - 1)
                world.time.advance(.seconds(wait - 1))
                #expect(world.deletions.count == made, "not before \(wait) s")
                world.time.advance(.seconds(1))
                made += 1
                #expect(world.deletions.count == made && world.deletions.last == names, "after \(wait) s")
            }
            #expect(world.kept == Self.firstKept, "the slot stays in the stored value")
        }
    }

    /// Nothing owed is dropped: after ten failures a last deletion is still
    /// owed. When a slot is next remembered it is made at once, and,
    /// confirmed then, it lets its slot go and that is told once.
    @Test func nothingOwedIsDroppedAndANewSlotBringsItForward() {
        let world = World()
        world.on { $0.add(Self.first, expires: 1_800_000_600) }
        world.time.advance(.seconds(1_200))
        for wait in [10, 30, 90, 600, 600, 600, 600, 600, 600, 600] {
            world.fail(world.deletions.count - 1)
            #expect(world.time.waiting == 1, "asked for again")
            world.time.advance(.seconds(wait))
        }
        #expect(world.deletions.count == 11 && world.deletions.allSatisfy { $0 == Self.allThree(Self.first) })
        world.fail(10)
        world.time.advance(.seconds(100))
        #expect(world.deletions.count == 11, "inside its wait")
        world.on { $0.add(Self.second, expires: world.time.reading.wall + 600) }
        #expect(world.deletions.count == 12 && world.deletions.last == Self.allThree(Self.first), "at once")
        world.confirm(11)
        let kept: [[String]] = [[Self.first.hex], [Self.first.hex, Self.second.hex], [Self.second.hex]]
        #expect(world.kept == kept && world.told == [1], "let go, and told once: \(world.kept) \(world.told)")
        world.time.advance(.seconds(1_100))
        #expect(world.deletions.count == 12, "nothing more is owed for it")
    }

    /// A new slot brings forward only a deletion past its 90 s: one that
    /// waits its 10, its 30 or its 90 s goes at its own time.
    @Test func aNewSlotBringsNoShortWaitForward() {
        for tries in 1...3 {
            let world = World()
            world.on { names in
                names.add(Self.first, expires: 1_800_100_000)
                names.ended(Self.first)
            }
            let waits: [Int] = [10, 30, 90]
            for wait in waits.prefix(tries - 1) {
                world.fail(world.deletions.count - 1)
                world.time.advance(.seconds(wait))
            }
            world.fail(tries - 1)
            world.on { $0.add(Self.second, expires: 1_800_100_000) }
            world.time.advance(.seconds(waits[tries - 1] - 1))
            #expect(world.deletions.count == tries, "\(waits[tries - 1]) s")
            world.time.advance(.seconds(1))
            #expect(world.deletions.count == tries + 1, "\(waits[tries - 1]) s")
        }
    }

    // MARK: One at a time

    /// Three deletions due together go out one by one, in the order they
    /// were owed, each when the one before has answered, confirmed or not.
    /// While one is out no pass is asked for on account of the others: they
    /// are due already, and the answer sends the next.
    @Test func oneDeletionIsOutAtATime() {
        let world = World()
        let slots: [ReplySlotID] = ReplyRecordGuardTests.slots(3)
        world.on { names in
            for slot in slots { names.add(slot, expires: 1_800_000_600) }
        }
        #expect(world.time.waiting == 1, "for the last deletions alone")
        world.on { names in
            for slot in slots { names.ended(slot) }
        }
        #expect(world.time.waiting == 1, "no pass for a deletion that is due")
        #expect(world.deletions == [Self.offerAndReply(slots[0])])
        world.time.advance(.seconds(60))
        #expect(world.deletions.count == 1, "however long it is out")
        world.fail(0)
        #expect(world.deletions == slots.prefix(2).map(Self.offerAndReply), "the next, though the first is not confirmed")
        world.confirm(1)
        #expect(world.deletions == slots.map(Self.offerAndReply))
        world.confirm(2)
        #expect(world.deletions.count == 3)
        world.time.advance(.seconds(10))
        #expect(world.deletions.count == 4 && world.deletions.last == Self.offerAndReply(slots[0]), "the first, made again")
    }

    /// An end mark takes the place of a deletion that is out: that one's
    /// answer still sends the next, once, whatever it says.
    @Test func aReplacedDeletionsAnswerSendsTheNext() {
        for isConfirmed in [true, false] {
            let world = World()
            world.on { names in
                names.add(Self.first, expires: 1_800_100_000)
                names.replyRead(Self.first)
                names.ended(Self.first)
            }
            #expect(world.deletions == [Self.reply(Self.first)], "one is out")
            if isConfirmed { world.confirm(0) } else { world.fail(0) }
            #expect(world.deletions == [Self.reply(Self.first), Self.offerAndReply(Self.first)])
            world.confirm(1)
            world.time.advance(.seconds(3_600))
            #expect(world.deletions.count == 2, "the replaced one is not made again")
        }
    }

    // MARK: A read reply

    /// A read reply's deletion names the reply's name alone and is due in
    /// the call. From that call on the name is held back, until a deletion
    /// that names it is confirmed: one that is not is made again after 10,
    /// 30 and 90 s and then every 600 s, and the name stays held back. Its
    /// confirmation forgets nothing and tells nothing.
    @Test func aReadRepliesNameIsHeldBackUntilItIsConfirmedDeleted() {
        let world = World()
        func isHeldBack(_ slot: ReplySlotID) -> Bool { world.queue.sync { world.names.holdsBackReply(of: slot) } }
        world.on { names in
            names.add(Self.first, expires: 1_800_100_000)
            names.add(Self.second, expires: 1_800_100_000)
        }
        #expect(!isHeldBack(Self.first) && !isHeldBack(Self.second), "a remembered slot's is not")
        world.on { names in
            names.replyRead(Self.first)
            #expect(names.holdsBackReply(of: Self.first), "from the call on")
        }
        #expect(world.deletions == [Self.reply(Self.first)] && !isHeldBack(Self.second), "its own slot's alone")
        for wait in [10, 30, 90, 600, 600] {
            world.fail(world.deletions.count - 1)
            let made: Int = world.deletions.count
            world.time.advance(.seconds(wait - 1))
            #expect(world.deletions.count == made && isHeldBack(Self.first), "inside \(wait) s")
            world.time.advance(.seconds(1))
            #expect(world.deletions.count == made + 1 && world.deletions.last == Self.reply(Self.first), "after \(wait) s")
            #expect(isHeldBack(Self.first), "made again, not confirmed")
        }
        let kept: [[String]] = world.kept
        world.confirm(5)
        #expect(!isHeldBack(Self.first))
        #expect(world.kept == kept && world.told.isEmpty, "nothing is forgotten")
        // An end mark takes the read reply's place and holds the name too.
        world.on { names in
            names.replyRead(Self.first)
            names.ended(Self.first)
        }
        world.confirm(6)
        #expect(world.deletions.last == Self.offerAndReply(Self.first) && isHeldBack(Self.first))
        world.confirm(7)
        #expect(!isHeldBack(Self.first) && world.deletions.count == 8)
    }

    /// The last deletion lets the slot go only when every one of its three
    /// names is deleted or already gone.
    @Test func aSlotIsLetGoOnlyWhenEveryNameIsGone() {
        let ck = { (code: CKError.Code) in ModifyOperationScript.ck(code) }
        let rows: [(String, [ModifyOperationScript.Step], Bool)] = [
            ("all three already gone", [.deleteFailed(0, ck(.unknownItem)), .deleteFailed(1, ck(.unknownItem)),
                                        .deleteFailed(2, ck(.unknownItem)), .batchFailed(ck(.partialFailure))], true),
            ("two already gone", [.deleteFailed(0, ck(.unknownItem)), .deleteFailed(1, ck(.unknownItem)), .deleted(2), .batchSucceeded], true),
            ("one refused", [.deleted(0), .deleted(1), .deleteFailed(2, ck(.serviceUnavailable)), .batchSucceeded], false),
            ("one unanswered", [.deleted(0), .deleted(1), .batchSucceeded], false),
            ("none answered", [.batchSucceeded], false),
        ]
        for (name, steps, isGone) in rows {
            let world = World()
            world.on { $0.add(Self.first, expires: 1_800_000_600) }
            world.time.advance(.seconds(1_200))
            world.answer(0, steps)
            let expected: [[String]] = isGone ? Self.firstLetGo : Self.firstKept
            #expect(world.kept == expected, "\(name)")
            world.time.advance(.seconds(10))
            #expect(world.deletions.count == (isGone ? 1 : 2), "\(name): made again only when not confirmed")
        }
    }

    /// The times run on the continuous clock: a wall clock set forward or
    /// back moves no deletion; and after a sleep with no pass run, asking
    /// for what is owed submits what fell due meanwhile.
    @Test func theTimesRunOnTheContinuousClock() {
        for shift in [-7_200, 7_200] {
            let world = World()
            world.on { $0.add(Self.first, expires: 1_800_000_600) }
            world.time.setWall(by: shift)
            world.time.advance(.seconds(1_199))
            #expect(world.deletions.isEmpty, "the wall clock set by \(shift) s")
            world.time.advance(.seconds(1))
            #expect(world.deletions == [Self.allThree(Self.first)], "the wall clock set by \(shift) s")
        }
        let slept = World()
        slept.on { $0.add(Self.first, expires: 1_800_000_600) }
        slept.time.sleep(.seconds(1_100))
        slept.on { $0.deleteOwed() }
        #expect(slept.deletions.isEmpty, "not due yet")
        slept.time.sleep(.seconds(20_000))
        slept.on { names in
            names.deleteOwed()
            names.deleteOwed()
        }
        #expect(slept.deletions == [Self.allThree(Self.first)], "due, once")
        // A slot whose end already passed is held from now.
        let late = World()
        late.on { $0.add(Self.first, expires: 1_799_999_000) }
        late.time.advance(.seconds(599))
        #expect(late.deletions.isEmpty)
        late.time.advance(.seconds(1))
        #expect(late.deletions.count == 1)
    }

    /// The passes asked for do not pile up: one waits for each time still
    /// wanted, none while one deletion is out and the others are due, and
    /// none once nothing is owed.
    // AMENDED (#395, deliberate): one deletion is out at a time, so each
    // next one goes when the one before is confirmed (was: at its own time).
    @Test func thePassesDoNotPileUp() {
        let world = World()
        let slots: [ReplySlotID] = ReplyRecordGuardTests.slots(6)
        for slot in slots {
            world.on { $0.add(slot, expires: world.time.reading.wall + 600) }
            world.time.advance(.seconds(30))
        }
        #expect(world.time.waiting == 1)
        world.time.advance(.seconds(1_200))
        #expect(world.deletions == [Self.allThree(slots[0])] && world.time.waiting == 0, "one out, the others due")
        for index in slots.indices { world.confirm(index) }
        #expect(world.deletions == slots.map(Self.allThree), "oldest first")
        #expect(world.kept.last == [] && world.time.waiting == 0)
    }

    // MARK: The number still kept

    /// The store tells how many slots it still keeps once for each slot it
    /// lets go, when that slot's last deletion is confirmed. It tells
    /// nothing at the sweep's first confirmation, at an end mark's, or when
    /// the last deletion is not confirmed.
    // AMENDED (#395, deliberate): the fourth deletion follows the third
    // one's answer (was: the two last ones out together).
    @Test func theNumberStillKeptIsToldOnceForEachSlotLetGo() {
        let world = World(stored: [Self.first.hex])
        world.on { $0.sweep() }
        world.confirm(0)
        #expect(world.told.isEmpty, "the sweep's first deletion, confirmed")
        world.on { names in
            names.add(Self.second, expires: 1_800_000_600)
            names.ended(Self.second)
        }
        world.confirm(1)
        #expect(world.told.isEmpty, "an end mark's deletion, confirmed")
        world.time.advance(.seconds(1_200))
        let made: [[String]] = [Self.allThree(Self.first), Self.offerAndReply(Self.second), Self.allThree(Self.first), Self.allThree(Self.second)]
        #expect(world.deletions == Array(made.prefix(3)), "the first slot's last deletion is out")
        world.fail(2)
        #expect(world.deletions == made, "and then the second's")
        #expect(world.told.isEmpty, "a last deletion, not confirmed")
        world.confirm(3)
        #expect(world.told == [1], "the second slot let go, the first still kept")
        world.time.advance(.seconds(10))
        world.confirm(4)
        #expect(world.told == [1, 0], "and the first")
    }

    // MARK: The launch's sweep

    /// The sweep takes every slot the stored value names, by its three
    /// names, and asks nothing first: it is handed no switch. The deletions
    /// are owed at once and go out one at a time. A confirmation then forgets
    /// nothing. The same three names are deleted once more 1,200 s after the
    /// sweep began and not sooner, and that confirmation lets the slot go;
    /// one not confirmed stays.
    // AMENDED (#395, deliberate): the second slot's deletion follows the
    // first one's answer, both times (was: both out together).
    @Test func theSweepDeletesEveryStoredSlotAtOnceAndOnceMore() {
        let world = World(stored: [Self.first.hex, Self.second.hex])
        world.on { $0.sweep() }
        #expect(world.deletions == [Self.allThree(Self.first)])
        #expect(world.database.fetched.isEmpty, "nothing is fetched first")
        world.confirm(0)
        #expect(world.deletions == [Self.allThree(Self.first), Self.allThree(Self.second)])
        world.confirm(1)
        #expect(world.kept.isEmpty, "every slot is still in the stored value, as it was")
        world.time.advance(.seconds(1_199))
        #expect(world.deletions.count == 2, "not sooner than 1,200 s")
        world.time.advance(.seconds(1))
        let twice: [[String]] = [Self.allThree(Self.first), Self.allThree(Self.second), Self.allThree(Self.first), Self.allThree(Self.second)]
        #expect(world.deletions == Array(twice.prefix(3)))
        let secondKept: [[String]] = [[Self.second.hex]]
        let secondLetGo: [[String]] = [[Self.second.hex], []]
        world.confirm(2)
        #expect(world.deletions == twice)
        #expect(world.kept == secondKept)
        world.fail(3)
        world.time.advance(.seconds(10))
        #expect(world.deletions.count == 5 && world.kept == secondKept, "made again; the slot stays")
        world.confirm(4)
        #expect(world.kept == secondLetGo)
    }

    /// The life a slot found at launch is given is the table's own cap, so
    /// no slot of an earlier run ends later than it is held.
    @Test func aSlotFoundAtLaunchIsGivenTheTablesLongestLife() {
        #expect(ReplyRecordNames.foundLifeSeconds == ReplySlotTable.lifetimeCapSeconds)
        #expect(ReplyRecordNames.graceSeconds == 600 && ReplyRecordNames.retryWaits == [.seconds(10), .seconds(30), .seconds(90)])
    }

    /// The sweep runs once, and with nothing stored it deletes, fetches and
    /// writes nothing.
    @Test func theSweepRunsOnceAndWithNothingStoredDoesNothing() {
        let world = World(stored: [Self.first.hex])
        world.on { names in
            names.sweep()
            names.sweep()
        }
        #expect(world.deletions.count == 1)
        for stored: Any? in [nil, [String]()] {
            let empty = World(stored: stored)
            empty.on { $0.sweep() }
            #expect(empty.deletions.isEmpty)
            #expect(empty.kept.isEmpty)
            #expect(empty.database.fetched.isEmpty)
            #expect(empty.time.waiting == 0)
        }
    }

    /// A slot remembered before the sweep was asked for: the sweep comes
    /// first, so the write keeps every slot the stored value named.
    @Test func rememberingFirstLosesNoStoredSlot() {
        let world = World(stored: [Self.first.hex])
        world.on { names in
            names.add(Self.second, expires: 1_800_000_600)
            names.sweep()
        }
        let both: [[String]] = [[Self.first.hex, Self.second.hex]]
        #expect(world.kept == both)
        #expect(world.deletions == [Self.allThree(Self.first)])
    }

    /// An entry that is not a slot ID's one spelling names nothing: nothing
    /// is deleted on its account, and it is dropped from the stored value,
    /// where every slot stays.
    @Test func anEntryOfAnotherSpellingIsDropped() {
        let bad = [Self.second.hex.uppercased(), String(Self.second.hex.dropLast()), Self.second.hex + "0", Self.second.hex + "-status",
                   "0x" + Self.second.hex.dropFirst(2), " " + Self.second.hex.dropFirst(), String(repeating: "0", count: 32), "remote-stop", ""]
        for entry in bad {
            #expect(ReplyRecordNames.reading([entry]).named.isEmpty, "'\(entry)'")
        }
        let world = World(stored: bad + [Self.first.hex, Self.first.hex])
        world.on { $0.sweep() }
        #expect(world.deletions == [Self.allThree(Self.first)])
        #expect(world.kept == Self.firstKept)
    }

    /// A stored value of any other shape names nothing: nothing is deleted,
    /// and an empty list takes its place.
    @Test func aStoredValueOfAnotherShapeNamesNothing() {
        let shapes: [(String, Any)] = [
            ("a string", Self.first.hex), ("a dictionary", [Self.first.hex: 1_800_000_600]), ("data", Data(Self.first.hex.utf8)),
            ("a number", 1), ("a list with a number in it", [Self.first.hex, 1] as [Any]), ("a list of lists", [[Self.first.hex]]),
            ("a dictionary of a list", ["slots": [Self.first.hex]]),
        ]
        for (name, stored) in shapes {
            let read = ReplyRecordNames.reading(stored)
            #expect(read.named.isEmpty && !read.isExact, "\(name)")
            let world = World(stored: stored)
            world.on { $0.sweep() }
            let emptied: [[String]] = [[]]
            #expect(world.deletions.isEmpty && world.kept == emptied, "\(name)")
        }
        // As a preferences store hands a list back.
        let bridged = NSArray(array: [Self.first.hex as NSString, Self.second.hex as NSString])
        #expect(ReplyRecordNames.reading(bridged).named == [Self.first, Self.second] && ReplyRecordNames.reading(bridged).isExact)
        #expect(ReplyRecordNames.reading(nil).named.isEmpty && ReplyRecordNames.reading(nil).isExact)
    }

    // MARK: The pass later

    /// The production pass runs on the queue handed in, after its wait.
    @Test func aPassLaterRunsOnTheQueue() async {
        let queue = DispatchQueue(label: "reply-flow-timer-tests")
        let key = DispatchSpecificKey<Bool>()
        queue.setSpecific(key: key, value: true)
        let asked = ContinuousClock.now
        let onQueue: Bool = await withCheckedContinuation { continuation in
            ReplyFlowTimer.on(queue)(.milliseconds(50)) { continuation.resume(returning: DispatchQueue.getSpecific(key: key) == true) }
        }
        #expect(onQueue && asked.duration(to: .now) >= .milliseconds(45))
    }
}
