import CoreGraphics
import Foundation
import IOKit
import IOKit.pwr_mgt
import os

/// The lid of a portable Mac, as the power-management root domain reports it.
enum LidState: Equatable, Sendable {
    case open
    case closed
}

/// The lid signal and the display changes behind a protocol, so the lid
/// lock's tests drive them with a fake and never register anything with
/// IOKit or CoreGraphics.
///
/// Registration is not a lifetime thing: `start` is called while the lid lock
/// should watch (the switch on, the lock available, a lid, Stay Awake on) and
/// `stop` as soon as it should not, so with Stay Awake off nothing is
/// registered at all.
@MainActor
protocol LidStateSource: AnyObject {
    /// Whether this Mac has a lid (the root domain carries the clamshell
    /// property). Read once, at construction.
    var hasLid: Bool { get }
    /// The lid now; nil when it cannot be read.
    func currentState() -> LidState?
    /// Starts handing a fresh reading to `handler`, on the main actor, at
    /// every clamshell message, and calling `displaysChanged`, on the main
    /// actor, after every display reconfiguration. Both are registered
    /// together or not at all. False: a registration failed and nothing is
    /// left registered, so a later call may try again. Idempotent while
    /// running (both handlers are replaced).
    func start(_ handler: @escaping @MainActor (LidState?) -> Void,
               displaysChanged: @escaping @MainActor () -> Void) -> Bool
    /// Drops both registrations. Idempotent.
    func stop()
    /// True only while both are registered.
    var isRunning: Bool { get }
}

