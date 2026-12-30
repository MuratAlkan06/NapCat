import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// Calls of the app, with what each was handed: the saves of answers and of
/// replies, and the board's reads. While `isHolding`, each waits until the test
/// ends the oldest; otherwise it ends at once with `usual`, so a call that no
/// test expects is counted and keeps nothing waiting.
@MainActor final class HeldCalls<Handed: Sendable, Outcome: Sendable>: Sendable {
    var isHolding: Bool
    private let usual: Outcome
    private var held: [CheckedContinuation<Outcome, Never>] = []
    private(set) var handed: [Handed] = []

    init(usually usual: Outcome, isHolding: Bool = false) {
        self.usual = usual
        self.isHolding = isHolding
    }

    func call(_ value: Handed) async -> Outcome {
        handed.append(value)
        guard isHolding else { return usual }
        return await withCheckedContinuation { held.append($0) }
    }

    /// Yields until `count` calls wait; false if they never do.
    func reach(_ count: Int) async -> Bool {
        var turns = 0
        while held.count < count && turns < 10_000 {
            await Task.yield()
            turns += 1
        }
        return held.count == count
    }

    /// The oldest waiting call ends with `outcome` (none waiting: nothing).
    func endFirst(with outcome: Outcome) {
        if !held.isEmpty { held.removeFirst().resume(returning: outcome) }
    }
}

extension HeldCalls: DecisionWriter where Handed == PhoneDecision, Outcome == DecisionWriteOutcome {
    func write(_ decision: PhoneDecision) async -> DecisionWriteOutcome { await call(decision) }
}

extension HeldCalls: ReplyWriter where Handed == SignedReply, Outcome == ReplyWriteOutcome {
    func write(_ reply: SignedReply) async -> ReplyWriteOutcome { await call(reply) }
}

extension HeldCalls: ReplySource where Handed == Date, Outcome == ReplyClaims? {
    func read() async -> ReplyClaims? { await call(Date()) }
}

/// The phone's key items, each read of them counted.
final class CountedKeyStore: SigningKeyStore, @unchecked Sendable {
    private let store: MemorySigningKeyStore
    private let lock = NSLock()
    private var count = 0

    init(_ store: MemorySigningKeyStore) { self.store = store }

    var reads: Int { lock.withLock { count } }

    func read(_ slot: KeySlot) -> SigningKeyRead {
        lock.withLock { count += 1 }
        return store.read(slot)
    }

    func write(_ key: StoredSigningKey, to slot: KeySlot) -> Bool { store.write(key, to: slot) }
    func delete(_ slot: KeySlot) -> Bool { store.delete(slot) }
}

/// A match once the app has entered the background (#445): for an answer and
/// for a reply it signs nothing, whatever the app has done since. The inbox and
/// the board each count the app's backgrounds, told by the app delegate within
/// the system's own word of it, and compare the count around the match, and the
/// board around each read. A match asked for after it, and a save under way,
/// go on as ever. Software keys and fakes only, on a notification center of
/// each test's own.
@MainActor @Suite struct MatchAfterBackgroundTests {
    typealias F = RequestFixtures
    typealias Verdict = ApprovalWire.Verdict

    /// How often `store` has counted the app's backgrounds. The count is the
    /// store's own, and nothing in the app hands it out: it is read here from
    /// the object itself.
    static func backgrounds(_ store: AnyObject) throws -> Int {
        let field: Ivar = try #require(class_getInstanceVariable(type(of: store), "backgrounds"), "\(type(of: store)) counts the app's backgrounds")
        return Unmanaged.passUnretained(store).toOpaque().load(fromByteOffset: ivar_getOffset(field), as: Int.self)
    }

    /// The app, as the system tells it: a delegate over a store, on a center of
    /// the test's own, with a feed that is not live.
    @MainActor struct App {
        let center = NotificationCenter()
        let delegate: PhoneAppDelegate

        init(_ inbox: RequestInbox) {
            let feed = AlertFeed(source: ScriptedSource(account: .available, alerts: []), notifications: FixedNotificationGate(connection: .connected),
                                 isLive: false)
            delegate = PhoneAppDelegate(feed: feed, inbox: inbox, center: center)
        }

        /// The system's word that the app has entered the background.
        func entersTheBackground(times: Int = 1) {
            for _ in 0..<times { center.post(name: UIScene.didEnterBackgroundNotification, object: nil) }
        }

        /// The system's words that the app is active again.
        func isActiveAgain() {
            center.post(name: UIScene.willEnterForegroundNotification, object: nil)
            center.post(name: UIScene.didActivateNotification, object: nil)
        }
    }

    /// An inbox with no board, holding one prompt. Each match, and each save the
    /// test waits for, ends as the test says.
    @MainActor struct Answering {
        let clock = TestClock()
        let gate = HeldBiometricGate()
        let saves = HeldCalls<PhoneDecision, DecisionWriteOutcome>(usually: .saved)
        let keys = PhoneKeyringTests.World()
        let log = Notes<String>()
        let publicKey: [UInt8]
        let request: PendingRequest
        let inbox: RequestInbox
        let app: App

        init() async throws {
            publicKey = try keys.pair()
            request = F.request(1, createdAt: clock.now)
            inbox = RequestInbox(writer: saves, biometrics: gate, keyring: keys.keyring, prompts: ScriptedPromptSource(snapshots: [[request]]),
                                 clock: { [clock] in clock.now }, log: { [log] code, count in log.note("\(code.rawValue) \(count)") })
            app = App(inbox)
            await inbox.syncPrompts(switchedOn: true)
        }

        var id: PromptID { request.id }
        var answer: RequestAnswer? { inbox.entries[id]?.answer }
        var status: RequestStatus? { inbox.status(of: id) }
        /// What the main screen says of the answer.
        var line: PhoneLine? { inbox.answerLines(at: clock.now).first { $0.id == id }?.line }
        /// How often the phone's key was asked for a signature.
        var signatures: Int { keys.enclave.signed.count }

