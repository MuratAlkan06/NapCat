/// How the cat gets from one thing to another: which frame follows the one on
/// screen, and where he goes on when the app's state changes. Pure functions
/// with no timer; AnimationEngine shows what they answer.
///
/// `goal` is the set the state asks for: run, or one of the two sets he rests
/// in, idle and sit. He moves there:
///
///   rest → run   He gets up. With his paw at his mouth or on its way down he
///                first sits up (idle 12…16); then `rise`, then the run.
///   run → rest   He runs on to the next stride start, or to the end of a big
///                jump; then `down`, then he rests, upright.
///
/// Every one-shot set plays each of its frames once, in order. A goal that
/// changes on the way does not wait for the end of the way: see `turn`.
enum CatMotion {
    /// A set and an entry of its `playbackSequence`. Only idle's sequence is
    /// not the frames in order, and its first 17 entries are: there and in
    /// every other set the entry is the frame.
    typealias Place = (set: FrameSet, position: Int)

    /// Run frames in which he is stretched out, all paws in the air: after any
    /// of them he can begin to brake.
    static let strideStarts: Set<Int> = [0, 8, 16, 36, 44]
    /// Idle: from this frame on he sits up; before it his paw is in the way.
    static let sitsUp = 12
    /// Idle: the upright sit he comes to rest in. The playback goes on there.
    static let settled = 16

    /// How many loops of the run come before a big jump, about 20 to 30
    /// seconds: chosen anew each time he starts to run.
    static let loopsBeforeAJump = 6...9

    /// The rate of what is on screen. Bound for the run, he moves at the run's
    /// rate even while he sits up.
    static func fps(of set: FrameSet, goal: FrameSet) -> Double {
        goal == .run ? FrameSet.run.fps : set.fps
    }

    /// The frame after the one on screen. `jumpIsDue` counts at the end of a
    /// run loop only.
    static func next(after set: FrameSet, at position: Int, goal: FrameSet, jumpIsDue: Bool) -> Place {
        let isLast = position == set.playbackSequence.count - 1
        let following: Place = (set, position + 1), again: Place = (set, 0)
        switch set {
        case .idle where goal == .run:
            return position == settled ? (.rise, 0) : following
        case .idle, .sit:
            return isLast ? again : following
        case .rise:
            return isLast ? (.run, 0) : following
        case .run where goal != .run && strideStarts.contains(position):
            return (.down, 0)
        case .run:
            guard isLast else { return following }
            return jumpIsDue && goal == .run ? (.rare, 0) : again
        case .rare:
            guard isLast else { return following }
            return goal == .run ? (.run, 0) : (.down, 0)
        case .down:
            return isLast ? rest(in: goal) : following
        }
    }

    /// Where he goes on, at once, when the goal becomes another one. The place
    /// he is in means that nothing changes yet.
    ///
    ///   resting, now run          sits up first if his paw is up, else rises
    ///   sitting up, now idle      idles on from the frame he is in
    ///   rising, now rest          hardly up (frames 0–7) he rests at once; on
    ///                             his feet he sits down without the turn
    ///   running, now rest         runs on: `next` finds the stride start
    ///   … and now run again       runs on
    ///   sitting down, now run     still braking (0–4) he runs; on his feet
    ///                             (5–46) he joins `rise` where he stands on
    ///                             all fours; seated (47–82) he gets up
    ///   sitting down, now the     nothing but what he rests in afterwards
    ///   other rest
    static func turn(from set: FrameSet, at position: Int, to goal: FrameSet) -> Place {
        let stay: Place = (set, position)
        switch (set, goal) {
        case (.idle, .run):
            return set.playbackSequence[position] < sitsUp ? (.idle, sitsUp) : (.rise, 0)
        case (.sit, .run):
            return (.rise, 0)
        case (.idle, .sit), (.sit, .idle):
            return rest(in: goal)
        case (.rise, .idle), (.rise, .sit):
            return position <= 7 ? rest(in: goal) : (.down, 43)
        case (.down, .run):
            if position <= 4 { return (.run, 0) }
            return position <= 46 ? (.rise, 8) : (.rise, 0)
        default:
            return stay
        }
    }

    /// He rests upright: idle goes on from its last drawn frame, sit has no
    /// other pose.
    private static func rest(in goal: FrameSet) -> Place {
        (goal, goal == .idle ? settled : 0)
    }
}
