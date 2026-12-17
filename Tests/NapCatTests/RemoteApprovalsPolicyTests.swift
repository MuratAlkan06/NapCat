// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import Testing
@testable import NapCat
@testable import NapCatWire

/// F4 slice S2: the remote-approvals toggle and its kill switch as pure state
/// (`RemoteApprovalsState`). Default off; only a stored `true` turns it on;
/// turning it off — from any on phase — is the kill switch, every time; a
/// quit is final.
struct RemoteApprovalsPolicyTests {
    // MARK: - The stored toggle

    struct StoredRow: Sendable, CustomTestStringConvertible {
        let note: String
        let stored: StoredValue
        let enabled: Bool
        var testDescription: String { note }
    }

    /// Sendable stand-ins for what `UserDefaults.object(forKey:)` can return.
    enum StoredValue: Sendable {
        case absent, bool(Bool), int(Int), double(Double), string(String), array, date

        var value: Any? {
            switch self {
            case .absent: return nil
            case .bool(let flag): return NSNumber(value: flag)
            case .int(let number): return NSNumber(value: number)
            case .double(let number): return NSNumber(value: number)
            case .string(let text): return text as NSString
            case .array: return [true] as NSArray
            case .date: return NSDate(timeIntervalSince1970: 1_800_000_000)
            }
        }
    }

    static let storedRows: [StoredRow] = [
        StoredRow(note: "unset — the default is off", stored: .absent, enabled: false),
        StoredRow(note: "stored true", stored: .bool(true), enabled: true),
        StoredRow(note: "stored false", stored: .bool(false), enabled: false),
        StoredRow(note: "defaults write -int 1 reads as the Bool it bridges to", stored: .int(1), enabled: true),
        StoredRow(note: "an integer other than 0/1 is junk", stored: .int(2), enabled: false),
        StoredRow(note: "a fraction is junk", stored: .double(0.5), enabled: false),
        StoredRow(note: "a string is junk, even YES", stored: .string("YES"), enabled: false),
        StoredRow(note: "a string is junk, even true", stored: .string("true"), enabled: false),
        StoredRow(note: "an array is junk", stored: .array, enabled: false),
    ]

    /// With nothing outranking it, the search list reads the app's own value.
    @Test(arguments: storedRows)
    func onlyAStoredTrueTurnsItOn(_ row: StoredRow) {
        #expect(RemoteApprovalsPolicy.enabled(stored: row.stored.value, searched: row.stored.value) == row.enabled)
    }

    struct SearchRow: Sendable, CustomTestStringConvertible {
        let note: String
        /// What the app's own persistent domain holds.
        let stored: StoredValue
        /// What the defaults search list reads.
        let searched: StoredValue
        let enabled: Bool
        var testDescription: String { note }
    }

    /// #205: the app's own domain must hold a Bool `true`, and the search
    /// list must read one too. A `true` only elsewhere (a launch argument,
    /// the global domain, a registered default: all read through the search
    /// list) never turns it on; a value that outranks the app's own and is
    /// anything but a Bool `true` turns it off.
    static let searchRows: [SearchRow] = [
        SearchRow(note: "the app's own true, read through the search list", stored: .bool(true), searched: .bool(true),
                  enabled: true),
        SearchRow(note: "a true elsewhere, the app's own unset", stored: .absent, searched: .bool(true), enabled: false),
        SearchRow(note: "a true elsewhere, the app's own false", stored: .bool(false), searched: .bool(true), enabled: false),
        SearchRow(note: "a true elsewhere, the app's own junk", stored: .string("YES"), searched: .bool(true), enabled: false),
        SearchRow(note: "an outranking false vetoes the app's own true", stored: .bool(true), searched: .bool(false),
                  enabled: false),
        SearchRow(note: "an outranking string disagrees, even YES", stored: .bool(true), searched: .string("YES"),
                  enabled: false),
        SearchRow(note: "an outranking junk number disagrees", stored: .bool(true), searched: .int(2), enabled: false),
        SearchRow(note: "an outranking 1 is the Bool it bridges to", stored: .bool(true), searched: .int(1), enabled: true),
        SearchRow(note: "a search list that reads nothing disagrees", stored: .bool(true), searched: .absent, enabled: false),
    ]

