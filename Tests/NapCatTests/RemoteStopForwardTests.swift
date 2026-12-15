// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import NapCatWire
import Testing
@testable import NapCat

/// Stop remote control, before every forward: a forwarded prompt's record is
/// submitted only after a stop read that began after the prompt reached the
/// record store answered absent, within three seconds. A stop found keeps
/// every waiting forward on the Mac and runs the stop gate's handler; an
/// unreached read, or no answer in time, keeps the forward on the Mac with
/// one closed code. One read is out at a time, and the order is kept by a
/// counter. Over the real intake, the real gate, the real store and writer;
/// only CloudKit is played, the stop reads held until the test answers.
struct RemoteStopForwardTests {
    /// A routed intake whose stop reads wait for the test.
    static func held() -> RoutedIntake {
        let routed = RoutedIntake()
        routed.database.answerStopReads(.held)
        return routed
    }

    /// CloudKit answers the `index`th stop read as `stop` says.
    static func answer(_ routed: RoutedIntake, read index: Int, _ stop: DecisionFetchScript.StopAnswer,
                       batch: DecisionFetchScript.Step = .batchSucceeded) {
        DecisionFetchScript([batch], stop: stop).run(on: routed.database.stopReads[index])
    }

    static func saves(_ routed: RoutedIntake) -> [String] {
        routed.database.submitted.compactMap { $0.recordsToSave?.first?.recordID.recordName }
    }

    /// Nothing is submitted, and nothing remembered, until the prompt's stop
    /// read answers absent; then the prompt is remembered and its record
    /// submitted, once.
    @Test func aForwardWaitsForItsStopReadToAnswerAbsent() throws {
        let routed = Self.held()
        routed.receive("abcde")
        let id = RoutedIntake.id(1)
        #expect(routed.database.stopReads.count == 1, "one stop read, for the prompt")
        #expect(routed.database.submitted.isEmpty && routed.listWrites.all.isEmpty, "nothing submitted or remembered yet")
        #expect(routed.intake.prompts[id]?.lifecycle.phase == .saving)
        Self.answer(routed, read: 0, .absent)
        #expect(Self.saves(routed) == [id.hex], "submitted once the stop read absent")
        #expect(routed.listWrites.all.last?[id.hex] != nil, "remembered right before its submit")
        #expect(routed.recordLog.audits.isEmpty, "nothing logged until CloudKit answers the save")
    }

    /// A stop found: the waiting forward is never submitted, stays on the
    /// Mac (its save reads failed), one closed code; the stop gate's fact is
    /// set; no later forward is read for or submitted.
    @Test func aStopFoundKeepsTheForwardOnTheMac() throws {
        let routed = Self.held()
        routed.receive("abcde")
        let id = RoutedIntake.id(1)
        Self.answer(routed, read: 0, .stopped)
        #expect(routed.stop.isStopped)
        #expect(routed.database.submitted.isEmpty && routed.listWrites.all.isEmpty)
        #expect(routed.recordLog.audits == ["prompt=\(id.hex) record.write.held.stopped"])
        routed.deliverSaves()
        #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwardFailed, "kept on the Mac")
        routed.receive("bcdef")
        routed.deliverSaves()
        #expect(routed.database.stopReads.count == 1 && routed.database.submitted.isEmpty, "no later read, no later save")
        #expect(routed.intake.prompts[RoutedIntake.id(2)]?.lifecycle.phase == .forwardFailed)
    }

    /// The stop unreached — its own error, every CloudKit code but
    /// `unknownItem` in turn, or no result of its own — keeps the forward
    /// on the Mac with one closed code, and stops nothing.
    @Test func anUnreachedReadKeepsTheForward() throws {
        var answers: [(String, DecisionFetchScript.StopAnswer, DecisionFetchScript.Step)] = [
            ("no result, batch success", .silent, .batchSucceeded),
            ("no result, batch unknownItem", .silent, .batchFailed(DecisionFetchScript.ck(.unknownItem))),
            ("no result, the check refused it", .silent, .batchFailed(DecisionFetchScript.ck(.invalidArguments))),
        ]
        for raw in 0...64 {
            guard let code = CKError.Code(rawValue: raw), code != .unknownItem else { continue }
            answers.append(("CKError code \(raw)", .failed(DecisionFetchScript.ck(code)), .batchSucceeded))
        }
        for (name, stop, batch) in answers {
            let routed = Self.held()
            routed.receive("abcde")
            let id = RoutedIntake.id(1)
            Self.answer(routed, read: 0, stop, batch: batch)
            #expect(routed.database.submitted.isEmpty && !routed.stop.isStopped, "\(name)")
            #expect(routed.recordLog.audits == ["prompt=\(id.hex) record.write.held.unreached"], "\(name)")
            routed.deliverSaves()
            #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwardFailed, "\(name): kept on the Mac")
        }
    }

