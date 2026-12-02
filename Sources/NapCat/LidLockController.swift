import Foundation
import os

/// Locks the Mac when the lid closes while Stay Awake is on and no other
/// display is online: the lock icon's own sequence (lock, confirm the lock,
/// then the display off), started through the menu's one lock path.
///
/// Watching: the lid source is registered only while `shouldObserve` holds
/// (the switch on, the lock available, a lid, Stay Awake observed on), and
/// re-evaluated at launch, on every menu open, when Settings becomes key, on
/// every Stay Awake change and when the switch flips. A failed registration
/// shows the warning line and is retried at the next refresh.
///
/// At a close (open to closed only) every input is read again, then
/// `LidLockPolicy.decision(for:)` runs. A lock that is not confirmed sets the
/// failure line (an error, at top level in the panel); any confirmed lock
/// clears it. No line ever says that a lock happened.
///
/// Everything runs on the main actor: the source delivers on the main run
/// loop. Nothing here elevates, spawns or locks by itself.
@MainActor
final class LidLockController {
    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "lock")

    private let defaults: UserDefaults
    private let source: LidStateSource
    private let stayAwakeMirror: ObservedStayAwakeMirror
    private let lockAvailable: @MainActor () -> Bool
    private let otherDisplayOnline: @MainActor () -> Bool?
    private let screenLocked: @MainActor () -> Bool?
    /// Wall clock (unix epoch seconds), for the failure line's time.
    private let now: @MainActor () -> Double

    /// The last lid reading; a nil reading never replaces it.
    private var lastState: LidState?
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

    init(
        defaults: UserDefaults,
        source: LidStateSource,
        stayAwakeMirror: ObservedStayAwakeMirror,
        lockAvailable: @escaping @MainActor () -> Bool = { ScreenLockController.resolveLockFunction() != nil },
        otherDisplayOnline: @escaping @MainActor () -> Bool? = IOKitLidStateSource.otherDisplayOnline,
        screenLocked: @escaping @MainActor () -> Bool? = ScreenLockController.liveScreenIsLocked,
        now: @escaping @MainActor () -> Double = { Date().timeIntervalSince1970 }
    ) {
        self.defaults = defaults
        self.source = source
        self.stayAwakeMirror = stayAwakeMirror
        self.lockAvailable = lockAvailable
        self.otherDisplayOnline = otherDisplayOnline
        self.screenLocked = screenLocked
        self.now = now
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
            } else if source.start({ [weak self] reading in self?.handle(reading) }) {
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

    /// Clean-quit path: drop the registration.
    func disarmForShutdown() {
        source.stop()
        lastState = nil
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
        switch decision {
        case .lock:
            Self.logger.notice("lid lock: lid closed — locking")
            requestLock?()
        case .skip(let reason):
            Self.logger.notice("lid lock: lid closed — not locking (\(reason.rawValue, privacy: .public))")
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
