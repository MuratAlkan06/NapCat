// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat
@testable import NapCatWire

/// The intake's places under long prompt lifetimes (#333). A prompt NapCat
/// keeps on the Mac (the gate keeps it, or forwarding is not armed) holds
/// its place for a minute after it opens, whatever the lifetime; a prompt
/// it sends holds its place until its window ends, finished or not. Every
/// prompt past a limit stays on the Mac, and a decision for a kept prompt
/// answers nothing. The clock starts at 1_000; each prompt opens with a
/// 10-minute window unless another is named.
struct ApprovalCapacityTests {
    /// Why a prompt stays on the Mac.
    enum Kept: String, CaseIterable, Sendable {
        case byTheGate, notArmed

        /// Kept by the gate: armed, a command the gate keeps. Not armed: a
        /// listed command, which the gate would forward.
        var armed: Bool { self == .byTheGate }
        var preview: String {
            switch self {
            case .byTheGate: return #"{"command":"sudo pmset -a disablesleep 1"}"#
            case .notArmed: return #"{"command":"git status"}"#
            }
        }

        /// Whether `phase` is this kind of keeping.
        func holds(_ phase: ApprovalPhase?) -> Bool {
            switch (self, phase) {
            case (.byTheGate, .suppressed(.gate(_))?), (.notArmed, .suppressed(.notArmed)?): return true
            default: return false
            }
        }
    }

    /// How a prompt NapCat sent was left.
    enum Sent: String, CaseIterable, Sendable {
        case savePending, accepted, saveFailed, answeredFromThePhone, answeredAtTheMac, killSwitch, sessionEnded

        var phase: ApprovalPhase {
            switch self {
            case .savePending: return .saving
            case .accepted: return .forwarded
            case .saveFailed: return .forwardFailed
            case .answeredFromThePhone: return .resolved(.remote(.allow))
            case .answeredAtTheMac: return .resolved(.local)
            case .killSwitch: return .retracted(.killSwitch)
            case .sessionEnded: return .retracted(.sessionEnded)
            }
        }
    }

    static func harness(armed: Bool = true, lifetime: Int = 600) -> IntakeHarness {
        let harness = IntakeHarness()
        harness.armed = armed
        harness.lifetime = lifetime
        return harness
    }

    static func receive(_ harness: IntakeHarness, _ kept: Kept, _ request: String, from connection: Int = 1) {
        harness.receive(request, preview: kept.preview, from: connection)
    }

    // MARK: - A kept prompt's place

    /// A server's 64 kept prompts take its 64 places for a minute: one more
    /// in the minute's last second stays on the Mac; one at the minute's
    /// end opens, the 64 forgotten.
    @Test(arguments: Kept.allCases)
    func aKeptPromptHoldsItsPlaceForAMinute(_ kept: Kept) {
        let harness: IntakeHarness = Self.harness(armed: kept.armed)
        let cap: Int = ApprovalIntake.maxPromptsPerConnection
        let requests: [String] = IntakeHarness.requestIDs(cap + 2)
        for request in requests.prefix(cap) { Self.receive(harness, kept, request) }
        let held: [ApprovalIntake.Entry] = Array(harness.intake.prompts.values)
        #expect(held.count == cap, "vacuity: the server's places are taken")
        #expect(held.allSatisfy { kept.holds($0.lifecycle.phase) }, "vacuity: each is kept as the case says")

        harness.now = 1_059
        Self.receive(harness, kept, requests[cap])
        #expect(harness.codes.last == "seam.connectionPromptLimit")
        #expect(harness.intake.prompts.count == cap)

        harness.now = 1_060
        Self.receive(harness, kept, requests[cap + 1])
        let opened: [ApprovalIntake.Entry] = Array(harness.intake.prompts.values)
        #expect(opened.count == 1, "the 64 are forgotten and the new prompt opens")
        #expect(opened.first?.request == ChannelRequestID(requests[cap + 1]))
        #expect(kept.holds(opened.first?.lifecycle.phase))
    }

    /// Under the longest lifetime, an hour, a kept prompt still holds its
    /// place for a minute, and a sent one until its window ends.
    @Test func underAnHourLongLifetimeAKeptPromptHoldsItsPlaceForAMinute() throws {
        let harness: IntakeHarness = Self.harness(lifetime: 3_600)
        let cap: Int = ApprovalIntake.maxPromptsPerConnection
        let requests: [String] = IntakeHarness.requestIDs(cap + 2)
        for request in requests.prefix(cap) { Self.receive(harness, .byTheGate, request) }
        let sent: PromptID = try #require(harness.forward(requests[cap], from: 2))
        let end: Int? = harness.intake.prompts[sent]?.lifecycle.expiresAt
        #expect(end == 4_600, "vacuity: the sent prompt's window is an hour")
        #expect(harness.intake.prompts.count == cap + 1, "vacuity: the first server's places are taken")

        harness.now = 1_060
        Self.receive(harness, .byTheGate, requests[cap + 1])
        #expect(harness.intake.prompts.count == 2, "the kept prompts are forgotten; the new one opens beside the sent one")
        #expect(harness.codes.last != "seam.connectionPromptLimit")

        harness.now = 4_599
        harness.intake.tick()
        #expect(harness.intake.prompts[sent] != nil, "the sent prompt holds its place until its window ends")
        harness.now = 4_600
        harness.intake.tick()
        #expect(harness.intake.prompts[sent] == nil)
        #expect(harness.intake.prompts.isEmpty)
    }