    /// The bound, on the store's injected clock: an answer 3.0 seconds after
    /// the prompt reached the store serves it; 3.001 or 3.1 seconds does
    /// not, nor does an answer the wall clock puts before the arrival, nor
    /// one the monotonic clock puts more than three whole seconds after.
    @Test func anAnswerServesWithinThreeSecondsAndNotAfter() throws {
        let rows: [(String, TimeInterval, Int, Bool)] = [
            ("at once", 0, 0, true),
            ("3.0 s", 3.0, 3, true),
            ("2.9 s", 2.9, 2, true),
            ("3.001 s", 3.001, 3, false),
            ("3.1 s", 3.1, 3, false),
            ("4 s", 4, 4, false),
            ("the wall clock set back", -0.5, 0, false),
            ("3.0 s on the wall, 4 s on the monotonic clock", 3.0, 4, false),
        ]
        for (name, wall, ticks, served) in rows {
            let routed = Self.held()
            routed.receive("abcde")
            let id = RoutedIntake.id(1)
            routed.wall = RoutedIntake.wallClock.addingTimeInterval(wall)
            routed.now += ticks
            Self.answer(routed, read: 0, .absent)
            #expect(Self.saves(routed) == (served ? [id.hex] : []), "\(name)")
            #expect(routed.recordLog.audits == (served ? [] : ["prompt=\(id.hex) record.write.held.late"]), "\(name)")
        }
    }

    /// One read is out at a time, and it serves only the forwards that
    /// reached the store before it began: a prompt that arrives while a
    /// read is out waits for the next read, which begins as the first
    /// answers.
    @Test func anEarlierReadServesNoLaterForward() throws {
        let routed = Self.held()
        routed.receive("abcde")
        routed.receive("bcdef")
        let (first, second) = (RoutedIntake.id(1), RoutedIntake.id(2))
        #expect(routed.database.stopReads.count == 1, "one read out at a time")
        Self.answer(routed, read: 0, .absent)
        #expect(Self.saves(routed) == [first.hex], "the first read serves the first prompt alone")
        #expect(routed.database.stopReads.count == 2, "the next read begins as the first answers")
        #expect(routed.intake.prompts[second]?.lifecycle.phase == .saving)
        Self.answer(routed, read: 1, .absent)
        #expect(Self.saves(routed) == [first.hex, second.hex])
    }

    /// The second prompt's own read finds the stop: the first, served
    /// absent, was submitted; the second is kept.
    @Test func eachForwardTakesItsOwnRead() throws {
        let routed = Self.held()
        routed.receive("abcde")
        routed.receive("bcdef")
        Self.answer(routed, read: 0, .absent)
        Self.answer(routed, read: 1, .stopped)
        #expect(Self.saves(routed) == [RoutedIntake.id(1).hex])
        #expect(routed.recordLog.audits == ["prompt=\(RoutedIntake.id(2).hex) record.write.held.stopped"])
    }

    /// A read out when the first prompt is already late serves nothing
    /// late: a prompt that waited past the bound for its read is kept, the
    /// one the read serves in time is submitted.
    @Test func aPromptThatWaitedPastTheBoundIsKept() throws {
        let routed = Self.held()
        routed.receive("abcde")
        routed.wall = RoutedIntake.wallClock.addingTimeInterval(2)
        routed.receive("bcdef")
        routed.wall = RoutedIntake.wallClock.addingTimeInterval(3.5)
        Self.answer(routed, read: 0, .absent)
        #expect(Self.saves(routed).isEmpty)
        #expect(routed.recordLog.audits == ["prompt=\(RoutedIntake.id(1).hex) record.write.held.late"])
        #expect(routed.database.stopReads.count == 2, "the second waits for a read of its own")
        Self.answer(routed, read: 1, .absent)
        #expect(Self.saves(routed) == [RoutedIntake.id(2).hex], "its own read, in time: served")
    }

