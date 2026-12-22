import CryptoKit
import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing
import UIKit

/// The offer push subscription, played by a test (#368): each make-sure and
/// each removal counted, each answered as told. Nothing reaches iCloud.
final class TestPushes: ReplyPushes, @unchecked Sendable {
    private let lock = NSLock()
    private var ensured = 0
    private var removed = 0
    private var ensureAnswer: Bool
    private var removeAnswers: [Bool]

    init(ensures: Bool = true, removes: [Bool] = [true]) {
        ensureAnswer = ensures
        removeAnswers = removes
    }

    var ensures: Int { lock.withLock { ensured } }
    var removals: Int { lock.withLock { removed } }

    func ensureSubscription() async -> Bool {
        lock.withLock {
            ensured += 1
            return ensureAnswer
        }
    }

    func removeSubscription() async -> Bool {
        lock.withLock {
            removed += 1
            return removeAnswers.count > 1 ? removeAnswers.removeFirst() : removeAnswers.first ?? true
        }
    }
}

/// A source whose reads wait until the test lets them go, each counted.
final class GatedReplySource: ReplySource, @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var count = 0
    private let claims: ReplyClaims

    init(_ claims: ReplyClaims) {
        self.claims = claims
    }

    var reads: Int { lock.withLock { count } }
    var held: Int { lock.withLock { waiting.count } }

    func read() async -> ReplyClaims? {
        lock.withLock { count += 1 }
        await withCheckedContinuation { continuation in lock.withLock { waiting.append(continuation) } }
        return claims
    }

    /// Lets every waiting read go.
    func release() {
        let all: [CheckedContinuation<Void, Never>] = lock.withLock {
            let all = waiting
            waiting = []
            return all
        }
        for continuation in all { continuation.resume() }
    }

    /// Yields until `count` reads wait; false if they never do.
    func reach(_ count: Int) async -> Bool {
        var turns = 0
        while held < count && turns < 10_000 {
            await Task.yield()
            turns += 1
        }
        return held == count
    }
}

/// Holds a board for a hook that runs inside one of its reads.
@MainActor
final class BoardBox {
    var board: ReplyBoard?
}

/// Counts calls that returned (main actor).
@MainActor
final class Returned {
    var count = 0
}

/// A source that runs `during` while its first read is out, then hands
/// over its claims at every read.
final class HookedReplySource: ReplySource, @unchecked Sendable {
    private let lock = NSLock()
    private let claims: ReplyClaims
    private let during: @MainActor () async -> Void
    private var ran = false

    init(_ claims: ReplyClaims, during: @escaping @MainActor () async -> Void) {
        self.claims = claims
        self.during = during
    }

    func read() async -> ReplyClaims? {
        let first: Bool = lock.withLock {
            defer { ran = true }
            return !ran
        }
        if first { await during() }
        return claims
    }
}

/// F4.1 replies, live (#368): the board as the live site builds it, with the
/// owner's Replies switch handed in and the offer subscription played by a
/// test; the bounds on what it holds; one refresh running and one waiting;
/// the push open; a pairing removed in the app; a second Send; and the
/// draft field's input settings. Software keys, memory and fakes only.
@MainActor
@Suite struct ReplyBoardLiveTests {
    typealias Source = ReplyBoardTests.Source
    typealias Writer = ReplyBoardTests.Writer
    typealias Lines = ReplyBoardTests.Lines

    static let text = ReplyBoardTests.text

    /// A board built as the live site builds it, with `pushes`.
    static func live(_ world: ReplyWorld, gate: (any BiometricGate)? = nil, source: any ReplySource, pushes: TestPushes,
                     writer: (any ReplyWriter)? = nil, lines: Lines? = nil) -> ReplyBoard {
        ReplyBoard(mac: world.mac, keyring: world.keys.keyring, biometrics: gate ?? ScriptedBiometricGate(), source: source,
                   writer: writer ?? Writer(), pushes: pushes, clock: { world.clock.now },
                   log: { code, count in lines?.all.append((code, count)) })
    }

