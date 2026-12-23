import AppKit
import os

/// The icon's animations: one cat, drawn on one scale and one ground line.
/// Frame PNGs live in the app bundle under Resources/frames/ and are rendered
/// by scripts/render_frames.swift (`make frames`): idle from the hand-drawn
/// art in art/idle, the other sets from the art made from it in art/run.
enum FrameSet: String, CaseIterable, Sendable {
    /// The running cat: six strides, looped.
    case run
    /// One big jump. It starts and ends where the run loop does.
    case rare
    /// Getting up: from the upright sit through a stretch into the run.
    case rise
    /// Braking, one turn around himself, sitting down upright.
    case down
    /// The hand-drawn 17-frame groom→sit cycle.
    case idle
    /// Charging is paused: the upright sit that ends the idle cycle. It uses
    /// two frames of that set and has no files of its own.
    case sit

    /// Pixels of every @1x frame, which are also the points it covers in the
    /// menu bar (the @2x asset is exactly twice this). One size for all sets,
    /// so the icon keeps its width whatever the cat does. The height is the
    /// icon's locked render height (user decision 2026-07-10).
    static let baseSize = (width: 27, height: 21)

    var frameCount: Int {
        switch self {
        case .run: return 52
        case .rare: return 30
        case .rise: return 29
        case .down: return 83
        case .idle: return 17
        case .sit: return 2
        }
    }

    /// Base names of the frame files on disk ("run0" → run0.png + run0@2x.png).
    var frameNames: [String] {
        if self == .sit { return ["idle16", "idle15"] }
        return (0..<frameCount).map { "\(rawValue)\($0)" }
    }

    /// The order the engine shows this set's frames in, as ASSET indices into
    /// `frameNames` (an asset may appear more than once, never twice in a
    /// row). Every set but idle plays its frames straight through.
    /// idle plays the 17 frames forward (paw-lick 0–4, paw lowers 5–11,
    /// settles into the sit 12–16), then a RETURN
    /// TRANSITION of existing lowering frames in reverse, every second one —
    /// the cat raises its paw quicker than it lowered it — so the wrap back to
    /// the paw-lick no longer jumps straight from the upright sit (user ruling
    /// 2026-11-19: no new art).
    var playbackSequence: [Int] {
        switch self {
        case .idle: return Array(0..<frameCount) + [15, 13, 11, 9, 7, 5]
        case .run, .rare, .rise, .down, .sit: return Array(0..<frameCount)
        }
    }
}

