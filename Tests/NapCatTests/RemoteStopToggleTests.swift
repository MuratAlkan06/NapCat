// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import NapCatWire
import Testing
@testable import NapCat

/// Stop remote control, kept on the Mac: a found stop is persisted first
/// (the switch off and the flag, read back), then the stopped fact is set,
/// then the kill switch runs; the toggle stays off while the stop is in
/// force, through launches, stored values and the owner's switch-on; and
/// the flag reads stopped for anything but absent or a Bool false.
struct RemoteStopGateTests {
    /// Records each step the gate takes, in order.
    final class Steps: @unchecked Sendable {
        private let lock = NSLock()
        private var steps: [String] = []
        func note(_ step: String) { lock.lock(); steps.append(step); lock.unlock() }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return steps }
    }

    /// A gate over recording fakes: its write notes itself (it cannot read
    /// the gate, which holds its own lock while it writes); its act notes
    /// the fact as it is then.
    static func recorded(readsBack: Bool) -> (RemoteStopGate, Steps, ApprovalsInbox<RemoteStopAudit>) {
        let steps = Steps()
        let audits = ApprovalsInbox<RemoteStopAudit>()
        let gate = RemoteStopGate(stopped: false, persist: {
            steps.note("persist")
            return readsBack
        }, clearFlag: { true }, audit: { audits.put($0) })
        gate.setAction { steps.note("act, stopped=\(gate.isStopped)") }
        return (gate, steps, audits)
    }

    /// Persist first, then the fact, then act — once per stop found.
    @Test func aFoundStopIsPersistedThenSetThenActedOn() {
        let (gate, steps, audits) = Self.recorded(readsBack: true)
        #expect(!gate.isStopped)
        gate.stopFound()
        #expect(steps.all == ["persist", "act, stopped=true"], "the write first; the act sees the fact set")
        #expect(gate.isStopped && audits.all == [.found])
    }

    /// A write that does not read back still sets the fact and acts, with a
    /// closed code.
    @Test func aWriteThatDoesNotReadBackStillStopsAndActs() {
        let (gate, steps, audits) = Self.recorded(readsBack: false)
        gate.stopFound()
        #expect(steps.all == ["persist", "act, stopped=true"])
        #expect(gate.isStopped && audits.all == [.persistUnconfirmed])
        #expect(RemoteStopAudit.persistUnconfirmed.rawValue == "remoteStop.persistUnconfirmed")
        #expect(RemoteStopAudit.found.rawValue == "remoteStop.found")
    }

    /// The flag's reading, failing closed: only nothing, or a Bool false, in
    /// both the app's own domain and the search list reads clear.
    @Test func theFlagReadsStoppedForAnythingButAbsentOrFalse() {
        let rows: [(String, Any?, Any?, Bool)] = [
            ("absent in both", nil, nil, false),
            ("false in both", false, false, false),
            ("absent here, false searched", nil, false, false),
            ("true here", true, true, true),
            ("true here alone", true, nil, true),
            ("true searched alone", nil, true, true),
            ("false here, true searched", false, true, true),
            ("the number 0", 0, 0, true),
            ("the number 1", 1, 1, true),
            ("a string", "NO", "NO", true),
            ("a date", Date(), nil, true),
            ("data", Data([0]), nil, true),
            ("a dictionary", ["stopped": false], nil, true),
        ]
        for (name, stored, searched, stopped) in rows {
            #expect(RemoteStopGate.reading(stored: stored, searched: searched) == stopped, "\(name)")
        }
    }

    /// Over a suite of its own (never the app's domain): the write turns both
    /// switches off and sets the flag, reads all three back, and a gate read from
    /// that store again (a relaunch) starts stopped; a domain the write
    /// does not reach does not read back.
    @Test func theWriteReadsBackAndSurvivesARelaunch() throws {
        let suite = "com.example.stopgate.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: DefaultsKey.remoteApprovalsAnswersEnabled)
        defaults.set(true, forKey: DefaultsKey.remoteApprovalsRepliesEnabled)
        #expect(RemoteStopGate.persistStop(defaults, domain: suite), "read back")
        #expect(defaults.persistentDomain(forName: suite)?[DefaultsKey.remoteApprovalsRepliesEnabled] as? Bool == false)
        #expect(RepliesController.stored(defaults, domain: suite).readsOff)
        #expect(defaults.persistentDomain(forName: suite)?[DefaultsKey.remoteApprovalsAnswersEnabled] as? Bool == false)
        #expect(defaults.persistentDomain(forName: suite)?[DefaultsKey.remoteControlStopped] as? Bool == true)
        #expect(!RemoteApprovalsController.storedToggle(defaults, domain: suite))
        #expect(RemoteStopGate.storedFlag(defaults, domain: suite), "a relaunch reads stopped")
        #expect(!RemoteStopGate.persistStop(defaults, domain: suite + ".elsewhere"), "not read back from another domain")
        #expect(DefaultsKey.remoteControlStopped == "remoteControlStopped")
    }

    /// The stop event, from every phase: the kill switch from an on phase,
    /// nothing more from off; afterwards no event turns the toggle on.
    @Test func theStopEventKillsAndKeepsTheToggleOff() {
        let events: [RemoteApprovalsEvent] = [.toggle(true), .toggle(false), .ownerOn(true), .ownerOn(false), .ownerOff,
                                              .listened(true), .listened(false), .probed(.noFilePolicy), .refresh, .remoteStop]
        for start in [RemoteApprovalsPhase.off, .listening, .unavailable] {
            var state = RemoteApprovalsState()
            if start != .off {
                _ = state.apply(.toggle(true))
                if start == .listening { _ = state.apply(.listened(true)) }
            }
            #expect(state.phase == start)
            let effects = state.apply(.remoteStop)
            #expect(effects == (start == .off ? [] : [.stopListening]), "from \(start)")
            #expect(state.phase == .off && state.stopped && state.offKept && state.finding == nil, "from \(start)")
            for event in events {
                var after = state
                let more = after.apply(event)
                #expect(!more.contains(.startListening) && !more.contains(.probe) && after.phase == .off, "\(event) after a stop, from \(start)")
                #expect(after.stopped, "\(event) clears nothing")
            }
        }
        var done = RemoteApprovalsState()
        _ = done.apply(.shutdown)
        #expect(done.apply(.remoteStop).isEmpty && !done.stopped, "after the quit, nothing")
    }
}

