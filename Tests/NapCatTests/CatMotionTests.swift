import AppKit
import Testing
@testable import NapCat

// NOTE: import AppKit (re-exports Foundation), never Foundation directly —
// the CLT toolchain lacks the _Testing_Foundation overlay.

/// How the cat gets up, sits down, jumps and changes his mind (issue #405).
/// Every test plays the real engine without a timer and reads what it hands to
/// the icon, frame by frame, so a frame that is skipped, shown twice or shown
/// from the wrong set fails.
@MainActor
struct CatMotionTests {
    /// One frame as the icon gets it.
    private struct Shown: Equatable, CustomStringConvertible {
        let set: FrameSet
        let index: Int
        var description: String { "\(set)\(index)" }
    }

    private static func frames(_ set: FrameSet, _ range: ClosedRange<Int>) -> [Shown] {
        range.map { Shown(set: set, index: $0) }
    }

    /// The states of the app that ask for one of the three sets.
    private enum State: CaseIterable {
        case run, idle, paused
    }

    /// The engine and everything it has shown.
    @MainActor
    private final class Player {
        let engine: AnimationEngine
        private(set) var shown: [Shown] = []
        /// The rate each frame was shown at.
        private(set) var rates: [Double] = []

        /// `loops` are the numbers of loops before a big jump, in turn; after
        /// the last one no jump comes for a very long time.
        init(_ state: State? = nil, loops: [Int] = []) {
            var left = loops
            engine = AnimationEngine(schedulesTimers: false, chooseLoops: { left.isEmpty ? 1_000_000 : left.removeFirst() })
            engine.onFrame = { [weak self] set, index in self?.shown.append(Shown(set: set, index: index)) }
            if let state { ask(state) }
        }

        func ask(_ state: State) {
            // Stay awake beats paused, so the run is asked for with both.
            engine.setAppState(stayAwakeOn: state == .run, chargePaused: state != .idle)
            keepRates()
        }

        func tick(_ count: Int = 1) {
            for _ in 0..<count {
                engine.tick()
                keepRates()
            }
        }

        private func keepRates() {
            while rates.count < shown.count { rates.append(engine.timerFPS) }
        }

        /// Ticks until the wanted frame is on screen, then forgets the way.
        func play(to set: FrameSet, _ index: Int) throws {
            var left = 2_000
            while engine.shownSet != set || engine.frameIndex != index {
                try #require(left > 0, "\(set)\(index) never came")
                tick()
                left -= 1
            }
            shown = []
            rates = []
        }

        /// What is shown from now until so many frames have come.
        func next(_ count: Int) -> [Shown] {
            tick(max(0, count - shown.count))
            return shown
        }
    }

    /// The first frames of a rest that is reached by a way there: idle goes on
    /// from the upright sit, paused starts.
    private static func rest(_ state: State) -> [Shown] {
        state == .idle
            ? [16, 15, 13, 11].map { Shown(set: .idle, index: $0) }
            : [0, 1, 0, 1].map { Shown(set: .sit, index: $0) }
    }

    private static let resting: [State] = [.idle, .paused]

    private static func restRate(_ state: State) -> Double { state == .idle ? 3 : 1 }

    // MARK: - Getting up

    /// From every place of the idle cycle: with the paw up (frames below 12)
    /// he sits up first, 12…16, then rises, every frame once, then runs from
    /// the start. All at the run's rate, and at once: the first new frame
    /// comes with the change, not with the next slow tick.
    @Test(arguments: 0..<FrameSet.idle.playbackSequence.count)
    func heGetsUpFromEveryIdleFrame(position: Int) throws {
        let player = Player(.idle)
        player.tick(position)
        let seated = player.engine.frameIndex, count = player.shown.count
        #expect(seated == FrameSet.idle.playbackSequence[position])
        player.ask(.run)
        #expect(player.shown.count == count + 1, "the change shows a frame at once")
        let sittingUp: [Shown] = seated < 12 ? Self.frames(.idle, 12...16) : []
        let wanted: [Shown] = sittingUp + Self.frames(.rise, 0...28) + Self.frames(.run, 0...51) + Self.frames(.run, 0...3)
        #expect(Array(player.next(count + wanted.count).dropFirst(count)) == wanted)
        #expect(player.rates.dropFirst(count).allSatisfy { $0 == 15 }, "from idle\(seated): \(player.rates)")
    }