    /// Four servers' kept prompts take every place for a minute: a fifth
    /// server's prompt stays on the Mac, and at the minute's end it opens.
    @Test func keptPromptsHoldEveryPlaceForAMinute() {
        let harness: IntakeHarness = Self.harness(armed: false)
        let cap: Int = ApprovalIntake.maxPromptsPerConnection
        let requests: [String] = IntakeHarness.requestIDs(cap + 2)
        for server in 1...4 {
            for request in requests.prefix(cap) { Self.receive(harness, .notArmed, request, from: server) }
        }
        #expect(harness.intake.prompts.count == ApprovalIntake.maxPrompts, "vacuity: every place is taken")
        #expect(!harness.codes.contains("seam.connectionPromptLimit"), "vacuity: no server met its own limit")

        Self.receive(harness, .notArmed, requests[cap], from: 5)
        #expect(harness.codes.last == "seam.capacityReached")
        #expect(harness.intake.prompts.count == ApprovalIntake.maxPrompts)

        harness.now = 1_060
        Self.receive(harness, .notArmed, requests[cap + 1], from: 5)
        let opened: [ApprovalIntake.Entry] = Array(harness.intake.prompts.values)
        #expect(opened.count == 1, "the kept prompts are forgotten and the fifth server's prompt opens")
        #expect(opened.first?.connection == 5)
    }

    // MARK: - A sent prompt's place

    /// A prompt NapCat sends holds its place until its window ends, finished
    /// or not: its save pending, accepted or failed, answered from the phone
    /// or at the Mac, or withdrawn by the kill switch or the session's end.
    @Test(arguments: Sent.allCases)
    func aSentPromptHoldsItsPlaceUntilItsWindowEnds(_ state: Sent) throws {
        let harness: IntakeHarness = Self.harness()
        harness.receive("abcde")
        let id: PromptID = try #require(harness.sink.saved.first?.id)
        switch state {
        case .savePending: break
        case .saveFailed: harness.intake.apply(.saveFailed, to: id)
        case .accepted, .answeredFromThePhone, .answeredAtTheMac, .killSwitch, .sessionEnded:
            harness.intake.apply(.saveAccepted, to: id)
        }
        switch state {
        case .answeredFromThePhone: harness.intake.decide(IntakeHarness.decision(id))
        case .answeredAtTheMac: harness.intake.apply(.answeredLocally, to: id)
        case .killSwitch: harness.intake.killSwitch()
        case .sessionEnded: harness.intake.connectionClosed(1)
        case .savePending, .accepted, .saveFailed: break
        }
        #expect(harness.intake.prompts[id]?.lifecycle.phase == state.phase, "vacuity: the prompt was left as the case says")
        for moment in [1_060, 1_599] {
            harness.now = moment
            harness.intake.tick()
            #expect(harness.intake.prompts[id] != nil, "held after a tick at \(moment)")
        }
        harness.now = 1_600
        harness.intake.tick()
        #expect(harness.intake.prompts[id] == nil, "its window has ended")
    }

