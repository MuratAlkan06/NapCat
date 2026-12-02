// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat

/// A lid the tests move by hand. Nothing is registered with IOKit: a reading
/// reaches the handler only while the controller watches, as with the real
/// source.
@MainActor
final class FakeLidStateSource: LidStateSource {
    let hasLid: Bool
    /// What `currentState()` reads (the clamshell property).
    var state: LidState?
    /// What the next `start` returns.
    var startSucceeds = true
    private(set) var startCalls = 0
    private(set) var stopCalls = 0
    private var handler: (@MainActor (LidState?) -> Void)?

    init(hasLid: Bool = true, state: LidState? = .open) {
        self.hasLid = hasLid
        self.state = state
    }

    var isRunning: Bool { handler != nil }

    func currentState() -> LidState? { state }

    func start(_ handler: @escaping @MainActor (LidState?) -> Void) -> Bool {
        startCalls += 1
        guard startSucceeds else { return false }
        self.handler = handler
        return true
    }

    func stop() {
        guard handler != nil else { return }
        stopCalls += 1
        handler = nil
    }

    /// The lid moves and the kernel sends its message.
    func move(to next: LidState) {
        state = next
        handler?(next)
    }

    /// The message again with the lid unchanged (a power change).
    func resend() { handler?(state) }

    /// A message whose property read failed.
    func sendUnreadable() { handler?(nil) }
}

/// What the controller reads besides the lid, set by hand.
@MainActor
final class LidLockKnobs {
    var lockAvailable = true
    var otherDisplay: Bool? = false
    var screenLocked: Bool? = false
    var inFlight = false
    var now: Double = 1_800_000_000
    var requests = 0
    var changes = 0
}

/// A lid-close lock over fakes only: a fake lid, a fake clock, fake lock
/// hooks and display and lock-state readers. No test reaches the real lock,
/// the display list or IOKit through it.
@MainActor
struct LidLockHarness {
    let defaults: UserDefaults
    let suite: String
    let source: FakeLidStateSource
    let mirror: ObservedStayAwakeMirror
    let knobs: LidLockKnobs
    let controller: LidLockController

    /// On an isolated defaults suite, removed again if anything was written.
    static func with(hasLid: Bool = true, lid: LidState? = .open, stayAwake: Bool? = true,
                     _ body: (LidLockHarness) throws -> Void) rethrows {
        let suite = "com.muratalkan.napcat.tests.lidlock.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            if defaults.persistentDomain(forName: suite) != nil { defaults.removePersistentDomain(forName: suite) }
        }
        let source = FakeLidStateSource(hasLid: hasLid, state: lid)
        let mirror = ObservedStayAwakeMirror()
        mirror.set(stayAwake)
        let knobs = LidLockKnobs()
        let controller = LidLockController(
            defaults: defaults, source: source, stayAwakeMirror: mirror,
            lockAvailable: { knobs.lockAvailable }, otherDisplayOnline: { knobs.otherDisplay },
            screenLocked: { knobs.screenLocked }, now: { knobs.now })
        controller.setLockHooks(request: { knobs.requests += 1 }, inFlight: { knobs.inFlight })
        controller.setChangeHandler { knobs.changes += 1 }
        try body(LidLockHarness(defaults: defaults, suite: suite, source: source, mirror: mirror, knobs: knobs,
                                controller: controller))
    }
}

/// The lid-close lock's controller (#309) over a fake lid: one request per
/// real close, baselines that are never a close, watching only while a close
/// could lock, the inputs read at the close, a failed registration retried,
/// and what each lock outcome does to the failure line.
@MainActor
struct LidLockControllerTests {
    // MARK: - Requests