        /// An answer, up to its wait for the match.
        func ask(_ verdict: Verdict) async throws -> Task<Void, Never> {
            let task = Task { verdict == .allow ? await inbox.allow(id) : await inbox.deny(id) }
            try #require(await gate.reach(1), "the match is asked for")
            #expect(answer == .confirming(verdict))
            return task
        }

        /// An answer whose match is given, up to its save.
        func save(_ verdict: Verdict) async throws -> Task<Void, Never> {
            let task = try await ask(verdict)
            saves.isHolding = true
            gate.confirmFirst()
            try #require(await saves.reach(1), "signed, and being saved")
            saves.isHolding = false
            #expect(answer == .sending(verdict))
            return task
        }

        /// An answer asked for now is signed by the paired key and saved.
        func isSignedAndSaved(_ verdict: Verdict) async throws {
            let (signed, written) = (signatures, saves.handed.count)
            let task = try await save(verdict)
            saves.endFirst(with: .saved)
            await task.value
            #expect(answer == .sent(verdict) && signatures == signed + 1 && saves.handed.count == written + 1)
            let decision: PhoneDecision = try #require(saves.handed.last)
            #expect(decision.verdict == verdict && MacCheck.verifies(decision, copy: request, publicKey: publicKey))
        }

        /// The last match given was spent, once, and signed nothing.
        func theMatchIsSpentUnused(_ what: String) {
            #expect(gate.matches.last?.invalidations == 1, "\(what): the match is spent, once")
            #expect(signatures == 0 && saves.handed.isEmpty, "\(what): nothing is signed and nothing written")
        }

        /// What the app does as it becomes active again.
        func isActiveAgain() async {
            app.isActiveAgain()
            await inbox.syncPrompts(switchedOn: true)
            inbox.refreshBiometry()
            inbox.refreshKeyHealth()
        }
    }

    /// An inbox with its reply board, which holds one verified offer and a
    /// draft for it. Each match, and each save the test waits for, ends as the
    /// test says.
    @MainActor struct Replying {
        let world: ReplyWorld
        let store: CountedKeyStore
        let gate = HeldBiometricGate()
        let saves = HeldCalls<SignedReply, ReplyWriteOutcome>(usually: .saved)
        let source: ReplyBoardTests.Source
        let log = Notes<String>()
        let board: ReplyBoard
        let inbox: RequestInbox
        let app: App

        init() async throws {
            let world = try ReplyWorld()
            self.world = world
            store = CountedKeyStore(world.keys.store)
            source = ReplyBoardTests.Source(ReplyClaims(offers: [try world.offer()], statuses: []))
            let keyring = PhoneKeyring(store: store, enclave: world.keys.enclave, enrollment: PhoneKeyringTests.Enrollment(world: world.keys))
            board = ReplyBoard(mac: MacSignature(keyring: keyring), keyring: keyring, biometrics: gate, source: source, writer: saves,
                               clock: { [world] in world.clock.now }, log: { [log] code, count in log.note("\(code.rawValue) \(count)") })
            inbox = RequestInbox(writer: RecordingDecisionWriter(), biometrics: gate, keyring: keyring, replies: board,
                                 clock: { [world] in world.clock.now })
            app = App(inbox)
            await board.refresh()
            board.edit(slot, text: ReplyBoardTests.text)
            #expect(isVerified && card?.canSend == true, "vacuity: a reply that could go")
        }

        var slot: [UInt8] { ReplyWorld.slot }
        var held: ReplyBoard.Held? { board.held[slot] }
        var card: ReplyCard? { board.cards(at: world.clock.now).first }
        var isVerified: Bool { held?.offer != nil }
        var signatures: Int { world.keys.enclave.signed.count }
        var draftStands: Bool { held?.composer.text == ReplyBoardTests.text && held?.composer.isFrozen == false }

        /// A send, up to its wait for the match.
        func ask() async throws -> Task<Void, Never> {
            let task = Task { await board.send(slot) }
            try #require(await gate.reach(1), "the match is asked for")
            #expect(held?.write == .confirming)
            return task
        }

        /// A send whose match is given, up to its save.
        func save() async throws -> Task<Void, Never> {
            let task = try await ask()
            saves.isHolding = true
            gate.confirmFirst()
            try #require(await saves.reach(1), "signed, and being saved")
            saves.isHolding = false
            #expect(held?.write == .sending)
            return task
        }

        /// The draft, sent now, is signed by the paired key and saved.
        func isSignedAndSaved() async throws {
            let (signed, written) = (signatures, saves.handed.count)
            let task = try await save()
            saves.endFirst(with: .saved)
            await task.value
            #expect(held?.write == .sent && signatures == signed + 1 && saves.handed.count == written + 1)
            let reply: SignedReply = try #require(saves.handed.last)
            let offer: VerifiedOffer = try world.verified(try world.offer())
            let message: [UInt8] = try #require(ReplySigner.message(textDigest: reply.textDigest, for: offer, decided: reply.decided))
            #expect(reply.text == Array(ReplyBoardTests.text.utf8) && SignatureCheck.verifies(reply.signature, over: message, by: world.phoneKey))
        }

        /// The send ended not confirmed, its match spent once and unused, and
        /// its draft as it was.
        func endsNotConfirmedWithItsDraft(_ what: String) {
            #expect(held?.write == .notConfirmed, "\(what)")
            #expect(gate.matches.last?.invalidations == 1, "\(what): the match is spent, once")
            #expect(signatures == 0 && saves.handed.isEmpty, "\(what): nothing is signed and nothing written")
            #expect(draftStands, "\(what): the draft stays")
        }
    }

    // MARK: An answer

