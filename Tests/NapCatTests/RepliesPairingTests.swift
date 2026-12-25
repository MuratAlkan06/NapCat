// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CryptoKit
@testable import NapCatWire
import Testing
@testable import NapCat

/// Unpair, its Try Again and a new pairing against Replies: Unpair ends
/// every open reply and removes the armed file before anything of the
/// pairing is touched, and writes Replies off; every commit ends every open
/// reply before the slot's one write, keeps the stored switch, and has
/// Replies read again once. Over the real pairing controller, the real
/// Replies controller and its real host; the slots are fakes.
@MainActor
struct RepliesPairingTests {
    /// What stood of Replies as a call reached a fake.
    final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var rows: [String: Bool] = [:]
        func note(_ call: String, nothingRuns: Bool) { lock.withLock { if rows[call] == nil { rows[call] = nothingRuns } } }
        subscript(_ call: String) -> Bool? { lock.withLock { rows[call] } }
    }

    /// Two worlds joined as the app's factory joins them.
    static func joined(_ records: ScriptedPairingRecords = ScriptedPairingRecords()) throws -> (PairingWorld, RepliesWorld) {
        let pairing = PairingWorld(records: records)
        let replies = try RepliesWorld()
        pairing.onKillSwitch = { replies.controller.unpaired() }
        pairing.onWillCommit = { replies.controller.pairingReplaced() }
        pairing.onDidCommit = { replies.controller.reconcile() }
        return (pairing, replies)
    }

    /// The same, the offers wired as the app's factory wires them: the flow,
    /// the desk and the signer over the pairing world's one slot and its
    /// enclave.
    static func wired() throws -> (PairingWorld, WiredOfferWorld) {
        let pairing = PairingWorld()
        let replies = try WiredOfferWorld(slot: (pairing.keys, pairing.enclave), holdsPairing: false)
        pairing.onKillSwitch = { replies.controller.unpaired() }
        pairing.onWillCommit = { replies.controller.pairingReplaced() }
        pairing.onDidCommit = { replies.controller.reconcile() }
        return (pairing, replies)
    }

    static func watch(_ pairing: PairingWorld, _ replies: RepliesWorld) -> Seen {
        watch(pairing, socket: replies.link.socketPath, armed: replies.armedFile)
    }

    /// Notes, at the first call of each kind, whether anything of Replies
    /// still runs.
    static func watch(_ pairing: PairingWorld, socket: String, armed: String) -> Seen {
        let seen = Seen()
        let quiet: @Sendable () -> Bool = {
            !FileManager.default.fileExists(atPath: socket) && !FileManager.default.fileExists(atPath: armed)
        }
        let order = pairing.order
        pairing.items.setObserver { order.append("keychain." + $0); seen.note("keychain." + $0, nothingRuns: quiet()) }
        pairing.markerMedium.setObserver { order.append("marker." + $0); seen.note("marker." + $0, nothingRuns: quiet()) }
        return seen
    }

    /// A pairing ceremony up to the two codes on screen.
    static func compared(_ pairing: PairingWorld) async {
        pairing.controller.begin()
        await pairing.advance(to: 2.5)
        #expect(pairing.controller.sheetContent.screen == .compare)
    }

    /// The live marker goes right after the replies' stop: no read of the
    /// slot and no use of the enclave comes between, and by then nothing of
    /// Replies runs, whatever a key read, a signature or a session's side is
    /// doing. The offers are wired: once the signature that was out returns,
    /// nothing more is signed, stored, submitted or told.
    @Test func unpairEndsRepliesBeforeThePairingIsTouched() async throws {
        let (pairing, replies) = try Self.wired()
        _ = try PairingControllerTests.paired(pairing)
        await replies.turnOn()
        let offers = replies.offers
        let (session, _, slot) = try offers.published("zz-claim-open")
        // A signature that does not return until this row lets it go, or
        // until long after its bound.
        let signing = DispatchSemaphore(value: 0)
        let isOut = ReplyOfferWorld.Held(false)
        let began = ApprovalsInbox<Void>()
        offers.onSign.next {
            isOut.value = true
            began.put(())
            _ = signing.wait(timeout: .now() + 30)
            isOut.value = false
        }
        let (busy, _) = try offers.joined("zz-claim-busy")
        offers.advance(.milliseconds(2_500))
        offers.answerRound()
        #expect(busy.say(ReplyLinkWorld.tail(Array(ReplyOfferWorld.tail.utf8))))
        #expect(began.next() != nil, "a signature is out")
        // A verifier held in its key read, and a peer that reads nothing.
        let keyReads = ReplyLinkWorld.KeyReads()
        keyReads.hold()
        defer {
            signing.signal()
            keyReads.release()
        }
        pairing.items.setObserver { if $0 == "read" { keyReads.record(onHostQueue: false) } }
        offers.host.receive(try ReplyFixtures.signed(slot: slot, shown: ReplyFixtures.shown))
        #expect(keyReads.started.next() != nil)
        let deaf = try #require(ReplyLinkRawPeer(replies.link.socketPath))
        #expect(deaf.write(ReplyFrames.line(ReplyLinkWorld.hello("zz-claim-deaf"), form: .link)))
        #expect(replies.link.audits.next(where: { $0 == "reply.link.admitted" }) != nil)

        let seen = Self.watch(pairing, socket: replies.link.socketPath, armed: replies.armedFile)
        let (makes, restores, signs) = (pairing.enclave.makeCount, pairing.enclave.restoreCount, pairing.enclave.signCount)
        let (kept, submitted) = (offers.kept.all, offers.database.held.submitted.count)
        let start = ContinuousClock.now
        pairing.controller.unpair()
        let took = start.duration(to: .now)
        #expect(took < .seconds(5) && isOut.value, "\(took)")
        #expect(Array(pairing.order.all.prefix(2)) == ["killSwitch", "marker.delete"], "\(pairing.order.all)")
        #expect(seen["marker.delete"] == true, "at the marker's removal nothing of Replies runs")
        #expect((pairing.enclave.makeCount, pairing.enclave.restoreCount, pairing.enclave.signCount) == (makes, restores, signs))
        #expect(replies.lines.last == .ended(.unpaired) && replies.controller.phase == .off)
        #expect(replies.writes == [true, false] && replies.stored as? Bool == false, "Unpair writes Replies off")
        #expect(replies.link.statuses.all.isEmpty, "no status is asked for an Unpair")
        #expect(session.closed())
        #expect(pairing.controller.paneState == .notPaired)
        // The signature that was out returns: one more by the enclave, and
        // nothing after it but the two offers' deletions.
        signing.signal()
        offers.settle()
        #expect(pairing.enclave.signCount == signs + 1 && pairing.enclave.restoreCount == restores)
        #expect(offers.kept.all == kept && offers.offers.count == 1 && offers.statuses.isEmpty)
        #expect(offers.deletions.count == offers.database.held.submitted.count - 1 && offers.database.held.submitted.count >= submitted)
        #expect(offers.refusals.all.isEmpty && replies.told.all.isEmpty && offers.lines.all == [.published, .overtaken], "\(offers.lines.all)")
        // Kept: a stored on does not bring them back.
        replies.stored = true
        replies.controller.reconcile()
        await replies.settle()
        #expect(replies.controller.phase == .off)
    }

    /// With the offers wired, over the pairing's own slot.
    @Test func tryAgainEndsRepliesToo() async throws {
        let (pairing, replies) = try Self.wired()
        _ = try PairingControllerTests.paired(pairing)
        pairing.items.setFailDeletes(true)
        pairing.controller.unpair()
        #expect(pairing.controller.paneState == .unpairFailed)
        await replies.turnOn()
        pairing.items.setFailDeletes(false)
        let seen = Self.watch(pairing, socket: replies.link.socketPath, armed: replies.armedFile)
        pairing.controller.retryUnpair()
        #expect(seen["marker.delete"] == true && seen["keychain.delete"] == true)
        #expect(replies.lines.last == .ended(.unpaired) && replies.writes.last == false)
        replies.expectNothingRuns("Try Again")
    }

    /// Every commit, whatever the slot held and whatever its write returns:
    /// the open replies end before the write, the stored switch stays, and
    /// Replies are read again once.
    @Test(arguments: ["a first pairing", "a new iPhone", "a write refused"])
    func everyCommitEndsRepliesBeforeItsWrite(_ row: String) async throws {
        let (pairing, replies) = try Self.joined(ScriptedPairingRecords([.found(.response(try PhoneHalf.response()))]))
        if row != "a first pairing" { _ = try PairingControllerTests.paired(pairing) }
        await replies.turnOn()
        let (session, id) = try replies.link.idle()
        let (slot, _) = try replies.link.committed(session, id)
        await Self.compared(pairing)
        #expect(replies.controller.phase == .on, "\(row): nothing ends before Codes Match")
        if row == "a write refused" { pairing.items.setFailWrites(true) }
        let readings = replies.readings.count
        let writes = pairing.order.all.count
        let seen = Self.watch(pairing, replies)
        pairing.controller.codesMatch()
        let calls = Array(pairing.order.all.dropFirst(writes))
        #expect(seen["keychain.write"] == true, "\(row): at the slot's one write nothing of Replies runs")
        #expect(calls.first == "willCommit" && calls.filter { $0 == "willCommit" }.count == 1, "\(row): \(calls)")
        #expect(calls.last == "didCommit" && calls.filter { $0 == "didCommit" }.count == 1, "\(row): \(calls)")
        #expect(replies.readings.count == readings + 1, "\(row): read again once")
        #expect(replies.link.audits.all.contains(ReplyLinkWorld.ended(slot, .unconfirmed, "kill.pairingReplaced")), "\(row)")
        #expect(replies.link.statuses.all.isEmpty && session.closed(), "\(row): no status")
        #expect(replies.values == [true] && replies.stored as? Bool == true, "\(row): the stored switch stays")
        await replies.spin { replies.controller.phase == .on }
        #expect(replies.controller.phase == .on && replies.armed && replies.built == 1, "\(row): back on, from a fresh reading")
        replies.controller.shutdown()
        await pairing.controller.settle()
    }

    /// With Replies off, a commit starts nothing.
    @Test func aCommitTurnsNothingOnByItself() async throws {
        let (pairing, replies) = try Self.joined(ScriptedPairingRecords([.found(.response(try PhoneHalf.response()))]))
        await Self.compared(pairing)
        pairing.controller.codesMatch()
        await replies.settle()
        #expect(replies.controller.phase == .off && replies.built == 0 && replies.readings.isEmpty && replies.writes.isEmpty)
        await pairing.controller.settle()
    }
}