    @Test(arguments: searchRows)
    func anOutsideValueCanTurnItOffButNeverOn(_ row: SearchRow) {
        #expect(RemoteApprovalsPolicy.enabled(stored: row.stored.value, searched: row.searched.value) == row.enabled)
    }

    /// #316, #326: the switch's own key, apart from the keys it used
    /// before, which are retired.
    @Test func theKeyIsItsOwn() {
        #expect(DefaultsKey.remoteApprovalsAnswersEnabled == "remoteApprovalsAnswersEnabled")
        #expect(RetiredDefaultsKey.remoteApprovalsEnabled == "remoteApprovalsEnabled")
        #expect(RetiredDefaultsKey.remoteApprovalsSendingEnabled == "remoteApprovalsSendingEnabled")
        #expect(RetiredDefaultsKey.all.contains(RetiredDefaultsKey.remoteApprovalsEnabled))
        #expect(RetiredDefaultsKey.all.contains(RetiredDefaultsKey.remoteApprovalsSendingEnabled))
        #expect(!RetiredDefaultsKey.all.contains(DefaultsKey.remoteApprovalsAnswersEnabled))
    }

    // MARK: - What holds remote answers (#205)

    struct HoldRow: Sendable, CustomTestStringConvertible {
        let enabled: Bool
        let paired: Bool
        let recordPath: Bool
        let hold: RemoteApprovalsHold?
        var testDescription: String { "enabled \(enabled), paired \(paired), record path \(recordPath)" }
    }

    /// The whole truth table: nothing holds only when all three do;
    /// otherwise the first that fails, in order — the toggle, the pairing,
    /// the record path.
    static let holdRows: [HoldRow] = [
        HoldRow(enabled: false, paired: false, recordPath: false, hold: .off),
        HoldRow(enabled: false, paired: false, recordPath: true, hold: .off),
        HoldRow(enabled: false, paired: true, recordPath: false, hold: .off),
        HoldRow(enabled: false, paired: true, recordPath: true, hold: .off),
        HoldRow(enabled: true, paired: false, recordPath: false, hold: .notPaired),
        HoldRow(enabled: true, paired: false, recordPath: true, hold: .notPaired),
        HoldRow(enabled: true, paired: true, recordPath: false, hold: .noRecordPath),
        HoldRow(enabled: true, paired: true, recordPath: true, hold: nil),
    ]

    @Test(arguments: holdRows)
    func remoteAnswersAreHeldUnlessAllThreeHold(_ row: HoldRow) {
        #expect(RemoteApprovalsPolicy.hold(enabled: row.enabled, paired: row.paired, recordPath: row.recordPath) == row.hold)
    }

    /// Vacuity: eight rows, each combination once, and exactly one holds nothing.
    @Test func theHoldTableIsTheWholeTruthTable() {
        let combinations: Set<String> = Set(Self.holdRows.map { "\($0.enabled) \($0.paired) \($0.recordPath)" })
        #expect(Self.holdRows.count == 8 && combinations.count == 8)
        #expect(Self.holdRows.filter { $0.hold == nil }.count == 1)
    }

    // MARK: - The state machine

    @Test func theDefaultIsOffWithNothingRunning() {
        let state = RemoteApprovalsState()
        #expect(state.phase == .off)
        #expect(!state.enabled)
        #expect(state.finding == nil)
        #expect(!state.shutDown)
        #expect(!state.offKept, "no owner's off is kept at first")
    }

    /// A state in each phase, reached through the machine itself; `kept`:
    /// the owner's off kept first (#213), which only an off state can be.
    static func state(_ phase: RemoteApprovalsPhase, finding: ChannelPolicyFinding? = nil,
                      kept: Bool = false) -> RemoteApprovalsState {
        var state = RemoteApprovalsState()
        if kept { _ = state.apply(.ownerOff) }
        guard phase != .off else { return state }
        _ = state.apply(.toggle(true))
        _ = state.apply(.listened(phase == .listening))
        if let finding { _ = state.apply(.probed(finding)) }
        #expect(state.phase == phase, "fixture: \(phase)")
        return state
    }

    struct TransitionRow: Sendable, CustomTestStringConvertible {
        let from: RemoteApprovalsPhase
        /// The owner's off kept before the event (#213).
        let kept: Bool
        let event: RemoteApprovalsEvent
        let to: RemoteApprovalsPhase
        let effects: [RemoteApprovalsEffect]
        /// The owner's off kept after it.
        let keeps: Bool

