// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import CryptoKit
@testable import NapCatWire
import Testing
@testable import NapCat

/// F4 replies: a stop, an Unpair, a quit and an off at this Mac at each step
/// of a reply's delivery (#395), over the real Replies controller, its real
/// host and the offer flow; a stop found beside a reply and between a reply's
/// check and its `ready`; and who holds a reply's bytes after its hand-over.
/// Nothing here reaches a real folder, the keychain, a preference, iCloud or
/// a process.
@Suite struct ReplyDeliveryStopTests {
    typealias World = ReplyOfferWorld
    typealias Link = ReplyLinkWorld
    typealias Rounds = ReplyRoundsTests

    /// A line of the host's to a session, by its frame.
    static func kind(_ line: String) -> String {
        switch Link.frame(line) {
        case .tailRequest?: "tail"
        case .prepare?: "prepare"
        case .replyText?: "text"
        default: line
        }
    }

    /// What the host wrote to `session` until it closed the link: a session
    /// reads every line that came before the close.
    static func written(to session: ReplyLinkSession) -> [String] {
        #expect(session.closed(), "the link ends")
        return session.lines.all.map(kind)
    }

    // MARK: - At each step

    enum Step: String, CaseIterable { case handedOver, prepared, atReady, textOut }

    static let causes: [ReplyKillCause] = [.repliesOff, .remoteStop, .unpaired, .quit]

    /// The end of Replies asked at this Mac, by its cause.
    @MainActor
    static func end(_ controller: RepliesController, _ cause: ReplyKillCause) {
        switch cause {
        case .repliesOff: controller.setReplies(false)
        case .remoteStop: controller.remoteStopArrived()
        case .unpaired: controller.unpaired()
        case .quit: controller.shutdown()
        case .pairingReplaced: controller.pairingReplaced()
        case .pairingNotLive: Issue.record("no row asks for it")
        }
    }

