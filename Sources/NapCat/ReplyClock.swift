import Foundation

// F4 replies: the three clocks a reply slot is held to. The reply link's
// host, the offer flow, the remembered names' store and the status desk read
// them.
//
// - The wall clock, in whole seconds, serves the signed expiry alone: a slot
//   minted at `minted` is over once the wall clock reads `expires`, so a wall
//   clock set forward ends it early, and one set back cannot stretch it (the
//   continuous deadline still holds).
// - The continuous clock (`ContinuousClock`) keeps counting while the Mac
//   sleeps. A slot's lifetime, the window for `ready` and the window for a
//   start run on it.
// - The suspending clock (`SuspendingClock`) stops while the Mac sleeps. Only
//   its difference from the continuous clock since the mint is read: more
//   than two seconds apart, and the Mac slept since the slot was minted.
//
// Every reading is taken by the caller and handed in; `ReplyClock.now()` is
// the one place the three are read. A difference that runs backwards counts
// as time that is over. Nothing here is ever extended: a deadline is fixed
// at the mint, and none of its members changes.

/// One reading of the three clocks, taken together.
struct ReplyClockReading: Sendable {
    /// Whole seconds since 1970 on the Mac's clock: the signed times only.
    let wall: Int
    let continuous: ContinuousClock.Instant
    let suspending: SuspendingClock.Instant
}

/// Why a slot's own deadline is over.
enum ReplyDeadlineEnd: String, Equatable, Sendable {
    /// The wall clock reached the signed expiry, or the lifetime ran out on
    /// the continuous clock (or a clock ran backwards).
    case lifetime
    /// The two monotonic clocks drifted apart: the Mac slept since the mint.
    case slept
}

enum ReplyClock {
    /// The latest wall time a slot is minted at: whole seconds a Double
    /// still holds exactly (2^53).
    static let latestWall: Int = 9_007_199_254_740_992
    /// How long a prepared slot waits for its `ready`.
    static let readyWindow: Duration = .seconds(2)
    /// How long a committed slot waits for its start: the start window.
    static let startWindow: Duration = .seconds(5)
    /// How far the continuous clock may run ahead of the suspending one
    /// since the mint before the Mac counts as having slept.
    static let sleepTolerance: Duration = .seconds(2)

    /// The three clocks, now.
    static func now() -> ReplyClockReading {
        ReplyClockReading(wall: Int(Date().timeIntervalSince1970.rounded(.down)), continuous: .now, suspending: .now)
    }

    /// Whether `window` is over between `start` and `now` on the continuous
    /// clock. A difference that runs backwards counts as over.
    static func isOver(_ window: Duration, since start: ReplyClockReading, at now: ReplyClockReading) -> Bool {
        let elapsed = start.continuous.duration(to: now.continuous)
        return elapsed < .zero || elapsed > window
    }
}

/// A slot's lifetime, fixed at the mint from three readings taken together
/// and the lifetime read once then. It holds constants only.
struct ReplyDeadline: Sendable {
    let minted: ReplyClockReading
    let lifetimeSeconds: Int
    /// The signed expiry: the mint's wall time plus the lifetime.
    let expires: Int

    init(minted: ReplyClockReading, lifetimeSeconds: Int) {
        self.minted = minted
        self.lifetimeSeconds = lifetimeSeconds
        expires = minted.wall + lifetimeSeconds
    }

    /// Whether the slot is over at `now`, and why: at the earliest of the
    /// wall clock reaching `expires`, the lifetime on the continuous clock,
    /// and the Mac having slept since the mint.
    func end(at now: ReplyClockReading) -> ReplyDeadlineEnd? {
        let continuous = minted.continuous.duration(to: now.continuous)
        let suspending = minted.suspending.duration(to: now.suspending)
        if continuous < .zero || suspending < .zero { return .lifetime }
        if continuous - suspending > ReplyClock.sleepTolerance { return .slept }
        if now.wall >= expires || continuous >= .seconds(lifetimeSeconds) { return .lifetime }
        return nil
    }
}
