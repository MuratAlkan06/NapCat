// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat

/// The lid lock's pure rules (#309): the decision at a close, the close
/// edge, when to watch, the stored switch, the display rule's core, what a
/// lock outcome does to the failure line, and the message constants; and
/// (#320) which display callbacks count, the settle time and the triggers.
/// No IOKit, no display list, no display callback, no lock.
struct LidLockPolicyTests {
    static let met = LidLockInputs(enabled: true, lockAvailable: true, stayAwake: true, otherDisplayOnline: false,
                                   screenLocked: false, lockInFlight: false)

    static func inputs(_ change: (inout LidLockInputs) -> Void) -> LidLockInputs {
        var inputs = met
        change(&inputs)
        return inputs
    }

    // MARK: - The decision at a close

    struct DecisionRow: CustomTestStringConvertible, Sendable {
        let name: String
        let inputs: LidLockInputs
        let decision: LidLockDecision
        var testDescription: String { name }
    }

    /// One row per condition, in the decision's order, plus the two
    /// unreadable inputs that still lock.
    static let decisionRows: [DecisionRow] = [
        DecisionRow(name: "everything met locks", inputs: met, decision: .lock),
        DecisionRow(name: "the switch off", inputs: inputs { $0.enabled = false }, decision: .skip(.settingOff)),
        DecisionRow(name: "the lock unavailable", inputs: inputs { $0.lockAvailable = false }, decision: .skip(.unavailable)),
        DecisionRow(name: "Stay Awake off", inputs: inputs { $0.stayAwake = false }, decision: .skip(.stayAwakeOff)),
        DecisionRow(name: "Stay Awake unknown", inputs: inputs { $0.stayAwake = nil }, decision: .skip(.stayAwakeUnknown)),
        DecisionRow(name: "another display online", inputs: inputs { $0.otherDisplayOnline = true },
                    decision: .skip(.otherDisplay)),
        DecisionRow(name: "the display list unreadable locks", inputs: inputs { $0.otherDisplayOnline = nil },
                    decision: .lock),
        DecisionRow(name: "already locked", inputs: inputs { $0.screenLocked = true }, decision: .skip(.alreadyLocked)),
        DecisionRow(name: "the lock state unreadable locks", inputs: inputs { $0.screenLocked = nil }, decision: .lock),
        DecisionRow(name: "a lock in flight", inputs: inputs { $0.lockInFlight = true }, decision: .skip(.lockInFlight)),
    ]

    @Test(arguments: decisionRows)
    func theDecisionAtAClose(row: DecisionRow) {
        #expect(LidLockPolicy.decision(for:row.inputs) == row.decision)
    }

    /// With another display connected the Mac is never locked, whatever the
    /// other inputs say.
    @Test func anotherDisplayNeverLocks() {
        for screenLocked: Bool? in [nil, false, true] {
            for inFlight in [false, true] {
                let decision = LidLockPolicy.decision(for:Self.inputs {
                    $0.otherDisplayOnline = true
                    $0.screenLocked = screenLocked
                    $0.lockInFlight = inFlight
                })
                #expect(decision == .skip(.otherDisplay))
            }
        }
    }

    /// Precedence, over every combination of the six inputs: the reason
    /// reported is the first failing condition in the decision's order (an
    /// independent oracle), and only a combination with none failing locks.
    @Test func theFirstFailingConditionWins() {
        var combinations = 0
        var locks = 0
        for enabled in [false, true] {
            for available in [false, true] {
                for stayAwake: Bool? in [nil, false, true] {
                    for display: Bool? in [nil, false, true] {
                        for locked: Bool? in [nil, false, true] {
                            for inFlight in [false, true] {
                                let inputs = LidLockInputs(enabled: enabled, lockAvailable: available, stayAwake: stayAwake,
                                                           otherDisplayOnline: display, screenLocked: locked,
                                                           lockInFlight: inFlight)
                                let ordered: [(failing: Bool, reason: LidLockSkipReason)] = [
                                    (!enabled, .settingOff), (!available, .unavailable), (stayAwake == false, .stayAwakeOff),
                                    (stayAwake == nil, .stayAwakeUnknown), (display == true, .otherDisplay),
                                    (locked == true, .alreadyLocked), (inFlight, .lockInFlight),
                                ]
                                let expected: LidLockDecision = ordered.first { $0.failing }.map { .skip($0.reason) } ?? .lock
                                #expect(LidLockPolicy.decision(for:inputs) == expected, "\(inputs)")
                                combinations += 1
                                if expected == .lock { locks += 1 }
                            }
                        }
                    }
                }
            }
        }
        #expect(combinations == 216, "vacuity: every combination")
        #expect(locks == 4, "vacuity: only the met inputs and the two unreadable readings lock")
    }

