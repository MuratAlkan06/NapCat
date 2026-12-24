import AppKit
import CryptoKit
import Testing
@testable import NapCat

// NOTE: import AppKit (re-exports Foundation), never Foundation directly —
// the CLT toolchain lacks the _Testing_Foundation overlay (PLAN.md 2026-07-09).

/// Table-driven tests for the pure state → (frame set, fps) mapping
/// (PLAN.md ADR §10 + locked icon mapping 2026-07-09). All 8 combinations
/// of the three inputs are covered.
struct AnimationMappingTests {
    struct Row: Sendable, CustomTestStringConvertible {
        let stayAwakeOn: Bool
        let chargePaused: Bool
        let screenAwake: Bool
        let expectedSet: FrameSet?
        let expectedFPS: Double?
        let rationale: String

        var testDescription: String {
            "stayAwake=\(stayAwakeOn), paused=\(chargePaused), screenAwake=\(screenAwake) → "
                + (expectedSet.map { "\($0)@\(expectedFPS ?? 0)fps" } ?? "nil (stopped)")
        }
    }

    static let table: [Row] = [
        Row(stayAwakeOn: true, chargePaused: true, screenAwake: true,
            expectedSet: .run, expectedFPS: 15,
            rationale: "PRIORITY: stay-awake beats charge-paused — run implies an awake purpose is active"),
        Row(stayAwakeOn: true, chargePaused: false, screenAwake: true,
            expectedSet: .run, expectedFPS: 15,
            rationale: "stay-awake ON → run @15fps"),
        Row(stayAwakeOn: false, chargePaused: true, screenAwake: true,
            expectedSet: .sit, expectedFPS: 1,
            rationale: "charge paused at limit → sit @1fps"),
        Row(stayAwakeOn: false, chargePaused: false, screenAwake: true,
            expectedSet: .idle, expectedFPS: 3,
            rationale: "idle → hand-drawn 17-frame groom→sit cycle @3fps (user pick, 2026-11-19)"),
        Row(stayAwakeOn: true, chargePaused: true, screenAwake: false,
            expectedSet: nil, expectedFPS: nil,
            rationale: "screens asleep → timer stopped regardless of app state"),
        Row(stayAwakeOn: true, chargePaused: false, screenAwake: false,
            expectedSet: nil, expectedFPS: nil,
            rationale: "screens asleep → stopped"),
        Row(stayAwakeOn: false, chargePaused: true, screenAwake: false,
            expectedSet: nil, expectedFPS: nil,
            rationale: "screens asleep → stopped"),
        Row(stayAwakeOn: false, chargePaused: false, screenAwake: false,
            expectedSet: nil, expectedFPS: nil,
            rationale: "screens asleep → stopped"),
    ]

    @Test(arguments: table)
    func mappingRow(_ row: Row) {
        let result = AnimationEngine.frameSet(
            stayAwakeOn: row.stayAwakeOn,
            chargePaused: row.chargePaused,
            screenAwake: row.screenAwake
        )
        #expect(result?.set == row.expectedSet, "\(row.rationale)")
        #expect(result?.fps == row.expectedFPS, "\(row.rationale)")
        if row.expectedSet == nil {
            #expect(result == nil, "\(row.rationale)")
        }
    }

    /// All 8 combinations of the 3 bools must appear exactly once.
    @Test func tableCoversAllEightCombinations() {
        let combos = Set(Self.table.map { "\($0.stayAwakeOn)-\($0.chargePaused)-\($0.screenAwake)" })
        #expect(combos.count == 8)
        #expect(Self.table.count == 8)
    }

