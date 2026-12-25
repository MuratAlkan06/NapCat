// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat

/// The Replies switch's rules, as tables: off by default; on only by the
/// owner's switch-on with every term true; each off with its own cause,
/// first and with no reading of the pairing; a remote stop judged before
/// anything else; the re-arm asked by one event alone; the note kept by the
/// host's own off and cleared by the owner's confirmed on, each alone; a run
/// that finds a kept note starts as that off left the last one; and what
/// became of an offer, which shows one line while Replies are on and has no
/// effect in any state.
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
    ] + halts.map { .halted($0) } + reported

    /// What the offers' side tells, and that the armed file was not made.
    static let reported: [RepliesEvent] = RepliesOfferReport.allCases.map { .offered($0) } + [.armedFileNotMade]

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
        #expect(state.apply(.switchedOn(true), stopped: false, reachable: true) == [.clearNote, .readSlot])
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
        #expect(state.apply(.switchedOn(true), stopped: false, reachable: false) == [.clearNote] && state.phase == .unavailable(.noICloud))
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

    /// The effects of the host's own off, in order: the end, the note's code,
    /// the stored off.
    static func toldEffects(_ halt: Halt) -> [RepliesEffect] { [.end(.repliesOff), .storeNote(RepliesNote(halt)), .storeOff] }

    /// Each off path's effects from every state: the end first, with its
    /// own cause; the stored switch written off by the owner, Unpair and
    /// the host's own off alone, the last after its note's code; no reading
    /// of the pairing asked.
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
            for halt in Self.halts { rows.append((.halted(halt), Self.toldEffects(halt), .off, true)) }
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
            #expect(state.apply(.switchedOn(true), stopped: false, reachable: true) == [.clearNote, .readSlot] && !state.offKept, "\(off)")
        }
    }

    @Test func afterAQuitNothingStartsAndTheHostsOwnOffStillCounts() {
        for start in Start.allCases {
            var quit = Self.state(start)
            _ = quit.apply(.shutdown, stopped: false, reachable: true)
            for event in Self.events {
                var state = quit
                let effects = state.apply(event, stopped: false, reachable: true)
                if case .halted(let halt) = event {
                    #expect(effects == Self.toldEffects(halt) && state.phase == .off, "\(event)")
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
    // AMENDED (#425, deliberate): what became of an offer leaves Replies as
    // they were, on ones too; the stop's own event ends them (was: a new
    // pairing's alone).
    @Test func withAStopInForceNothingTurnsRepliesOn() {
        for start in Start.allCases {
            for event in Self.events {
                var state = Self.state(start)
                let before = state
                let effects = state.apply(event, stopped: true, reachable: true)
                let row = "\(start), \(event): \(effects)"
                for never in [RepliesEffect.readSlot, .start, .makeArmedFile] { #expect(!effects.contains(never), "\(row)") }
                let leavesOn: Bool = event == .pairingReplaced || Self.reported.contains(event)
                #expect(!state.enabled || (leavesOn && before.enabled), "\(row)")
                if Self.reported.contains(event) { #expect(effects == [] && state.phase == before.phase, "\(row)") }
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

    // MARK: - The note outlives the run

    /// Over every state, event and stop: the host's own off alone keeps a
    /// note, its own, and the owner's confirmed on alone clears what is kept.
    @Test func theNoteIsKeptByTheHostsOwnOffAndClearedByTheConfirmedOnAlone() {
        for start in Start.allCases {
            for event in Self.events {
                for stopped in [false, true] {
                    var state = Self.state(start)
                    let effects = state.apply(event, stopped: stopped, reachable: true)
                    let kept: [RepliesEffect] = effects.filter { if case .storeNote = $0 { true } else { false } }
                    let expected: [RepliesEffect] = if case .halted(let halt) = event { [.storeNote(RepliesNote(halt))] } else { [] }
                    let clears: Int = effects.filter { $0 == .clearNote }.count
                    #expect(kept == expected, "\(start), \(event), stopped \(stopped)")
                    #expect(clears == (event == .switchedOn(true) && !stopped ? 1 : 0), "\(start), \(event), stopped \(stopped)")
                }
            }
        }
    }

    /// The owner's confirmed on clears what is kept on every such on, before
    /// the pairing is read, and after an end where there is one.
    @Test func aConfirmedOnClearsBeforeThePairingIsRead() {
        for start in Start.allCases {
            var near = Self.state(start)
            let read: [RepliesEffect] = [.clearNote, .readSlot]
            #expect(near.apply(.switchedOn(true), stopped: false, reachable: true) == read, "\(start)")
            var far = Self.state(start)
            let ends: [RepliesEffect] = start == .on ? [.end(.repliesOff)] : []
            #expect(far.apply(.switchedOn(true), stopped: false, reachable: false) == ends + [.clearNote], "\(start), no iCloud")
        }
    }

    /// A run that finds a kept note is in the very state the host's own off
    /// left the last one in, whatever the stop and the build say; so every
    /// row above from that state holds for it. It asks for nothing.
    @Test func aKeptNoteStartsTheRunAsTheHostsOwnOffLeftTheLast() {
        for halt in Self.halts {
            var told = Self.state(.on)
            _ = told.apply(.halted(halt), stopped: false, reachable: true)
            for stopped in [false, true] {
                for reachable in [false, true] {
                    var run = RepliesState()
                    #expect(run.apply(.noteKept(RepliesNote(halt)), stopped: stopped, reachable: reachable) == [], "\(halt)")
                    #expect(run == told && run.phase == .off && run.offKept, "\(halt): \(run)")
                    #expect(run.apply(.stored(true), stopped: stopped, reachable: reachable) == [] && run == told, "\(halt): a stored on turns nothing on")
                }
            }
        }
    }

    /// It counts at launch alone: in a run in which anything has happened it
    /// changes nothing, a second one included.
    @Test func aKeptNoteCountsInANewRunAlone() {
        for start in Start.allCases where start != .off {
            for note in RepliesNote.allCases {
                for stopped in [false, true] {
                    var state = Self.state(start)
                    let before = state
                    #expect(state.apply(.noteKept(note), stopped: stopped, reachable: true) == [] && state == before, "\(start), \(note)")
                }
            }
        }
        var quit = RepliesState()
        _ = quit.apply(.shutdown, stopped: false, reachable: true)
        let ended = quit
        #expect(quit.apply(.noteKept(.command), stopped: false, reachable: true) == [] && quit == ended, "after a quit")
    }

    /// The three codes, as they stand in the owner's preferences: a stored
    /// format, so a spelling is never changed or reused. Each names its note,
    /// and no other text and no other type names one.
    @Test func theThreeCodesAreAStoredFormat() {
        let codes: [String] = ["unconfirmed", "noWord", "command"]
        #expect(RepliesNote.allCases.map(\.rawValue) == codes)
        for (code, note) in zip(codes, RepliesNote.allCases) {
            let stored = StoredRepliesNote(own: code)
            #expect(stored.note == note && !stored.isGone, "\(code)")
        }
        #expect(StoredRepliesNote(own: nil).note == nil && StoredRepliesNote(own: nil).isGone)
        for value in Self.noNotes {
            let stored = StoredRepliesNote(own: value)
            #expect(stored.note == nil && !stored.isGone, "\(value)")
        }
    }

    // MARK: - Offers that do not get through

    /// On, after each of `reports` in turn.
    static func on(after reports: [RepliesOfferReport]) -> RepliesState {
        var state = Self.state(.on)
        run(&state, reports.map { .offered($0) })
        return state
    }

    /// Switched on again by the owner, from wherever an end left it.
    static func onAgain(_ state: RepliesState) -> RepliesState {
        var state = state
        run(&state, [.switchedOn(true), .slotRead(true), .started(true)])
        return state
    }

    /// Over every state, before and after a quit, with a line there or none
    /// and with a stop in force or none: what the offers' side tells has no
    /// effect and leaves the phase, the kept off and the note as they were.
    /// Unless Replies are on with no stop in force, no line stands after it.
    @Test func whatBecameOfAnOfferHasNoEffectInAnyState() {
        var starts: [RepliesState] = Start.allCases.map { Self.state($0) }
        starts.append(Self.on(after: [.notSaved]))
        starts.append(Self.on(after: [.unanswered]))
        for var quit in starts {
            _ = quit.apply(.shutdown, stopped: false, reachable: true)
            starts.append(quit)
        }
        for before in starts {
            for event in Self.reported {
                for stopped in [false, true] {
                    var state = before
                    let effects: [RepliesEffect] = state.apply(event, stopped: stopped, reachable: true)
                    let row = "\(before), \(event), stopped \(stopped)"
                    #expect(effects == [], "\(row)")
                    #expect(state.phase == before.phase && state.offKept == before.offKept, "\(row)")
                    #expect(state.note == before.note && state.shutDown == before.shutDown, "\(row)")
                    guard before.phase != .on || stopped else { continue }
                    #expect(state.trouble == nil && !state.unanswered, "\(row)")
                }
            }
        }
    }

    /// A failed save shows at the first.
    @Test func aFailedSaveShowsAtTheFirst() {
        #expect(Self.state(.on).trouble == nil)
        #expect(Self.on(after: [.notSaved]).trouble == .iCloud)
    }

    /// A refusal of this Mac's key shows at the first too. It does not count
    /// as an answer that did not come from iCloud, nor does such an answer
    /// show it, and the next published offer takes it away.
    @Test func aRefusalOfTheKeyShowsAtTheFirst() {
        let rows: [([RepliesOfferReport], RepliesTrouble?)] = [
            ([.notSigned], .key), ([.notSigned, .unanswered], .key), ([.unanswered, .notSigned], .key), ([.unanswered, .unanswered], .iCloud),
            ([.notSigned, .notSaved], .iCloud), ([.notSaved, .notSigned], .key), ([.unanswered, .notSigned, .unanswered], .iCloud),
            ([.notSigned, .published], nil), ([.unanswered, .notSigned, .published, .unanswered], nil),
            ([.unanswered, .unanswered, .notSigned, .unanswered], .iCloud), ([.notSaved, .notSigned, .unanswered], .key),
        ]
        for (reports, trouble) in rows {
            #expect(Self.on(after: reports).trouble == trouble, "\(reports)")
        }
    }

    /// An answer that did not come from iCloud shows at the second with no
    /// published offer in between: a stop that was not read and a save that
    /// was not confirmed count together, in either order.
    @Test func anAnswerThatDidNotComeShowsAtTheSecond() throws {
        let codes: [ReplyOfferLine] = [.stopUnread, .notConfirmed]
        for first in codes {
            for second in codes {
                let one: RepliesOfferReport = try #require(RepliesController.offerReport(first))
                let two: RepliesOfferReport = try #require(RepliesController.offerReport(second))
                #expect(Self.on(after: [one]).trouble == nil, "\(first)")
                #expect(Self.on(after: [one, two]).trouble == .iCloud, "\(first), \(second)")
                #expect(Self.on(after: [one, .published, two]).trouble == nil, "\(first), published, \(second)")
                #expect(Self.on(after: [one, .published, two, one]).trouble == .iCloud, "counted anew")
            }
        }
    }

    /// The next published offer takes the line away and forgets what counted
    /// toward it: one answer that does not come after it shows nothing.
    @Test func aPublishedOfferClearsTheLine() {
        let shown: [[RepliesOfferReport]] = [[.notSaved], [.unanswered, .unanswered], [.unanswered, .notSaved]]
        for reports in shown {
            #expect(Self.on(after: reports).trouble == .iCloud, "\(reports)")
            #expect(Self.on(after: reports + [.published]) == Self.state(.on), "\(reports)")
            #expect(Self.on(after: reports + [.published, .unanswered]).trouble == nil, "\(reports)")
        }
    }

    /// The newest reason shows: the armed file's at once, then iCloud's after
    /// a failed save, and the other way round. A first answer that did not
    /// come leaves the line that stands.
    @Test func theNewestReasonShows() {
        var state = Self.state(.on)
        let steps: [(RepliesEvent, RepliesTrouble)] = [
            (.armedFileNotMade, .sessions), (.offered(.unanswered), .sessions), (.offered(.notSaved), .iCloud), (.armedFileNotMade, .sessions),
            (.offered(.unanswered), .iCloud),
        ]
        for (index, (event, trouble)) in steps.enumerated() {
            #expect(state.apply(event, stopped: false, reachable: true) == [])
            #expect(state.trouble == trouble, "step \(index), \(event)")
        }
        Self.run(&state, [.offered(.published)])
        #expect(state == Self.state(.on), "one line at a time: nothing is left under it")
    }

    /// A published offer takes the armed file's line away too.
    @Test func aPublishedOfferClearsTheArmedFilesLine() {
        var state = Self.state(.on)
        Self.run(&state, [.armedFileNotMade, .offered(.published)])
        #expect(state == Self.state(.on))
    }

    /// Every way Replies come to be not on takes the line, and what counted
    /// toward one: the next on starts with none and with nothing remembered.
    @Test func whateverEndsRepliesTakesTheLineAway() {
        let ends: [(event: RepliesEvent, stopped: Bool, reachable: Bool)] = [
            (.switchedOff, false, true), (.unpaired, false, true), (.pairingReplaced, false, true), (.slotRead(false), false, true),
            (.stored(false), false, true), (.switchedOn(false), false, true), (.started(false), false, true),
            (.stored(true), false, false), (.switchedOn(true), false, false),
            (.remoteStop, false, true), (.remoteStop, true, true), (.stored(true), true, true), (.switchedOnUnderStop, true, true),
            (.shutdown, false, true),
        ]
        let fired: [(event: RepliesEvent, stopped: Bool, reachable: Bool)] = Self.halts.map { (event: .halted($0), stopped: false, reachable: true) }
        let rows = ends + fired
        for reports in [[.notSaved], [.unanswered]] as [[RepliesOfferReport]] {
            for (event, stopped, reachable) in rows {
                var state = Self.on(after: reports)
                _ = state.apply(event, stopped: stopped, reachable: reachable)
                let row = "\(reports), \(event), stopped \(stopped), reachable \(reachable)"
                #expect(state.phase != .on && state.trouble == nil && !state.unanswered, "\(row)")
                guard event != .shutdown else { continue }
                var again = Self.onAgain(state)
                #expect(again.phase == .on && again.trouble == nil, "\(row)")
                _ = again.apply(.offered(.unanswered), stopped: false, reachable: true)
                #expect(again.trouble == nil, "\(row): counted anew")
            }
        }
    }

    /// Opening the menu or Settings, and a reading that finds the iPhone
    /// paired, change neither the line nor what counts toward one: no offer
    /// went out.
    @Test func anOpeningLeavesTheLineStanding() {
        for event in [.stored(true), .slotRead(true)] as [RepliesEvent] {
            for reports in [[.notSaved], [.unanswered]] as [[RepliesOfferReport]] {
                var state = Self.on(after: reports)
                let before = state
                _ = state.apply(event, stopped: false, reachable: true)
                #expect(state == before, "\(event), \(reports)")
                _ = state.apply(.offered(.unanswered), stopped: false, reachable: true)
                #expect(state.trouble == .iCloud, "\(event), \(reports)")
            }
        }
    }

    /// Stored values that name no note: other texts, the host's own values
    /// and near spellings among them, and other types.
    static var noNotes: [Any] {
        let texts: [Any] = ["", "Command", "COMMAND", "command ", " command", "noword", "NoWord", "no word", "unconfirmed\n", "kept", "late", "mismatch",
                            "repliesOff"]
        let others: [Any] = [1, 0, true, false, 1.5, Data("command".utf8), Date(timeIntervalSince1970: 0), ["command"], ["command": "command"]]
        return texts + others
    }
}
