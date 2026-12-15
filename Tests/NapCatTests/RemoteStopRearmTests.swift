// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import NapCatWire
import Testing
@testable import NapCat

/// Stop remote control, back on at the Mac alone: with a stop in force, the
/// owner's switch-on deletes the stop record once, reads it again from that
/// deletion's result, and only on absent clears the flag (read back), then
/// the fact, then turns the toggle on. Any other outcome keeps it off, the
/// flag and the fact kept, with one closed code and the failed line; the
/// owner's off, Unpair's kill switch, a stop found and the quit win over a
/// re-arm that is out. Nothing else deletes the stop record. Over the real
/// toggle, the real gate and the real writer; only CloudKit is played, and
/// the flag is the test's own.
@MainActor
struct RemoteStopRearmTests {
    /// The test's flag: each clearing, whether it reads back clear, and the
    /// gate's lines.
    final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var cleared = 0
        private var lines: [RemoteStopAudit] = []
        var readsBackClear = true

        func clear() -> Bool { lock.lock(); defer { lock.unlock() }; cleared += 1; return readsBackClear }
        func note(_ line: RemoteStopAudit) { lock.lock(); lines.append(line); lock.unlock() }
        var clears: Int { lock.lock(); defer { lock.unlock() }; return cleared }
        var audits: [RemoteStopAudit] { lock.lock(); defer { lock.unlock() }; return lines }
    }

    /// A world whose stop is in force (or not), its stop reads held.
    static func world(stopped: Bool = true) throws -> (ApprovalsWorld, RemoteStopGate, Flag) {
        let flag = Flag()
        let gate = RemoteStopGate(stopped: stopped, persist: { true }, clearFlag: { flag.clear() }, audit: { flag.note($0) })
        let world = try ApprovalsWorld(stop: gate)
        world.database.answerStopReads(.held)
        world.controller.reconcile()
        return (world, gate, flag)
    }

    /// Suspends, so the main actor runs the re-arm's steps, until `done`
    /// holds (or the arrival bound).
    static func spin(until done: () -> Bool) async {
        let deadline = Date().addingTimeInterval(ApprovalsInbox<Void>.arrivalSeconds)
        while !done(), Date() < deadline { try? await Task.sleep(nanoseconds: 10_000_000) }
    }

    /// Suspends a little, for a step that must NOT happen.
    static func settle() async { try? await Task.sleep(nanoseconds: 200_000_000) }

    /// Every deletion of the stop record the world's database was handed.
    static func stopDeletions(_ world: ApprovalsWorld) -> [CKModifyRecordsOperation] {
        world.database.submitted.filter { $0.recordIDsToDelete == [CloudKitReplyRecords.stopRecordID] }
    }

    static let deleted: [ModifyOperationScript.Step] = [.deleted(0), .batchSucceeded]

    /// CloudKit answers the world's `index`th stop deletion.
    static func answerDeletion(_ world: ApprovalsWorld, _ index: Int = 0, _ steps: [ModifyOperationScript.Step] = deleted) {
        ModifyOperationScript(steps).run(on: stopDeletions(world)[index])
    }

    /// CloudKit answers the world's `index`th stop read.
    static func answerRead(_ world: ApprovalsWorld, _ index: Int = 0, _ stop: DecisionFetchScript.StopAnswer,
                           batch: DecisionFetchScript.Step = .batchSucceeded) {
        DecisionFetchScript([batch], stop: stop).run(on: world.database.stopReads[index])
    }

    /// The order, in full: the deletion, then — only from its result — the
    /// read, then — only on absent — the flag cleared and read back, the
    /// fact cleared, and the switch written on and the toggle turned on.
    /// Nothing is written on before the read answered.
    @Test func theOwnersSwitchOnRearmsInOrder() async throws {
        let (world, gate, flag) = try Self.world()
        world.controller.setEnabled(true)
        #expect(world.controller.rearming && world.controller.phase == .off)
        #expect(Self.stopDeletions(world).count == 1 && world.database.stopReads.isEmpty, "the deletion, and no read before its result")
        #expect(world.writes.isEmpty && flag.clears == 0 && gate.isStopped)
        Self.answerDeletion(world)
        await Self.spin { world.database.stopReads.count == 1 }
        #expect(world.database.stopReads.count == 1, "the read, from the deletion's result")
        #expect(world.writes.isEmpty && flag.clears == 0 && gate.isStopped, "nothing cleared or written before the read answered")
        Self.answerRead(world, 0, .absent)
        await Self.spin { world.controller.phase != .off }
        #expect(flag.clears == 1 && !gate.isStopped && !world.controller.stopped && !world.controller.rearming)
        #expect(world.writes == [true] && world.controller.phase != .off, "turned on as the owner's on would")
        #expect(flag.audits == [.rearmed])
        #expect(Self.stopDeletions(world).count == 1 && world.database.stopReads.count == 1, "one of each")
    }

    /// A record already gone counts as deleted.
    @Test func aRecordAlreadyGoneCountsAsDeleted() async throws {
        let (world, gate, _) = try Self.world()
        world.controller.setEnabled(true)
        Self.answerDeletion(world, 0, [.deleteFailed(0, ModifyOperationScript.ck(.unknownItem)), .batchSucceeded])
        await Self.spin { world.database.stopReads.count == 1 }
        Self.answerRead(world, 0, .absent)
        await Self.spin { !gate.isStopped }
        #expect(!gate.isStopped && world.writes == [true])
    }

    /// A deletion not confirmed (its own error, every CloudKit code but
    /// `unknownItem`; no result of its own) ends the re-arm: no read, the
    /// flag and the fact kept, the toggle off, one closed code, the line.
    @Test func aDeletionNotConfirmedEndsTheRearm() async throws {
        var rows: [(String, [ModifyOperationScript.Step])] = [
            ("no result of its own", [.batchSucceeded]),
            ("only the batch's unknownItem", [.batchFailed(ModifyOperationScript.ck(.unknownItem))]),
        ]
        for raw in [3, 4, 6, 7, 9, 10, 15, 21, 23, 25, 26, 28] {
            guard let code = CKError.Code(rawValue: raw) else { continue }
            rows.append(("CKError code \(raw)", [.deleteFailed(0, ModifyOperationScript.ck(code)), .batchSucceeded]))
        }
        for (name, steps) in rows {
            let (world, gate, flag) = try Self.world()
            world.controller.setEnabled(true)
            Self.answerDeletion(world, 0, steps)
            await Self.spin { !world.controller.rearming }
            #expect(!world.controller.rearming && world.controller.rearmFailed, "\(name)")
            #expect(world.database.stopReads.isEmpty && flag.clears == 0 && gate.isStopped, "\(name): no read, nothing cleared")
            await Self.settle()
            #expect(Self.stopDeletions(world).count == 1, "\(name): the deletion is never sent again")
            #expect(world.controller.phase == .off && world.writes.isEmpty && flag.audits == [.rearmNotDeleted], "\(name)")
            let line = MenuStateModel.remoteStopLine(stopped: true, rearming: false, rearmFailed: true)
            #expect(line?.severity == .warning, "\(name): the failed line")
        }
    }

    /// A read that is not absent ends the re-arm: the stop still there, or
    /// unreached (its own error, no result of its own, the check's refusal).
    @Test func aReadThatIsNotAbsentEndsTheRearm() async throws {
        let rows: [(String, DecisionFetchScript.StopAnswer, DecisionFetchScript.Step, RemoteStopAudit)] = [
            ("the stop still there", .stopped, .batchSucceeded, .rearmStillThere),
            ("its own network failure", .failed(DecisionFetchScript.ck(.networkFailure)), .batchSucceeded, .rearmUnreached),
            ("its own zoneNotFound", .failed(DecisionFetchScript.ck(.zoneNotFound)), .batchSucceeded, .rearmUnreached),
            ("its own permission failure", .failed(DecisionFetchScript.ck(.permissionFailure)), .batchSucceeded, .rearmUnreached),
            ("no result of its own", .silent, .batchSucceeded, .rearmUnreached),
            ("no result, the batch said unknownItem", .silent, .batchFailed(DecisionFetchScript.ck(.unknownItem)), .rearmUnreached),
            ("the check refused it", .silent, .batchFailed(DecisionFetchScript.ck(.invalidArguments)), .rearmUnreached),
        ]
        for (name, stop, batch, code) in rows {
            let (world, gate, flag) = try Self.world()
            world.controller.setEnabled(true)
            Self.answerDeletion(world)
            await Self.spin { world.database.stopReads.count == 1 }
            Self.answerRead(world, 0, stop, batch: batch)
            await Self.spin { !world.controller.rearming }
            #expect(world.controller.rearmFailed && gate.isStopped && flag.clears == 0, "\(name)")
            #expect(world.controller.phase == .off && world.writes.isEmpty && flag.audits == [code], "\(name)")
            #expect(Self.stopDeletions(world).count == 1 && world.database.stopReads.count == 1, "\(name): nothing sent again")
        }
    }

    /// A flag that does not read back clear keeps the stop: the fact stays,
    /// the toggle stays off, nothing is written on.
    @Test func aFlagThatDoesNotReadBackClearKeepsTheStop() async throws {
        let (world, gate, flag) = try Self.world()
        flag.readsBackClear = false
        world.controller.setEnabled(true)
        Self.answerDeletion(world)
        await Self.spin { world.database.stopReads.count == 1 }
        Self.answerRead(world, 0, .absent)
        await Self.spin { !world.controller.rearming }
        #expect(flag.clears == 1 && gate.isStopped && world.controller.stopped && world.controller.rearmFailed)
        #expect(world.controller.phase == .off && world.writes.isEmpty && flag.audits == [.rearmNotCleared])
    }

    /// One re-arm at a time: a second switch-on while one is out submits
    /// nothing.
    @Test func aSecondGestureWhileOneIsOutSubmitsNothing() async throws {
        let (world, _, _) = try Self.world()
        world.controller.setEnabled(true)
        world.controller.setEnabled(true)
        world.controller.refresh()
        world.controller.setEnabled(true)
        #expect(Self.stopDeletions(world).count == 1)
    }

    /// The owner's off (and Unpair's kill switch, which is it) wins: a late
    /// deletion result reads nothing, a late read clears nothing.
    @Test func theOwnersOffWins() async throws {
        let (early, earlyGate, earlyFlag) = try Self.world()
        early.controller.setEnabled(true)
        early.controller.setEnabled(false)
        Self.answerDeletion(early)
        await Self.settle()
        #expect(early.database.stopReads.isEmpty && earlyFlag.clears == 0 && earlyGate.isStopped && early.controller.phase == .off)

        let (late, lateGate, lateFlag) = try Self.world()
        late.controller.setEnabled(true)
        Self.answerDeletion(late)
        await Self.spin { late.database.stopReads.count == 1 }
        late.controller.setEnabled(false)
        Self.answerRead(late, 0, .absent)
        await Self.settle()
        #expect(lateFlag.clears == 0 && lateGate.isStopped && late.controller.stopped && late.controller.phase == .off)
        #expect(late.writes == [false], "the owner's off alone was written")
    }

    /// A stop found while a re-arm is out wins: the read's absent clears
    /// nothing, the stop stays in force.
    @Test func aStopFoundDuringTheRearmWins() async throws {
        let (world, gate, flag) = try Self.world()
        world.controller.setEnabled(true)
        Self.answerDeletion(world)
        await Self.spin { world.database.stopReads.count == 1 }
        gate.stopFound()
        Self.answerRead(world, 0, .absent)
        await Self.spin { !world.controller.rearming }
        #expect(flag.clears == 0 && gate.isStopped && world.controller.stopped && world.controller.phase == .off)
        #expect(world.writes.isEmpty)
    }

    /// The quit wins: a late result turns nothing on and clears nothing.
    @Test func theQuitWins() async throws {
        let (world, gate, flag) = try Self.world()
        world.controller.setEnabled(true)
        Self.answerDeletion(world)
        await Self.spin { world.database.stopReads.count == 1 }
        world.controller.shutdown()
        Self.answerRead(world, 0, .absent)
        await Self.settle()
        #expect(flag.clears == 0 && gate.isStopped && world.controller.phase == .off && world.writes.isEmpty)
    }

    /// Each re-arm's steps carry its own number: after an off and a new
    /// switch-on, the first re-arm's late deletion result reads nothing.
    @Test func anEarlierRearmsLateResultIsDropped() async throws {
        let (world, _, _) = try Self.world()
        world.controller.setEnabled(true)
        world.controller.setEnabled(false)
        world.controller.setEnabled(true)
        #expect(Self.stopDeletions(world).count == 2, "a new gesture, a new deletion")
        Self.answerDeletion(world, 0)
        await Self.settle()
        #expect(world.database.stopReads.isEmpty, "the first re-arm's result is dropped")
        Self.answerDeletion(world, 1)
        await Self.spin { world.database.stopReads.count == 1 }
        #expect(world.database.stopReads.count == 1)
    }

    /// With no stop in force the owner's switch-on deletes nothing: it is
    /// the normal switch-on.
    @Test func withNoStopTheSwitchOnDeletesNothing() async throws {
        let (world, _, flag) = try Self.world(stopped: false)
        world.controller.setEnabled(true)
        #expect(Self.stopDeletions(world).isEmpty && world.controller.phase != .off && flag.clears == 0)
    }

    /// Nothing but the owner's switch-on with a stop in force deletes the
    /// stop record: not a launch (every stored switch and flag), a refresh,
    /// the owner's off, the kill switch on a stop found, or the quit.
    @Test func nothingElseDeletesTheStop() async throws {
        for stopped in [true, false] {
            for stored in [true, false] as [Bool?] + [nil] {
                let (world, gate, flag) = try Self.world(stopped: stopped)
                world.stored = stored
                world.controller.reconcile()
                world.controller.refresh()
                if !stopped { gate.stopFound() }
                world.controller.remoteStopFound()
                world.controller.refresh()
                world.controller.setEnabled(false)
                world.controller.shutdown()
                await Self.settle()
                #expect(Self.stopDeletions(world).isEmpty && flag.clears == 0, "stopped \(stopped), stored \(String(describing: stored))")
            }
        }
    }

    /// What is shown while stopped: a warning line with its icon in the
    /// panel's row and under the Settings switch (which reads off); calm
    /// info while the re-arm is out; a warning when it was not confirmed;
    /// nothing once the stop is cleared.
    @Test func theStopIsShownWhileInForce() async throws {
        let stopped = try #require(MenuStateModel.remoteStopLine(stopped: true, rearming: false, rearmFailed: false))
        let rearming = try #require(MenuStateModel.remoteStopLine(stopped: true, rearming: true, rearmFailed: false))
        let failed = try #require(MenuStateModel.remoteStopLine(stopped: true, rearming: false, rearmFailed: true))
        #expect(stopped.severity == .warning && rearming.severity == .info && failed.severity == .warning)
        #expect(MenuStateModel.placement(ofSettingsLine: stopped.severity) == .topLevel)
        #expect(Set([stopped.text, rearming.text, failed.text]).count == 3 && !stopped.text.isEmpty)
        #expect(MenuStateModel.remoteStopLine(stopped: false, rearming: false, rearmFailed: true) == nil)
        let status = PanelLine(text: "Idle", severity: .nominal)
        let pane = MenuStateModel.claudePane(status: status, hook: status, hookVersion: nil, awake: nil, paused: false,
                                             approvals: (isOn: false, status: stopped, policy: nil))
        let rows: [SettingsRow] = pane.sections.flatMap(\.rows)
        #expect(rows.contains(.remoteApprovals(isOn: false, caption: stopped, hint: MenuStateModel.remoteApprovalsHint)),
                "Settings › Claude shows the line under the switch, off")
        let off = MenuStateModel.claudePane(status: status, hook: status, hookVersion: nil, awake: nil, paused: false,
                                            approvals: (isOn: false, status: PanelLine(text: "Off", severity: .nominal), policy: nil))
        #expect(off.sections.flatMap(\.rows).contains(.remoteApprovals(isOn: false, caption: nil, hint: MenuStateModel.remoteApprovalsHint)),
                "off with no stop: no caption, as before")
    }

    /// The pure toggle: with a stop in force, only the owner's switch-on
    /// asks for the re-arm, once while one is out; its outcome ends it; the
    /// owner's off, a stop found and the quit end it with nothing to show.
    @Test func onlyTheOwnersSwitchOnAsksForTheRearm() {
        let events: [RemoteApprovalsEvent] = [.toggle(true), .toggle(false), .ownerOff, .listened(true), .listened(false),
                                              .probed(.noFilePolicy), .refresh, .remoteStop, .rearmed(true), .rearmed(false),
                                              .rearmFailed, .shutdown]
        for start in [RemoteApprovalsPhase.off, .listening, .unavailable] {
            var stopped = RemoteApprovalsState()
            if start != .off {
                _ = stopped.apply(.toggle(true))
                if start == .listening { _ = stopped.apply(.listened(true)) }
            }
            _ = stopped.apply(.remoteStop)
            for event in events {
                var state = stopped
                #expect(!state.apply(event).contains(.rearm), "\(event) from \(start)")
            }
            for readBack in [true, false] {
                var state = stopped
                #expect(state.apply(.ownerOn(readBack)) == [.rearm] && state.rearming, "the owner's on from \(start)")
                #expect(state.apply(.ownerOn(readBack)).isEmpty, "once while one is out")
                var ended = state
                #expect(ended.apply(.ownerOff) == [] && !ended.rearming && ended.stopped)
                #expect(ended.apply(.rearmed(true)).isEmpty && ended.stopped, "a late outcome after the off changes nothing")
                var found = state
                _ = found.apply(.remoteStop)
                #expect(!found.rearming && found.apply(.rearmed(true)).isEmpty && found.stopped, "a stop found wins")
                var failed = state
                #expect(failed.apply(.rearmFailed).isEmpty && failed.rearmFailed && failed.stopped && !failed.rearming)
                var cleared = state
                #expect(cleared.apply(.rearmed(true)) == [.startListening, .probe] && !cleared.stopped && !cleared.offKept)
                var vetoed = state
                #expect(vetoed.apply(.rearmed(false)).isEmpty && !vetoed.stopped && vetoed.phase == .off)
            }
        }
        var plain = RemoteApprovalsState()
        #expect(!plain.apply(.ownerOn(true)).contains(.rearm), "with no stop in force, the normal switch-on")
    }
}