        init(from: RemoteApprovalsPhase, kept: Bool = false, event: RemoteApprovalsEvent, to: RemoteApprovalsPhase,
             effects: [RemoteApprovalsEffect], keeps: Bool = false) {
            self.from = from
            self.kept = kept
            self.event = event
            self.to = to
            self.effects = effects
            self.keeps = keeps
        }

        var testDescription: String {
            let before: String = kept ? "\(from), off kept" : "\(from)"
            let after: String = keeps ? "\(to), off kept" : "\(to)"
            return "\(before) + \(event) → \(after)"
        }
    }

    /// Every event in every phase, and in the off phase with the owner's
    /// off kept.
    static let transitions: [TransitionRow] = [
        // Turning on: pessimistic until the listen is confirmed.
        TransitionRow(from: .off, event: .toggle(true), to: .unavailable, effects: [.startListening, .probe]),
        TransitionRow(from: .listening, event: .toggle(true), to: .listening, effects: []),
        TransitionRow(from: .unavailable, event: .toggle(true), to: .unavailable, effects: []),
        // Turning off is the kill switch, from either on phase.
        TransitionRow(from: .off, event: .toggle(false), to: .off, effects: []),
        TransitionRow(from: .listening, event: .toggle(false), to: .off, effects: [.stopListening]),
        TransitionRow(from: .unavailable, event: .toggle(false), to: .off, effects: [.stopListening]),
        // The listen's outcome; a late one after the kill switch is dropped.
        TransitionRow(from: .unavailable, event: .listened(true), to: .listening, effects: []),
        TransitionRow(from: .unavailable, event: .listened(false), to: .unavailable, effects: []),
        TransitionRow(from: .listening, event: .listened(true), to: .listening, effects: []),
        TransitionRow(from: .listening, event: .listened(false), to: .unavailable, effects: []),
        TransitionRow(from: .off, event: .listened(true), to: .off, effects: []),
        TransitionRow(from: .off, event: .listened(false), to: .off, effects: []),
        // A policy reading changes no phase.
        TransitionRow(from: .listening, event: .probed(.noFilePolicy), to: .listening, effects: []),
        TransitionRow(from: .unavailable, event: .probed(.unreadable), to: .unavailable, effects: []),
        TransitionRow(from: .off, event: .probed(.noFilePolicy), to: .off, effects: []),
        // Refresh: nothing while off; re-read while on; retry a failed listen.
        TransitionRow(from: .off, event: .refresh, to: .off, effects: []),
        TransitionRow(from: .listening, event: .refresh, to: .listening, effects: [.probe]),
        TransitionRow(from: .unavailable, event: .refresh, to: .unavailable, effects: [.startListening, .probe]),
        // Quitting is a hard stop.
        TransitionRow(from: .off, event: .shutdown, to: .off, effects: []),
        TransitionRow(from: .listening, event: .shutdown, to: .off, effects: [.stopListening]),
        TransitionRow(from: .unavailable, event: .shutdown, to: .off, effects: [.stopListening]),
        // #213: the owner's off is the kill switch, and it is kept, from
        // every phase.
        TransitionRow(from: .off, event: .ownerOff, to: .off, effects: [], keeps: true),
        TransitionRow(from: .listening, event: .ownerOff, to: .off, effects: [.stopListening], keeps: true),
        TransitionRow(from: .unavailable, event: .ownerOff, to: .off, effects: [.stopListening], keeps: true),
        // The owner's on, with the store's read-back: true turns it on;
        // false (a veto) is the kill switch.
        TransitionRow(from: .off, event: .ownerOn(true), to: .unavailable, effects: [.startListening, .probe]),
        TransitionRow(from: .listening, event: .ownerOn(true), to: .listening, effects: []),
        TransitionRow(from: .unavailable, event: .ownerOn(true), to: .unavailable, effects: []),
        TransitionRow(from: .off, event: .ownerOn(false), to: .off, effects: []),
        TransitionRow(from: .listening, event: .ownerOn(false), to: .off, effects: [.stopListening]),
        TransitionRow(from: .unavailable, event: .ownerOn(false), to: .off, effects: [.stopListening]),
        // The owner's off kept: no stored value turns it on; only the
        // owner's on that the store confirms releases it.
        TransitionRow(from: .off, kept: true, event: .toggle(true), to: .off, effects: [], keeps: true),
        TransitionRow(from: .off, kept: true, event: .toggle(false), to: .off, effects: [], keeps: true),
        TransitionRow(from: .off, kept: true, event: .ownerOff, to: .off, effects: [], keeps: true),
        TransitionRow(from: .off, kept: true, event: .ownerOn(true), to: .unavailable, effects: [.startListening, .probe]),
        TransitionRow(from: .off, kept: true, event: .ownerOn(false), to: .off, effects: [], keeps: true),
        TransitionRow(from: .off, kept: true, event: .listened(true), to: .off, effects: [], keeps: true),
        TransitionRow(from: .off, kept: true, event: .listened(false), to: .off, effects: [], keeps: true),
        TransitionRow(from: .off, kept: true, event: .probed(.noFilePolicy), to: .off, effects: [], keeps: true),
        TransitionRow(from: .off, kept: true, event: .refresh, to: .off, effects: [], keeps: true),
        TransitionRow(from: .off, kept: true, event: .shutdown, to: .off, effects: [], keeps: true),
    ]

