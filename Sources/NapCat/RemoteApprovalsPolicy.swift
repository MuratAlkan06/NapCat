import NapCatWire

// F4 slice S2: the Mac's remote-approvals toggle and its kill switch, as pure
// state. Design: design/remote-approvals.md (opt-in on both sides, the kill
// switch). I/O-free — no socket, no defaults, no clock, no logging: the
// controller (RemoteApprovalsController) feeds it events and performs the
// effects it returns, so every rule here is a table row in
// RemoteApprovalsPolicyTests.
//
// Fail-dark: nothing here forwards a prompt. Listening means NapCat hears a
// wired session's prompts; a prompt leaves this Mac only through the
// toggle's arming check (#316, in RemoteApprovalsController: the switch, a
// live record path and a paired iPhone, read as each prompt opens), and
// every other prompt is kept local. The channel server passes an answer
// back to Claude Code only while its own answer switch is on, and then only
// for a listed command it marked itself (#326).

/// Where the Mac side of remote approvals stands.
enum RemoteApprovalsPhase: Equatable, Sendable {
    /// Switched off — the default. Nothing exists: no socket, no probe, no
    /// listener, so a wired session finds nothing of NapCat's to connect to
    /// (the seam checks the listener's user, not which program it is).
    case off
    /// Switched on and listening on the seam: prompts are classified and
    /// audited; one goes to the paired iPhone only through the arming check
    /// (#316), and every other stays on this Mac.
    case listening
    /// Switched on, but the seam's socket could not be opened (or has not
    /// been confirmed yet): nothing listens and every prompt stays local.
    case unavailable
}

/// What one transition asks the controller to do.
enum RemoteApprovalsEffect: Equatable, Sendable {
    /// Build the seam host if there is none yet and start listening; report
    /// the outcome back as `.listened(_:)`.
    case startListening
    /// The kill switch: every open prompt is withdrawn, every channel server
    /// is disconnected, and the socket is removed.
    case stopListening
    /// Read the managed-settings channel policy, and report it back as
    /// `.probed(_:)`.
    case probe
    /// Stop remote control: the owner's re-arm at the Mac — the stop
    /// record's one deletion, a later read confirming it gone, then the flag
    /// and the fact cleared — reported back as `.rearmed(_:)` or
    /// `.rearmFailed`.
    case rearm
}

/// What can happen to the toggle.
enum RemoteApprovalsEvent: Equatable, Sendable {
    /// The stored toggle as read: at launch and on every menu or Settings
    /// open. While the owner's off is kept (#213), a stored `true` changes
    /// nothing.
    case toggle(Bool)
    /// The owner turned it off in NapCat (the menu, Settings, or Unpair's
    /// kill switch): the kill switch, and the off is kept (#213).
    case ownerOff
    /// The owner turned it on in NapCat, with the store's read-back of that
    /// write: `true` releases a kept off and turns it on; `false` (a veto)
    /// keeps it off and releases nothing.
    case ownerOn(Bool)
    /// The outcome of a `.startListening`.
    case listened(Bool)
    /// The outcome of a `.probe`.
    case probed(ChannelPolicyFinding)
    /// The menu or the Settings window opened: while on, the policy is read
    /// again and a socket that could not be opened is tried again.
    case refresh
    /// NapCat is quitting: a hard stop, final.
    case shutdown
    /// Stop remote control: a stop record was found, or a stop is in force
    /// on this Mac (`RemoteStopGate`). The kill switch, and the off is kept:
    /// no read of the stored toggle and no owner's switch-on turns it on
    /// while the stop is in force; the owner's switch-on asks for the
    /// re-arm instead.
    case remoteStop
    /// A `.rearm` confirmed the stop record gone and cleared the flag and
    /// the fact, then wrote the switch on: with the store's read-back of
    /// that write, as `.ownerOn` carries it. A stop found since leaves
    /// this nothing to do.
    case rearmed(Bool)
    /// A `.rearm` did not confirm the stop record gone: the stop stays in
    /// force.
    case rearmFailed
}

/// The toggle's state machine. Default OFF; only a stored `true` turns it on,
/// and not while the owner's off is kept or a remote stop is in force.
struct RemoteApprovalsState: Equatable, Sendable {
    private(set) var phase: RemoteApprovalsPhase = .off
    /// The last policy reading, while on (cleared by the kill switch).
    private(set) var finding: ChannelPolicyFinding?
    /// After `.shutdown` nothing starts again.
    private(set) var shutDown = false
    /// The owner's off is kept (#213): set by the owner's off, cleared only
    /// by an owner's on the store confirms. While set, the phase is `.off`
    /// and no read of the stored toggle turns it on. A stored off never
    /// sets it.
    private(set) var offKept = false
    /// A remote stop is in force: set by `.remoteStop`, cleared only by a
    /// re-arm that reports the stop gone. While set, the phase is `.off`,
    /// and neither a read of the stored toggle nor the owner's switch-on
    /// turns it on.
    private(set) var stopped = false
    /// The owner's re-arm is out: set by the owner's switch-on while a stop
    /// is in force, cleared by its outcome, the owner's off, a stop found
    /// and the quit — so a late outcome changes nothing.
    private(set) var rearming = false
    /// The last re-arm did not confirm the stop gone.
    private(set) var rearmFailed = false

    var enabled: Bool { phase != .off }

