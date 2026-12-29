import Foundation
import QuartzCore

/// The clock a touch is told by: the seconds this phone has been awake since
/// it started, the clock of the system's own stamp on a touch
/// (`UITouch.timestamp`). A test seam, like `SheetClock`. Setting the phone's
/// date does not move it. The app reads it here alone; what it says is
/// compared and dropped.
struct TouchClock: Sendable {
    let now: @Sendable () -> TimeInterval

    static let system = TouchClock { CACurrentMediaTime() }
}

/// What a screen hands each control behind the gate (`GatedButton`): the
/// clock, and whether the app's scene is active.
struct TouchTerms: Sendable {
    let clock: TouchClock
    let isActive: Bool
}

/// Whether a control may take a touch (#422): only one that began on the
/// control itself, after it had stood as it stands, without a change, for
/// `time`. It holds how the control stands and since when, and nothing of what
/// changed it: any change starts the time anew, and a reading that changes
/// nothing does not. Nothing runs meanwhile; the moments are compared as a
/// touch comes.
struct TouchShield: Equatable, Sendable {
    /// The shield time, in seconds: the one constant for every control behind
    /// the gate.
    static let time: TimeInterval = 0.5

    /// What the control is for, and whether it can be used.
    struct Use: Equatable, Sendable {
        /// The prompt's ID, the reply card's slot, or the pairing's
        /// fingerprint.
        let target: [UInt8]
        /// The command as it is drawn, the draft, or the code as it is shown.
        let bytes: [UInt8]
        let isOffered: Bool
        /// Whether the app's scene is active.
        let isActive: Bool
    }

    /// How the control stands.
    struct Stand: Equatable, Sendable {
        /// Where it is on the screen; nil while that is not settled (its
        /// sheet slides, or it has not been laid out).
        let place: CGRect?
        let use: Use
    }

    /// One activation of the control.
    struct Activation: Equatable, Sendable {
        /// When it began: with its touch, or as it came where no touch made it.
        let began: TimeInterval
        /// Whether it began on the control itself. One that no touch made has
        /// no place, and is the control's own.
        let isOnControl: Bool
    }

    private(set) var stand: Stand?
    /// Since when it has stood so.
    private var since: TimeInterval = 0

    /// The control was read at `now` and stands as `read`.
    mutating func stands(_ read: Stand, at now: TimeInterval) {
        guard read != stand else { return }
        stand = read
        since = now
    }

    /// The control was seen on its way at `now`.
    mutating func moved(at now: TimeInterval) {
        since = now
    }

    /// Whether `activation` is taken.
    func takes(_ activation: Activation) -> Bool {
        guard let stand, stand.place != nil, stand.use.isOffered, stand.use.isActive, activation.isOnControl else { return false }
        return activation.began >= since + Self.time
    }
}

/// When and where the activation of a control began. A touch's activation
/// comes as the touch ends, and counts from the touch's beginning, however late
/// that is, and from where that was, wherever the finger went; one that no
/// touch made (VoiceOver's, a key's) begins as it comes, on the control.
struct TouchBeginning: Equatable, Sendable {
    private var first: TouchShield.Activation?
    /// When the last finger was seen to leave; nil while one is down.
    private var ended: TimeInterval?

    /// A finger came down at `moment`. While another is down already, the
    /// earlier beginning stands; of two at one moment, one that was not on the
    /// control.
    mutating func touchBegan(at moment: TimeInterval, isOnControl: Bool) {
        if let first, ended == nil, first.began < moment || (first.began == moment && isOnControl) { return }
        first = TouchShield.Activation(began: moment, isOnControl: isOnControl)
        ended = nil
    }

    /// The last finger was seen to leave at `now`.
    mutating func touchesEnded(at now: TimeInterval) {
        guard first != nil, ended == nil else { return }
        ended = now
    }

    /// The activation that comes at `now`: its touch's, while one is down and
    /// for the shield time after it left, so an activation that follows a
    /// touch is never taken for one of its own. A touch stamped later than
    /// `now` counts for no later than `now`.
    func ofActivation(at now: TimeInterval) -> TouchShield.Activation {
        let untouched = TouchShield.Activation(began: now, isOnControl: true)
        guard let first else { return untouched }
        if let ended, now >= ended + TouchShield.time { return untouched }
        return TouchShield.Activation(began: min(first.began, now), isOnControl: first.isOnControl)
    }
}