    /// The app enters the background between the ask and the match: nothing is
    /// signed or written, the match is spent, and the answer ends Unverified, on
    /// the prompt's sheet and on the main screen. The prompt stays under Waiting
    /// with both answers on offer, and a new try signs.
    @Test(arguments: Verdict.allCases) func anAnswersMatchAfterTheAppHasEnteredTheBackgroundSignsNothing(_ verdict: Verdict) async throws {
        let world = try await Answering()
        let task = try await world.ask(verdict)
        world.app.entersTheBackground()
        #expect(world.answer == .confirming(verdict), "it waits for its match still")
        world.gate.confirmFirst()
        await task.value
        world.theMatchIsSpentUnused("\(verdict)")
        #expect(world.answer == .notConfirmed)
        #expect(world.status == .pending(until: world.request.expiresAt, note: .notConfirmed))
        #expect(world.status?.note(key: world.inbox.keyHealth) == AnswerLineTests.unverified && world.line == AnswerLineTests.unverified)
        #expect(world.inbox.pendingRequests == [world.request] && world.status?.answers == Verdict.allCases)
        try await world.isSignedAndSaved(verdict)
    }

    /// So it does where the app is active again by the time the match comes.
    @Test(arguments: Verdict.allCases) func anAnswersMatchSignsNothingWhereTheAppHasEnteredTheBackgroundAndIsActiveAgain(_ verdict: Verdict) async throws {
        let world = try await Answering()
        let task = try await world.ask(verdict)
        world.app.entersTheBackground()
        await world.isActiveAgain()
        #expect(world.answer == .confirming(verdict))
        world.gate.confirmFirst()
        await task.value
        world.theMatchIsSpentUnused("\(verdict)")
        #expect(world.answer == .notConfirmed && world.line == AnswerLineTests.unverified)
        try await world.isSignedAndSaved(verdict)
    }

    /// Asked for after the app entered the background, once or several times,
    /// an answer is signed and saved as ever.
    @Test(arguments: Verdict.allCases, [1, 3]) func anAnswerAskedForAfterTheAppEnteredTheBackgroundIsSigned(_ verdict: Verdict, _ times: Int) async throws {
        let world = try await Answering()
        world.app.entersTheBackground(times: times)
        #expect(try Self.backgrounds(world.inbox) == times)
        await world.isActiveAgain()
        try await world.isSignedAndSaved(verdict)
    }

    /// The app enters the background while a signed answer is being saved: the
    /// save goes on, and what it comes to stands.
    @Test(arguments: Verdict.allCases) func anAnswersSaveGoesOnOnceTheAppHasEnteredTheBackground(_ verdict: Verdict) async throws {
        let ends: [(DecisionWriteOutcome, RequestAnswer)] = [(.saved, .sent(verdict)), (.alreadyAnswered, .answeredElsewhere),
                                                              (.failed, .unsent(verdict)), (.unconfirmed, .unconfirmed(verdict))]
        for (outcome, answer) in ends {
            let world = try await Answering()
            let task = try await world.save(verdict)
            world.app.entersTheBackground()
            #expect(world.answer == .sending(verdict), "\(outcome): it goes on")
            world.saves.endFirst(with: outcome)
            await task.value
            #expect(world.answer == answer, "\(outcome)")
            #expect(world.inbox.entries[world.id]?.mayHaveLanded == (outcome == .unconfirmed ? verdict : nil), "\(outcome)")
            #expect(world.signatures == 1 && world.saves.handed.map(\.verdict) == [verdict], "\(outcome): one signature, one save")
        }
    }

    // MARK: A reply

    /// The app enters the background between the ask and the match: nothing is
    /// signed or written, the match is spent, the send ends not confirmed and
    /// the draft stays. Read again, the same draft is sent by a new try.
    @Test func aRepliesMatchAfterTheAppHasEnteredTheBackgroundSignsNothing() async throws {
        let world = try await Replying()
        let task = try await world.ask()
        world.app.entersTheBackground()
        #expect(world.held?.write == .confirming, "it waits for its match still")
        world.gate.confirmFirst()
        await task.value
        world.endsNotConfirmedWithItsDraft("in the background")
        await world.board.refresh()
        #expect(world.card?.canSend == true && world.card?.write == .notConfirmed)
        try await world.isSignedAndSaved()
    }

    /// So it does where the app is active again, and the offer verified again,
    /// by the time the match comes.
    @Test func aRepliesMatchSignsNothingWhereTheAppHasEnteredTheBackgroundAndIsActiveAgain() async throws {
        let world = try await Replying()
        let task = try await world.ask()
        world.app.entersTheBackground()
        world.app.isActiveAgain()
        await world.board.sync(switchedOn: true)
        #expect(world.isVerified && world.held?.write == .confirming, "vacuity: the offer stands as it was asked about")
        world.gate.confirmFirst()
        await task.value
        world.endsNotConfirmedWithItsDraft("active again")
        try await world.isSignedAndSaved()
    }

    /// Asked for after the app entered the background, once or several times,
    /// a reply is signed and saved as ever.
    @Test(arguments: [1, 3]) func aReplyAskedForAfterTheAppEnteredTheBackgroundIsSigned(_ times: Int) async throws {
        let world = try await Replying()
        world.app.entersTheBackground(times: times)
        #expect(try Self.backgrounds(world.board) == times)
        world.app.isActiveAgain()
        await world.board.sync(switchedOn: true)
        try await world.isSignedAndSaved()
    }

    /// The app enters the background while a signed reply is being saved: the
    /// save goes on, and what it comes to stands.
    @Test func aRepliesSaveGoesOnOnceTheAppHasEnteredTheBackground() async throws {
        let ends: [(ReplyWriteOutcome, ReplyWrite)] = [(.saved, .sent), (.taken, .mayHaveLanded), (.failed, .unsent), (.unconfirmed, .mayHaveLanded)]
        for (outcome, write) in ends {
            let world = try await Replying()
            let task = try await world.save()
            world.app.entersTheBackground()
            #expect(world.held?.write == .sending, "\(outcome): it goes on")
            world.saves.endFirst(with: outcome)
            await task.value
            #expect(world.held?.write == write && world.held?.composer.isFrozen == (write == .mayHaveLanded), "\(outcome)")
            #expect(world.signatures == 1 && world.saves.handed.count == 1, "\(outcome): one signature, one save")
        }
    }

