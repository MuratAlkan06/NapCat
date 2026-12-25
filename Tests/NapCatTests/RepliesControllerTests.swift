// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import NapCatLink
@testable import NapCatWire
import Testing
@testable import NapCat
@testable import NapCatSeam

/// A Replies controller over a real host on a socket under its own temporary
/// root, a stored switch held in memory, a reading of the pairing the test
/// answers, and a stopped fact the test sets. Nothing here reaches a real
/// folder, the keychain, a preference or a process.
@MainActor
final class RepliesWorld {
    /// What stood when the stored switch was written.
    struct Write: Equatable {
        let on: Bool
        let socket: Bool
        let armed: Bool
    }

    let link: ReplyLinkWorld
    let armedFile: String
    /// The stored switch, as both places read it.
    var stored: Any?
    /// Whether a write of on, and of off, takes.
    var takesOn = true
    var takesOff = true
    private(set) var writes: [Write] = []
    var stopped = false
    /// What a row joins to another controller: the stopped fact it reads,
    /// and what hears its ask and its dropping.
    var readStopped: (() -> Bool)?
    var onAsk: () -> Void = {}
    var onDrop: () -> Void = {}
    private(set) var asks = 0
    private(set) var drops = 0
    private(set) var built = 0
    /// Readings asked for; answered at once with `paired` unless held.
    private(set) var readings: [@Sendable (Bool) -> Void] = []
    var paired = true
    var holdsReadings = false
    private(set) var lines: [RepliesAudit] = []
    private(set) var changes = 0
    /// Each value the host told, put here after the controller's own sink
    /// returned.
    let told = ApprovalsInbox<ReplyLinkHost.Halt>()
    private(set) var controller: RepliesController!

    init(reachable: Bool = true, stored: Any? = nil, armedFileThere: Bool = false) throws {
        link = try ReplyLinkWorld(start: false)
        armedFile = link.root.path + "/link/" + RepliesArmedFile.name
        self.stored = stored
        if armedFileThere {
            try FileManager.default.createDirectory(atPath: link.root.path + "/link", withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            #expect(FileManager.default.createFile(atPath: armedFile, contents: Data("left".utf8)))
        }
        controller = RepliesController(
            armedFile: armedFile, reachable: reachable,
            readSwitch: { [unowned self] in StoredReplies(own: self.stored, searched: self.stored) },
            writeSwitch: { [unowned self] on in
                writes.append(Write(on: on, socket: link.socketExists, armed: armed))
                if on ? takesOn : takesOff { self.stored = on }
            },
            readSlot: { [unowned self] answer in
                readings.append(answer)
                if !holdsReadings { answer(paired) }
            },
            stopInForce: { [unowned self] in readStopped?() ?? stopped },
            askRearm: { [unowned self] in
                asks += 1
                onAsk()
            },
            dropRearm: { [unowned self] in
                drops += 1
                onDrop()
            },
            sweepRecords: {},
            makeHost: { [unowned self] _, halted in
                built += 1
                let host = Self.host(link, told: told, halted: halted)
                link.host = host
                return host
            },
            audit: { [unowned self] in lines.append($0) })
        controller.setChangeHandler { [unowned self] in changes += 1 }
    }

    /// The host the controller's sink is handed to, with the link world's
    /// own clock, slot and inboxes.
    nonisolated static func host(_ link: ReplyLinkWorld, told: ApprovalsInbox<ReplyLinkHost.Halt>,
                                 halted: @escaping @Sendable (ReplyLinkHost.Halt) -> Void) -> ReplyLinkHost {
        let (audits, statuses, idles, clock) = (link.audits, link.statuses, link.idles, link.clock)
        let host = ReplyLinkHost(socketPath: link.socketPath, keys: link.keys, lifetime: { 600 }, idle: { idles.put($0, $1) },
                                 status: { statuses.put(ReplyLinkWorld.Status(slot: $0, code: $1, reply: $2)) },
                                 halted: { halted($0); told.put($0) }, audit: { audits.put($0.code) }, now: { clock.reading() },
                                 limits: ReplyLinkWorld.slow)
        host.queue.setSpecific(key: ReplyLinkWorld.hostKey, value: true)
        return host
    }

    var armed: Bool { FileManager.default.fileExists(atPath: armedFile) }
    var values: [Bool] { writes.map(\.on) }

    /// Suspends, so the main actor runs what was handed to it, until `done`
    /// holds (or the arrival bound).
    func spin(until done: () -> Bool) async {
        let deadline = Date().addingTimeInterval(ApprovalsInbox<Void>.arrivalSeconds)
        while !done(), Date() < deadline { try? await Task.sleep(nanoseconds: 5_000_000) }
    }

    /// Suspends a little, for a step that must NOT happen.
    func settle() async { try? await Task.sleep(nanoseconds: 150_000_000) }

    /// Switched on by the owner, and listening.
    func turnOn() async {
        controller.setReplies(true)
        await spin { controller.phase == .on }
        #expect(controller.phase == .on && link.socketExists && armed, "on: \(controller.phase)")
    }

    /// Answers the `index`th reading.
    func answer(_ index: Int, _ paired: Bool) { readings[index](paired) }

    /// Nothing of Replies is left: no socket, no link, no tick, no armed
    /// file.
    func expectNothingRuns(_ note: String) {
        #expect(!link.socketExists && !armed && link.folderEntries.isEmpty, "\(note): \(link.folderEntries)")
        #expect(link.host?.isTicking != true, "\(note)")
    }
}

/// The Replies controller: off by default with nothing built; on only once
/// the pairing read paired and the host answered; every off through one
/// funnel with its own cause; the host's own off stored off with one note;
/// a remote stop and the re-arm; the armed file.
@MainActor
struct RepliesControllerTests {
    typealias World = RepliesWorld

