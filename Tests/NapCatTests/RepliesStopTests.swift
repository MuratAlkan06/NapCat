// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat

/// Stop remote control with two switches: a stop found ends Replies too,
/// and neither switch comes back but by its owner's switch-on at the Mac,
/// through the one re-arm. A re-arm turns on exactly the switches that
/// asked for it, a gesture made while one is out joins it, and a failure,
/// an owner's off, an Unpair, a stop found or a quit forgets who asked.
/// Over the real toggle, the real gate, the real writer and the real
/// Replies controller with its real host; only CloudKit is played.
@MainActor
struct RepliesStopTests {
    typealias Rearm = RemoteStopRearmTests

    /// The approvals toggle's world and the Replies one, joined as the
    /// app's factory joins them.
    static func joined(stopped: Bool = true, stored: Any? = nil, kept: Any? = nil) throws -> (ApprovalsWorld, RepliesWorld, RemoteStopGate) {
        let (world, gate, _) = try Rearm.world(stopped: stopped)
        let replies = try RepliesWorld(stored: stored, kept: kept)
        let controller: RemoteApprovalsController = world.controller
        replies.readStopped = { controller.stopInForce }
        replies.onAsk = { controller.rearmForReplies() }
        replies.onDrop = { controller.dropRearm() }
        controller.join(replies.controller)
        gate.setAction { [weak controller] in Task { @MainActor in controller?.remoteStopFound() } }
        return (world, replies, gate)
    }

    /// CloudKit answers the re-arm that is out: the stop is gone.
    static func confirmGone(_ world: ApprovalsWorld, _ index: Int = 0) async {
        Rearm.answerDeletion(world, index)
        await Rearm.spin { world.database.stopReads.count == index + 1 }
        Rearm.answerRead(world, index, .absent)
        await Rearm.spin { !world.controller.stopped }
        #expect(!world.controller.stopped, "vacuity: the stop is cleared")
    }

    static func finish(_ world: ApprovalsWorld, _ replies: RepliesWorld) {
        replies.controller.shutdown()
        world.controller.shutdown()
    }

    /// The stop's one act reaches both: the open replies end with their own
    /// cause, the armed file goes, and nothing the store reads, no launch
    /// and no opening brings Replies back.
    @Test func aStopFoundEndsRepliesAndKeepsThemOff() async throws {
        let (world, replies, gate) = try Self.joined(stopped: false)
        world.controller.setEnabled(true)
        await replies.turnOn()
        let (session, id) = try replies.link.idle()
        let slot = try replies.link.mint(id)
        gate.stopFound()
        await replies.spin { replies.controller.phase == .off }
        #expect(world.controller.phase == .off && world.controller.stopped)
        #expect(replies.lines.last == .ended(.remoteStop) && replies.values == [true], "the stop's own write is the store's")
        #expect(replies.link.audits.all.contains(ReplyLinkWorld.ended(slot, .withdrawn, "kill.remoteStop")) && session.closed())
        replies.expectNothingRuns("a stop found")
        for stored in [true, false] {
            replies.stored = stored
            replies.controller.reconcile()
            world.controller.refresh()
        }
        await replies.settle()
        #expect(replies.controller.phase == .off && replies.built == 1 && replies.asks == 0)
        #expect(Rearm.stopDeletions(world).isEmpty, "nothing but an owner's switch-on asks for the re-arm")
        replies.expectNothingRuns("kept off")
    }

    /// The Replies switch-on alone: nothing is written before the stop is
    /// confirmed gone, then Replies come on and remote approvals stay off.
    @Test func theRepliesSwitchTurnsRepliesOnAlone() async throws {
        let (world, replies, _) = try Self.joined()
        replies.controller.setReplies(true)
        #expect(world.controller.rearmingReplies && !world.controller.rearming, "shown under the switch that asked")
        #expect(Rearm.stopDeletions(world).count == 1 && replies.writes.isEmpty && replies.readings.isEmpty && world.writes.isEmpty)
        await Self.confirmGone(world)
        await replies.spin { replies.controller.phase == .on }
        #expect(replies.controller.phase == .on && replies.armed && replies.values == [true])
        #expect(world.controller.phase == .off && !world.writes.contains(true), "\(world.writes)")
        #expect(!world.controller.rearmingReplies)
        // The store's word turns approvals on no more than before.
        world.stored = true
        world.controller.refresh()
        #expect(world.controller.phase == .off, "its off is kept")
        Self.finish(world, replies)
    }

    /// And the reverse.
    @Test func theApprovalsSwitchTurnsApprovalsOnAlone() async throws {
        let (world, replies, _) = try Self.joined()
        replies.stored = true
        world.controller.setEnabled(true)
        #expect(world.controller.rearming && !world.controller.rearmingReplies)
        await Self.confirmGone(world)
        await Rearm.spin { world.controller.phase != .off }
        await replies.settle()
        #expect(world.controller.phase != .off && world.writes == [true])
        #expect(replies.controller.phase == .off && replies.values == [false] && replies.stored as? Bool == false && replies.built == 0)
        replies.controller.reconcile()
        #expect(replies.controller.phase == .off)
        Self.finish(world, replies)
    }

