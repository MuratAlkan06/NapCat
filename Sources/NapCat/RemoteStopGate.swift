import os

// F4: Stop remote control, the Mac's half for approvals. Design:
// design/remote-approvals.md, "Stop remote control".
//
// ONE STOPPED FACT, in memory, read from any queue without waiting on
// another. The record store reads it at its own gates and sets it, through
// the handler, on the seam's queue the moment it judges a stop found: from
// then on that store reads no decision and submits no save.

/// The stopped fact and the handler a found stop runs.
final class RemoteStopGate: Sendable {
    private let fact = OSAllocatedUnfairLock(initialState: false)

    /// Whether a stop is in force on this Mac, from any queue.
    var isStopped: Bool { fact.withLock { $0 } }

    /// A stop was found: the fact is set before this returns.
    func stopFound() {
        fact.withLock { $0 = true }
    }
}
