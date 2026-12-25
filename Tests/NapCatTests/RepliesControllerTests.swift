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
/// root, a stored switch and a kept note's code held in memory, a reading of
/// the pairing the test answers, and a stopped fact the test sets. Nothing
/// here reaches a real folder, the keychain, a preference or a process.
@MainActor
final class RepliesWorld {
    /// What stood when the stored switch was written.
    struct Write: Equatable {
        let on: Bool
        let socket: Bool
        let armed: Bool
    }

    /// One thing the controller did, in the order it did them: an end, a
    /// write of the stored switch, the note's code written or removed, a
    /// reading of the pairing asked for.
    enum Step: Equatable { case ended(ReplyKillCause), switched(Bool), noted(RepliesNote), noteCleared, reading }

    let link: ReplyLinkWorld
    let armedFile: String
    /// The stored switch, as both places read it.
    var stored: Any?
    /// Whether a write of on, and of off, takes.
    var takesOn = true
    var takesOff = true
    private(set) var writes: [Write] = []
    /// What the app's own domain holds under the note's key.
    var kept: Any?
    /// Whether a write of the note's code, and its removal, takes.
    var takesNote = true
    var takesClear = true
    private(set) var noteReads = 0
    private(set) var noteWrites: [RepliesNote] = []
    private(set) var clears = 0
    private(set) var sweeps = 0
    private(set) var steps: [Step] = []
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
    /// The closure the controller hands its host's factory for what became
    /// of an offer.
    private var offered: (@Sendable (RepliesOfferReport) -> Void)?
    /// Each value the host told, put here after the controller's own sink
    /// returned.
    let told = ApprovalsInbox<ReplyLinkHost.Halt>()
    private(set) var controller: RepliesController!