    /// A gesture made while a re-arm is out joins it, whichever came first.
    @Test(arguments: [true, false])
    func aSecondGestureJoinsTheRearm(_ repliesFirst: Bool) async throws {
        let (world, replies, _) = try Self.joined()
        let changes: Int
        if repliesFirst {
            replies.controller.setReplies(true)
            changes = world.changes
            world.controller.setEnabled(true)
        } else {
            world.controller.setEnabled(true)
            changes = world.changes
            replies.controller.setReplies(true)
        }
        #expect(world.controller.rearming && world.controller.rearmingReplies && world.changes > changes, "both show it")
        #expect(Rearm.stopDeletions(world).count == 1, "no second deletion")
        await Self.confirmGone(world)
        await replies.spin { replies.controller.phase == .on }
        #expect(replies.controller.phase == .on && replies.values == [true])
        #expect(world.controller.phase != .off && world.writes == [true])
        #expect(Rearm.stopDeletions(world).count == 1 && world.database.stopReads.count == 1)
        Self.finish(world, replies)
    }

    /// A launch that finds a kept note while a stop is in force: off, with
    /// the note, whatever the stored switch reads. The re-arm Replies asked
    /// for brings them on and removes the code; nothing is removed before
    /// the stop is confirmed gone. A re-arm the approvals switch asked for
    /// leaves Replies off, the note and its code.
    @Test(arguments: [true, false])
    func aKeptNoteWaitsForTheRearmRepliesAskFor(_ repliesAsk: Bool) async throws {
        let (world, replies, _) = try Self.joined(stored: true, kept: "noWord")
        replies.controller.reconcile()
        #expect(replies.controller.phase == .off && replies.controller.note == .noWord)
        #expect(replies.steps.isEmpty && replies.built == 0)
        if repliesAsk { replies.controller.setReplies(true) } else { world.controller.setEnabled(true) }
        #expect(replies.steps.isEmpty && replies.kept as? String == "noWord", "\(replies.steps)")
        await Self.confirmGone(world)
        if repliesAsk {
            await replies.spin { replies.controller.phase == .on }
            let road: [RepliesWorld.Step] = [.switched(true), .noteCleared, .reading]
            #expect(replies.controller.phase == .on && replies.steps == road, "\(replies.steps)")
            #expect(replies.controller.note == nil && replies.kept == nil)
        } else {
            await Rearm.spin { world.controller.phase != .off }
            await replies.settle()
            #expect(replies.controller.phase == .off && replies.steps == [.switched(false)], "\(replies.steps)")
            #expect(replies.controller.note == .noWord && replies.kept as? String == "noWord")
        }
        Self.finish(world, replies)
    }

    enum Exit: String, CaseIterable { case notConfirmed, approvalsOff, repliesOff, unpaired, stopFound }

    /// After any of these the next re-arm turns on its own asker alone.
    @Test(arguments: Exit.allCases)
    func anExitForgetsWhoAsked(_ exit: Exit) async throws {
        let (world, replies, gate) = try Self.joined()
        replies.controller.setReplies(true)
        #expect(world.controller.rearmingReplies)
        switch exit {
        case .notConfirmed:
            Rearm.answerDeletion(world, 0, [.batchSucceeded])
            await Rearm.spin { world.controller.rearmFailed }
            #expect(world.controller.rearmFailed)
        case .approvalsOff: world.controller.setEnabled(false)
        case .repliesOff: replies.controller.setReplies(false)
        case .unpaired:
            replies.controller.unpaired()
            world.controller.setEnabled(false)
        case .stopFound:
            gate.stopFound()
            await Rearm.spin { !world.controller.rearmingReplies }
        }
        #expect(!world.controller.rearmingReplies && !world.controller.rearming && world.controller.stopped, "\(exit)")
        let writes = replies.values.count
        world.controller.setEnabled(true)
        Rearm.answerDeletion(world, 1)
        await Rearm.spin { world.database.stopReads.count == 1 }
        Rearm.answerRead(world, 0, .absent)
        await Rearm.spin { world.controller.phase != .off }
        await replies.settle()
        #expect(world.controller.phase != .off && replies.controller.phase == .off && replies.built == 0, "\(exit)")
        #expect(!replies.values.dropFirst(writes).contains(true), "\(exit): \(replies.values)")
        Self.finish(world, replies)
    }

    /// The quit wins over a re-arm Replies asked for.
    @Test func theQuitWins() async throws {
        let (world, replies, gate) = try Self.joined()
        replies.controller.setReplies(true)
        Rearm.answerDeletion(world)
        await Rearm.spin { world.database.stopReads.count == 1 }
        Self.finish(world, replies)
        Rearm.answerRead(world, 0, .absent)
        await replies.settle()
        #expect(gate.isStopped && replies.writes.isEmpty && replies.built == 0 && world.writes.isEmpty)
        replies.expectNothingRuns("quit")
    }

    /// With no stop in force the two doors do nothing: they neither turn
    /// remote approvals on nor off.
    @Test func withNoStopTheDoorsDoNothing() throws {
        let (world, replies, _) = try Self.joined(stopped: false)
        world.stored = true
        world.controller.rearmForReplies()
        world.controller.dropRearm()
        #expect(world.controller.phase == .off && world.writes.isEmpty && Rearm.stopDeletions(world).isEmpty)
        world.controller.setEnabled(true)
        let phase = world.controller.phase
        world.controller.rearmForReplies()
        world.controller.dropRearm()
        #expect(phase != .off && world.controller.phase == phase && world.writes == [true])
        #expect(!world.controller.rearmingReplies && !world.controller.rearming)
        Self.finish(world, replies)
    }
}
