// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import NapCatWire
import Testing
@testable import NapCat

/// The Mac's reply slots: every cell of the slot table, the caps and rates,
/// the three clocks, the reply wire's numbers and codes, and the locks that
/// keep the commit at one site and the slots out of every file and
/// preference. Clocks are injected readings; replies are the verifier's
/// own, over a software key.
struct ReplySlotTableTests {
    typealias Fixtures = ReplyFixtures

    /// The Replies switch as the table reads it, counted.
    final class Latch: @unchecked Sendable {
        var on = true
        private(set) var reads = 0

        func read() -> Bool {
            reads += 1
            return on
        }
    }

    /// The lifetime setting as the table reads it, counted.
    final class Setting: @unchecked Sendable {
        var seconds: Int
        private(set) var reads = 0

        init(_ seconds: Int) { self.seconds = seconds }

        func read() -> Int {
            reads += 1
            return seconds
        }
    }

    /// Slot IDs handed out in order: the first is the fixtures' slot.
    final class IDs: @unchecked Sendable {
        private var next: UInt64 = 0

        func make() -> ReplySlotID? {
            next += 1
            return next == 1 ? Fixtures.slotID : ReplySlotID(high: 0xa5a5, low: next)
        }
    }

    static func table(_ latch: Latch = Latch(), _ setting: Setting = Setting(600)) -> ReplySlotTable {
        let ids = IDs()
        return ReplySlotTable(repliesOn: { latch.read() }, lifetime: { setting.read() }, newSlotID: { ids.make() })
    }

    static func link(_ value: UInt64, conversation: Int = 0, episode: Int = 0) -> ReplyLinkBinding {
        ReplyLinkBinding(link: ReplyLinkID(value: value), conversation: conversation, episode: episode)
    }

    static let session = "session-0001"

    /// Mints on `link` at `seconds`, expecting a slot.
    static func mint(_ table: inout ReplySlotTable, _ link: ReplyLinkBinding = link(1), at seconds: Double = 0,
                     session: String = session) throws -> ReplySlotID {
        let (mint, _) = table.mint(on: link, sessionID: session, shown: Fixtures.shown, now: Fixtures.at(seconds))
        guard case .minted(let id, _, _) = mint else { throw MintError.refused(mint) }
        return id
    }

    enum MintError: Error { case refused(ReplyMint) }

    /// The verifier's reply for the open slot `id`.
    static func reply(_ table: ReplySlotTable, _ id: ReplySlotID, text: [UInt8] = Fixtures.text) throws -> VerifiedReply {
        let open = try #require(table.openSlot(id))
        return try Fixtures.accepted(open, text: text)
    }

    enum State: String, CaseIterable { case open, preparing, committed }

    /// A table holding one slot on link 1, minted at 0, in `state`: prepared
    /// at 1 s, committed at 1.5 s.
    static func holding(_ state: State, latch: Latch = Latch()) throws -> (ReplySlotTable, ReplySlotID) {
        var table = Self.table(latch)
        let id = try mint(&table)
        guard state != .open else { return (table, id) }
        _ = table.apply(.reply(try reply(table, id)), now: Fixtures.at(1))
        guard state == .committed else { return (table, id) }
        let step = table.apply(.ready(id, link(1), sessionID: session), now: Fixtures.at(1.5))
        #expect(step.effects.contains { if case .commitText = $0 { return true } else { return false } }, "vacuity: committed")
        return (table, id)
    }

    /// The statuses a step asks for, as (code, reply byte count).
    static func statuses(_ step: ReplySlotStep) -> [(ReplyStatusCode, Int)] {
        step.effects.compactMap { if case .status(_, let code, let reply) = $0 { return (code, reply.count) } else { return nil } }
    }

    /// Every status `step` asks for, as the wire takes it: its code reads
    /// as one of the wire's, carries a reply digest that code allows, and
    /// the status builder builds it (over a stand-in pairing and time).
    static func wireStatusFailures(_ step: ReplySlotStep) -> [String] {
        var failures: [String] = []
        for effect in step.effects {
            guard case .status(let id, let code, let reply) = effect else { continue }
            guard let wire = ReplyWire.StatusCode.read(code.rawValue) else {
                failures.append("'\(code.rawValue)' is not a wire code")
                continue
            }
            if !wire.allowsReply(byteCount: reply.count) {
                failures.append("'\(code.rawValue)' with a \(reply.count)-byte reply digest is not one the wire allows")
            }
            let message = ReplySigning.statusMessage(wireVersion: ReplyWire.wireVersion, pairing: Self.statusPairing, slot: id.bytes, code: wire,
                                                     time: Fixtures.baseWall, replyDigest: reply)
            if message == nil { failures.append("'\(code.rawValue)' with a \(reply.count)-byte reply digest: no status message") }
        }
        return failures
    }

    static let statusPairing: [UInt8] = [UInt8](repeating: 0x65, count: 32)

    /// How many statuses `step` asks for.
    static func statusCount(_ step: ReplySlotStep) -> Int { statuses(step).count }

    static func cancels(_ step: ReplySlotStep) -> Int {
        step.effects.filter { if case .cancel = $0 { return true } else { return false } }.count
    }

    static func closes(_ step: ReplySlotStep) -> Int {
        step.effects.filter { if case .closeLink = $0 { return true } else { return false } }.count
    }

    static func commits(_ step: ReplySlotStep) -> [ReplyCommit] {
        step.effects.compactMap { if case .commitText(let commit) = $0 { return commit } else { return nil } }
    }

    static func phase(_ table: ReplySlotTable, _ id: ReplySlotID) -> State? {
        guard let slot = table.slots.first(where: { $0.id == id }) else { return nil }
        switch slot.phase {
        case .open: return .open
        case .preparing: return .preparing
        case .committed: return .committed
        }
    }

    // MARK: - Minting

    @Test func aMintOpensOneSlotWithItsSignedTimes() throws {
        var table = Self.table()
        let (mint, step) = table.mint(on: Self.link(1), sessionID: Self.session, shown: Fixtures.shown, now: Fixtures.at(0))
        #expect(mint == .minted(Fixtures.slotID, minted: Fixtures.baseWall, expires: Fixtures.baseWall + 600))
        #expect(step.effects.isEmpty && step.audit == [.minted(Fixtures.slotID)])
        #expect(table.openSlot(Fixtures.slotID) == ReplyOpenSlot(id: Fixtures.slotID, shown: Fixtures.shown))
        #expect(table.openSlot(Fixtures.otherSlotID) == nil)
        // A shown digest that is not 32 bytes mints nothing.
        let (short, _) = table.mint(on: Self.link(2), sessionID: Self.session, shown: Array(Fixtures.shown.prefix(31)), now: Fixtures.at(0))
        #expect(short == .refused(.shownDigest))
        for wall in [-1, ReplyClock.latestWall] {
            let (refused, _) = table.mint(on: Self.link(3), sessionID: Self.session, shown: Fixtures.shown, now: Fixtures.at(0, wall: wall))
            #expect(refused == .refused(.wallClock), "wall \(wall)")
        }
    }