    /// Once the app has entered the background a send whose match arrives
    /// checks nothing: no key is read, no claim is verified, nothing is held and
    /// nothing signed.
    @Test func aRepliesMatchChecksNothingOnceTheAppHasEnteredTheBackground() async throws {
        let world = try await Replying()
        let before: Int = world.store.reads
        await world.board.refresh()
        #expect(world.store.reads > before, "vacuity: a check reads the key")
        let task = try await world.ask()
        world.app.entersTheBackground()
        #expect(!world.isVerified)
        let (reads, lines) = (world.store.reads, world.log.all.count)
        world.gate.confirmFirst()
        await task.value
        #expect(world.store.reads == reads, "no key is read")
        #expect(!world.isVerified && world.held?.status == nil, "nothing is verified and held")
        #expect(world.signatures == 0)
        #expect(Array(world.log.all.dropFirst(lines)) == ["\(ReplyLog.Code.spent.rawValue) 1"])
    }

    // MARK: The word

    /// The system's word of the background is heard within the call that posts
    /// it: before the posting line yields to anything, the inbox and its board
    /// have each counted it and the board holds no verified value. Posted three
    /// times, it is counted three times.
    @Test func theAppHasEnteredTheBackgroundIsCountedWithinTheCall() async throws {
        let world = try await Replying()
        #expect(!world.app.delegate.feed.isLive)
        try inOneTurn()

        /// No suspension point: nothing else runs on the main actor meanwhile.
        func inOneTurn() throws {
            for count in 1...3 {
                world.board.receive(ReplyClaims(offers: [], statuses: []))
                #expect(world.isVerified, "vacuity: verified before word \(count)")
                world.app.center.post(name: UIScene.didEnterBackgroundNotification, object: nil)
                #expect(try backgrounds(world.inbox) == count && backgrounds(world.board) == count, "word \(count)")
                #expect(world.board.held.count == 1 && !world.isVerified, "word \(count): dropped")
            }
        }
        func backgrounds(_ store: AnyObject) throws -> Int { try Self.backgrounds(store) }
    }

    /// The scene's word alone counts: not the application's own, and none of
    /// the scene's five others.
    @Test func onlyTheScenesWordCountsThatTheAppHasEnteredTheBackground() async throws {
        let world = try await Replying()
        let others: [Notification.Name] = [UIApplication.didEnterBackgroundNotification, UIScene.willConnectNotification,
                                           UIScene.didDisconnectNotification, UIScene.didActivateNotification,
                                           UIScene.willDeactivateNotification, UIScene.willEnterForegroundNotification]
        for name in others {
            world.app.center.post(name: name, object: nil)
            #expect(try Self.backgrounds(world.inbox) == 0 && Self.backgrounds(world.board) == 0, "\(name.rawValue)")
            #expect(world.isVerified, "\(name.rawValue)")
        }
        world.app.entersTheBackground()
        #expect(try Self.backgrounds(world.inbox) == 1 && Self.backgrounds(world.board) == 1, "vacuity: the scene's word")
    }

    // MARK: A read of the replies

    /// The board over reads that wait, with one offer held and verified.
    private func reading() async throws -> (world: ReplyWorld, reads: HeldCalls<Date, ReplyClaims?>, app: App, inbox: RequestInbox, board: ReplyBoard,
                                            log: Notes<String>) {
        let world = try ReplyWorld()
        let (reads, log) = (HeldCalls<Date, ReplyClaims?>(usually: nil, isHolding: true), Notes<String>())
        let board = ReplyBoard(mac: world.mac, keyring: world.keys.keyring, biometrics: ScriptedBiometricGate(), source: reads,
                               writer: ReplyBoardTests.Writer(), clock: { world.clock.now },
                               log: { code, count in log.note("\(code.rawValue) \(count)") })
        let inbox = RequestInbox(writer: RecordingDecisionWriter(), biometrics: ScriptedBiometricGate(), keyring: world.keys.keyring, replies: board,
                                 clock: { world.clock.now })
        board.receive(ReplyClaims(offers: [try world.offer()], statuses: []))
        #expect(board.held[ReplyWorld.slot]?.offer != nil, "vacuity: one offer, verified")
        return (world, reads, App(inbox), inbox, board, log)
    }

    /// A read that began before the app entered the background and ends after
    /// it is not taken, whether it came to something or failed: no new offer, no
    /// value verified again, and no read follows it by itself. The next one is
    /// received as ever.
    @Test(arguments: [false, true]) func aReadThatEndsOnceTheAppHasEnteredTheBackgroundIsNotTaken(_ fails: Bool) async throws {
        let (world, reads, app, _, board, log) = try await reading()
        let both = ReplyClaims(offers: [try world.offer(), try world.offer(slot: ReplyWorld.otherSlot)], statuses: [try world.status(.withdrawn)])
        let task = Task { await board.refresh() }
        try #require(await reads.reach(1))
        app.entersTheBackground()
        let lines: Int = log.all.count
        reads.isHolding = false
        reads.endFirst(with: fails ? nil : both)
        await task.value
        for _ in 0..<200 { await Task.yield() }
        #expect(reads.handed.count == 1, "no read begins by itself")
        #expect(board.held.count == 1 && board.held[ReplyWorld.slot]?.offer == nil && board.held[ReplyWorld.slot]?.statusClaim == nil)
        #expect(board.cards(at: world.clock.now).isEmpty)
        #expect(Array(log.all.dropFirst(lines)) == ["\(ReplyLog.Code.readNotTaken.rawValue) 1"])
        // Begun after it: received.
        reads.isHolding = true
        let next = Task { await board.refresh() }
        try #require(await reads.reach(1))
        reads.endFirst(with: both)
        await next.value
        #expect(board.held.count == 2 && board.cards(at: world.clock.now).count == 2)
        #expect(board.held[ReplyWorld.slot]?.status?.code == .withdrawn)
    }