    // MARK: - Off by default, and on

    @Test func offByDefaultBuildsNothing() async throws {
        for stored in [nil, false, "YES", 2] as [Any?] {
            let world = try World(stored: stored)
            world.controller.reconcile()
            await world.settle()
            #expect(world.controller.phase == .off && world.built == 0 && world.readings.isEmpty && world.writes.isEmpty)
            #expect(world.lines.isEmpty && world.changes == 0)
            world.expectNothingRuns("never on")
        }
    }

    @Test func onReadsThePairingThenListensThenMakesTheArmedFile() async throws {
        let world = try World()
        world.holdsReadings = true
        world.controller.setReplies(true)
        #expect(world.values == [true] && world.controller.phase == .unavailable(.checking))
        #expect(world.built == 0 && world.readings.count == 1, "nothing is built before the reading returns")
        world.answer(0, true)
        await world.spin { world.controller.phase == .on }
        #expect(world.controller.phase == .on && world.built == 1 && world.link.socketExists && world.armed)
        #expect(world.lines == [.listening] && world.changes > 0)
        var file = stat()
        #expect(lstat(world.armedFile, &file) == 0)
        #expect(file.st_mode & S_IFMT == S_IFREG && file.st_mode & 0o777 == 0o600 && file.st_size == 0, "empty and owner-only")
        #expect(try world.link.admitted().connection != nil, "the host takes a session")
        // While on, a stored on reads the pairing again and starts nothing.
        world.controller.reconcile()
        world.answer(1, true)
        await world.settle()
        #expect(world.controller.phase == .on && world.lines == [.listening] && world.values == [true])
        world.controller.shutdown()
    }

    @Test func aStoredOnTurnsOnAtLaunch() async throws {
        let world = try World(stored: true)
        world.controller.reconcile()
        await world.spin { world.controller.phase == .on }
        #expect(world.controller.phase == .on && world.writes.isEmpty, "nothing is written")
        world.controller.shutdown()
    }

    @Test func eachMissingTermKeepsRepliesUnavailable() async throws {
        let far = try World(reachable: false)
        far.controller.setReplies(true)
        await far.settle()
        #expect(far.controller.phase == .unavailable(.noICloud) && far.readings.isEmpty && far.built == 0 && far.values == [true])
        far.expectNothingRuns("no iCloud")

        let world = try World()
        world.paired = false
        world.controller.setReplies(true)
        await world.spin { world.controller.phase == .unavailable(.notPaired) }
        #expect(world.controller.phase == .unavailable(.notPaired) && world.built == 0 && world.values == [true], "the stored switch stays")
        world.expectNothingRuns("not paired")
        world.paired = true
        world.controller.reconcile()
        await world.spin { world.controller.phase == .on }
        #expect(world.controller.phase == .on && world.values == [true], "tried again at the next opening")
        world.controller.shutdown()
    }

