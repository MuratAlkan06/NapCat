// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import NapCatWire
import Testing
@testable import NapCat

/// Stop remote control, the decision rounds: every decision fetch names the
/// stop record once, and the record store judges the stop's own result
/// before any decision of the round. Stopped: nothing of the round is read
/// or applied, and the stop gate's handler runs. Unreached: nothing is read
/// or applied, every prompt stays asked about, nothing is stopped. Absent:
/// the round counts as it always did. Over the real intake, the real gate,
/// the real verifier, the real store and writer; only CloudKit is played.
struct RemoteStopRoundTests {
    typealias Routing = ApprovalRecordRoutingTests
    typealias Rounds = ApprovalDecisionRoundRoutingTests

    /// A confirmed prompt and the paired phone's signed answer for it.
    static func answered(_ routed: RoutedIntake, _ verdict: ApprovalWire.Verdict = .allow) throws -> (PromptID, CKRecord) {
        try routed.pair(Routing.phone)
        let (id, prompt) = try Rounds.confirmed(routed)
        return (id, try Routing.phoneDecision(for: prompt, verdict))
    }

    /// Every decision fetch names the stop record by its one ID, once, last.
    @Test func everyDecisionFetchNamesTheStopOnce() throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        _ = try Rounds.confirmed(routed, "abcde", id: 1)
        _ = try Rounds.confirmed(routed, "bcdef", id: 2)
        routed.store.askForDecisions()
        let fetch = try #require(routed.database.fetched.last)
        let ids: [CKRecord.ID] = fetch.recordIDs ?? []
        #expect(ids.filter { $0 == CloudKitReplyRecords.stopRecordID }.count == 1)
        #expect(ids.last == CloudKitReplyRecords.stopRecordID)
        #expect(ids.count == 3 && ApprovalRecordGuard.admits(fetch))
    }

    /// A stop found: the round's decision is never read (no reading line,
    /// no verifier refusal), never applied (no frame, the prompt still
    /// forwarded), one closed code is logged, and the stopped fact is set
    /// before the round's step returns.
    @Test(arguments: ApprovalWire.Verdict.allCases)
    func aStopFoundReadsNothingOfItsRound(_ verdict: ApprovalWire.Verdict) throws {
        let routed = RoutedIntake()
        let (id, decision) = try Self.answered(routed, verdict)
        let before = routed.codes
        #expect(!routed.stop.isStopped)
        #expect(routed.poll([.record(0, decision), .batchSucceeded], stop: .stopped) == [id.hex + "-decision"])
        #expect(routed.stop.isStopped, "the fact is set by the round's own step")
        #expect(routed.readings == ["decision.round.held.stopped"], "one closed code, and no decision read")
        #expect(routed.refusals.isEmpty && routed.frames.isEmpty && routed.codes == before)
        #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwarded, "nothing applied")
    }

    /// The stop found, whatever the batch said and whatever the record
    /// under the stop's ID holds.
    @Test func aStopIsFoundWhateverTheBatchSays() throws {
        for batch in [DecisionFetchScript.Step.batchSucceeded, .batchFailed(DecisionFetchScript.ck(.networkFailure)),
                      .batchFailed(DecisionFetchScript.ck(.partialFailure))] {
            let routed = RoutedIntake()
            let (id, decision) = try Self.answered(routed)
            routed.poll([.record(0, decision), batch], stop: .stopped)
            #expect(routed.stop.isStopped && routed.frames.isEmpty)
            #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwarded)
        }
    }

    /// The stop unreached — its own error, every CloudKit code but
    /// `unknownItem` in turn, or no result of its own, whatever the batch
    /// said — reads nothing of the round and stops nothing: one closed code,
    /// the prompt stays asked about, and the next round that finds the stop
    /// absent counts.
    @Test func anUnreachedStopReadsNothingAndStopsNothing() throws {
        var answers: [(String, DecisionFetchScript.StopAnswer, DecisionFetchScript.Step)] = [
            ("no result, batch success", .silent, .batchSucceeded),
            ("no result, batch unknownItem", .silent, .batchFailed(DecisionFetchScript.ck(.unknownItem))),
            ("no result, batch partial failure", .silent, .batchFailed(DecisionFetchScript.ck(.partialFailure))),
            ("unknownItem in another domain", .failed(NSError(domain: NSURLErrorDomain, code: CKError.Code.unknownItem.rawValue)),
             .batchSucceeded),
        ]
        for raw in 0...64 {
            guard let code = CKError.Code(rawValue: raw), code != .unknownItem else { continue }
            answers.append(("CKError code \(raw)", .failed(DecisionFetchScript.ck(code)), .batchSucceeded))
        }
        #expect(answers.count >= 39, "vacuity: the CloudKit code space was enumerated")
        for (name, stop, batch) in answers {
            let routed = RoutedIntake()
            let (id, decision) = try Self.answered(routed)
            let before = routed.codes
            #expect(routed.poll([.record(0, decision), batch], stop: stop) == [id.hex + "-decision"], "\(name)")
            #expect(routed.readings == ["decision.round.held.unreached"], "\(name): one closed code, nothing read")
            #expect(!routed.stop.isStopped && routed.frames.isEmpty && routed.codes == before, "\(name): nothing stopped or applied")
            #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwarded, "\(name)")
            #expect(routed.poll([.record(0, decision), .batchSucceeded]) == [id.hex + "-decision"], "\(name): asked about again")
            #expect(routed.codes.last == "prompt=\(id.hex) decided.remote.allow", "\(name): the next round that reads absent counts")
        }
    }

    /// The stop absent: the round counts as it always did.
    @Test func anAbsentStopIsTheRoundAsBefore() throws {
        let routed = RoutedIntake()
        let (id, decision) = try Self.answered(routed, .deny)
        #expect(routed.poll([.record(0, decision), .batchSucceeded], stop: .absent) == [id.hex + "-decision"])
        #expect(routed.readings == ["prompt=\(id.hex) decision.signed claim=deny"])
        #expect(routed.codes.last == "prompt=\(id.hex) decided.remote.deny" && !routed.stop.isStopped)
    }

    /// From the moment a stop is judged, no later round is read: one that
    /// finds the stop absent, with the phone's valid answer in it, applies
    /// nothing, with its own closed code.
    @Test func afterAStopNoLaterRoundIsRead() throws {
        let routed = RoutedIntake()
        try routed.pair(Routing.phone)
        let (first, firstPrompt) = try Rounds.confirmed(routed, "abcde", id: 1)
        routed.poll([Rounds.unknownItem(0), .batchSucceeded], stop: .stopped)
        #expect(routed.stop.isStopped)
        let decision = try Routing.phoneDecision(for: firstPrompt)
        #expect(routed.poll([.record(0, decision), .batchSucceeded], stop: .absent) == [first.hex + "-decision"])
        #expect(routed.readings == ["decision.round.held.stopped", "decision.round.held.inForce"])
        #expect(routed.frames.isEmpty && routed.intake.prompts[first]?.lifecycle.phase == .forwarded)
    }

    /// A stop in force before the round (the fact already set): nothing of
    /// an absent round is read.
    @Test func aStopInForceKeepsAnAbsentRound() throws {
        let routed = RoutedIntake()
        let (id, decision) = try Self.answered(routed)
        routed.stop.stopFound()
        #expect(routed.poll([.record(0, decision), .batchSucceeded]) == [id.hex + "-decision"])
        #expect(routed.readings == ["decision.round.held.inForce"] && routed.frames.isEmpty)
    }

    /// The stop's result is its own, by its full ID: a decision record that
    /// came back does not stand for it (absent stays absent), and the stop's
    /// name answered in another zone is not the stop (unreached).
    @Test func theStopIsReadByItsOwnIDNotByPosition() throws {
        let routed = RoutedIntake()
        let (id, decision) = try Self.answered(routed)
        routed.store.askForDecisions()
        let fetch = try #require(routed.database.fetched.last)
        let elsewhere = CKRecord.ID(recordName: CloudKitReplyRecords.stopRecordID.recordName,
                                    zoneID: CKRecordZone.ID(zoneName: "another-zone", ownerName: CKCurrentUserDefaultName))
        fetch.perRecordResultBlock?(elsewhere, .failure(DecisionFetchScript.ck(.unknownItem)))
        DecisionFetchScript([.record(0, decision), .batchSucceeded], stop: .silent).run(on: fetch)
        routed.deliver()
        #expect(routed.readings == ["decision.round.held.unreached"], "the stop's name elsewhere is not the stop")
        #expect(routed.intake.prompts[id]?.lifecycle.phase == .forwarded)
        #expect(routed.poll([.record(0, decision), .batchSucceeded]) == [id.hex + "-decision"])
        #expect(routed.codes.last == "prompt=\(id.hex) decided.remote.allow", "absent by its own ID: the record counts")
    }

    /// With no database, the round reads refused for every prompt and the
    /// stop unreached: nothing read, the refused prompt not asked for again.
    @Test func noDatabaseReadsTheStopUnreached() throws {
        let rounds = ApprovalsInbox<DecisionRound>()
        ApprovalRecordWriter(database: { nil }, audit: { _ in }).fetchDecisions(of: [RoutedIntake.id(1)]) { rounds.put($0) }
        let round = try #require(rounds.all.first)
        #expect(round.stop == .unreached && round.readings == [RoutedIntake.id(1): .refused])
    }

    /// The stop rule's reading, row by row: only a stop read absent with
    /// none in force lets a round count.
    @Test func theStopRuleReadsEachPresence() {
        #expect(CloudKitApprovalRecords.stopHold(.absent, inForce: false) == nil)
        #expect(CloudKitApprovalRecords.stopHold(.absent, inForce: true) == .inForce)
        #expect(CloudKitApprovalRecords.stopHold(.stopped, inForce: false) == .stopped)
        #expect(CloudKitApprovalRecords.stopHold(.stopped, inForce: true) == .stopped)
        #expect(CloudKitApprovalRecords.stopHold(.unreached, inForce: false) == .unreached)
        #expect(CloudKitApprovalRecords.stopHold(.unreached, inForce: true) == .unreached)
    }
}