/// Stop remote control, through the toggle: with a stop in force the toggle
/// stays off — at launch whatever the stored switch says, at every refresh,
/// and at the owner's switch-on, which writes nothing; a stop found while it
/// is on runs the kill switch.
@MainActor
struct RemoteStopToggleTests {
    /// With the stop in force at launch (the flag read stopped), a stored
    /// switch `true` stays off, and the owner's switch-on writes nothing and
    /// turns nothing on.
    @Test func aStopInForceKeepsTheToggleOff() throws {
        let stop = RemoteStopGate(stopped: true, persist: { true }, clearFlag: { true }, audit: { _ in })
        let world = try ApprovalsWorld(stop: stop)
        world.stored = true
        world.controller.reconcile()
        #expect(world.controller.phase == .off && world.controller.stopped && world.builtHosts.isEmpty)
        world.controller.refresh()
        #expect(world.controller.phase == .off)
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .off && world.writes.isEmpty, "the switch-on writes nothing and turns nothing on")
        #expect(!world.latch.isLatchedOn && world.builtHosts.isEmpty)
        world.controller.setEnabled(false)
        #expect(world.writes == [false] && world.controller.stopped, "off is still the owner's off; the stop stays")
    }

    /// A stop found while the toggle listens: the gate's act runs the kill
    /// switch on the main actor; the latch reads off, the host stops, and
    /// nothing turns it back on.
    @Test func aStopFoundWhileOnRunsTheKillSwitch() throws {
        let stop = RemoteStopGate(stopped: false, persist: { true }, clearFlag: { true }, audit: { _ in })
        let world = try ApprovalsWorld(stop: stop)
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .listening && world.latch.isLatchedOn)
        stop.stopFound()
        world.controller.remoteStopFound()
        #expect(world.controller.phase == .off && !world.latch.isLatchedOn && world.controller.stopped)
        #expect(world.audits.all.contains("seam.stopped"))
        world.controller.reconcile()
        world.controller.setEnabled(true)
        #expect(world.controller.phase == .off && world.writes == [true], "only the first switch-on wrote")
    }

    /// From the moment a stop is judged on the seam's queue, with the main
    /// actor held (this test holds it, waiting, until it suspends at its
    /// end): nothing of that round
    /// or a later one is applied, and a new forward is neither read for nor
    /// submitted; the toggle still listens. Once the main actor is free, the
    /// gate's act runs the kill switch.
    @Test func aStopFoundClosesTheSeamsQueueBeforeTheMainActorRuns() async throws {
        let stop = RemoteStopGate(stopped: false, persist: { true }, clearFlag: { true }, audit: { _ in })
        let armed = try ArmedApprovals(pollSeconds: ApprovalDecisionReadTests.period, stop: stop)
        let controller = try #require(armed.world.controller)
        stop.setAction { [weak controller] in Task { @MainActor in controller?.remoteStopFound() } }
        try armed.pair()
        let (id, prompt) = try armed.forward()
        let decision = try ApprovalRecordRoutingTests.phoneDecision(for: prompt)
        let fetch = try #require(armed.nextFetch())
        DecisionFetchScript([.record(0, decision), .batchSucceeded], stop: .stopped).run(on: fetch)
        armed.settled()
        #expect(stop.isStopped, "set on the seam's queue")
        #expect(controller.phase == .listening && armed.world.latch.isLatchedOn, "the main actor has not run yet")
        #expect(armed.phase(id) == .forwarded, "nothing of the round applied")
        let later = try #require(armed.nextFetch(), "the poll still asks")
        ArmedApprovals.answer(later, [decision])
        armed.settled()
        #expect(armed.phase(id) == .forwarded, "nothing of a later round applied")
        let reads: Int = armed.database.stopReads.count
        let saves: Int = armed.database.saves.count
        armed.world.prompt("bcdef")
        let kept = try #require(armed.world.nextPrompt(endingIn: "forwardFailed"), "a new forward stays on the Mac")
        armed.settled()
        #expect(kept != id && armed.database.stopReads.count == reads && armed.database.saves.count == saves)
        let deadline = Date().addingTimeInterval(ApprovalsInbox<Void>.arrivalSeconds)
        while controller.phase != .off, Date() < deadline { try? await Task.sleep(nanoseconds: 10_000_000) }
        #expect(controller.phase == .off && controller.stopped && !armed.world.latch.isLatchedOn, "the kill switch, once free")
    }

    /// The fact set on another queue is in force at the toggle's next event,
    /// before its act has run: a refresh with a stored `true` keeps it off.
    @Test func theFactIsReadBeforeEveryEvent() throws {
        let stop = RemoteStopGate(stopped: false, persist: { true }, clearFlag: { true }, audit: { _ in })
        let world = try ApprovalsWorld(stop: stop)
        stop.stopFound()
        world.stored = true
        world.controller.refresh()
        #expect(world.controller.phase == .off && world.controller.stopped && world.builtHosts.isEmpty)
    }
}
