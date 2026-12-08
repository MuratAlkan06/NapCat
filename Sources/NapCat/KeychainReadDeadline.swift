import Foundation
import os

// #316 (Refs #161): the paired iPhone key's item, read under a deadline.
// Design: design/remote-approvals.md, "A deadline on every read of the
// paired key".
//
// A read of the paired iPhone's key waits at most two seconds for the
// keychain, and one such read is made at a time. A read the keychain has not
// answered by then counts as unreadable (a refused read, never "no item"):
// the prompt stays on the Mac, and an answer signed by that key is not
// verified. Its late answer is discarded; the next read asks the keychain
// again. While a read is out past its deadline, every other read counts as
// unreadable at once and starts nothing.
//
// The app's one paired-key slot (`PairedKeyStore`) is built over this store,
// over the real item, at the app's one wiring line; the slot's read, the
// arming check and the decision verifier are unchanged, and each still reads
// the slot as it is now. A write (Codes Match) and a deletion (Unpair) go
// straight to the wrapped store on the caller's thread.
//
// How: the wrapped read is made only on this store's own serial queue, never
// on the caller's thread, the main queue, a global queue or the cooperative
// pool, so one thread at most is ever held by the keychain for the item. A
// call's read starts only after the call began. The caller waits on its own
// semaphore until its deadline, on the monotonic clock (`DispatchTime`), any
// wait for an earlier call's read included. A call given up before its turn
// starts no read when its turn comes; an answer to a given-up call is
// dropped, never kept and never handed to another call. No lock is held
// across the wrapped read or the caller's wait.
// UNPRIVILEGED — no sudo, no subprocess.

/// A `TopicStore` whose reads wait for the wrapped store at most `seconds`
/// each. Every member may be called from any thread.
final class KeychainReadDeadline: TopicStore, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable, @unchecked Sendable {
    /// How long a read waits for the keychain. The app takes this one value.
    static let seconds: Double = 2
    /// What a read not answered in time reads as: `.failed` with this status.
    static let unansweredStatus: Int32 = ETIMEDOUT

    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "keychain")

    private let store: any TopicStore
    private let seconds: Double
    /// Where every wrapped read is made, one at a time.
    private let reader = DispatchQueue(label: "com.muratalkan.napcat.keychain.read", qos: .userInitiated)
    /// Guards the two flags below and every call's hand-off box.
    private let lock = NSLock()
    /// A wrapped read is under way on `reader`.
    private var readOut = false
    /// A call gave up while that read was under way: until it returns, every
    /// call reads as unanswered at once.
    private var overdue = false

    /// Construction does no I/O.
    init(_ store: any TopicStore, seconds: Double = KeychainReadDeadline.seconds) {
        self.store = store
        self.seconds = seconds
    }

    /// The wrapped store's answer, unchanged, when it comes within
    /// `seconds` of this call; otherwise `.failed(status: unansweredStatus)`,
    /// and the call is given up.
    func read() -> TopicStoreRead {
        let deadline = DispatchTime.now() + seconds
        guard !locked({ overdue }) else { return .failed(status: Self.unansweredStatus) }
        let call = ReadCall()
        reader.async { self.serve(call) }
        _ = call.answered.wait(timeout: deadline)
        let (answer, becameOverdue) = locked { () -> (TopicStoreRead?, Bool) in
            if let answer = call.answer { return (answer, false) }
            call.givenUp = true
            guard readOut, !overdue else { return (nil, false) }
            overdue = true
            return (nil, true)
        }
        if becameOverdue { Self.logger.error("keychain: a read had no answer in time — it counts as unreadable until it returns") }
        return answer ?? .failed(status: Self.unansweredStatus)
    }

    /// Straight to the wrapped store, on the caller's thread.
    func write(_ text: String) -> Bool {
        store.write(text)
    }

    /// Straight to the wrapped store, on the caller's thread.
    func delete() -> Bool {
        store.delete()
    }

    /// One call's turn on `reader`: nothing for a call given up before it;
    /// otherwise one wrapped read, made with no lock held, its answer handed
    /// to the call unless the call was given up meanwhile (then dropped).
    /// The read's return ends `overdue`, whatever it answered.
    private func serve(_ call: ReadCall) {
        let starts = locked { () -> Bool in
            guard !call.givenUp else { return false }
            readOut = true
            return true
        }
        guard starts else { return }
        let answer = store.read()
        let dropped = locked { () -> Bool in
            readOut = false
            overdue = false
            guard !call.givenUp else { return true }
            call.answer = answer
            return false
        }
        if dropped {
            Self.logger.notice("keychain: a late answer to a read was dropped")
        } else {
            call.answered.signal()
        }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    /// One call's hand-off box: its own semaphore, made at zero, and what
    /// `lock` guards — whether the call was given up, or its answer.
    private final class ReadCall: @unchecked Sendable {
        let answered = DispatchSemaphore(value: 0)
        var givenUp = false
        var answer: TopicStoreRead?
    }

    // MARK: - Never printed, dumped or reflected

    // The store holds the slot's item: it prints, debug-prints, dumps and
    // reflects as a fixed word and nothing more, as the slot and the
    // keychain store do.
    var description: String { "keychain read deadline (redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .class) }
}
