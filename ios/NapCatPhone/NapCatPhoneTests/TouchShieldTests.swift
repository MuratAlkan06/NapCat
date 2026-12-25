import CoreGraphics
import Foundation
@testable import NapCatPhone
import Testing

/// When a control takes a touch (#422): the shield's own rule, with every
/// moment and place handed in. The time is `TouchShield.time` throughout.
@MainActor @Suite struct TouchShieldTests {
    static let place = CGRect(x: 16, y: 260, width: 343, height: 60)
    static let start: TimeInterval = 1_000
    nonisolated static let instant: TimeInterval = 0.001

    static func stand(place: CGRect? = place, target: [UInt8] = [1], bytes: [UInt8] = [2], isOffered: Bool = true,
                      isActive: Bool = true) -> TouchShield.Stand {
        TouchShield.Stand(place: place, use: TouchShield.Use(target: target, bytes: bytes, isOffered: isOffered, isActive: isActive))
    }

    static func shield(_ stand: TouchShield.Stand = stand()) -> TouchShield {
        var shield = TouchShield()
        shield.stands(stand, at: start)
        return shield
    }

    static func activation(_ moment: TimeInterval, isOnControl: Bool = true) -> TouchShield.Activation {
        TouchShield.Activation(began: moment, isOnControl: isOnControl)
    }

    /// What the shield says of a touch just before the time is full since
    /// `moment`, as it is full, and long after.
    static func answers(_ shield: TouchShield, since moment: TimeInterval, isOnControl: Bool = true) -> [Bool] {
        [moment + TouchShield.time - instant, moment + TouchShield.time, moment + 1_000]
            .map { shield.takes(activation($0, isOnControl: isOnControl)) }
    }

    @Test func aTouchIsTakenOnceTheTimeIsFull() {
        #expect(TouchShield.time > 0)
        let shield: TouchShield = Self.shield()
        #expect(Self.answers(shield, since: Self.start) == [false, true, true])
        #expect(!shield.takes(Self.activation(Self.start)) && !shield.takes(Self.activation(Self.start - 1_000)))
        #expect(!TouchShield().takes(Self.activation(.greatestFiniteMagnitude)), "never read")
    }

    /// One that began beside the control is refused however long the control
    /// had stood.
    @Test func aTouchBesideTheControlIsNeverTaken() {
        #expect(Self.answers(Self.shield(), since: Self.start, isOnControl: false) == [false, false, false])
        #expect(Self.answers(Self.shield(), since: Self.start) == [false, true, true], "the same, begun on it")
    }

    static let changes: [(name: String, stand: TouchShield.Stand)] = [
        ("another place", stand(place: place.offsetBy(dx: 0, dy: 1))),
        ("another size", stand(place: CGRect(x: 16, y: 260, width: 343, height: 61))),
        ("another target", stand(target: [9])),
        ("other bytes", stand(bytes: [2, 0])),
    ]

    /// Each part of how it stands starts the time anew, whichever changed and
    /// however long it had stood; and so does a change back.
    @Test func eachChangeStartsTheTimeAnew() {
        for (name, changed) in Self.changes {
            var shield: TouchShield = Self.shield()
            let later: TimeInterval = Self.start + 100
            shield.stands(changed, at: later)
            #expect(Self.answers(shield, since: later) == [false, true, true], "\(name)")
            shield.stands(Self.stand(), at: later + 100)
            #expect(Self.answers(shield, since: later + 100) == [false, true, true], "\(name), and back")
        }
    }

    /// Off offer, with the app not active, or while its place is not settled,
    /// a control takes no touch at all, and the time starts as that ends.
    @Test func aControlThatCannotBeUsedTakesNothing() {
        for (name, off) in [("off offer", Self.stand(isOffered: false)), ("not active", Self.stand(isActive: false)), ("no place", Self.stand(place: nil))] {
            #expect(Self.answers(Self.shield(off), since: Self.start) == [false, false, false], "\(name)")
            var shield: TouchShield = Self.shield()
            shield.stands(off, at: Self.start + 100)
            #expect(Self.answers(shield, since: Self.start + 100) == [false, false, false], "\(name)")
            shield.stands(Self.stand(), at: Self.start + 200)
            #expect(Self.answers(shield, since: Self.start + 200) == [false, true, true], "\(name), and back")
        }
    }

    @Test func aReadingThatChangesNothingStartsNothing() {
        var shield: TouchShield = Self.shield()
        shield.stands(Self.stand(), at: Self.start + TouchShield.time)
        #expect(Self.answers(shield, since: Self.start) == [false, true, true])
        shield.moved(at: Self.start + 100)
        #expect(Self.answers(shield, since: Self.start + 100) == [false, true, true], "seen on its way")
    }

    // MARK: When an activation began

    /// A touch's activation began with the touch, however late the finger
    /// left; and one that no touch made, as it came.
    @Test func anActivationCountsFromItsTouchsBeginning() {
        #expect(TouchBeginning().ofActivation(at: 7) == Self.activation(7), "no touch: it has no place, and obeys the clock alone")
        for lift: TimeInterval in [0.01, 10, 1_000] {
            for isOnControl in [true, false] {
                var touch = TouchBeginning()
                touch.touchBegan(at: Self.start, isOnControl: isOnControl)
                let its: TouchShield.Activation = Self.activation(Self.start, isOnControl: isOnControl)
                let left: TimeInterval = Self.start + lift
                #expect(touch.ofActivation(at: left) == its, "while it is down")
                touch.touchesEnded(at: left)
                let (soon, late) = (left + TouchShield.time - Self.instant, left + TouchShield.time)
                #expect(touch.ofActivation(at: left) == its && touch.ofActivation(at: soon) == its, "as it left")
                touch.touchesEnded(at: late)
                #expect(touch.ofActivation(at: late) == Self.activation(late), "long after it left; it is told of once")
            }
        }
    }

