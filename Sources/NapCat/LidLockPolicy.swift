import Foundation

/// Who asked for a lock: the panel's lock icon, or a lid close.
enum LockOrigin: Equatable, Sendable {
    case button
    case lidClose
}

/// What started a lid-lock decision: the lid closing, or the last other
/// display going away while the lid is closed. The log and the tests tell
/// them apart; both take the same lock path, as `LockOrigin.lidClose`.
enum LidLockTrigger: CaseIterable, Equatable, Sendable {
    case lidClose
    case lastDisplayGone
}

/// Why a lid close did not lock. The raw values are the log codes.
enum LidLockSkipReason: String, CaseIterable, Equatable, Sendable {
    case settingOff
    case unavailable
    case stayAwakeOff
    case stayAwakeUnknown
    case otherDisplay
    case alreadyLocked
    case lockInFlight
}

/// What one lid close does.
enum LidLockDecision: Equatable, Sendable {
    case lock
    case skip(LidLockSkipReason)
}

/// Everything a lid close decides on, read at the close itself, never at
/// arming. nil: the reading could not be taken.
struct LidLockInputs: Equatable, Sendable {
    var enabled: Bool
    var lockAvailable: Bool
    var stayAwake: Bool?
    var otherDisplayOnline: Bool?
    var screenLocked: Bool?
    var lockInFlight: Bool
}

/// One online display, as the lid lock reads it: whether it is the
/// built-in panel, and the vendor and model numbers macOS gives the monitor
/// on it.
struct LidLockDisplayReading: Equatable, Sendable {
    var isBuiltin: Bool
    var vendor: UInt32
    var model: UInt32
}

/// What a lock outcome does to the panel's lid-lock failure line.
enum LidLockFailureEffect: Equatable, Sendable {
    case set
    case clear
    case keep
}

/// The lid lock's pure rules (table-tested in LidLockPolicyTests).
enum LidLockPolicy {
    /// How long after a display change with the lid closed the lid and
    /// every input are read again: a display that drops and comes back
    /// within it (a cable reseated, a link retrained) keeps the Mac signed
    /// in.
    static let displaySettleSeconds: Double = 3

    /// The first failing condition wins, in this order: the switch, the
    /// lock's availability, Stay Awake (off, then unknown), another display,
    /// an already locked session, a lock already in flight. An unreadable
    /// display list or lock state does not stop the lock.
    static func decision(for inputs: LidLockInputs) -> LidLockDecision {
        guard inputs.enabled else { return .skip(.settingOff) }
        guard inputs.lockAvailable else { return .skip(.unavailable) }
        switch inputs.stayAwake {
        case .some(false): return .skip(.stayAwakeOff)
        case .none: return .skip(.stayAwakeUnknown)
        case .some(true): break
        }
        if inputs.otherDisplayOnline == true { return .skip(.otherDisplay) }
        if inputs.screenLocked == true { return .skip(.alreadyLocked) }
        if inputs.lockInFlight { return .skip(.lockInFlight) }
        return .lock
    }

    /// The vendor number of a display whose monitor macOS cannot identify:
    /// the four characters 'unkn'.
    static let unknownVendor: UInt32 = 0x756E_6B6E
    /// A model number that identifies no monitor: the four characters
    /// 'virt'.
    static let unidentifiedModel: UInt32 = 0x7669_7274
    /// The vendor or model number of a display with no monitor on it.
    static let noMonitor: UInt32 = 0xFFFF_FFFF
    /// A vendor number of zero names no vendor.
    static let noVendor: UInt32 = 0

    /// The vendor and model numbers that identify no monitor.
    static let unidentifiedVendors: Set<UInt32> = [noVendor, unknownVendor, noMonitor]
    static let unidentifiedModels: Set<UInt32> = [unidentifiedModel, noMonitor]

    /// A display counts as another display only when it is not the built-in
    /// panel and both its vendor number and its model number identify a
    /// monitor. A display without an identified monitor counts as none, so
    /// the lock runs.
    static func countsAsAnotherDisplay(_ display: LidLockDisplayReading) -> Bool {
        !display.isBuiltin
            && !unidentifiedVendors.contains(display.vendor)
            && !unidentifiedModels.contains(display.model)
    }

    /// Another display is online when any one online display counts.
    static func anotherDisplayOnline(_ displays: [LidLockDisplayReading]) -> Bool {
        displays.contains { countsAsAnotherDisplay($0) }
    }

    /// Only open to closed is a close. A lid already closed when watching
    /// starts is a baseline (nil to closed); closed to closed is the same
    /// message sent for a power change; a nil reading is never a close.
    static func isCloseEdge(from previous: LidState?, to next: LidState?) -> Bool {
        previous == .open && next == .closed
    }

    /// Watch the lid only while a close could lock: the switch on, the lock
    /// available, a lid, and Stay Awake observed on.
    static func shouldObserve(enabled: Bool, lockAvailable: Bool, hasLid: Bool, stayAwake: Bool?) -> Bool {
        enabled && lockAvailable && hasLid && stayAwake == true
    }

    /// The stored switch: unset reads ON, and so does any value that is not
    /// a Bool (it fails toward locking); a stored false or 0 reads OFF.
    static func enabled(stored: Any?) -> Bool {
        (stored as? Bool) ?? true
    }

    /// The debug-simulator wiring predicate: nothing of the lid lock is
    /// built in debugBattery mode.
    static func lidLockMayBeConstructed(debugBattery: Bool) -> Bool {
        !debugBattery
    }

    /// Any confirmed lock clears the line. An unconfirmed or unavailable
    /// lock from a lid close sets it; the lock icon's keep their own alert
    /// and leave the line as it is.
    static func failureEffect(_ outcome: ScreenLockController.Outcome, origin: LockOrigin) -> LidLockFailureEffect {
        switch outcome {
        case .success, .lockedButDisplaySleepFailed:
            return .clear
        case .lockNotVerified, .unavailable:
            return origin == .lidClose ? .set : .keep
        }
    }
}