    @Test func aHostThatCannotListenIsTriedAgainAndMakesNoArmedFile() async throws {
        let world = try World()
        try FileManager.default.createDirectory(atPath: world.link.socketPath, withIntermediateDirectories: true)
        world.controller.setReplies(true)
        await world.spin { world.controller.phase == .unavailable(.notListening) }
        #expect(world.controller.phase == .unavailable(.notListening) && !world.armed && world.lines == [.listenFailed])
        try FileManager.default.removeItem(atPath: world.link.socketPath)
        world.controller.reconcile()
        await world.spin { world.controller.phase == .on }
        #expect(world.controller.phase == .on && world.armed && world.built == 1, "the same host, tried again")
        world.controller.shutdown()
    }

    @Test func anOnThatDoesNotReadBackStaysOffAndIsWrittenOff() async throws {
        let world = try World()
        world.takesOn = false
        world.controller.setReplies(true)
        await world.settle()
        #expect(world.controller.phase == .off && world.values == [true, false] && world.built == 0 && world.readings.isEmpty)
    }

    // MARK: - Every off, through one funnel

    enum Off: String, CaseIterable {
        case owner, storedOff, remoteStop, quit, unpaired, pairingReplaced

        var cause: ReplyKillCause {
            switch self {
            case .owner, .storedOff: .repliesOff
            case .remoteStop: .remoteStop
            case .quit: .quit
            case .unpaired: .unpaired
            case .pairingReplaced: .pairingReplaced
            }
        }

        /// What the path writes to the stored switch.
        var writes: [Bool] { self == .owner || self == .unpaired ? [false] : [] }

        @MainActor func run(_ world: RepliesWorld) {
            switch self {
            case .owner: world.controller.setReplies(false)
            case .storedOff:
                world.stored = false
                world.controller.reconcile()
            case .remoteStop: world.controller.remoteStopArrived()
            case .quit: world.controller.shutdown()
            case .unpaired: world.controller.unpaired()
            case .pairingReplaced: world.controller.pairingReplaced()
            }
        }
    }

    /// Before each off path returns to its caller: the host was stopped with
    /// that path's cause, no socket, no link and no armed file is left, and
    /// neither the slot nor the pairing was read.
    @Test(arguments: Off.allCases)
    func anOffEndsEveryReplyBeforeItReturns(_ off: Off) async throws {
        let world = try World()
        await world.turnOn()
        let (first, firstID) = try world.link.idle("zz-claim-a")
        let (second, secondID) = try world.link.idle("zz-claim-b")
        let (committed, _) = try world.link.committed(first, firstID)
        let open = try world.link.mint(secondID)
        let reads = world.link.keyReads.count
        let readings = world.readings.count
        off.run(world)
        world.expectNothingRuns(off.rawValue)
        #expect(world.link.keyReads.count == reads && world.readings.count == readings, "\(off): nothing read")
        #expect(world.values == [true] + off.writes, "\(off): \(world.values)")
        for slot in [(committed, ReplyStatusCode.unconfirmed), (open, .withdrawn)] {
            let line = ReplyLinkWorld.ended(slot.0, slot.1, "kill." + off.cause.rawValue)
            #expect(world.link.audits.all.contains(line), "\(off): \(line)")
        }
        #expect(world.link.statuses.all.map(\.code) == (off.cause.asksForStatus ? [.unconfirmed, .withdrawn] : []), "\(off)")
        #expect(world.lines.last == .ended(off.cause), "\(off): \(world.lines)")
        #expect(first.closed() && second.closed())
        #expect(world.controller.phase == (off == .pairingReplaced ? .unavailable(.checking) : .off))
        #expect(world.told.all.isEmpty && world.controller.note == nil)
    }

    /// A key read that never answers delays no off path.
    @Test(arguments: Off.allCases)
    func aHeldKeyReadDelaysNoOff(_ off: Off) async throws {
        let world = try World()
        await world.turnOn()
        let (session, id) = try world.link.idle()
        let slot = try world.link.mint(id)
        world.link.keyReads.hold()
        defer { world.link.keyReads.release() }
        world.link.started.receive(try ReplyFixtures.signed(slot: slot, shown: ReplyFixtures.shown))
        #expect(world.link.keyReads.started.next() != nil, "the verifier is reading the slot")
        off.run(world)
        world.expectNothingRuns(off.rawValue)
        #expect(session.closed())
    }

    @Test func aReadingThatIsNotPairedEndsRepliesAndKeepsTheStoredSwitch() async throws {
        let world = try World()
        await world.turnOn()
        world.paired = false
        world.controller.reconcile()
        await world.spin { world.controller.phase != .on }
        #expect(world.controller.phase == .unavailable(.notPaired) && world.values == [true])
        #expect(world.lines.last == .ended(.pairingNotLive))
        world.expectNothingRuns("not paired while on")
    }