    @Test func frameSetNamesMatchAssetNaming() {
        #expect(FrameSet.run.frameNames == (0...51).map { "run\($0)" })
        #expect(FrameSet.rare.frameNames == (0...29).map { "rare\($0)" })
        #expect(FrameSet.rise.frameNames == (0...28).map { "rise\($0)" })
        #expect(FrameSet.down.frameNames == (0...82).map { "down\($0)" })
        #expect(FrameSet.idle.frameNames == (0...16).map { "idle\($0)" })
        #expect(FrameSet.sit.frameNames == ["idle16", "idle15"], "charging paused shows the hand-drawn sitting cat")
        for set in FrameSet.allCases { #expect(set.frameNames.count == set.frameCount, "\(set)") }
    }

    /// Each set's rate. (Idle: user pick from previews, 2026-11-19: continuous
    /// 3 fps.)
    @Test(arguments: FrameSet.allCases)
    func everySetsRateIsPinned(set: FrameSet) {
        let rates: [FrameSet: Double] = [.run: 15, .rare: 15, .rise: 15, .down: 15, .idle: 3, .sit: 1]
        #expect(set.fps == rates[set])
    }

    /// Every other set plays its frames straight through; idle plays all 17 forward,
    /// then the reversed every-second-frame paw raise (15 → 5) before it wraps
    /// to the paw-lick at frame 0 — the seam fix (user ruling 2026-11-19).
    @Test func playbackSequencesArePinned() {
        #expect(FrameSet.run.playbackSequence == Array(0...51))
        #expect(FrameSet.rare.playbackSequence == Array(0...29))
        #expect(FrameSet.rise.playbackSequence == Array(0...28))
        #expect(FrameSet.down.playbackSequence == Array(0...82))
        #expect(FrameSet.sit.playbackSequence == [0, 1])
        #expect(FrameSet.idle.playbackSequence == Array(0...16) + [15, 13, 11, 9, 7, 5])
    }

    /// Every sequence is a valid, continuous loop: it starts at asset 0,
    /// shows every asset of its set, references only existing assets, and
    /// never shows the same asset twice in a row — including across the wrap
    /// (a repeat would read as a stall in a continuous loop).
    @Test(arguments: FrameSet.allCases)
    func playbackSequenceIsAValidContinuousLoop(set: FrameSet) throws {
        let sequence = set.playbackSequence
        let first = try #require(sequence.first, "\(set): empty playback sequence")
        #expect(first == 0, "\(set): every set starts at asset 0")
        #expect(sequence.allSatisfy { (0..<set.frameCount).contains($0) }, "\(set): index out of range")
        #expect(Set(sequence) == Set(0..<set.frameCount), "\(set): every asset must be shown")
        if sequence.count > 1 {
            for (index, asset) in sequence.enumerated() {
                let next = sequence[(index + 1) % sequence.count]
                #expect(asset != next, "\(set): asset \(asset) repeats at sequence position \(index)")
            }
        }
    }

    // MARK: - Pure restart decision

    @Test func restartOnlyWhenSelectionChanges() {
        typealias Selection = (set: FrameSet, fps: Double)
        let run: Selection = (.run, 15)
        // No change → keep the current phase.
        #expect(!AnimationEngine.shouldRestart(from: run, to: (.run, 15)))
        #expect(!AnimationEngine.shouldRestart(from: nil, to: nil))
        // Any change of set, fps, or stopped-ness → on to the new selection.
        #expect(AnimationEngine.shouldRestart(from: run, to: (.sit, 1)))
        #expect(AnimationEngine.shouldRestart(from: run, to: (.run, 5)))
        #expect(AnimationEngine.shouldRestart(from: run, to: nil))
        #expect(AnimationEngine.shouldRestart(from: nil, to: run))
    }
}

/// Timer-driver behavior. Engines are built with schedulesTimers: false so
/// no real Timer lands on the main runloop — tests drive tick() manually and
/// stay deterministic.
@MainActor
struct AnimationEngineBehaviorTests {
    private final class FrameRecorder {
        var events: [(set: FrameSet, index: Int)] = []
    }

    private func makeEngine() -> (AnimationEngine, FrameRecorder) {
        let engine = AnimationEngine(schedulesTimers: false)
        let recorder = FrameRecorder()
        engine.onFrame = { set, index in recorder.events.append((set, index)) }
        return (engine, recorder)
    }

    @Test func idleStateAnimatesTheIdleCycleFromFrameZero() {
        let (engine, recorder) = makeEngine()
        engine.setAppState(stayAwakeOn: false, chargePaused: false)
        #expect(engine.currentSet == .idle)
        #expect(engine.currentFPS == 3)
        #expect(engine.frameIndex == 0)
        #expect(engine.isAnimating)
        #expect(recorder.events.first?.set == .idle)
        #expect(recorder.events.first?.index == 0)
    }

    /// The idle cycle is a CONTINUOUS loop of its playback sequence: every
    /// tick shows the next sequence entry (onFrame reports the ASSET index),
    /// and the last entry wraps back to the sequence start — no hold, no
    /// periodic play. The upright sit (asset 16) is never followed directly
    /// by the paw-lick (asset 0): the reversed paw raise plays between them.
    @Test func idleCycleWalksThePlaybackSequenceAndWraps() {
        let (engine, recorder) = makeEngine()
        engine.setAppState(stayAwakeOn: false, chargePaused: false)
        let oneCycle = FrameSet.idle.playbackSequence
        #expect(oneCycle.count == 23)
        for _ in 0..<(2 * oneCycle.count) { engine.tick() }
        let shown = recorder.events.map(\.index)
        #expect(shown == oneCycle + oneCycle + [oneCycle[0]])
        #expect(recorder.events.allSatisfy { $0.set == .idle })
        #expect(engine.tickCount == 46)
        #expect(engine.sequencePosition == 0)
        #expect(engine.frameIndex == 0)
        #expect(!zip(shown, shown.dropFirst()).contains { $0 == 16 && $1 == 0 },
            "the sit → paw-lick seam must go through the return transition")
    }