    /// Of several fingers the first counts, with its moment and its place; of
    /// two at one moment, one that was not on the control; and a later touch
    /// counts anew.
    @Test func theFirstFingerCounts() {
        for isOnControl in [true, false] {
            var touch = TouchBeginning()
            touch.touchBegan(at: Self.start, isOnControl: isOnControl)
            touch.touchBegan(at: Self.start + 3, isOnControl: !isOnControl)
            #expect(touch.ofActivation(at: Self.start + 4) == Self.activation(Self.start, isOnControl: isOnControl))
            touch.touchBegan(at: Self.start - 1, isOnControl: !isOnControl)
            #expect(touch.ofActivation(at: Self.start + 4) == Self.activation(Self.start - 1, isOnControl: !isOnControl), "told of later")
            touch.touchesEnded(at: Self.start + 4)
            touch.touchBegan(at: Self.start + 4.1, isOnControl: isOnControl)
            #expect(touch.ofActivation(at: Self.start + 5) == Self.activation(Self.start + 4.1, isOnControl: isOnControl))
            var both = TouchBeginning()
            both.touchBegan(at: Self.start, isOnControl: isOnControl)
            both.touchBegan(at: Self.start, isOnControl: !isOnControl)
            #expect(both.ofActivation(at: Self.start + 1) == Self.activation(Self.start, isOnControl: false), "at one moment")
        }
    }

    /// A touch stamped later than the clock says counts for no later than the
    /// clock: it is taken no sooner than one stamped as it came.
    @Test func aStampAheadOfTheClockCountsAsTheClockSays() {
        for ahead: TimeInterval in [Self.instant, TouchShield.time, 1_000] {
            var touch = TouchBeginning()
            let now: TimeInterval = Self.start + TouchShield.time - Self.instant
            touch.touchBegan(at: now + ahead, isOnControl: true)
            #expect(touch.ofActivation(at: now) == Self.activation(now), "while it is down")
            #expect(!Self.shield().takes(touch.ofActivation(at: now)))
            touch.touchesEnded(at: now)
            #expect(touch.ofActivation(at: now) == Self.activation(now), "as it left")
        }
    }

    /// The app's clock is the one the system stamps its touches by, which it
    /// documents as the time the system has been awake since it started.
    @Test func theClockIsTheTouchesOwn() {
        let before: TimeInterval = ProcessInfo.processInfo.systemUptime
        let now: TimeInterval = TouchClock.system.now()
        #expect(before <= now + Self.instant && now <= ProcessInfo.processInfo.systemUptime + Self.instant)
    }

    // MARK: One time, one gate

    /// The time is written once; it is read by the shield alone; and no test
    /// holds its number.
    @Test func theTimeIsOneConstant() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let sites: [String: [String: Int]] = ["Model/TouchShield.swift": [
            "return activation.began >= since + Self.time": 1, "if let ended, now >= ended + TouchShield.time { return untouched }": 1,
        ]]
        func failures(_ app: [CloudKitStructureTests.Source]) -> [String] {
            let declared: Int = app.reduce(0) { $0 + CloudKitStructureTests.occurrences(of: "static let time: TimeInterval = ", in: $1.text) }
            return ReplyStructureTests.sites(#"\b(?:TouchShield|Self)\s*\.\s*time\b"#, sites, app, rule: "the shield alone reads its time")
                + (declared == 1 ? [] : ["one constant"])
        }
        #expect(failures(app).isEmpty, "\(failures(app))")
        ReplyStructureTests.checkCanaries([
            ("a second time", ReplyStructureTests.mutate(app, "\(CloudKitStructureTests.appDir)/Screen/ReplyScreen.swift") {
                $0 + "\nenum Spare { static let time: TimeInterval = 1 }" }),
            ("a second reader", ReplyStructureTests.mutate(app, "\(CloudKitStructureTests.appDir)/Screen/GatedButton.swift") {
                $0 + "\nlet spare = TouchShield.time / 2" }),
        ], app, failures)
    }

    /// A clock of the time the phone has been awake is read at one site, in
    /// the app and in the wire's code it links: the touches' own.
    @Test func theClockIsReadAtOneSite() throws {
        let shipped: [CloudKitStructureTests.Source] = try PrivacyManifestTests.shippedSourceDirs.flatMap(CloudKitStructureTests.swiftFiles)
        let clocks = #"\b(?:CACurrentMediaTime|systemUptime|mach_(?:absolute|continuous|approximate)_time|clock_gettime\w*|ContinuousClock|SuspendingClock|DispatchTime)\b"#
        let sites: [String: [String: Int]] = ["Model/TouchShield.swift": ["static let system = TouchClock { CACurrentMediaTime() }": 1]]
        func failures(_ shipped: [CloudKitStructureTests.Source]) -> [String] {
            ReplyStructureTests.sites(clocks, sites, shipped, rule: "the touches' clock is read at one site")
        }
        #expect(shipped.contains { $0.path == CloudKitStructureTests.wireFile })
        #expect(failures(shipped).isEmpty, "\(failures(shipped))")
        ReplyStructureTests.checkCanaries([
            ("a second reading of the clock", ReplyStructureTests.mutate(shipped, "\(CloudKitStructureTests.appDir)/Screen/GatedButton.swift") {
                $0 + "\n@MainActor func spare() -> Double { CACurrentMediaTime() }" }),
            ("the clock read in the wire", ReplyStructureTests.mutate(shipped, CloudKitStructureTests.wireFile) {
                $0 + "\nfunc spare() -> Double { ProcessInfo.processInfo.systemUptime }" }),
        ], shipped, failures)
    }
}