    /// Two failing inputs at a time: the earlier one in the order is named.
    @Test func precedenceBetweenPairs() {
        let both = Self.inputs { $0.enabled = false; $0.lockAvailable = false }
        #expect(LidLockPolicy.decision(for:both) == .skip(.settingOff))
        let unavailableAndOff = Self.inputs { $0.lockAvailable = false; $0.stayAwake = false }
        #expect(LidLockPolicy.decision(for:unavailableAndOff) == .skip(.unavailable))
        let offAndDisplay = Self.inputs { $0.stayAwake = false; $0.otherDisplayOnline = true }
        #expect(LidLockPolicy.decision(for:offAndDisplay) == .skip(.stayAwakeOff))
        let displayAndLocked = Self.inputs { $0.otherDisplayOnline = true; $0.screenLocked = true }
        #expect(LidLockPolicy.decision(for:displayAndLocked) == .skip(.otherDisplay))
        let lockedAndInFlight = Self.inputs { $0.screenLocked = true; $0.lockInFlight = true }
        #expect(LidLockPolicy.decision(for:lockedAndInFlight) == .skip(.alreadyLocked))
    }

    // MARK: - The close edge

    /// Only open to closed is a close: not a reopen, not closed to closed
    /// (the same message is sent when only power changes), not the first
    /// reading (a lid already closed), and never a nil reading.
    @Test func onlyOpenToClosedIsAClose() {
        let readings: [LidState?] = [nil, .open, .closed]
        var edges = 0
        for previous in readings {
            for next in readings {
                let edge = LidLockPolicy.isCloseEdge(from: previous, to: next)
                #expect(edge == (previous == .open && next == .closed), "\(String(describing: previous)) → \(String(describing: next))")
                if edge { edges += 1 }
            }
        }
        #expect(edges == 1)
        #expect(!LidLockPolicy.isCloseEdge(from: .closed, to: .open))
        #expect(!LidLockPolicy.isCloseEdge(from: .closed, to: .closed))
        #expect(!LidLockPolicy.isCloseEdge(from: nil, to: .closed))
        #expect(!LidLockPolicy.isCloseEdge(from: .open, to: nil))
        #expect(!LidLockPolicy.isCloseEdge(from: .closed, to: nil))
    }

    // MARK: - When to watch

    /// Every combination of the four inputs: watch only with the switch on,
    /// the lock available, a lid and Stay Awake observed on.
    @Test func watchingNeedsEveryInput() {
        var watched = 0
        var combinations = 0
        for enabled in [false, true] {
            for available in [false, true] {
                for hasLid in [false, true] {
                    for stayAwake: Bool? in [nil, false, true] {
                        let observe = LidLockPolicy.shouldObserve(enabled: enabled, lockAvailable: available,
                                                                  hasLid: hasLid, stayAwake: stayAwake)
                        let expected: Bool = enabled && available && hasLid && stayAwake == true
                        #expect(observe == expected)
                        combinations += 1
                        if observe { watched += 1 }
                    }
                }
            }
        }
        #expect(combinations == 24)
        #expect(watched == 1)
    }

    // MARK: - The stored switch

    /// Unset reads ON; anything that is not a Bool reads ON (it fails toward
    /// locking); a stored false or 0 reads OFF.
    @Test func theStoredSwitch() {
        #expect(LidLockPolicy.enabled(stored: nil))
        #expect(LidLockPolicy.enabled(stored: true))
        #expect(!LidLockPolicy.enabled(stored: false))
        #expect(!LidLockPolicy.enabled(stored: NSNumber(value: 0)))
        #expect(LidLockPolicy.enabled(stored: NSNumber(value: 1)))
        #expect(LidLockPolicy.enabled(stored: "NO"))
        #expect(LidLockPolicy.enabled(stored: "false"))
        #expect(LidLockPolicy.enabled(stored: Data([0])))
        #expect(LidLockPolicy.enabled(stored: [false]))
    }

    @Test func theDebugPredicate() {
        #expect(!LidLockPolicy.lidLockMayBeConstructed(debugBattery: true))
        #expect(LidLockPolicy.lidLockMayBeConstructed(debugBattery: false))
    }

    // MARK: - Another display

    /// The display rule's core: a display that is not the built-in panel
    /// counts; the panel alone, or nothing, does not.
    @Test func anotherDisplayIsAnyDisplayButThePanel() {
        #expect(!IOKitLidStateSource.containsOtherDisplay(builtinFlags: []))
        #expect(!IOKitLidStateSource.containsOtherDisplay(builtinFlags: [true]))
        #expect(IOKitLidStateSource.containsOtherDisplay(builtinFlags: [true, false]))
        #expect(IOKitLidStateSource.containsOtherDisplay(builtinFlags: [false]))
        #expect(IOKitLidStateSource.containsOtherDisplay(builtinFlags: [false, true, false]))
    }

    // MARK: - The clamshell property

