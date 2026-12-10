// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat
@testable import NapCatWire

/// A paired-key item whose reads the test can hold (#316): a read takes its
/// answer from the in-memory item as it starts, then, while held, waits
/// until the test releases it, or until its own safety bound. Every call is
/// counted, with how many reads were under way at once and where each call
/// ran; a write or a deletion goes to the in-memory item at once. Never the
/// keychain.
final class HeldItemStore: TopicStore, @unchecked Sendable {
    /// A held read's own bound: far past every row's ceiling, so a row that
    /// waits on it fails by the clock first, and nothing waits forever.
    static let safetySeconds: Double = 30

    /// Where one call ran.
    struct Place: Equatable, Sendable {
        let call: String
        let onMain: Bool
        /// On a queue marked with `mark`.
        let onMarked: Bool
    }

    let inner: FakeTopicStore
    let mark = QueueMark()
    private let lock = NSLock()
    private var holding = false
    private var gates: [DispatchSemaphore] = []
    private var startedReads = 0
    private var inside = 0
    private var mostInside = 0
    private var places: [Place] = []
    private var pause: UInt32 = 0
    private var observer: (@Sendable (String) -> Void)?

    init(_ inner: FakeTopicStore = FakeTopicStore()) { self.inner = inner }

    /// Every read that starts from now on waits until `release()`.
    func hold() { locked { holding = true } }

    /// Every held read returns; later reads answer at once.
    func release() {
        let open: [DispatchSemaphore] = locked {
            holding = false
            defer { gates.removeAll() }
            return gates
        }
        for gate in open { gate.signal() }
    }

    /// Each read stays inside this long (so reads made at once overlap).
    func setPause(microseconds: UInt32) { locked { pause = microseconds } }

    /// Called with "read", "write" or "delete" as each call starts, on the
    /// caller's thread.
    func setObserver(_ handler: (@Sendable (String) -> Void)?) { locked { observer = handler } }

    var started: Int { locked { startedReads } }
    var mostAtOnce: Int { locked { mostInside } }
    var calls: [Place] { locked { places } }

    /// Waits, a bounded time, until `count` reads have started.
    func waitForStarted(_ count: Int, within seconds: Double) -> Bool {
        let deadline = DispatchTime.now() + seconds
        while DispatchTime.now() < deadline {
            if started >= count { return true }
            usleep(2_000)
        }
        return started >= count
    }

    /// The item's answer is taken first, so a read counted as started has
    /// its answer already.
    func read() -> TopicStoreRead {
        let place = Place(call: "read", onMain: Thread.isMainThread, onMarked: mark.isCurrent)
        let answer: TopicStoreRead = inner.read()
        let (gate, wait, notify): (DispatchSemaphore?, UInt32, (@Sendable (String) -> Void)?) = locked {
            startedReads += 1
            inside += 1
            mostInside = max(mostInside, inside)
            places.append(place)
            guard holding else { return (nil, pause, observer) }
            let gate = DispatchSemaphore(value: 0)
            gates.append(gate)
            return (gate, pause, observer)
        }
        notify?("read")
        if wait > 0 { usleep(wait) }
        if let gate { _ = gate.wait(timeout: .now() + Self.safetySeconds) }
        locked { inside -= 1 }
        return answer
    }

    func write(_ text: String) -> Bool {
        note("write")
        return inner.write(text)
    }

    func delete() -> Bool {
        note("delete")
        return inner.delete()
    }

