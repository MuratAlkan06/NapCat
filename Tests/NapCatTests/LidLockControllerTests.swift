// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat

/// A lid the tests move by hand, and display changes they send by hand.
/// Nothing is registered with IOKit or CoreGraphics: a reading or a display
/// change reaches its handler only while the controller watches, as with
/// the real source.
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
    private var displayHandler: (@MainActor () -> Void)?

    init(hasLid: Bool = true, state: LidState? = .open) {
        self.hasLid = hasLid
        self.state = state
    }

    var isRunning: Bool { handler != nil }

    func currentState() -> LidState? { state }

    func start(_ handler: @escaping @MainActor (LidState?) -> Void,
               displaysChanged: @escaping @MainActor () -> Void) -> Bool {
        startCalls += 1
        guard startSucceeds else { return false }
        self.handler = handler
        displayHandler = displaysChanged
        return true
    }

    func stop() {
        guard handler != nil else { return }
        stopCalls += 1
        handler = nil
        displayHandler = nil
    }

    /// A display reconfiguration ended (the call made after it).
    func displaysChange() { displayHandler?() }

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

/// The settle window's clock, by hand: it records each wait and runs
/// nothing until `elapse()`. No test waits.
@MainActor
final class LidLockManualClock {
    private(set) var waits: [Double] = []
    private var due: [@MainActor @Sendable () -> Void] = []

    func schedule(_ delay: Double, _ fire: @escaping @MainActor @Sendable () -> Void) {
        waits.append(delay)
        due.append(fire)
    }

    /// Every wait scheduled so far ends, oldest first.
    func elapse() {
        let firing = due
        due = []
        for fire in firing { fire() }
    }
}

/// A lid-close lock over fakes only: a fake lid, fake clocks, fake lock
/// hooks and display and lock-state readers. No test reaches the real lock,
/// the display list, IOKit or CoreGraphics through it.
@MainActor
struct LidLockHarness {
    let defaults: UserDefaults
    let suite: String
    let source: FakeLidStateSource
    let mirror: ObservedStayAwakeMirror
    let knobs: LidLockKnobs
    let clock: LidLockManualClock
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
        let clock = LidLockManualClock()
        let controller = LidLockController(
            defaults: defaults, source: source, stayAwakeMirror: mirror,
            lockAvailable: { knobs.lockAvailable }, otherDisplayOnline: { knobs.otherDisplay },
            screenLocked: { knobs.screenLocked }, now: { knobs.now },
            after: { delay, fire in clock.schedule(delay, fire) })
        controller.setLockHooks(request: { knobs.requests += 1 }, inFlight: { knobs.inFlight })
        controller.setChangeHandler { knobs.changes += 1 }
        try body(LidLockHarness(defaults: defaults, suite: suite, source: source, mirror: mirror, knobs: knobs,
                                clock: clock, controller: controller))
    }
}