    // MARK: The switch

    /// Off by default: until the root hands the switch in, the live board
    /// reads nothing and clears nothing; handed in off, it reads nothing and
    /// makes no subscription.
    @Test func offReadsNothingAndMakesNoSubscription() async throws {
        let world = try ReplyWorld()
        let source = Source(ReplyClaims(offers: [try world.offer()], statuses: []))
        let pushes = TestPushes()
        let board = Self.live(world, source: source, pushes: pushes)
        await board.refresh()
        #expect(source.reads == 0 && pushes.ensures == 0 && pushes.removals == 0, "not handed in yet")
        await board.sync(switchedOn: false)
        #expect(source.reads == 0 && pushes.ensures == 0 && pushes.removals == 0)
        #expect(board.held.isEmpty && board.cards(at: world.clock.now).isEmpty)
    }

    /// On, with a committed pairing: the subscription is made sure of, then
    /// one read; once it exists, a later refresh reads without asking again.
    /// Off again: the board is emptied and the subscription removed.
    @Test func onReadsAndOffEmptiesAndRemoves() async throws {
        let world = try ReplyWorld()
        let source = Source(ReplyClaims(offers: [try world.offer()], statuses: []))
        let pushes = TestPushes()
        let board = Self.live(world, source: source, pushes: pushes)
        await board.sync(switchedOn: true)
        #expect(pushes.ensures == 1 && source.reads == 1)
        #expect(board.cards(at: world.clock.now).count == 1)
        await board.refresh()
        #expect(pushes.ensures == 1 && source.reads == 2, "made sure of once")
        await board.sync(switchedOn: false)
        #expect(board.held.isEmpty && board.cards(at: world.clock.now).isEmpty)
        #expect(pushes.removals == 1 && source.reads == 2, "removed, and nothing read")
        await board.refresh()
        #expect(pushes.removals == 1 && source.reads == 2, "removed once")
    }

    /// A removal that did not go through is tried again at each refresh
    /// while off.
    @Test func aRemovalThatFailedIsTriedAgain() async throws {
        let world = try ReplyWorld()
        let pushes = TestPushes(removes: [false, true])
        let board = Self.live(world, source: Source(ReplyClaims(offers: [], statuses: [])), pushes: pushes)
        await board.sync(switchedOn: true)
        await board.sync(switchedOn: false)
        #expect(pushes.removals == 1)
        await board.refresh()
        #expect(pushes.removals == 2)
        await board.refresh()
        #expect(pushes.removals == 2, "gone: not asked again")
    }

    /// A stored on takes effect only with a committed pairing: an unpaired
    /// phone reads nothing and makes no subscription.
    @Test func anUnpairedPhoneReadsNothingWhateverIsStored() async throws {
        let world = try ReplyWorld()
        _ = world.keys.store.delete(.committed)
        #expect(!ApprovalsSwitch.isCommitted(world.keys.keyring.health()))
        let source = Source(ReplyClaims(offers: [try world.offer()], statuses: []))
        let pushes = TestPushes()
        let board = Self.live(world, source: source, pushes: pushes)
        await board.sync(switchedOn: true)
        #expect(source.reads == 0 && pushes.ensures == 0 && board.held.isEmpty)
        #expect(!RepliesSwitch.effective(stored: true, keyHealth: world.keys.keyring.health()))
        #expect(RepliesSwitch.effective(stored: true, keyHealth: .paired) && RepliesSwitch.effective(stored: true, keyHealth: .enrollmentChanged))
        #expect(!RepliesSwitch.effective(stored: false, keyHealth: .paired))
    }

    /// Switched off while a read is out: that read is dropped, the board is
    /// emptied and the subscription removed.
    @Test func aReadThatLandsAfterOffIsDropped() async throws {
        let world = try ReplyWorld()
        let pushes = TestPushes()
        let box = BoardBox()
        let source = HookedReplySource(ReplyClaims(offers: [try world.offer()], statuses: [])) {
            await box.board?.sync(switchedOn: false)
        }
        let board = Self.live(world, source: source, pushes: pushes)
        box.board = board
        await board.sync(switchedOn: true)
        #expect(board.held.isEmpty && board.cards(at: world.clock.now).isEmpty)
        #expect(pushes.removals == 1)
    }