    @Test func oneCloseIsOneRequest() {
        LidLockHarness.with { lid in
            lid.controller.refreshArming()
            #expect(lid.controller.isObserving)
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 1)
            #expect(lid.controller.lastDecision == .lock)
        }
    }

    /// The same "closed" again (a power change) is not a second close.
    @Test func aRepeatedClosedIsOneRequest() {
        LidLockHarness.with { lid in
            lid.controller.refreshArming()
            lid.source.move(to: .closed)
            lid.source.resend()
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 1)
        }
    }

    @Test func eachCloseAfterAnOpenIsARequest() {
        LidLockHarness.with { lid in
            lid.controller.refreshArming()
            lid.source.move(to: .closed)
            lid.source.move(to: .open)
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 2)
        }
    }

    /// An unreadable reading is no close and never replaces the last
    /// reading: open, unreadable, closed is still a close.
    @Test func anUnreadableReadingIsNeverAClose() {
        LidLockHarness.with { lid in
            lid.controller.refreshArming()
            lid.source.sendUnreadable()
            #expect(lid.knobs.requests == 0)
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 1)
            lid.source.sendUnreadable()
            lid.source.resend()
            #expect(lid.knobs.requests == 1, "closed, unreadable, closed is no second close")
        }
    }

    // MARK: - Baselines

    /// Launched with the lid closed: the first reading is a baseline, never
    /// a close; the next real close is.
    @Test func aLidClosedWhenWatchingStartsIsNoClose() {
        LidLockHarness.with(lid: .closed) { lid in
            lid.controller.refreshArming()
            #expect(lid.controller.isObserving)
            lid.source.resend()
            #expect(lid.knobs.requests == 0)
            lid.source.move(to: .open)
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 1)
        }
    }

    /// A baseline that cannot be read is no reading: the first "closed"
    /// after it is not a close either; the next real close is.
    @Test func anUnreadableBaselineThenClosedIsNoClose() {
        LidLockHarness.with(lid: nil) { lid in
            lid.controller.refreshArming()
            #expect(lid.controller.isObserving)
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 0)
            lid.source.move(to: .open)
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 1)
        }
    }

    /// Stay Awake turned on while the lid is closed: no request until the
    /// lid opens and closes again.
    @Test func stayAwakeTurnedOnWithTheLidClosedIsNoClose() {
        LidLockHarness.with(lid: .closed, stayAwake: false) { lid in
            lid.controller.refreshArming()
            #expect(!lid.controller.isObserving)
            lid.mirror.set(true)
            lid.controller.refreshArming()
            #expect(lid.controller.isObserving)
            lid.source.resend()
            #expect(lid.knobs.requests == 0)
            lid.source.move(to: .open)
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 1)
        }
    }

    /// While watching, each refresh reads the lid again: an open whose
    /// message never came cannot hide the next close.
    @Test func aRefreshReadsTheBaselineAgain() {
        LidLockHarness.with(lid: .closed) { lid in
            lid.controller.refreshArming()
            lid.source.state = .open          // opened; no message reached us
            lid.controller.refreshArming()
            #expect(lid.source.startCalls == 1, "still the one registration")
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 1)
        }
    }

    // MARK: - Watching

    /// Nothing is registered unless every input holds.
    @Test(arguments: ["switch off", "Stay Awake off", "Stay Awake unknown", "no lid", "lock unavailable"])
    func nothingIsWatchedUnlessEveryInputHolds(missing: String) {
        LidLockHarness.with(hasLid: missing != "no lid",
                            stayAwake: missing == "Stay Awake off" ? false : missing == "Stay Awake unknown" ? nil : true) { lid in
            if missing == "switch off" { lid.defaults.set(false, forKey: DefaultsKey.lidCloseLockEnabled) }
            if missing == "lock unavailable" { lid.knobs.lockAvailable = false }
            lid.controller.refreshArming()
            #expect(lid.source.startCalls == 0)
            #expect(!lid.controller.isObserving)
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 0)
        }
    }

    /// Each input change, then a refresh, starts or stops the watch.
    @Test func eachInputChangeStartsOrStopsTheWatch() {
        LidLockHarness.with { lid in
            lid.controller.refreshArming()
            #expect(lid.controller.isObserving && lid.source.startCalls == 1)
            lid.controller.refreshArming()
            #expect(lid.source.startCalls == 1, "a running watch is not started again")

            lid.mirror.set(false)
            lid.controller.refreshArming()
            #expect(!lid.controller.isObserving && lid.source.stopCalls == 1)
            lid.mirror.set(true)
            lid.controller.refreshArming()
            #expect(lid.controller.isObserving && lid.source.startCalls == 2)

            lid.mirror.set(nil)
            lid.controller.refreshArming()
            #expect(!lid.controller.isObserving && lid.source.stopCalls == 2)
            lid.mirror.set(true)
            lid.controller.refreshArming()

            lid.controller.setLidCloseLockEnabled(false)
            #expect(!lid.controller.isObserving && lid.source.stopCalls == 3)
            lid.controller.setLidCloseLockEnabled(true)
            #expect(lid.controller.isObserving && lid.source.startCalls == 4)

            lid.knobs.lockAvailable = false
            lid.controller.refreshArming()
            #expect(!lid.controller.isObserving && lid.source.stopCalls == 4)
            lid.knobs.lockAvailable = true
            lid.controller.refreshArming()
            #expect(lid.controller.isObserving && lid.source.startCalls == 5)
            #expect(lid.knobs.changes >= 8, "every start and stop is published")
        }
    }

    // MARK: - The inputs are read at the close

    /// Each of these, set after the watch started, stops the lock at the
    /// close itself.
    @Test(arguments: [
        ("switch off", LidLockSkipReason.settingOff),
        ("a display online", .otherDisplay),
        ("already locked", .alreadyLocked),
        ("a lock in flight", .lockInFlight),
        ("Stay Awake off since the last refresh", .stayAwakeOff),
        ("the lock gone", .unavailable),
    ])
    func theInputsAreReadAtTheClose(change: String, reason: LidLockSkipReason) {
        LidLockHarness.with { lid in
            lid.controller.refreshArming()
            #expect(lid.controller.isObserving)
            switch change {
            case "switch off": lid.defaults.set(false, forKey: DefaultsKey.lidCloseLockEnabled)
            case "a display online": lid.knobs.otherDisplay = true
            case "already locked": lid.knobs.screenLocked = true
            case "a lock in flight": lid.knobs.inFlight = true
            case "Stay Awake off since the last refresh": lid.mirror.set(false)
            default: lid.knobs.lockAvailable = false
            }
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 0)
            #expect(lid.controller.lastDecision == .skip(reason))
        }
    }

    /// A display list or lock state that cannot be read does not stop it.
    @Test func unreadableReadingsStillLock() {
        LidLockHarness.with { lid in
            lid.knobs.otherDisplay = nil
            lid.knobs.screenLocked = nil
            lid.controller.refreshArming()
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 1)
        }
    }

    // MARK: - A failed registration

    /// Not watching, the warning flag set and published; the next refresh
    /// tries again; a success clears it; stopping clears it.
    @Test func aFailedRegistrationIsShownAndRetried() {
        LidLockHarness.with { lid in
            lid.source.startSucceeds = false
            lid.controller.refreshArming()
            #expect(!lid.controller.isObserving)
            #expect(lid.controller.signalFailed)
            #expect(lid.knobs.changes == 1)
            lid.controller.refreshArming()
            #expect(lid.source.startCalls == 2, "the next refresh retries")
            #expect(lid.controller.signalFailed)

            lid.source.startSucceeds = true
            lid.controller.refreshArming()
            #expect(lid.source.startCalls == 3)
            #expect(lid.controller.isObserving)
            #expect(!lid.controller.signalFailed)
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 1)

            lid.source.startSucceeds = false
            lid.mirror.set(false)
            lid.controller.refreshArming()
            lid.mirror.set(true)
            lid.controller.refreshArming()
            #expect(lid.controller.signalFailed)
            lid.mirror.set(false)
            lid.controller.refreshArming()
            #expect(!lid.controller.signalFailed, "not wanting to watch clears it")
        }
    }

    // MARK: - Outcomes

    @Test func anUnconfirmedLidLockSetsTheFailureAtTheFakeTime() {
        LidLockHarness.with { lid in
            lid.knobs.now = 1_800_000_123
            lid.controller.record(.lockNotVerified("x"), origin: .lidClose)
            #expect(lid.controller.lastFailureAt == 1_800_000_123)
            #expect(lid.knobs.changes == 1)
            lid.knobs.now = 1_800_000_200
            lid.controller.record(.unavailable, origin: .lidClose)
            #expect(lid.controller.lastFailureAt == 1_800_000_200)
        }
    }

    @Test func aConfirmedLidLockClearsTheFailure() {
        LidLockHarness.with { lid in
            for confirmed: ScreenLockController.Outcome in [.success, .lockedButDisplaySleepFailed("x")] {
                lid.controller.record(.lockNotVerified("x"), origin: .lidClose)
                #expect(lid.controller.lastFailureAt != nil)
                lid.controller.record(confirmed, origin: .lidClose)
                #expect(lid.controller.lastFailureAt == nil, "\(confirmed)")
            }
        }
    }

    /// The lock icon: a confirmed lock clears a lid failure; its own
    /// failures keep their alert and leave the line as it is.
    @Test func theLockIconClearsButNeverSets() {
        LidLockHarness.with { lid in
            lid.controller.record(.lockNotVerified("x"), origin: .button)
            lid.controller.record(.unavailable, origin: .button)
            #expect(lid.controller.lastFailureAt == nil, "the icon's failures never set the line")
            lid.controller.record(.lockNotVerified("x"), origin: .lidClose)
            let failedAt = lid.controller.lastFailureAt
            #expect(failedAt == lid.knobs.now)
            lid.knobs.now += 60
            lid.controller.record(.lockNotVerified("x"), origin: .button)
            #expect(lid.controller.lastFailureAt == failedAt, "kept, at its own time")
            lid.controller.record(.success, origin: .button)
            #expect(lid.controller.lastFailureAt == nil)
        }
    }

    @Test func turningTheSwitchOffClearsTheFailure() {
        LidLockHarness.with { lid in
            lid.controller.record(.lockNotVerified("x"), origin: .lidClose)
            lid.controller.setLidCloseLockEnabled(false)
            #expect(lid.controller.lastFailureAt == nil)
            #expect(!lid.controller.isEnabled)
        }
    }

    @Test func afterShutdownNothingIsWatchedOrRequested() {
        LidLockHarness.with { lid in
            lid.controller.refreshArming()
            #expect(lid.controller.isObserving)
            lid.controller.disarmForShutdown()
            #expect(!lid.controller.isObserving)
            #expect(lid.source.stopCalls == 1)
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 0)
        }
    }
}