    /// The paused cat already sits upright.
    @Test(arguments: [0, 1])
    func heGetsUpFromThePausedSit(ticks: Int) {
        let player = Player(.paused)
        player.tick(ticks)
        player.ask(.run)
        let wanted: [Shown] = Self.frames(.sit, 0...ticks) + Self.frames(.rise, 0...28) + Self.frames(.run, 0...2)
        #expect(player.next(wanted.count) == wanted)
        #expect(player.rates.dropFirst(ticks + 1).allSatisfy { $0 == 15 })
    }

    // MARK: - Sitting down

    /// From every frame of the run: on to the next stride start (0, 8, 16, 36,
    /// 44; the loop goes round for the last ones), down, every frame once,
    /// then rest, at the rate of the rest. On a stride start he brakes with
    /// the next frame.
    @Test(arguments: 0..<52)
    func heSitsDownFromEveryRunFrame(index: Int) throws {
        for state in Self.resting {
            let player = Player(.run)
            try player.play(to: .run, index)
            player.ask(state)
            #expect(player.shown.isEmpty, "he runs on to the stride start first")
            #expect(player.engine.timerFPS == 15)
            var way: [Shown] = []
            var at = index
            while ![0, 8, 16, 36, 44].contains(at) {
                at = at == 51 ? 0 : at + 1
                way.append(Shown(set: .run, index: at))
            }
            #expect(way.count <= 19)
            let wanted: [Shown] = way + Self.frames(.down, 0...82) + Self.rest(state)
            #expect(player.next(wanted.count) == wanted, "run\(index) → \(state)")
            #expect(player.rates.dropLast(4).allSatisfy { $0 == 15 })
            #expect(player.rates.suffix(4).allSatisfy { $0 == Self.restRate(state) })
        }
    }

    /// From every frame of the big jump: to its end, then down.
    @Test(arguments: 0..<30)
    func heSitsDownAfterTheBigJump(index: Int) throws {
        for state in Self.resting {
            let player = Player(.run, loops: [1])
            try player.play(to: .rare, index)
            player.ask(state)
            #expect(player.shown.isEmpty)
            let way: [Shown] = index == 29 ? [] : Self.frames(.rare, (index + 1)...29)
            let wanted: [Shown] = way + Self.frames(.down, 0...82) + Self.rest(state)
            #expect(player.next(wanted.count) == wanted, "rare\(index) → \(state)")
        }
    }

    /// After sitting down the idle playback goes on from the upright sit, back
    /// through the raising of the paw to the paw-lick, as in its loop.
    @Test func afterSittingDownIdleGoesOnFromTheUprightSit() throws {
        let player = Player(.run)
        player.ask(.idle)
        try player.play(to: .down, 82)
        let wanted: [Int] = [16, 15, 13, 11, 9, 7, 5] + Array(0...16) + [15]
        #expect(player.next(wanted.count) == wanted.map { Shown(set: .idle, index: $0) })
    }

    // MARK: - Changing his mind

    /// Sitting down, and the run is wanted again: at once, from every frame.
    @Test(arguments: 0..<83)
    func aNewRunCutsTheSittingDownShort(index: Int) throws {
        let player = Player(.run)
        player.ask(.idle)
        try player.play(to: .down, index)
        player.ask(.run)
        #expect(player.shown.count == 1, "nothing waits for the end")
        let way: [Shown]
        switch index {
        case 0...4: way = []
        case 5...46: way = Self.frames(.rise, 8...28)
        default: way = Self.frames(.rise, 0...28)
        }
        let wanted: [Shown] = way + Self.frames(.run, 0...9)
        #expect(player.next(wanted.count) == wanted, "down\(index)")
        #expect(player.rates.allSatisfy { $0 == 15 })
    }

