import Foundation
import os

// F4: Stop remote control, the Mac's half for approvals. Design:
// design/remote-approvals.md, "Stop remote control".
//
// ONE STOPPED FACT, in memory, read from any queue without waiting on
// another: set at construction from the persisted flag
// (`DefaultsKey.remoteControlStopped`; anything but absent or a Bool false
// reads stopped), and set by the handler a found stop runs. The record store
// reads it at its own gates and runs the handler on the seam's queue the
// moment it judges a stop found, so from then on that store reads no
// decision and submits no save, before the main actor runs.
//
// THE HANDLER, pinned whole (`stopFound`): PERSIST FIRST — the
// remote-approvals switch and the Replies switch off, and the flag, written
// to the app's own domain and read back — THEN THE FACT, THEN ACT: the kill
// switch of both, on the main actor. A write that does not read back still sets the fact and acts, with
// a closed code. Nothing here deletes or writes the stop record.
//
// ONE CLEARING SITE (`clear`, pinned whole), the owner's re-arm at the Mac
// alone, once the stop record's deletion and a later read confirmed it gone:
// the flag cleared and read back clear, then the fact cleared — and only if
// no stop was found since the re-arm began (`generation`). No read of the
// store, no launch and no absent read clears anything.
//
// UNPRIVILEGED — no sudo, no subprocess, no CloudKit, no keychain.

/// The gate's log lines: a closed vocabulary, never a record or a topic.
enum RemoteStopAudit: String, Equatable, Sendable {
    /// A stop record was found: both switches are off and the flag written.
    case found = "remoteStop.found"
    /// A switch's off or the flag did not read back: the fact is set and
    /// the kill switch runs all the same.
    case persistUnconfirmed = "remoteStop.persistUnconfirmed"
    /// The owner's re-arm confirmed the stop record gone and cleared the
    /// flag and the fact: the normal switch-on follows.
    case rearmed = "remoteStop.rearmed"
    /// The re-arm's deletion did not read deleted or already gone: the stop
    /// stays in force.
    case rearmNotDeleted = "remoteStop.rearm.notDeleted"
    /// The re-arm's read found the stop record there: it stays in force.
    case rearmStillThere = "remoteStop.rearm.stillThere"
    /// The re-arm's read was not read: the stop stays in force.
    case rearmUnreached = "remoteStop.rearm.unreached"
    /// The flag did not read back clear, or a stop was found since the
    /// re-arm began: the stop stays in force.
    case rearmNotCleared = "remoteStop.rearm.notCleared"
}

enum RemoteStopLog {
    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "approvals")

    static func record(_ event: RemoteStopAudit) {
        logger.notice("\(event.rawValue, privacy: .public)")
    }
}

/// The stopped fact, the handler a found stop runs, and the flag it keeps.
final class RemoteStopGate: @unchecked Sendable {
    private let lock = NSLock()
    /// The stopped fact.
    private var stopped: Bool
    /// Writes both switches off and the flag, then reads them back: true
    /// when all three read back.
    private let persist: @Sendable () -> Bool
    private let audit: @Sendable (RemoteStopAudit) -> Void
    /// What the handler runs once the fact is set: set once, by the
    /// wiring (`setAction`).
    private var act: @Sendable () -> Void = {}
    /// How many stops were found: raised by the handler, so a re-arm that
    /// began before one clears nothing.
    private var generation = 0
    /// Clears the flag, then reads it back: true when it reads clear.
    private let clearFlag: @Sendable () -> Bool

    /// `stopped`: the persisted flag as read at launch (`reading`).
    /// `persist`: the switch's off and the flag's write, read back.
    /// `clearFlag`: the flag's clearing, read back.
    init(stopped: Bool, persist: @escaping @Sendable () -> Bool, clearFlag: @escaping @Sendable () -> Bool,
         audit: @escaping @Sendable (RemoteStopAudit) -> Void = RemoteStopLog.record) {
        self.stopped = stopped
        self.persist = persist
        self.clearFlag = clearFlag
        self.audit = audit
    }