/// Drives the animated status-item icon: a pure state → (frame set, fps)
/// mapping plus a main-runloop timer that walks the set's `playbackSequence`
/// and reports each frame's asset index through `onFrame` (PLAN.md ADR §10).
///
/// Locked mapping (user decision 2026-07-09; idle amended 2026-11-19):
///   stay-awake ON            → run  @ 10 fps
///   else charging paused     → sit  @  1 fps
///   else                     → idle @ `idleFPS` (3 fps)
///   screens asleep           → nil  (timer stopped)
///
/// Idle is the user's hand-drawn 17-frame groom→sit cycle (it replaced the
/// static grooming-cat "sleep" still, user ruling 2026-11-19), looped
/// continuously at `idleFPS`: forward through the 17 frames, then the
/// reversed paw-raise return transition (`FrameSet.playbackSequence`).
///
/// PRIORITY: stay-awake beats charge-paused — while both are true the cat
/// runs, because running signals "an awake purpose is active"; the sit pose
/// returns as soon as stay-awake turns off while the pause holds.
///
/// The timer restarts cleanly on any state change (sequence position and
/// frame index reset to 0); a no-op state update never resets the phase.
/// `tickCount` is cumulative and is logged when the screens sleep and when
/// the animation resumes, so the morning `pmset displaysleepnow` check can
/// prove the timer stopped (identical counts across the dark window).
@MainActor
final class AnimationEngine: NSObject {
    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "animation")

    // MARK: Inputs

    private(set) var stayAwakeOn = false
    private(set) var chargePaused = false
    /// Tracked from NSWorkspace.screensDidSleep/DidWake once `start()` ran.
    private(set) var screenAwake = true

    // MARK: Outputs / state

    /// nil while the animation is stopped (screens asleep).
    private(set) var currentSet: FrameSet?
    private(set) var currentFPS: Double = 0
    /// The ASSET index on screen (what `onFrame` last reported) — always
    /// `sequence[sequencePosition]`.
    private(set) var frameIndex = 0
    /// Cursor into the current set's `playbackSequence`.
    private(set) var sequencePosition = 0
    /// The current set's `playbackSequence`, captured when the set starts.
    private var sequence: [Int] = []
    /// Cumulative timer fires — the hook for the display-sleep pause check.
    private(set) var tickCount = 0

    /// Receives every frame to display (set + ASSET index into
    /// `frameNames`). StatusItemController hands this to its
    /// FrameStripView.
    var onFrame: ((FrameSet, Int) -> Void)?

    var isAnimating: Bool { currentSet != nil }

    /// Tests pass false so no real Timer ever lands on the main runloop
    /// (they drive `tick()` manually); production uses the default.
    private let schedulesTimers: Bool
    private var timer: Timer?

    init(schedulesTimers: Bool = true) {
        self.schedulesTimers = schedulesTimers
        super.init()
    }

    // MARK: - Pure mapping (unit-tested; the locked table above)

    /// Cadence of the idle groom→sit cycle — the ONE tunable for how fast the
    /// idle cat moves (its 23-step playback sequence at 3 fps ≈ a 7.7 s
    /// loop). User pick from real-size previews, 2026-11-19: continuous 3 fps.
    nonisolated static let idleFPS: Double = 3.0

    nonisolated static func frameSet(
        stayAwakeOn: Bool,
        chargePaused: Bool,
        screenAwake: Bool
    ) -> (set: FrameSet, fps: Double)? {
        guard screenAwake else { return nil }
        if stayAwakeOn { return (.run, 10) }
        if chargePaused { return (.sit, 1) }
        return (.idle, idleFPS)
    }

    /// Pure restart decision: any change of set or fps (including to/from
    /// stopped) restarts the animation at frame 0; identical selections keep
    /// the current phase.
    nonisolated static func shouldRestart(
        from old: (set: FrameSet, fps: Double)?,
        to new: (set: FrameSet, fps: Double)?
    ) -> Bool {
        old?.set != new?.set || old?.fps != new?.fps
    }

    // MARK: - Lifecycle

    /// Registers the screen sleep/wake observers and applies the current
    /// state. Mirrors the ChargeLimiter.start() pattern.
    func start() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(screensDidSleepNotification(_:)),
                           name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(screensDidWakeNotification(_:)),
                           name: NSWorkspace.screensDidWakeNotification, object: nil)
        apply()
    }

    /// App-state inputs come from the SAME observed state the menu renders
    /// (MenuStateModel mirrors): observed pmset state and
    /// ChargeLimiter.featureState == .paused.
    func setAppState(stayAwakeOn: Bool, chargePaused: Bool) {
        self.stayAwakeOn = stayAwakeOn
        self.chargePaused = chargePaused
        apply()
    }

    // MARK: - Screen sleep / wake (ADR §10)

    @objc private func screensDidSleepNotification(_ notification: Notification) {
        handleScreensDidSleep()
    }

    @objc private func screensDidWakeNotification(_ notification: Notification) {
        handleScreensDidWake()
    }

    /// Internal (not private) so tests can drive the transition directly.
    func handleScreensDidSleep() {
        screenAwake = false
        apply()
    }

    func handleScreensDidWake() {
        screenAwake = true
        apply()
    }

    // MARK: - Timer

    /// One animation step: advance the cursor through the playback sequence
    /// (wrapping to its start) and show that asset. Called by the repeating
    /// timer; internal so tests can advance frames without real time.
    func tick() {
        guard let set = currentSet else { return }
        tickCount += 1
        sequencePosition = (sequencePosition + 1) % sequence.count
        frameIndex = sequence[sequencePosition]
        onFrame?(set, frameIndex)
    }

    @objc private func timerFired(_ timer: Timer) {
        tick()
    }

    private func apply() {
        let target = Self.frameSet(
            stayAwakeOn: stayAwakeOn,
            chargePaused: chargePaused,
            screenAwake: screenAwake
        )
        let current: (set: FrameSet, fps: Double)? = currentSet.map { (set: $0, fps: currentFPS) }
        guard Self.shouldRestart(from: current, to: target) else { return }

        timer?.invalidate()
        timer = nil

        guard let target else {
            currentSet = nil
            currentFPS = 0
            Self.logger.notice("animation paused (screens asleep) tickCount=\(self.tickCount)")
            return
        }

        currentSet = target.set
        currentFPS = target.fps
        sequence = target.set.playbackSequence
        sequencePosition = 0
        frameIndex = sequence[0]
        onFrame?(target.set, frameIndex)

        if schedulesTimers {
            let interval = 1.0 / target.fps
            let newTimer = Timer(
                timeInterval: interval,
                target: self,
                selector: #selector(timerFired(_:)),
                userInfo: nil,
                repeats: true
            )
            newTimer.tolerance = interval / 10
            // .common so the animation keeps running while the menu is open
            // (menu tracking runs the runloop in event-tracking mode).
            RunLoop.main.add(newTimer, forMode: .common)
            timer = newTimer
        }
        Self.logger.notice("animation → \(target.set.rawValue, privacy: .public) @ \(target.fps, privacy: .public) fps, tickCount=\(self.tickCount)")
    }
}