    /// The boundaries of the rows above and below, spelled out.
    @Test func theBoundariesOfTheInterruptions() {
        func turned(_ set: FrameSet, _ position: Int, to goal: FrameSet) -> Shown {
            let place = CatMotion.turn(from: set, at: position, to: goal)
            return Shown(set: place.set, index: place.position)
        }
        #expect(turned(.down, 0, to: .run) == Shown(set: .run, index: 0))
        #expect(turned(.down, 4, to: .run) == Shown(set: .run, index: 0))
        #expect(turned(.down, 5, to: .run) == Shown(set: .rise, index: 8))
        #expect(turned(.down, 46, to: .run) == Shown(set: .rise, index: 8))
        #expect(turned(.down, 47, to: .run) == Shown(set: .rise, index: 0))
        #expect(turned(.down, 82, to: .run) == Shown(set: .rise, index: 0))
        #expect(turned(.rise, 0, to: .idle) == Shown(set: .idle, index: 16))
        #expect(turned(.rise, 7, to: .idle) == Shown(set: .idle, index: 16))
        #expect(turned(.rise, 8, to: .idle) == Shown(set: .down, index: 43))
        #expect(turned(.rise, 28, to: .idle) == Shown(set: .down, index: 43))
        #expect(turned(.rise, 7, to: .sit) == Shown(set: .sit, index: 0))
        #expect(turned(.rise, 8, to: .sit) == Shown(set: .down, index: 43))
        #expect(turned(.idle, 11, to: .run) == Shown(set: .idle, index: 12))
        #expect(turned(.idle, 12, to: .run) == Shown(set: .rise, index: 0))
    }

    /// Getting up, and rest is wanted again: still in his seat he rests at
    /// once, upright; on his feet he sits down without the turn.
    @Test(arguments: 0..<29)
    func aNewRestCutsTheGettingUpShort(index: Int) throws {
        for state in Self.resting {
            let player = Player(.idle)
            player.ask(.run)
            try player.play(to: .rise, index)
            player.ask(state)
            #expect(player.shown.count == 1, "nothing waits for the end")
            let way: [Shown] = index <= 7 ? [] : Self.frames(.down, 43...82)
            let wanted: [Shown] = way + Self.rest(state)
            #expect(player.next(wanted.count) == wanted, "rise\(index) → \(state)")
            #expect(player.rates.dropLast(4).allSatisfy { $0 == 15 })
            #expect(player.rates.suffix(4).allSatisfy { $0 == Self.restRate(state) })
        }
    }

    /// Sitting up, and rest is wanted again: he has not left his seat. He
    /// idles on from the frame he is in, at the idle rate; paused, he sits.
    @Test(arguments: 12...16)
    func aNewRestWhileHeSitsUp(index: Int) throws {
        for state in Self.resting {
            let player = Player(.idle)
            player.tick(2)
            player.ask(.run)
            try player.play(to: .idle, index)
            #expect(player.engine.timerFPS == 15)
            player.ask(state)
            let sequence = FrameSet.idle.playbackSequence
            let wanted: [Shown] = state == .idle
                ? sequence[(index + 1)..<(index + 6)].map { Shown(set: .idle, index: $0) }
                : [0, 1, 0].map { Shown(set: .sit, index: $0) }
            #expect(player.shown.count == (state == .idle ? 0 : 1))
            #expect(player.engine.timerFPS == Self.restRate(state))
            #expect(player.next(wanted.count) == wanted, "idle\(index) → \(state)")
        }
    }

    /// Waiting for the stride start, and the run is wanted again: it goes on
    /// as if nothing had been asked, whatever the frame.
    @Test(arguments: 0..<52)
    func aNewRunWhileHeWaitsForTheStrideStart(index: Int) throws {
        let player = Player(.run)
        try player.play(to: .run, index)
        player.ask(.idle)
        player.ask(.paused)
        player.ask(.run)
        #expect(player.shown.isEmpty)
        let wanted: [Shown] = (1...60).map { Shown(set: .run, index: (index + $0) % 52) }
        #expect(player.next(60) == wanted)
    }