    // MARK: When it reads

    /// One refresh runs and one more may wait, never more: three calls made
    /// while a read is out make one more read, not three.
    @Test func oneRefreshRunsAndOneWaits() async throws {
        let world = try ReplyWorld()
        let source = GatedReplySource(ReplyClaims(offers: [try world.offer()], statuses: []))
        let board = ReplyBoardTests.board(world, source: source)
        let returned = Returned()
        let calls = 4
        var tasks: [Task<Void, Never>] = [Task { await board.refresh(); returned.count += 1 }]
        #expect(await source.reach(1))
        for _ in 1..<calls { tasks.append(Task { await board.refresh(); returned.count += 1 }) }
        for _ in 0..<200 { await Task.yield() }
        #expect(source.reads == 1, "the calls made meanwhile read nothing")
        #expect(returned.count == calls - 1, "and return at once")
        var turns = 0
        while returned.count < calls && turns < 10_000 {
            source.release()
            await Task.yield()
            turns += 1
        }
        for task in tasks { await task.value }
        #expect(source.reads == 2, "one more round, never more")
        #expect(board.held.count == 1)
    }

    /// A pairing removed in the app, by this board's own send (the key would
    /// not sign after the biometrics changed, so the phone unpaired itself):
    /// the board reads again at once, which empties it, and the offer is no
    /// longer answerable.
    @Test func aPairingRemovedByASendEmptiesTheBoard() async throws {
        let world = try ReplyWorld()
        let pushes = TestPushes()
        let writer = Writer()
        let board = Self.live(world, source: Source(ReplyClaims(offers: [try world.offer()], statuses: [])), pushes: pushes, writer: writer)
        await board.sync(switchedOn: true)
        board.edit(ReplyWorld.slot, text: Self.text)
        #expect(board.cards(at: world.clock.now).first?.canSend == true)
        world.keys.enclave.forced = .keyUnusable
        world.keys.enrolled = PhoneKeyringTests.after
        await board.send(ReplyWorld.slot)
        #expect(!ApprovalsSwitch.isCommitted(world.keys.keyring.health()), "the phone unpaired itself")
        #expect(board.held.isEmpty && board.cards(at: world.clock.now).isEmpty)
        #expect(pushes.removals == 1)
        let written = await writer.written
        #expect(written.isEmpty)
    }

    /// A pairing removed in the app elsewhere (the inbox's send): the next
    /// refresh, which the root starts as the inbox's pairing changes, empties
    /// the board.
    @Test func aPairingRemovedElsewhereEmptiesTheBoardAtTheNextRefresh() async throws {
        let world = try ReplyWorld()
        let pushes = TestPushes()
        let board = Self.live(world, source: Source(ReplyClaims(offers: [try world.offer()], statuses: [])), pushes: pushes)
        await board.sync(switchedOn: true)
        #expect(board.cards(at: world.clock.now).first?.canSend == false && board.cards(at: world.clock.now).first?.composer != nil)
        _ = world.keys.store.delete(.committed)
        await board.refresh()
        #expect(board.held.isEmpty && board.cards(at: world.clock.now).isEmpty)
    }

    /// A tapped offer push opens the replies once.
    @Test func aTappedPushOpensTheRepliesOnce() throws {
        let world = try ReplyWorld()
        let board = Self.live(world, source: Source(nil), pushes: TestPushes())
        #expect(!board.opening)
        board.open()
        #expect(board.opening)
        board.opened()
        #expect(!board.opening)
    }

    // MARK: What it holds