    @Test(arguments: transitions)
    func everyEventInEveryPhase(_ row: TransitionRow) {
        var state = Self.state(row.from, kept: row.kept)
        #expect(state.offKept == row.kept, "fixture: kept \(row.kept)")
        #expect(state.apply(row.event) == row.effects)
        #expect(state.phase == row.to)
        #expect(state.enabled == (row.to != .off))
        #expect(state.offKept == row.keeps)
    }

    /// Every event the toggle takes, the owner's two gestures included.
    static let allEvents: [RemoteApprovalsEvent] = [.toggle(true), .toggle(false), .ownerOff, .ownerOn(true), .ownerOn(false),
                                                    .listened(true), .listened(false), .probed(.noFilePolicy), .refresh,
                                                    .shutdown]

    /// Vacuity: the table covers the whole event × phase grid, and every
    /// event in the off phase with the owner's off kept.
    @Test func theTableCoversEveryEventInEveryPhase() {
        func kind(_ event: RemoteApprovalsEvent) -> String {
            switch event {
            case .toggle(let on): return "toggle(\(on))"
            case .ownerOff: return "ownerOff"
            case .ownerOn(let readBack): return "ownerOn(\(readBack))"
            case .listened(let ok): return "listened(\(ok))"
            case .probed: return "probed"
            case .refresh: return "refresh"
            case .shutdown: return "shutdown"
            case .remoteStop: return "remoteStop"
            case .rearmed(let readBack): return "rearmed(\(readBack))"
            case .rearmFailed: return "rearmFailed"
            }
        }
        let starts: [(phase: RemoteApprovalsPhase, kept: Bool)] = [(.off, false), (.listening, false), (.unavailable, false),
                                                                   (.off, true)]
        for start in starts {
            for event in Self.allEvents {
                let covered: Bool = Self.transitions.contains { (row: TransitionRow) -> Bool in
                    row.from == start.phase && row.kept == start.kept && kind(row.event) == kind(event)
                }
                #expect(covered, "no row for \(start.phase), kept \(start.kept) + \(kind(event))")
            }
        }
        #expect(Self.transitions.count == starts.count * Self.allEvents.count, "one row each")
    }

    /// #213: from the default state, every sequence of up to four events:
    /// a kept off is always off; only the owner's off keeps it, and only
    /// the owner's on that the store confirms releases it.
    @Test func aKeptOffIsAlwaysOffAndOnlyTheOwnerKeepsOrReleasesIt() {
        var sequences: [[RemoteApprovalsEvent]] = [[]]
        var frontier: [[RemoteApprovalsEvent]] = [[]]
        for _ in 1...4 {
            frontier = frontier.flatMap { (prefix: [RemoteApprovalsEvent]) -> [[RemoteApprovalsEvent]] in
                Self.allEvents.map { (event: RemoteApprovalsEvent) -> [RemoteApprovalsEvent] in prefix + [event] }
            }
            sequences += frontier
        }
        var failures: [String] = []
        var keptSeen = 0
        for sequence in sequences {
            var state = RemoteApprovalsState()
            for event in sequence {
                let before: RemoteApprovalsState = state
                _ = state.apply(event)
                if state.offKept { keptSeen += 1 }
                let keptAndOn: Bool = state.offKept && state.phase != .off
                let keptByOther: Bool = !before.offKept && state.offKept && event != .ownerOff
                let releasedByOther: Bool = before.offKept && !state.offKept && event != .ownerOn(true)
                if keptAndOn || keptByOther || releasedByOther { failures.append("\(sequence)") }
            }
        }
        #expect(sequences.count == 11_111, "vacuity: every sequence of up to four events")
        #expect(keptSeen > 0, "vacuity: an off was kept")
        #expect(failures.isEmpty, "\(failures.prefix(3))")
    }