    /// A server's 64 accepted prompts hold its places past the minute: one
    /// more stays on the Mac.
    @Test func sentPromptsHoldTheirServersPlacesPastAMinute() throws {
        let harness: IntakeHarness = Self.harness()
        let cap: Int = ApprovalIntake.maxPromptsPerConnection
        let requests: [String] = IntakeHarness.requestIDs(cap + 1)
        for request in requests.prefix(cap) { _ = try #require(harness.forward(request)) }
        let held: [ApprovalIntake.Entry] = Array(harness.intake.prompts.values)
        let accepted: Bool = held.allSatisfy { $0.lifecycle.phase == .forwarded }
        #expect(held.count == cap, "vacuity: the server's places are taken")
        #expect(accepted, "vacuity: every place holds an accepted prompt")

        harness.now = 1_060
        harness.receive(requests[cap])
        #expect(harness.codes.last == "seam.connectionPromptLimit")
        #expect(harness.intake.prompts.count == cap)
    }

    // MARK: - What reads a kept prompt

    /// A waiting alert reads a kept prompt as before: new to a read within
    /// 10 seconds, counted for 30, and held until its minute ends.
    @Test func aWaitingAlertReadsAKeptPromptAsBefore() {
        let harness: IntakeHarness = Self.harness(armed: false)
        harness.receive("abcde")
        let id: PromptID = IntakeHarness.id(1)
        #expect(Kept.notArmed.holds(harness.intake.prompts[id]?.lifecycle.phase), "vacuity: the prompt is kept")
        let within: Int = ApprovalIntake.waitingContextSeconds

        harness.now = 1_010
        let first: WaitingPromptRead = harness.intake.waitingPromptRead(after: nil, within: within)
        #expect(first.newPrompts == 1)
        #expect(first.recent == [.bash])

        harness.now = 1_030
        harness.intake.tick()
        let second: WaitingPromptRead = harness.intake.waitingPromptRead(after: first.mark, within: within)
        #expect(second.recent == [.bash])
        #expect(second.newPrompts == 0)

        harness.now = 1_031
        harness.intake.tick()
        let third: WaitingPromptRead = harness.intake.waitingPromptRead(after: second.mark, within: within)
        #expect(third.recent.isEmpty)
        #expect(harness.intake.prompts[id] != nil, "still held")

        harness.now = 1_059
        harness.intake.tick()
        #expect(harness.intake.prompts[id] != nil)
        harness.now = 1_060
        harness.intake.tick()
        #expect(harness.intake.prompts[id] == nil, "its minute has ended")
    }

    /// A decision for a kept prompt answers nothing: while the prompt holds
    /// its place its lifecycle ignores it, and after, it is unknown.
    @Test func aDecisionForAKeptPromptAnswersNothing() {
        let harness: IntakeHarness = Self.harness(armed: false)
        harness.receive("abcde")
        let id: PromptID = IntakeHarness.id(1)

        harness.now = 1_059
        harness.intake.decide(IntakeHarness.decision(id))
        #expect(harness.frames.isEmpty)
        #expect(harness.codes.last == "prompt=\(id.hex) ignored.notForwarded")

        harness.now = 1_060
        harness.intake.tick()
        harness.intake.decide(IntakeHarness.decision(id))
        #expect(harness.frames.isEmpty)
        #expect(harness.codes.last == "seam.unknownPrompt")
    }

    /// The same request from the same server, while its kept prompt is held,
    /// is refused as a repeat: nothing new opens.
    @Test func aRepeatedRequestForAKeptPromptIsRefused() {
        let harness: IntakeHarness = Self.harness(armed: false)
        harness.receive("abcde")
        harness.now = 1_059
        harness.receive("abcde")
        #expect(harness.codes.last == "seam.duplicateRequest")
        #expect(harness.intake.prompts.count == 1)
        #expect(harness.lifetimeReads == 1, "the repeat opened nothing")
    }

    // MARK: - The limits together

    /// The limits by value, and how they hold together: one server never
    /// takes every place; the Mac remembers as many prompts as it holds, and
    /// one fetch covers them all; one link carries at least as many requests
    /// as the intake holds; a kept prompt holds its place longer than a
    /// waiting alert's read looks back, and shorter than any window. Each
    /// declaration's line, as written, once in its own file.
    @Test func theLimitsHoldTogether() throws {
        let perServer: Int = ApprovalIntake.maxPromptsPerConnection
        let total: Int = ApprovalIntake.maxPrompts
        let hold: Int = ApprovalIntake.keptPromptHoldSeconds
        let link: Int = ApprovalChannel.maxOpenRequests
        let fetch: Int = ApprovalRecordGuard.decisionFetchLimit
        #expect(perServer == 64)
        #expect(total == 256)
        #expect(hold == 60)
        #expect(link == 1_024)
        #expect(perServer < total, "one server never takes every place")
        #expect(RememberedPromptList.capacity == total, "the Mac remembers as many prompts as the intake holds")
        #expect(total <= fetch, "one fetch covers every prompt the intake holds")
        #expect(fetch <= 400, "within CloudKit's per-operation guideline")
        #expect(link >= total, "one link carries at least as many requests as the intake holds")
        #expect(hold > ApprovalIntake.waitingContextSeconds, "longer than a waiting alert's read looks back")
        #expect(ApprovalIntake.waitingContextSeconds >= ApprovalIntake.newPromptSeconds)
        #expect(hold < ApprovalWire.minPromptTimeToLiveSeconds, "shorter than any window")

        let sources: ApprovalChannelStructureTests.Sources = try ApprovalRecordPathStructureTests.uncutPathSources()
        let intake: String = ApprovalChannelStructureTests.text(ApprovalChannelStructureTests.intakeFile, in: sources)
        let wire: String = ApprovalChannelStructureTests.text(ApprovalChannelStructureTests.wirePath, in: sources)
        let declarations: [(line: String, text: String)] = [
            ("    static let keptPromptHoldSeconds = 60\n", intake), ("    static let maxPromptsPerConnection = 64\n", intake),
            ("    static let maxPrompts = 256\n", intake), ("    public static let maxOpenRequests = 1_024\n", wire),
        ]
        #expect(!intake.isEmpty && !wire.isEmpty, "vacuity: both files are read, by path")
        for declaration in declarations {
            let found: Int = ApprovalChannelStructureTests.count(declaration.line, in: declaration.text)
            #expect(found == 1, "the line '\(declaration.line.dropLast())' once")
        }
    }
}