    /// The app's gate over the app's own domain in the standard defaults
    /// (`domain`: its name): the fact read from the flag, and the handler's
    /// write of the switch's off and the flag there, read back.
    static func stored(domain: String) -> RemoteStopGate {
        RemoteStopGate(stopped: storedFlag(.standard, domain: domain), persist: { persistStop(.standard, domain: domain) },
                       clearFlag: { clearStop(.standard, domain: domain) })
    }

    /// Whether a stop is in force on this Mac, from any queue; waits on no
    /// queue but the lock's own brief hold.
    var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    /// The wiring's one call: what the handler runs once the fact is set.
    func setAction(_ action: @escaping @Sendable () -> Void) {
        lock.lock()
        act = action
        lock.unlock()
    }

    /// THE handler a found stop runs, from any queue (pinned whole): persist
    /// first, then the fact, then act. A write that does not read back still
    /// sets the fact and acts, with a closed code.
    func stopFound() {
        lock.lock()
        let kept: Bool = persist()
        stopped = true
        generation += 1
        let action = act
        lock.unlock()
        audit(kept ? .found : .persistUnconfirmed)
        action()
    }

    /// How many stops were found so far: what a re-arm reads as it begins.
    var currentGeneration: Int {
        lock.lock()
        defer { lock.unlock() }
        return generation
    }

    /// THE flag's and the fact's one clearing site (pinned whole), the
    /// owner's re-arm alone, after it confirmed the stop record gone: only
    /// while a stop is in force and none was found since `expected` was
    /// read, the flag is cleared and must read back clear, then the fact is
    /// cleared. False otherwise, and the fact stays.
    func clear(ifGeneration expected: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard stopped, generation == expected, clearFlag() else { return false }
        stopped = false
        return true
    }

    /// One closed code of the re-arm's.
    func log(_ event: RemoteStopAudit) {
        audit(event)
    }

    /// The flag as read, failing closed: stopped unless both the app's own
    /// domain (`stored`) and the search list (`searched`) hold nothing or a
    /// Bool false there.
    static func reading(stored: Any?, searched: Any?) -> Bool {
        !(isClear(stored) && isClear(searched))
    }

    /// Nothing there, or a Bool false (not a number that bridges to one).
    static func isClear(_ value: Any?) -> Bool {
        guard let value else { return true }
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return false }
        return !number.boolValue
    }

    /// The flag as NapCat reads it: the app's OWN persistent domain
    /// (`domain`: its name) and the defaults search list (`reading`).
    static func storedFlag(_ defaults: UserDefaults, domain: String) -> Bool {
        reading(stored: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteControlStopped],
                searched: defaults.object(forKey: DefaultsKey.remoteControlStopped))
    }

    /// THE flag's write: the remote-approvals switch and the Replies switch
    /// off, then the flag, in the app's own domain; true when, read back,
    /// both switches read off and the app's own domain holds the flag as a
    /// Bool true.
    static func persistStop(_ defaults: UserDefaults, domain: String) -> Bool {
        defaults.set(false, forKey: DefaultsKey.remoteApprovalsAnswersEnabled)
        defaults.set(false, forKey: DefaultsKey.remoteApprovalsRepliesEnabled)
        defaults.set(true, forKey: DefaultsKey.remoteControlStopped)
        let own: Any? = defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteControlStopped]
        return !RemoteApprovalsController.storedToggle(defaults, domain: domain)
            && RepliesController.stored(defaults, domain: domain).readsOff && isTrue(own)
    }

    /// THE flag's clearing, in the app's own domain: true when, read back,
    /// it reads clear in the app's own domain and on the search list.
    static func clearStop(_ defaults: UserDefaults, domain: String) -> Bool {
        defaults.removeObject(forKey: DefaultsKey.remoteControlStopped)
        return !storedFlag(defaults, domain: domain)
    }

    /// A Bool true (not a number that bridges to one).
    static func isTrue(_ value: Any?) -> Bool {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return false }
        return number.boolValue
    }
}