    /// The default source of slot IDs is the system's random source: 64
    /// draws are all IDs, all distinct, and both halves vary.
    @Test func freshSlotIDsAreRandom() throws {
        var drawn: [ReplySlotID] = []
        for _ in 0..<64 { drawn.append(try #require(ReplySlotID.random())) }
        #expect(Set(drawn).count == 64, "64 draws, 64 IDs")
        let highs: Set<UInt64> = Set(drawn.map(\.high))
        let lows: Set<UInt64> = Set(drawn.map(\.low))
        #expect(highs.count > 1 && lows.count > 1, "both halves vary")
    }

    /// The lifetime is the setting held to the cap and the ceiling, read
    /// once at the mint; a setting below the floor mints nothing; a later
    /// change of the setting never moves a slot's end.
    @Test func theLifetimeIsReadOnceAtTheMintAndHeldToTheCap() throws {
        for (setting, expected) in [(3_600, 600), (1_800, 600), (600, 600), (300, 300)] {
            let lifetime = Setting(setting)
            var table = Self.table(Latch(), lifetime)
            let (mint, _) = table.mint(on: Self.link(1), sessionID: Self.session, shown: Fixtures.shown, now: Fixtures.at(0))
            #expect(mint == .minted(Fixtures.slotID, minted: Fixtures.baseWall, expires: Fixtures.baseWall + expected), "setting \(setting)")
            #expect(lifetime.reads == 1, "read once, at the mint")
        }
        for setting in [299, 0, -5] {
            var table = Self.table(Latch(), Setting(setting))
            let (mint, _) = table.mint(on: Self.link(1), sessionID: Self.session, shown: Fixtures.shown, now: Fixtures.at(0))
            #expect(mint == .refused(.lifetime), "setting \(setting)")
            #expect(table.slots.isEmpty)
        }
        #expect(ReplySlotTable.lifetimeCapSeconds == 600 && ReplySlotTable.lifetimeCeilingSeconds == 3_600
                && ReplySlotTable.lifetimeCapSeconds <= ReplySlotTable.lifetimeCeilingSeconds)
        // The setting raised after the mint: the slot still ends at 300.
        let lifetime = Setting(300)
        var table = Self.table(Latch(), lifetime)
        let id = try Self.mint(&table)
        lifetime.seconds = 600
        #expect(Self.statuses(table.apply(.tick, now: Fixtures.at(299.9))).isEmpty && table.openSlot(id) != nil)
        let ended = table.apply(.tick, now: Fixtures.at(300))
        #expect(Self.statuses(ended).map(\.0) == [.expired] && table.slots.isEmpty)
        #expect(lifetime.reads == 1, "never read again after the mint")
    }

    // MARK: - The reply wire's numbers and codes

    /// The table's lifetime floor, cap and ceiling are the wire's; for every
    /// setting, a slot is minted only at or above the floor, and its signed
    /// times give the offer a life the phone accepts and the offer's builder
    /// takes.
    @Test func theLifetimeNumbersAreTheWires() throws {
        #expect(ReplySlotTable.lifetimeFloorSeconds == ReplyWire.minOfferLifetimeSeconds)
        #expect(ReplySlotTable.lifetimeCapSeconds == ReplyWire.offerLifetimeCapSeconds)
        #expect(ReplySlotTable.lifetimeCeilingSeconds == ReplyWire.maxOfferLifetimeSeconds)
        var minted = 0
        for setting in [-1, 0, 299, 300, 301, 599, 600, 601, 3_600, 3_601, Int.max] {
            var table = Self.table(Latch(), Setting(setting))
            let (mint, _) = table.mint(on: Self.link(1), sessionID: Self.session, shown: Fixtures.shown, now: Fixtures.at(0))
            switch mint {
            case .refused(let refusal):
                #expect(setting < ReplyWire.minOfferLifetimeSeconds && refusal == .lifetime, "setting \(setting): \(refusal)")
            case .minted(let id, let mintedAt, let expires):
                minted += 1
                #expect(setting >= ReplyWire.minOfferLifetimeSeconds, "setting \(setting) is below the floor")
                #expect(ReplyWire.isOfferLifetimeValid(minted: mintedAt, expires: expires), "setting \(setting)")
                let offer = ReplySigning.offerMessage(wireVersion: ReplyWire.wireVersion, pairing: Self.statusPairing, slot: id.bytes, kind: .idle,
                                                      minted: mintedAt, expires: expires, shown: Fixtures.shown)
                #expect(offer != nil, "setting \(setting): the offer's builder takes the signed times")
            }
        }
        #expect(minted == 8, "vacuity: the eight settings at or above the floor mint (\(minted))")
    }

    /// The seven codes a slot ends with are the wire's seven, spelled as
    /// its tokens, in order.
    @Test func theStatusCodesAreTheWires() {
        #expect(ReplyStatusCode.allCases.map(\.rawValue) == ReplyWire.StatusCode.allCases.map(\.token))
        #expect(ReplyStatusCode.allCases.count == 7)
    }

    // MARK: - Caps and rates

    /// One slot per link and eight in all: a mint past either is refused and
    /// nothing open is displaced or touched.
    @Test func aSecondSlotOnALinkAndANinthAreRefusedNothingDisplaced() throws {
        var table = Self.table()
        let first = try Self.mint(&table, Self.link(1))
        let (second, step) = table.mint(on: Self.link(1), sessionID: Self.session, shown: Fixtures.shown, now: Fixtures.at(40))
        #expect(second == .refused(.linkHasSlot) && step.effects.isEmpty && step.audit == [.mintRefused(.linkHasSlot)])
        #expect(table.openSlot(first) != nil)
        for value in 2...8 { _ = try Self.mint(&table, Self.link(UInt64(value))) }
        let open: [ReplySlotID] = table.slots.map(\.id)
        #expect(open.count == 8)
        let (ninth, ninthStep) = table.mint(on: Self.link(9), sessionID: Self.session, shown: Fixtures.shown, now: Fixtures.at(1))
        #expect(ninth == .refused(.tableFull) && ninthStep.effects.isEmpty)
        #expect(table.slots.map(\.id) == open, "nothing displaced")
        // A slot that ends frees its place.
        _ = table.apply(.withdrawal(ReplyLinkID(value: 3), .leftIdle), now: Fixtures.at(2))
        #expect(try Self.mint(&table, Self.link(9), at: 2) != first)
    }

    /// Mints on a link at least 30 s apart and at most 20 an hour; at most
    /// 60 an hour in all, on the continuous clock.
    @Test func theMintRatesHold() throws {
        var table = Self.table()
        _ = try Self.mint(&table, Self.link(1), at: 0)
        _ = table.apply(.withdrawal(ReplyLinkID(value: 1), .turnStarted), now: Fixtures.at(1))
        let (soon, _) = table.mint(on: Self.link(1), sessionID: Self.session, shown: Fixtures.shown, now: Fixtures.at(29.9))
        #expect(soon == .refused(.linkTooSoon))
        _ = try Self.mint(&table, Self.link(1), at: 30)
        // Twenty in an hour on one link, then none until the first is an hour old.
        var hourly = Self.table()
        for index in 0..<20 {
            _ = try Self.mint(&hourly, Self.link(1), at: Double(index) * 30)
            _ = hourly.apply(.withdrawal(ReplyLinkID(value: 1), .turnStarted), now: Fixtures.at(Double(index) * 30 + 1))
        }
        let (twentyFirst, _) = hourly.mint(on: Self.link(1), sessionID: Self.session, shown: Fixtures.shown, now: Fixtures.at(3_599))
        #expect(twentyFirst == .refused(.linkHourly))
        _ = try Self.mint(&hourly, Self.link(1), at: 3_600)
        // Sixty in an hour in all.
        var all = Self.table()
        for value in 1...60 {
            _ = try Self.mint(&all, Self.link(UInt64(value)), at: Double(value))
            _ = all.apply(.withdrawal(ReplyLinkID(value: UInt64(value)), .turnStarted), now: Fixtures.at(Double(value) + 0.5))
        }
        let (sixtyFirst, _) = all.mint(on: Self.link(61), sessionID: Self.session, shown: Fixtures.shown, now: Fixtures.at(100))
        #expect(sixtyFirst == .refused(.hourly))
        _ = try Self.mint(&all, Self.link(61), at: 3_601.5)
        // A clock that ran backwards counts as too soon.
        var back = Self.table()
        _ = try Self.mint(&back, Self.link(1), at: 100)
        _ = back.apply(.withdrawal(ReplyLinkID(value: 1), .turnStarted), now: Fixtures.at(101))
        let (earlier, _) = back.mint(on: Self.link(1), sessionID: Self.session, shown: Fixtures.shown, now: Fixtures.at(50))
        #expect(earlier == .refused(.linkTooSoon))
    }

    // MARK: - Every cell of the table

    /// What one event does to one slot: the status it asks for (code and
    /// reply bytes), a cancel, a closed link, the kill path, or no change.
    struct Cell {
        let status: (ReplyStatusCode, Int)?
        let cancel: Bool
        let close: Bool
        let killPath: Bool
        let stays: State?

        static func ends(_ code: ReplyStatusCode, _ bytes: Int, cancel: Bool = false, close: Bool = false, killPath: Bool = false) -> Cell {
            Cell(status: (code, bytes), cancel: cancel, close: close, killPath: killPath, stays: nil)
        }

        static func stays(_ state: State) -> Cell { Cell(status: nil, cancel: false, close: false, killPath: false, stays: state) }

        /// Ends with no status (an Unpair or a pairing not live).
        static func silent(cancel: Bool) -> Cell { Cell(status: nil, cancel: cancel, close: false, killPath: false, stays: nil) }
    }

    /// The events of the table, each with its three cells (open, preparing,
    /// committed), applied 0.5 s after the state was reached (ticks at the
    /// lifetime's end and past the windows apart).
    static let link1 = ReplyLinkID(value: 1)
    static func rows() throws -> [(String, (ReplySlotID) -> ReplySlotEvent, Double, [State: Cell])] {
        let binding = Self.link(1)
        let verified = try Fixtures.accepted()
        var rows: [(String, (ReplySlotID) -> ReplySlotEvent, Double, [State: Cell])] = []
        rows.append(("a verified reply", { _ in .reply(verified) }, 0.5,
                     [.open: .stays(.preparing), .preparing: .stays(.preparing), .committed: .stays(.committed)]))
        for action in [ReplyLocalAction.prompt, .command, .stop] {
            rows.append(("local \(action)", { _ in .local(link1, action) }, 0.5,
                         [.open: .ends(.answeredAtMac, 0), .preparing: .ends(.answeredAtMac, 32, cancel: true), .committed: .stays(.committed)]))
        }
        for withdrawal in [ReplyWithdrawal.turnStarted, .deliveryReceived, .leftIdle, .conversationSwapped, .sessionEnded] {
            rows.append(("withdrawal \(withdrawal)", { _ in .withdrawal(link1, withdrawal) }, 0.5,
                         [.open: .ends(.withdrawn, 0), .preparing: .ends(.withdrawn, 32, cancel: true), .committed: .stays(.committed)]))
        }
        rows.append(("link closed", { _ in .linkEnded(link1, .closed) }, 0.5,
                     [.open: .ends(.withdrawn, 0), .preparing: .ends(.withdrawn, 32), .committed: .ends(.unconfirmed, 32)]))
        for end in [ReplyLinkEnd.tripwire, .badFrame] {
            rows.append(("link \(end)", { _ in .linkEnded(link1, end) }, 0.5,
                         [.open: .ends(.withdrawn, 0, close: true), .preparing: .ends(.withdrawn, 32, close: true),
                          .committed: .ends(.unconfirmed, 32, close: true)]))
        }
        rows.append(("trip", { _ in .trip(link1) }, 0.5,
                     [.open: .ends(.withdrawn, 0, close: true, killPath: true), .preparing: .ends(.withdrawn, 32, close: true, killPath: true),
                      .committed: .ends(.unconfirmed, 32, close: true, killPath: true)]))
        for cause in [ReplyKillCause.repliesOff, .remoteStop, .quit] {
            rows.append(("kill \(cause)", { _ in .kill(cause) }, 0.5,
                         [.open: .ends(.withdrawn, 0), .preparing: .ends(.withdrawn, 32, cancel: true), .committed: .ends(.unconfirmed, 32)]))
        }
        for cause in [ReplyKillCause.unpaired, .pairingNotLive, .pairingReplaced] {
            rows.append(("kill \(cause)", { _ in .kill(cause) }, 0.5,
                         [.open: .silent(cancel: false), .preparing: .silent(cancel: true), .committed: .silent(cancel: false)]))
        }
        rows.append(("the offer not saved", { .offerEnded($0, .notSaved) }, 0.5,
                     [.open: .silent(cancel: false), .preparing: .stays(.preparing), .committed: .stays(.committed)]))
        rows.append(("the offer not known to be saved", { .offerEnded($0, .notConfirmed) }, 0.5,
                     [.open: .ends(.withdrawn, 0), .preparing: .stays(.preparing), .committed: .stays(.committed)]))
        rows.append(("an unverified record", { .unverified($0) }, 0.5,
                     [.open: .stays(.open), .preparing: .stays(.preparing), .committed: .stays(.committed)]))
        rows.append(("ready inside 2 s, every binding equal", { .ready($0, binding, sessionID: session) }, 0.5,
                     [.open: .ends(.withdrawn, 0, close: true), .preparing: .stays(.committed), .committed: .ends(.unconfirmed, 32, close: true)]))
        rows.append(("ready at 2.5 s", { .ready($0, binding, sessionID: session) }, 2.5,
                     [.open: .ends(.withdrawn, 0, close: true), .preparing: .ends(.notDelivered, 32, cancel: true),
                      .committed: .ends(.unconfirmed, 32, close: true)]))
        rows.append(("ready for another slot", { _ in .ready(Fixtures.otherSlotID, binding, sessionID: session) }, 0.5,
                     [.open: .ends(.withdrawn, 0, close: true), .preparing: .ends(.notDelivered, 32, cancel: true),
                      .committed: .ends(.unconfirmed, 32, close: true)]))
        rows.append(("ready from another conversation", { .ready($0, Self.link(1, conversation: 1), sessionID: session) }, 0.5,
                     [.open: .ends(.withdrawn, 0, close: true), .preparing: .ends(.notDelivered, 32, cancel: true),
                      .committed: .ends(.unconfirmed, 32, close: true)]))
        rows.append(("ready from another episode", { .ready($0, Self.link(1, episode: 1), sessionID: session) }, 0.5,
                     [.open: .ends(.withdrawn, 0, close: true), .preparing: .ends(.notDelivered, 32, cancel: true),
                      .committed: .ends(.unconfirmed, 32, close: true)]))
        rows.append(("ready under another session ID", { .ready($0, binding, sessionID: "session-0002") }, 0.5,
                     [.open: .ends(.withdrawn, 0, close: true), .preparing: .ends(.withdrawn, 32, close: true),
                      .committed: .ends(.unconfirmed, 32, close: true)]))
        rows.append(("notReady", { .notReady($0, link: link1) }, 0.5,
                     [.open: .ends(.withdrawn, 0, close: true), .preparing: .ends(.notDelivered, 32, cancel: true),
                      .committed: .ends(.unconfirmed, 32, close: true)]))
        rows.append(("result started inside the start window", { .result($0, link: link1, .started) }, 0.5,
                     [.open: .ends(.withdrawn, 0, close: true), .preparing: .ends(.withdrawn, 32, close: true), .committed: .ends(.delivered, 32)]))
        rows.append(("result dropped", { .result($0, link: link1, .dropped) }, 0.5,
                     [.open: .ends(.withdrawn, 0, close: true), .preparing: .ends(.withdrawn, 32, close: true),
                      .committed: .ends(.notDelivered, 32)]))
        rows.append(("result started after the start window", { .result($0, link: link1, .started) }, 5.5,
                     [.open: .ends(.withdrawn, 0, close: true), .preparing: .ends(.notDelivered, 32, cancel: true),
                      .committed: .ends(.unconfirmed, 32)]))
        rows.append(("result for another slot", { _ in .result(Fixtures.otherSlotID, link: link1, .started) }, 0.5,
                     [.open: .ends(.withdrawn, 0, close: true), .preparing: .ends(.withdrawn, 32, close: true),
                      .committed: .ends(.unconfirmed, 32, close: true)]))
        rows.append(("no result inside the start window", { _ in .tick }, 5.5,
                     [.open: .stays(.open), .preparing: .ends(.notDelivered, 32, cancel: true), .committed: .ends(.unconfirmed, 32)]))
        return rows
    }

    @Test func everyCellOfTheTable() throws {
        let rows = try Self.rows()
        #expect(rows.count == 34, "vacuity: \(rows.count) rows")
        let starts: [State: Double] = [.open: 0, .preparing: 1, .committed: 1.5]
        var wireStatuses = 0
        for (name, event, after, cells) in rows {
            for state in State.allCases {
                let (start, id) = try Self.holding(state)
                var table = start
                let cell = try #require(cells[state])
                let step = table.apply(event(id), now: Fixtures.at(try #require(starts[state]) + after))
                let label = "\(name), \(state.rawValue)"
                #expect(Self.wireStatusFailures(step).isEmpty, "\(label): \(Self.wireStatusFailures(step))")
                wireStatuses += Self.statusCount(step)
                if let status = cell.status {
                    let got = Self.statuses(step)
                    #expect(got.count == 1 && got.first?.0 == status.0 && got.first?.1 == status.1, "\(label): \(got)")
                    #expect(table.slots.isEmpty, "\(label): the slot ends")
                } else if let stays = cell.stays {
                    #expect(Self.statuses(step).isEmpty && Self.phase(table, id) == stays, "\(label): stays \(stays.rawValue)")
                } else {
                    #expect(Self.statuses(step).isEmpty && table.slots.isEmpty, "\(label): ends with no status")
                }
                #expect(Self.cancels(step) == (cell.cancel ? 1 : 0), "\(label): cancels \(Self.cancels(step))")
                #expect(Self.closes(step) == (cell.close ? 1 : 0), "\(label): closes \(Self.closes(step))")
                #expect(step.effects.contains(.killPath) == cell.killPath, "\(label): kill path")
                let delivered: Bool = Self.statuses(step).contains { $0.0 == .delivered }
                #expect(!delivered || (state == .committed && name.hasPrefix("result started inside")), "\(label): delivered")
            }
        }
        #expect(wireStatuses > 60, "vacuity: every status of the table is read as the wire's (\(wireStatuses))")
    }

    /// The lifetime and the Mac having slept since the mint: an open or
    /// preparing slot ends `expired` (with a `cancel` once preparing); a
    /// committed one waits for its result.
    @Test func theLifetimeAndASleepEndAnOfferAndACommittedSlotWaits() throws {
        for (name, now) in [("the lifetime over", Fixtures.at(600)), ("the Mac slept", Fixtures.at(3, slept: 2.1))] {
            var open = try Self.holding(.open).0
            let openStep = open.apply(.tick, now: now)
            #expect(Self.statuses(openStep).map(\.0) == [.expired] && Self.statuses(openStep).map(\.1) == [0], "\(name), open")
            // Prepared just before.
            var preparing = Self.table()
            let id = try Self.mint(&preparing)
            let readyAt: Double = name == "the Mac slept" ? 1 : 599
            _ = preparing.apply(.reply(try Self.reply(preparing, id)), now: Fixtures.at(readyAt))
            let preparingStep = preparing.apply(.tick, now: now)
            #expect(Self.statuses(preparingStep).map(\.0) == [.expired] && Self.cancels(preparingStep) == 1, "\(name), preparing")
            // Committed just before: the result decides.
            var committed = Self.table()
            let slot = try Self.mint(&committed)
            _ = committed.apply(.reply(try Self.reply(committed, slot)), now: Fixtures.at(readyAt))
            _ = committed.apply(.ready(slot, Self.link(1), sessionID: Self.session), now: Fixtures.at(readyAt + 0.2))
            let committedStep = committed.apply(.tick, now: now)
            #expect(Self.statuses(committedStep).isEmpty && Self.phase(committed, slot) == .committed, "\(name), committed")
        }
    }

    // MARK: - The rows the acceptance names

    /// An unverified record never prepares a slot; the third ends an open one
    /// `refused`, with no reply hash; in preparing or committed it is
    /// counted for the log only.
    @Test func anUnverifiedRecordNeverBurnsAndTheThirdEndsRefused() throws {
        var table = Self.table()
        let id = try Self.mint(&table)
        for count in 1...2 {
            let step = table.apply(.unverified(id), now: Fixtures.at(Double(count)))
            #expect(step.effects.isEmpty && step.audit == [.unverifiedCounted(id, count)] && Self.phase(table, id) == .open)
        }
        let third = table.apply(.unverified(id), now: Fixtures.at(3))
        #expect(Self.statuses(third).map(\.0) == [.refused] && Self.statuses(third).map(\.1) == [0] && table.slots.isEmpty)
        #expect(Self.wireStatusFailures(third).isEmpty, "\(Self.wireStatusFailures(third))")
        // Two, then the verified reply still prepares.
        var again = Self.table()
        let slot = try Self.mint(&again)
        _ = again.apply(.unverified(slot), now: Fixtures.at(1))
        _ = again.apply(.unverified(slot), now: Fixtures.at(2))
        let reply = try Self.reply(again, slot)
        let prepared = again.apply(.reply(reply), now: Fixtures.at(3))
        #expect(prepared.effects == [.prepare(slot, link: Self.link1, textDigest: reply.textDigest)])
        for count in 3...6 {
            let step = again.apply(.unverified(slot), now: Fixtures.at(3.1))
            #expect(step.effects.isEmpty && step.audit == [.unverifiedCounted(slot, count)] && Self.phase(again, slot) == .preparing)
        }
    }

    /// The first verified reply wins: a second changes nothing and
    /// `prepare` goes out once, with the digest and never the text.
    @Test func theFirstVerifiedReplyWins() throws {
        var table = Self.table()
        let id = try Self.mint(&table)
        let first = try Self.reply(table, id)
        let second = try Self.reply(table, id, text: Array("another reply".utf8))
        let prepared = table.apply(.reply(first), now: Fixtures.at(1))
        #expect(prepared.effects == [.prepare(id, link: Self.link1, textDigest: first.textDigest)])
        let ignored = table.apply(.reply(second), now: Fixtures.at(1.2))
        #expect(ignored.effects.isEmpty && ignored.audit == [.ignored(id, .secondReply)])
        let committed = table.apply(.ready(id, Self.link(1), sessionID: Self.session), now: Fixtures.at(1.4))
        #expect(Self.commits(committed).map(\.text) == [first.text], "the first reply's text is the one committed")
        #expect(table.openSlot(id) == nil, "a slot that left open is no slot the verifier finds")
    }

    /// `ready` at 2.5 s cancels; with the switch off it emits no commit;
    /// the switch is read at the ready, right before the commit, and only
    /// there.
    @Test func readyLateOrWithTheSwitchOffCommitsNothing() throws {
        let latch = Latch()
        var late = try Self.holding(.preparing, latch: latch)
        let lateID = late.1
        let lateStep = late.0.apply(.ready(lateID, Self.link(1), sessionID: Self.session), now: Fixtures.at(3.5))
        #expect(Self.commits(lateStep).isEmpty && Self.cancels(lateStep) == 1 && Self.statuses(lateStep).map(\.0) == [.notDelivered])
        #expect(lateStep.audit.contains(.ended(lateID, .notDelivered, .readyLate)))
        #expect(latch.reads == 0, "minting and preparing never read the switch")
        let off = Latch()
        var held = try Self.holding(.preparing, latch: off)
        let id = held.1
        off.on = false
        let step = held.0.apply(.ready(id, Self.link(1), sessionID: Self.session), now: Fixtures.at(1.5))
        #expect(Self.commits(step).isEmpty && Self.cancels(step) == 1 && Self.statuses(step).map(\.0) == [.notDelivered])
        #expect(step.audit.contains(.ended(id, .notDelivered, .latchOff)) && off.reads == 1)
        let on = Latch()
        var good = try Self.holding(.preparing, latch: on)
        let goodStep = good.0.apply(.ready(good.1, Self.link(1), sessionID: Self.session), now: Fixtures.at(2.9))
        #expect(Self.commits(goodStep).count == 1 && on.reads == 1, "inside 2 s of the prepare, the switch on: one commit")
    }

    /// The commit carries the text once and the table keeps only the
    /// digest: no later effect or state holds the text.
    @Test func theCommitCarriesTheTextOnceAndTheTableDropsIt() throws {
        var table = Self.table()
        let id = try Self.mint(&table)
        let text = Array("a reply only the commit carries".utf8)
        let reply = try Self.reply(table, id, text: text)
        let prepared = table.apply(.reply(reply), now: Fixtures.at(1))
        let committed = table.apply(.ready(id, Self.link(1), sessionID: Self.session), now: Fixtures.at(1.5))
        #expect(Self.commits(prepared).isEmpty)
        #expect(Self.commits(committed).count == 1 && Self.commits(committed).first?.text == text
                && Self.commits(committed).first?.slot == id && Self.commits(committed).first?.link == Self.link1)
        guard case .committed(let digest, _, _) = try #require(table.slots.first).phase else {
            Issue.record("the slot is committed")
            return
        }
        #expect(digest == reply.textDigest)
        #expect(!Self.holds(table, text), "the table holds no text after the commit")
        var before = Self.table()
        let slot = try Self.mint(&before)
        _ = before.apply(.reply(try Self.reply(before, slot, text: text)), now: Fixtures.at(1))
        #expect(Self.holds(before, text), "vacuity: a preparing slot holds the text, and the search finds it")
        var later: [ReplySlotStep] = [table.apply(.ready(id, Self.link(1), sessionID: Self.session), now: Fixtures.at(1.6))]
        #expect(Self.commits(later[0]).isEmpty, "a second ready commits nothing")
        later.append(table.apply(.result(id, link: Self.link1, .started), now: Fixtures.at(2)))
        #expect(later.allSatisfy { Self.commits($0).isEmpty })
    }

    /// Whether any value inside `value` is exactly `bytes`.
    static func holds(_ value: Any, _ bytes: [UInt8]) -> Bool {
        if let found = value as? [UInt8], found == bytes { return true }
        return Mirror(reflecting: value).children.contains { holds($0.value, bytes) }
    }

    /// A late start is never Delivered: after the start window it ends `unconfirmed`
    /// and is logged; a start reported once the slot ended changes nothing.
    @Test func aLateStartIsNeverDelivered() throws {
        var held = try Self.holding(.committed)
        let id = held.1
        let step = held.0.apply(.result(id, link: Self.link1, .started), now: Fixtures.at(6.6))
        #expect(Self.statuses(step).map(\.0) == [.unconfirmed] && step.audit.contains(.lateStart(id)))
        let after = held.0.apply(.result(id, link: Self.link1, .started), now: Fixtures.at(6.7))
        #expect(Self.statuses(after).isEmpty && after.audit == [.ignored(id, .noSlot)])
        // Inside the start window it is delivered, and the reply hash rides along.
        var inTime = try Self.holding(.committed)
        let delivered = inTime.0.apply(.result(inTime.1, link: Self.link1, .started), now: Fixtures.at(6.5))
        #expect(Self.statuses(delivered).map(\.0) == [.delivered] && Self.statuses(delivered).map(\.1) == [32])
    }

    /// A session ID that differs at `ready` burns the slot with its own
    /// code and closes the link; IDs are compared byte for byte.
    @Test func aSessionIDMismatchAtReadyBurnsWithItsCode() throws {
        for claimed in ["session-0002", "", Self.session + " "] {
            var held = try Self.holding(.preparing)
            let id = held.1
            let step = held.0.apply(.ready(id, Self.link(1), sessionID: claimed), now: Fixtures.at(1.5))
            #expect(Self.commits(step).isEmpty && Self.closes(step) == 1 && Self.statuses(step).map(\.0) == [.withdrawn], "'\(claimed)'")
            #expect(step.audit.contains(.ended(id, .withdrawn, .sessionMismatch)))
            #expect(step.audit.allSatisfy { !$0.code.contains(claimed.isEmpty ? "session-" : claimed) }, "the session ID is never logged")
        }
        var nfc = Self.table()
        let id = try Self.mint(&nfc, session: "caf\u{E9}")
        _ = nfc.apply(.reply(try Self.reply(nfc, id)), now: Fixtures.at(1))
        let step = nfc.apply(.ready(id, Self.link(1), sessionID: "cafe\u{301}"), now: Fixtures.at(1.5))
        #expect(Self.commits(step).isEmpty && step.audit.contains(.ended(id, .withdrawn, .sessionMismatch)), "another byte form is another ID")
    }

    /// A link's events touch that link's slot alone: link 1's frames, ends
    /// and tripwire never end link 2's slot.
    @Test func aLinksEventsTouchItsOwnSlotAlone() throws {
        var table = Self.table()
        let mine = try Self.mint(&table, Self.link(1))
        let theirs = try Self.mint(&table, Self.link(2))
        _ = table.apply(.reply(try Self.reply(table, theirs)), now: Fixtures.at(1))
        let events: [ReplySlotEvent] = [
            .ready(theirs, Self.link(1), sessionID: Self.session), .notReady(theirs, link: Self.link1),
            .result(theirs, link: Self.link1, .started), .local(Self.link1, .prompt), .linkEnded(Self.link1, .badFrame), .trip(Self.link1),
        ]
        for (index, event) in events.enumerated() {
            _ = table.apply(event, now: Fixtures.at(1.1 + Double(index) * 0.1))
            #expect(Self.phase(table, theirs) == .preparing, "event \(index) left link 2's slot alone")
        }
        #expect(Self.phase(table, mine) == nil, "link 1's own slot ended")
    }

    // MARK: - Clocks

    /// Expiry at the earliest of the three: the wall clock set forward ends
    /// a slot early; set back, the continuous deadline still ends it; a
    /// clock that ran backwards counts as over; no event stretches it.
    @Test func expiryIsAtTheEarliestOfTheThreeClocks() throws {
        let cases: [(String, ReplyClockReading, Bool)] = [
            ("in time", Fixtures.at(599.9), false),
            ("the continuous lifetime", Fixtures.at(600), true),
            ("the continuous lifetime, the suspending clock behind", Fixtures.at(600, slept: 1.5, wall: Fixtures.baseWall), true),
            ("the wall clock set forward", Fixtures.at(10, wall: Fixtures.baseWall + 600), true),
            ("the wall clock set back", Fixtures.at(600, wall: Fixtures.baseWall - 10_000), true),
            ("the wall clock set back, in time", Fixtures.at(100, wall: Fixtures.baseWall - 10_000), false),
            ("slept 2 s", Fixtures.at(100, slept: 2), false),
            ("slept just over 2 s", Fixtures.at(100, slept: 2.01), true),
            ("the continuous clock ran backwards", Fixtures.at(-0.01, slept: -0.01), true),
            ("the suspending clock ran backwards", Fixtures.at(1, slept: 1.01), true),
        ]
        for (name, now, over) in cases {
            var table = try Self.holding(.open).0
            let step = table.apply(.tick, now: now)
            #expect(Self.statuses(step).map(\.0) == (over ? [.expired] : []), "\(name)")
        }
        // A slot that is preparing or took unverified records ends at the
        // same moment: nothing extends it.
        var table = Self.table()
        let id = try Self.mint(&table)
        _ = table.apply(.unverified(id), now: Fixtures.at(500))
        _ = table.apply(.reply(try Self.reply(table, id)), now: Fixtures.at(599))
        let step = table.apply(.tick, now: Fixtures.at(600))
        #expect(Self.statuses(step).map(\.0) == [.expired] && Self.cancels(step) == 1)
    }

    /// Sleep is found by the clocks' difference alone, at the mint, at the
    /// reply's intake and at `ready`: no other signal is needed.
    @Test func aSleepIsFoundByTheClocksAtTheMintTheIntakeAndReady() throws {
        // At the mint: another link's mint ends the slept slot.
        var minted = Self.table()
        let first = try Self.mint(&minted, Self.link(1))
        let (_, mintStep) = minted.mint(on: Self.link(2), sessionID: Self.session, shown: Fixtures.shown, now: Fixtures.at(60, slept: 30))
        #expect(mintStep.audit.contains(.ended(first, .expired, .slept)))
        // At the reply's intake: the verified reply takes nothing.
        var intake = Self.table()
        let id = try Self.mint(&intake)
        let reply = try Self.reply(intake, id)
        let intakeStep = intake.apply(.reply(reply), now: Fixtures.at(40, slept: 30))
        #expect(intakeStep.effects == [.status(id, .expired, reply: [])] && intakeStep.audit.contains(.ended(id, .expired, .slept)))
        // An unverified record's intake too.
        var counted = Self.table()
        let slot = try Self.mint(&counted)
        #expect(Self.statuses(counted.apply(.unverified(slot), now: Fixtures.at(40, slept: 30))).map(\.0) == [.expired])
        // At ready: no commit.
        var held = try Self.holding(.preparing)
        let readyID = held.1
        let readyStep = held.0.apply(.ready(readyID, Self.link(1), sessionID: Self.session), now: Fixtures.at(3, slept: 2.5))
        #expect(Self.commits(readyStep).isEmpty && readyStep.audit.contains(.ended(readyID, .expired, .slept)) && Self.cancels(readyStep) == 1)
    }

    /// The `ready` window and the start window run on the continuous clock: a
    /// suspending clock that lags (less than a sleep) gains no time.
    @Test func theWindowsRunOnTheSleepInclusiveClock() throws {
        var ready = try Self.holding(.preparing)
        let id = ready.1
        let late = ready.0.apply(.ready(id, Self.link(1), sessionID: Self.session), now: Fixtures.at(3.5, slept: 1.9))
        #expect(Self.commits(late).isEmpty && late.audit.contains(.ended(id, .notDelivered, .readyLate)))
        var start = try Self.holding(.committed)
        let slot = start.1
        let started = start.0.apply(.result(slot, link: Self.link1, .started), now: Fixtures.at(7, slept: 1.9))
        #expect(Self.statuses(started).map(\.0) == [.unconfirmed] && started.audit.contains(.lateStart(slot)))
    }

    /// An unverified record moves no window: taken while a slot is
    /// preparing, the `ready` window still runs from the prepare; taken once
    /// it is committed, the start window still runs from the commit.
    @Test func anUnverifiedRecordMovesNoWindow() throws {
        // Prepared at 1 s, an unverified record at 2.9 s, `ready` at 3.1 s.
        var preparing = try Self.holding(.preparing)
        let id = preparing.1
        let counted = preparing.0.apply(.unverified(id), now: Fixtures.at(2.9))
        #expect(counted.effects.isEmpty && counted.audit == [.unverifiedCounted(id, 1)], "vacuity: counted inside the ready window")
        let ready = preparing.0.apply(.ready(id, Self.link(1), sessionID: Self.session), now: Fixtures.at(3.1))
        #expect(Self.commits(ready).isEmpty && Self.statuses(ready).map(\.0) == [.notDelivered], "\(ready.effects)")
        #expect(ready.audit.contains(.ended(id, .notDelivered, .readyLate)))
        // Committed at 1.5 s, an unverified record at 6.4 s, `result started` at 6.6 s.
        var committed = try Self.holding(.committed)
        let slot = committed.1
        let kept = committed.0.apply(.unverified(slot), now: Fixtures.at(6.4))
        #expect(kept.effects.isEmpty && kept.audit == [.unverifiedCounted(slot, 1)], "vacuity: counted inside the start window")
        let started = committed.0.apply(.result(slot, link: Self.link1, .started), now: Fixtures.at(6.6))
        #expect(Self.statuses(started).map(\.0) == [.unconfirmed] && started.audit.contains(.lateStart(slot)), "\(started.effects)")
    }

    /// A clock that ran backwards counts as over for both windows: a `ready`
    /// read before the prepare commits nothing and ends the slot
    /// undelivered; a start read before the commit is never delivered.
    @Test func aWindowWhoseClockRanBackwardsIsOver() throws {
        // Prepared at 1 s, `ready` at 0.5 s.
        var preparing = try Self.holding(.preparing)
        let id = preparing.1
        let ready = preparing.0.apply(.ready(id, Self.link(1), sessionID: Self.session), now: Fixtures.at(0.5))
        #expect(Self.commits(ready).isEmpty && Self.statuses(ready).map(\.0) == [.notDelivered], "\(ready.effects)")
        #expect(ready.audit.contains(.ended(id, .notDelivered, .readyLate)))
        // Committed at 1.5 s, `result started` at 1.2 s.
        var committed = try Self.holding(.committed)
        let slot = committed.1
        let started = committed.0.apply(.result(slot, link: Self.link1, .started), now: Fixtures.at(1.2))
        #expect(Self.statuses(started).map(\.0) == [.unconfirmed] && started.audit.contains(.ended(slot, .unconfirmed, .startLate)),
                "\(started.effects)")
    }

