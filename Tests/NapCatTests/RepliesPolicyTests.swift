// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat

/// The Replies switch's rules, as tables: off by default; on only by the
/// owner's switch-on with every term true; each off with its own cause,
/// first and with no reading of the pairing; a remote stop judged before
/// anything else; the re-arm asked by one event alone; the note cleared by
/// one event alone.
struct RepliesPolicyTests {
    typealias Halt = ReplyLinkHost.Halt

    static let halts: [Halt] = [.noWord, .command, .kept, .late, .mismatch]

    /// Every place Replies can stand, each reached by its own events.
    enum Start: CaseIterable {
        case off, keptOff, told, noICloud, checking, notPaired, notListening, on
    }

    static func run(_ state: inout RepliesState, _ events: [RepliesEvent], reachable: Bool = true) {
        for event in events { _ = state.apply(event, stopped: false, reachable: reachable) }
    }

    static func state(_ start: Start) -> RepliesState {
        var state = RepliesState()
        switch start {
        case .off: break
        case .keptOff: run(&state, [.switchedOff])
        case .told: run(&state, [.halted(.kept)])
        case .noICloud: run(&state, [.switchedOn(true)], reachable: false)
        case .checking: run(&state, [.switchedOn(true)])
        case .notPaired: run(&state, [.switchedOn(true), .slotRead(false)])
        case .notListening: run(&state, [.switchedOn(true), .slotRead(true), .started(false)])
        case .on: run(&state, [.switchedOn(true), .slotRead(true), .started(true)])
        }
        return state
    }

    static let events: [RepliesEvent] = [
        .stored(true), .stored(false), .switchedOn(true), .switchedOn(false), .switchedOnUnderStop, .switchedOff, .slotRead(true), .slotRead(false),
        .started(true), .started(false), .unpaired, .pairingReplaced, .remoteStop, .shutdown,
    ] + halts.map { .halted($0) }

    static func isEnd(_ effect: RepliesEffect) -> Bool {
        if case .end = effect { return true } else { return false }
    }

    // MARK: - Off by default, and what on takes