    /// true is closed, false is open; absent or not a Bool is unreadable.
    @Test func theClamshellPropertyReadsAsTheLid() {
        #expect(IOKitLidStateSource.lidState(fromClamshellProperty: true) == .closed)
        #expect(IOKitLidStateSource.lidState(fromClamshellProperty: false) == .open)
        #expect(IOKitLidStateSource.lidState(fromClamshellProperty: kCFBooleanTrue) == .closed)
        #expect(IOKitLidStateSource.lidState(fromClamshellProperty: kCFBooleanFalse) == .open)
        #expect(IOKitLidStateSource.lidState(fromClamshellProperty: nil) == nil)
        #expect(IOKitLidStateSource.lidState(fromClamshellProperty: "Yes") == nil)
        #expect(IOKitLidStateSource.lidState(fromClamshellProperty: Data([1])) == nil)
        #expect(IOKitLidStateSource.clamshellStateKey == "AppleClamshellState")
    }

    // MARK: - What a lock outcome does to the failure line

    /// All eight cells: a confirmed lock clears it from either origin; an
    /// unconfirmed or unavailable lock sets it from a lid close and leaves
    /// it as it is from the lock icon (which keeps its own alert).
    @Test func theFailureEffectTable() {
        let cells: [(ScreenLockController.Outcome, LockOrigin, LidLockFailureEffect)] = [
            (.success, .button, .clear),
            (.success, .lidClose, .clear),
            (.lockedButDisplaySleepFailed("x"), .button, .clear),
            (.lockedButDisplaySleepFailed("x"), .lidClose, .clear),
            (.lockNotVerified("x"), .button, .keep),
            (.lockNotVerified("x"), .lidClose, .set),
            (.unavailable, .button, .keep),
            (.unavailable, .lidClose, .set),
        ]
        for (outcome, origin, effect) in cells {
            #expect(LidLockPolicy.failureEffect(outcome, origin: origin) == effect, "\(outcome) from \(origin)")
        }
        #expect(cells.count == 8)
    }

    // MARK: - Constants

    /// The clamshell message is `iokit_family_msg(sub_iokit_powermanagement,
    /// 0x100)`, built by the family helper; the helper agrees with the sleep
    /// source's common-message helper on the common subsystem; and only that
    /// one message is read as a clamshell change.
    @Test func theClamshellMessageNumber() {
        #expect(IOKitLidStateSource.clamshellStateChangeMessage == 0xE003_4100)
        #expect(IOKitLidStateSource.iokitFamilyMessage(subsystem: 13, 0x100) == 0xE003_4100)
        #expect(IOKitLidStateSource.powerManagementSubsystem == 13)
        for message: UInt32 in [0x270, 0x280, 0x300, 0x320] {
            #expect(IOKitLidStateSource.iokitFamilyMessage(subsystem: 0, message)
                    == IOKitSystemSleepSource.iokitCommonMessage(message))
        }
        #expect(IOKitLidStateSource.isClamshellStateChange(0xE003_4100))
        for other: UInt32 in [0xE000_0280, 0xE003_4200, 0xE000_0100, 0x0000_0100, 0xE003_4101] {
            #expect(!IOKitLidStateSource.isClamshellStateChange(other))
        }
    }

    /// The skip reasons' raw values are the log codes, byte for byte.
    @Test func theSkipReasonsAreTheLogCodes() {
        #expect(LidLockSkipReason.allCases.map(\.rawValue) == [
            "settingOff", "unavailable", "stayAwakeOff", "stayAwakeUnknown", "otherDisplay", "alreadyLocked", "lockInFlight",
        ])
    }

    // MARK: - Display changes (#320)

    /// Only the call made after a reconfiguration counts: any flags that
    /// carry the begin flag are the call made before it.
    @Test func onlyTheCallAfterAReconfigurationCounts() {
        let before: [CGDisplayChangeSummaryFlags] = [.beginConfigurationFlag, [.beginConfigurationFlag, .removeFlag]]
        for flags in before {
            #expect(!IOKitLidStateSource.isAfterReconfiguration(flags), "flags \(flags.rawValue)")
        }
        let after: [CGDisplayChangeSummaryFlags] = [.removeFlag, .addFlag, .disabledFlag, .mirrorFlag,
                                                    [.setMainFlag, .movedFlag], []]
        for flags in after {
            #expect(IOKitLidStateSource.isAfterReconfiguration(flags), "flags \(flags.rawValue)")
        }
        #expect(CGDisplayChangeSummaryFlags.beginConfigurationFlag.rawValue == 1)
    }

    /// The settle time and the two triggers.
    @Test func theSettleTimeAndTheTriggers() {
        #expect(LidLockPolicy.displaySettleSeconds == 3)
        #expect(LidLockTrigger.allCases == [.lidClose, .lastDisplayGone])
    }
}