    // MARK: - The offer's end

    /// An offer that was not saved ends its open slot with no status; one not
    /// known to be saved ends it `withdrawn` with its status. On a slot that
    /// took a reply, and on no slot, it changes nothing and is one closed
    /// code; it never answers `delivered` and touches no other slot.
    @Test(arguments: ReplyOfferEnd.allCases)
    func anOfferNotSavedEndsItsOpenSlotAlone(_ how: ReplyOfferEnd) throws {
        #expect(ReplyOfferEnd.allCases == [.notSaved, .notConfirmed])
        var table = Self.table()
        let id = try Self.mint(&table, Self.link(1))
        let other = try Self.mint(&table, Self.link(2))
        let step = table.apply(.offerEnded(id, how), now: Fixtures.at(1))
        #expect(step.audit == [.ended(id, .withdrawn, .offer(how))], "\(how): \(step.audit)")
        #expect(step.effects == (how == .notConfirmed ? [.status(id, .withdrawn, reply: [])] : []), "\(how): \(step.effects)")
        #expect(table.slots.map(\.id) == [other], "\(how): its own slot alone")
        #expect(step.audit.map(\.code) == ["slot=\(id.hex) reply.slot.ended.withdrawn.offer." + how.rawValue])
        // Again, and for a slot the table never held.
        for gone in [id, try #require(ReplySlotID(high: 7, low: 7))] {
            let none = table.apply(.offerEnded(gone, how), now: Fixtures.at(1.1))
            #expect(none.effects.isEmpty && none.audit == [.ignored(gone, .noSlot)] && table.slots.map(\.id) == [other], "\(how), no slot")
        }
        // The unverified records it counted change nothing here.
        _ = table.apply(.unverified(other), now: Fixtures.at(1.2))
        #expect(table.apply(.offerEnded(other, how), now: Fixtures.at(1.3)).audit == [.ended(other, .withdrawn, .offer(how))], "\(how)")
        // Inside the `ready` window and inside the start window.
        for (state, at) in [(State.preparing, 1.5), (.committed, 2.0)] {
            let (start, slot) = try Self.holding(state)
            var held = start
            let ignored = held.apply(.offerEnded(slot, how), now: Fixtures.at(at))
            #expect(ignored.effects.isEmpty && ignored.audit == [.ignored(slot, .notOpen)], "\(how), \(state.rawValue): \(ignored.audit)")
            #expect(ignored.audit.map(\.code) == ["slot=\(slot.hex) reply.slot.ignored.notOpen"])
            #expect(Self.phase(held, slot) == state, "\(how), \(state.rawValue): the slot goes on")
        }
        // The slot goes on to its own end.
        let (start, slot) = try Self.holding(.committed)
        var held = start
        _ = held.apply(.offerEnded(slot, how), now: Fixtures.at(2))
        #expect(Self.statuses(held.apply(.result(slot, link: Self.link1, .started), now: Fixtures.at(2.1))).map(\.0) == [.delivered], "\(how)")
    }

