import Foundation
import os

/// Locks the Mac when the lid closes while Stay Awake is on and no other
/// display is online, and when the last other display goes away while the
/// lid is closed: the lock icon's own sequence (lock, confirm the lock, then
/// the display off), started through the menu's one lock path.
///
/// Watching: the lid source (the lid and the display changes) is registered
/// only while `shouldObserve` holds (the switch on, the lock available, a
/// lid, Stay Awake observed on), and re-evaluated at launch, on every menu
/// open, when Settings becomes key, on every Stay Awake change and when the
/// switch flips. A failed registration shows the warning line and is retried
/// at the next refresh.
///
/// At a close (open to closed only) every input is read again, then
/// `LidLockPolicy.decision(for:)` runs. A display change while the lid reads
/// closed opens one settle window (`LidLockPolicy.displaySettleSeconds`;
/// more changes neither extend it nor open another); at its end the lid and
/// every input are read again and the same decision runs. A window is
/// dropped when watching stops and at shutdown. A lock that is not confirmed
/// sets the failure line (an error, at top level in the panel); any
/// confirmed lock clears it. No line ever says that a lock happened.
///
/// Everything runs on the main actor: the source delivers on the main
/// actor. Nothing here elevates, spawns or locks by itself.
@MainActor
final class LidLockController {
    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "lock")

    /// Runs `fire` once, `delay` seconds from now (the shape of
    /// `StayAwakeTurnOnFeedback.Clock`).
    typealias LidLockSettleClock = @MainActor (_ delay: Double, _ fire: @escaping @MainActor @Sendable () -> Void) -> Void

    /// The live clock: a one-shot main-actor task sleep. Tests pass a manual
    /// clock instead, so no test waits. A dropped window is never cancelled:
    /// its id no longer matches when it fires.
    static let liveSettleClock: LidLockSettleClock = { delay, fire in
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            fire()
        }
    }

    private let defaults: UserDefaults
    private let source: LidStateSource
    private let stayAwakeMirror: ObservedStayAwakeMirror
    private let lockAvailable: @MainActor () -> Bool
    private let otherDisplayOnline: @MainActor () -> Bool?
    private let screenLocked: @MainActor () -> Bool?
    /// Wall clock (unix epoch seconds), for the failure line's time.
    private let now: @MainActor () -> Double
    /// The settle window's one-shot clock.
    private let after: LidLockSettleClock

    /// The last lid reading; a nil reading never replaces it. Only the lid
    /// path and the arming write it, never a display change.
    private var lastState: LidState?
    /// The open settle window's id; nil while none is open.
    private var pendingSettle: Int?
    private var settleCount = 0
    private var requestLock: (@MainActor () -> Void)?
    private var lockInFlight: (@MainActor () -> Bool)?
    private var changeHandler: (@MainActor () -> Void)?

    /// When the last lid-close lock was not confirmed; nil once any lock is
    /// confirmed or the switch goes off. In memory only.
    private(set) var lastFailureAt: Double?
    /// The lid could not be watched at the last refresh that wanted to.
    private(set) var signalFailed = false
    /// What the last close decided (observability for the tests and the
    /// log line; nothing reads it to act).
    private(set) var lastDecision: LidLockDecision?
    /// What started the last decision (observability, like `lastDecision`).
    private(set) var lastTrigger: LidLockTrigger?

    init(
        defaults: UserDefaults,
        source: LidStateSource,
        stayAwakeMirror: ObservedStayAwakeMirror,
        lockAvailable: @escaping @MainActor () -> Bool = { ScreenLockController.resolveLockFunction() != nil },
        otherDisplayOnline: @escaping @MainActor () -> Bool? = IOKitLidStateSource.otherDisplayOnline,
        screenLocked: @escaping @MainActor () -> Bool? = ScreenLockController.liveScreenIsLocked,
        now: @escaping @MainActor () -> Double = { Date().timeIntervalSince1970 },
        after: @escaping LidLockSettleClock = LidLockController.liveSettleClock
    ) {
        self.defaults = defaults
        self.source = source
        self.stayAwakeMirror = stayAwakeMirror
        self.lockAvailable = lockAvailable
        self.otherDisplayOnline = otherDisplayOnline
        self.screenLocked = screenLocked
        self.now = now
        self.after = after
    }

    /// The single construction site, gated by the debug-sim wiring predicate
    /// (checked first): nil in debugBattery mode, so no lid registration, no
    /// display read and no automatic lock exist there. Building the live
    /// source is one registry read; nothing is registered until
    /// `refreshArming`.
    static func makeIfEnabled(
        debugBattery: Bool,
        defaults: UserDefaults = .standard,
        stayAwakeMirror: ObservedStayAwakeMirror
    ) -> LidLockController? {
        guard LidLockPolicy.lidLockMayBeConstructed(debugBattery: debugBattery) else { return nil }
        return LidLockController(defaults: defaults, source: IOKitLidStateSource(), stayAwakeMirror: stayAwakeMirror)
    }

    // MARK: - The switch

    /// The one accessor the Settings switch and the decision at a close
    /// share, read live every time.
    var isEnabled: Bool {
        LidLockPolicy.enabled(stored: defaults.object(forKey: DefaultsKey.lidCloseLockEnabled))
    }

    /// Writes the switch; off also clears the failure line. Then re-arms.
    func setLidCloseLockEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: DefaultsKey.lidCloseLockEnabled)
        if !enabled {
            lastFailureAt = nil
        }
        refreshArming()
        notifyChanged()
    }

    var hasLid: Bool { source.hasLid }
    var isObserving: Bool { source.isRunning }

    // MARK: - Wiring

    /// `request` starts the menu's lock path (the lock icon's sequence);
    /// `inFlight` says whether a lock sequence is already running.
    func setLockHooks(request: @escaping @MainActor () -> Void, inFlight: @escaping @MainActor () -> Bool) {
        requestLock = request
        lockInFlight = inFlight
    }

    func setChangeHandler(_ handler: (@MainActor () -> Void)?) {
        changeHandler = handler
    }

    private func notifyChanged() {
        changeHandler?()
    }

    // MARK: - Arming

    /// Starts or stops watching to match the inputs now. Starting reads the
    /// lid as a baseline (a closed lid then is never a close); while
    /// watching, the baseline is read again, so a missed open cannot hide
    /// the next close.
    func refreshArming() {
        let wasObserving = source.isRunning
        let wasFailed = signalFailed
        let observe = LidLockPolicy.shouldObserve(enabled: isEnabled, lockAvailable: lockAvailable(),
                                                  hasLid: source.hasLid, stayAwake: stayAwakeMirror.value)
        if observe {
            if source.isRunning {
                rebaseline()
            } else if source.start({ [weak self] reading in self?.handle(reading) },
                                   displaysChanged: { [weak self] in self?.displaysChanged() }) {
                signalFailed = false
                lastState = nil
                rebaseline()
            } else {
                signalFailed = true
            }
        } else {
            if source.isRunning {
                source.stop()
            }
            signalFailed = false
            lastState = nil
            pendingSettle = nil
        }
        if source.isRunning != wasObserving || signalFailed != wasFailed {
            notifyChanged()
        }
    }

    private func rebaseline() {
        if let reading = source.currentState() {
            lastState = reading
        }
    }

    /// Clean-quit path: drop the registration and any open window.
    func disarmForShutdown() {
        source.stop()
        lastState = nil
        pendingSettle = nil
    }

    // MARK: - A reading

    private func handle(_ reading: LidState?) {
        if reading == nil {
            Self.logger.error("lid lock: lid state unreadable")
        }
        let edge = LidLockPolicy.isCloseEdge(from: lastState, to: reading)
        if let reading {
            lastState = reading
        }
        guard edge else { return }
        runDecision(for: .lidClose)
    }

    // MARK: - A display change

    /// The lid as the display path reads it: now, or the last reading when
    /// it cannot be read. With neither, nil, logged with one fixed line;
    /// nothing locks then.
    private func displayPathLid() -> LidState? {
        guard let lid = source.currentState() ?? lastState else {
            Self.logger.error("lid lock: displays changed — lid unreadable, not locking")
            return nil
        }
        return lid
    }

    /// A display reconfiguration ended while watching. With no window open
    /// and the lid closed (`displayPathLid`), one window opens; otherwise
    /// nothing. It never writes the lid baseline, so a close whose message
    /// comes later is still a close.
    private func displaysChanged() {
        guard pendingSettle == nil else { return }
        guard displayPathLid() == .closed else { return }
        settleCount &+= 1
        let id = settleCount
        pendingSettle = id
        Self.logger.notice("lid lock: displays changed with the lid closed — checking again shortly")
        after(LidLockPolicy.displaySettleSeconds) { [weak self] in
            self?.settleEnded(id)
        }
    }

    /// The end of a settle window; a dropped one does nothing. The lid is
    /// read again first (`displayPathLid`), then every other input, through
    /// the lid close's own decision.
    private func settleEnded(_ id: Int) {
        guard pendingSettle == id else { return }
        pendingSettle = nil
        guard let lid = displayPathLid() else { return }
        guard lid == .closed else {
            Self.logger.notice("lid lock: displays changed — lid open, not locking")
            return
        }
        runDecision(for: .lastDisplayGone)
    }

    // MARK: - The decision

    /// Reads every input now, runs `LidLockPolicy.decision(for:)`, logs the
    /// trigger's line and, on `.lock`, starts the menu's lock path. A lid
    /// close and the end of a settle window share it.
    private func runDecision(for trigger: LidLockTrigger) {
        let inputs = LidLockInputs(
            enabled: isEnabled,
            lockAvailable: lockAvailable(),
            stayAwake: stayAwakeMirror.value,
            otherDisplayOnline: otherDisplayOnline(),
            screenLocked: screenLocked(),
            lockInFlight: lockInFlight?() ?? false
        )
        let decision = LidLockPolicy.decision(for: inputs)
        lastDecision = decision
        lastTrigger = trigger
        switch (decision, trigger) {
        case (.lock, .lidClose):
            Self.logger.notice("lid lock: lid closed — locking")
            requestLock?()
        case (.lock, .lastDisplayGone):
            Self.logger.notice("lid lock: no other display left — locking")
            requestLock?()
        case (.skip(let reason), .lidClose):
            Self.logger.notice("lid lock: lid closed — not locking (\(reason.rawValue, privacy: .public))")
        case (.skip(let reason), .lastDisplayGone):
            Self.logger.notice("lid lock: displays changed — not locking (\(reason.rawValue, privacy: .public))")
        }
    }

    // MARK: - Outcomes

    /// Every lock outcome, from either origin, lands here before anything is
    /// presented (`LidLockPolicy.failureEffect`).
    func record(_ outcome: ScreenLockController.Outcome, origin: LockOrigin) {
        switch LidLockPolicy.failureEffect(outcome, origin: origin) {
        case .set:
            lastFailureAt = now()
            Self.logger.error("lid lock: lock not confirmed — display left on")
        case .clear:
            lastFailureAt = nil
            if origin == .lidClose {
                Self.logger.notice("lid lock: lock confirmed")
            }
        case .keep:
            break
        }
        notifyChanged()
    }
}