    private func note(_ call: String) {
        let place = Place(call: call, onMain: Thread.isMainThread, onMarked: mark.isCurrent)
        let notify: (@Sendable (String) -> Void)? = locked {
            places.append(place)
            return observer
        }
        notify?(call)
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

/// The rows' clock and their one ceiling (#316). Elapsed time is read on the
/// monotonic clock; a lower bound is the injected deadline exactly; an upper
/// bound is the ceiling, far below a held read's safety bound.
enum DeadlineRows {
    /// Every upper bound.
    static let ceiling: Double = 10
    static var unanswered: TopicStoreRead { .failed(status: KeychainReadDeadline.unansweredStatus) }

    static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    static func nanoseconds(_ seconds: Double) -> UInt64 { UInt64(seconds * 1_000_000_000) }
    static func since(_ start: UInt64) -> UInt64 { now() - start }

    /// Runs `body` on a labelled test queue of its own (never a shared queue
    /// or the cooperative pool), marked with `mark` when given; its result
    /// arrives in the inbox returned, to be taken with a bounded wait.
    static func onTestQueue<Value>(_ label: String, mark: QueueMark? = nil,
                                   _ body: @escaping @Sendable () -> Value) -> ApprovalsInbox<Value> {
        let queue = DispatchQueue(label: "test.keychain-deadline." + label)
        mark?.mark(queue)
        let inbox = ApprovalsInbox<Value>()
        queue.async { inbox.put(body()) }
        return inbox
    }

    /// Reads `store` until an answer is not the unanswered failure, a
    /// bounded time (the ceiling); that answer, or nil.
    static func firstAnswered(_ store: KeychainReadDeadline) -> TopicStoreRead? {
        let start = now()
        while since(start) < nanoseconds(ceiling) {
            let answer = store.read()
            if answer != unanswered { return answer }
            usleep(5_000)
        }
        return nil
    }
}

/// #316: the read deadline over a held item. The wrapped read is made on the
/// deadline's own queue, one at a time; an answer within the deadline passes
/// unchanged; a read not answered in time is a refused read, and while it is
/// out every other read is refused at once and starts nothing; its late
/// answer is dropped and the next read asks again; a call given up before
/// its turn never reads; writes and deletions go straight through.
struct KeychainReadDeadlineTests {
    typealias Rows = DeadlineRows

    /// Answers pass unchanged, one wrapped read a call, made off the calling
    /// thread and off the main thread.
    @MainActor
    @Test func answersPassUnchangedAndAreReadOnTheDeadlinesOwnQueue() throws {
        let held = HeldItemStore(FakeTopicStore("napcat-a"))
        let deadline = KeychainReadDeadline(held, seconds: 2)
        #expect(deadline.read() == .found("napcat-a"))
        held.inner.replaceValue(nil)
        #expect(deadline.read() == .notFound)
        held.inner.setReadAnswer(.failed(status: -25_293))
        #expect(deadline.read() == .failed(status: -25_293))
        #expect(held.started == 3, "one wrapped read a call")
        #expect(held.calls.allSatisfy { !$0.onMain }, "the main thread called; the read was made elsewhere")
        let answer: TopicStoreRead? = Rows.onTestQueue("caller", mark: held.mark) { deadline.read() }.next(within: Rows.ceiling)
        #expect(answer == .failed(status: -25_293))
        #expect(held.started == 4 && held.calls.last == HeldItemStore.Place(call: "read", onMain: false, onMarked: false),
                "a test queue called; the read was made elsewhere")
    }

    /// No answer in time: a refused read, never "no item", once the
    /// deadline has passed and well under the ceiling; one read started.
    @Test func aReadNotAnsweredInTimeIsARefusedRead() throws {
        let held = HeldItemStore(FakeTopicStore("napcat-a"))
        held.hold()
        defer { held.release() }
        let deadline = KeychainReadDeadline(held, seconds: 0.2)
        let start: UInt64 = Rows.now()
        let answer: TopicStoreRead? = Rows.onTestQueue("caller") { deadline.read() }.next(within: Rows.ceiling)
        let elapsed: UInt64 = Rows.since(start)
        #expect(answer == .failed(status: KeychainReadDeadline.unansweredStatus))
        #expect(KeychainReadDeadline.unansweredStatus == ETIMEDOUT, "a refused read, by an errno value")
        #expect(elapsed >= Rows.nanoseconds(0.2) && elapsed < Rows.nanoseconds(Rows.ceiling), "\(elapsed) ns")
        #expect(held.started == 1)
    }

    /// While the read is out past its deadline, a hundred more calls are
    /// each refused at once: no read starts, and all of them together take
    /// less than one deadline.
    @Test func whileARefusedReadIsOutEveryReadIsRefusedAtOnce() throws {
        let held = HeldItemStore(FakeTopicStore("napcat-a"))
        held.hold()
        defer { held.release() }
        let deadline = KeychainReadDeadline(held, seconds: 2)
        let first: TopicStoreRead? = Rows.onTestQueue("first") { deadline.read() }.next(within: Rows.ceiling)
        #expect(first == Rows.unanswered)
        let burst = Rows.onTestQueue("burst") { () -> (answers: [TopicStoreRead], elapsed: UInt64) in
            let start: UInt64 = Rows.now()
            var answers: [TopicStoreRead] = []
            for _ in 0..<100 {
                answers.append(deadline.read())
                if Rows.since(start) >= Rows.nanoseconds(2) { break }
            }
            return (answers, Rows.since(start))
        }.next(within: Rows.ceiling)
        let result = try #require(burst, "the hundred calls returned")
        #expect(result.answers.count == 100 && result.answers.allSatisfy { $0 == Rows.unanswered })
        #expect(result.elapsed < Rows.nanoseconds(2), "\(result.elapsed) ns for all hundred")
        #expect(held.started == 1, "none of them started a read")
    }

    /// The late answer is dropped: the held read took the item as it was;
    /// the item changes; released, the first answer that is not refused is
    /// the item as it is now, from a fresh read.
    @Test func aLateAnswerIsDroppedAndTheNextReadIsFresh() throws {
        let held = HeldItemStore(FakeTopicStore("napcat-a"))
        held.hold()
        defer { held.release() }
        let deadline = KeychainReadDeadline(held, seconds: 0.2)
        let first: TopicStoreRead? = Rows.onTestQueue("caller") { deadline.read() }.next(within: Rows.ceiling)
        #expect(first == Rows.unanswered)
        held.inner.replaceValue("napcat-b")
        held.release()
        #expect(Rows.firstAnswered(deadline) == .found("napcat-b"), "never the late answer")
        #expect(held.started == 2)
    }

    /// Two callers at once over a healthy item: every answer is the stored
    /// one, and the wrapped reads never overlap.
    @Test func twoCallersAtOnceAreReadOneAtATime() throws {
        let held = HeldItemStore(FakeTopicStore("napcat-a"))
        held.setPause(microseconds: 300)
        let deadline = KeychainReadDeadline(held, seconds: 2)
        let one = Rows.onTestQueue("one") { (0..<200).map { _ in deadline.read() } }
        let two = Rows.onTestQueue("two") { (0..<200).map { _ in deadline.read() } }
        let first: [TopicStoreRead] = try #require(one.next(within: Rows.ceiling))
        let second: [TopicStoreRead] = try #require(two.next(within: Rows.ceiling))
        let answers: [TopicStoreRead] = first + second
        let stored: Bool = answers.allSatisfy { $0 == .found("napcat-a") }
        #expect(answers.count == 400 && stored, "every answer the stored one")
        #expect(held.started == 400)
        #expect(held.mostAtOnce == 1, "one wrapped read at a time")
    }

    /// A call given up before its turn never reads: caller one's read is
    /// held; caller two waits its turn behind it; both give up; released,
    /// the next answer is a fresh read, the second read ever started.
    @Test func aCallGivenUpBeforeItsTurnNeverReads() throws {
        let held = HeldItemStore(FakeTopicStore("napcat-a"))
        held.hold()
        defer { held.release() }
        let deadline = KeychainReadDeadline(held, seconds: 1)
        let timed: @Sendable () -> (TopicStoreRead, UInt64) = {
            let start: UInt64 = Rows.now()
            return (deadline.read(), Rows.since(start))
        }
        let one = Rows.onTestQueue("one", timed)
        #expect(held.waitForStarted(1, within: Rows.ceiling), "caller one's read is out")
        let two = Rows.onTestQueue("two", timed)
        let first = try #require(one.next(within: Rows.ceiling))
        let second = try #require(two.next(within: Rows.ceiling))
        #expect(first.0 == Rows.unanswered && second.0 == Rows.unanswered)
        #expect(second.1 >= Rows.nanoseconds(1), "caller two waited its turn, its whole deadline: \(second.1) ns")
        #expect(held.started == 1)
        held.inner.replaceValue("napcat-b")
        held.release()
        #expect(Rows.firstAnswered(deadline) == .found("napcat-b"))
        #expect(held.started == 2, "caller two's turn read nothing")
    }

    /// A write and a deletion while a read is unanswered: each goes to the
    /// wrapped store on the caller's thread and returns its answer at once.
    @Test func writeAndDeleteGoStraightThroughWhileAReadIsUnanswered() throws {
        let held = HeldItemStore(FakeTopicStore("napcat-a"))
        held.inner.setFailDeletes(true)
        held.hold()
        defer { held.release() }
        let deadline = KeychainReadDeadline(held, seconds: 0.2)
        let reader = Rows.onTestQueue("reader") { deadline.read() }
        #expect(held.waitForStarted(1, within: Rows.ceiling), "a read is out")
        let start: UInt64 = Rows.now()
        let answers = Rows.onTestQueue("writer", mark: held.mark) { (deadline.write("napcat-b"), deadline.delete()) }
            .next(within: Rows.ceiling)
        let elapsed: UInt64 = Rows.since(start)
        let (wrote, deleted) = try #require(answers)
        #expect(wrote && !deleted, "the wrapped store's answers: written, deletion refused")
        #expect(elapsed < Rows.nanoseconds(Rows.ceiling))
        let straight: [HeldItemStore.Place] = [HeldItemStore.Place(call: "write", onMain: false, onMarked: true),
                                               HeldItemStore.Place(call: "delete", onMain: false, onMarked: true)]
        #expect(held.calls.filter { $0.call != "read" } == straight, "on the caller's thread")
        let counts: (Int, Int) = (held.inner.writeCount, held.inner.deleteCount)
        #expect(counts == (1, 1) && held.inner.storedValue == "napcat-b", "the wrapped store saw each call")
        #expect(reader.next(within: Rows.ceiling) == Rows.unanswered)
    }

    /// A queued caller is served when the read ahead returns in time: its
    /// own fresh answer, inside its deadline; two reads, never at once.
    @Test func aQueuedCallerIsServedWhenTheReadAheadReturnsInTime() throws {
        let held = HeldItemStore(FakeTopicStore("napcat-a"))
        held.hold()
        defer { held.release() }
        let deadline = KeychainReadDeadline(held, seconds: 2)
        let one = Rows.onTestQueue("one") { deadline.read() }
        #expect(held.waitForStarted(1, within: Rows.ceiling), "caller one's read is out")
        held.inner.replaceValue("napcat-b")
        usleep(100_000)
        let two = Rows.onTestQueue("two") { () -> (TopicStoreRead, UInt64) in
            let start: UInt64 = Rows.now()
            return (deadline.read(), Rows.since(start))
        }
        usleep(200_000)
        held.release()
        #expect(one.next(within: Rows.ceiling) == .found("napcat-a"), "caller one's own answer")
        let second = try #require(two.next(within: Rows.ceiling))
        #expect(second.0 == .found("napcat-b"), "caller two's own, fresh answer")
        #expect(second.1 < Rows.nanoseconds(2), "inside its deadline: \(second.1) ns")
        #expect(held.started == 2 && held.mostAtOnce == 1)
    }

    /// The deadline prints, debug-prints, dumps and reflects as a fixed
    /// word, with no children: nothing reaches the item it holds.
    @Test func theDeadlineReflectsAndPrintsNothing() {
        let inner = FakeTopicStore("napcat-paired-v1\nkey:04\n")
        let deadline = KeychainReadDeadline(inner)
        #expect(Mirror(reflecting: deadline).children.isEmpty)
        let routes: [(String, Any?)] = [("its mirror", Mirror(reflecting: deadline).descendant("store")),
                                        ("an array's", [deadline].customMirror.descendant(0, "store")),
                                        ("an optional's", Optional(deadline).customMirror.descendant("some", "store"))]
        for (name, reached) in routes {
            #expect(reached == nil, "\(name) reached a part of the deadline")
        }
        var dumped = ""
        dump(deadline, to: &dumped)
        for text in [String(describing: deadline), String(reflecting: deadline), "\(deadline)", dumped] {
            let fixed: Bool = text.contains("keychain read deadline (redacted)")
            let leaks: Bool = text.contains("store") || text.contains("napcat-paired")
            #expect(fixed && !leaks, "\(text)")
        }
        final class Unredacted { let store: any TopicStore = FakeTopicStore() }
        #expect(Mirror(reflecting: Unredacted()).descendant("store") is any TopicStore, "vacuity: the route reaches an unredacted holder's store")
        #expect(inner.readCount == 0, "nothing was read")
    }
}

/// #316: the paired-key slot over the read deadline over a held item. An
/// unanswered item read is a refused read: no pairing, an outstanding
/// Unpair still holds, Try Again drops no record, and a decision does not
/// verify.
struct KeychainReadDeadlineSlotTests {
    typealias Rows = DeadlineRows