    // MARK: - Kills

    /// A kill ends every slot by its row, reads no clock, and asks for a
    /// status only when its cause leaves the pairing live.
    @Test func aKillEndsEverySlotAndAsksForAStatusByItsCause() throws {
        for cause in ReplyKillCause.allCases {
            var table = Self.table()
            let open = try Self.mint(&table, Self.link(1))
            let preparing = try Self.mint(&table, Self.link(2))
            let committed = try Self.mint(&table, Self.link(3))
            _ = table.apply(.reply(try Self.reply(table, preparing)), now: Fixtures.at(1))
            _ = table.apply(.reply(try Self.reply(table, committed)), now: Fixtures.at(1))
            _ = table.apply(.ready(committed, Self.link(3), sessionID: Self.session), now: Fixtures.at(1.2))
            // Far past every deadline: the kill row, never `expired`.
            let step = table.apply(.kill(cause), now: Fixtures.at(5_000, slept: 4_000))
            #expect(table.slots.isEmpty, "\(cause)")
            #expect(Self.wireStatusFailures(step).isEmpty, "\(cause): \(Self.wireStatusFailures(step))")
            #expect(step.effects.filter { if case .cancel(preparing, _) = $0 { return true } else { return false } }.count == 1, "\(cause)")
            let statuses: [ReplySlotEffect] = step.effects.filter { if case .status = $0 { return true } else { return false } }
            if cause.asksForStatus {
                #expect(statuses == [.status(open, .withdrawn, reply: []), .status(preparing, .withdrawn, reply: try Self.digest()),
                                     .status(committed, .unconfirmed, reply: try Self.digest())], "\(cause)")
            } else {
                #expect(statuses.isEmpty, "\(cause): no status")
            }
            #expect(step.audit.filter { if case .ended(_, _, .kill(cause)) = $0 { return true } else { return false } }.count == 3)
        }
        #expect(ReplyKillCause.allCases == [.repliesOff, .remoteStop, .quit, .unpaired, .pairingNotLive, .pairingReplaced])
        #expect(ReplyKillCause.allCases.filter(\.asksForStatus) == [.repliesOff, .remoteStop, .quit])
    }

    static func digest() throws -> [UInt8] { try Self.reply(try Self.holding(.open).0, Fixtures.slotID).textDigest }

    /// `trip` ends its link's slot by the tripwire row and asks for the
    /// kill path, with or without a slot.
    @Test func aTripAsksForTheKillPath() throws {
        var empty = Self.table()
        let none = empty.apply(.trip(Self.link1), now: Fixtures.at(0))
        #expect(none.effects == [.closeLink(Self.link1), .killPath] && none.audit == [.killPathAsked])
        var held = try Self.holding(.committed)
        let id = held.1
        let step = held.0.apply(.trip(Self.link1), now: Fixtures.at(2))
        #expect(step.effects == [.closeLink(Self.link1), .status(id, .unconfirmed, reply: try Self.digest()), .killPath])
        #expect(Self.wireStatusFailures(step).isEmpty, "\(Self.wireStatusFailures(step))")
    }

    // MARK: - The audit

    /// Every audit line is a closed code with the slot's random ID and
    /// counts: never the text, a digest or the session ID.
    @Test func theAuditCarriesClosedCodesOnly() throws {
        var table = Self.table()
        let secret = "SECRET-SESSION"
        let (_, minted) = table.mint(on: Self.link(1), sessionID: secret, shown: Fixtures.shown, now: Fixtures.at(0))
        let id = Fixtures.slotID
        let text = Array("SECRET-REPLY".utf8)
        var steps: [ReplySlotStep] = [minted]
        steps.append(table.apply(.unverified(id), now: Fixtures.at(0.5)))
        steps.append(table.apply(.reply(try Self.reply(table, id, text: text)), now: Fixtures.at(1)))
        steps.append(table.apply(.ready(id, Self.link(1), sessionID: secret), now: Fixtures.at(1.5)))
        steps.append(table.apply(.result(id, link: Self.link1, .started), now: Fixtures.at(2)))
        let lines: [String] = steps.flatMap { $0.audit.map(\.code) }
        #expect(lines == ["slot=\(id.hex) reply.slot.minted", "slot=\(id.hex) reply.slot.unverified count=1", "slot=\(id.hex) reply.slot.prepared",
                          "slot=\(id.hex) reply.slot.committed", "slot=\(id.hex) reply.slot.ended.delivered.started"])
        for line in lines where line.contains("SECRET") { Issue.record("a secret reached \(line)") }
        #expect(ReplyStatusCode.allCases.map(\.rawValue)
                == ["delivered", "unconfirmed", "notDelivered", "answeredAtMac", "expired", "refused", "withdrawn"])
        #expect(ReplySlotAudit.mintRefused(.tableFull).code == "reply.mint.refused.tableFull")
        #expect(ReplySlotAudit.ended(id, .withdrawn, .kill(.unpaired)).code == "slot=\(id.hex) reply.slot.ended.withdrawn.kill.unpaired")
        #expect(ReplySlotAudit.ended(id, .withdrawn, .kill(.pairingReplaced)).code
                == "slot=\(id.hex) reply.slot.ended.withdrawn.kill.pairingReplaced")
    }

    // MARK: - Locks: one commit site, no coding, no file or defaults write, constant deadlines

    typealias Sources = ApprovalChannelStructureTests.Sources
    typealias RecordPath = ApprovalRecordPathStructureTests

    static let slotsFile = "ReplySlots.swift"
    static let clockFile = "ReplyClock.swift"
    /// AMENDED (#379, deliberate): the reply link host joins, so the
    /// persistence rule reads it too.
    static let replyFiles = [slotsFile, clockFile, ReplyVerifierTests.verifierFile, RecordPath.signatureFile, hostFile]
    static let hostFile = "ReplyLinkHost.swift"

    /// The latch guard and the commit, adjacent, once: nothing runs between
    /// the switch read on and the text leaving.
    static let commitBlock: String = [
        "        guard repliesOn() else { return end(index, .notDelivered, .latchOff, &step) }",
        "        step.effects.append(.commitText(ReplyCommit(slot: slot.id, link: slot.binding.link, text: reply.text)))",
    ].joined(separator: "\n") + "\n"
    static let commitLine: String =
        "step.effects.append(.commitText(ReplyCommit(slot: slot.id, link: slot.binding.link, text: reply.text)))"
    static let commitSites: [String: Int] = ["case commitText(ReplyCommit)": 1, commitLine: 1]
    /// AMENDED (#379, deliberate): the reply link host executes the effect
    /// in one arm, which writes it.
    static let hostCommitSites: [String: Int] = ["case .commitText(let payload):": 1]
    static let switchSites: [String: Int] = [
        "private let repliesOn: () -> Bool": 1,
        "init(repliesOn: @escaping () -> Bool, lifetime: @escaping () -> Int, newSlotID: @escaping () -> ReplySlotID? = ReplySlotID.random) {": 1,
        "self.repliesOn = repliesOn": 2, "guard repliesOn() else { return end(index, .notDelivered, .latchOff, &step) }": 1,
    ]
    /// The commit's payload and the deadline, whole: constants, and an
    /// initializer only this file calls (the payload's).
    static let commitWhole: String = [
        "} struct ReplyCommit: Equatable, Sendable {", "let slot: ReplySlotID", "let link: ReplyLinkID", "let text: [UInt8]",
        "fileprivate init(slot: ReplySlotID, link: ReplyLinkID, text: [UInt8]) {", "self.slot = slot", "self.link = link", "self.text = text",
        "}", "}",
    ].joined(separator: " ")
    static let deadlineWhole: String = [
        "} struct ReplyDeadline: Sendable {", "let minted: ReplyClockReading", "let lifetimeSeconds: Int", "let expires: Int",
        "init(minted: ReplyClockReading, lifetimeSeconds: Int) {", "self.minted = minted", "self.lifetimeSeconds = lifetimeSeconds",
        "expires = minted.wall + lifetimeSeconds", "}",
        "func end(at now: ReplyClockReading) -> ReplyDeadlineEnd? {",
        "let continuous = minted.continuous.duration(to: now.continuous)",
        "let suspending = minted.suspending.duration(to: now.suspending)",
        "if continuous < .zero || suspending < .zero { return .lifetime }",
        "if continuous - suspending > ReplyClock.sleepTolerance { return .slept }",
        "if now.wall >= expires || continuous >= .seconds(lifetimeSeconds) { return .lifetime }",
        "return nil", "}", "}",
    ].joined(separator: " ")
    /// The default source of slot IDs, whole: two fresh draws from the
    /// system's random source.
    static let randomWhole: String = [
        "} static func random() -> ReplySlotID? {", "var generator = SystemRandomNumberGenerator()",
        "return ReplySlotID(high: generator.next(), low: generator.next())", "}",
    ].joined(separator: " ")
    static let pins: [DecisionSinkStructureTests.WholePin] = [
        (slotsFile, #"\bstruct\s+ReplyCommit\b"#, commitWhole), (clockFile, #"\bstruct\s+ReplyDeadline\b"#, deadlineWhole),
        (slotsFile, #"\bfunc\s+random\b"#, randomWhole),
    ]

    /// The table's road, whole (each from the brace before it): a verified
    /// reply taken, an unverified record counted, `ready`, a link's result
    /// reported, a slot's end, its clocks read, and its offer's end.
static let takeWhole: String = [
        "} private mutating func take(_ reply: VerifiedReply, _ now: ReplyClockReading, _ step: inout ReplySlotStep) {",
        "guard let index = live(reply.slot, now, &step) else { return step.audit.append(.ignored(reply.slot, .noSlot)) }",
        "switch slots[index].phase {", "case .open(let unverified):", "slots[index].phase = .preparing(reply, prepared: now, unverified: unverified)",
        "step.effects.append(.prepare(reply.slot, link: slots[index].binding.link, textDigest: reply.textDigest))",
        "step.audit.append(.prepared(reply.slot))", "case .preparing, .committed:", "step.audit.append(.ignored(reply.slot, .secondReply))", "}", "}",
    ].joined(separator: " ")
    static let countWhole: String = [
        "} private mutating func count(_ id: ReplySlotID, _ now: ReplyClockReading, _ step: inout ReplySlotStep) {",
        "guard let index = live(id, now, &step) else { return step.audit.append(.ignored(id, .noSlot)) }", "switch slots[index].phase {",
        "case .open(let unverified):", "guard unverified + 1 < Self.unverifiedToRefuse else { return end(index, .refused, .thirdUnverified, &step) }",
        "slots[index].phase = .open(unverified: unverified + 1)", "step.audit.append(.unverifiedCounted(id, unverified + 1))",
        "case .preparing(let reply, let prepared, let unverified):",
        "slots[index].phase = .preparing(reply, prepared: prepared, unverified: unverified + 1)",
        "step.audit.append(.unverifiedCounted(id, unverified + 1))", "case .committed(let textDigest, let committed, let unverified):",
        "slots[index].phase = .committed(textDigest: textDigest, committed: committed, unverified: unverified + 1)",
        "step.audit.append(.unverifiedCounted(id, unverified + 1))", "}", "}",
    ].joined(separator: " ")
    static let readyWhole: String = [
        "} private mutating func ready(_ id: ReplySlotID, _ binding: ReplyLinkBinding, _ sessionID: String, _ now: ReplyClockReading,",
        "_ step: inout ReplySlotStep) {",
        "guard let index = live(on: binding.link, now, &step) else { return step.audit.append(.ignored(id, .noSlot)) }",
        "guard case .preparing(let reply, _, let unverified) = slots[index].phase else { return badFrame(index, &step) }", "let slot = slots[index]",
        "guard id == slot.id else { return end(index, .notDelivered, .readyMismatched, &step) }",
        "guard binding == slot.binding else { return end(index, .notDelivered, .readyMismatched, &step) }",
        "guard sessionID.utf8.elementsEqual(slot.sessionID.utf8) else {", "step.effects.append(.closeLink(slot.binding.link))",
        "return endByLink(index, .sessionMismatch, &step)", "}", "guard repliesOn() else { return end(index, .notDelivered, .latchOff, &step) }",
        "step.effects.append(.commitText(ReplyCommit(slot: slot.id, link: slot.binding.link, text: reply.text)))",
        "slots[index].phase = .committed(textDigest: reply.textDigest, committed: now, unverified: unverified)",
        "step.audit.append(.committed(slot.id))", "}",
    ].joined(separator: " ")
    static let reportedWhole: String = [
        "} private mutating func reported(_ result: ReplyLinkResult, _ id: ReplySlotID, _ link: ReplyLinkID, _ now: ReplyClockReading,",
        "_ step: inout ReplySlotStep) {",
        "guard let found = slots.firstIndex(where: { $0.binding.link == link }) else { return step.audit.append(.ignored(id, .noSlot)) }",
        "guard case .committed(_, let committed, _) = slots[found].phase else {", "guard let index = live(on: link, now, &step) else { return }",
        "return badFrame(index, &step)", "}", "guard id == slots[found].id else { return badFrame(found, &step) }",
        "if ReplyClock.isOver(ReplyClock.startWindow, since: committed, at: now) {", "if result == .started { step.audit.append(.lateStart(id)) }",
        "return end(found, .unconfirmed, .startLate, &step)", "}", "switch result {", "case .started: end(found, .delivered, .started, &step)",
        "case .dropped: end(found, .notDelivered, .dropped, &step)", "}", "}",
    ].joined(separator: " ")
    static let endWhole: String = [
        "} private mutating func end(_ index: Int, _ code: ReplyStatusCode, _ cause: ReplyEndCause, _ step: inout ReplySlotStep,",
        "cancel: Bool = true, status: Bool = true) {", "let slot = slots.remove(at: index)", "let reply: [UInt8]", "switch slot.phase {",
        "case .open:", "reply = []", "case .preparing(let verified, _, _):", "reply = verified.textDigest",
        "if cancel { step.effects.append(.cancel(slot.id, link: slot.binding.link)) }", "case .committed(let textDigest, _, _):",
        "reply = textDigest", "}", "if status { step.effects.append(.status(slot.id, code, reply: reply)) }",
        "step.audit.append(.ended(slot.id, code, cause))", "}",
    ].joined(separator: " ")
    static let overWhole: String = [
        "} private mutating func over(_ index: Int, _ now: ReplyClockReading, _ step: inout ReplySlotStep) -> Bool {", "switch slots[index].phase {",
        "case .open, .preparing:", "if let end = slots[index].deadline.end(at: now) {",
        "self.end(index, .expired, end == .slept ? .slept : .lifetime, &step)", "return true", "}",
        "if case .preparing(_, let prepared, _) = slots[index].phase, ReplyClock.isOver(ReplyClock.readyWindow, since: prepared, at: now) {",
        "self.end(index, .notDelivered, .readyLate, &step)", "return true", "}", "return false", "case .committed(_, let committed, _):",
        "guard ReplyClock.isOver(ReplyClock.startWindow, since: committed, at: now) else { return false }",
        "self.end(index, .unconfirmed, .startLate, &step)", "return true", "}", "}",
    ].joined(separator: " ")
    static let offerEndedWhole: String = [
        "} private mutating func offerEnded(_ id: ReplySlotID, _ how: ReplyOfferEnd, _ now: ReplyClockReading, _ step: inout ReplySlotStep) {",
        "guard let index = live(id, now, &step) else { return step.audit.append(.ignored(id, .noSlot)) }",
        "guard case .open = slots[index].phase else { return step.audit.append(.ignored(id, .notOpen)) }",
        "end(index, .withdrawn, .offer(how), &step, status: how == .notConfirmed)", "}",
    ].joined(separator: " ")
    // AMENDED (#388, deliberate): the offer's end joins (was: six pins).
    static let roadPins: [DecisionSinkStructureTests.WholePin] = [
        (slotsFile, #"\bfunc\s+take\b"#, takeWhole), (slotsFile, #"\bfunc\s+count\b"#, countWhole), (slotsFile, #"\bfunc\s+ready\b"#, readyWhole),
        (slotsFile, #"\bfunc\s+reported\b"#, reportedWhole), (slotsFile, #"\bfunc\s+end\b"#, endWhole),
        (slotsFile, #"\bfunc\s+over\b"#, overWhole), (slotsFile, #"\bfunc\s+offerEnded\b"#, offerEndedWhole),
    ]
    /// A slot's deadline, as the slot holds it.
    static let slotDeadline: String = "let deadline: ReplyDeadline"

    /// Coding, files and preferences, by name, applied or not.
    static let persistencePattern: String = #"\b(?:Codable|Encodable|Decodable|NSCoding|NSSecureCoding|NSCoder|NSKeyedArchiver"#
        + #"|PropertyListEncoder|PropertyListSerialization|JSONEncoder|JSONSerialization|User"# + #"Defaults|NSUser"# + #"Defaults|FileManager"#
        + #"|FileHandle|URL|NSURL|CFPreferences\w*|createFile|fopen|NSData)\b|\.\s*write\b|\bwrite\s*\("#

    /// `sources`: `ApprovalRecordPathStructureTests.uncutSources()`.
    static func lockFailures(_ sources: Sources) -> [String] {
        let slots = RecordPath.text(slotsFile, in: sources)
        guard slots.contains("struct ReplySlotTable {"), !RecordPath.text(clockFile, in: sources).isEmpty else {
            return ["the slot table or its clocks are missing — their locks would be vacuous"]
        }
        var failures: [String] = DecisionSinkStructureTests.wholeFailures(sources, pins + roadPins)
        for (name, uncut) in sources {
            for copy in LidGuardStructureTests.constructorScanCopies(uncut) {
                if name == slotsFile && RecordPath.hits(RecordPath.implicitInit, in: copy) {
                    failures.append("an implicit `.init` in \(slotsFile) — every construction there names its type")
                }
                failures += RecordPath.siteFailures(RecordPath.constructionPattern("ReplyCommit") + "|" + RecordPath.indirectConstructionPattern("ReplyCommit"),
                                                    in: copy, file: name,
                                                    allowed: name == slotsFile ? [commitLine: 1] : [:],
                                                    rule: "the text leaves the table at one commit, right after the switch reads on")
                failures += RecordPath.siteFailures(#"\bcommitText\b"#, in: copy, file: name,
                                                    allowed: name == slotsFile ? commitSites : name == hostFile ? hostCommitSites : [:],
                                                    rule: "the commit effect is declared once and built once, in the table, and executed in the host's one arm")
                if name == slotsFile {
                    failures += RecordPath.siteFailures(#"\brepliesOn\b"#, in: copy, file: name, allowed: switchSites,
                                                        rule: "the switch is read at one site: the guard right before the commit")
                    if ApprovalChannelStructureTests.count(commitBlock, in: copy) != 1 {
                        failures.append("the switch's guard and the commit are one adjacent block in \(slotsFile), exactly once")
                    }
                    failures += RecordPath.siteFailures(#"\bReplyDeadline\b"#, in: copy, file: name, allowed: [slotDeadline: 1,
                                                        "let deadline = ReplyDeadline(minted: now, lifetimeSeconds: seconds)": 1],
                                                        rule: "a slot's deadline is made once, at the mint, and held as a constant")
                }
                if replyFiles.contains(name) {
                    failures += RecordPath.siteFailures(persistencePattern, in: LidGuardStructureTests.codeOnly(copy), file: name, allowed: [:],
                                                        rule: "the reply path codes nothing and writes no file and no preference")
                }
            }
        }
        return RecordPath.unique(failures)
    }

    @Test func oneCommitSiteNoCodingNoWriteAndConstantDeadlines() throws {
        let sources = try RecordPath.uncutSources()
        #expect(Self.lockFailures(sources).isEmpty, "\(Self.lockFailures(sources))")
        let slots = Self.slotsFile
        let head: String = "struct ReplySlotTable {\n"
        let slotHead: String = "struct ReplySlot: Sendable {\n"
        for anchor in [Self.commitBlock, head, slotHead, "    " + Self.slotDeadline + "\n"] {
            #expect(RecordPath.text(slots, in: sources).contains(anchor), "vacuity: '\(anchor.prefix(50))' is in \(slots)")
        }
        let guardLine: String = "        guard repliesOn() else { return end(index, .notDelivered, .latchOff, &step) }\n"
        let commitLine: String = "        step.effects.append(.commitText(ReplyCommit(slot: slot.id, link: slot.binding.link, text: reply.text)))\n"
        let randomDraws: String = "        var generator = SystemRandomNumberGenerator()\n"
            + "        return ReplySlotID(high: generator.next(), low: generator.next())\n"
        let namedInit: String = "        self.init(high: halves[0], low: halves[1])\n"
        for anchor in [randomDraws, namedInit] {
            #expect(RecordPath.text(slots, in: sources).contains(anchor), "vacuity: '\(anchor.prefix(50))' is in \(slots)")
        }
        let mutants: [(String, Sources)] = [
            ("the commit without the switch", Self.mutate(sources, slots) { $0.replacingOccurrences(of: guardLine, with: "") }),
            ("the switch read after the commit", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: guardLine + commitLine, with: commitLine + guardLine) }),
            ("a statement between the switch and the commit", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: guardLine + commitLine, with: guardLine + "        _ = repliesOn()\n" + commitLine) }),
            ("a second commit", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: commitLine, with: commitLine + commitLine) }),
            ("a commit built in another file", Self.mutate(sources, "NapCatApp.swift") {
                $0 + "\nlet zz = ReplySlotEffect.commitText(zzCommit)" }),
            ("a second arm in the link host", Self.mutate(sources, Self.hostFile) {
                $0 + "\nenum ZZ { static func zz(_ e: ReplySlotEffect) { if case .commitText = e {} } }" }),
            ("a commit built in the link host", Self.mutate(sources, Self.hostFile) {
                $0 + "\nenum ZZ { static let zz = ReplySlotEffect.commitText }" }),
            ("a file written by the link host", Self.mutate(sources, Self.hostFile) {
                $0 + "\nenum ZZ { static func zz(_ d: Data, _ u: Foundation.URL) throws { try d.write(to: u) } }" }),
            ("the payload built elsewhere in the table", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: head, with: head + "    static let zz = ReplyCommit(slot: ReplySlotID(high: 1, low: 1)!, "
                                        + "link: ReplyLinkID(value: 1), text: [])\n") }),
            ("the payload's initializer opened", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: "    fileprivate init(slot: ReplySlotID, link: ReplyLinkID, text: [UInt8]) {",
                                        with: "    init(slot: ReplySlotID, link: ReplyLinkID, text: [UInt8]) {") }),
            ("the switch read elsewhere", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: head, with: head + "    var zz: Bool { repliesOn() }\n") }),
            ("slots made Codable", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: slotHead, with: "struct ReplySlot: Sendable, Codable {\n") }),
            ("a slot written to the preferences", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: head, with: head + "    func zz() { User" + "Defaults.standard.set(1, forKey: \"zz\") }\n") }),
            ("a slot written to a file", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: head, with: head + "    func zz(_ d: Data, _ u: Foundation.URL) throws { try d.write(to: u) }\n") }),
            ("an archiver in the clocks", Self.mutate(sources, Self.clockFile) {
                $0 + "\nenum ZZ { static let zz = NSKeyedArchiver.self }" }),
            ("a coder in the verifier", Self.mutate(sources, ReplyVerifierTests.verifierFile) {
                $0 + "\nenum ZZ { static let zz = JSONEncoder() }" }),
            ("a deadline made outside the mint", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: head, with: head + "    static func zz(_ r: ReplyClockReading) -> ReplyDeadline { "
                                        + "ReplyDeadline(minted: r, lifetimeSeconds: 3_600) }\n") }),
            ("a slot's deadline made a variable", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: "    " + Self.slotDeadline + "\n", with: "    var deadline: ReplyDeadline\n") }),
            ("a deadline that can be moved", Self.mutate(sources, Self.clockFile) {
                $0.replacingOccurrences(of: "    let expires: Int\n", with: "    var expires: Int\n") }),
            ("a deadline extended by a member", Self.mutate(sources, Self.clockFile) {
                $0.replacingOccurrences(of: "struct ReplyDeadline: Sendable {\n", with: "struct ReplyDeadline: Sendable {\n"
                                        + "    func extended(by s: Int) -> ReplyDeadline { ReplyDeadline(minted: minted, lifetimeSeconds: lifetimeSeconds + s) }\n") }),
            ("a slot ID that is not random", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: randomDraws, with: "        return ReplySlotID(high: 1, low: 1)\n") }),
            ("a slot ID from another source", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: "var generator = SystemRandomNumberGenerator()", with: "var generator = ZZCountingGenerator()") }),
            ("an implicit init in the table's file", Self.mutate(sources, slots) {
                $0 + "\nenum ZZSecond {\n    static func make(_ id: ReplySlotID, _ link: ReplyLinkID, _ bytes: [UInt8]) -> ReplyCommit {\n"
                    + "        let made: ReplyCommit = .init(slot: id, link: link, text: bytes)\n        return made\n    }\n}\n" }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.lockFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        // Over-match controls: names that only contain the pinned words, a
        // construction that names its type (beside the file's own
        // `self.init(`), and a whole-line comment naming them.
        #expect(Self.lockFailures(Self.mutate(sources, slots) {
            $0 + "\nenum ZZControl { static let repliesOnReads = 0, committedText = 1, rewrite = 2, urlCount = 3 }"
                + "\nenum ZZNamed { static let zz = ReplyLinkID.init(value: 1), zy = [ReplyLinkID](), zx = ReplySlotID(high: 0, low: 1) }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never Codable, never User" + "Defaults, never write(to:), never .init(")
        }).isEmpty)
    }

    /// The table's road is pinned whole: a verified reply taken, an
    /// unverified record counted, `ready`, a link's result reported, a
    /// slot's end, its clocks read and its offer's end. A changed line in any of them is
    /// caught by its own pin, and the road's other pins read it as the
    /// tree. Whitespace and comments inside, and a body outside every pin,
    /// are free; every whole pin reads them as the tree.
    @Test func theTablesRoadIsPinnedWhole() throws {
        let sources = try RecordPath.uncutSources()
        let pins: [DecisionSinkStructureTests.WholePin] = Self.roadPins
        #expect(DecisionSinkStructureTests.wholeFailures(sources, pins).isEmpty, "\(DecisionSinkStructureTests.wholeFailures(sources, pins))")
        let slots = Self.slotsFile
        let takePrepared: String = "            slots[index].phase = .preparing(reply, prepared: now, unverified: unverified)\n"
        let countPreparing: String = "            slots[index].phase = .preparing(reply, prepared: prepared, unverified: unverified + 1)\n"
        let countCommitted: String =
            "            slots[index].phase = .committed(textDigest: textDigest, committed: committed, unverified: unverified + 1)\n"
        let readyBinding: String = "        guard binding == slot.binding else { return end(index, .notDelivered, .readyMismatched, &step) }\n"
        let readySlot: String = "        let slot = slots[index]\n"
        let reportedLate: String = "            return end(found, .unconfirmed, .startLate, &step)\n"
        let endCancel: String = "            if cancel { step.effects.append(.cancel(slot.id, link: slot.binding.link)) }\n"
        let overReady: String = "ReplyClock.isOver(ReplyClock.readyWindow, since: prepared, at: now) {\n"
        let notReadyEnd: String = "        end(index, .notDelivered, .notReady, &step)\n"
        let moveOnEnd: String = "        end(index, code, cause, &step)\n"
        let offerOpen: String = "        guard case .open = slots[index].phase else { return step.audit.append(.ignored(id, .notOpen)) }\n"
        let constant: String = "    static let hour: Duration = .seconds(3_600)\n"
        let text: String = RecordPath.text(slots, in: sources)
        for anchor in [takePrepared, countPreparing, countCommitted, readyBinding, readySlot, reportedLate, endCancel, overReady, notReadyEnd,
                       moveOnEnd, offerOpen, constant] {
            #expect(ApprovalChannelStructureTests.count(anchor, in: text) == 1, "vacuity: '\(anchor.prefix(50))' is in \(slots) once")
        }
        // A canary per pin, each caught by its own pin alone among the
        // road's: (index into the road's pins, name, the plant).
        let decoy: String = constant + "    #if false\n    " + Self.readyWhole + "\n    #endif\n"
        let canaries: [(Int, String, Sources)] = [
            (0, "a reply taken with its count reset", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: takePrepared, with: takePrepared.replacingOccurrences(of: "unverified: unverified)", with: "unverified: 0)")) }),
            (1, "an unverified record refreshing the ready window", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: countPreparing, with: countPreparing.replacingOccurrences(of: "prepared: prepared", with: "prepared: now")) }),
            (1, "an unverified record refreshing the start window", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: countCommitted, with: countCommitted.replacingOccurrences(of: "committed: committed", with: "committed: now")) }),
            (2, "a statement added inside ready", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: readySlot, with: readySlot + "        zzTap(slot.id)\n") }),
            (2, "a binding check dropped from ready", Self.mutate(sources, slots) { $0.replacingOccurrences(of: readyBinding, with: "") }),
            (2, "the pinned ready kept in an inactive block, the real one changed", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: readyBinding, with: "").replacingOccurrences(of: constant, with: decoy) }),
            (3, "a late start reported delivered", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: reportedLate, with: "            return end(found, .delivered, .startLate, &step)\n") }),
            (4, "a cancel never sent", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: endCancel, with: endCancel.replacingOccurrences(of: "if cancel {", with: "if false {")) }),
            (5, "the ready window read as the start window", Self.mutate(sources, slots) {
                $0.replacingOccurrences(of: overReady, with: "ReplyClock.isOver(ReplyClock.startWindow, since: prepared, at: now) {\n") }),
            (6, "an offer's end for a slot that took a reply", Self.mutate(sources, slots) { $0.replacingOccurrences(of: offerOpen, with: "") }),
        ]
        for (index, name, mutant) in canaries {
            let own: [DecisionSinkStructureTests.WholePin] = [pins[index]]
            let others: [DecisionSinkStructureTests.WholePin] = pins.enumerated().filter { $0.offset != index }.map(\.element)
            #expect(mutant.map { $0.text } != sources.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!DecisionSinkStructureTests.wholeFailures(mutant, own).isEmpty, "its own pin must catch canary '\(name)'")
            #expect(DecisionSinkStructureTests.wholeFailures(mutant, others).isEmpty, "canary '\(name)' is its own pin's to catch")
            #expect(!Self.lockFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        #expect(Set(canaries.map { $0.0 }) == Set(pins.indices), "every pin of the road has a canary")
        // Over-match controls: whitespace only and comments only, inside
        // six of the bodies, and bodies outside every pin (`notReady`
        // and the move on): free for these pins, and every whole pin reads
        // each as the tree.
        let reflowed: Sources = Self.mutate(sources, slots) {
            $0.replacingOccurrences(of: takePrepared, with: "\t\t\tslots[index].phase  =  .preparing(reply, prepared: now,\n unverified: unverified)\n")
                .replacingOccurrences(of: countPreparing, with: "\n" + countPreparing + "\n")
                .replacingOccurrences(of: readySlot, with: "\n        let slot  =\n            slots[index]\n\n")
                .replacingOccurrences(of: reportedLate, with: "\t\t\treturn end(found, .unconfirmed,\n .startLate, &step)\n")
                .replacingOccurrences(of: endCancel, with: "            if cancel {\n step.effects.append(.cancel(slot.id, link: slot.binding.link))\n }\n")
                .replacingOccurrences(of: overReady, with: "ReplyClock.isOver(ReplyClock.readyWindow,\n\tsince: prepared, at: now) {\n")
        }
        let commented: Sources = Self.mutate(sources, slots) {
            $0.replacingOccurrences(of: takePrepared, with: "            // the text is held until ready\n" + takePrepared)
                .replacingOccurrences(of: countCommitted, with: countCommitted.replacingOccurrences(of: "\n", with: " // the commit's time, kept\n"))
                .replacingOccurrences(of: readySlot, with: "        let slot = slots[index] // its binding\n        // the claims next\n")
                .replacingOccurrences(of: reportedLate, with: "            // logged, never delivered\n" + reportedLate)
                .replacingOccurrences(of: endCancel, with: endCancel.replacingOccurrences(of: "\n", with: " // unless the link is closing\n"))
                .replacingOccurrences(of: overReady, with: overReady.replacingOccurrences(of: "\n", with: " // the ready window\n"))
        }
        let outside: Sources = Self.mutate(sources, slots) {
            $0.replacingOccurrences(of: notReadyEnd, with: "        self.end(index, .notDelivered, .notReady, &step)\n")
                .replacingOccurrences(of: moveOnEnd, with: "        self.end(index, code, cause, &step)\n")
        }
        let tree: [String] = DecisionSinkStructureTests.wholeFailures(sources, DecisionSinkStructureTests.allWholePins)
        for (name, control) in [("whitespace only", reflowed), ("comments only", commented), ("bodies outside the pins", outside)] {
            #expect(control.map { $0.text } != sources.map { $0.text }, "control '\(name)' did not apply")
            #expect(DecisionSinkStructureTests.wholeFailures(control, pins).isEmpty
                        && DecisionSinkStructureTests.wholeFailures(control, DecisionSinkStructureTests.allWholePins) == tree,
                    "control '\(name)': \(DecisionSinkStructureTests.wholeFailures(control, DecisionSinkStructureTests.allWholePins))")
        }
    }

    static func mutate(_ sources: Sources, _ name: String, _ transform: (String) -> String) -> Sources {
        RecordPath.mutate(sources, name, transform)
    }
}