/// The lid-close lock's controller (#309) over a fake lid: one request per
/// real close, baselines that are never a close, watching only while a close
/// could lock, the inputs read at the close, a failed registration retried,
/// and what each lock outcome does to the failure line. Then (#320) the last
/// other display going away with the lid closed: one settle window per
/// burst on a manual clock, the lid and the inputs read at its end, a
/// dropped window, and a lid baseline the display path never writes.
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

    // MARK: - The last other display goes away with the lid closed (#320)

    /// Docked: the lid closes with another display online (no lock), then
    /// that display goes away. One wait, of the settle time; nothing before
    /// it ends; one request at its end, from the display path.
    @Test func theLastDisplayGoneLocksOnceAfterTheWait() {
        LidLockHarness.with { lid in
            lid.knobs.otherDisplay = true
            lid.controller.refreshArming()
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 0)
            #expect(lid.controller.lastDecision == .skip(.otherDisplay))
            #expect(lid.controller.lastTrigger == .lidClose)

            lid.knobs.otherDisplay = false
            lid.source.displaysChange()
            #expect(lid.clock.waits == [LidLockPolicy.displaySettleSeconds])
            #expect(lid.knobs.requests == 0, "nothing before the wait ends")
            lid.clock.elapse()
            #expect(lid.knobs.requests == 1)
            #expect(lid.controller.lastTrigger == .lastDisplayGone)
            #expect(lid.controller.lastDecision == .lock)
        }
    }

    /// One display goes away and another stays online: no request.
    @Test func anotherDisplayStillOnlineAtTheEndDoesNotLock() {
        LidLockHarness.with(lid: .closed) { lid in
            lid.knobs.otherDisplay = true
            lid.controller.refreshArming()
            lid.source.displaysChange()
            #expect(lid.clock.waits.count == 1)
            lid.clock.elapse()
            #expect(lid.knobs.requests == 0)
            #expect(lid.controller.lastDecision == .skip(.otherDisplay))
            #expect(lid.controller.lastTrigger == .lastDisplayGone)
        }
    }

    /// Displays change with the lid open: no wait, no request; a later real
    /// close is the lid's own request.
    @Test func aDisplayChangeWithTheLidOpenOpensNoWait() {
        LidLockHarness.with { lid in
            lid.controller.refreshArming()
            lid.source.displaysChange()
            #expect(lid.clock.waits.isEmpty)
            lid.clock.elapse()
            #expect(lid.knobs.requests == 0)
            lid.source.move(to: .closed)
            #expect(lid.knobs.requests == 1)
            #expect(lid.controller.lastTrigger == .lidClose)
        }
    }

    /// The lid opens during the wait, with its message or with the property
    /// alone: the end reads it open and nothing runs.
    @Test(arguments: [true, false])
    func theLidOpenedDuringTheWaitDoesNotLock(withMessage: Bool) {
        LidLockHarness.with(lid: .closed) { lid in
            lid.controller.refreshArming()
            lid.source.displaysChange()
            #expect(lid.clock.waits.count == 1)
            if withMessage {
                lid.source.move(to: .open)
            } else {
                lid.source.state = .open
            }
            lid.clock.elapse()
            #expect(lid.knobs.requests == 0)
            #expect(lid.controller.lastDecision == nil, "no decision ran")
        }
    }

    /// A display list that cannot be read at the end still locks, as at a
    /// close.
    @Test func anUnreadableDisplayListAtTheEndStillLocks() {
        LidLockHarness.with(lid: .closed) { lid in
            lid.controller.refreshArming()
            lid.source.displaysChange()
            lid.knobs.otherDisplay = nil
            lid.clock.elapse()
            #expect(lid.knobs.requests == 1)
            #expect(lid.controller.lastDecision == .lock)
        }
    }

    /// The display comes back during the wait: no request, and the wait is
    /// not extended.
    @Test func aDisplayBackDuringTheWaitDoesNotLock() {
        LidLockHarness.with(lid: .closed) { lid in
            lid.controller.refreshArming()
            lid.source.displaysChange()          // the display went away
            lid.knobs.otherDisplay = true        // and came back
            lid.source.displaysChange()
            #expect(lid.clock.waits.count == 1, "the wait is not extended")
            lid.clock.elapse()
            #expect(lid.knobs.requests == 0)
            #expect(lid.controller.lastDecision == .skip(.otherDisplay))
        }
    }

    /// A burst of changes is one wait and one request; a later change opens
    /// a second window, whose end finds the session locked.
    @Test func aBurstIsOneWaitAndOneRequest() {
        LidLockHarness.with(lid: .closed) { lid in
            lid.controller.refreshArming()
            lid.source.displaysChange()
            lid.source.displaysChange()
            lid.source.displaysChange()
            #expect(lid.clock.waits.count == 1)
            lid.clock.elapse()
            #expect(lid.knobs.requests == 1)

            lid.knobs.screenLocked = true
            lid.source.displaysChange()
            #expect(lid.clock.waits.count == 2, "a later change opens a second window")
            lid.clock.elapse()
            #expect(lid.knobs.requests == 1)
            #expect(lid.controller.lastDecision == .skip(.alreadyLocked))
        }
    }

    /// Each of these, set during the wait with no refresh, is read at its
    /// end and stops the lock with its own reason.
    @Test(arguments: [
        ("switch off", LidLockSkipReason.settingOff),
        ("the lock gone", .unavailable),
        ("Stay Awake off", .stayAwakeOff),
        ("Stay Awake unknown", .stayAwakeUnknown),
        ("already locked", .alreadyLocked),
        ("a lock in flight", .lockInFlight),
    ])
    func theInputsAreReadAtTheEndOfTheWait(change: String, reason: LidLockSkipReason) {
        LidLockHarness.with(lid: .closed) { lid in
            lid.controller.refreshArming()
            lid.source.displaysChange()
            switch change {
            case "switch off": lid.defaults.set(false, forKey: DefaultsKey.lidCloseLockEnabled)
            case "the lock gone": lid.knobs.lockAvailable = false
            case "Stay Awake off": lid.mirror.set(false)
            case "Stay Awake unknown": lid.mirror.set(nil)
            case "already locked": lid.knobs.screenLocked = true
            default: lid.knobs.inFlight = true
            }
            lid.clock.elapse()
            #expect(lid.knobs.requests == 0)
            #expect(lid.controller.lastDecision == .skip(reason))
            #expect(lid.controller.lastTrigger == .lastDisplayGone)
        }
    }

    /// Watching stops during the wait: the window is dropped, so its end
    /// runs no decision, also once watching has started again.
    @Test(arguments: ["Stay Awake off", "switch off", "the lock gone", "Stay Awake off, then on again"])
    func aDroppedWindowEndsWithNothing(stop: String) {
        LidLockHarness.with(lid: .closed) { lid in
            lid.controller.refreshArming()
            lid.source.displaysChange()
            #expect(lid.clock.waits.count == 1)
            switch stop {
            case "switch off":
                lid.controller.setLidCloseLockEnabled(false)
            case "the lock gone":
                lid.knobs.lockAvailable = false
                lid.controller.refreshArming()
            default:
                lid.mirror.set(false)
                lid.controller.refreshArming()
            }
            #expect(!lid.controller.isObserving)
            if stop == "Stay Awake off, then on again" {
                lid.mirror.set(true)
                lid.controller.refreshArming()
                #expect(lid.controller.isObserving)
            }
            lid.clock.elapse()
            #expect(lid.knobs.requests == 0)
            #expect(lid.controller.lastDecision == nil, "a dropped window runs no decision")
        }
    }

    /// A refresh while watching keeps the window.
    @Test func aRefreshWhileWatchingKeepsTheWindow() {
        LidLockHarness.with(lid: .closed) { lid in
            lid.controller.refreshArming()
            lid.source.displaysChange()
            lid.controller.refreshArming()
            #expect(lid.source.startCalls == 1)
            lid.clock.elapse()
            #expect(lid.knobs.requests == 1)
        }
    }

    /// Shutdown during the wait drops the window: no request at its end.
    @Test func shutdownDuringTheWaitLocksNothing() {
        LidLockHarness.with(lid: .closed) { lid in
            lid.controller.refreshArming()
            lid.source.displaysChange()
            lid.controller.disarmForShutdown()
            lid.clock.elapse()
            #expect(lid.knobs.requests == 0)
            #expect(lid.controller.lastDecision == nil)
        }
    }

    /// A lid that cannot be read falls back to the last reading: closed
    /// opens the window and locks at its end. With no reading yet, no
    /// window opens.
    @Test func anUnreadableLidFallsBackToTheLastReading() {
        LidLockHarness.with(lid: .closed) { lid in
            lid.controller.refreshArming()
            lid.source.displaysChange()
            lid.source.state = nil
            lid.clock.elapse()
            #expect(lid.knobs.requests == 1, "unreadable at the end, closed before")
        }
        LidLockHarness.with(lid: .closed) { lid in
            lid.controller.refreshArming()
            lid.source.state = nil
            lid.source.displaysChange()
            #expect(lid.clock.waits.count == 1, "unreadable at the change, closed before")
            lid.clock.elapse()
            #expect(lid.knobs.requests == 1)
        }
        LidLockHarness.with(lid: nil) { lid in
            lid.controller.refreshArming()
            #expect(lid.controller.isObserving)
            lid.source.displaysChange()
            #expect(lid.clock.waits.isEmpty, "no reading yet")
            lid.clock.elapse()
            #expect(lid.knobs.requests == 0)
        }
    }

    /// No reading yet, the property reads closed at the change, then cannot
    /// be read at the end: the window ends with no decision and no request.
    @Test func anUnreadableLidWithNoReadingAtTheEndLocksNothing() {
        LidLockHarness.with(lid: nil) { lid in
            lid.controller.refreshArming()
            #expect(lid.controller.isObserving)
            lid.source.state = .closed           // closed; its message not here yet
            lid.source.displaysChange()
            #expect(lid.clock.waits.count == 1, "closed at the change")
            lid.source.state = nil
            lid.clock.elapse()
            #expect(lid.knobs.requests == 0)
            #expect(lid.controller.lastDecision == nil, "no decision ran")
        }
    }

    /// The display path never writes the lid baseline: the property reads
    /// closed and a display change arrives before the clamshell message,
    /// and that message is still a close that locks at once. The window's
    /// end then finds the session locked.
    @Test func aDisplayChangeBeforeTheCloseMessageKeepsTheClose() {
        LidLockHarness.with { lid in
            lid.controller.refreshArming()
            lid.source.state = .closed           // closed; its message not here yet
            lid.source.displaysChange()
            #expect(lid.clock.waits.count == 1)
            lid.source.resend()                  // the clamshell message
            #expect(lid.knobs.requests == 1)
            #expect(lid.controller.lastTrigger == .lidClose)
            lid.knobs.screenLocked = true
            lid.clock.elapse()
            #expect(lid.knobs.requests == 1)
            #expect(lid.controller.lastDecision == .skip(.alreadyLocked))
            #expect(lid.controller.lastTrigger == .lastDisplayGone)
        }
    }

    /// Not watching: no display change reaches the controller and no wait
    /// opens.
    @Test(arguments: ["switch off", "Stay Awake off", "Stay Awake unknown", "no lid", "lock unavailable"])
    func noDisplayChangeIsReadUnlessWatching(missing: String) {
        let stayAwake: Bool? = missing == "Stay Awake off" ? false : missing == "Stay Awake unknown" ? nil : true
        LidLockHarness.with(hasLid: missing != "no lid", lid: .closed, stayAwake: stayAwake) { lid in
            if missing == "switch off" { lid.defaults.set(false, forKey: DefaultsKey.lidCloseLockEnabled) }
            if missing == "lock unavailable" { lid.knobs.lockAvailable = false }
            lid.controller.refreshArming()
            #expect(!lid.controller.isObserving)
            lid.source.displaysChange()
            #expect(lid.clock.waits.isEmpty)
            lid.clock.elapse()
            #expect(lid.knobs.requests == 0)
            #expect(lid.controller.lastDecision == nil)
        }
    }
}