    /// A claim that does not verify as it arrives is counted, in one line,
    /// and not held: a later record of its name that verifies is held. A
    /// status that does not verify is not kept, so a later one that does is.
    @Test func aClaimThatDoesNotVerifyIsCountedAndNotHeld() throws {
        let world = try ReplyWorld()
        let lines = Lines()
        let board = ReplyBoardTests.board(world, lines: lines)
        let forged = try world.offer(signer: P256.Signing.PrivateKey())
        let forgedStatus = try world.status(.withdrawn, signature: Data(repeating: 7, count: 64))
        board.receive(ReplyClaims(offers: [forged, try world.offer(wireVersion: 2, slot: ReplyWorld.otherSlot)], statuses: []))
        #expect(board.held.isEmpty)
        #expect(lines.all.filter { $0.0 == .notHeld }.map(\.1) == [2], "counted in one line")
        let good = try world.offer()
        board.receive(ReplyClaims(offers: [good], statuses: [forgedStatus]))
        #expect(board.held[ReplyWorld.slot]?.claim == good)
        #expect(board.held[ReplyWorld.slot]?.statusClaim == nil, "a status that does not verify is not kept")
        let status = try world.status(.expired)
        board.receive(ReplyClaims(offers: [], statuses: [status]))
        #expect(board.held[ReplyWorld.slot]?.statusClaim == status && board.held[ReplyWorld.slot]?.status?.code == .expired)
        #expect(lines.all.filter { $0.0 == .notHeld }.map(\.1) == [2, 1])
    }

    /// A verified entry is never replaced: a later offer of its slot, or a
    /// later status, changes nothing.
    @Test func aVerifiedEntryIsNeverReplaced() throws {
        let world = try ReplyWorld()
        let board = ReplyBoardTests.board(world)
        let first = try world.offer()
        board.receive(ReplyClaims(offers: [first], statuses: [try world.status(.expired)]))
        board.receive(ReplyClaims(offers: [try world.offer(context: Array("Other words.".utf8))],
                                  statuses: [try world.status(.withdrawn, time: 1_800_000_300)]))
        #expect(board.held[ReplyWorld.slot]?.claim == first)
        #expect(board.held[ReplyWorld.slot]?.status?.code == .expired)
    }

    static func slot(_ index: Int) -> [UInt8] {
        [UInt8(0x80 | index)] + Array(repeating: 0x11, count: 15)
    }

    /// At most `capacity` entries: past it, those that ended longest ago
    /// go first (an entry ends at its status's time or its offer's
    /// `expires`, whichever is earlier), each counted.
    @Test func atMostTwentyFourEntriesThoseEndedLongestAgoGoFirst() throws {
        #expect(ReplyBoard.capacity == 24)
        let world = try ReplyWorld()
        let lines = Lines()
        let board = ReplyBoardTests.board(world, lines: lines)
        let offers: [ReplyOfferClaim] = try (0..<25).map { index in
            try world.offer(slot: Self.slot(index), expires: ReplyWorld.minted + 300 + index)
        }
        board.receive(ReplyClaims(offers: offers, statuses: []))
        #expect(board.held.count == 24)
        #expect(board.held[Self.slot(0)] == nil, "the earliest end goes first")
        #expect(lines.all.filter { $0.0 == .pruned }.map(\.1) == [1])
        // A status ends its entry at its time: that entry goes next.
        board.receive(ReplyClaims(offers: [try world.offer(slot: Self.slot(30), expires: ReplyWorld.minted + 500)],
                                  statuses: [try world.status(.withdrawn, slot: Self.slot(24), time: ReplyWorld.minted + 1)]))
        #expect(board.held.count == 24)
        #expect(board.held[Self.slot(24)] == nil && board.held[Self.slot(30)] != nil && board.held[Self.slot(1)] != nil)
    }