    /// A reading that returns after an off, or after a pairing was replaced,
    /// turns nothing on.
    @Test func aLateReadingTurnsNothingOn() async throws {
        for off in Off.allCases {
            let world = try World()
            world.holdsReadings = true
            world.controller.setReplies(true)
            off.run(world)
            world.answer(0, true)
            await world.settle()
            #expect(world.controller.phase != .on && world.built == 0, "\(off)")
            world.expectNothingRuns(off.rawValue)
        }
    }

    @Test func aReplacedPairingIsReadAgainAndRepliesComeBack() async throws {
        let world = try World()
        await world.turnOn()
        world.controller.pairingReplaced()
        world.controller.reconcile()
        await world.spin { world.controller.phase == .on }
        #expect(world.controller.phase == .on && world.armed && world.values == [true] && world.built == 1)
        world.controller.shutdown()
        #expect(world.stored as? Bool == true, "a quit leaves the stored switch")
    }

    /// One host a run, kept over an off and an on; an owner's off is kept
    /// whatever the store reads.
    @Test func theHostIsBuiltOnceAndAnOwnersOffIsKept() async throws {
        let world = try World()
        await world.turnOn()
        world.controller.setReplies(false)
        world.stored = true
        world.controller.reconcile()
        await world.settle()
        #expect(world.controller.phase == .off && world.drops == 1, "a stored on does not undo the owner's off")
        world.expectNothingRuns("kept off")
        await world.turnOn()
        #expect(world.built == 1)
        world.controller.shutdown()
    }

    // MARK: - The host's own off

    /// How a session makes the host turn Replies off, and what is told.
    nonisolated static let firings: [(String, ReplyLinkHost.Halt, RepliesNote)] = [
        ("command", .command, .command), ("kept", .kept, .unconfirmed), ("late", .late, .unconfirmed),
        ("mismatch", .mismatch, .unconfirmed), ("no word", .noWord, .noWord),
    ]

    /// A session's side fires, by the row's name.
    static func fire(_ world: RepliesWorld, _ name: String) throws {
        let (session, id) = try world.link.idle()
        _ = try world.link.committed(session, id)
        if let code = ReplyFrames.TripCode.allCases.first(where: { $0.token == name }) {
            #expect(session.say(.trip(code)))
        } else {
            session.close()
        }
    }

    /// The order: by the time the host has told, it is stopped and the
    /// armed file is gone, without the main actor; then the main actor
    /// writes the stored switch off, reads it back and leaves the note.
    @Test(arguments: firings.map(\.0))
    func theHostsOwnOffIsStoredAndTold(_ name: String) async throws {
        let (_, halt, note) = try #require(Self.firings.first { $0.0 == name })
        let world = try World()
        await world.turnOn()
        try Self.fire(world, name)
        #expect(world.told.next() == halt, "told while the main actor is held here")
        world.expectNothingRuns("\(name), told")
        #expect(world.values == [true] && world.controller.phase == .on && world.controller.note == nil,
                "the main actor's step has not run yet")
        await world.spin { world.controller.note != nil }
        #expect(world.controller.phase == .off && world.controller.note == note)
        #expect(world.writes.last == World.Write(on: false, socket: false, armed: false), "stored off after the host stopped")
        #expect(world.values == [true, false] && world.stored as? Bool == false && !world.lines.contains(.offNotReadBack))
        // Nothing but the owner's switch-on brings Replies back or clears
        // the note.
        world.stored = true
        world.controller.reconcile()
        world.controller.stopCleared(asked: false)
        await world.settle()
        #expect(world.controller.phase == .off && world.controller.note == note && world.built == 1)
        await world.turnOn()
        #expect(world.controller.note == nil && world.built == 1)
        world.controller.shutdown()
    }

    @Test func aStoredOffThatDoesNotReadBackIsOneCodeAndTheRunStaysOff() async throws {
        let world = try World()
        await world.turnOn()
        world.takesOff = false
        try Self.fire(world, "kept")
        await world.spin { world.controller.note != nil }
        #expect(world.lines.filter { $0 == .offNotReadBack }.count == 1, "\(world.lines)")
        #expect(world.stored as? Bool == true, "vacuity: the store still reads on")
        world.controller.reconcile()
        await world.settle()
        #expect(world.controller.phase == .off && world.controller.note == .unconfirmed)
        world.expectNothingRuns("not read back")
    }