    /// The slot reads `.unreadable` while its item read is unanswered, and
    /// `.unpairOutstanding` while an outstanding Unpair's record stands.
    @Test func anUnansweredItemReadReadsAsNoPairing() throws {
        let held = HeldItemStore()
        defer { held.release() }
        let deadline = KeychainReadDeadline(held, seconds: 0.2)
        let slot = PairedKeyStore(items: deadline, unpairs: UnpairRecord(medium: FakeTopicStore()), liveMarker: PairingLiveMarker(medium: FakeTopicStore()))
        let phone: PairedPhone = try PairedKeyStoreTests.phone()
        #expect(slot.commit(phone))
        #expect(slot.read() == .paired(phone), "vacuity: healthy, paired")
        held.hold()
        #expect(slot.read() == .unreadable)
        #expect(slot.read() == .unreadable, "and at once while the read is out")
        held.release()
        #expect(Rows.firstAnswered(deadline) != nil, "the read returned")
        held.inner.setFailDeletes(true)
        #expect(!slot.unpair(), "vacuity: an Unpair the keychain refused")
        held.hold()
        #expect(slot.read() == .unpairOutstanding)
        #expect(slot.read() == .unpairOutstanding, "and at once while the read is out")
    }

    /// A record that names the stored item (an Unpair refused while reads
    /// answered); then the item read goes unanswered and the keychain still
    /// refuses the deletion: Try Again fails and keeps the record, and the
    /// slot reads the Unpair as outstanding, before and after the read
    /// returns.
    @Test func tryAgainKeepsTheRecordWhileTheItemReadIsUnanswered() throws {
        let held = HeldItemStore()
        defer { held.release() }
        let record = FakeTopicStore()
        let deadline = KeychainReadDeadline(held, seconds: 0.2)
        let slot = PairedKeyStore(items: deadline, unpairs: UnpairRecord(medium: record), liveMarker: PairingLiveMarker(medium: FakeTopicStore()))
        #expect(slot.commit(try PairedKeyStoreTests.phone()))
        held.inner.setFailDeletes(true)
        #expect(!slot.unpair(), "vacuity: an Unpair the keychain refused")
        let kept: String = try #require(record.storedValue)
        #expect(UnpairRecord.named(from: kept)?.item != nil, "vacuity: the record names the stored item")
        held.hold()
        #expect(!slot.retryUnpair(), "Try Again: the deletion refused again")
        #expect(record.storedValue == kept, "the record is kept")
        #expect(held.inner.deleteCount == 2, "Try Again asked for the deletion")
        #expect(slot.read() == .unpairOutstanding)
        held.release()
        #expect(Rows.firstAnswered(deadline) != nil, "the read returned")
        #expect(slot.read() == .unpairOutstanding, "never paired, never not paired")
    }