    init(reachable: Bool = true, stored: Any? = nil, kept: Any? = nil, armedFileThere: Bool = false) throws {
        link = try ReplyLinkWorld(start: false)
        armedFile = link.root.path + "/link/" + RepliesArmedFile.name
        self.stored = stored
        self.kept = kept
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
                steps.append(.switched(on))
                if on ? takesOn : takesOff { self.stored = on }
            },
            readNote: { [unowned self] in
                noteReads += 1
                return StoredRepliesNote(own: self.kept)
            },
            writeNote: { [unowned self] note in
                noteWrites.append(note)
                steps.append(.noted(note))
                if takesNote { self.kept = note.rawValue }
            },
            clearNote: { [unowned self] in
                clears += 1
                steps.append(.noteCleared)
                if takesClear { self.kept = nil }
            },
            readSlot: { [unowned self] answer in
                readings.append(answer)
                steps.append(.reading)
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
            sweepRecords: { [unowned self] in sweeps += 1 },
            makeHost: { [unowned self] _, offered, halted in
                built += 1
                self.offered = offered
                let host = Self.host(link, told: told, halted: halted)
                link.host = host
                return host
            },
            audit: { [unowned self] in
                lines.append($0)
                if case .ended(let cause) = $0 { steps.append(.ended(cause)) }
            })
        controller.setChangeHandler { [unowned self] in changes += 1 }
    }

    /// NapCat opened again: a second controller, with a host of its own, over
    /// what this one's store holds now.
    func relaunched() throws -> RepliesWorld { try RepliesWorld(stored: stored, kept: kept) }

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

    /// Hands over what became of an offer as the offers' side does, from
    /// another thread: a hand-over that waits then holds no row.
    func tell(_ report: RepliesOfferReport) {
        guard let offered else { Issue.record("no host was built"); return }
        DispatchQueue.global().async { offered(report) }
    }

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
/// funnel with its own cause; the host's own off stored off with one note,
/// which outlives a quit; a remote stop and the re-arm; the armed file.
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
            #expect(world.controller.note == nil && world.noteWrites.isEmpty && world.clears == 0, "nothing kept, nothing removed")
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
        #expect(world.noteWrites.isEmpty && world.kept == nil && world.clears == 1, "\(off): no note is kept; the one removal is the switch-on's")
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

    /// The code each firing leaves: the note's own, never the host's value.
    nonisolated static let codes: [String: String] = [
        "command": "command", "kept": "unconfirmed", "late": "unconfirmed", "mismatch": "unconfirmed", "no word": "noWord",
    ]

    /// The order: by the time the host has told, it is stopped and the
    /// armed file is gone, without the main actor; then the main actor
    /// keeps the note's code, writes the stored switch off, reads each back
    /// and leaves the note.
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
        #expect(world.noteWrites.isEmpty && world.kept == nil, "nor is the note's code kept from the link queue")
        await world.spin { world.controller.note != nil }
        #expect(world.controller.phase == .off && world.controller.note == note)
        #expect(world.writes.last == World.Write(on: false, socket: false, armed: false), "stored off after the host stopped")
        #expect(world.values == [true, false] && world.stored as? Bool == false && !world.lines.contains(.offNotReadBack))
        let last: [RepliesWorld.Step] = [.ended(.repliesOff), .noted(note), .switched(false)]
        #expect(Array(world.steps.suffix(3)) == last, "\(world.steps)")
        #expect(world.kept as? String == Self.codes[name] && world.noteWrites == [note], "one code, once")
        #expect(!world.lines.contains(.noteNotReadBack), "\(world.lines)")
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

    // MARK: - The note outlives a quit

    /// A session reports a command after the owner switched on; the main
    /// actor's step has run.
    static func told(_ world: RepliesWorld, _ name: String = "command") async throws {
        await world.turnOn()
        try fire(world, name)
        await world.spin { world.controller.note != nil }
        #expect(world.controller.note != nil && world.controller.phase == .off, "vacuity: the host turned Replies off")
    }

    /// For each firing: NapCat quits and opens again, and Replies are off
    /// with the same note, until the owner turns them on here.
    @Test(arguments: firings.map(\.0))
    func theNoteIsThereAgainAfterAQuit(_ name: String) async throws {
        let (_, _, note) = try #require(Self.firings.first { $0.0 == name })
        let world = try World()
        try await Self.told(world, name)
        world.controller.shutdown()
        #expect(world.kept as? String == Self.codes[name], "a quit leaves the code")
        let next = try world.relaunched()
        #expect(next.controller.note == note && next.controller.phase == .off && next.lines.isEmpty)
        next.controller.reconcile()
        await next.settle()
        #expect(next.controller.note == note && next.controller.phase == .off)
        next.expectNothingRuns("\(name), opened again")
        await next.turnOn()
        #expect(next.controller.note == nil && next.kept == nil)
        next.controller.shutdown()
        let last = try next.relaunched()
        #expect(last.controller.note == nil && last.kept == nil, "and it does not come back")
    }

    /// A launch that finds a code is off, kept off, with that note, whatever
    /// the stored switch reads: it builds no host, asks for no reading of the
    /// pairing and writes neither the switch nor the code; the launch's
    /// deletion of remembered reply records runs as ever. No later read of
    /// the stored switch turns Replies on. The owner's switch-on does, by the
    /// usual road, and the code goes.
    @Test(arguments: RepliesNote.allCases)
    func aLaunchThatFindsACodeStartsOffWithItsNote(_ note: RepliesNote) async throws {
        for stored in [true, false, nil] as [Any?] {
            let world = try World(stored: stored, kept: note.rawValue)
            #expect(world.controller.note == note && world.controller.phase == .off && world.controller.state.offKept)
            world.controller.deleteRememberedRecords()
            world.controller.reconcile()
            await world.settle()
            world.stored = true
            for _ in 0..<3 { world.controller.reconcile() }
            await world.settle()
            #expect(world.controller.note == note && world.controller.phase == .off, "a stored on turns nothing on")
            #expect(world.built == 0 && world.readings.isEmpty && world.steps.isEmpty, "\(world.steps)")
            #expect(world.sweeps == 1 && world.noteReads == 1, "the deletion runs once, and the code is read once")
            #expect(world.kept as? String == note.rawValue && world.lines.isEmpty)
            world.expectNothingRuns("\(note), \(String(describing: stored))")
            await world.turnOn()
            let road: [RepliesWorld.Step] = [.switched(true), .noteCleared, .reading]
            #expect(world.steps == road && world.lines == [.listening], "\(world.steps)")
            #expect(world.controller.note == nil && world.kept == nil)
            world.controller.shutdown()
        }
    }

    /// The note and its code stand through everything but the owner's
    /// confirmed on, and a launch after it still finds them.
    @Test func theNoteStandsThroughEveryOtherEvent() async throws {
        var rows: [(String, (RepliesWorld) -> Void)] = Off.allCases.map { off in (off.rawValue, { off.run($0) }) }
        rows += [
            ("a stored on", { world in
                world.stored = true
                world.controller.reconcile()
            }),
            ("an on that does not read back", { world in
                world.takesOn = false
                world.controller.setReplies(true)
            }),
            ("an on with a stop in force", { world in
                world.stopped = true
                world.controller.setReplies(true)
            }),
            ("a cleared stop Replies did not ask for", { world in world.controller.stopCleared(asked: false) }),
            ("a cleared stop with another in force", { world in
                world.stopped = true
                world.controller.stopCleared(asked: true)
            }),
        ]
        for (name, run) in rows {
            let world = try World()
            try await Self.told(world)
            run(world)
            await world.settle()
            #expect(world.controller.note == .command && world.controller.phase == .off, "\(name)")
            #expect(world.kept as? String == "command" && world.noteWrites == [.command], "\(name)")
            #expect(world.clears == 1, "\(name): the one removal is the first switch-on's")
            let next = try world.relaunched()
            #expect(next.controller.note == .command && next.controller.phase == .off, "\(name), opened again")
        }
    }

    /// The owner's on that the store confirms removes the code, directly or
    /// through the re-arm Replies asked for, and the next launch acts on the
    /// stored switch as ever.
    @Test(arguments: [false, true])
    func theOwnersConfirmedOnRemovesTheCode(_ rearmed: Bool) async throws {
        let world = try World()
        try await Self.told(world, "no word")
        if rearmed {
            world.stopped = true
            world.controller.setReplies(true)
            #expect(world.asks == 1 && world.kept as? String == "noWord", "asked: nothing is removed yet")
            world.stopped = false
            world.controller.stopCleared(asked: true)
        } else {
            world.controller.setReplies(true)
        }
        #expect(world.kept == nil && world.clears == 2 && world.controller.note == nil)
        await world.spin { world.controller.phase == .on }
        #expect(world.controller.phase == .on)
        world.controller.shutdown()
        let next = try world.relaunched()
        next.controller.reconcile()
        await next.spin { next.controller.phase == .on }
        #expect(next.controller.phase == .on && next.controller.note == nil)
        next.controller.shutdown()
    }

    /// It is removed on every such on, whatever the key held and whether or
    /// not a note stood.
    @Test func everyConfirmedOnRemovesWhatIsKept() async throws {
        for kept in [nil, "command", "another text", 7] as [Any?] {
            let world = try World(kept: kept)
            await world.turnOn()
            #expect(world.clears == 1 && world.kept == nil && !world.lines.contains(.noteNotCleared), "\(String(describing: kept))")
            world.controller.shutdown()
        }
    }

    /// A later firing's code takes the place of the earlier one's, and the
    /// next launch shows the later one.
    @Test func aLaterFiringsCodeReplacesTheEarlierOne() async throws {
        let world = try World()
        try await Self.told(world, "kept")
        world.takesClear = false
        await world.turnOn()
        #expect(world.kept as? String == "unconfirmed", "vacuity: the first code is still there")
        try Self.fire(world, "command")
        await world.spin { world.controller.note == .command }
        #expect(world.kept as? String == "command" && world.noteWrites == [.unconfirmed, .command])
        let next = try world.relaunched()
        #expect(next.controller.note == .command)
    }

    /// A firing the main actor hears after a quit began keeps its code too,
    /// in the same order.
    @Test func aFiringHeardAfterAQuitKeepsItsCode() async throws {
        let world = try World()
        await world.turnOn()
        try Self.fire(world, "no word")
        #expect(world.told.next() == .noWord)
        world.controller.shutdown()
        #expect(world.kept == nil, "vacuity: the main actor's step has not run yet")
        await world.spin { world.controller.note != nil }
        let last: [RepliesWorld.Step] = [.ended(.quit), .ended(.repliesOff), .noted(.noWord), .switched(false)]
        #expect(Array(world.steps.suffix(4)) == last, "\(world.steps)")
        #expect(world.kept as? String == "noWord" && world.stored as? Bool == false)
        let next = try world.relaunched()
        #expect(next.controller.note == .noWord && next.controller.phase == .off)
    }

    // MARK: - What the store takes

    /// A code that does not read back as written is one closed code: the note
    /// shows in this run, and Replies stay off all the same, at the next
    /// launch too.
    @Test func aCodeThatIsNotReadBackStillShowsTheNote() async throws {
        let world = try World()
        world.takesNote = false
        try await Self.told(world)
        #expect(world.controller.note == .command && world.kept == nil)
        #expect(world.lines.filter { $0 == .noteNotReadBack }.count == 1, "\(world.lines)")
        world.stored = true
        world.controller.reconcile()
        await world.settle()
        #expect(world.controller.phase == .off && world.controller.note == .command)
        world.expectNothingRuns("the code not read back")
        world.stored = false
        let next = try world.relaunched()
        next.controller.reconcile()
        await next.settle()
        #expect(next.controller.phase == .off && next.controller.note == nil && next.lines.isEmpty)
    }

    /// Another note's code standing in its place is not read back as written
    /// either.
    @Test func anotherCodeInItsPlaceIsNotReadBack() async throws {
        let world = try World()
        await world.turnOn()
        world.kept = "unconfirmed"
        world.takesNote = false
        try Self.fire(world, "command")
        await world.spin { world.controller.note != nil }
        #expect(world.controller.note == .command && world.lines.filter { $0 == .noteNotReadBack }.count == 1, "\(world.lines)")
    }

    /// The code taken and the off not: this run stays off with the note, and
    /// so does the next launch, though the stored switch reads on.
    @Test func theCodeAloneKeepsTheNextLaunchOff() async throws {
        let world = try World()
        await world.turnOn()
        world.takesOff = false
        try Self.fire(world, "kept")
        await world.spin { world.controller.note != nil }
        #expect(world.stored as? Bool == true && world.kept as? String == "unconfirmed", "vacuity: the code alone was taken")
        #expect(world.controller.phase == .off && world.lines.last == .offNotReadBack, "\(world.lines)")
        let next = try world.relaunched()
        next.controller.reconcile()
        await next.settle()
        #expect(next.controller.phase == .off && next.controller.state.offKept && next.controller.note == .unconfirmed)
        #expect(next.built == 0 && next.readings.isEmpty && next.steps.isEmpty)
    }

    /// A removal that does not read back as gone is one closed code, and the
    /// owner's on stands for this run, whatever is read later. A launch that
    /// finds the code is off with the note until the owner turns Replies on.
    @Test func aCodeThatIsNotRemovedLeavesTheOwnersOnInForce() async throws {
        let world = try World()
        try await Self.told(world)
        world.takesClear = false
        await world.turnOn()
        #expect(world.kept as? String == "command", "vacuity: the code is still there")
        #expect(world.lines.filter { $0 == .noteNotCleared }.count == 1 && world.controller.note == nil, "\(world.lines)")
        for _ in 0..<2 { world.controller.reconcile() }
        await world.settle()
        #expect(world.controller.phase == .on && world.controller.note == nil, "the code counts at a launch alone")
        // Nor once Replies are off again.
        world.stored = false
        for _ in 0..<2 { world.controller.reconcile() }
        #expect(world.controller.phase == .off && world.controller.note == nil)
        world.stored = true
        let next = try world.relaunched()
        next.controller.reconcile()
        #expect(next.controller.phase == .off && next.controller.note == .command && next.readings.isEmpty)
        await next.turnOn()
        #expect(next.kept == nil && next.controller.note == nil && !next.lines.contains(.noteNotCleared))
        next.controller.shutdown()
        world.controller.shutdown()
    }

    /// A stored value that is none of the three codes names no note, is left
    /// as it is and is one closed code; the stored switch is read as ever.
    @Test func aValueThatIsNoCodeNamesNoNoteAndIsLeftAsItIs() async throws {
        for value in RepliesPolicyTests.noNotes {
            let world = try World(stored: true, kept: value)
            #expect(world.controller.note == nil && world.lines == [.noteUnknown], "\(value): \(world.lines)")
            world.controller.reconcile()
            await world.spin { world.controller.phase == .on }
            #expect(world.controller.phase == .on && world.controller.note == nil, "\(value)")
            #expect(world.lines == [.noteUnknown, .listening], "\(value): \(world.lines)")
            #expect(world.steps == [.reading] && world.noteReads == 1, "\(value): \(world.steps)")
            let left: String? = world.kept.map { String(describing: $0) }
            #expect(left == String(describing: value), "left where it is")
            world.controller.shutdown()
        }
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

    // AMENDED (#425, deliberate): it shows one line too, until a start that
    // makes the file (was: one code alone).
    @Test func anArmedFileThatCannotBeMadeIsOneCodeAndOneLineAndChangesNothingElse() async throws {
        let world = try World()
        try FileManager.default.createDirectory(atPath: world.armedFile, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: world.link.root.path + "/link")
        world.controller.setReplies(true)
        await world.spin { world.controller.phase == .on }
        #expect(world.controller.phase == .on && world.lines == [.listening, .armedFileNotMade] && world.link.socketExists)
        #expect(world.controller.trouble == .sessions && world.values == [true])
        world.controller.reconcile()
        await world.settle()
        #expect(world.controller.trouble == .sessions && world.lines == [.listening, .armedFileNotMade], "an opening makes no file")
        // Its place free again: an off and an on make it.
        try FileManager.default.removeItem(atPath: world.armedFile)
        world.controller.setReplies(false)
        #expect(world.controller.trouble == nil)
        await world.turnOn()
        #expect(world.controller.trouble == nil && world.built == 1)
        let lines: [RepliesAudit] = [.listening, .armedFileNotMade, .ended(.repliesOff), .listening]
        #expect(world.lines == lines, "\(world.lines)")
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
                                              stop: ({ false }, {}), unpaired: {}, offered: { _ in }, halted: { told.put($0) })
        #expect(host.start() && link.socketExists)
        let session = link.session()
        #expect(session.say(ReplyLinkWorld.hello()) && session.say(.trip(.command)))
        #expect(told.next() == .command && !link.socketExists)
        host.kill(.quit)
    }

    /// What each of the offer flow's codes tells the policy: that an offer
    /// was published, that its save failed, or that iCloud did not answer.
    @Test func eachOfTheFlowsCodesIsToldAsItsOwnReport() {
        let told: [ReplyOfferLine: RepliesOfferReport] = [
            .published: .published, .notSaved: .notSaved, .stopUnread: .unanswered, .notConfirmed: .unanswered,
        ]
        for line in ReplyOfferLine.allCases {
            #expect(RepliesController.offerReport(line) == told[line], "\(line)")
        }
        // AMENDED (#429, deliberate): eighteen, with a tail not asked for and
        // the three of the tries and the looks (was: fourteen).
        #expect(ReplyOfferLine.allCases.count == 18)
    }

    /// Which refusals of the signer tell the policy that this Mac's key did
    /// not sign: three, and none of them is told as no pairing.
    @Test func threeRefusalsSayTheKeyDidNotSignAndNoneOfThemSaysNoPairing() {
        let signs: Set<MacSignerRefusal> = [.restoreRefused, .keyMismatch, .signatureRefused]
        for refusal in MacSignerRefusal.allCases {
            let expected: RepliesOfferReport? = signs.contains(refusal) ? .notSigned : nil
            #expect(RepliesController.refusalReport(refusal) == expected, "\(refusal)")
            #expect(expected == nil || !RepliesController.saysUnpaired(refusal), "\(refusal): one road alone")
        }
        #expect(MacSignerRefusal.allCases.count == 8)
    }

    /// Whether `step`, run on another thread, returns while this one holds
    /// the main actor. One that waits for it is let go after 5 s.
    static func returnsWhileTheMainActorIsBusy(_ step: @escaping @Sendable () -> Void) -> Bool {
        let returned = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            step()
            returned.signal()
        }
        return returned.wait(timeout: .now() + 5) == .success
    }

    /// The hand-over of what became of an offer returns while the main actor
    /// is busy, which hears it once it is free; once the controller is gone
    /// it does nothing.
    @Test func theHandOverOfAReportWaitsForNothing() async throws {
        var world: World? = try World()
        await world?.turnOn()
        let sink = RepliesController.offeredSink(controller: try #require(world?.controller))
        #expect(Self.returnsWhileTheMainActorIsBusy { sink(.notSaved) })
        #expect(world?.controller.trouble == nil, "and what it handed over has not run yet")
        await world?.spin { world?.controller.trouble != nil }
        #expect(world?.controller.trouble == .iCloud)
        world?.controller.shutdown()
        weak var gone = world?.controller
        world = nil
        #expect(gone == nil, "the hand-over does not keep the controller")
        #expect(Self.returnsWhileTheMainActorIsBusy { sink(.notSaved) })
        try? await Task.sleep(nanoseconds: 150_000_000)
        #expect(gone == nil)
    }

    @Test func theLogCarriesClosedCodesOnly() {
        #expect([RepliesAudit.listening, .listenFailed, .armedFileNotMade, .armedFileNotRemoved, .offNotReadBack].map(\.code)
                == ["replies.listening", "replies.listenFailed", "replies.armed.notMade", "replies.armed.notRemoved",
                    "replies.off.notReadBack"])
        let notes: [RepliesAudit] = [.noteNotReadBack, .noteNotCleared, .noteUnknown]
        let codes: [String] = ["replies.note.notReadBack", "replies.note.notCleared", "replies.note.unknown"]
        #expect(notes.map(\.code) == codes)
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