    @Test func aSecondFiringInOnePeriodDoesNothing() async throws {
        let world = try World()
        await world.turnOn()
        let first = try world.link.admitted("zz-claim-a")
        let second = try world.link.admitted("zz-claim-b")
        #expect(first.say(.trip(.command)))
        _ = second.say(.trip(.kept))
        await world.spin { world.controller.note != nil }
        await world.settle()
        #expect(world.told.all == [.command] && world.controller.note == .command && world.values == [true, false])
    }

    /// A firing the main actor hears late switches off whatever runs then.
    @Test func aFiringHeardLateSwitchesOffWhateverRuns() async throws {
        let world = try World()
        await world.turnOn()
        try Self.fire(world, "kept")
        #expect(world.told.next() == .kept)
        world.controller.setReplies(false)
        world.controller.setReplies(true)
        await world.spin { world.controller.note != nil }
        await world.settle()
        #expect(world.controller.phase == .off && world.controller.note == .unconfirmed && world.values == [true, false, true, false])
        world.expectNothingRuns("heard late")
    }

    // MARK: - A remote stop

    @Test func withAStopInForceTheOwnersOnAsksAndWritesNothing() async throws {
        let world = try World(stored: true)
        world.stopped = true
        world.controller.reconcile()
        #expect(world.controller.phase == .off && world.asks == 0 && world.readings.isEmpty, "a stored on turns nothing on")
        world.controller.setReplies(true)
        world.controller.reconcile()
        await world.settle()
        #expect(world.asks == 1 && world.writes.isEmpty && world.built == 0 && world.controller.phase == .off)
        world.stopped = false
        world.controller.reconcile()
        #expect(world.controller.phase == .off, "the fact cleared turns nothing on by itself")
        world.controller.stopCleared(asked: true)
        await world.spin { world.controller.phase == .on }
        #expect(world.controller.phase == .on && world.values == [true] && world.asks == 1)
        world.controller.shutdown()
    }

    @Test func aClearedStopBringsRepliesBackOnlyIfTheyAsked() async throws {
        let world = try World(stored: true)
        world.stopped = true
        world.controller.reconcile()
        world.stopped = false
        world.controller.stopCleared(asked: false)
        await world.settle()
        #expect(world.controller.phase == .off && world.values == [false] && world.asks == 0)
        // Asked, and a stop is in force again: nothing is turned on, and
        // nothing asks by itself.
        world.stopped = true
        world.controller.stopCleared(asked: true)
        await world.settle()
        #expect(world.controller.phase == .off && world.values == [false, false] && world.asks == 0 && world.built == 0)
    }

    /// A stop found between the owner's on and its write ends off, written
    /// off.
    @Test func aStopFoundAsTheOwnerTurnsOnWins() async throws {
        let world = try World()
        await world.turnOn()
        world.controller.setReplies(false)
        world.holdsReadings = true
        world.controller.setReplies(true)
        world.stopped = true
        world.answer(world.readings.count - 1, true)
        await world.spin { world.controller.phase == .off }
        #expect(world.controller.phase == .off && world.lines.last == .ended(.remoteStop))
        world.expectNothingRuns("a stop won")
    }

    // MARK: - The armed file

    @Test func aLeftArmedFileGoesAtLaunchWhateverTheSwitchReads() async throws {
        for stored in [nil, false, true] as [Any?] {
            let world = try World(stored: stored, armedFileThere: true)
            #expect(!world.armed && world.built == 0, "gone before anything can start")
        }
        // A file of that name starts nothing.
        let world = try World()
        try FileManager.default.createDirectory(atPath: world.link.root.path + "/link", withIntermediateDirectories: false)
        #expect(FileManager.default.createFile(atPath: world.armedFile, contents: nil))
        world.controller.reconcile()
        await world.settle()
        #expect(world.controller.phase == .off && world.built == 0 && world.readings.isEmpty && !world.link.socketExists)
    }