/// READER FILE (structural-isolation boundary): the only place the app
/// registers for the root domain's general-interest messages, reads the
/// clamshell property, reads the online display list and each display's
/// built-in flag, vendor number and model number, or registers for display
/// reconfigurations (`LidLockStructureTests` enforces this).
///
/// All of it is unprivileged: a general-interest notification, a registry
/// property read, the CoreGraphics display list, each display's numbers and
/// the reconfiguration callback need no root, no entitlement and no permission
/// prompt. Lid messages arrive on the main run loop in its common modes (the
/// `IOKitPowerSource` pattern), so readings keep arriving while the menu is
/// open; a display change is handed to the main actor from whichever thread
/// the system calls back on. Nothing here needs an acknowledgement.
@MainActor
final class IOKitLidStateSource: LidStateSource {
    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "lock")

    let hasLid: Bool

    private var handler: (@MainActor (LidState?) -> Void)?
    private var displayHandler: (@MainActor () -> Void)?
    private var rootDomain: io_registry_entry_t = 0
    private var notifyPort: IONotificationPortRef?
    private var notifier: io_object_t = 0
    private var runLoopSource: CFRunLoopSource?
    /// Deliberate self-retain while registered: the C callback holds an
    /// opaque pointer to this object, so it must outlive the registration.
    /// Balanced in `stop()`.
    private var selfReference: Unmanaged<IOKitLidStateSource>?
    /// The running source the display callback hands its changes to: set as
    /// the last step of a successful `start`, cleared first in `stop`. Weak,
    /// and the callback holds nothing else, so a late call reaches nothing.
    @MainActor private static weak var displayWatcher: IOKitLidStateSource?

    /// One registry read: whether the clamshell property exists.
    init() {
        let root = Self.matchRootDomain()
        hasLid = root != 0 && Self.clamshellProperty(of: root) != nil
        if root != 0 {
            IOObjectRelease(root)
        }
    }

    var isRunning: Bool { notifyPort != nil && displayHandler != nil }

    func currentState() -> LidState? {
        if rootDomain != 0 {
            return Self.lidState(fromClamshellProperty: Self.clamshellProperty(of: rootDomain))
        }
        let root = Self.matchRootDomain()
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        return Self.lidState(fromClamshellProperty: Self.clamshellProperty(of: root))
    }

    func start(_ handler: @escaping @MainActor (LidState?) -> Void,
               displaysChanged: @escaping @MainActor () -> Void) -> Bool {
        guard !isRunning else {
            self.handler = handler
            displayHandler = displaysChanged
            return true
        }
        let root = Self.matchRootDomain()
        guard root != 0 else {
            Self.logger.error("lid lock: could not watch the lid (kern \(KERN_FAILURE, privacy: .public))")
            return false
        }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
            IOObjectRelease(root)
            Self.logger.error("lid lock: could not watch the lid (kern \(KERN_RESOURCE_SHORTAGE, privacy: .public))")
            return false
        }
        let reference = Unmanaged.passRetained(self)
        var object: io_object_t = 0
        let result = IOServiceAddInterestNotification(port, root, kIOGeneralInterest, { refcon, _, messageType, _ in
            guard let refcon else { return }
            let source = Unmanaged<IOKitLidStateSource>.fromOpaque(refcon).takeUnretainedValue()
            // The port's run-loop source is on the main run loop only.
            MainActor.assumeIsolated { source.deliver(messageType: messageType) }
        }, reference.toOpaque(), &object)
        guard result == KERN_SUCCESS else {
            // Tear down what was built, so a later refresh may retry.
            reference.release()
            IONotificationPortDestroy(port)
            IOObjectRelease(root)
            Self.logger.error("lid lock: could not watch the lid (kern \(result, privacy: .public))")
            return false
        }
        // The display callback is the last registration: nothing after it
        // can fail. The lid's port is not on a run loop yet, so no message
        // has been delivered when this tears it down.
        let displayResult = CGDisplayRegisterReconfigurationCallback(Self.displayReconfigured, nil)
        guard displayResult == .success else {
            IOObjectRelease(object)
            IONotificationPortDestroy(port)
            IOObjectRelease(root)
            reference.release()
            Self.logger.error("lid lock: could not watch the displays (cg \(displayResult.rawValue, privacy: .public))")
            return false
        }
        let source = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.handler = handler
        displayHandler = displaysChanged
        rootDomain = root
        notifyPort = port
        notifier = object
        runLoopSource = source
        selfReference = reference
        Self.displayWatcher = self
        Self.logger.notice("lid lock: watching the lid")
        return true
    }

    func stop() {
        guard let port = notifyPort else { return }
        CGDisplayRemoveReconfigurationCallback(Self.displayReconfigured, nil)
        Self.displayWatcher = nil
        displayHandler = nil
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        IOObjectRelease(notifier)
        IONotificationPortDestroy(port)
        IOObjectRelease(rootDomain)
        handler = nil
        rootDomain = 0
        notifyPort = nil
        notifier = 0
        runLoopSource = nil
        Self.logger.notice("lid lock: stopped watching the lid")
        let reference = selfReference
        selfReference = nil
        reference?.release()
    }

    /// The kernel sets the property before it sends the message, so the
    /// property is read again here; the message's argument is not read.
    private func deliver(messageType: UInt32) {
        guard Self.isClamshellStateChange(messageType), let handler, rootDomain != 0 else { return }
        handler(Self.lidState(fromClamshellProperty: Self.clamshellProperty(of: rootDomain)))
    }

    /// A display reconfiguration ended. Nothing is read here: the handler
    /// reads what it needs, when it needs it.
    private func deliverDisplayChange() {
        displayHandler?()
    }

    // MARK: - Display changes

    /// The one display callback, named by both its registration and its
    /// removal: a second closure would be a second function pointer, and
    /// the removal would not match it. It reads the flags alone. The call
    /// made before a reconfiguration is skipped; the call made after it is
    /// handed to the main actor, from whichever thread it arrives on. The
    /// user data is nil: the running source is found through
    /// `displayWatcher`.
    private nonisolated static let displayReconfigured: CGDisplayReconfigurationCallBack = { _, flags, _ in
        guard IOKitLidStateSource.isAfterReconfiguration(flags) else { return }
        Task { @MainActor in IOKitLidStateSource.displayWatcher?.deliverDisplayChange() }
    }

    /// Pure: only the call made after a reconfiguration counts (the display
    /// list is current then); the call made before it carries the begin
    /// flag, alone or with others.
    nonisolated static func isAfterReconfiguration(_ flags: CGDisplayChangeSummaryFlags) -> Bool {
        !flags.contains(.beginConfigurationFlag)
    }

    // MARK: - The clamshell property

    /// `kAppleClamshellStateKey` from the SDK's power-management header:
    /// true when the lid is closed, false when open, absent without a lid.
    nonisolated static let clamshellStateKey = "AppleClamshellState"

    /// Pure: a Bool reads as the lid; anything else, or nothing, is nil.
    nonisolated static func lidState(fromClamshellProperty value: Any?) -> LidState? {
        guard let closed = value as? Bool else { return nil }
        return closed ? .closed : .open
    }

    private nonisolated static func matchRootDomain() -> io_registry_entry_t {
        IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    }

    private nonisolated static func clamshellProperty(of root: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(root, clamshellStateKey as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
    }

    // MARK: - Message constants

    /// `iokit_family_msg(sub, message)` from the SDK's IOKit message header.
    /// The macro does not import into Swift, so its arithmetic is reproduced
    /// as written: `sys_iokit | sub | message`, where
    /// `sys_iokit = err_system(0x38) = (0x38 & 0x3f) << 26` (0xE000_0000)
    /// and a subsystem is `err_sub(n) = (n & 0xfff) << 14`.
    nonisolated static func iokitFamilyMessage(subsystem: UInt32, _ message: UInt32) -> UInt32 {
        let sysIOKit: UInt32 = (0x38 & 0x3F) << 26
        let sub: UInt32 = (subsystem & 0xFFF) << 14
        return sysIOKit | sub | message
    }

    /// `sub_iokit_powermanagement` is `err_sub(13)`.
    nonisolated static let powerManagementSubsystem: UInt32 = 13

    /// `kIOPMMessageClamshellStateChange`: 0xE003_4100. The root domain also
    /// sends it when only the sleep-on-close flag changes (power plugged in
    /// or out), which the close-edge rule reads as no close.
    nonisolated static let clamshellStateChangeMessage = iokitFamilyMessage(subsystem: powerManagementSubsystem, 0x100)

    nonisolated static func isClamshellStateChange(_ messageType: UInt32) -> Bool {
        messageType == clamshellStateChangeMessage
    }

    // MARK: - Another display

    /// Whether another display is online (active, mirrored or sleeping), as
    /// `LidLockPolicy.anotherDisplayOnline` answers it: read at the close,
    /// never cached. Each online display is read for whether it is the
    /// built-in panel and for its monitor's vendor and model numbers. nil
    /// when the list cannot be read.
    nonisolated static func otherDisplayOnline() -> Bool? {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return nil }
        guard count > 0 else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return nil }
        let readings = displays.prefix(Int(count)).map { display in
            LidLockDisplayReading(isBuiltin: CGDisplayIsBuiltin(display) != 0, vendor: CGDisplayVendorNumber(display),
                                  model: CGDisplayModelNumber(display))
        }
        return LidLockPolicy.anotherDisplayOnline(readings)
    }
}