    /// Turning on is pessimistic: the phase reads `.unavailable` until the
    /// listen is confirmed, so nothing ever claims a socket that is not
    /// there. Turning off — from either on phase — is the kill switch, every
    /// time; turning off what is already off does nothing. The owner's two
    /// gestures do what the stored toggle's value does, and also keep or
    /// release the owner's off.
    mutating func apply(_ event: RemoteApprovalsEvent) -> [RemoteApprovalsEffect] {
        guard !shutDown else { return [] }
        switch (event, phase) {
        case (.remoteStop, _):
            stopped = true
            offKept = true
            rearming = false
            return apply(.toggle(false))
        case (.ownerOn, _) where stopped:
            guard !rearming else { return [] }
            rearming = true
            rearmFailed = false
            return [.rearm]
        case (.rearmed(let readBack), _):
            guard rearming, stopped else { return [] }
            rearming = false
            stopped = false
            return apply(.ownerOn(readBack))
        case (.rearmFailed, _):
            guard rearming else { return [] }
            rearming = false
            rearmFailed = true
            return []
        case (.toggle(true), _) where stopped:
            return []
        case (.ownerOff, _):
            offKept = true
            rearming = false
            return apply(.toggle(false))
        case (.ownerOn(let readBack), _):
            if readBack { offKept = false }
            return apply(.toggle(readBack))
        case (.toggle(true), _) where offKept:
            return []
        case (.toggle(true), .off):
            phase = .unavailable
            return [.startListening, .probe]
        case (.toggle(true), _):
            return []
        case (.toggle(false), .off):
            return []
        case (.toggle(false), _):
            return killSwitch()
        case (.listened, .off):
            // A late outcome for a listen the kill switch already undid.
            return []
        case (.listened(let started), _):
            phase = started ? .listening : .unavailable
            return []
        case (.probed, .off):
            return []
        case (.probed(let reading), _):
            finding = reading
            return []
        case (.refresh, .off):
            return []
        case (.refresh, .listening):
            return [.probe]
        case (.refresh, .unavailable):
            return [.startListening, .probe]
        case (.shutdown, .off):
            shutDown = true
            rearming = false
            return []
        case (.shutdown, _):
            shutDown = true
            rearming = false
            return killSwitch()
        }
    }

    private mutating func killSwitch() -> [RemoteApprovalsEffect] {
        phase = .off
        finding = nil
        return [.stopListening]
    }
}

/// What keeps the answer to a prompt on this Mac instead of letting the
/// paired iPhone give it: the first of the three conditions that fails
/// (`RemoteApprovalsPolicy.hold`).
enum RemoteApprovalsHold: Equatable, Sendable {
    /// The toggle is off.
    case off
    /// The toggle is on, but no iPhone is paired.
    case notPaired
    /// On and paired, but no live record path reaches the iPhone (#316: this
    /// build cannot reach iCloud).
    case noRecordPath
}

enum RemoteApprovalsPolicy {
    /// In debugBattery mode the feature is STRUCTURALLY absent (the shape of
    /// `LidGuardPolicy.lidGuardMayBeConstructed`): no toggle, no socket.
    static func remoteApprovalsMayBeConstructed(debugBattery: Bool) -> Bool {
        !debugBattery
    }

    /// Whether remote answers are held, and why: nil only when the toggle is
    /// on, an iPhone is paired and the live record path exists; otherwise the
    /// first of those that fails, in that order. The caller reads each fact.
    /// The answer only shapes what the toggle row says: nothing is handed to
    /// the seam host, whose arming check (#316) reads the facts itself.
    static func hold(enabled: Bool, paired: Bool, recordPath: Bool) -> RemoteApprovalsHold? {
        guard enabled else { return .off }
        guard paired else { return .notPaired }
        guard recordPath else { return .noRecordPath }
        return nil
    }

    /// The switch's key (`DefaultsKey.remoteApprovalsAnswersEnabled`,
    /// #326) as stored, read twice (#205): `stored` is
    /// what the app's OWN persistent domain holds, `searched` what the
    /// defaults search list reads — where a launch argument, a managed
    /// setting or a per-host value (`defaults -currentHost`) outranks the
    /// app's domain, and the global domain and the registered defaults sit
    /// below it. ON only when both are a Bool `true`: unset, `false`, or
    /// anything else — a hand-written string, a number other than 0/1 —
    /// reads as OFF, so a junk value never arms a remote-control feature. A
    /// value outside the app's own domain can turn it off (one that outranks
    /// it disagrees) but never on (the app's own domain does not hold it).
    static func enabled(stored: Any?, searched: Any?) -> Bool {
        (stored as? Bool) == true && (searched as? Bool) == true
    }

    /// The prompt lifetime's choices in seconds, ascending (#303): how long
    /// a prompt sent to the iPhone stays answerable there — 5, 10, 15, 30,
    /// 45 or 60 minutes. Every one lies inside the wire's bounds, and the
    /// longest is the wire's longest.
    static let promptLifetimeChoices: [Int] = [300, 600, 900, 1_800, 2_700, 3_600]

    /// The lifetime when nothing on the list is stored: 30 minutes.
    static let defaultPromptLifetimeSeconds: Int = 1_800

    /// `remoteApprovalsPromptLifetimeSeconds` as the app's own domain holds
    /// it: an Int on the list is the lifetime; anything else — unset, text,
    /// a fraction, a number off the list — reads as the default, never as
    /// the nearest choice, so a junk value never selects the longest.
    static func promptLifetimeSeconds(stored: Any?) -> Int {
        guard let seconds = stored as? Int, promptLifetimeChoices.contains(seconds) else { return defaultPromptLifetimeSeconds }
        return seconds
    }
}