    @Test func theArmedFileIsMadeFreshAndFollowsNoLink() throws {
        let link = try ReplyLinkWorld(start: false)
        let path = link.root.path + "/" + RepliesArmedFile.name
        let other = link.root.path + "/other"
        #expect(FileManager.default.createFile(atPath: other, contents: Data("kept".utf8)))
        try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: other)
        #expect(RepliesArmedFile.make(at: path))
        var file = stat()
        #expect(lstat(path, &file) == 0 && file.st_mode & S_IFMT == S_IFREG && file.st_mode & 0o777 == 0o600 && file.st_size == 0)
        #expect(FileManager.default.contents(atPath: other) == Data("kept".utf8), "what a link named is untouched")
        #expect(RepliesArmedFile.make(at: path), "one already there is replaced")
        #expect(RepliesArmedFile.remove(at: path) && !FileManager.default.fileExists(atPath: path))
        #expect(RepliesArmedFile.remove(at: path), "nothing there is removed")
        #expect(RepliesArmedFile.remove(at: link.root.path + "/none/" + RepliesArmedFile.name), "nor a folder that is not there")
        // A folder in its place: neither made nor removed.
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
        #expect(!RepliesArmedFile.make(at: path) && !RepliesArmedFile.remove(at: path))
        #expect(!RepliesArmedFile.make(at: link.root.path + "/none/" + RepliesArmedFile.name), "no folder, no file")
    }

    @Test func anArmedFileThatCannotBeMadeIsOneCodeAndChangesNothingElse() async throws {
        let world = try World()
        try FileManager.default.createDirectory(atPath: world.armedFile, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: world.link.root.path + "/link")
        world.controller.setReplies(true)
        await world.spin { world.controller.phase == .on }
        #expect(world.controller.phase == .on && world.lines == [.listening, .armedFileNotMade] && world.link.socketExists)
        world.controller.shutdown()
        #expect(!world.link.socketExists)
    }

    // MARK: - The app's own pieces

    @Test func theSlotReaderAnswersPairedAloneOffTheMainActor() async throws {
        let link = try ReplyLinkWorld(start: false)
        let answers = ApprovalsInbox<Bool>()
        link.keyReads.hold()
        RepliesController.slotReader(link.keys)({ answers.put($0) })
        #expect(link.keyReads.started.next() != nil && answers.next(within: 0.2) == nil, "the caller does not wait for the slot")
        link.keyReads.release()
        #expect(answers.next() == true)
        let empty = PairedKeyStore(items: FakeTopicStore(), unpairs: UnpairRecord(medium: FakeTopicStore()),
                                   liveMarker: PairingLiveMarker(medium: FakeTopicStore()))
        RepliesController.slotReader(empty)({ answers.put($0) })
        #expect(answers.next() == false)
        _ = link.keys.unpair()
        RepliesController.slotReader(link.keys)({ answers.put($0) })
        #expect(answers.next() == false, "after Unpair")
    }

    @Test func theAppsHostListensAtTheReplySocketsPathAndTellsItsSink() throws {
        let link = try ReplyLinkWorld(start: false)
        let told = ApprovalsInbox<ReplyLinkHost.Halt>()
        let host = RepliesController.liveHost(socketPath: link.socketPath, keys: link.keys, database: nil, names: nil, queue: DispatchQueue(label: "test.replies.offers"),
                                              stop: ({ false }, {}), unpaired: {}, halted: { told.put($0) })
        #expect(host.start() && link.socketExists)
        let session = link.session()
        #expect(session.say(ReplyLinkWorld.hello()) && session.say(.trip(.command)))
        #expect(told.next() == .command && !link.socketExists)
        host.kill(.quit)
    }

    @Test func theLogCarriesClosedCodesOnly() {
        #expect([RepliesAudit.listening, .listenFailed, .armedFileNotMade, .armedFileNotRemoved, .offNotReadBack].map(\.code)
                == ["replies.listening", "replies.listenFailed", "replies.armed.notMade", "replies.armed.notRemoved",
                    "replies.off.notReadBack"])
        #expect(ReplyKillCause.allCases.map { RepliesAudit.ended($0).code } == [
            "replies.ended.repliesOff", "replies.ended.remoteStop", "replies.ended.quit", "replies.ended.unpaired",
            "replies.ended.pairingNotLive", "replies.ended.pairingReplaced",
        ])
    }

    /// The armed file's name and place, as a session's side looks for it.
    @Test func theArmedFileStandsInTheApprovalsFolder() {
        #expect(RepliesArmedFile.name == "napcat-reply-armed")
        #expect(RepliesArmedFile.path(home: "/Users/someone/home")
                == "/Users/someone/home/Library/" + "Application Support/NapCat/approvals/napcat-reply-armed")
    }

    /// The app's path and the link helper's own constant are one place. The
    /// app names nothing of the helper's target, so this row keeps them equal.
    @Test(arguments: ["/Users/someone/home", "/Users/someone/elsewhere"])
    func theArmedFileStandsWhereTheLinksHelperNamesIt(_ home: String) {
        #expect(RepliesArmedFile.path(home: home) == home + "/" + LinkPaths.armedFileRelativePath)
    }
}