    /// A refresh asked for while such a read is out reads once more after it,
    /// and that one is received.
    @Test func aRefreshAskedForMeanwhileReadsAgainOnceTheAppHasEnteredTheBackground() async throws {
        let (world, reads, app, _, board, _) = try await reading()
        let claims = ReplyClaims(offers: [try world.offer(slot: ReplyWorld.otherSlot)], statuses: [])
        let task = Task { await board.refresh() }
        try #require(await reads.reach(1))
        app.entersTheBackground()
        await board.refresh()
        reads.endFirst(with: claims)
        try #require(await reads.reach(1), "one more round")
        reads.isHolding = false
        #expect(reads.handed.count == 2 && board.held.count == 1 && board.cards(at: world.clock.now).isEmpty, "the first was not taken")
        reads.endFirst(with: claims)
        await task.value
        #expect(reads.handed.count == 2 && board.held.count == 2 && board.cards(at: world.clock.now).count == 2)
    }

    // MARK: The other ends of a confirmed match

    /// What else may stop an answer between the ask and its match, each alone.
    enum Change: CaseIterable, Sendable {
        case windowClosed, takenBack, anotherRequest, noLongerWaiting
    }

    /// The other clauses of the check, each alone, with the app never in the
    /// background: the match is spent unused and the answer ends not confirmed.
    /// No log line says that a match was spent after the background.
    @Test(arguments: Verdict.allCases, Change.allCases)
    func aConfirmedMatchThatIsNotTakenEndsNotConfirmedWithoutTheAppHavingEnteredTheBackground(_ verdict: Verdict, _ change: Change) async throws {
        let world = try await Answering()
        let task = try await world.ask(verdict)
        var second: Task<Void, Never>?
        switch change {
        case .windowClosed: world.clock.advance(PendingRequest.timeToLive)
        case .takenBack: world.inbox.withdraw(world.id)
        case .anotherRequest:
            // Another request holds the ID, and its own answer waits too.
            let copy: PendingRequest = RequestAnsweringTests.copy(of: world.request)
            RequestAnsweringTests.replace(in: world.inbox, with: copy, at: world.clock.now)
            second = Task { verdict == .allow ? await world.inbox.allow(copy.id) : await world.inbox.deny(copy.id) }
            try #require(await world.gate.reach(2))
            #expect(world.answer == .confirming(verdict) && world.inbox.entries[copy.id]?.request == copy)
        case .noLongerWaiting:
            // The same request, offered anew: no answer of it waits.
            RequestAnsweringTests.replace(in: world.inbox, with: world.request, at: world.clock.now)
            #expect(world.answer == RequestAnswer.none && world.inbox.entries[world.id]?.request == world.request)
        }
        world.gate.confirmFirst()
        await task.value
        world.theMatchIsSpentUnused("\(change)")
        #expect(world.answer == .notConfirmed, "\(change)")
        #expect(world.log.all.isEmpty, "\(change): \(world.log.all)")
        world.gate.confirmFirst()
        await second?.value
        world.theMatchIsSpentUnused("\(change), the other's")
        #expect(world.log.all.isEmpty, "\(change): \(world.log.all)")
    }

    /// With an earlier answer that may have landed, a later match that is not
    /// taken leaves the prompt saying so: Unconfirmed while it waits, and that
    /// the answer may have reached the Mac once it has ended.
    @Test(arguments: Verdict.allCases) func anEarlierUnconfirmedAnswerIsStillSaidOnceTheAppHasEnteredTheBackground(_ verdict: Verdict) async throws {
        for ends in [false, true] {
            let world = try await Answering()
            let first = try await world.save(verdict)
            world.saves.endFirst(with: .unconfirmed)
            await first.value
            let again = try await world.ask(verdict)
            if ends { world.clock.advance(PendingRequest.timeToLive) } else { world.app.entersTheBackground() }
            world.gate.confirmFirst()
            await again.value
            #expect(world.answer == .notConfirmed && world.inbox.entries[world.id]?.mayHaveLanded == verdict)
            #expect(world.gate.matches.last?.invalidations == 1 && world.signatures == 1 && world.saves.handed.count == 1)
            let name: String = RequestStatus.name(verdict)
            if ends {
                #expect(world.status == .expired)
                #expect(world.line == PhoneLine(text: "Expired — \(name) may have reached your Mac", severity: .warning))
            } else {
                #expect(world.status == .pending(until: world.request.expiresAt, note: .unconfirmed(verdict)) && world.status?.answers == [verdict])
                #expect(world.line == world.status?.note(key: world.inbox.keyHealth) && world.line?.text.hasPrefix("Unconfirmed — \(name) ") == true)
            }
            #expect(world.log.all.contains("\(InboxLog.Code.spent.rawValue) 1") != ends)
        }
    }