    @Test func tickAdvancesAndWrapsTheFrameIndex() {
        let (engine, recorder) = makeEngine()
        engine.setAppState(stayAwakeOn: true, chargePaused: false)
        #expect(engine.currentSet == .run)
        for _ in 0..<52 { engine.tick() }
        // 52 ticks through a 52-frame set → back to frame 0.
        #expect(engine.frameIndex == 0)
        #expect(engine.tickCount == 52)
        #expect(recorder.events.map(\.index) == Array(0...51) + [0])
        #expect(recorder.events.allSatisfy { $0.set == .run })
    }

    @Test func sameStateUpdateKeepsTheCurrentPhase() {
        let (engine, _) = makeEngine()
        engine.setAppState(stayAwakeOn: true, chargePaused: false)
        engine.tick()
        engine.tick()
        #expect(engine.frameIndex == 2)
        // Re-publishing identical state (e.g. a menu-open refresh) must not
        // visibly restart the animation.
        engine.setAppState(stayAwakeOn: true, chargePaused: false)
        #expect(engine.frameIndex == 2)
        #expect(engine.currentSet == .run)
    }

    /// A change of state says at once where he goes, and he goes there by the
    /// way CatMotionTests cover.
    @Test func aStateChangeLeadsToTheNewSet() {
        let (engine, recorder) = makeEngine()
        engine.setAppState(stayAwakeOn: true, chargePaused: true)
        #expect(engine.currentSet == .run, "priority: stay-awake beats paused")
        #expect(engine.shownSet == .run)
        engine.tick()
        #expect(engine.frameIndex == 1)
        // Stay-awake turns off while the pause holds → on to the sit.
        engine.setAppState(stayAwakeOn: false, chargePaused: true)
        #expect(engine.currentSet == .sit)
        #expect(engine.currentFPS == 1)
        #expect(engine.shownSet == .run && engine.timerFPS == 15, "he runs on to the stride start")
        while engine.shownSet != .sit && engine.tickCount < 200 { engine.tick() }
        #expect(engine.shownSet == .sit && engine.timerFPS == 1)
        #expect(engine.frameIndex == 0)
        #expect(recorder.events.last?.set == .sit)
        #expect(recorder.events.last?.index == 0)
        #expect(engine.tickCount == 1 + 7 + 83 + 1)
    }

    @Test func screenSleepStopsTicksAndWakeResumesAtFrameZero() {
        let (engine, _) = makeEngine()
        engine.setAppState(stayAwakeOn: true, chargePaused: false)
        engine.tick()
        let ticksBeforeSleep = engine.tickCount

        engine.handleScreensDidSleep()
        #expect(!engine.isAnimating)
        #expect(engine.currentSet == nil)
        // Ticks while stopped are no-ops — the counter must not move
        // (this is the pmset displaysleepnow morning-check invariant).
        engine.tick()
        engine.tick()
        #expect(engine.tickCount == ticksBeforeSleep)

        engine.handleScreensDidWake()
        #expect(engine.isAnimating)
        #expect(engine.currentSet == .run)
        #expect(engine.frameIndex == 0)
        #expect(engine.tickCount == ticksBeforeSleep, "wake alone is not a tick")
    }

    @Test func appStateChangesWhileScreensAsleepApplyOnWake() {
        let (engine, _) = makeEngine()
        engine.setAppState(stayAwakeOn: true, chargePaused: false)
        engine.handleScreensDidSleep()
        engine.setAppState(stayAwakeOn: false, chargePaused: true)
        #expect(!engine.isAnimating, "still stopped while screens sleep")
        engine.handleScreensDidWake()
        #expect(engine.currentSet == .sit)
        #expect(engine.frameIndex == 0)
    }
}

/// The timer itself never runs in a test, so its three settings are read from
/// the source: `.common` keeps the cat moving while the menu is open (menu
/// tracking runs the run loop in another mode), the interval is the set's
/// rate, and a tenth of it is the tolerance.
struct AnimationTimerStructureTests {
    @Test func theTimerRunsInTheCommonModesAtTheSetsRate() throws {
        let source = LidGuardStructureTests.codeOnly(try String(
            contentsOf: LidGuardStructureTests.sourcesDir().appendingPathComponent("AnimationEngine.swift"),
            encoding: .utf8
        ))
        func count(_ text: String) -> Int { source.components(separatedBy: text).count - 1 }
        #expect(count("RunLoop.main.add(newTimer, forMode: .common)") == 1)
        #expect(count("RunLoop") == 1, "one timer, added once")
        #expect(count("let interval = 1.0 / fps") == 1)
        #expect(count("startTimer(fps: fps)") == 2, "after a tick and after a change of state")
        #expect(count("newTimer.tolerance = interval / 10") == 1)
    }