    // MARK: - The kill switch

    /// Off from any on phase stops listening and forgets the policy reading;
    /// a second off does nothing more.
    @Test(arguments: [RemoteApprovalsPhase.listening, .unavailable])
    func theKillSwitchStopsEverythingAndForgetsTheReading(_ phase: RemoteApprovalsPhase) {
        var state = Self.state(phase, finding: .defaultAllowlist)
        #expect(state.finding == .defaultAllowlist)
        #expect(state.apply(.toggle(false)) == [.stopListening])
        #expect(state.phase == .off)
        #expect(state.finding == nil, "a reading from the last on period is gone")
        #expect(state.apply(.toggle(false)) == [], "already off: nothing more to stop")
        #expect(state.apply(.refresh) == [], "off: no probe, no listen")
    }

    /// Off, then on again: a fresh start with its own listen and probe.
    @Test func onAgainAfterTheKillSwitchStartsAfresh() {
        var state = Self.state(.listening, finding: .noFilePolicy)
        _ = state.apply(.toggle(false))
        #expect(state.apply(.toggle(true)) == [.startListening, .probe])
        #expect(state.phase == .unavailable, "never claims a socket before it is confirmed")
        #expect(state.finding == nil)
        _ = state.apply(.listened(true))
        #expect(state.phase == .listening)
    }

    /// Quitting is final: once shut down, no event starts anything.
    @Test(arguments: [RemoteApprovalsPhase.off, .listening, .unavailable])
    func aQuitIsAHardStopThatNothingUndoes(_ phase: RemoteApprovalsPhase) {
        var state = Self.state(phase)
        _ = state.apply(.shutdown)
        #expect(state.shutDown)
        #expect(state.phase == .off)
        for event: RemoteApprovalsEvent in [.toggle(true), .refresh, .listened(true), .probed(.noFilePolicy),
                                            .toggle(false), .shutdown] {
            #expect(state.apply(event) == [], "\(event) after the quit")
            #expect(state.phase == .off)
        }
    }

    /// #213: after the quit, every event, the owner's two gestures too,
    /// changes nothing, whether or not an off was kept.
    @Test(arguments: [false, true])
    func aQuitIsFinalForTheOwnersGesturesToo(_ kept: Bool) {
        var state = Self.state(.off, kept: kept)
        _ = state.apply(.shutdown)
        let quit: RemoteApprovalsState = state
        #expect(quit.shutDown && quit.offKept == kept)
        for event in Self.allEvents {
            #expect(state.apply(event) == [], "\(event) after the quit")
            #expect(state == quit, "\(event) changed the state after the quit")
        }
    }

    /// #213: the owner's off, from either on phase, is the kill switch and
    /// is kept; a stored `true` then changes nothing, a vetoed on releases
    /// nothing, and a confirmed on starts afresh.
    @Test(arguments: [RemoteApprovalsPhase.listening, .unavailable])
    func theOwnersOffIsKeptUntilTheOwnersConfirmedOn(_ phase: RemoteApprovalsPhase) {
        var state = Self.state(phase, finding: .defaultAllowlist)
        #expect(state.apply(.ownerOff) == [.stopListening])
        #expect(state.phase == .off && state.finding == nil)
        #expect(state.offKept)
        #expect(state.apply(.toggle(true)) == [], "a stored on is not read as on")
        #expect(state.apply(.refresh) == [])
        #expect(state.apply(.ownerOn(false)) == [], "a vetoed on")
        #expect(state.offKept, "releases nothing")
        #expect(state.apply(.ownerOn(true)) == [.startListening, .probe])
        #expect(state.phase == .unavailable)
        #expect(!state.offKept)
    }