    /// A match that is confirmed, with the app never in the background, for a
    /// key that is gone or that unpairs the phone as it is asked to sign: the
    /// answer ends unsigned, where the pairing stands is read again, and nothing
    /// is written.
    @Test(arguments: Verdict.allCases, [false, true])
    func aSigningThatFindsThePhoneUnpairedEndsUnsignedWithoutTheAppHavingEnteredTheBackground(_ verdict: Verdict, _ unpairsItself: Bool) async throws {
        let world = try await Answering()
        let task = try await world.ask(verdict)
        if unpairsItself {
            world.keys.enclave.killed = [try #require(world.keys.committedBlock())]
            world.keys.enrolled = PhoneKeyringTests.after
        } else {
            _ = world.keys.store.delete(.committed)
        }
        #expect(world.inbox.keyHealth == .paired)
        world.gate.confirmFirst()
        await task.value
        // AMENDED (#453, deliberate): the note says to pair again, since each of
        // the two leaves the phone unpaired (was: to try again).
        let note: PhoneLine? = world.status?.note(key: world.inbox.keyHealth)
        #expect(world.answer == .unsigned && note == AnswerLineTests.unsignedPairAgain && world.line == AnswerLineTests.unsignedPairAgain)
        #expect(world.inbox.keyHealth == .unpaired(unpairsItself ? .enrollmentChanged : .neverPaired), "read again")
        #expect(world.saves.handed.isEmpty && world.gate.matches.last?.isValid == false)
        #expect(world.log.all.isEmpty, "nothing was signed: \(world.log.all)")
    }

    // MARK: The log

    /// Each of the inbox's codes once for what it says, with its count, and
    /// nothing else: the background, the match spent after it, and an answer
    /// signed, before its save has ended.
    @Test(arguments: Verdict.allCases) func theInboxLogsThatTheAppHasEnteredTheBackgroundAndWhatWasSigned(_ verdict: Verdict) async throws {
        let world = try await Answering()
        let task = try await world.ask(verdict)
        #expect(world.log.all.isEmpty)
        world.app.entersTheBackground()
        #expect(world.log.all == ["inbox.background.heard 1"])
        world.gate.confirmFirst()
        await task.value
        #expect(world.log.all == ["inbox.background.heard 1", "inbox.answer.spentAfterBackground 1"])
        let save = try await world.save(verdict)
        let all: [String] = ["inbox.background.heard 1", "inbox.answer.spentAfterBackground 1", "inbox.answer.signed 1"]
        #expect(world.log.all == all, "signed, and its save still out")
        world.saves.endFirst(with: .saved)
        await save.value
        #expect(world.log.all == all)
        #expect(InboxLog.Code.allCases.map { "\($0.rawValue) 1" }.sorted() == all.sorted(), "every code there is")

        // The app never in the background: a match that is not taken, here since
        // the window has closed, is none of the codes.
        let other = try await Answering()
        let late = try await other.ask(verdict)
        other.clock.advance(PendingRequest.timeToLive)
        other.gate.confirmFirst()
        await late.value
        #expect(other.answer == .notConfirmed && other.log.all.isEmpty)
    }

    /// The board's lines from its first read on: the match spent once the app
    /// has entered the background, the read not taken, and a reply signed before
    /// its save has ended.
    @Test func theBoardLogsWhatItDidNotTakeOnceTheAppHasEnteredTheBackground() async throws {
        let world = try await Replying()
        let task = try await world.ask()
        world.app.entersTheBackground()
        world.gate.confirmFirst()
        await task.value
        await world.board.refresh()
        let save = try await world.save()
        let all: [String] = ["reply.offers.held 1", "reply.verified.dropped 1", "reply.send.spentAfterBackground 1", "reply.offers.held 1", "reply.send.signed 1"]
        #expect(world.log.all == all, "signed, and its save still out")
        world.saves.endFirst(with: .saved)
        await save.value
        #expect(world.log.all == all + ["reply.send.saved 1"])

        let (_, reads, app, _, board, log) = try await reading()
        let read = Task { await board.refresh() }
        try #require(await reads.reach(1))
        app.entersTheBackground()
        reads.isHolding = false
        reads.endFirst(with: nil)
        await read.value
        #expect(log.all == ["reply.offers.held 1", "reply.verified.dropped 1", "reply.read.notTaken 1"])
    }
}

/// The roots, on a screen, as the app enters the background (#445): one after
/// the other with the main screen's other live tests.
extension RootSheetTests {
    /// The main screen tells neither the inbox nor its board: with its scene
    /// phase in the background and no word from the system, the counts stand and
    /// the board keeps what it verified, while a prompt's sheet closes. Then the
    /// word, to the inbox alone, moves both.
    @Test func theMainScreenDoesNotSayThatTheAppHasEnteredTheBackground() async throws {
        try await Accessible.on {
            let replies = try ReplyWorld()
            let board = ReplyBoardTests.board(replies, source: ReplyBoardTests.Source(ReplyClaims(offers: [try replies.offer()], statuses: [])))
            let root = try Root(replies: board)
            defer { root.close() }
            @MainActor func counts() throws -> [Int] { [try MatchAfterBackgroundTests.backgrounds(root.inbox), try MatchAfterBackgroundTests.backgrounds(board)] }
            @MainActor func isVerified() -> Bool { board.held[ReplyWorld.slot]?.offer != nil }
            #expect(try await root.shows(nil))
            try await root.tap(root.requests[0])
            #expect(try await root.shows("1"))
            try #require(isVerified(), "the board was read, and holds a verified offer")
            root.phase.value = .inactive
            #expect(try await root.shows("1"))
            root.phase.value = .background
            let isGone: Bool = try await root.shows(nil)
            try #require(isGone, "the prompt's sheet closes")
            #expect(try counts() == [0, 0])
            #expect(isVerified(), "the board keeps what it held")
            root.inbox.enteredBackground()
            #expect(try counts() == [1, 1])
            #expect(!isVerified())
        }
    }

    /// The fixture launch's reply screen tells its own board as its scene phase
    /// moves: counted once, what was verified dropped, and read again once the
    /// app is active again.
    @Test func theFixtureReplyScreenTellsItsBoardThatTheAppHasEnteredTheBackground() async throws {
        let world = try ReplyWorld()
        let board = ReplyBoardTests.board(world, source: ReplyBoardTests.Source(ReplyClaims(offers: [try world.offer()], statuses: [])))
        let phase = OutcomeFeelTests.Model(ScenePhase.active)
        let live = try LiveView(OutcomeFeelTests.Host(model: phase) { phase in ReplyRoot(board: board).environment(\.scenePhase, phase) },
                                size: CGSize(width: 375, height: 667))
        defer { live.close() }
        func isVerified() -> Bool { board.held[ReplyWorld.slot]?.offer != nil }
        #expect(try await Accessible.wait(live) { isVerified() }, "read as it opens")
        phase.value = .inactive
        try await live.run(for: .milliseconds(300))
        #expect(try MatchAfterBackgroundTests.backgrounds(board) == 0 && isVerified(), "inactive")
        phase.value = .background
        #expect(try await Accessible.wait(live) { try MatchAfterBackgroundTests.backgrounds(board) == 1 })
        #expect(!isVerified())
        phase.value = .inactive
        try await live.run(for: .milliseconds(300))
        phase.value = .active
        #expect(try await Accessible.wait(live) { isVerified() }, "active again: read again")
        #expect(try MatchAfterBackgroundTests.backgrounds(board) == 1)
    }
}

/// The locks over the count of the app's backgrounds (#445), read from the
/// sources: each line that names it, in both stores; no state of the app read in
/// either; the inbox's one function and its `send`, whole; and the inbox's one
/// log line. The
/// app delegate's hearing is pinned by `PushWiringTests` and
/// `KeyValueCodingStructureTests`, and the bodies that compare the count by
/// `RecordPathStructureTests` and `ReplyStructureTests`.
@MainActor @Suite struct BackgroundCountStructureTests {
    typealias Source = CloudKitStructureTests.Source
    typealias Pins = ReplyStructureTests