    /// Unpair while the item read is unanswered and the keychain refuses
    /// the deletion: the record names no item (it holds whatever is
    /// stored), the deletion is asked for once, and the slot reads the
    /// Unpair as outstanding.
    @Test func unpairWhileTheItemReadIsUnansweredRecordsNoItem() throws {
        let held = HeldItemStore()
        defer { held.release() }
        let record = FakeTopicStore()
        let slot = PairedKeyStore(items: KeychainReadDeadline(held, seconds: 0.2), unpairs: UnpairRecord(medium: record),
                                  liveMarker: PairingLiveMarker(medium: FakeTopicStore()))
        #expect(slot.commit(try PairedKeyStoreTests.phone()))
        held.inner.setFailDeletes(true)
        held.hold()
        let start: UInt64 = Rows.now()
        let gone: Bool? = Rows.onTestQueue("unpair") { slot.unpair() }.next(within: Rows.ceiling)
        #expect(Rows.since(start) < Rows.nanoseconds(Rows.ceiling))
        #expect(gone == false)
        #expect(record.storedValue == UnpairRecord.text(of: UnpairRecord.Named(item: nil)), "the record names no item")
        #expect(held.inner.deleteCount == 1)
        #expect(slot.read() == .unpairOutstanding)
    }

    /// The verifier over a slot whose item read is unanswered: the paired
    /// iPhone's signed answer does not verify (no paired key), and nothing
    /// reaches the prompt's lifecycle.
    @Test func aDecisionDoesNotVerifyWhileTheItemReadIsUnanswered() throws {
        let routed = RoutedIntake()
        let held = HeldItemStore()
        defer { held.release() }
        routed.keys = PairedKeyStore(items: KeychainReadDeadline(held, seconds: 0.2), unpairs: UnpairRecord(medium: FakeTopicStore()),
                                     liveMarker: PairingLiveMarker(medium: FakeTopicStore()))
        try routed.pair(ApprovalRecordRoutingTests.phone)
        let (id, prompt) = try ApprovalDecisionRoundRoutingTests.confirmed(routed)
        #expect(held.started == 1, "vacuity: nothing read the slot yet but the pairing's own read-back (#339)")
        held.hold()
        routed.poll([.record(0, try ApprovalRecordRoutingTests.phoneDecision(for: prompt)), .batchSucceeded])
        #expect(routed.refusals == ["prompt=\(id.hex) decision.unverified.noPairedKey"])
        #expect(routed.frames.isEmpty, "no verdict")
        #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwarded, "nothing reached the lifecycle")
        #expect(held.started == 2, "the verifier read the item once")
    }