    /// A stored off is the kill switch, as ever; only the owner's off is
    /// kept, and the stored toggle read after it applies as before.
    @Test func onlyTheOwnersOffIsKept() {
        var state = Self.state(.listening)
        #expect(state.apply(.toggle(false)) == [.stopListening])
        #expect(!state.offKept)
        #expect(state.apply(.toggle(true)) == [.startListening, .probe])
    }

    /// A reading lands only while on, and every reading is kept as is.
    @Test(arguments: ChannelPolicyFinding.allCases)
    func aReadingIsKeptOnlyWhileOn(_ finding: ChannelPolicyFinding) {
        var on = Self.state(.listening)
        _ = on.apply(.probed(finding))
        #expect(on.finding == finding)
        var off = RemoteApprovalsState()
        _ = off.apply(.probed(finding))
        #expect(off.finding == nil)
    }

    // MARK: - The prompt lifetime (#303)

    static let lifetimeChoices: [Int] = [300, 600, 900, 1_800, 2_700, 3_600]
    /// Ints off the list: zero, negatives, one either side of a choice, a
    /// day, and the extremes.
    static let offTheList: [Int] = [0, -600, 299, 301, 1_200, 3_601, 86_400, Int.max, Int.min]
    /// What else a stored value can be: text, a fraction, an array, a date
    /// and a Bool.
    static let notAnInt: [StoredValue] = [.string("600"), .double(900.5), .array, .date, .bool(true)]

    /// Unset reads as 30 minutes.
    @Test func anUnsetLifetimeIsThirtyMinutes() {
        #expect(RemoteApprovalsPolicy.promptLifetimeSeconds(stored: nil) == 1_800)
    }

    /// Each choice reads as itself.
    @Test(arguments: lifetimeChoices)
    func eachChoiceReadsAsItself(_ seconds: Int) {
        #expect(RemoteApprovalsPolicy.promptLifetimeSeconds(stored: seconds) == seconds)
    }

    /// Any other Int reads as 30 minutes, never as the nearest choice.
    @Test(arguments: offTheList)
    func anIntOffTheListIsThirtyMinutes(_ seconds: Int) {
        #expect(RemoteApprovalsPolicy.promptLifetimeSeconds(stored: seconds) == 1_800)
    }

    /// Anything that is not an Int reads as 30 minutes.
    @Test(arguments: notAnInt)
    func aValueThatIsNotAnIntIsThirtyMinutes(_ stored: StoredValue) {
        #expect(RemoteApprovalsPolicy.promptLifetimeSeconds(stored: stored.value) == 1_800)
    }

    /// The list: ascending, no repeat, holding the default, from the wire's
    /// shortest window to its longest (the iPhone's ceiling).
    @Test func theChoicesLieInsideTheWiresBounds() {
        let choices: [Int] = RemoteApprovalsPolicy.promptLifetimeChoices
        #expect(choices == Self.lifetimeChoices)
        let ascending: Bool = choices == choices.sorted()
        let distinct: Bool = Set(choices).count == choices.count
        #expect(ascending && distinct, "ascending, no repeat")
        #expect(RemoteApprovalsPolicy.defaultPromptLifetimeSeconds == 1_800)
        #expect(choices.contains(RemoteApprovalsPolicy.defaultPromptLifetimeSeconds))
        #expect(choices.first == ApprovalWire.minPromptTimeToLiveSeconds)
        #expect(choices.last == ApprovalWire.maxPromptTimeToLiveSeconds)
    }

    /// Whatever is stored, the answer is on the list.
    @Test func everyAnswerIsOnTheList() {
        let choices: Set<Int> = Set(RemoteApprovalsPolicy.promptLifetimeChoices)
        var inputs: [Any?] = [nil]
        inputs += Self.lifetimeChoices.map { $0 as Any? }
        inputs += Self.offTheList.map { $0 as Any? }
        inputs += Self.notAnInt.map(\.value)
        let expected: Int = 1 + Self.lifetimeChoices.count + Self.offTheList.count + Self.notAnInt.count
        #expect(inputs.count == expected && expected == 21, "vacuity: every input of the rows above")
        // A whole real number equal to a choice, as a store holds it.
        inputs.append(StoredValue.double(600).value)
        for input in inputs {
            let read: Int = RemoteApprovalsPolicy.promptLifetimeSeconds(stored: input)
            #expect(choices.contains(read), "\(String(describing: input)) read as \(read)")
        }
    }
}