    static let inboxFile = Pins.inboxFile
    static let composerFile = Pins.composerFile

    /// The count is the store's own, moved in one place, read before each match
    /// is asked for (and before each read of the board), and compared once after.
    static let countSites: [String: [String: Int]] = [
        "Model/RequestInbox.swift": [
            "@ObservationIgnored private var backgrounds = 0": 1, "backgrounds += 1": 1, "let count = backgrounds": 1,
            "guard backgrounds == count, phase(of: id)?.isPending == true, let entry = entries[id], entry.request == asked,": 1,
            "if backgrounds != count { log(.spent, 1) }": 1,
        ],
        "Model/ReplyComposer.swift": [
            "@ObservationIgnored private var backgrounds = 0": 1, "backgrounds += 1": 1, "let count = backgrounds": 2,
            "guard backgrounds == count else {": 2,
        ],
    ]
    static let stateWords = #"\b(?:applicationState|activationState|scenePhase)\b"#
    static let inboxBackgroundHead = "func enteredBackground() {"
    static let inboxBackgroundBody = "backgrounds += 1 log(.background, 1) replies?.enteredBackground()"
    /// The inbox's `send`, whole: a confirmed match that is not taken ends not
    /// confirmed, an answer that was not signed ends unsigned, and a signed one
    /// has its log line before its write.
    static let sendBody: String = "defer { match.invalidate() } tick() " + RecordPathStructureTests.sendRecheck
        + " if backgrounds != count { log(.spent, 1) } entries[id]?.answer = .notConfirmed return } " + RecordPathStructureTests.signingLine
        + " guard case .signed(let decision) = signing else { entries[id]?.answer = .unsigned refreshKeyHealth() return } log(.signed, 1) "
        + "entries[id]?.answer = .sending(verdict) let outcome = await writer.write(decision) entries[id]?.answer = switch outcome { "
        + "case .saved: .sent(verdict) case .alreadyAnswered: .answeredElsewhere case .failed: .unsent(verdict) "
        + "case .unconfirmed: .unconfirmed(verdict) } if outcome == .unconfirmed { entries[id]?.mayHaveLanded = verdict }"

