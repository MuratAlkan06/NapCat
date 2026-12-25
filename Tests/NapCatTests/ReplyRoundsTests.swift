// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import CryptoKit
@testable import NapCatWire
import Testing
@testable import NapCat

extension ReplyOfferWorld {
    /// The text of every reply here that names no other.
    static let replyText: [UInt8] = Array("zzReplyMark run it again, then stop".utf8)

    /// A reply as the phone signs it, for the offer every row here shows.
    static func signed(_ slot: ReplySlotID, text: [UInt8] = replyText) throws -> ReplyEvidence {
        let shown: ReplyOfferShown = try #require(ReplyOfferContext.shown(label: Array(label.utf8), tail: Array(tail.utf8)))
        return try ReplyFixtures.signed(text: text, slot: slot, shown: shown.digest)
    }

    /// The record the phone saves for `evidence`.
    static func record(_ evidence: ReplyEvidence) -> CKRecord {
        CloudKitReplyRecordTests.replyRecord(name: evidence.slot + "-reply") {
            $0["wireVersion"] = NSNumber(value: evidence.wireVersion)
            $0["decided"] = evidence.decided as NSDate
            $0.encryptedValues["kind"] = evidence.kind as NSString
            $0.encryptedValues["text"] = Data(evidence.text) as NSData
            $0.encryptedValues["signature"] = evidence.signature as NSData
        }
    }

    static func reply(_ slot: ReplySlotID, text: [UInt8] = replyText) throws -> CKRecord { record(try signed(slot, text: text)) }

    /// A reply whose signature is not the phone's.
    static func forged(_ slot: ReplySlotID) throws -> CKRecord {
        record(ReplyFixtures.evidence(try signed(slot), signature: Data(repeating: 1, count: 64)))
    }

    /// A record under a slot's reply name that does not read as a reply.
    static func malformed(_ slot: ReplySlotID) -> CKRecord {
        CloudKitReplyRecordTests.replyRecord(name: slot.hex + "-reply") { $0["note"] = "zzReplyMark" as NSString }
    }

    /// The reads of the paired key from here on, and a gate for them.
    func watchedKeyReads() -> ReplyLinkWorld.KeyReads {
        let reads = ReplyLinkWorld.KeyReads()
        pairing.items.setObserver { if $0 == "read" { reads.record(onHostQueue: false) } }
        return reads
    }

    /// Waits for `line` among the host's.
    func told(_ line: String) -> Bool { link.audits.next(where: { $0 == line }) != nil }

    /// Waits until the host has judged every reply handed to it so far: one
    /// that names no slot is judged after them.
    func drain() throws {
        let last: ReplyEvidence = ReplyFixtures.evidence(try ReplyFixtures.signed(), slot: "none")
        host.receive(last)
        #expect(link.audits.next(where: { $0 == "reply.unverified.malformedSlot" || $0 == "reply.evidence.idle" }) != nil)
        settle()
    }

    /// The host's lines of what the table made of the records handed to it.
    var judged: [String] {
        link.audits.all.filter { $0.contains(" reply.slot.unverified ") || $0.hasSuffix(" reply.slot.prepared") || $0.contains(" reply.slot.ignored.") }
    }

    /// What every row here ends with: the host judged records of slots alone
    /// whose offer's save came back saved, a reply's name was deleted by
    /// itself for such slots alone, and nothing a session or the phone wrote
    /// is in a line, a name or a file.
    func expectKept(_ note: String) {
        let published: Set<String> = Set(saved.all.map(\.hex))
        for line in judged where line.hasPrefix("slot=") {
            #expect(published.contains(String(line.dropFirst("slot=".count).prefix(32))), "\(note): \(line)")
        }
        for names in deletions where names.count == 1 {
            #expect(published.contains(String(names[0].prefix(32))) && names[0].hasSuffix("-reply"), "\(note): \(names)")
        }
        for names in asked { #expect(names.first == ReplyWire.remoteStopName && Set(names).count == names.count, "\(note): \(names)") }
        expectNoClaim(note)
    }

    /// Nothing was handed to the host and no read reply's deletion is owed.
    func expectNothingHandedOver(_ note: String) throws {
        try drain()
        let handed: [ReplyRoundLine] = roundLines.all.filter { $0 == .replyHandedOn || $0 == .notAReply }
        #expect(handed.isEmpty && judged.isEmpty, "\(note): \(handed) \(judged)")
        #expect(!deletions.contains { $0.count == 1 }, "\(note): \(deletions)")
    }
}

/// F4 replies: the reply rounds (#395), over the offer flow's world: what
/// each fetch names and when it begins, iCloud's pause, what is read before
/// each reply is handed on, the host's two doors, the read reply's deletion,
/// and what a look does after a sleep, a stop or an end. Nothing here
/// reaches a real folder, the keychain, a preference, iCloud or a process.
@Suite struct ReplyRoundsTests {
    typealias World = ReplyOfferWorld
    typealias Link = ReplyLinkWorld
    typealias Names = ReplyRecordNamesTests
    typealias Fixtures = ReplyFixtures

    static let silentCauses: [ReplyKillCause] = [.unpaired, .pairingReplaced, .pairingNotLive]
    static let step: Duration = .milliseconds(2_500)
    static let instant: Duration = .milliseconds(1)

    /// The names one round asks for: the stop's, then each slot's reply's.
    static func asking(_ slots: ReplySlotID...) -> [String] { asking(slots) }
    static func asking(_ slots: [ReplySlotID]) -> [String] {
        [ReplyWire.remoteStopName] + slots.map(\.hex).sorted().map { $0 + "-reply" }
    }