    @Test func eachStartIsWhereItSaysItIs() {
        #expect(Start.allCases.map { Self.state($0).phase } == [
            .off, .off, .off, .unavailable(.noICloud), .unavailable(.checking), .unavailable(.notPaired), .unavailable(.notListening), .on,
        ])
        #expect(Start.allCases.filter { Self.state($0).offKept } == [.keptOff, .told])
        #expect(Start.allCases.filter { Self.state($0).note != nil } == [.told])
    }

    @Test func repliesAreOffByDefaultAndTurnOnOneStepAtATime() {
        var state = RepliesState()
        #expect(state.phase == .off && !state.offKept && state.note == nil && !state.shutDown)
        #expect(state.apply(.stored(false), stopped: false, reachable: true) == [] && state == RepliesState())
        #expect(state.apply(.switchedOn(true), stopped: false, reachable: true) == [.readSlot])
        #expect(state.phase == .unavailable(.checking), "unavailable until the reading returns")
        #expect(state.apply(.slotRead(true), stopped: false, reachable: true) == [.start])
        #expect(state.phase == .unavailable(.checking), "and until the host answered")
        #expect(state.apply(.started(true), stopped: false, reachable: true) == [.makeArmedFile])
        #expect(state.phase == .on)
        // On, a stored on reads the pairing again and starts nothing.
        #expect(state.apply(.stored(true), stopped: false, reachable: true) == [.readSlot] && state.phase == .on)
        #expect(state.apply(.slotRead(true), stopped: false, reachable: true) == [] && state.phase == .on)
    }

    /// Each term that is false keeps Replies unavailable with its reason,
    /// and is tried again by the next stored read.
    @Test func eachMissingTermHasItsReasonAndIsTriedAgain() {
        var state = RepliesState()
        #expect(state.apply(.switchedOn(true), stopped: false, reachable: false) == [] && state.phase == .unavailable(.noICloud))
        #expect(state.apply(.stored(true), stopped: false, reachable: false) == [] && state.phase == .unavailable(.noICloud))
        #expect(state.apply(.slotRead(true), stopped: false, reachable: false) == [], "nothing starts in a build that cannot reach iCloud")
        #expect(state.apply(.stored(true), stopped: false, reachable: true) == [.readSlot] && state.phase == .unavailable(.checking))
        #expect(state.apply(.slotRead(false), stopped: false, reachable: true) == [] && state.phase == .unavailable(.notPaired))
        #expect(state.apply(.stored(true), stopped: false, reachable: true) == [.readSlot] && state.phase == .unavailable(.notPaired),
                "the reason shown stands until the reading returns")
        #expect(state.apply(.slotRead(true), stopped: false, reachable: true) == [.start])
        #expect(state.apply(.started(false), stopped: false, reachable: true) == [], "a false answer makes no armed file")
        #expect(state.phase == .unavailable(.notListening))
        #expect(state.apply(.stored(true), stopped: false, reachable: true) == [.readSlot] && state.phase == .unavailable(.notListening))
        #expect(state.apply(.slotRead(true), stopped: false, reachable: true) == [.start])
        #expect(state.apply(.started(true), stopped: false, reachable: true) == [.makeArmedFile] && state.phase == .on)
        // A build that stopped reaching iCloud would end what is on.
        #expect(state.apply(.stored(true), stopped: false, reachable: false) == [.end(.repliesOff)] && state.phase == .unavailable(.noICloud))
    }

    /// Over every state and event: the host is started only from a paired
    /// reading, the armed file made only once it answered, and the phase
    /// reads on only from that answer.
    @Test func onlyAPairedReadingStartsAndOnlyTheHostsAnswerArms() {
        for start in Start.allCases {
            for event in Self.events {
                for stopped in [false, true] {
                    var state = Self.state(start)
                    let before = state
                    let effects = state.apply(event, stopped: stopped, reachable: true)
                    let row = "\(start), \(event), stopped \(stopped)"
                    if effects.contains(.start) { #expect(event == .slotRead(true) && before.enabled && before.phase != .on && !stopped, "\(row)") }
                    if effects.contains(.makeArmedFile) { #expect(event == .started(true) && before.enabled && !stopped, "\(row)") }
                    if state.phase == .on { #expect(before.phase == .on || event == .started(true), "\(row)") }
                    if effects.contains(.readSlot) { #expect(event == .stored(true) || event == .switchedOn(true), "\(row)") }
                    if state.enabled, !before.enabled { #expect(event == .stored(true) || event == .switchedOn(true), "\(row)") }
                }
            }
        }
    }

    @Test func theStoredSwitchIsOnOnlyWhenBothReadABoolTrue() {
        let rows: [(String, Any?, Any?, on: Bool, off: Bool)] = [
            ("absent in both", nil, nil, false, true), ("true in both", true, true, true, false),
            ("true here alone", true, nil, false, false), ("true searched alone", nil, true, false, false),
            ("true here, false searched", true, false, false, false), ("false in both", false, false, false, true),
            ("false here, true searched", false, true, false, false), ("text", "YES", "YES", false, true), ("2", 2, 2, false, true),
            ("a date", Date(timeIntervalSince1970: 0), nil, false, true), ("data", Data([1]), Data([1]), false, true),
        ]
        for (name, own, searched, on, off) in rows {
            let stored = StoredReplies(own: own, searched: searched)
            #expect(stored.readsOn == on, "\(name)")
            #expect(stored.readsOff == off, "\(name)")
        }
    }

    // MARK: - Every off, by its cause

    /// Each off path's effects from every state: the end first, with its
    /// own cause; the stored switch written off by the owner, Unpair and
    /// the host's own off alone; no reading of the pairing asked.
    @Test func eachOffPathHandsItsOwnCause() {
        for start in Start.allCases {
            let on = Self.state(start).enabled
            var rows: [(RepliesEvent, [RepliesEffect], RepliesPhase, kept: Bool)] = [
                (.switchedOff, [.end(.repliesOff), .storeOff, .dropRearm], .off, true),
                (.unpaired, [.end(.unpaired), .storeOff], .off, true),
                (.remoteStop, [.end(.remoteStop)], .off, true),
                (.shutdown, [.end(.quit)], .off, Self.state(start).offKept),
                (.pairingReplaced, [.end(.pairingReplaced)], on ? .unavailable(.checking) : .off, Self.state(start).offKept),
                (.stored(false), on ? [.end(.repliesOff)] : [], .off, Self.state(start).offKept),
                (.switchedOn(false), on ? [.end(.repliesOff)] : [], .off, Self.state(start).offKept),
            ]
            for halt in Self.halts { rows.append((.halted(halt), [.end(.repliesOff), .storeOff], .off, true)) }
            for (event, effects, phase, kept) in rows {
                var state = Self.state(start)
                #expect(state.apply(event, stopped: false, reachable: true) == effects, "\(start), \(event)")
                #expect(state.phase == phase && state.offKept == kept, "\(start), \(event): \(state)")
            }
        }
    }

    /// A reading that is not paired ends what is on, with its own cause; the
    /// stored switch is not written.
    @Test func aReadingThatIsNotPairedEndsWhatIsOn() {
        for start in Start.allCases {
            var state = Self.state(start)
            let before = state
            let effects = state.apply(.slotRead(false), stopped: false, reachable: true)
            #expect(effects == (start == .on ? [.end(.pairingNotLive)] : []), "\(start)")
            #expect(state.phase == (before.enabled ? .unavailable(.notPaired) : .off) && state.offKept == before.offKept, "\(start)")
        }
    }

    /// Over every state, event and stop: an end is the first effect of its
    /// event, once, and no event that ends Replies asks for a reading.
    @Test func anEndComesFirstAndAsksForNoReading() {
        for start in Start.allCases {
            for event in Self.events {
                for stopped in [false, true] {
                    var state = Self.state(start)
                    let effects = state.apply(event, stopped: stopped, reachable: true)
                    guard effects.contains(where: Self.isEnd) else { continue }
                    #expect(Self.isEnd(effects[0]) && effects.filter(Self.isEnd).count == 1, "\(start), \(event): \(effects)")
                    #expect(!effects.contains(.readSlot) && !effects.contains(.start), "\(start), \(event): \(effects)")
                }
            }
        }
    }

    /// A kept off stays off for every stored read; only the owner's on the
    /// store confirms releases it.
    @Test func aKeptOffIsReleasedByTheOwnersConfirmedOnAlone() {
        let offs: [RepliesEvent] = [.switchedOff, .unpaired, .remoteStop] + Self.halts.map { .halted($0) }
        for off in offs {
            var state = Self.state(.on)
            _ = state.apply(off, stopped: false, reachable: true)
            for event in Self.events where event != .switchedOn(true) && event != .shutdown {
                _ = state.apply(event, stopped: false, reachable: true)
                #expect(state.phase == .off && state.offKept, "\(off), then \(event)")
            }
            #expect(state.apply(.switchedOn(true), stopped: false, reachable: true) == [.readSlot] && !state.offKept, "\(off)")
        }
    }

    @Test func afterAQuitNothingStartsAndTheHostsOwnOffStillCounts() {
        for start in Start.allCases {
            var quit = Self.state(start)
            _ = quit.apply(.shutdown, stopped: false, reachable: true)
            for event in Self.events {
                var state = quit
                let effects = state.apply(event, stopped: false, reachable: true)
                if case .halted = event {
                    #expect(effects == [.end(.repliesOff), .storeOff] && state.phase == .off, "\(event)")
                } else {
                    #expect(effects == [] && state == quit, "\(event)")
                }
            }
        }
    }

    // MARK: - A remote stop

    /// With a stop in force nothing is read, started, made or turned on,
    /// from any state by any event, and what is on ends with the stop's
    /// cause.
    @Test func withAStopInForceNothingTurnsRepliesOn() {
        for start in Start.allCases {
            for event in Self.events {
                var state = Self.state(start)
                let before = state
                let effects = state.apply(event, stopped: true, reachable: true)
                let row = "\(start), \(event): \(effects)"
                for never in [RepliesEffect.readSlot, .start, .makeArmedFile] { #expect(!effects.contains(never), "\(row)") }
                #expect(!state.enabled || (event == .pairingReplaced && before.enabled), "\(row)")
                switch event {
                case .stored, .switchedOn, .slotRead, .started:
                    #expect(effects == (before.enabled ? [.end(.remoteStop)] : []) && state.offKept, "\(row)")
                case .switchedOnUnderStop:
                    #expect(effects == (before.enabled ? [.end(.remoteStop)] : []) + [.askRearm] && state.offKept, "\(row)")
                default: break
                }
            }
        }
    }

    /// The re-arm is asked by one event, with a stop in force, and by no
    /// other event in any state.
    @Test func oneEventAsksForTheRearm() {
        for start in Start.allCases {
            for event in Self.events {
                for stopped in [false, true] {
                    var state = Self.state(start)
                    let asked = state.apply(event, stopped: stopped, reachable: true).filter { $0 == .askRearm }.count
                    #expect(asked == (event == .switchedOnUnderStop && stopped ? 1 : 0), "\(start), \(event), stopped \(stopped)")
                }
            }
        }
    }

    // MARK: - What the owner is told

    @Test func theHostsFiveValuesMapToThreeNotes() {
        #expect(Self.halts.map { RepliesNote($0) } == [.noWord, .command, .unconfirmed, .unconfirmed, .unconfirmed])
        #expect(RepliesNote.allCases == [.unconfirmed, .noWord, .command])
    }

    /// The note stands through every event but the owner's confirmed on; a
    /// later firing replaces it.
    @Test func theNoteIsClearedByTheOwnersConfirmedOnAlone() {
        for halt in Self.halts {
            var told = Self.state(.on)
            _ = told.apply(.halted(halt), stopped: false, reachable: true)
            #expect(told.note == RepliesNote(halt))
            for event in Self.events {
                for stopped in [false, true] {
                    var state = told
                    _ = state.apply(event, stopped: stopped, reachable: true)
                    let expected: RepliesNote? = switch event {
                    case .switchedOn(true) where !stopped: nil
                    case .halted(let later): RepliesNote(later)
                    default: RepliesNote(halt)
                    }
                    #expect(state.note == expected, "\(halt), then \(event), stopped \(stopped)")
                }
            }
        }
    }
}