    static func countFailures(_ app: [Source]) -> [String] {
        var failures: [String] = Pins.sites(#"\bbackgrounds\b"#, countSites, app, rule: "the count is the store's own, moved in one place and compared around a match")
        failures += Pins.pinned(inboxBackgroundHead, inboxBackgroundBody, in: inboxFile, app, what: "the inbox counts the background and tells its board")
        failures += Pins.pinned(RecordPathStructureTests.sendHead, sendBody, in: inboxFile, app, what: "an answer signed once and written once, or how it ended")
        for file in [inboxFile, composerFile] {
            let code: String = Pins.text(file, in: app)
            if code.isEmpty { failures.append("\(file) is not read (the lock would be vacuous)") }
            for copy in CloudKitStructureTests.constructorScanCopies(code) where CloudKitStructureTests.hits(stateWords, in: copy) {
                failures.append("\(file) reads a state of the app — it counts the app's backgrounds instead")
            }
        }
        return CloudKitStructureTests.unique(failures)
    }

    @Test func eachStoreCountsThatTheAppHasEnteredTheBackgroundAndReadsNoState() throws {
        let app: [Source] = try Pins.app()
        #expect(Self.countFailures(app).isEmpty, "\(Self.countFailures(app))")
        func change(_ path: String, _ old: String, _ new: String) -> [Source] {
            Pins.mutate(app, path) { $0.replacingOccurrences(of: old, with: new) }
        }
        let (inbox, board) = (Self.inboxFile, Self.composerFile)
        Pins.checkCanaries([
            ("the count handed out by the inbox", change(inbox, "private var backgrounds", "private(set) var backgrounds")),
            ("the count set from outside the board", change(board, "private var backgrounds", "var backgrounds")),
            ("the count set back", Pins.mutate(app, inbox) { $0 + "\nextension RequestInbox { func spare() { backgrounds = 0 } }" }),
            ("the inbox's count not moved", change(inbox, "        backgrounds += 1\n", "")),
            ("the board not told", change(inbox, "        replies?.enteredBackground()\n", "")),
            ("the inbox's count moved only with a board", change(inbox, "        backgrounds += 1\n", "        if replies != nil { backgrounds += 1 }\n")),
            ("a match not compared by the inbox", change(inbox, "guard backgrounds == count, phase", "guard phase")),
            ("a match not taken that says nothing", change(inbox, "log(.spent, 1) }\n            entries[id]?.answer = .notConfirmed\n",
                                                           "log(.spent, 1) }\n            entries[id]?.answer = .none\n")),
            ("an answer that was not signed and says nothing", change(inbox, "            entries[id]?.answer = .unsigned\n", "")),
            ("the pairing not read again after it", change(inbox, "answer = .unsigned\n            refreshKeyHealth()\n", "answer = .unsigned\n")),
            ("a signed answer logged after its write", change(inbox, "        log(.signed, 1)\n        entries[id]?.answer = .sending(verdict)\n"
                + "        let outcome = await writer.write(decision)\n", "        entries[id]?.answer = .sending(verdict)\n"
                + "        let outcome = await writer.write(decision)\n        log(.signed, 1)\n")),
            ("the application's state read by the inbox", change(inbox, "guard backgrounds == count, phase",
                                                                 "guard UIApplication.shared.applicationState != .background, backgrounds == count, phase")),
            ("a scene's state read by the board", Pins.mutate(app, board) { $0 + "\nfunc spare(s: UIScene) -> Bool { s.activationState == .background }" }),
            ("the scene phase read by the inbox", Pins.mutate(app, inbox) { $0 + "\nstruct Spare { @Environment(\\.scenePhase) var phase }" }),
        ], app, Self.countFailures)
        #expect(Self.countFailures(Pins.mutate(app, inbox) { $0 + "\n/// never the applicationState, never the scenePhase\nlet backgroundsSeen = 1" }).isEmpty)
    }

    // MARK: The inbox's one log line

    /// The inbox logs on one line alone, a closed code and a count, both public,
    /// at the notice level; it is reached through the inbox's own `log`, at these
    /// calls alone, and nothing in the app hands in another.
    static let logLines: [String: Int] = [
        "private static let logger = Logger(subsystem: \"com.muratalkan.napcat.phone\", category: \"inbox\")": 2,
        "logger.notice(\"\\(code.rawValue, privacy: .public) \\(count, privacy: .public)\")": 1,
    ]
    static let codeHead = "enum Code: String, CaseIterable, Sendable {"
    static let codeBody = "case background = \"inbox.background.heard\" case spent = \"inbox.answer.spentAfterBackground\" "
        + "case signed = \"inbox.answer.signed\""
    static let recordHead = "static func record(_ code: Code, _ count: Int) {"
    static let recordBody = "logger.notice(\"\\(code.rawValue, privacy: .public) \\(count, privacy: .public)\")"
    static let logDefault = "clock: @escaping () -> Date = Date.init, log: @escaping (InboxLog.Code, Int) -> Void = InboxLog.record) {"
    static let logNames: [String: [String: Int]] = ["Model/RequestInbox.swift": [
        "enum InboxLog {": 1, "@ObservationIgnored private let log: (InboxLog.Code, Int) -> Void": 1, logDefault: 2,
    ]]
    static let logCalls: [String: Int] = ["log(.background, 1)": 1, "if backgrounds != count { log(.spent, 1) }": 1, "log(.signed, 1)": 1]
    /// Each line that hands a log line on, or takes one: the two stores'
    /// initializers and the fixture board's.
    static let logHandedIn: [String: [String: Int]] = [
        "Model/RequestInbox.swift": ["@ObservationIgnored private let log: (InboxLog.Code, Int) -> Void": 1, logDefault: 1],
        "Model/ReplyComposer.swift": ["@ObservationIgnored private let log: (ReplyLog.Code, Int) -> Void": 1,
                                      "log: @escaping (ReplyLog.Code, Int) -> Void = ReplyLog.record) {": 1],
        "Fixtures/FixtureReplies.swift": ["log: @escaping (ReplyLog.Code, Int) -> Void = ReplyLog.record) -> ReplyBoard {": 1,
                                          "source: FixtureReplySource(desk: desk), writer: FixtureReplyWriter(desk: desk), clock: clock, log: log)": 1],
    ]

    static func logFailures(_ app: [Source]) -> [String] {
        let inbox: [Source] = app.filter { $0.path == inboxFile }.map { ($0.path, CloudKitStructureTests.codeOnly($0.text)) }
        var failures: [String] = CloudKitStructureTests.appSiteFailures(Pins.loggingWords, in: inbox,
                                                                        allowed: CloudKitStructureTests.appSites(["Model/RequestInbox.swift": logLines]),
                                                                        rule: "the inbox logs a closed code and a count, on its one line")
        failures += Pins.pinned(codeHead, codeBody, in: inboxFile, app, what: "the inbox's codes")
        failures += Pins.pinned(recordHead, recordBody, in: inboxFile, app, what: "the inbox's one line")
        failures += CloudKitStructureTests.appSiteFailures(#"\blog\s*\("#, in: inbox,
                                                           allowed: CloudKitStructureTests.appSites(["Model/RequestInbox.swift": logCalls]),
                                                           rule: "the inbox logs each code at its one place, with a count of one")
        failures += Pins.sites(#"\bInboxLog\b"#, logNames, app, rule: "the log line is the inbox's default alone")
        failures += Pins.sites(#"\blog\s*:"#, logHandedIn, app, rule: "no launch hands in a log line")
        return failures
    }

    @Test func theInboxLogsThatTheAppHasEnteredTheBackgroundOnOneLineAlone() throws {
        let app: [Source] = try Pins.app()
        #expect(Self.logFailures(app).isEmpty, "\(Self.logFailures(app))")
        let line: String = Self.recordBody
        func change(_ old: String, _ new: String) -> [Source] {
            Pins.mutate(app, Self.inboxFile) { $0.replacingOccurrences(of: old, with: new) }
        }
        let signed = "        log(.signed, 1)\n"
        Pins.checkCanaries([
            ("a prompt's ID logged", change(signed, signed + "        Logger(subsystem: \"x\", category: \"y\").notice(\"\\(id.hex, privacy: .public)\")\n")),
            ("a prompt's ID logged as the count", change(signed, "        log(.signed, id.hashValue)\n")),
            ("a field of the request logged", change(signed, signed + "        print(entry.request.inputPreview)\n")),
            ("a field on the one line", change(line, line.replacingOccurrences(of: "privacy: .public)\")", with: "privacy: .public) \\(Spare.last)\")"))),
            ("a second logger", Pins.mutate(app, Self.inboxFile) { $0 + "\nprivate let spareLog = Logger(subsystem: \"x\", category: \"y\")" }),
            ("another level", change("logger.notice(", "logger.debug(")),
            ("a code with a value", change("case signed = \"inbox.answer.signed\"", "case signed = \"inbox.answer.signed\"\n        case spare = \"inbox.spare\"")),
            ("a signature logged before it is one", change("        entries[id]?.answer = .sending(verdict)\n", signed + "        entries[id]?.answer = .sending(verdict)\n")),
            ("the line reached from another file", Pins.mutate(app, Self.composerFile) { $0 + "\nfunc spare() { InboxLog.record(.signed, 1) }" }),
            ("a launch with a log line of its own", change("prompts: database.map { LivePromptSource(database: $0) })",
                                                           "prompts: database.map { LivePromptSource(database: $0) }, log: { _, _ in })")),
        ], app, Self.logFailures)
        #expect(Self.logFailures(Pins.mutate(app, Self.inboxFile) { $0 + "\n/// never print(entry), never a Logger here\nlet logCount = 1, dialogs = 2" }).isEmpty)
    }
}