    /// Each step held by a gate the row releases: the read of the paired key,
    /// an answer the session has not given, the turn in which the host reads
    /// `ready`. From the moment the end is asked no further line is written
    /// to the session. A slot whose text went out ends `unconfirmed`; an
    /// Unpair writes no status.
    @MainActor
    @Test(arguments: Step.allCases, causes)
    func nothingIsWrittenOnceTheEndIsAsked(_ step: Step, _ cause: ReplyKillCause) async throws {
        let note = "\(step), \(cause)"
        let wired = try WiredOfferWorld()
        await wired.turnOn()
        let world: World = wired.offers
        let (session, _, slot) = try world.published()
        world.advance(Rounds.step)
        let reads = world.watchedKeyReads()
        defer { reads.release() }
        if step == .handedOver { reads.hold() }
        world.answerRound(found: [slot: try World.reply(slot)])
        #expect(world.roundLines.all == [.replyHandedOn], "\(note)")
        let ready: ReplyFrame = .ready(slot: Link.slot(slot), session: Link.claim(session.claim))
        var expected: [String] = ["tail"]
        switch step {
        case .handedOver: _ = try #require(reads.started.next(), "\(note): its check is under way")
        case .prepared, .atReady, .textOut:
            _ = try #require(session.lines.next(where: Rounds.isPrepare), "\(note)")
            expected.append("prepare")
        }
        if step == .textOut {
            #expect(session.say(ready))
            _ = try #require(session.lines.next(where: Rounds.isText), "\(note)")
            expected.append("text")
        }
        if step == .atReady {
            // The turn that reads `ready` goes on once the end is asked.
            let host: ReplyLinkHost = world.host
            let before: ReplyLinkHost.Stops = host.stops
            let reached = ApprovalsInbox<Void>()
            world.onClock.next {
                reached.put(())
                let giveUp = Date().addingTimeInterval(Link.threadSeconds)
                while host.stops == before, Date() < giveUp { usleep(1_000) }
            }
            #expect(session.say(ready))
            _ = try #require(reached.next(), "\(note): the turn is under way")
        }
        Self.end(wired.controller, cause)
        reads.release()
        #expect(Self.written(to: session) == expected, "\(note): \(session.lines.all.map(Self.kind))")
        if step == .handedOver { #expect(world.told("reply.slot.ignored.noSlot"), "\(note): its check came to nothing") }
        world.settle()
        await wired.settle()
        let end: String = switch step {
        case .handedOver, .prepared: Link.ended(slot, .withdrawn, "kill." + cause.rawValue)
        case .atReady: Link.ended(slot, .notDelivered, "latchOff")
        case .textOut: Link.ended(slot, .unconfirmed, "kill." + cause.rawValue)
        }
        #expect(world.ends == [end], "\(note): \(world.ends)")
        #expect(world.link.halts.all.isEmpty && wired.lines.last == .ended(cause), "\(note): \(wired.lines)")
        #expect(world.statuses.count == (cause.asksForStatus ? 1 : 0), "\(note): \(world.steps.all)")
        #expect(session.lines.all.map(Self.kind) == expected, "\(note)")
        wired.expectNothingRuns(note)
        world.expectKept(note)
    }

    // MARK: - A stop found

    /// The approvals toggle with its real stop gate, and the Replies
    /// controller joined to it: on, with one offer published and its reply's
    /// round out.
    @MainActor
    static func looking() async throws -> (approvals: ApprovalsWorld, gate: RemoteStopGate, wired: WiredOfferWorld,
                                         session: ReplyLinkSession, slot: ReplySlotID) {
        let (approvals, _, gate) = try RepliesStopTests.joined(stopped: false)
        let toggle: RemoteApprovalsController = approvals.controller
        let wired = try WiredOfferWorld()
        wired.stop = toggle.stopForOffers
        wired.readStopped = { toggle.stopInForce }
        toggle.join(wired.controller)
        toggle.setEnabled(true)
        await wired.turnOn()
        let (session, _, slot) = try wired.offers.published()
        wired.offers.advance(Rounds.step)
        return (approvals, gate, wired, session, slot)
    }

    /// The reply in the round that found a stop is not handed over; once the
    /// handler's step on the main actor has run, the slot has ended and its
    /// link is closed, with nothing of a reply written to it.
    @MainActor
    @Test func aReplyInTheRoundThatFoundAStopIsNotHandedOver() async throws {
        let (approvals, gate, wired, session, slot) = try await Self.looking()
        let world: World = wired.offers
        let reads = world.watchedKeyReads()
        world.answerRound(.stopped, found: [slot: try World.reply(slot)])
        #expect(world.founds.all.count == 1 && gate.isStopped)
        #expect(world.roundLines.all.isEmpty && world.judged.isEmpty && reads.count == 0)
        await wired.spin { wired.controller.phase == .off }
        #expect(Self.written(to: session) == ["tail"])
        world.settle()
        #expect(world.ends == [Link.ended(slot, .withdrawn, "kill.remoteStop")], "\(world.ends)")
        #expect(world.roundLines.all.isEmpty && world.statuses.count == 1)
        await wired.settle()
        wired.expectNothingRuns("a stop found")
        world.expectKept("a stop found")
        approvals.controller.shutdown()
    }

    /// A stop found once the reply passed its check and before the session
    /// answered `ready`, by a later round and by the approvals direction:
    /// after the handler's step on the main actor nothing is written to the
    /// link, and the `ready` said then brings no text.
    @MainActor
    @Test(arguments: [false, true])
    func nothingIsWrittenOnceAFoundStopEndedReplies(_ isByTheApprovals: Bool) async throws {
        let note = isByTheApprovals ? "the approvals direction" : "a later round"
        let (approvals, gate, wired, session, slot) = try await Self.looking()
        let world: World = wired.offers
        // The reply comes back 2 s after its round began, so the next round
        // begins inside the time the session has for its `ready`.
        world.advance(.seconds(2))
        world.answerRound(found: [slot: try World.reply(slot)])
        _ = try #require(session.lines.next(where: Rounds.isPrepare), "\(note): it passed its check")
        if isByTheApprovals {
            gate.stopFound()
        } else {
            world.advance(.milliseconds(500))
            #expect(world.rounds == 3, "the next round")
            world.answerRound(.stopped)
            #expect(world.founds.all.count == 1)
        }
        #expect(gate.isStopped, "\(note)")
        await wired.spin { wired.controller.phase == .off }
        session.say(.ready(slot: Link.slot(slot), session: Link.claim(session.claim)))
        #expect(Self.written(to: session) == ["tail", "prepare"], "\(note)")
        world.settle()
        #expect(world.ends == [Link.ended(slot, .withdrawn, "kill.remoteStop")], "\(note): \(world.ends)")
        #expect(world.statuses.count == 1 && wired.lines.last == .ended(.remoteStop), "\(note)")
        await wired.settle()
        wired.expectNothingRuns(note)
        world.expectKept(note)
        approvals.controller.shutdown()
    }

    // MARK: - Who holds a reply's bytes

    /// The values inside `value`, at any depth, that hold a reply: a record,
    /// a reading of one, a reply that passed its check (each found by its
    /// type, since it reflects as its name alone), or bytes equal to one of
    /// `bytes`. The host and the database are reached, not held.
    static func replies(in value: Any, _ bytes: [[UInt8]]) -> [String] {
        var seen: Set<ObjectIdentifier> = []
        var found: [String] = []
        func walk(_ value: Any, _ depth: Int) {
            guard depth < 14, !(value is ReplyLinkHost), !(value is any ReplyRecordDatabase) else { return }
            if value is CKRecord || value is ReplyEvidence || value is VerifiedReply { return found.append(String(describing: type(of: value))) }
            if let answer = value as? ReplyRoundAnswer, answer.held > 0 { return found.append("ReplyRoundAnswer") }
            if let held = (value as? [UInt8]) ?? (value as? Data).map({ Array($0) }) {
                if bytes.contains(held) { found.append("bytes") }
                return
            }
            let mirror = Mirror(reflecting: value)
            if mirror.displayStyle == .class, !seen.insert(ObjectIdentifier(value as AnyObject)).inserted { return }
            for child in mirror.children { walk(child.value, depth + 1) }
        }
        walk(value, 0)
        return found
    }

    /// Once a reply is handed to the host, no value of the offer flow, the
    /// rounds, the names' store or the status desk holds its text or its
    /// signature. A record leaves the round's answer as it is taken out, and
    /// the answer holds nothing as that turn ends, though the fetch's
    /// operation is still held. `prepare` carries the digest alone, and once
    /// the text's frame is out the host holds the digest alone.
    @Test func nothingHoldsAReplyOnceItIsHandedOver() throws {
        final class Control { let nested: [String: Any]; init(_ value: Any) { nested = ["a": ["b", value] as [Any]] } }
        let world = try World()
        let (one, _, first) = try world.published("zz-claim-one")
        let (two, _, second) = try world.alsoPublished("zz-claim-two")
        world.advance(Rounds.step)
        let texts: [ReplySlotID: [UInt8]] = [first: Array("zz for the first".utf8), second: Array("zz for the second".utf8)]
        var records: [(ReplySlotID, CKRecord)] = []
        var bytes: [[UInt8]] = Array(texts.values)
        for slot in [first, second].sorted(by: { $0.hex < $1.hex }) {
            let evidence: ReplyEvidence = try World.signed(slot, text: try #require(texts[slot]))
            bytes.append(Array(evidence.signature))
            records.append((slot, World.record(evidence)))
            #expect(Self.replies(in: Control(evidence), bytes) == ["ReplyEvidence"], "vacuity: one held deep is found")
        }
        #expect(Self.replies(in: Control(bytes[0]), bytes) == ["bytes"], "vacuity")
        let (operation, answer) = try Rounds.answer(records)
        #expect(answer.held == 3, "vacuity: the stop's own result and the two")
        let heldBetween = ApprovalsInbox<Int>()
        world.database.onDeletion.next { heldBetween.put(answer.held) }
        world.queue.sync {
            world.flow.cameBack(.absent, .zero, answer)
            #expect(answer.held == 0, "as the turn ends")
            #expect(Self.replies(in: world.flow as Any, bytes).isEmpty, "\(Self.replies(in: world.flow as Any, bytes))")
        }
        #expect(heldBetween.all == [2], "the first left as it was taken out: \(heldBetween.all)")
        #expect(world.roundLines.all == [.replyHandedOn, .replyHandedOn])
        let host: ReplyLinkHost = world.host
        for (session, slot) in [(one, first), (two, second)] {
            let text: [UInt8] = try #require(texts[slot])
            let prepare: String = try #require(session.lines.next(where: Rounds.isPrepare))
            #expect(!prepare.contains(ApprovalSigning.base64URL(text)), "the digest alone")
            #expect(host.queue.sync { ReplySlotTableTests.holds(host, text) }, "vacuity: held until the session is ready")
            #expect(session.say(.ready(slot: Link.slot(slot), session: Link.claim(session.claim))))
            _ = try #require(session.lines.next(where: Rounds.isText))
            world.settle()
            let digest: [UInt8] = Array(SHA256.hash(data: text))
            #expect(!host.queue.sync { ReplySlotTableTests.holds(host, text) }, "its text is out")
            #expect(host.queue.sync { ReplySlotTableTests.holds(host, digest) }, "the digest stays")
        }
        world.queue.sync { #expect(Self.replies(in: world.flow as Any, bytes).isEmpty) }
        #expect(answer.held == 0)
        world.expectKept("after the hand-over")
        withExtendedLifetime(operation) {}
    }
}
