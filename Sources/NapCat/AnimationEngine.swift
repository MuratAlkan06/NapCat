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

    /// Frames a second. The slow idle cycle (its 23-step playback sequence
    /// ≈ a 7.7 s loop) is a user pick from real-size previews, 2026-11-19.
    var fps: Double {
        switch self {
        case .run, .rare, .rise, .down: return 15
        case .idle: return 3
        case .sit: return 1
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
/// mapping plus a main-runloop timer that shows one frame after the other and
/// reports each frame's asset index through `onFrame`.
///
/// Locked mapping (user decision 2026-07-09; idle amended 2026-11-19):
///   stay-awake ON            → run
///   else charging paused     → sit
///   else                     → idle
///   screens asleep           → nil  (timer stopped)
///
/// PRIORITY: stay-awake beats charge-paused — while both are true the cat
/// runs, because running signals "an awake purpose is active"; the sit pose
/// returns as soon as stay-awake turns off while the pause holds.
///
/// The mapping says what the cat ends up doing. A change of it takes him there
/// by the way `CatMotion` plans: he gets up before he runs, and brakes, turns
/// round once and sits down when he stops. At launch and when the screens wake
/// there is no way: he is in the set at once, from its start. While he runs he
/// makes a big jump now and then (`CatMotion.loopsBeforeAJump`).
///
/// The timer runs at the rate of the set on screen and restarts when a change
/// of state moves the cat to another frame at once; a no-op state update never
/// resets the phase.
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

    /// The set the state asks for, by the mapping, and its rate; nil while the
    /// animation is stopped (screens asleep).
    private(set) var currentSet: FrameSet?
    private(set) var currentFPS: Double = 0
    /// The set on screen (what `onFrame` last reported): `currentSet`, or one
    /// on the way to it.
    private(set) var shownSet = FrameSet.idle
    /// The ASSET index on screen (what `onFrame` last reported) — always
    /// `sequence[sequencePosition]`.
    private(set) var frameIndex = 0
    /// Cursor into the shown set's `playbackSequence`.
    private(set) var sequencePosition = 0
    /// The shown set's `playbackSequence`.
    private var sequence: [Int] = []
    /// The rate the timer runs at: the shown set's, on the way to the run the
    /// run's.
    private(set) var timerFPS: Double = 0
    /// Loops of the run to go before the next big jump; nil when he does not
    /// run.
    private var loopsLeft: Int?
    /// False until the app has told its state for the first time.
    private var knowsState = false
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
    /// Chooses how many loops he runs before a big jump; tests fix it.
    private let chooseLoops: () -> Int
    private var timer: Timer?

    init(schedulesTimers: Bool = true,
         chooseLoops: @escaping () -> Int = { Int.random(in: CatMotion.loopsBeforeAJump) }) {
        self.schedulesTimers = schedulesTimers
        self.chooseLoops = chooseLoops
        super.init()
    }

    // MARK: - Pure mapping (unit-tested; the locked table above)

    nonisolated static func frameSet(
        stayAwakeOn: Bool,
        chargePaused: Bool,
        screenAwake: Bool
    ) -> (set: FrameSet, fps: Double)? {
        guard screenAwake else { return nil }
        if stayAwakeOn { return (.run, FrameSet.run.fps) }
        if chargePaused { return (.sit, FrameSet.sit.fps) }
        return (.idle, FrameSet.idle.fps)
    }

    /// Pure restart decision: any change of what the state asks for (including
    /// to/from stopped) sets the cat on his way there; identical selections
    /// keep the current phase.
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
    /// ChargeLimiter.featureState == .paused. The first one is no change of
    /// state: it shows straight away, like the idle cat `start()` shows.
    func setAppState(stayAwakeOn: Bool, chargePaused: Bool) {
        self.stayAwakeOn = stayAwakeOn
        self.chargePaused = chargePaused
        apply()
        knowsState = true
    }

    // MARK: - Screen sleep / wake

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

    /// One animation step: show the frame that follows the one on screen.
    /// Called by the repeating timer; internal so tests can advance frames
    /// without real time.
    func tick() {
        guard let goal = currentSet else { return }
        tickCount += 1
        if shownSet == .run && sequencePosition == sequence.count - 1 { loopsLeft = loopsLeft.map { $0 - 1 } }
        play(CatMotion.next(after: shownSet, at: sequencePosition, goal: goal, jumpIsDue: (loopsLeft ?? 0) <= 0))
        let fps = CatMotion.fps(of: shownSet, goal: goal)
        if fps != timerFPS { startTimer(fps: fps) }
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

        guard let target else {
            timer?.invalidate()
            timer = nil
            currentSet = nil
            currentFPS = 0
            loopsLeft = nil
            Self.logger.notice("animation paused (screens asleep) tickCount=\(self.tickCount)")
            return
        }

        currentSet = target.set
        currentFPS = target.fps
        move(straight: current == nil || !knowsState)
        Self.logger.notice("animation → \(target.set.rawValue, privacy: .public) @ \(target.fps, privacy: .public) fps, tickCount=\(self.tickCount)")
    }

    /// Takes the cat to the set the state asks for now: straight into its
    /// start, or on his way there from the frame he is in.
    private func move(straight: Bool) {
        guard let goal = currentSet else { return }
        let here: CatMotion.Place = (shownSet, sequencePosition)
        let place: CatMotion.Place = straight ? (goal, 0) : CatMotion.turn(from: shownSet, at: sequencePosition, to: goal)
        let isMoved = straight || place != here
        if isMoved { play(place) }
        let fps = CatMotion.fps(of: shownSet, goal: goal)
        if isMoved || fps != timerFPS { startTimer(fps: fps) }
    }

    /// Shows one frame, and counts his loops anew when he starts to run.
    private func play(_ target: CatMotion.Place) {
        (shownSet, sequencePosition) = target
        loopsLeft = shownSet == .run ? loopsLeft ?? chooseLoops() : nil
        sequence = target.set.playbackSequence
        frameIndex = sequence[sequencePosition]
        onFrame?(target.set, frameIndex)
    }

    private func startTimer(fps: Double) {
        timer?.invalidate()
        timer = nil
        timerFPS = fps
        guard schedulesTimers else { return }
        let interval = 1.0 / fps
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
}