    /// A prompt withdrawn while its read is out (the session's end, the
    /// kill switch) is never submitted, never remembered, and nothing is
    /// deleted for it.
    @Test func aForwardWithdrawnWhileItsReadIsOutIsNeverSubmitted() throws {
        for withdraw in ["the session's end", "the kill switch"] {
            let routed = Self.held()
            routed.receive("abcde")
            if withdraw == "the kill switch" { routed.intake.killSwitch() } else { routed.intake.connectionClosed(1) }
            Self.answer(routed, read: 0, .absent)
            #expect(routed.database.submitted.isEmpty, "\(withdraw): no save, no deletion")
            #expect(routed.listWrites.all.isEmpty, "\(withdraw): never remembered")
        }
    }

    /// With a stop in force, a forward is kept at once: no read, no save.
    @Test func aStopInForceKeepsAForwardWithoutARead() throws {
        let routed = Self.held()
        routed.stop.stopFound()
        routed.receive("abcde")
        #expect(routed.database.stopReads.isEmpty && routed.database.submitted.isEmpty)
        routed.deliverSaves()
        #expect(routed.intake.prompts[RoutedIntake.id(1)]?.lifecycle.phase == .forwardFailed)
    }

    /// A stop found by a decision round closes the forward path at once:
    /// a forward waiting for its read is kept when the read answers absent,
    /// and none after it is read for.
    @Test func aStopFoundByARoundKeepsTheWaitingForward() throws {
        let routed = RoutedIntake()
        try routed.pair(ApprovalRecordRoutingTests.phone)
        _ = try ApprovalDecisionRoundRoutingTests.confirmed(routed, "abcde", id: 1)
        routed.database.answerStopReads(.held)
        routed.receive("bcdef")
        routed.poll([ApprovalDecisionRoundRoutingTests.unknownItem(0), .batchSucceeded], stop: .stopped)
        #expect(routed.stop.isStopped)
        Self.answer(routed, read: routed.database.stopReads.count - 1, .absent)
        #expect(Self.saves(routed) == [RoutedIntake.id(1).hex], "the second prompt never submitted")
        #expect(routed.recordLog.audits.last == "prompt=\(RoutedIntake.id(2).hex) record.write.held.inForce")
    }

    /// With no database, the stop reads unreached: nothing is submitted and
    /// the prompt is kept on the Mac.
    @Test func noDatabaseKeepsTheForward() throws {
        let writer = ApprovalRecordWriter(database: { nil }, audit: { _ in })
        let heard = ApprovalsInbox<StopPresence>()
        writer.readStop { heard.put($0) }
        #expect(heard.all == [.unreached])
    }

    /// No read of the stop deletes it, whatever it reads: a forward's read
    /// (absent, stopped, unreached) and a decision round's (absent, stopped,
    /// unreached) leave no operation deleting the stop record.
    @Test func noReadDeletesTheStop() throws {
        let answers: [DecisionFetchScript.StopAnswer] = [.absent, .stopped, .failed(DecisionFetchScript.ck(.networkFailure)), .silent]
        for answer in answers {
            let routed = Self.held()
            try routed.pair(ApprovalRecordRoutingTests.phone)
            routed.receive("abcde")
            Self.answer(routed, read: 0, answer)
            routed.deliverSaves()
            let saved: Bool = !Self.saves(routed).isEmpty
            if saved {
                routed.confirm(RoutedIntake.id(1))
                routed.poll([ApprovalDecisionRoundRoutingTests.unknownItem(0), .batchSucceeded], stop: answer)
                routed.poll([ApprovalDecisionRoundRoutingTests.unknownItem(0), .batchSucceeded], stop: .absent)
            }
            let stopDeletions = routed.database.submitted.filter { ($0.recordIDsToDelete ?? []).contains(CloudKitReplyRecords.stopRecordID) }
            #expect(stopDeletions.isEmpty, "\(answer)")
        }
    }

    /// The stop read goes through the writer's one database, which it asks
    /// for once, as its own operation: the stop record alone.
    @Test func theStopReadIsTheStopOnlyFetch() throws {
        let routed = Self.held()
        routed.receive("abcde")
        let read = try #require(routed.database.stopReads.first)
        #expect(read.recordIDs == [CloudKitReplyRecords.stopRecordID] && ApprovalRecordGuard.admits(read))
        #expect(routed.database.fetched.isEmpty, "no decision fetch for a prompt not yet saved")
    }
}