    /// An entry goes once its offer's `expires` plus ten minutes has passed
    /// on this phone's clock.
    @Test func anEntryGoesTenMinutesAfterItsExpires() async throws {
        #expect(ReplyBoard.keptPastExpiry == 600)
        let world = try ReplyWorld()
        let board = ReplyBoardTests.board(world, source: Source(ReplyClaims(offers: [], statuses: [])))
        board.receive(ReplyClaims(offers: [try world.offer()], statuses: [try world.status(.expired)]))
        let end = Date(timeIntervalSince1970: TimeInterval(ReplyWorld.expires))
        world.clock.set(end.addingTimeInterval(599))
        await board.refresh()
        #expect(board.held[ReplyWorld.slot] != nil)
        world.clock.set(end.addingTimeInterval(600))
        await board.refresh()
        #expect(board.held.isEmpty)
    }

    // MARK: Sending

    /// A second Send while one is confirming or sending does nothing: no
    /// second match is asked for, nothing more is signed or written.
    @Test func aSecondSendWhileOneIsUnderWayDoesNothing() async throws {
        let world = try ReplyWorld()
        let gate = ScriptedBiometricGate()
        let writer = Writer()
        let board = ReplyBoardTests.board(world, gate: gate, source: Source(ReplyClaims(offers: [try world.offer()], statuses: [])),
                                          writer: writer)
        await board.refresh()
        board.edit(ReplyWorld.slot, text: Self.text)
        var during: ReplyCard?
        gate.during = { during = board.cards(at: world.clock.now).first }
        let confirming = Task { await board.send(ReplyWorld.slot) }
        await confirming.value
        #expect(during?.write == .confirming && during?.composer == nil && during?.canSend == false)
        #expect(gate.requests.count == 1 && world.keys.enclave.signed.count == 1)
        // Sends made while the first is confirming: none asks again.
        let held = HeldBiometricGate()
        let second = ReplyBoardTests.board(world, gate: held, source: Source(ReplyClaims(offers: [try world.offer(slot: ReplyWorld.otherSlot)],
                                                                                          statuses: [])), writer: writer)
        await second.refresh()
        second.edit(ReplyWorld.otherSlot, text: Self.text)
        let returned = Returned()
        var sends: [Task<Void, Never>] = [Task { await second.send(ReplyWorld.otherSlot); returned.count += 1 }]
        #expect(await held.reach(1))
        for _ in 0..<2 { sends.append(Task { await second.send(ReplyWorld.otherSlot); returned.count += 1 }) }
        for _ in 0..<200 { await Task.yield() }
        #expect(held.waiting == 1, "no second match asked for while confirming")
        #expect(returned.count == 2, "the Sends made meanwhile do nothing")
        var turns = 0
        while returned.count < sends.count && turns < 10_000 {
            held.confirmFirst()
            await Task.yield()
            turns += 1
        }
        for send in sends { await send.value }
        let written = await writer.written
        #expect(written.count == 2 && held.matches.count == 1)
    }

    // MARK: The draft field

    /// Every input trait that would change what is typed is off, Writing
    /// Tools and inline prediction included, as configured.
    @Test func theDraftFieldChangesNothingTyped() {
        let view = UITextView()
        ReplyTextInput.configure(view)
        #expect(view.autocorrectionType == .no && view.autocapitalizationType == UITextAutocapitalizationType.none)
        #expect(view.smartQuotesType == .no && view.smartDashesType == .no && view.smartInsertDeleteType == .no)
        #expect(view.spellCheckingType == .no)
        #expect(view.writingToolsBehavior == UIWritingToolsBehavior.none)
        #expect(view.inlinePredictionType == .no)
    }
}

/// Stop remote control from the phone (#368): one stop at a time, its
/// outcome shown, and the phone's own switches off after a stop that saved
/// or may have saved. No match is asked for, and no pairing is needed.
@MainActor
@Suite struct RemoteStopTests {
    /// Answers as told, each stop counted; a held one waits until released.
    final class TestStopWriter: StopWriter, @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        private let outcome: StopOutcome
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private let holds: Bool

        init(_ outcome: StopOutcome, holds: Bool = false) {
            self.outcome = outcome
            self.holds = holds
        }