    /// #339: Codes Match's read-back of the key goes through the deadline:
    /// unanswered in time, the commit fails and no marker is written; the
    /// key, stored, counts as no pairing.
    @Test func aCommitWhoseReadBackIsUnansweredWritesNoMarker() throws {
        let held = HeldItemStore()
        defer { held.release() }
        let marker = FakeTopicStore()
        let deadline = KeychainReadDeadline(held, seconds: 0.2)
        let slot = PairedKeyStore(items: deadline, unpairs: UnpairRecord(medium: FakeTopicStore()), liveMarker: PairingLiveMarker(medium: marker))
        let phone: PairedPhone = try PairedKeyStoreTests.phone()
        held.hold()
        let start: UInt64 = Rows.now()
        let committed: Bool? = Rows.onTestQueue("commit") { slot.commit(phone) }.next(within: Rows.ceiling)
        #expect(Rows.since(start) < Rows.nanoseconds(Rows.ceiling))
        #expect(committed == false, "the read-back had no answer in time")
        #expect(held.inner.storedValue == PairedKeyStore.text(of: phone), "vacuity: the key was written")
        #expect(marker.writeCount == 0 && marker.storedValue == nil, "no marker")
        held.release()
        #expect(Rows.firstAnswered(deadline) != nil, "the read returned")
        #expect(slot.read() == .notLive, "the stored key counts as no pairing")
    }
}