    static func ck(_ code: CKError.Code, retryAfter: Double? = nil) -> NSError { DecisionFetchScript.ck(code, retryAfter: retryAfter) }
    static func counted(_ slot: ReplySlotID, _ count: Int) -> String { ReplyLinkHostTests.counted(slot, count) }
    static func isPrepare(_ line: String) -> Bool { line.contains(#""frame":"prepare""#) }
    static func isText(_ line: String) -> Bool { line.contains(#""frame":"commit""#) }

    /// The text a session is sent once it answers `prepare`.
    static func delivered(_ session: ReplyLinkSession, _ slot: ReplySlotID) throws -> [UInt8] {
        _ = try #require(session.lines.next(where: isPrepare), "the slot took the reply")
        #expect(session.say(.ready(slot: Link.slot(slot), session: Link.claim(session.claim))))
        let line: String = try #require(session.lines.next(where: isText), "its text goes out")
        guard case .replyText(let named, let text)? = Link.frame(line) else {
            Issue.record("a text line: \(line)")
            return []
        }
        #expect(named == Link.slot(slot))
        return text.bytes
    }

    // MARK: - What one fetch names

    /// One fetch names the stop first, then the reply of every published
    /// slot, in the order of their names: with one, and with as many as the
    /// table holds. It is a fetch the reply database's check admits.
    @Test func oneFetchNamesTheStopAndEveryPublishedSlotsReply() throws {
        let world = try World()
        var slots: [ReplySlotID] = [try world.published("zz-claim-0").2]
        world.advance(Self.step)
        #expect(world.rounds == 2 && world.asked.last == Self.asking(slots), "\(world.asked)")
        for index in 1..<ReplySlotTable.maxSlots { slots.append(try world.alsoPublished("zz-claim-\(index)").2) }
        world.advance(Self.step)
        #expect(slots.count == 8 && world.asked.last == Self.asking(slots), "\(world.asked)")
        #expect(world.database.held.fetched.allSatisfy(ReplyRecordGuard.admits))
        world.expectKept("one and eight")
    }

    enum NotYet: String, CaseIterable { case saveOut, unconfirmed, failed, taken, savedWithTheFactSet, savedAfterItsEnd }

    /// No fetch names a slot before its offer's save came back saved, nor
    /// one saved with the stopped fact set or after the slot's end.
    @Test(arguments: NotYet.allCases)
    func noFetchNamesASlotBeforeItIsPublished(_ why: NotYet) throws {
        let world = try World()
        let (session, _, slot) = try world.offered("zz-claim-one")
        switch why {
        case .saveOut: break
        case .unconfirmed: world.answerSave(.unconfirmed)
        case .failed: world.answerSave(.failed)
        case .taken: world.answerSave(.taken)
        case .savedWithTheFactSet:
            world.stopped.value = true
            world.answerSave(.saved)
            world.stopped.value = false
        case .savedAfterItsEnd:
            #expect(session.say(.busy))
            _ = try #require(world.link.statuses.next())
            world.settle()
            world.answerSave(.saved)
        }
        #expect(world.publishedSlots.isEmpty)
        let there: [ReplySlotID: CKRecord] = [slot: try World.reply(slot)]
        world.advance(.seconds(3))
        for claim in ["zz-claim-two", "zz-claim-three"] {
            let (other, _) = try world.joined(claim)
            if !world.isRoundOut { world.advance(Self.step) }
            #expect(world.asked.last == Self.asking(), "\(why): \(world.asked)")
            world.answerRound(found: there)
            #expect(other.lines.next() == Link.tailRequest, "\(why): the report's own round")
        }
        try world.expectNothingHandedOver(why.rawValue)
        guard why == .saveOut else { return world.expectKept(why.rawValue) }
        world.advance(Self.step)
        world.answerSave(.saved)
        #expect(world.asked.last == Self.asking(slot), "once it is saved")
        world.answerRound(found: there)
        #expect(world.roundLines.all == [.replyHandedOn] && world.told("slot=" + slot.hex + " reply.slot.prepared"))
        world.expectKept(why.rawValue)
    }

    // MARK: - When a round begins

    /// The step is a function of the age alone.
    @Test func theStepIsReadFromTheAge() {
        let rows: [(Duration, Duration)] = [
            (.zero, .milliseconds(2_500)), (.milliseconds(119_999), .milliseconds(2_500)), (.seconds(120), .seconds(10)),
            (.milliseconds(599_999), .seconds(10)), (.seconds(600), .seconds(60)), (.seconds(100_000), .seconds(60)),
        ]
        for (age, step) in rows { #expect(ReplyRounds.interval(at: age) == step, "\(age)") }
    }

    /// The step counts from the last round's start: 2.5 s while the newest
    /// published slot was minted less than 120 s ago, 10 s from then on, and
    /// 60 s from 600 s on, each edge a millisecond apart.
    @Test(arguments: [false, true])
    func theStepChangesAtTwoAndAtTenMinutes(_ isYounger: Bool) throws {
        let world = try World()
        let (session, _) = try world.joined()
        world.answerRound()
        // The slot is minted at 0 s, or a millisecond later.
        let late: Duration = isYounger ? Self.instant : .zero
        world.advance(late)
        try world.sendTail(session)
        world.answerSave(.saved)
        world.advance(Self.step - late)
        #expect(world.rounds == 2, "at 2.5 s")
        // Held out until 117.5 s: the next begins as it comes back.
        world.advance(.seconds(115))
        world.answerRound()
        #expect(world.rounds == 3, "at 117.5 s")
        world.answerRound()
        world.advance(Self.step - Self.instant)
        #expect(world.rounds == 3)
        world.advance(Self.instant)
        #expect(world.rounds == (isYounger ? 4 : 3), "at 120 s")
        if isYounger { world.answerRound() }
        // The next comes 10 s after the last began: at 130 s, or at 127.5 s.
        let begun: Int = world.rounds
        let wait: Duration = isYounger ? .seconds(10) : .milliseconds(7_500)
        world.advance(wait - Self.instant)
        #expect(world.rounds == begun)
        world.advance(Self.instant)
        #expect(world.rounds == begun + 1, "10 s after the last")
        // Held out until 590 s.
        world.advance(.seconds(470) - wait)
        world.answerRound()
        #expect(world.rounds == begun + 2, "at 590 s")
        world.answerRound()
        world.advance(.seconds(10) - Self.instant)
        #expect(world.rounds == begun + 2)
        world.advance(Self.instant)
        #expect(world.rounds == begun + (isYounger ? 3 : 2), "at 600 s")
        guard !isYounger else { return world.expectKept("younger") }
        world.advance(.seconds(50) - Self.instant)
        #expect(world.rounds == begun + 2)
        world.advance(Self.instant)
        #expect(world.rounds == begun + 3, "60 s after the last")
        world.expectKept("older")
    }

    /// Of two published slots the newer one's age counts; when it ends, the
    /// older one's. A mint whose save is out, or was saved with the stopped
    /// fact set, moves no step.
    @Test func theNewestPublishedSlotSetsTheStep() throws {
        for isPublished in [true, false] {
            let note: String = isPublished ? "both published" : "the newer one not published"
            let world = try World()
            _ = try world.published("zz-claim-one")
            world.advance(.seconds(270))
            #expect(world.rounds == 2, "held out from 2.5 s on")
            let (newer, _) = try world.joined("zz-claim-two")
            world.answerRound()
            #expect(world.rounds == 3, "at 270 s")
            _ = try world.offer(newer)
            guard isPublished else {
                world.advance(.seconds(10) - Self.instant)
                #expect(world.rounds == 3, "\(note): its save is out")
                world.advance(Self.instant)
                #expect(world.rounds == 4, "\(note): 10 s after the last")
                world.answerRound()
                world.stopped.value = true
                world.answerSave(.saved, 1)
                world.stopped.value = false
                #expect(world.lines.all.last == .stopInForce)
                world.advance(.seconds(10) - Self.instant)
                #expect(world.rounds == 4, "\(note): saved with the fact set")
                world.advance(Self.instant)
                #expect(world.rounds == 5)
                world.expectKept(note)
                continue
            }
            world.answerSave(.saved, 1)
            world.advance(Self.step)
            #expect(world.rounds == 4, "at 272.5 s, held out until 300 s")
            world.advance(.milliseconds(27_500))
            world.answerRound()
            #expect(world.rounds == 5)
            world.answerRound()
            world.advance(Self.step - Self.instant)
            #expect(world.rounds == 5)
            world.advance(Self.instant)
            #expect(world.rounds == 6, "300 s and 30 s old: 2.5 s")
            world.answerRound()
            #expect(newer.say(.busy))
            _ = try #require(world.link.statuses.next())
            world.settle()
            world.advance(.seconds(10) - Self.instant)
            #expect(world.rounds == 6, "the newer one ended: not after 2.5 s")
            world.advance(Self.instant)
            #expect(world.rounds == 7, "10 s after the last")
            world.expectKept(note)
        }
    }

    /// One round is out at a time, and the reports and the replies share it:
    /// one begun for a report names every published slot's reply; one begun
    /// by the cadence serves every report that came before it, and none that
    /// came later.
    @Test func theReportsAndTheRepliesShareOneRound() throws {
        let world = try World()
        let (_, _, slot) = try world.published("zz-claim-one")
        world.advance(.seconds(1))
        let (second, _) = try world.joined("zz-claim-two")
        #expect(world.rounds == 1)
        world.advance(.milliseconds(1_500))
        #expect(world.rounds == 2 && world.asked.last == Self.asking(slot), "one round for both")
        let (third, _) = try world.joined("zz-claim-three")
        world.advance(.seconds(60))
        #expect(world.rounds == 2, "none while one is out")
        world.answerRound(found: [slot: try World.reply(slot)])
        #expect(second.lines.next() == Link.tailRequest && world.roundLines.all == [.replyHandedOn], "both served")
        #expect(third.lines.all.isEmpty && world.rounds == 3, "the later report waits for its own")
        world.answerRound()
        #expect(third.lines.next() == Link.tailRequest)
        world.expectKept("one round for both")
    }

    /// A report that comes while the next look is asked for a later time
    /// brings it forward, to 2.5 s after the last round began and no sooner;
    /// the later pass then begins nothing by itself.
    @Test func aReportBringsTheNextLookForward() throws {
        let world = try World()
        let (_, _, slot) = try world.published("zz-claim-one")
        world.advance(.seconds(130))
        world.answerRound()
        #expect(world.rounds == 3, "at 130 s")
        world.answerRound()
        world.advance(.seconds(1))
        let (second, _) = try world.joined("zz-claim-two")
        world.advance(.milliseconds(1_500) - Self.instant)
        #expect(world.rounds == 3, "not sooner")
        world.advance(Self.instant)
        #expect(world.rounds == 4 && world.asked.last == Self.asking(slot))
        world.answerRound()
        #expect(second.lines.next() == Link.tailRequest)
        world.advance(.seconds(10) - Self.instant)
        #expect(world.rounds == 4, "the pass asked for at 140 s begins nothing")
        world.advance(Self.instant)
        #expect(world.rounds == 5, "10 s after the last")
        world.expectKept("brought forward")
    }

    /// The looks for an offer's reply begin as its save comes back saved,
    /// with no report waiting: at once when the last round began 2.5 s ago
    /// or longer, else when that time is up.
    @Test func aPublicationBeginsTheLooks() throws {
        for (saved, first) in [(3_000, 3_000), (2_500, 2_500), (1_000, 2_500)] {
            let world = try World()
            let (_, _, slot) = try world.offered()
            world.advance(.milliseconds(saved))
            #expect(world.rounds == 1 && world.time.waiting > 0, "no look while the save is out")
            world.answerSave(.saved)
            if first > saved {
                #expect(world.rounds == 1)
                world.advance(.milliseconds(first - saved) - Self.instant)
                #expect(world.rounds == 1, "\(saved) ms: not sooner")
                world.advance(Self.instant)
            }
            #expect(world.rounds == 2 && world.asked.last == Self.asking(slot), "\(saved) ms: \(world.asked)")
            world.expectKept("\(saved) ms")
        }
    }

    /// A pass that comes an hour late makes one look, and the next round
    /// begins a whole step after that one: nothing is made up for the hour.
    /// A pass that comes early begins none and asks again.
    @Test func aPassThatComesLateMakesOneLook() throws {
        let world = try World()
        let (_, _, slot) = try world.published()
        world.sleep(.seconds(3_600))
        world.advance(.zero)
        #expect(world.rounds == 2 && world.asked.last == Self.asking(slot), "one look")
        world.answerRound()
        world.advance(.seconds(60) - Self.instant)
        #expect(world.rounds == 2, "nothing is made up for")
        world.advance(Self.instant)
        #expect(world.rounds == 3, "a whole step after the last")

        let early = try World()
        _ = try early.published()
        // The tail's own pass is over; the names' last deletion is far off.
        early.advance(.seconds(2))
        for _ in 0..<3 {
            early.time.early()
            early.settle()
            #expect(early.rounds == 1, "begins none")
        }
        early.advance(.milliseconds(500) - Self.instant)
        #expect(early.rounds == 1)
        early.advance(Self.instant)
        #expect(early.rounds == 2, "and asks again")
        early.expectKept("early")
    }

    /// With no published slot and no report waiting there is no look and no
    /// pass is asked for: at the start, once the last slot ended, and once
    /// Replies ended.
    @Test func withNothingToLookForNoLookIsAskedFor() throws {
        let idle = try World()
        idle.advance(.seconds(3_600))
        #expect(idle.rounds == 0 && idle.time.waiting == 0)
        for isOff in [false, true] {
            let world = try World()
            let (session, _, slot) = try world.published()
            world.advance(Self.step)
            world.answerRound()
            #expect(world.rounds == 2)
            if isOff { world.stop(.repliesOff) } else { #expect(session.say(.busy)) }
            _ = try #require(world.link.statuses.next())
            world.settle()
            #expect(world.publishedSlots.isEmpty)
            world.confirmLastDeletion()
            world.advance(Self.step)
            #expect(world.rounds == 2 && world.time.waiting == 1, "the last deletion's pass alone")
            world.advance(.seconds(World.life + 600))
            #expect(world.deletions == [Names.offerAndReply(slot), Names.allThree(slot)], "\(world.deletions)")
            world.confirmLastDeletion()
            #expect(world.rounds == 2 && world.time.waiting == 0, "nothing more")
            world.expectKept("nothing to look for")
        }
    }

    // MARK: - iCloud's pause

    enum Asked: String, CaseIterable { case onTheBatch, onTheRecord, onTheStop }

    /// A retry-after, on the batch's error, on a record's own or on the
    /// stop's: no fetch begins before it is over, counted from the round's
    /// return; the first look at or after its end begins one. A fraction is
    /// rounded up, more than a minute or no finite number is a minute, a
    /// negative one is none.
    @Test(arguments: Asked.allCases)
    func noFetchBeginsInsideICloudsPause(_ asked: Asked) throws {
        // The round comes back 1.9 s after it began, so its pause of a
        // second ends 2.9 s after, and one of a minute 61.9 s after.
        let rows: [(Double, Int)] = [(0.5, 5_000), (60, 62_500), (61, 62_500), (.infinity, 62_500), (.nan, 62_500), (-5, 2_500)]
        for (seconds, first) in rows {
            let note = "\(asked), \(seconds)"
            let world = try World()
            let (_, _, slot) = try world.published()
            world.advance(Self.step)
            world.advance(.milliseconds(1_900))
            let error: NSError = Self.ck(.requestRateLimited, retryAfter: seconds)
            switch asked {
            case .onTheBatch: world.answerRound(batch: .batchFailed(error))
            case .onTheRecord: world.answerRound(errors: [slot: error])
            case .onTheStop: world.answerRound(.failed(error))
            }
            let line: [ReplyRoundLine] = seconds < 0 ? [] : [.paused]
            #expect(world.roundLines.all == line, "\(note)")
            world.advance(.milliseconds(first - 1_900) - Self.instant)
            #expect(world.rounds == 2, "\(note): not before its end")
            world.advance(Self.instant)
            #expect(world.rounds == 3 && world.asked.last == Self.asking(slot), "\(note): the first look after it")
            world.expectKept(note)
        }
    }

    /// The time asleep counts for a pause.
    @Test func aPauseCountsTheTimeAsleep() throws {
        let world = try World()
        _ = try world.published()
        world.advance(Self.step)
        world.answerRound(batch: .batchFailed(Self.ck(.requestRateLimited, retryAfter: 60)))
        world.sleep(.seconds(60) - Self.instant)
        world.advance(.zero)
        #expect(world.rounds == 2)
        world.advance(Self.step)
        #expect(world.rounds == 3)
        world.expectKept("asleep")
    }

    enum Returned: String, CaseIterable { case underAMovedCount, stopped, unreached }

    /// The pause is taken in whatever the round's answer is worth, and holds
    /// a waiting report's round too: the report waits, and the pause does
    /// not end it.
    @Test(arguments: Returned.allCases)
    func aPauseIsTakenInWhateverTheRoundReads(_ returned: Returned) throws {
        let world = try World()
        _ = try world.published("zz-claim-one")
        world.advance(Self.step)
        let pause: DecisionFetchScript.Step = .batchFailed(Self.ck(.requestRateLimited, retryAfter: 30))
        if returned == .underAMovedCount {
            world.stop(.unpaired)
            #expect(world.host.start())
        }
        let (second, _) = try world.joined("zz-claim-two")
        switch returned {
        case .underAMovedCount: world.answerRound(batch: pause)
        case .stopped:
            world.answerRound(.stopped, batch: pause)
            #expect(world.founds.all.count == 1)
            world.stopped.value = false
        case .unreached: world.answerRound(.silent, batch: pause)
        }
        #expect(world.roundLines.all == [.paused])
        world.advance(.seconds(30) - Self.instant)
        // AMENDED (#429, deliberate): a look that did not read the stop has its
        // line; the second report came after it began (was: no line).
        let told: [ReplyOfferLine] = returned == .unreached ? [.published, .lookUnread] : [.published]
        #expect(world.rounds == 2 && world.lines.all == told, "it waits: \(world.lines.all)")
        world.advance(Self.instant)
        #expect(world.rounds == 3, "\(returned)")
        world.answerRound()
        #expect(second.lines.next() == Link.tailRequest, "\(returned)")
        world.expectKept(returned.rawValue)
    }

    /// Inside a pause a look still reads the count of every stop and the
    /// stopped fact: a waiting report is ended by either at the next one.
    @Test func aLookInsideAPauseEndsTheReportsAStopOvertook() throws {
        for isFact in [false, true] {
            let world = try World()
            _ = try world.published("zz-claim-one")
            world.advance(Self.step)
            _ = try world.joined("zz-claim-two")
            world.answerRound(batch: .batchFailed(Self.ck(.requestRateLimited, retryAfter: 60)))
            if isFact { world.stopped.value = true } else { world.stop(.unpaired) }
            #expect(world.lines.all == [.published])
            world.advance(Self.step)
            #expect(world.lines.all == [.published, isFact ? .stopInForce : .overtaken], "\(world.lines.all)")
            #expect(world.rounds == 2 && world.publishedSlots.isEmpty == !isFact)
            world.expectKept("inside a pause")
        }
    }

    // MARK: - A stop, before a round

    /// A slot of an earlier run is marked ended and its offer's and its
    /// reply's names are deleted, inside iCloud's pause too: no fetch names
    /// it, and no status is written for a cause that asks for none.
    @Test(arguments: silentCauses, [false, true])
    func noFetchNamesASlotOfAnEarlierRun(_ cause: ReplyKillCause, isPaused: Bool) throws {
        let world = try World()
        let (_, _, slot) = try world.published("zz-claim-one")
        world.advance(Self.step)
        if isPaused { world.answerRound(batch: .batchFailed(Self.ck(.requestRateLimited, retryAfter: 60))) } else { world.answerRound() }
        world.stop(cause)
        #expect(world.host.start())
        #expect(world.publishedSlots == [slot], "vacuity: it is held")
        world.advance(Self.step)
        #expect(world.deletions == [Names.offerAndReply(slot)] && world.publishedSlots.isEmpty)
        #expect(world.rounds == 2, "no fetch for it")
        let (second, _) = try world.joined("zz-claim-two")
        world.advance(.seconds(62))
        #expect(world.rounds == 3 && world.asked.last == Self.asking(), "\(world.asked)")
        world.answerRound()
        #expect(second.lines.next() == Link.tailRequest)
        #expect(world.statuses.isEmpty && world.deskLines.all.isEmpty)
        world.expectKept("\(cause)")
    }

    /// With the stopped fact set nothing is fetched: each waiting report ends
    /// with one closed code, and the looks go on by the cadence. Once it is
    /// cleared the next one begins a round.
    @Test func noRoundBeginsUnderTheStoppedFact() throws {
        let world = try World()
        let (_, _, slot) = try world.published("zz-claim-one")
        world.stopped.value = true
        _ = try world.joined("zz-claim-two")
        world.advance(.seconds(60))
        #expect(world.rounds == 1 && world.lines.all == [.published, .stopInForce], "\(world.lines.all)")
        #expect(world.publishedSlots == [slot] && world.founds.all.isEmpty)
        world.stopped.value = false
        world.advance(Self.step)
        #expect(world.rounds == 2 && world.asked.last == Self.asking(slot))
        world.expectKept("the stopped fact")
    }

    /// Over the real approvals toggle and its real stop gate: a look for a
    /// reply finds the stop and runs the one handler, and both switches end;
    /// the valid reply beside it is not handed on. After the owner's re-arm
    /// and a new start the looks go on, and the flag and both switches stay
    /// as the re-arm left them.
    @MainActor
    @Test func afterARearmTheFlagAndBothSwitchesStay() async throws {
        let (approvals, _, gate) = try RepliesStopTests.joined(stopped: false)
        let toggle: RemoteApprovalsController = approvals.controller
        let wired = try WiredOfferWorld()
        wired.stop = toggle.stopForOffers
        wired.readStopped = { toggle.stopInForce }
        toggle.join(wired.controller)
        toggle.setEnabled(true)
        await wired.turnOn()
        let world: World = wired.offers
        let (_, _, slot) = try world.published("zz-claim-one")
        world.advance(Self.step)
        world.answerRound(.stopped, found: [slot: try World.reply(slot)])
        await wired.spin { wired.controller.phase == .off }
        #expect(world.founds.all.count == 1 && gate.isStopped && toggle.phase == .off)
        #expect(world.roundLines.all.isEmpty && wired.lines.last == .ended(.remoteStop), "\(wired.lines)")
        toggle.setEnabled(true)
        await RepliesStopTests.confirmGone(approvals)
        await wired.turnOn()
        let writes: [Bool] = wired.writes
        world.advance(Self.step)
        let (_, _, next) = try world.published("zz-claim-two")
        for _ in 0..<3 {
            world.advance(Self.step)
            #expect(world.asked.last == Self.asking(next))
            world.answerRound()
        }
        await wired.settle()
        #expect(world.founds.all.count == 1 && !gate.isStopped)
        #expect(wired.controller.phase == .on && wired.writes == writes && toggle.phase != .off)
        world.expectKept("after a re-arm")
        wired.controller.shutdown()
        toggle.shutdown()
    }

    // MARK: - What a round brought back

    /// No record under a reply's name, or an error there: nothing is handed
    /// on and nothing deleted, and the next round asks for it again.
    @Test func aNameWithNoRecordStaysDue() throws {
        for error in [Self.ck(.unknownItem), Self.ck(.networkFailure), Self.ck(.permissionFailure), Self.ck(.zoneNotFound)] {
            let world = try World()
            let (_, _, slot) = try world.published()
            world.advance(Self.step)
            world.answerRound(errors: [slot: error])
            try world.expectNothingHandedOver("\(error.code)")
            #expect(world.deletions.isEmpty && world.publishedSlots == [slot])
            world.advance(Self.step)
            #expect(world.rounds == 3 && world.asked.last == Self.asking(slot), "\(error.code)")
            world.expectKept("\(error.code)")
        }
    }

    /// A stop found beside a valid reply: what a found stop runs is run once,
    /// and the reply is not handed on. A report the same round was for is
    /// ended, so nothing is minted from it.
    @Test func aStopFoundBesideAReplyHandsNothingOn() throws {
        let world = try World()
        let (_, _, slot) = try world.published("zz-claim-one")
        world.advance(.seconds(1))
        let (second, _) = try world.joined("zz-claim-two")
        world.advance(.milliseconds(1_500))
        world.answerRound(.stopped, found: [slot: try World.reply(slot)])
        #expect(world.founds.all.count == 1 && world.lines.all == [.published, .stopThere], "\(world.lines.all)")
        #expect(second.lines.all.isEmpty && world.minted.all.count == 1)
        try world.expectNothingHandedOver("a stop found")
        world.advance(.seconds(60))
        #expect(world.rounds == 2 && world.founds.all.count == 1)
        world.expectKept("a stop found")
    }

    enum Unreached: String, CaseIterable { case itsOwnError, itsOwnRefusal, noResult, noResultAndTheBatchFailed, theFetchRefused }

    /// The stop unread beside a valid reply, in each way: nothing a found
    /// stop runs is run, no slot ends and nothing is handed on; the next
    /// round begins by the cadence.
    @Test(arguments: Unreached.allCases)
    func aStopNotReadHandsNothingOn(_ way: Unreached) throws {
        let world = try World()
        let (_, _, slot) = try world.published()
        world.advance(Self.step)
        let found: [ReplySlotID: CKRecord] = [slot: try World.reply(slot)]
        switch way {
        case .itsOwnError: world.answerRound(.failed(Self.ck(.networkFailure)), found: found)
        case .itsOwnRefusal: world.answerRound(.failed(Self.ck(.permissionFailure)), found: found)
        case .noResult: world.answerRound(.silent, found: found)
        case .noResultAndTheBatchFailed: world.answerRound(.silent, found: found, batch: .batchFailed(Self.ck(.partialFailure)))
        case .theFetchRefused: world.answerRound(.silent, batch: .batchFailed(Self.ck(.invalidArguments)))
        }
        try world.expectNothingHandedOver(way.rawValue)
        #expect(world.founds.all.isEmpty && world.publishedSlots == [slot] && world.ends.isEmpty)
        world.advance(Self.step - Self.instant)
        #expect(world.rounds == 2)
        world.advance(Self.instant)
        #expect(world.rounds == 3 && world.asked.last == Self.asking(slot))
        world.expectKept(way.rawValue)
    }

    /// The stop's answer and the batch's, for each way of a stop not read.
    static func unread(_ way: Unreached) -> (stop: DecisionFetchScript.StopAnswer, batch: DecisionFetchScript.Step) {
        switch way {
        case .itsOwnError: (.failed(ck(.networkFailure)), .batchSucceeded)
        case .itsOwnRefusal: (.failed(ck(.permissionFailure)), .batchSucceeded)
        case .noResult: (.silent, .batchSucceeded)
        case .noResultAndTheBatchFailed: (.silent, .batchFailed(ck(.partialFailure)))
        case .theFetchRefused: (.silent, .batchFailed(ck(.invalidArguments)))
        }
    }

    /// A look that did not read the stop, with no try waiting for it, is told
    /// once, by one code. The line changes nothing: no reply is handed on,
    /// what a found stop runs is not run, and no try begins. The next look
    /// begins by the cadence, and one that again does not read the stop is
    /// told again; one that reads it is not told.
    @Test(arguments: Unreached.allCases)
    func aLookThatDoesNotReadTheStopIsOneLine(_ way: Unreached) throws {
        let world = try World()
        let (_, _, slot) = try world.published()
        let found: [ReplySlotID: CKRecord] = way == .theFetchRefused ? [:] : [slot: try World.reply(slot)]
        let (stop, batch) = Self.unread(way)
        var lines: [ReplyOfferLine] = [.published]
        for look in 2...4 {
            world.advance(Self.step - Self.instant)
            #expect(world.rounds == look - 1, "\(way): not sooner")
            world.advance(Self.instant)
            #expect(world.rounds == look && world.asked.last == Self.asking(slot), "\(way): look \(look)")
            world.answerRound(stop, found: found, batch: batch)
            lines.append(.lookUnread)
            #expect(world.lines.all == lines, "\(way): \(world.lines.all)")
            #expect(world.reportsKept == 0 && world.founds.all.isEmpty && world.publishedSlots == [slot], "\(way)")
        }
        try world.expectNothingHandedOver(way.rawValue)
        #expect(world.roundLines.all.isEmpty && world.doorCalls == 1 && world.ends.isEmpty, "\(way): \(world.roundLines.all)")
        world.advance(Self.step)
        world.answerRound()
        #expect(world.rounds == 5 && world.lines.all == lines, "a look that reads it: \(world.lines.all)")
        world.expectKept(way.rawValue)
    }

    /// Whom a look that did not read the stop served: a try that waited for it
    /// ends with its own code and the look has none. One on the ladder, in its
    /// spacing or begun after the look began is not served: the look has its
    /// line, and that try goes on. Under a count of stops that moved the
    /// answer is not looked at. With iCloud's pause both lines are told.
    @Test func aLookThatServedATryHasNoLineOfItsOwn() throws {
        // A try waits for the look.
        let served = try World()
        _ = try served.published("zz-claim-one")
        _ = try served.joined("zz-claim-two")
        served.advance(Self.step)
        served.answerRound(World.unread)
        #expect(served.rounds == 2 && served.lines.all == [.published, .stopUnread], "\(served.lines.all)")
        // It is on the ladder now.
        served.advance(Self.step)
        served.answerRound(World.unread)
        let ladder: [ReplyOfferLine] = [.published, .stopUnread, .lookUnread]
        #expect(served.rounds == 3 && served.lines.all == ladder && served.reportsKept == 1, "\(served.lines.all)")
        // Its next try begins at its own time, 30 s after the last ended.
        served.advance(.milliseconds(27_499))
        let out: Int = served.rounds
        if served.isRoundOut { served.answerRound() }
        #expect(out == 4 && served.lines.all == ladder && served.sessions.all[1].lines.all.isEmpty, "\(out) \(served.lines.all)")

        // One in its spacing, and one begun after the look began.
        let other = try World()
        _ = try other.published("zz-claim-one")
        let (spaced, _, _) = try other.alsoPublished("zz-claim-two")
        #expect(spaced.say(.turnEnd(session: Link.claim(spaced.claim))))
        #expect(other.link.idles.next() != nil)
        other.advance(Self.step)
        let looks = other.rounds
        #expect(other.isRoundOut && other.reportsKept == 1)
        _ = try other.joined("zz-claim-three")
        let pause: DecisionFetchScript.Step = .batchFailed(Self.ck(.requestRateLimited, retryAfter: 5))
        other.answerRound(.silent, batch: pause)
        let told: [ReplyOfferLine] = [.published, .published, .lookUnread]
        #expect(other.lines.all == told && other.roundLines.all == [.paused], "\(other.lines.all)")
        #expect(other.reportsKept == 2 && other.rounds == looks, "both go on")
        other.advance(.seconds(5))
        #expect(other.rounds == looks + 1)

        // A stop asked while the look was out, and a stop found.
        let moved = try World()
        _ = try moved.published()
        moved.advance(Self.step)
        moved.stop(.repliesOff)
        moved.answerRound(World.unread)
        #expect(moved.rounds == 2 && moved.lines.all == [.published], "\(moved.lines.all)")
        let there = try World()
        _ = try there.published()
        there.advance(Self.step)
        there.answerRound(.stopped)
        #expect(there.founds.all.count == 1 && there.lines.all == [.published], "\(there.lines.all)")
    }

    /// One round's answer to `slots`' replies, made apart from the flow's own
    /// fetch: the operation that made it, and it.
    static func answer(_ found: [(ReplySlotID, CKRecord)]) throws -> (CKFetchRecordsOperation, ReplyRoundAnswer) {
        try ReplyRecordGuardTests.answer(found.map(\.0), found.enumerated().map { .record($0.offset + 1, $0.element.1) })
    }

    /// No reply is handed on from a round of an earlier run, no report goes on
    /// from it, and its answer holds nothing as that turn ends. The earlier
    /// run's slot is marked ended in that turn.
    @Test(arguments: [StopPresence.absent, .stopped, .unreached])
    func aRoundOfAnEarlierRunHandsNothingOn(_ stop: StopPresence) throws {
        for cause in [ReplyKillCause.repliesOff] + Self.silentCauses {
            let note = "\(stop), \(cause)"
            let world = try World()
            let (_, _, slot) = try world.published("zz-claim-one")
            world.advance(.seconds(1))
            let (second, _) = try world.joined("zz-claim-two")
            world.advance(.milliseconds(1_500))
            #expect(world.rounds == 2)
            world.stop(cause)
            #expect(world.host.start())
            let (operation, answer) = try Self.answer([(slot, try World.reply(slot))])
            #expect(answer.held == 2, "vacuity: it holds the reply")
            let published: [ReplySlotID] = world.queue.sync {
                world.flow.cameBack(stop, .zero, answer)
                #expect(answer.held == 0, "\(note)")
                return world.flow.published
            }
            #expect(published.isEmpty, "\(note)")
            world.settle()
            #expect(world.founds.all.isEmpty && world.lines.all == [.published, .overtaken], "\(note): \(world.lines.all)")
            #expect(second.lines.all.isEmpty && world.minted.all.count == 1, "\(note)")
            try world.expectNothingHandedOver(note)
            #expect(world.deletions == [Names.offerAndReply(slot)], "\(note): \(world.deletions)")
            world.expectKept(note)
            withExtendedLifetime(operation) {}
        }
    }

    /// Two replies in one round, and a stop once the first was handed on: the
    /// count of every stop and the stopped fact are read before each. The
    /// second is not handed to either door and its own deletion is not owed;
    /// the first one's is. Under a moved count both slots are marked ended
    /// before the turn ends.
    @Test(arguments: [false, true], [false, true])
    func aStopBetweenTwoRepliesHoldsTheSecond(isFact: Bool, isMalformed: Bool) throws {
        let note = (isFact ? "the fact" : "the count") + (isMalformed ? ", malformed" : "")
        let world = try World()
        var slots: [ReplySlotID] = [try world.published("zz-claim-one").2]
        slots.append(try world.alsoPublished("zz-claim-two").2)
        slots.sort { $0.hex < $1.hex }
        world.advance(Self.step)
        #expect(world.asked.last == Self.asking(slots))
        world.database.onDeletion.next { if isFact { world.stopped.value = true } else { world.host.kill(.unpaired) } }
        let second: CKRecord = isMalformed ? World.malformed(slots[1]) : try World.reply(slots[1])
        let (operation, answer) = try Self.answer([(slots[0], try World.reply(slots[0])), (slots[1], second)])
        let published: [ReplySlotID] = world.queue.sync {
            world.flow.cameBack(.absent, .zero, answer)
            #expect(answer.held == 0, "\(note)")
            return world.flow.published
        }
        #expect(published == (isFact ? slots : []), "\(note)")
        #expect(world.roundLines.all == [.replyHandedOn, isFact ? .stopInForce : .overtaken], "\(note): \(world.roundLines.all)")
        try world.drain()
        #expect(!world.judged.contains { $0.contains(slots[1].hex) }, "\(note): \(world.judged)")
        var expected: [[String]] = [Names.reply(slots[0])]
        #expect(world.deletions == expected, "\(note): \(world.deletions)")
        world.confirmLastDeletion()
        if !isFact {
            expected.append(Names.offerAndReply(slots[0]))
            #expect(world.deletions == expected, "\(note): \(world.deletions)")
            world.confirmLastDeletion()
            expected.append(Names.offerAndReply(slots[1]))
        }
        #expect(world.deletions == expected, "\(note): \(world.deletions)")
        world.expectKept(note)
        withExtendedLifetime(operation) {}
    }

    /// A slot that ended while the round was out: its record is not read and
    /// nothing is handed on.
    @Test func aSlotThatEndedMeanwhileIsNotAskedOfTheAnswer() throws {
        let world = try World()
        let (session, _, slot) = try world.published()
        world.advance(Self.step)
        #expect(session.say(.busy))
        _ = try #require(world.link.statuses.next())
        world.settle()
        let (operation, answer) = try Self.answer([(slot, try World.reply(slot))])
        world.on { $0.cameBack(.absent, .zero, answer) }
        try world.expectNothingHandedOver("it ended")
        #expect(answer.held == 0 && world.deletions == [Names.offerAndReply(slot)])
        world.expectKept("it ended")
        withExtendedLifetime(operation) {}
    }

    /// An answer that holds a valid reply under a published slot's name the
    /// round did not ask for: it is not handed on, and nothing is told of it.
    @Test func aReplyNotAskedForIsNotHandedOn() throws {
        let world = try World()
        var slots: [ReplySlotID] = [try world.published("zz-claim-one").2]
        slots.append(try world.alsoPublished("zz-claim-two").2)
        slots.sort { $0.hex < $1.hex }
        world.advance(Self.step)
        world.answerRound(found: [slots[0]: try World.forged(slots[0])])
        #expect(world.told(Self.counted(slots[0], 1)))
        world.advance(Self.step)
        #expect(world.asked.last == Self.asking(slots[1]) && world.publishedSlots == slots, "the first one's name is held back")
        let round: CKFetchRecordsOperation = try #require(world.database.held.fetched.last)
        for slot in [slots[0], Fixtures.otherSlotID] {
            let id: CKRecord.ID = try #require(CloudKitReplyRecords.replyRecordID(of: slot))
            round.perRecordResultBlock?(id, .success(try World.reply(slot)))
        }
        world.answerRound()
        try world.drain()
        #expect(world.roundLines.all == [.replyHandedOn], "the first round's alone")
        #expect(world.judged == [Self.counted(slots[0], 1)], "\(world.judged)")
        #expect(world.deletions == [Names.reply(slots[0])])
        world.expectKept("not asked for")
    }

    /// A record handed back under the asked name whose own ID is another
    /// slot's: a record that is no reply, told for the asked slot, once. It
    /// is not handed on as the other slot's.
    @Test func aRecordOfAnotherSlotIsNoReplyOfTheAskedOne() throws {
        let world = try World()
        let (one, _, first) = try world.published("zz-claim-one")
        let (two, _, second) = try world.alsoPublished("zz-claim-two")
        world.advance(Self.step)
        world.answerRound(found: [first: try World.reply(second)])
        #expect(world.told(Self.counted(first, 1)))
        try world.drain()
        #expect(world.roundLines.all == [.notAReply])
        #expect(world.judged == [Self.counted(first, 1)], "\(world.judged)")
        #expect(!(one.lines.all + two.lines.all).contains(where: Self.isPrepare))
        #expect(world.deletions == [Names.reply(first)])
        world.expectKept("another slot's")
    }

    // MARK: - To the session

    /// A reply that passes every check, whole: one hand-over, `prepare` with
    /// the digest alone, `ready`, then the text once, byte for byte what the
    /// phone signed; and its record is deleted.
    @Test func aReplyThatPassesReachesItsSessionOnce() throws {
        let world = try World()
        let (session, _, slot) = try world.published()
        world.advance(Self.step)
        world.answerRound(found: [slot: try World.reply(slot)])
        #expect(world.roundLines.all == [.replyHandedOn])
        #expect(world.deletions == [Names.reply(slot)])
        let text: [UInt8] = try Self.delivered(session, slot)
        #expect(text == World.replyText, "byte for byte")
        let prepares: [String] = session.lines.all.filter(Self.isPrepare)
        guard case .prepare(let named, let digest)? = prepares.first.flatMap(Link.frame) else {
            Issue.record("a prepare line: \(prepares)")
            return
        }
        #expect(named == Link.slot(slot) && digest.bytes == Array(SHA256.hash(data: World.replyText)))
        #expect(!prepares[0].contains(ApprovalSigning.base64URL(World.replyText)), "the digest alone")
        #expect(session.say(.result(slot: Link.slot(slot), dropped: nil)))
        let status: Link.Status = try #require(world.link.statuses.next())
        #expect(status == Link.Status(slot: slot, code: .delivered, reply: digest.bytes))
        world.settle()
        world.confirmLastDeletion()
        #expect(world.deletions == [Names.reply(slot), Names.offerAndReply(slot)], "\(world.deletions)")
        world.advance(.seconds(60))
        #expect(prepares.count == 1 && session.lines.all.filter(Self.isText).count == 1, "once")
        #expect(world.rounds == 2, "nothing more is looked for")
        world.expectKept("a reply that passes")
    }

    /// Two links, two slots, two replies in one round: each text reaches its
    /// own slot's link alone.
    @Test func eachReplyReachesItsOwnSlotsLinkAlone() throws {
        let world = try World()
        let (one, _, first) = try world.published("zz-claim-one")
        let (two, _, second) = try world.alsoPublished("zz-claim-two")
        world.advance(Self.step)
        let texts: [ReplySlotID: [UInt8]] = [first: Array("zz for the first".utf8), second: Array("zz for the second".utf8)]
        world.answerRound(found: try Dictionary(uniqueKeysWithValues: texts.map { ($0.key, try World.reply($0.key, text: $0.value)) }))
        #expect(world.roundLines.all == [.replyHandedOn, .replyHandedOn])
        for (session, slot) in [(one, first), (two, second)] {
            #expect(try Self.delivered(session, slot) == texts[slot])
        }
        world.settle()
        for session in [one, two] { #expect(session.lines.all.filter(Self.isText).count == 1) }
        world.expectKept("two links")
    }

    /// Each reason the verifier has to refuse a reply, met by a record:
    /// nothing is written to a link and the record is deleted. For five of
    /// the ten the reading of the record refuses it first; handed in as
    /// evidence, the verifier refuses each of those too, by its closed code.
    @Test(arguments: ReplyUnverifiedReason.allCases)
    func aReplyTheVerifierRefusesIsNotWrittenToALink(_ reason: ReplyUnverifiedReason) throws {
        let world = try World()
        let (session, _, slot) = try world.published()
        world.advance(Self.step)
        let good: ReplyEvidence = try World.signed(slot)
        var evidence: ReplyEvidence = good
        var isReadFirst = true
        var line: String = Self.counted(slot, 1)
        switch reason {
        case .noPairedKey:
            world.pairing.items.setReadAnswer(.notFound)
            isReadFirst = false
        case .unknownKind: evidence = Fixtures.evidence(good, kind: "idle")
        case .decidedOutOfRange: evidence = Fixtures.evidence(good, decided: Date(timeIntervalSince1970: -1))
        case .fractionalDecided: evidence = Fixtures.evidence(good, decided: Date(timeIntervalSince1970: 1_800_000_000.5))
        case .signatureLength: evidence = Fixtures.evidence(good, signature: Data(count: 63))
        case .wrongWireVersion:
            evidence = Fixtures.evidence(good, wireVersion: 2)
            isReadFirst = false
        case .malformedSlot: evidence = Fixtures.evidence(good, slot: String(repeating: "0", count: 32))
        case .noOpenSlot:
            // The slot ends at the host inside the turn that hands it on.
            world.onFact.next {
                #expect(session.say(.busy))
                #expect(world.link.statuses.next() != nil)
            }
            isReadFirst = false
            line = "reply.slot.ignored.noSlot"
        case .textRefused:
            evidence = try World.signed(slot, text: Array("/clear".utf8))
            isReadFirst = false
        case .signatureInvalid:
            evidence = Fixtures.evidence(good, signature: Data(repeating: 1, count: 64))
            isReadFirst = false
        }
        let record: CKRecord = World.record(evidence)
        #expect((CloudKitReplyRecordTests.fault(record) != nil) == isReadFirst, "vacuity: \(reason)")
        world.answerRound(found: [slot: record])
        if !isReadFirst { #expect(world.told("reply.unverified." + reason.rawValue), "\(world.link.audits.all)") }
        #expect(world.told(line), "\(world.link.audits.all)")
        #expect(world.roundLines.all == [isReadFirst ? .notAReply : .replyHandedOn])
        #expect(world.deletions == [Names.reply(slot)], "\(world.deletions)")
        if isReadFirst {
            world.host.receive(evidence)
            #expect(world.told("reply.unverified." + reason.rawValue))
        }
        world.settle()
        #expect(!session.lines.all.contains(where: Self.isPrepare), "nothing written to a link")
        world.pairing.items.setReadAnswer(nil)
        world.expectKept(reason.rawValue)
    }

    /// Each fault of a record that does not read as a reply, under the asked
    /// name: the host's other door once, no key read, and the record deleted.
    @Test(arguments: ReplyRecordFault.allCases)
    func aRecordThatIsNoReplyIsToldOnceAndDeleted(_ fault: ReplyRecordFault) throws {
        typealias Records = CloudKitReplyRecordTests
        let world = try World()
        let (session, _, slot) = try world.published()
        world.advance(Self.step)
        let name: String = slot.hex + "-reply"
        let record: CKRecord = switch fault {
        case .wrongRecordType: Records.replyRecord(name: name, recordType: ReplyWire.RecordType.offer.rawValue)
        case .wrongZone: Records.replyRecord(name: name, zone: CKRecordZone.default().zoneID)
        case .wrongRecordName: Records.replyRecord(name: slot.hex)
        case .unknownField: Records.replyRecord(name: name) { $0["note"] = "x" as NSString }
        case .unencryptedField: Records.replyRecord(name: name) {
            $0.encryptedValues["kind"] = nil
            $0["kind"] = "text" as NSString
        }
        case .misplacedField: Records.replyRecord(name: name) {
            $0["wireVersion"] = nil
            $0.encryptedValues["wireVersion"] = 1 as NSNumber
        }
        case .missingField: Records.replyRecord(name: name) { $0["decided"] = nil }
        case .malformedWireVersion: Records.replyRecord(name: name) { $0["wireVersion"] = "1" as NSString }
        case .malformedDecided: Records.replyRecord(name: name) { $0["decided"] = 1 as NSNumber }
        case .unknownKind: Records.replyRecord(name: name) { $0.encryptedValues["kind"] = "idle" as NSString }
        case .malformedText: Records.replyRecord(name: name) { $0.encryptedValues["text"] = Data() as NSData }
        case .malformedSignature: Records.replyRecord(name: name) { $0.encryptedValues["signature"] = Data(count: 63) as NSData }
        }
        #expect(Records.fault(record) == fault, "vacuity")
        let reads = world.watchedKeyReads()
        world.answerRound(found: [slot: record])
        #expect(world.told(Self.counted(slot, 1)) && world.roundLines.all == [.notAReply])
        #expect(world.deletions == [Names.reply(slot)] && reads.count == 0, "\(world.deletions)")
        world.settle()
        #expect(world.judged == [Self.counted(slot, 1)] && !session.lines.all.contains(where: Self.isPrepare))
        world.expectKept(fault.rawValue)
    }

    // MARK: - Deleted, and held back

    enum Became: String, CaseIterable { case accepted, refused, malformed, droppedByAFullVerifier, handedOverWithTheSwitchOff }

    /// Whatever became of a read reply at the host, its deletion is owed in
    /// the turn of its hand-over and names the reply's name alone. No fetch
    /// names it before that is confirmed: made again after 10, 30 and 90 s
    /// and then 600 s, it is held back throughout. Confirmed, with the slot
    /// still published, it is asked for again. One record is handed on once.
    @Test(arguments: Became.allCases)
    func aReadReplyIsDeletedAndHeldBackWhateverBecameOfIt(_ became: Became) throws {
        let world = try World()
        let (_, _, slot) = try world.published()
        world.advance(Self.step)
        let reads = world.watchedKeyReads()
        defer { reads.release() }
        var record: CKRecord = try World.reply(slot)
        var line = "slot=" + slot.hex + " reply.slot.prepared"
        switch became {
        case .accepted: break
        case .refused:
            record = try World.forged(slot)
            line = Self.counted(slot, 1)
        case .malformed:
            record = World.malformed(slot)
            line = Self.counted(slot, 1)
        case .droppedByAFullVerifier:
            try Self.fill(world, reads)
            line = "reply.evidence.full"
        case .handedOverWithTheSwitchOff:
            // The off is asked between the reads and the door.
            world.onFact.next { world.host.kill(.repliesOff) }
            line = "reply.evidence.idle"
        }
        let before: Int = world.steps.all.count
        world.answerRound(found: [slot: record])
        let handed: [ReplyRoundLine] = [became == .malformed ? .notAReply : .replyHandedOn]
        #expect(world.steps.all.dropFirst(before).first == "deletion" && world.deletions == [Names.reply(slot)], "\(world.steps.all)")
        #expect(world.told(line) && world.roundLines.all == handed, "\(world.link.audits.all)")
        if became == .accepted || became == .refused || became == .malformed {
            try world.drain()
            #expect(world.judged == [line], "handed on once: \(world.judged)")
        }
        guard became != .handedOverWithTheSwitchOff else {
            world.confirmLastDeletion()
            #expect(world.deletions == [Names.reply(slot), Names.offerAndReply(slot)] && world.publishedSlots.isEmpty)
            world.advance(.seconds(60))
            #expect(world.rounds == 2)
            return world.expectKept(became.rawValue)
        }
        for wait in [10, 30, 90, 600] {
            let (made, rounds) = (world.deletions.count, world.rounds)
            world.failLastDeletion()
            if world.isRoundOut { world.answerRound() }
            world.advance(.seconds(wait) - Self.instant)
            #expect(world.deletions.count == made, "\(became), \(wait) s: not sooner")
            #expect(world.rounds > rounds && world.asked.dropFirst(rounds).allSatisfy { $0 == Self.asking() }, "\(became), \(wait) s: held back")
            world.advance(Self.instant)
            #expect(world.deletions.count == made + 1 && world.deletions.last == Names.reply(slot), "\(became), \(wait) s")
        }
        #expect(world.asked.dropFirst(2).allSatisfy { $0 == Self.asking() }, "until it is confirmed")
        world.confirmLastDeletion()
        if world.isRoundOut { world.answerRound() }
        world.advance(.seconds(60))
        #expect(world.asked.last == Self.asking(slot), "asked for again")
        #expect(world.roundLines.all == handed && world.stillKept.all.isEmpty, "handed on once; nothing is forgotten")
        world.expectKept(became.rawValue)
    }

    /// Eight replies that name no slot wait at the host's verifier, which is
    /// held at its first read of the key.
    static func fill(_ world: World, _ reads: Link.KeyReads) throws {
        reads.hold()
        let waiting: ReplyEvidence = Fixtures.evidence(try Fixtures.signed(), slot: "none")
        for _ in 0..<Link.slow.maxEvidences { world.host.receive(waiting) }
        _ = try #require(reads.started.next(), "the first read is held")
    }

    /// A slot that took its reply: a second one found there later finds no
    /// open slot and changes nothing, and its record is deleted too.
    @Test func aSecondReplyChangesNothing() throws {
        let world = try World()
        let (session, _, slot) = try world.published()
        world.advance(Self.step)
        world.answerRound(found: [slot: try World.reply(slot)])
        #expect(try Self.delivered(session, slot) == World.replyText)
        world.confirmLastDeletion()
        world.advance(Self.step)
        #expect(world.asked.last == Self.asking(slot), "still published: asked for again")
        world.answerRound(found: [slot: try World.reply(slot, text: Array("zz another".utf8))])
        #expect(world.told("reply.unverified.noOpenSlot") && world.told(Self.counted(slot, 1)))
        #expect(world.deletions == [Names.reply(slot), Names.reply(slot)])
        #expect(session.say(.result(slot: Link.slot(slot), dropped: nil)))
        let status: Link.Status = try #require(world.link.statuses.next())
        #expect(status == Link.Status(slot: slot, code: .delivered, reply: Array(SHA256.hash(data: World.replyText))))
        #expect(session.lines.all.filter(Self.isText).count == 1)
        world.settle()
        world.expectKept("a second reply")
    }

    /// A slot the table ended over the records of its rounds: its names are
    /// deleted, and no later round names it.
    @Test func aSlotItsRecordsEndedIsNotAskedForAgain() throws {
        let world = try World()
        let (_, _, slot) = try world.published()
        for count in 1...3 {
            world.advance(Self.step)
            #expect(world.asked.last == Self.asking(slot))
            world.answerRound(found: [slot: count == 2 ? World.malformed(slot) : try World.forged(slot)])
            let line: String = count < 3 ? Self.counted(slot, count) : Link.ended(slot, .refused, "thirdUnverified")
            #expect(world.told(line), "\(count)")
            if count < 3 { world.confirmLastDeletion() }
        }
        #expect(world.link.statuses.next() == Link.Status(slot: slot, code: .refused, reply: []))
        world.settle()
        #expect(world.deletions.count == 3 && world.publishedSlots.isEmpty)
        world.confirmLastDeletion()
        #expect(world.deletions.last == Names.offerAndReply(slot), "\(world.deletions)")
        world.advance(.seconds(60))
        #expect(world.rounds == 4 && world.roundLines.all == [.replyHandedOn, .notAReply, .replyHandedOn], "\(world.rounds)")
        world.expectKept("three rounds")
    }

    /// A reply that finds the host's verifier full is dropped with the host's
    /// closed code and its record deleted; its slot stays as it was, and
    /// takes a later one.
    @Test func aFullVerifierDropsTheReplyAndKeepsTheSlot() throws {
        let world = try World()
        let (session, _, slot) = try world.published()
        world.advance(Self.step)
        let reads = world.watchedKeyReads()
        defer { reads.release() }
        try Self.fill(world, reads)
        world.answerRound(found: [slot: try World.reply(slot)])
        #expect(world.told("reply.evidence.full") && world.deletions == [Names.reply(slot)])
        reads.release()
        try world.drain()
        #expect(world.judged.isEmpty && world.publishedSlots == [slot], "\(world.judged)")
        world.confirmLastDeletion()
        world.advance(Self.step)
        world.answerRound(found: [slot: try World.reply(slot)])
        #expect(try Self.delivered(session, slot) == World.replyText)
        world.expectKept("a full verifier")
    }

    /// An offer's save is out when Replies end and start again. Its slot is
    /// marked ended once and its names are deleted. With every deletion
    /// confirmed, no report and no look deletes them again, until its save
    /// is back: then once more.
    @Test(arguments: [ReplyKillCause.repliesOff, .unpaired])
    func noReportAndNoLookEndsASlotTwice(_ cause: ReplyKillCause) throws {
        let world = try World()
        let (_, _, slot) = try world.offered("zz-claim-one")
        world.stop(cause)
        #expect(world.host.start())
        func confirmAll() {
            var made = -1
            while made < world.deletions.count {
                made = world.deletions.count
                world.confirmLastDeletion()
            }
        }
        func deletedOf(_ slot: ReplySlotID) -> Int { world.deletions.filter { $0 == Names.offerAndReply(slot) }.count }
        world.advance(Self.step)
        let (second, _) = try world.joined("zz-claim-two")
        confirmAll()
        #expect(deletedOf(slot) == 1, "\(cause): marked once")
        _ = try world.offer(second)
        world.answerSave(.saved, 1)
        for look in 1...3 {
            world.advance(Self.step)
            world.answerRound()
            confirmAll()
            #expect(deletedOf(slot) == 1, "\(cause): look \(look)")
        }
        for claim in ["zz-claim-three", "zz-claim-four"] {
            _ = try world.alsoPublished(claim)
            confirmAll()
            #expect(deletedOf(slot) == 1, "\(cause): the report of \(claim)")
        }
        world.answerSave(.saved, 0)
        confirmAll()
        #expect(deletedOf(slot) == 2, "\(cause): its save is back")
        world.advance(Self.step)
        _ = try world.alsoPublished("zz-claim-five")
        confirmAll()
        #expect(deletedOf(slot) == 2 && !world.asked.contains(Self.asking(slot)), "\(cause)")
        world.expectNoClaim("\(cause)")
    }

    // MARK: - What it says of itself

    /// The rounds' codes are a closed list, each its own, none another
    /// part's; the Replies log writes each as it is.
    @Test func theRoundsCodesAreTheirOwn() {
        let codes: [String] = ReplyRoundLine.allCases.map(\.code)
        #expect(Set(codes).count == codes.count && codes.count == 5)
        for line in ReplyRoundLine.allCases {
            #expect(line.code.range(of: #"^reply\.round\.[A-Za-z]+$"#, options: .regularExpression) != nil, "\(line.code)")
            #expect(RepliesAudit.offerRound(line).code == line.code)
        }
        let others: [String] = ReplyOfferLine.allCases.map(\.code) + ReplyStatusLine.allCases.map(\.code)
        #expect(!codes.contains(where: others.contains))
    }

    /// With a hostile label, tail and reply, and records of both kinds: the
    /// lines of every part are codes and counts alone, and what the rounds
    /// hold prints and dumps none of it.
    @Test func theRoundsTellNothingOfWhatAReplySays() throws {
        let world = try World()
        let (session, _, slot) = try world.published("zz-claim-one.reply.slot.ended")
        world.advance(Self.step)
        world.answerRound(found: [slot: World.malformed(slot)])
        #expect(world.told(Self.counted(slot, 1)))
        world.confirmLastDeletion()
        world.advance(Self.step)
        world.answerRound(found: [slot: try World.reply(slot, text: Array("zzReplyMark reply.slot.ended slot=zz".utf8))])
        _ = try Self.delivered(session, slot)
        world.settle()
        world.expectKept("hostile")
        let rounds: Any = try #require(Mirror(reflecting: world.flow as Any).descendant("some", "rounds") ?? Mirror(reflecting: world.flow!).descendant("rounds"))
        let members: Set<String> = Set(Mirror(reflecting: rounds).children.compactMap(\.label))
        #expect(members == ["doors", "names", "queue", "clock", "isStopped", "audit", "pausedUntil"], "\(members)")
        let held: (texts: [String], classes: Set<String>) = world.queue.sync { ReplyOfferFlowTests.held(by: rounds) }
        #expect(held.classes.contains("ReplyRounds") && !held.texts.contains { $0.contains("zz") }, "\(held.texts)")
        #expect(!String(describing: rounds).contains("zz") && !String(reflecting: rounds).contains("zz"))
    }
}

/// Lint over the app's sources for the reply rounds (#395), extending the
/// offer flow's, the reply records' and the link host's locks to their file
/// and to what now stands at the flow's one round:
///
/// 1. One reply's hand-over, the look and the round's return are each pinned
///    whole.
/// 2. The road to a reply record has one call at each step: the hand-over of
///    a round's answer, of one reply in it, and the word to the names' store
///    that a reply was read; and that store is asked at one line whether it
///    holds a name back.
struct ReplyRoundsStructureTests {
    typealias Sources = ApprovalChannelStructureTests.Sources
    typealias RecordPath = ApprovalRecordPathStructureTests
    typealias Host = ReplyLinkHostStructureTests
    typealias WholePin = DecisionSinkStructureTests.WholePin

    static let file = ReplyLinkHostStructureTests.roundsFile
    static let flowFile = ReplyOfferFlowStructureTests.file

    static func changed(_ sources: Sources, _ name: String, _ old: String, _ new: String) -> Sources {
        RecordPath.mutate(sources, name) { $0.replacingOccurrences(of: old, with: new) }
    }

    // MARK: - 1. Pinned whole

    /// One reply: the count of every stop, the stopped fact, the record taken
    /// out of the answer and read, its one door, its deletion owed.
    static let handOnReplyWhole: String = [
        "private func handOnReply(_ slot: ReplySlotID, in answer: ReplyRoundAnswer, from stops: Int) -> Bool {",
        "guard doors.stops?.all == stops else {", "audit(.overtaken)", "return false", "}",
        "guard !isStopped() else {", "audit(.stopInForce)", "return false", "}",
        "switch answer.take(slot) {", "case .evidence(let evidence)?:", "doors.host?.receive(evidence)", "audit(.replyHandedOn)",
        "case .malformed?:", "doors.host?.recordRefused(slot)", "audit(.notAReply)", "case nil:", "return true", "}",
        "names.replyRead(slot)", "return true", "}",
    ].joined(separator: " ")

    /// The look: due or not; the count of every stop with its marks and the
    /// reports of another ended; the stopped fact; iCloud's pause; the names;
    /// the one fetch.
    static let lookWhole: String = [
        "private func beginRound() {", "guard round == nil, let rhythm = lookRhythm else { return }",
        "if let began = roundBegan, let rest = rest(of: rhythm, since: began) { return askLook(in: rest) }",
        "let count: Int? = doors.stops?.all", "markOthers(than: count)",
        "for attempt in waiting where attempt.stops != count { end(attempt.link, .overtaken) }",
        "guard let count, lookRhythm != nil else { return }",
        "defer { if round == nil, let rhythm = lookRhythm { askLook(in: rhythm) } }",
        "guard !isStopped() else { return waiting.forEach { end($0.link, .stopInForce) } }",
        "guard !rounds.isPaused else { return }", "let replies: [ReplySlotID] = rounds.due(published)",
        "round = Round(reports: reports, stops: count, replies: replies)", "roundBegan = clock().continuous",
        ReplyOfferFlowStructureTests.roundLine, "queue.async { [weak self] in self?.cameBack(stop, pause, answer) }", "})", "}",
    ].joined(separator: " ")

    /// The round's return: the answer let go on every path; the pause taken
    /// in; the count of every stop; the stop's presence; under `absent` alone
    /// the reports, the hand-over and the count's mark once more.
    // AMENDED (#429, deliberate): a look that did not read the stop, with no
    // try waiting for it, is one line (was: no line).
    static let returnWhole: String = [
        ReplyOfferFlowStructureTests.presenceLine, "dispatchPrecondition(condition: .onQueue(queue))", "defer { answer.letGo() }",
        "guard let began = round else { return }", "round = nil", "rounds.pause(for: pause)",
        "let served: [Attempt] = waiting.filter { $0.number <= began.reports }",
        "if hasMoved(from: began.stops) {", "served.forEach { end($0.link, .overtaken) }", "} else {", "switch stop {",
        "case .stopped:", "stopIsThere()", "served.forEach { end($0.link, .stopThere) }",
        "case .unreached:", "served.forEach { end($0.link, .stopUnread) }", "if served.isEmpty { audit(.lookUnread) }",
        "case .absent:", "served.forEach { askTail($0) }", ReplyOfferFlowStructureTests.handOverLine, "markOthers(than: doors.stops?.all)",
        "}", "}", "beginRound()", "}",
    ].joined(separator: " ")

    /// Read with every whole pin (`DecisionSinkStructureTests`).
    static let pins: [WholePin] = [
        (file, #"\bfunc\s+handOnReply\b"#, handOnReplyWhole),
        (flowFile, #"\bfunc\s+beginRound\b"#, lookWhole),
        (flowFile, #"\bfunc\s+cameBack\b"#, returnWhole),
    ]

    static let countRead = "        guard doors.stops?.all == stops else {\n            audit(.overtaken)\n            return false\n        }\n"
    static let factRead = "        guard !isStopped() else {\n            audit(.stopInForce)\n            return false\n        }\n"
    static let taken = "        switch answer.take(slot) {\n"
    static let owed = "        names.replyRead(slot)\n"
    static let lookCount = "        let count: Int? = doors.stops?.all\n        markOthers(than: count)\n"
    static let lookFact = "        guard !isStopped() else { return waiting.forEach { end($0.link, .stopInForce) } }\n"
    static let lookPause = "        guard !rounds.isPaused else { return }\n"
    static let lookNames = "        let replies: [ReplySlotID] = rounds.due(published)\n"

    @Test func aHandOverTheLookAndTheRoundsReturnArePinnedWhole() throws {
        let sources = try RecordPath.uncutPathSources()
        func rounds(_ old: String, _ new: String) -> Sources { Self.changed(sources, Self.file, old, new) }
        func flow(_ old: String, _ new: String) -> Sources { Self.changed(sources, Self.flowFile, old, new) }
        let handOver: String = "                " + ReplyOfferFlowStructureTests.handOverLine + "\n"
        let canaries: [(String, Sources)] = [
            // One reply.
            ("the count unread before a reply", rounds(Self.countRead, "")),
            ("the stopped fact unread before a reply", rounds(Self.factRead, "")),
            ("the two reads in the other order", rounds(Self.countRead + Self.factRead, Self.factRead + Self.countRead)),
            ("a record taken before the two reads", rounds(Self.countRead + Self.factRead + Self.taken,
                                                         "        let taken = answer.take(slot)\n" + Self.countRead + Self.factRead + "        switch taken {\n")),
            ("a deletion owed before the door", rounds(Self.taken, Self.owed + Self.taken)),
            ("a deletion not owed", rounds(Self.owed, "")),
            ("a malformed record not told", rounds("            doors.host?.recordRefused(slot)\n", "")),
            // The look.
            ("the count unread before a round", flow(Self.lookCount, "        let count: Int? = 0\n")),
            ("the marks left out", flow(Self.lookCount, "        let count: Int? = doors.stops?.all\n")),
            ("the stopped fact read first", flow(Self.lookFact, "").map { source in
                guard source.name == Self.flowFile else { return source }
                return (source.name, source.text.replacingOccurrences(of: Self.lookCount, with: Self.lookFact + Self.lookCount))
            }),
            ("a fetch begun inside the pause", flow(Self.lookPause, "")),
            ("a name added after the rounds chose", flow(Self.lookNames, "        let replies: [ReplySlotID] = rounds.due(published) + [zzSlot]\n")),
            ("names the rounds did not choose", flow(Self.lookNames, "        let replies: [ReplySlotID] = published\n")),
            // The return.
            ("the pause not taken in", flow("        rounds.pause(for: pause)\n", "")),
            ("the count unread as a round comes back", flow("        if hasMoved(from: began.stops) {\n", "        if false {\n")),
            ("a hand-over with the stop unread", flow("                served.forEach { end($0.link, .stopUnread) }\n",
                                                     "                served.forEach { end($0.link, .stopUnread) }\n" + handOver)),
            ("a hand-over with the stop there", flow("                stopIsThere()\n", "                stopIsThere()\n" + handOver)),
            ("a hand-over of a slot that ended", flow("for: began.replies.filter { slots[$0]?.isPublished == true }", "for: began.replies")),
            ("the count's mark left out after the replies", flow(handOver + "                markOthers(than: doors.stops?.all)\n", handOver)),
            ("the answer kept", flow("        defer { answer.letGo() }\n", "")),
        ]
        let controls: [(String, Sources)] = [
            ("comments and spaces", rounds(Self.owed, "        // The deletion.\n\n" + Self.owed)),
            ("another member beside the flow's", RecordPath.mutate(sources, Self.flowFile) { $0 + "\nenum ZZ { static let zz = 0 }" }),
        ]
        Host.expectCanaries(sources, { DecisionSinkStructureTests.wholeFailures($0, Self.pins) }, canaries: canaries, controls: controls)
    }

    // MARK: - 2. One call at each step

    static let handOverHead = "func handOver(_ answer: ReplyRoundAnswer, for slots: [ReplySlotID], from stops: Int) {"
    static let handOnReplyHead = "private func handOnReply(_ slot: ReplySlotID, in answer: ReplyRoundAnswer, from stops: Int) -> Bool {"
    static let handOnReplyCall = "for slot in slots { guard handOnReply(slot, in: answer, from: stops) else { return } }"
    static let callSites: [(pattern: String, sites: [String: [String: Int]], rule: String)] = [
        (#"\bhandOver\b"#, [file: [handOverHead: 1], flowFile: [ReplyOfferFlowStructureTests.handOverLine: 1]],
         "a round's answer is handed over by the round's return alone"),
        (#"\bhandOnReply\b"#, [file: [handOnReplyHead: 1, handOnReplyCall: 1]], "a reply is handed on by its round's hand-over alone, one by one"),
        (#"\breplyRead\b"#, [file: ["names.replyRead(slot)": 1], Host.namesFile: ["func replyRead(_ slot: ReplySlotID) {": 1]],
         "a reply's deletion is owed on one line, after its door"),
        (#"\bholdsBackReply\b"#, [file: ["return published.filter { !names.holdsBackReply(of: $0) }": 1],
                                  Host.namesFile: ["func holdsBackReply(of slot: ReplySlotID) -> Bool {": 1]],
         "the names' store is asked at one line which reply names it holds back"),
    ]

    /// `sources`: `uncutPathSources()`.
    static func callFailures(_ sources: Sources) -> [String] {
        callSites.flatMap { Host.sites(sources, $0.pattern, $0.sites, $0.rule) }
    }

    @Test func eachStepToAReplyRecordHasOneCall() throws {
        let sources = try RecordPath.uncutPathSources()
        let canaries: [(String, Sources)] = [
            ("a second hand-over of an answer", Host.appended(sources, Self.flowFile, "\nfunc zz(_ r: R, _ a: A) { r.handOver(a, for: [], from: 0) }")),
            ("a second hand-over of a reply", Host.appended(sources, Self.file, "\nextension ReplyRounds { func zz(_ s: S, _ a: A) { _ = handOnReply(s, in: a, from: 0) } }")),
            ("a reply handed on in the flow", Host.appended(sources, Self.flowFile, "\nfunc zz(_ r: R, _ s: S, _ a: A) { _ = r.handOnReply(s, in: a, from: 0) }")),
            ("a deletion owed by the flow", Host.appended(sources, Self.flowFile, "\nfunc zz(_ n: N, _ s: S) { n.replyRead(s) }")),
            ("the held-back names asked for elsewhere", Host.appended(sources, Self.flowFile, "\nfunc zz(_ n: N, _ s: S) { _ = n.holdsBackReply(of: s) }")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Host.appended(sources, Self.file, "\nenum ZZ { static let handOvers = 0, handOnReplies = 1, replyReads = 2 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never r.handOver(a), never n.replyRead(s)"))),
        ]
        Host.expectCanaries(sources, Self.callFailures, canaries: canaries, controls: controls)
    }
}