        var stops: Int { lock.withLock { count } }
        var isWaiting: Bool { lock.withLock { !waiting.isEmpty } }

        func stop() async -> StopOutcome {
            lock.withLock { count += 1 }
            if holds { await withCheckedContinuation { continuation in lock.withLock { waiting.append(continuation) } } }
            return outcome
        }

        func release() {
            let all: [CheckedContinuation<Void, Never>] = lock.withLock {
                let held = waiting
                waiting = []
                return held
            }
            for continuation in all { continuation.resume() }
        }
    }

    /// Each outcome, shown; the switches go off unless nothing was saved.
    @Test(arguments: [(StopOutcome.stopped, RemoteStop.Phase.stopped, true), (.unconfirmed, .unconfirmed, true), (.failed, .failed, false)])
    func aStopIsWrittenOnceAndItsOutcomeShown(_ outcome: StopOutcome, _ phase: RemoteStop.Phase, _ off: Bool) async {
        let writer = TestStopWriter(outcome)
        let stop = RemoteStop(writer: writer)
        #expect(stop.phase == .idle)
        #expect(await stop.stop() == off)
        #expect(stop.phase == phase && writer.stops == 1)
        #expect(RemoteStop.switchesOff(after: outcome) == off)
    }

    /// A stop while one is out does nothing.
    @Test func aSecondStopWhileOneIsOutDoesNothing() async {
        let writer = TestStopWriter(.stopped, holds: true)
        let stop = RemoteStop(writer: writer)
        let first = Task { await stop.stop() }
        var turns = 0
        while !writer.isWaiting && turns < 10_000 {
            await Task.yield()
            turns += 1
        }
        #expect(stop.phase == .stopping)
        let second = Task { await stop.stop() }
        for _ in 0..<200 { await Task.yield() }
        #expect(writer.stops == 1, "a stop while one is out writes nothing")
        turns = 0
        while turns < 10_000 {
            writer.release()
            await Task.yield()
            turns += 1
            if !writer.isWaiting && stop.phase != .stopping { break }
        }
        #expect(await second.value == false)
        #expect(await first.value)
        #expect(stop.phase == .stopped && writer.stops == 1)
    }

    /// The words of each stop's outcome, and none before a stop. A stop
    /// that saved nothing is an error, one iCloud did not confirm a
    /// warning; the others are plain words.
    @Test func eachOutcomeHasItsLine() {
        #expect(SettingsScreen.stopLine(.idle) == nil)
        let lines: [String] = [RemoteStop.Phase.stopping, .stopped, .failed, .unconfirmed].compactMap { SettingsScreen.stopLine($0)?.text }
        #expect(lines.count == 4 && Set(lines).count == 4)
        #expect(SettingsScreen.stopLine(.failed)?.severity == .error)
        #expect(SettingsScreen.stopLine(.unconfirmed)?.severity == .warning)
        #expect(SettingsScreen.stopLine(.stopping)?.severity == .nominal)
        #expect(SettingsScreen.stopLine(.stopped)?.severity == .nominal)
    }

    /// VoiceOver hears each outcome as it comes, its severity first, and
    /// nothing as a stop starts or when nothing changed.
    @Test func eachOutcomeIsAnnouncedWithItsSeverity() {
        #expect(SettingsScreen.stopAnnouncement(from: .stopping, to: .failed) == "Error: Not stopped — nothing was saved. Try again.")
        #expect(SettingsScreen.stopAnnouncement(from: .stopping, to: .unconfirmed)
            == "Warning: iCloud did not confirm the stop. Try again to be sure.")
        #expect(SettingsScreen.stopAnnouncement(from: .stopping, to: .stopped) == "Stopped. Turn remote control back on at your Mac.")
        #expect(SettingsScreen.stopAnnouncement(from: .idle, to: .stopping) == nil)
        #expect(SettingsScreen.stopAnnouncement(from: .failed, to: .stopping) == nil)
        #expect(SettingsScreen.stopAnnouncement(from: .failed, to: .failed) == nil)
    }
}