    /// The two log lines that prove the pause carry the tick count.
    @Test func bothLogLinesCarryTheTickCount() throws {
        let source = LidGuardStructureTests.codeOnly(try String(
            contentsOf: LidGuardStructureTests.sourcesDir().appendingPathComponent("AnimationEngine.swift"),
            encoding: .utf8
        ))
        let lines: [Substring] = source.split(separator: "\n").filter { $0.contains("Self.logger.notice(") }
        #expect(lines.count == 2)
        #expect(lines.allSatisfy { $0.contains("tickCount=\\(self.tickCount)") })
    }
}

/// Frame asset checks against the COMMITTED files in Resources/frames/
/// (located from this file's path — the SPM test bundle does not embed them).
@MainActor
struct FrameAssetTests {
    private static let pngSignature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    private static var framesDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // NapCatTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("Resources/frames", isDirectory: true)
    }

    /// The alpha of a picture, top row first.
    private struct Mask {
        let width: Int, height: Int
        let alpha: [UInt8]

        func isEmpty(column x: Int) -> Bool {
            var p = x
            while p < alpha.count {
                if alpha[p] != 0 { return false }
                p += width
            }
            return true
        }

        /// The middle square of a frame, where the idle cat stands: his frame
        /// without the empty columns left and right.
        var middle: [UInt8] {
            let margin = (width - height) / 2
            return (0..<height).flatMap { alpha[($0 * width + margin)..<($0 * width + margin + height)] }
        }
    }

    /// Reads a PNG's alpha (CoreGraphics decode, as in
    /// scripts/render_frames.swift).
    private static func mask(_ url: URL) throws -> Mask {
        let data = try #require(try? Data(contentsOf: url), "missing \(url.lastPathComponent)")
        let image = try #require(NSBitmapImageRep(data: data)?.cgImage, "\(url.lastPathComponent): undecodable")
        let width = image.width, height = image.height
        var alpha = [UInt8](repeating: 0, count: width * height)
        let drawn = alpha.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        try #require(drawn, "\(url.lastPathComponent): could not create a decode context")
        return Mask(width: width, height: height, alpha: alpha)
    }

    private static func frame(_ name: String, _ suffix: String) throws -> Mask {
        try mask(framesDirectory.appendingPathComponent("\(name)\(suffix).png"))
    }

    /// Whether a frame holds no colour but black: its PNG is gray + alpha, and
    /// every gray value is 0.
    private static func isBlack(_ file: String) throws -> Bool {
        let data = try #require(try? Data(contentsOf: framesDirectory.appendingPathComponent(file)))
        let rep = try #require(NSBitmapImageRep(data: data), "\(file): undecodable")
        let pixels = try #require(rep.bitmapData)
        guard rep.samplesPerPixel == 2, rep.bitsPerPixel == 16, rep.hasAlpha else { return false }
        return (0..<rep.pixelsHigh).allSatisfy { y in
            (0..<rep.pixelsWide).allSatisfy { x in pixels[y * rep.bytesPerRow + x * 2] == 0 }
        }
    }

    /// Every frame of every set is 27×21 (@2x: 54×42): one size, so the icon
    /// never changes its width.
    @Test(arguments: FrameSet.allCases)
    func frameAssetsExistAsValidPNGsWithCorrectDimensions(set: FrameSet) throws {
        #expect(FrameSet.baseSize.width == 27 && FrameSet.baseSize.height == 21)
        for name in set.frameNames {
            for (suffix, scale) in [("", 1), ("@2x", 2)] {
                let url = Self.framesDirectory.appendingPathComponent("\(name)\(suffix).png")
                let data = try #require(try? Data(contentsOf: url), "missing \(url.lastPathComponent)")
                #expect(data.prefix(8) == Self.pngSignature, "\(url.lastPathComponent): not a PNG")
                let rep = try #require(NSBitmapImageRep(data: data), "\(url.lastPathComponent): undecodable")
                #expect(rep.pixelsWide == 27 * scale, "\(url.lastPathComponent)")
                #expect(rep.pixelsHigh == 21 * scale, "\(url.lastPathComponent)")
            }
        }
    }

    /// Every set's frames are DISTINCT at each resolution (a duplicated or
    /// dropped picture would show as a stutter), each a real template cat —
    /// pure black + alpha (template icons render gray as dim), non-blank, and
    /// not fully opaque (the negative-space details and breathing margin
    /// survived the pipeline).
    @Test(arguments: FrameSet.allCases, ["", "@2x"])
    func framesAreDistinctNonBlankTemplateCats(set: FrameSet, suffix: String) throws {
        var alphaMasks = Set<[UInt8]>()
        for name in set.frameNames {
            let file = "\(name)\(suffix).png"
            let mask = try Self.frame(name, suffix)
            let opaque = mask.alpha.filter { $0 > 51 }.count, total = mask.alpha.count
            #expect(try Self.isBlack(file), "\(file): template frames are pure #000 + alpha")
            #expect(opaque > total / 8, "\(file): too few opaque pixels — frame looks blank")
            #expect(opaque < total / 2, "\(file): negative space/margin lost")
            alphaMasks.insert(mask.alpha)
        }
        #expect(alphaMasks.count == set.frameCount, "\(set)\(suffix): every frame must differ from the others")
    }

    /// The idle cat did not change when the frames became wider: his pixels
    /// are the ones he had in square frames (the hash runs over the alpha of
    /// all 17, frame 0 first), with 3 (@2x: 6) empty columns on each side.
    @Test(arguments: [
        ("", 21, "1a461fd46128220bb91b81a3c88775497a7094804ecee7cbafdd76ac638915c9"),
        ("@2x", 42, "fc1f83ed2554a3abe84ef5a87142e63f49acf39865442e0e104bf843394cd578"),
    ])
    func idleFramesAreTheFormerPixelsPlusPadding(suffix: String, side: Int, hash: String) throws {
        var pixels: [UInt8] = []
        for name in FrameSet.idle.frameNames {
            let mask = try Self.frame(name, suffix)
            let margin = (mask.width - side) / 2
            for x in Array(0..<margin) + Array((mask.width - margin)..<mask.width) {
                #expect(mask.isEmpty(column: x), "\(name)\(suffix): ink in the padding, column \(x)")
            }
            #expect(mask.middle.count == side * side)
            pixels += mask.middle
        }
        let found = SHA256.hash(data: pixels).map { String(format: "%02x", $0) }.joined()
        #expect(found == hash, "idle\(suffix): the cat's own pixels changed")
    }

    private static func motionArt(_ set: FrameSet, _ index: Int) -> URL {
        artDirectory("run").appendingPathComponent("\(set)-" + String(format: "%02d", index) + ".png")
    }

    /// No cat is cut off at the side: every drawing leaves the first and the
    /// last column of its canvas empty. In the frame the outermost column is
    /// empty too, unless the drawing reaches into the part of the canvas that
    /// column shows (a tail tip does in a few frames).
    @Test(arguments: [FrameSet.run, .rare, .rise, .down])
    func noFrameIsCutOffAtTheLeftOrRightEdge(set: FrameSet) throws {
        for (index, name) in set.frameNames.enumerated() {
            let art = try Self.mask(Self.motionArt(set, index))
            try #require(art.width == 824 && art.height == 640, "\(name)'s art")
            func free(_ columns: [Int]) -> Int { columns.firstIndex { !art.isEmpty(column: $0) } ?? columns.count }
            let left = free(Array(0..<31)), right = free((793..<824).reversed())
            #expect(left > 0 && right > 0, "\(name): the art touches the edge of its canvas")
            for (suffix, scale) in [("", 1), ("@2x", 2)] {
                let frame = try Self.frame(name, suffix)
                let shown = 824.0 / Double(27 * scale)
                #expect(Double(left) < shown || frame.isEmpty(column: 0), "\(name)\(suffix): left")
                #expect(Double(right) < shown || frame.isEmpty(column: frame.width - 1), "\(name)\(suffix): right")
            }
        }
    }

    /// Every frame of the running cat's sets shows its own drawing, the whole
    /// canvas: nearer to that one than to the drawing before or after it. The
    /// frame's alpha boost is taken back and the drawing read at 4 × 4 points
    /// a pixel. (Measured: at most 1.4 of 255 from its own, and always nearer
    /// to it by 0.16 or more: the last frames of sitting down hardly move.)
    @Test(arguments: [FrameSet.run, .rare, .rise, .down])
    func everyFrameShowsItsOwnDrawing(set: FrameSet) throws {
        let columns: [Int] = (0..<(54 * 4)).map { (2 * $0 + 1) * 824 / (2 * 54 * 4) }
        let rows: [Int] = (0..<(42 * 4)).map { (2 * $0 + 1) * 640 / (2 * 42 * 4) }
        let art: [[Int]] = try (0..<set.frameCount).map { index in
            let drawing = try Self.mask(Self.motionArt(set, index))
            var sums = [Int](repeating: 0, count: 54 * 42)
            for (j, y) in rows.enumerated() {
                let pixels = (j / 4) * 54, line = y * drawing.width
                for (i, x) in columns.enumerated() { sums[pixels + i / 4] += Int(drawing.alpha[line + x]) }
            }
            return sums.map { $0 / 16 }
        }
        let flat: [Int] = (0...255).map { Int((255 * pow(Double($0) / 255, 1 / 0.45)).rounded()) }
        for (index, name) in set.frameNames.enumerated() {
            let frame: [Int] = try Self.frame(name, "@2x").alpha.map { flat[Int($0)] }
            func distance(_ other: Int) -> Double {
                Double(zip(frame, art[other]).reduce(0) { $0 + abs($1.0 - $1.1) }) / Double(frame.count)
            }
            let own = distance(index)
            #expect(own < 2, "\(name): \(own)")
            for other in [index - 1, index + 1] where art.indices.contains(other) {
                #expect(own < distance(other), "\(name) shows drawing \(other)")
            }
        }
    }

    /// One cat: sitting down ends, and getting up begins, on the cat that sits
    /// in the idle cycle, at the same place and the same size. (Measured mean
    /// difference: 2.6 and 7.3 of 255; one pixel aside: 13.7 or more for the
    /// end of sitting down; another pose: 65.)
    @Test(arguments: ["", "@2x"])
    func theTransitionsMeetTheSittingCat(suffix: String) throws {
        let sitting = try Self.frame("idle16", suffix)
        func difference(_ name: String) throws -> Double {
            let sum = zip(try Self.frame(name, suffix).alpha, sitting.alpha).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            return Double(sum) / Double(sitting.alpha.count)
        }
        #expect(try difference("down82") < 5)
        #expect(try difference("rise0") < 10)
        #expect(try difference("run0") > 40, "vacuity: another pose is far away")
    }

    /// ORIENTATION LOCK (regression guard, 2026-07-11). A sitting/curled cat is
    /// bottom-heavy: its seated base — haunches and folded paws — fills the lower
    /// half of the frame, while the ears and head leave the upper half sparser.
    /// So the bottom half of every rendered hand-drawn silhouette must hold MORE
    /// opaque pixels than the top half. The idle pipeline decodes its sources
    /// via CoreGraphics; a stray vertical flip at that row-order boundary once
    /// rendered the former grooming-cat icon upside down (top-heavy). A flip
    /// swaps the two half-masses exactly, so `bottom > top` trips immediately if
    /// it returns. Deliberately a mass-distribution check (not a pixel hash) so
    /// it stays valid for any seated cat art: all 17 idle frames — the paw-lick
    /// ones included — are seated and bottom-heavy at both resolutions.
    @Test(arguments: FrameSet.idle.frameNames.flatMap { [$0, "\($0)@2x"] })
    func handDrawnFrameIsBottomHeavyNotUpsideDown(_ name: String) throws {
        let url = Self.framesDirectory.appendingPathComponent("\(name).png")
        let data = try #require(try? Data(contentsOf: url), "missing \(name).png")
        let rep = try #require(NSBitmapImageRep(data: data), "\(name): undecodable")
        let height = rep.pixelsHigh, width = rep.pixelsWide
        // colorAt(x:y:) uses a top-left origin (y = 0 is the top row). Compare
        // two SYMMETRIC bands of floor(height/2) rows each; for an odd height
        // (21px @1x) the exact center row is excluded so the bands are equal —
        // otherwise the extra row biases "bottom" and a flip could still pass.
        let half = height / 2
        var top = 0, bottom = 0
        for y in 0..<height {
            for x in 0..<width where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2 {
                if y < half { top += 1 } else if y >= height - half { bottom += 1 }
            }
        }
        #expect(bottom > top,
            "\(name): seated cat must be bottom-heavy (seated base below, ears above) — top=\(top) bottom=\(bottom). top-heavy means the pipeline flipped it vertically.")
    }

    /// SEAM GUARD (user ruling 2026-11-19: the loop "teleports back to the
    /// starting position"). Walking the idle playback sequence — wrap
    /// included — no step may change as much of the silhouette as the old
    /// direct jump from the upright sit (last frame) to the paw-lick (frame 0)
    /// did. Measured as the summed alpha difference of consecutive frames at
    /// each resolution; relative to the art itself, so no tuned threshold.
    @Test(arguments: ["", "@2x"])
    func idleLoopHasNoStepAsLargeAsTheOldSeamJump(suffix: String) throws {
        var masks: [[Int]] = []
        for name in FrameSet.idle.frameNames {
            let file = "\(name)\(suffix).png"
            let url = Self.framesDirectory.appendingPathComponent(file)
            let data = try #require(try? Data(contentsOf: url), "missing \(file)")
            let rep = try #require(NSBitmapImageRep(data: data), "\(file): undecodable")
            var mask: [Int] = []
            for y in 0..<rep.pixelsHigh {
                for x in 0..<rep.pixelsWide {
                    mask.append(Int(((rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) * 255).rounded()))
                }
            }
            masks.append(mask)
        }
        func distance(_ a: Int, _ b: Int) -> Int {
            zip(masks[a], masks[b]).reduce(0) { $0 + abs($1.0 - $1.1) }
        }
        let oldSeam = distance(FrameSet.idle.frameCount - 1, 0)
        let sequence = FrameSet.idle.playbackSequence
        for (position, asset) in sequence.enumerated() {
            let next = sequence[(position + 1) % sequence.count]
            #expect(distance(asset, next) < oldSeam,
                "idle\(suffix): step \(asset)→\(next) at sequence position \(position) is as large as the old sit→lick jump (\(oldSeam))")
        }
    }

    // MARK: - Widened interior details (issue #59)

    /// art/idle or art/run.
    private static func artDirectory(_ name: String) -> URL {
        framesDirectory
            .deletingLastPathComponent() // Resources
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("art/\(name)", isDirectory: true)
    }

    /// Pixels of a side×side grid reachable from its border through
    /// 8-connected `passable` pixels. Span fill (each seed claims its whole
    /// row run, then seeds the runs above and below, one pixel past each end
    /// for the diagonals) — the debug test build floods the 640² sources
    /// many times faster this way than pixel by pixel.
    private static func borderFlood(side: Int, passable: [Bool]) -> [Bool] {
        var reached = [Bool](repeating: false, count: side * side)
        var stack: [Int] = []
        for i in 0..<side { stack += [i, (side - 1) * side + i, i * side, i * side + side - 1] }
        while let p = stack.popLast() {
            if reached[p] || !passable[p] { continue }
            let row = (p / side) * side
            var left = p - row, right = left
            while left > 0 && passable[row + left - 1] && !reached[row + left - 1] { left -= 1 }
            while right < side - 1 && passable[row + right + 1] && !reached[row + right + 1] { right += 1 }
            for x in left...right { reached[row + x] = true }
            for neighbourRow in [row - side, row + side] where neighbourRow >= 0 && neighbourRow < side * side {
                var inRun = false
                for x in max(0, left - 1)...min(side - 1, right + 1) {
                    let open = passable[neighbourRow + x] && !reached[neighbourRow + x]
                    if open && !inRun { stack.append(neighbourRow + x) }
                    inRun = open
                }
            }
        }
        return reached
    }

    /// At icon size a pixel is "see-through" when it shows less than half
    /// ink (alpha < 128). The frame's OUTSIDE is the see-through region
    /// reachable from the frame border; see-through pixels it cannot reach
    /// are interior detail — the holes the eyes, mouth and lines read as.
    private static let seeThroughAlphaBelow: UInt8 = 128

    private static func iconOutside(_ alpha: [UInt8], side: Int) -> [Bool] {
        borderFlood(side: side, passable: alpha.map { $0 < seeThroughAlphaBelow })
    }

    /// DETAIL LOCK (owner, issue #59: the eyes, mouth and paw/leg lines must
    /// read at menu-bar size). The renderer widens the drawn interior holes
    /// before the ~15× downscale; without that, the 42px frames keep almost
    /// none of them as real see-through holes. Measured, not tuned (interior
    /// detail pixels per @2x frame): the un-widened render (pre-#59) had 0–7;
    /// widened by 6 / 9 / 12 source px — the three offered strengths — the
    /// per-frame minimum is 12 / 23 / 33. The bound, 12, therefore passes any
    /// offered strength without re-deriving, and fails a collapse back to the
    /// drawn hairlines (every frame) or to a widening of 5 px or less.
    private static let minimumInteriorDetailPixels = 12

    @Test(arguments: FrameSet.idle.frameNames)
    func idleFrameKeepsWidenedInteriorDetail(_ name: String) throws {
        let frame = try Self.frame(name, "@2x")
        let side = frame.height, alpha = frame.middle
        let outside = Self.iconOutside(alpha, side: side)
        let interiorDetail = (0..<(side * side)).filter { !outside[$0] && alpha[$0] < Self.seeThroughAlphaBelow }.count
        #expect(interiorDetail >= Self.minimumInteriorDetailPixels,
            "\(name)@2x: only \(interiorDetail) see-through interior detail pixels (need ≥ \(Self.minimumInteriorDetailPixels)) — the widened eyes/mouth/lines collapsed")
    }

    /// SILHOUETTE LOCK (issue #59). Widening may only open holes INSIDE the
    /// drawn cat; it must never merge a detail into the outside. So every
    /// pixel a @2x frame shows as outside must be outside in the art too:
    /// the source square it was averaged from must contain a pixel of the
    /// art's exterior (8-connected to the canvas border through alpha ≤ 10)
    /// or reach off the canvas. The squares follow the renderer's ONE union
    /// crop (alpha > 10 bounding box over all 17 sources, longer edge × 1.08,
    /// centred — scripts/render_frames.swift `paddedCropSquare`). Measured:
    /// the un-widened render and all three offered strengths pass; the same
    /// widening with a 3 px outline guard instead of 16 fails frames 0, 12,
    /// 13 and 14 (a paw line and a leg line visually cut into the outline).
    @Test func idleFramesShowOutsideOnlyWhereTheArtIsOutside() throws {
        var sources: [[UInt8]] = []
        for index in 0..<FrameSet.idle.frameCount {
            let url = Self.artDirectory("idle").appendingPathComponent(String(format: "idle%02d.png", index))
            let art = try Self.mask(url)
            try #require(art.width == 640 && art.height == 640, "\(url.lastPathComponent): idle sources are 640×640")
            sources.append(art.alpha)
        }
        let n = 640
        var minX = n, minY = n, maxX = -1, maxY = -1
        for alpha in sources {
            for y in 0..<n { for x in 0..<n where alpha[y * n + x] > 10 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }}
        }
        let width = Double(maxX - minX + 1), height = Double(maxY - minY + 1)
        let cropSide = max(width, height) * 1.08
        let originX = Double(minX) - (cropSide - width) / 2
        let originY = Double(minY) - (cropSide - height) / 2

        for (index, name) in FrameSet.idle.frameNames.enumerated() {
            let artExterior = Self.borderFlood(side: n, passable: sources[index].map { $0 <= 10 })
            let frame = try Self.frame(name, "@2x")
            let side = frame.height, alpha = frame.middle
            let step = cropSide / Double(side)
            let outside = Self.iconOutside(alpha, side: side)
            var strays: [String] = []
            for p in 0..<(side * side) where outside[p] {
                let i = p % side, j = p / side
                let x0 = Int((originX + Double(i) * step).rounded(.down))
                let x1 = Int((originX + Double(i + 1) * step).rounded(.up))
                let y0 = Int((originY + Double(j) * step).rounded(.down))
                let y1 = Int((originY + Double(j + 1) * step).rounded(.up))
                var touchesArtOutside = false
                search: for y in y0..<y1 {
                    for x in x0..<x1 where x < 0 || y < 0 || x >= n || y >= n || artExterior[y * n + x] {
                        touchesArtOutside = true
                        break search
                    }
                }
                if !touchesArtOutside { strays.append("(\(i), \(j))") }
            }
            #expect(strays.isEmpty,
                "\(name)@2x: shows outside at \(strays) where the art is solid cat — a widened detail breached the silhouette")
        }
    }

    /// The directory contains exactly the 422 expected PNGs — no stale
    /// leftovers from renamed frames. (211 pictures: the paused set shows two
    /// of the idle ones.)
    @Test func framesDirectoryContainsExactlyTheExpectedFiles() throws {
        let contents = try #require(
            try? FileManager.default.contentsOfDirectory(atPath: Self.framesDirectory.path)
        )
        let pngs = Set(contents.filter { $0.hasSuffix(".png") })
        let expected = Set(FrameSet.allCases.flatMap { set in
            set.frameNames.flatMap { ["\($0).png", "\($0)@2x.png"] }
        })
        #expect(expected.count == 2 * (52 + 30 + 29 + 83 + 17))
        #expect(pngs == expected)
    }

    /// Integration-level load: every frame becomes a template image of the
    /// one frame size with both representations; a missing directory falls
    /// back to nil (StatusItemController then keeps the placeholder icon).
    @Test func frameLibraryLoadsTemplateImagesAndFailsClosedWhenMissing() throws {
        let frames = try #require(StatusItemController.loadFrameImages(from: Self.framesDirectory))
        for set in FrameSet.allCases {
            let images = try #require(frames[set])
            #expect(images.count == set.frameCount)
            for image in images {
                #expect(image.isTemplate, "menu bar frames must be template images")
                #expect(image.size == NSSize(width: 27, height: 21))
                #expect(image.representations.count == 2, "@1x + @2x reps")
            }
        }
        let missing = StatusItemController.loadFrameImages(
            from: URL(fileURLWithPath: "/nonexistent-napcat-frames", isDirectory: true)
        )
        #expect(missing == nil)
    }
}