    /// The same in the big jump: he lands and runs on from the start.
    @Test func aNewRunWhileHeJumps() throws {
        let player = Player(.run, loops: [1])
        try player.play(to: .rare, 3)
        player.ask(.idle)
        player.tick(4)
        player.ask(.run)
        let wanted: [Shown] = Self.frames(.rare, 4...29) + Self.frames(.run, 0...51) + Self.frames(.run, 0...0)
        #expect(player.next(wanted.count) == wanted)
    }

    /// Paused or not, while he waits for the stride start or sits down: only
    /// what he rests in afterwards changes. No frame comes of it.
    @Test(arguments: [(FrameSet.run, 3), (.run, 8), (.down, 0), (.down, 30), (.down, 82)])
    func anotherRestOnTheWayChangesOnlyTheRest(set: FrameSet, index: Int) throws {
        for (first, second) in [(State.idle, State.paused), (.paused, .idle)] {
            let player = Player(.run)
            try player.play(to: .run, 3)
            player.ask(first)
            if set != .run || index != 3 { try player.play(to: set, index) }
            player.ask(second)
            #expect(player.shown.isEmpty)
            #expect(player.engine.timerFPS == 15)
            var wanted: [Shown] = []
            if set == .run && index == 3 { wanted += Self.frames(.run, 4...8) }
            let nextDown = set == .down ? index + 1 : 0
            if nextDown <= 82 { wanted += Self.frames(.down, nextDown...82) }
            wanted += Self.rest(second)
            #expect(player.next(wanted.count) == wanted, "\(set)\(index), \(first) → \(second)")
        }
    }

    /// Between the two rests there is no way: the other one shows at once.
    /// Paused, he sits upright, so idle goes on from its upright sit.
    @Test func betweenTheRestsTheOtherOneShowsAtOnce() {
        let player = Player(.idle)
        player.tick(5)
        player.ask(.paused)
        player.tick(2)
        player.ask(.idle)
        player.tick(3)
        let paused: [Shown] = [0, 1, 0].map { Shown(set: .sit, index: $0) }
        let wanted: [Shown] = Self.frames(.idle, 0...5) + paused + Self.rest(.idle)
        #expect(player.shown == wanted)
        let rates: [Double] = [3, 3, 3, 3, 3, 3, 1, 1, 1, 3, 3, 3, 3]
        #expect(player.rates == rates)
    }

    // MARK: - The big jump

    /// After as many loops as chosen the big jump plays once, every frame
    /// once, then he runs from the start and the loops are chosen anew.
    @Test func theBigJumpComesAfterTheChosenLoops() {
        let player = Player(.run, loops: [2, 3, 1])
        let loop: [Shown] = Self.frames(.run, 0...51), jump: [Shown] = Self.frames(.rare, 0...29)
        let parts: [[Shown]] = [loop, loop, jump, loop, loop, loop, jump, loop, jump, loop, loop]
        let wanted: [Shown] = parts.flatMap { $0 }
        #expect(player.next(wanted.count) == wanted)
        #expect(player.rates.allSatisfy { $0 == 15 })
    }

    /// The loops are counted from where he starts to run, also after getting
    /// up and after a wake, and he never jumps on his way to rest: a jump that
    /// was due then comes after the next loop.
    @Test func theLoopsCountFromTheStartOfTheRun() throws {
        let loop: [Shown] = Self.frames(.run, 0...51), jump: [Shown] = Self.frames(.rare, 0...29)
        let player = Player(.run, loops: [2, 2, 2])
        try player.play(to: .run, 51)
        try player.play(to: .run, 20)
        player.ask(.idle)
        try player.play(to: .down, 2)
        player.ask(.run)
        #expect(player.next((loop + loop + jump).count) == loop + loop + jump)

        try player.play(to: .run, 51)
        player.engine.handleScreensDidSleep()
        player.engine.handleScreensDidWake()
        #expect(player.next((loop + loop).count) == loop + loop)
        player.tick()
        #expect(player.shown.last?.set == .run, "the wake chose anew: no jumps are left in the list")

        let waiting = Player(.run, loops: [1])
        try waiting.play(to: .run, 45)
        waiting.ask(.idle)
        waiting.tick(7)
        #expect(waiting.shown == Self.frames(.run, 46...51) + Self.frames(.run, 0...0), "no jump on the way to rest")
        waiting.ask(.run)
        let wanted: [Shown] = Self.frames(.run, 46...51) + loop + jump
        #expect(waiting.next(wanted.count) == wanted)
    }

    /// Unless a test fixes them, 6 to 9 loops of 52 frames at 15 a second:
    /// a jump every 20 to 32 seconds, and not always the same number.
    @Test func theLoopsAreChosenAtRandomBetweenSixAndNine() {
        #expect(CatMotion.loopsBeforeAJump == 6...9)
        let engine = AnimationEngine(schedulesTimers: false)
        var loops: [Int] = [], count = 0
        engine.onFrame = { set, index in
            if set == .run && index == 51 { count += 1 }
            if set == .rare && index == 0 { loops.append(count); count = 0 }
        }
        engine.setAppState(stayAwakeOn: true, chargePaused: false)
        while loops.count < 60 && engine.tickCount < 60 * 10 * 52 { engine.tick() }
        #expect(loops.count == 60)
        #expect(loops.allSatisfy { (6...9).contains($0) }, "\(loops)")
        #expect(Set(loops).count > 1, "\(loops)")
    }

    // MARK: - No way at launch and on wake

    /// At launch the idle cat shows until the app tells its state; the first
    /// state shows straight away, without getting up.
    @Test(arguments: [true, false])
    func theFirstStateAfterLaunchShowsStraightAway(isStarted: Bool) {
        for (state, set) in [(State.run, FrameSet.run), (.idle, .idle), (.paused, .sit)] {
            let player = Player()
            // What start() does before the app has told its state.
            if isStarted { player.engine.handleScreensDidWake() }
            let before: [Shown] = isStarted ? Self.frames(.idle, 0...0) : []
            #expect(player.shown == before)
            player.ask(state)
            player.tick()
            let wanted: [Shown] = isStarted && state == .idle
                ? Self.frames(.idle, 0...1) : before + Self.frames(set, 0...1)
            #expect(player.shown == wanted, "\(state)")
        }
        // The second state is a change like any other.
        let player = Player(.idle)
        player.ask(.run)
        #expect(player.shown.last == Shown(set: .idle, index: 12))
    }

    /// The screens sleep in the middle of anything: the cat stops there. On
    /// wake he is in the set the state asks for, from its start.
    @Test func onWakeHeIsThereStraightAway() throws {
        for (from, set, index) in [(State.idle, FrameSet.idle, 14), (.idle, .rise, 12), (.run, .run, 30), (.run, .down, 20)] {
            for (state, target) in [(State.run, FrameSet.run), (.idle, .idle), (.paused, .sit)] {
                let player = Player(from)
                if set == .rise { player.ask(.run) }
                if set == .down { player.ask(.idle) }
                try player.play(to: set, index)
                let ticks = player.engine.tickCount
                player.engine.handleScreensDidSleep()
                player.tick(3)
                player.ask(state)
                player.tick(3)
                #expect(player.shown.isEmpty, "nothing moves while the screens sleep")
                #expect(player.engine.tickCount == ticks)
                player.engine.handleScreensDidWake()
                #expect(player.next(2) == Self.frames(target, 0...1), "\(set)\(index) → \(state)")
                #expect(player.engine.timerFPS == target.fps)
                #expect(player.engine.tickCount == ticks + 1)
            }
        }
    }

    // MARK: - Nothing changes without a change

    /// The same state told again after every frame, through getting up, a
    /// jump, sitting down and resting: not one frame more and not one less.
    @Test func aRepeatedStateChangesNothing() {
        func played(repeating: Bool) -> [Shown] {
            let player = Player(.idle, loops: [1, 1])
            for (state, ticks) in [(State.run, 180), (.paused, 130), (.idle, 40), (.run, 60), (.idle, 100)] {
                player.ask(state)
                for _ in 0..<ticks {
                    if repeating { player.ask(state) }
                    player.tick()
                }
            }
            return player.shown
        }
        let once: [Shown] = played(repeating: false)
        #expect(played(repeating: true) == once)
        #expect(Set(once.map(\.set)) == Set(FrameSet.allCases), "vacuity: every set was shown")
    }
}
