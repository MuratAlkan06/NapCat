// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import Combine
import CryptoKit
import NapCatWire
import Testing
@testable import NapCat

/// The pairing record, played by a test: answers each fetch with the next
/// scripted reading (then `.nothing`), records every fetch and deletion.
final class ScriptedPairingRecords: PairingRecordSource, @unchecked Sendable {
    private let lock = NSLock()
    private var script: [PairingFetch]
    private var fetchedNames: [String] = []
    private var deletedNames: [String] = []
    private var deleteAnswer: Bool

    init(_ script: [PairingFetch] = [], deleteAnswer: Bool = true) {
        self.script = script
        self.deleteAnswer = deleteAnswer
    }

    var fetches: [String] { locked { fetchedNames } }
    var deletions: [String] { locked { deletedNames } }
    func answer(_ next: PairingFetch) { locked { script.append(next) } }
    func setDeleteAnswer(_ answer: Bool) { locked { deleteAnswer = answer } }

    func fetch(recordName: String) async -> PairingFetch {
        locked {
            fetchedNames.append(recordName)
            return script.isEmpty ? .nothing : script.removeFirst()
        }
    }

    func delete(recordName: String) async -> Bool {
        locked {
            deletedNames.append(recordName)
            return deleteAnswer
        }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

/// A ticker the test fires by hand; tells its world when it is cancelled.
@MainActor
final class ManualPairingTicker: PairingTicker {
    let fire: @MainActor () -> Void
    private let cancelled: @MainActor () -> Void
    private var done = false

    init(_ fire: @escaping @MainActor () -> Void, cancelled: @escaping @MainActor () -> Void) {
        self.fire = fire
        self.cancelled = cancelled
    }

    func cancel() {
        guard !done else { return }
        done = true
        cancelled()
    }
}

/// A log of what happened, in order, written from any thread (#247: the kill
/// switch, and the keychain's and the record's calls).
final class OrderLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String] = []

    func append(_ entry: String) {
        lock.lock()
        entries.append(entry)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }
}

/// F4 slice S-PAIR-C1 (#168): the shell around the ceremony, over fakes — a
/// scripted pairing record, an in-memory slot, an in-memory outstanding-Unpair
/// record (#247) and its second copy (#268), an in-memory live marker (#339),
/// an in-memory remembered name, a hand-set clock and a hand-fired tick. No
/// CloudKit, keychain, defaults, file or timer is touched.
@MainActor
final class PairingWorld {
    let records: ScriptedPairingRecords
    let items: FakeTopicStore
    /// #247: the outstanding-Unpair record's medium (what reaches the disk in
    /// the app), and the record over it (fresh for every world: a relaunch
    /// is a new world over the same two fakes).
    let unpairMedium: FakeTopicStore
    /// #268: the record's second copy (what reaches the preferences in the
    /// app), over the same rule.
    let unpairCopy: FakeTopicStore
    let unpairs: UnpairRecord
    /// #339: the live marker's medium (what reaches the disk in the app),
    /// and the marker over it (fresh for every world, as the record).
    let markerMedium: FakeTopicStore
    let liveMarker: PairingLiveMarker
    /// #355: the enclave, played with software keys.
    let enclave: SoftwareMacEnclave
    var remembered: String?
    var clock = Date(timeIntervalSince1970: 1_800_000_000)
    var killSwitches = 0
    /// F4 replies: what a row hangs on the kill switch and on a commit.
    var onKillSwitch: () -> Void = {}
    var onWillCommit: () -> Void = {}
    var onDidCommit: () -> Void = {}
    /// The kill switch, as it ran among the fakes' calls (`watchOrder()`).
    let order = OrderLog()
    var audits: [PairingAudit] = []
    var sheets: [Bool] = []
    var announcements: [String] = []
    var nonce: [UInt8]? = PhoneHalf.nonce
    /// Ticks made and not yet cancelled.
    var liveTickers = 0
    private(set) var controller: PairingController!

    /// A handle on the controller's slot: the same item, the same record,
    /// the same marker.
    var keys: PairedKeyStore { PairedKeyStore(items: items, unpairs: unpairs, liveMarker: liveMarker) }

    init(records: ScriptedPairingRecords = ScriptedPairingRecords(), items: FakeTopicStore = FakeTopicStore(),
         unpairMedium: FakeTopicStore = FakeTopicStore(), unpairCopy: FakeTopicStore = FakeTopicStore(),
         markerMedium: FakeTopicStore = FakeTopicStore(), enclave: SoftwareMacEnclave = SoftwareMacEnclave()) {
        self.records = records
        self.enclave = enclave
        self.items = items
        self.unpairMedium = unpairMedium
        self.unpairCopy = unpairCopy
        self.markerMedium = markerMedium
        unpairs = UnpairRecord(medium: unpairMedium, preference: unpairCopy)
        liveMarker = PairingLiveMarker(medium: markerMedium)
        let order = self.order
        controller = PairingController(
            source: records, keys: PairedKeyStore(items: items, unpairs: unpairs, liveMarker: liveMarker), enclave: enclave,
            readRemembered: { [unowned self] in remembered }, writeRemembered: { [unowned self] in remembered = $0 },
            makeNonce: { [unowned self] in nonce }, clock: { [unowned self] in clock },
            killSwitch: { [unowned self] in
                killSwitches += 1
                order.append("killSwitch")
                onKillSwitch()
            }, willCommit: { [unowned self] in
                order.append("willCommit")
                onWillCommit()
            }, didCommit: { [unowned self] in
                order.append("didCommit")
                onDidCommit()
            }, audit: { [unowned self] in audits.append($0) },
            makeTicker: { [unowned self] fire in
                liveTickers += 1
                return ManualPairingTicker(fire) { [unowned self] in liveTickers -= 1 }
            })
        controller.onSheetChange = { [unowned self] in sheets.append($0) }
        controller.announce = { [unowned self] in announcements.append($0) }
    }

    /// Moves the clock and fires the tick, then waits for the record work.
    func advance(to seconds: TimeInterval) async {
        clock = Date(timeIntervalSince1970: 1_800_000_000 + seconds)
        controller.tick()
        await controller.settle()
    }

    /// #247: the keychain's and the record's calls join `order`, after the
    /// kill switch's, as `keychain.<call>` and `record.<call>` (#268: and the
    /// second copy's, as `copy.<call>`; #339: and the live marker's, as
    /// `marker.<call>`); `onDelete` runs inside the keychain's deletion,
    /// before it does anything.
    func watchOrder(onDelete: @escaping @Sendable () -> Void = {}) {
        let order = self.order
        items.setObserver { call in
            order.append("keychain." + call)
            if call == "delete" { onDelete() }
        }
        unpairMedium.setObserver { order.append("record." + $0) }
        unpairCopy.setObserver { order.append("copy." + $0) }
        markerMedium.setObserver { order.append("marker." + $0) }
    }
}

@MainActor
struct PairingControllerTests {
    @Test func aCeremonyRemembersItsNameThenPollsAndFreezes() async throws {
        let response = try PhoneHalf.response()
        let world = PairingWorld(records: ScriptedPairingRecords([.nothing, .found(.response(response))]))
        world.controller.begin()
        #expect(world.sheets == [true], "the sheet shows")
        #expect(world.remembered == PhoneHalf.recordName(), "the NAME is remembered before anything else happens")
        #expect(world.liveTickers == 1, "a live ceremony ticks")
        #expect(world.controller.sheetContent.qrPayload == PhoneHalf.payload())
        await world.advance(to: 2.5)
        #expect(world.records.fetches == [PhoneHalf.recordName()], "fetched by name only")
        #expect(world.controller.state.phase == .showing(offline: false))
        await world.advance(to: 5)
        guard case .comparing(let candidate) = world.controller.state.phase else {
            Issue.record("not comparing: \(world.controller.state.phase)")
            return
        }
        #expect(candidate.response == response)
        #expect(world.controller.sheetContent.screen == .compare && world.controller.sheetContent.qrPayload == nil)
        #expect(world.items.storedValue == nil, "nothing is kept before Codes Match")
        #expect(world.announcements.last?.hasPrefix(PairingSheetContent.compareLine) == true)
        #expect(world.announcements.last?.hasSuffix(candidate.fingerprint.spoken) == true, "the code is spoken as it appears")
    }

    /// Commit order: verify → display → Codes Match → keychain write →
    /// record delete (and only then the remembered name goes).
    @Test func codesMatchWritesTheKeyThenDeletesTheRecord() async throws {
        let response = try PhoneHalf.response()
        let world = PairingWorld(records: ScriptedPairingRecords([.found(.response(response))]))
        world.controller.begin()
        await world.advance(to: 2.5)
        world.clock = Date(timeIntervalSince1970: 1_800_000_010)
        world.controller.codesMatch()
        #expect(world.items.writeCount == 1)
        let phone = try #require(PairedPhone(publicKey: response.publicKey, pairedAt: world.clock))
        #expect(world.items.storedValue == PairedKeyStore.text(of: phone))
        #expect(world.controller.paired == .paired(phone))
        #expect(world.controller.state.phase == .paired(phone.fingerprint))
        await world.controller.settle()
        #expect(world.records.deletions == [PhoneHalf.recordName()])
        #expect(world.remembered == nil, "the name is forgotten once the record is gone")
        #expect(world.controller.paneState == .paired(phone.fingerprint, since: phone.pairedAt))
        #expect(world.audits.contains(.committed))
        #expect(world.sheets == [true], "Done closes it, not the commit (no auto-close)")
        world.controller.cancel()
        #expect(world.sheets == [true, false])
    }

    @Test func aFailedKeychainWriteEndsSaveFailedAndKeepsTheOldKey() async throws {
        let response = try PhoneHalf.response()
        let world = PairingWorld(records: ScriptedPairingRecords([.found(.response(response))]))
        let old = try #require(PairedPhone(publicKey: Array(P256.Signing.PrivateKey().publicKey.x963Representation),
                                           pairedAt: Date(timeIntervalSince1970: 1_700_000_000)))
        #expect(world.keys.commit(old))
        world.controller.begin()
        #expect(world.controller.paneState == .rotating(old.fingerprint, since: old.pairedAt))
        #expect(world.controller.state.rotating)
        await world.advance(to: 2.5)
        world.items.setFailWrites(true)
        world.controller.codesMatch()
        #expect(world.controller.state.phase == .ended(.saveFailed))
        #expect(world.controller.paired == .paired(old), "no partial state: the old pairing stands")
        await world.controller.settle()
        #expect(world.records.deletions == [PhoneHalf.recordName()])
    }

    /// Nonce death is total, whatever ends the ceremony, and the record is
    /// deleted each time.
    @Test func everyEndBurnsTheNonceAndDeletesTheRecord() async throws {
        let ends: [(String, (PairingWorld) async throws -> Void)] = [
            ("cancel", { $0.controller.cancel() }),
            ("the window", { await $0.advance(to: 300) }),
            ("They Don't Match", { world in
                world.records.answer(.found(.response(try PhoneHalf.response())))
                await world.advance(to: 2.5)
                world.controller.codesDiffer()
            }),
            ("a refusal", { world in
                world.records.answer(.found(.response(try PhoneHalf.response(macNonce: PhoneHalf.otherNonce))))
                await world.advance(to: 2.5)
            }),
            ("a second, different response", { world in
                world.records.answer(.found(.response(try PhoneHalf.response())))
                world.records.answer(.found(.response(try PhoneHalf.response())))
                await world.advance(to: 2.5)
                await world.advance(to: 5)
            }),
        ]
        for (name, end) in ends {
            let world = PairingWorld()
                world.controller.begin()
            try await end(world)
            await world.controller.settle()
            #expect(!world.controller.state.holdsNonce, "\(name): the nonce survived")
            #expect(world.records.deletions == [PhoneHalf.recordName()], "\(name): the record was not deleted")
            #expect(world.remembered == nil, "\(name)")
            #expect(world.liveTickers == 0, "\(name): the tick outlived the ceremony")
            #expect(world.items.writeCount == 0, "\(name): something was kept")
        }
    }

    /// A deletion that fails leaves the name remembered for the next launch,
    /// and that launch deletes it by name — never with a nonce.
    @Test func aLeftoverNameIsDeletedAtTheNextLaunch() async {
        let first = PairingWorld()
        first.records.setDeleteAnswer(false)
        first.controller.begin()
        first.controller.cancel()
        await first.controller.settle()
        #expect(first.remembered == PhoneHalf.recordName(), "kept: the record may still be there")

        let relaunch = PairingWorld()
        relaunch.remembered = first.remembered
        relaunch.controller.deleteRememberedRecord()
        await relaunch.controller.settle()
        #expect(relaunch.records.deletions == [PhoneHalf.recordName()])
        #expect(relaunch.remembered == nil && relaunch.audits == [.leftoverDeleted])

        let stillFailing = PairingWorld()
        stillFailing.remembered = "f".padding(toLength: 64, withPad: "f", startingAt: 0)
        stillFailing.records.setDeleteAnswer(false)
        stillFailing.controller.deleteRememberedRecord()
        await stillFailing.controller.settle()
        #expect(stillFailing.remembered != nil && stillFailing.audits == [.leftoverKept])

        let nothing = PairingWorld()
        nothing.controller.deleteRememberedRecord()
        await nothing.controller.settle()
        #expect(nothing.records.deletions.isEmpty && nothing.audits.isEmpty, "no leftover, no deletion")
    }

    /// S-PAIR-C1.5 (#170): a remembered name of any shape but a pairing
    /// record's (64 lowercase hex digits) names no record this Mac made:
    /// nothing is deleted by it, and it is forgotten.
    @Test(arguments: CloudKitPairingRecordsTests.malformedNames)
    func aLeftoverOfAnyOtherShapeIsNeverDeleted(_ name: String) async {
        let world = PairingWorld()
        world.remembered = name
        world.controller.deleteRememberedRecord()
        await world.controller.settle()
        #expect(world.records.deletions.isEmpty, "nothing is deleted by it")
        #expect(world.remembered == nil && world.audits == [.leftoverMalformed])
    }

    /// A late answer to an earlier ceremony's fetch is dropped.
    @Test func aStaleFetchIsDropped() async throws {
        let world = PairingWorld(records: ScriptedPairingRecords([.found(.response(try PhoneHalf.response()))]))
        world.controller.begin()
        world.clock = Date(timeIntervalSince1970: 1_800_000_002.5)
        world.controller.tick()
        world.nonce = PhoneHalf.otherNonce
        world.controller.begin()
        await world.controller.settle()
        #expect(world.controller.state.phase == .showing(offline: false), "the old ceremony's response is not the new one's")
        #expect(world.controller.sheetContent.qrPayload == PhoneHalf.payload(PhoneHalf.otherNonce))
    }

    @Test func noNonceNoCeremony() {
        let world = PairingWorld()
        world.nonce = nil
        world.controller.begin()
        #expect(world.controller.state.phase == .idle && world.sheets.isEmpty && world.remembered == nil)
        #expect(world.audits == [.nonceUnavailable] && world.liveTickers == 0)
    }

    /// Unpair deletes the slot and runs the kill switch, whatever the
    /// deletion came to.
    @Test func unpairDeletesTheKeyAndRunsTheKillSwitch() throws {
        let world = PairingWorld()
        let phone = try #require(PairedPhone(publicKey: Array(P256.Signing.PrivateKey().publicKey.x963Representation),
                                             pairedAt: world.clock))
        #expect(world.keys.commit(phone))
        world.controller.refreshPaired()
        #expect(world.controller.paneState == .paired(phone.fingerprint, since: phone.pairedAt))
        world.controller.unpair()
        #expect(world.items.storedValue == nil && world.killSwitches == 1 && world.audits == [.unpaired])
        #expect(world.controller.paneState == .notPaired)
        world.items.setFailDeletes(true)
        #expect(world.keys.commit(phone))
        world.controller.unpair()
        #expect(world.killSwitches == 2 && world.audits == [.unpaired, .unpairFailed], "the kill switch runs regardless")
    }

    // MARK: - #240: an Unpair the keychain refused

    /// A world with `phone` paired and the pane read, counting the pane's
    /// change callbacks into `changes`.
    static func paired(_ world: PairingWorld, changes: @escaping @MainActor () -> Void = {}) throws -> PairedPhone {
        let phone = try #require(PairedPhone(publicKey: Array(P256.Signing.PrivateKey().publicKey.x963Representation),
                                             pairedAt: world.clock))
        #expect(world.keys.commit(phone))
        world.controller.refreshPaired()
        #expect(world.controller.paneState == .paired(phone.fingerprint, since: phone.pairedAt))
        world.controller.onPaneChange = changes
        return phone
    }

    /// The keychain refuses the deletion and the re-read still finds the
    /// key: the pane says Unpair failed, not Paired, the kill switch ran and
    /// the refusal is logged. Try Again with the keychain now willing
    /// deletes it: Not paired, and the refusal is forgotten.
    @Test func aRefusedUnpairIsShownWhileTheKeyStillReads() throws {
        let world = PairingWorld()
        var changes = 0
        let phone = try Self.paired(world) { changes += 1 }
        world.items.setFailDeletes(true)
        world.controller.unpair()
        #expect(world.controller.paneState == .unpairFailed, "not Paired: the owner asked for the key to go")
        #expect(world.controller.paired == .unpairOutstanding, "#247: the slot reads the Unpair as outstanding")
        #expect(world.items.storedValue == PairedKeyStore.text(of: phone), "vacuity: the key is still stored")
        #expect(world.killSwitches == 1 && world.audits == [.unpairFailed])
        #expect(changes == 1, "the pane hears of it once")
        world.controller.refreshPaired()
        #expect(world.controller.paneState == .unpairFailed, "a menu or Settings open keeps it")

        world.items.setFailDeletes(false)
        world.controller.retryUnpair()
        #expect(world.items.storedValue == nil && world.items.deleteCount == 2, "Try Again deletes again")
        #expect(world.controller.paneState == .notPaired && world.controller.paired == .notPaired)
        #expect(world.killSwitches == 2 && world.audits == [.unpairFailed, .unpaired], "Try Again is Unpair again")
        #expect(changes == 2)
        world.controller.retryUnpair()
        #expect(world.items.deleteCount == 2 && world.killSwitches == 2 && world.audits.count == 2,
                "no refusal stands: Try Again does nothing")
    }

    /// The keychain refuses the deletion AND the read after it: the SAME
    /// state, never "Not paired" while the key may still be stored. Try
    /// Again still refused keeps it; once the deletion goes through, Not
    /// paired.
    @Test func aRefusedUnpairIsShownWhenTheReadIsRefusedToo() throws {
        let world = PairingWorld()
        _ = try Self.paired(world)
        world.items.setFailDeletes(true)
        world.items.setReadAnswer(.failed(status: -25308))
        world.controller.unpair()
        #expect(world.controller.paired == .unpairOutstanding, "the read was refused, and the record holds it")
        #expect(world.controller.paneState == .unpairFailed, "not Not paired")
        #expect(world.killSwitches == 1 && world.audits == [.unpairFailed])

        world.controller.retryUnpair()
        #expect(world.controller.paneState == .unpairFailed, "refused again: it stays")
        #expect(world.items.deleteCount == 2 && world.killSwitches == 2 && world.audits == [.unpairFailed, .unpairFailed])
        world.controller.refreshPaired()
        #expect(world.controller.paneState == .unpairFailed)

        world.items.setFailDeletes(false)
        world.items.setReadAnswer(nil)
        world.controller.retryUnpair()
        #expect(world.controller.paneState == .notPaired && world.items.storedValue == nil)
        #expect(world.audits == [.unpairFailed, .unpairFailed, .unpaired])
    }

    /// A deletion that goes through: today's pane, row for row.
    @Test func anUnpairThatGoesThroughShowsTodaysPane() throws {
        let world = PairingWorld()
        var changes = 0
        _ = try Self.paired(world) { changes += 1 }
        world.controller.unpair()
        #expect(world.controller.paneState == .notPaired && world.killSwitches == 1 && world.audits == [.unpaired])
        #expect(MenuStateModel.pairingRows(world.controller.paneState) == MenuStateModel.pairingRows(.notPaired))
        #expect(changes == 1, "one change: the slot read")
        world.controller.retryUnpair()
        #expect(world.items.deleteCount == 1 && world.killSwitches == 1, "Try Again only after a refusal")
    }

    /// From a refused Unpair, a new pairing is a first one (the sheet never
    /// says the old pairing keeps working). A save whose key write is refused
    /// leaves the refusal standing; one that goes through replaces the key
    /// and clears it, so a late Try Again, with the keychain willing by then,
    /// deletes nothing and runs no kill switch.
    @Test func pairingANewIPhoneAfterARefusedUnpairClearsIt() async throws {
        let world = PairingWorld()
        let old = try Self.paired(world)
        world.items.setFailDeletes(true)
        world.controller.unpair()
        #expect(world.controller.paneState == .unpairFailed)

        world.records.answer(.found(.response(try PhoneHalf.response())))
        world.controller.begin()
        #expect(!world.controller.state.rotating && world.controller.sheetContent.title == "Pair iPhone")
        #expect(world.audits.last == .begun(rotating: false))
        #expect(world.controller.paneState == .unpairFailed, "it stays on screen while the code is up")
        await world.advance(to: 2.5)
        world.items.setFailWrites(true)
        world.controller.codesMatch()
        #expect(world.controller.state.phase == .ended(.saveFailed))
        world.controller.cancel()
        #expect(world.controller.paneState == .unpairFailed && world.controller.paired == .unpairOutstanding)
        #expect(world.items.storedValue == PairedKeyStore.text(of: old), "nothing was saved")

        let response = try PhoneHalf.response()
        world.records.answer(.found(.response(response)))
        world.items.setFailWrites(false)
        world.controller.begin()
        await world.advance(to: 5)
        world.controller.codesMatch()
        let phone = try #require(PairedPhone(publicKey: response.publicKey, pairedAt: world.clock))
        #expect(world.items.storedValue == PairedKeyStore.text(of: phone), "the new key replaced the old")
        #expect(world.unpairMedium.storedValue == nil, "#247: and the record went with it")
        #expect(world.controller.paneState == .paired(phone.fingerprint, since: phone.pairedAt))
        world.controller.cancel()
        await world.controller.settle()
        #expect(world.controller.paneState == .paired(phone.fingerprint, since: phone.pairedAt))
        world.items.setFailDeletes(false)
        world.controller.retryUnpair()
        #expect(world.items.storedValue == PairedKeyStore.text(of: phone) && world.items.deleteCount == 1
                && world.killSwitches == 1, "a late Try Again unpairs nothing")
    }

    // MARK: - #247: a refused Unpair binds the slot, across relaunches

    /// The refusal survives a relaunch: the next launch's controller, slot
    /// and record (fresh objects over the same two fakes) still read the
    /// Unpair as outstanding — while the key reads back and while the read
    /// is refused — and Try Again there removes the key and the record.
    @Test func aRefusedUnpairSurvivesARelaunch() throws {
        let first = PairingWorld()
        let phone = try Self.paired(first)
        first.items.setFailDeletes(true)
        first.controller.unpair()
        #expect(first.controller.paneState == .unpairFailed)
        #expect(first.unpairMedium.storedValue != nil, "vacuity: the record reached the disk")

        let relaunch = PairingWorld(items: first.items, unpairMedium: first.unpairMedium, markerMedium: first.markerMedium)
        relaunch.controller.refreshPaired()
        #expect(relaunch.controller.paneState == .unpairFailed && relaunch.controller.paired == .unpairOutstanding)
        #expect(relaunch.items.storedValue == PairedKeyStore.text(of: phone), "vacuity: the key is still stored")
        relaunch.items.setReadAnswer(.failed(status: -25308))
        relaunch.controller.refreshPaired()
        #expect(relaunch.controller.paneState == .unpairFailed, "a refused read is held too")
        relaunch.items.setReadAnswer(nil)

        relaunch.items.setFailDeletes(false)
        relaunch.controller.retryUnpair()
        #expect(relaunch.items.storedValue == nil && relaunch.unpairMedium.storedValue == nil, "the key, then the record")
        #expect(relaunch.controller.paneState == .notPaired && relaunch.killSwitches == 1 && relaunch.audits == [.unpaired])
    }

    /// Unpair turns Remote approvals off BEFORE the keychain is asked to
    /// delete the key (and before the record is written), whether the
    /// deletion goes through or is refused; so does Try Again. #339: the
    /// live marker is removed next, before the keychain is asked for
    /// anything. The record is written before the deletion, and goes only
    /// after one that went through.
    @Test func theKillSwitchRunsBeforeTheKeychainIsAskedToDelete() throws {
        for refused in [false, true] {
            let world = PairingWorld()
            _ = try Self.paired(world)
            world.items.setFailDeletes(refused)
            world.watchOrder()
            world.controller.unpair()
            let order = world.order.all
            let asked: [String] = ["killSwitch", "marker.delete", "marker.read", "keychain.read", "record.write", "copy.write",
                                   "keychain.delete"]
            let removed: [String] = refused ? [] : ["record.delete", "copy.delete"]
            #expect(Array(order.prefix(asked.count + removed.count)) == asked + removed, "refused \(refused): \(order)")
            #expect(world.markerMedium.storedValue == nil, "refused \(refused): the marker is gone")
            #expect(order.contains("record.delete") == !refused, "refused \(refused): the record goes after a deletion only")
            #expect(order.contains("copy.delete") == !refused, "refused \(refused): and so does its copy")
            guard refused else { continue }

            world.items.setFailDeletes(false)
            let before = world.order.all.count
            world.controller.retryUnpair()
            let retried: [String] = Array(world.order.all.dropFirst(before))
            let deletion: Int = retried.firstIndex(of: "keychain.delete") ?? 0
            let recordGone: Int = retried.firstIndex(of: "record.delete") ?? 0
            let markerGone: Int = retried.firstIndex(of: "marker.delete") ?? 0
            #expect(retried.first == "killSwitch" && deletion > 0 && recordGone > deletion, "Try Again: \(retried)")
            #expect(markerGone > 0 && markerGone < deletion, "Try Again: the marker, then the deletion: \(retried)")
        }
    }

    /// A deletion that hangs cannot hold the kill switch back: what the
    /// keychain's deletion finds the moment it is asked — all that a
    /// deletion which then hangs, or is refused, ever sees — is the kill
    /// switch already run and the record already written. The deletion
    /// itself takes that note, then answers its refusal.
    @Test func aDeletionThatHangsFindsTheKillSwitchAlreadyRun() throws {
        for retry in [false, true] {
            let world = PairingWorld()
            _ = try Self.paired(world)
            world.items.setFailDeletes(true)
            if retry { world.controller.unpair() }
            let order = world.order
            let start = order.all.count
            let record = world.unpairMedium
            let atDeletion = OrderLog()
            world.watchOrder {
                for entry in order.all.dropFirst(start) { atDeletion.append(entry) }
                atDeletion.append(record.storedValue == nil ? "no record" : "record stored")
            }
            if retry { world.controller.retryUnpair() } else { world.controller.unpair() }
            let expected: [String] = retry
                ? ["killSwitch", "keychain.read", "record.read", "copy.read", "marker.delete", "marker.read", "keychain.delete",
                   "record stored"]
                : ["killSwitch", "marker.delete", "marker.read", "keychain.read", "record.write", "copy.write", "keychain.delete",
                   "record stored"]
            #expect(atDeletion.all == expected, "retry \(retry): as the deletion was asked, \(atDeletion.all)")
            #expect(world.items.deleteCount == (retry ? 2 : 1) && world.controller.paneState == .unpairFailed,
                    "vacuity: the deletion was asked, and refused")
        }
    }

    /// Try Again deletes only while the record holds what the slot reads.
    /// Here the record's own removal is refused, so it still names the old
    /// key after a new pairing: the new pairing shows as paired, with no Try
    /// Again, and a Try Again from a pane that still showed the refusal
    /// deletes nothing.
    @Test func tryAgainIsBoundToThePairingUnpairWasAskedToRemove() async throws {
        let world = PairingWorld()
        _ = try Self.paired(world)
        world.items.setFailDeletes(true)
        world.controller.unpair()
        world.unpairMedium.setFailDeletes(true)

        let response = try PhoneHalf.response()
        world.records.answer(.found(.response(response)))
        world.controller.begin()
        await world.advance(to: 2.5)
        world.controller.codesMatch()
        let phone = try #require(PairedPhone(publicKey: response.publicKey, pairedAt: world.clock))
        world.controller.cancel()
        await world.controller.settle()
        #expect(world.items.storedValue == PairedKeyStore.text(of: phone) && world.unpairMedium.storedValue != nil,
                "vacuity: the new key is stored, and the record still names the old one")
        #expect(world.controller.paneState == .paired(phone.fingerprint, since: phone.pairedAt), "no Try Again for the new pairing")
        world.items.setFailDeletes(false)
        world.controller.retryUnpair()
        #expect(world.items.deleteCount == 1 && world.killSwitches == 1, "Try Again is not offered, and does nothing")

        // A pane that still shows the refusal while the slot changed behind
        // it: Try Again checks the slot itself.
        let stale = PairingWorld()
        _ = try Self.paired(stale)
        stale.items.setFailDeletes(true)
        stale.controller.unpair()
        #expect(stale.controller.paneState == .unpairFailed)
        stale.unpairMedium.setFailDeletes(true)
        let other = try #require(PairedPhone(publicKey: Array(P256.Signing.PrivateKey().publicKey.x963Representation),
                                             pairedAt: stale.clock))
        #expect(stale.keys.commit(other))
        stale.items.setFailDeletes(false)
        let marked: String? = stale.markerMedium.storedValue
        #expect(marked != nil, "vacuity: the pairing written since has its live marker")
        stale.controller.retryUnpair()
        #expect(stale.items.storedValue == PairedKeyStore.text(of: other) && stale.items.deleteCount == 1,
                "the pairing written since is never deleted")
        #expect(stale.markerMedium.storedValue == marked && stale.markerMedium.deleteCount == 1,
                "#339: nor is its marker removed (the one removal was the refused Unpair's)")
        #expect(stale.controller.paneState == .paired(other.fingerprint, since: other.pairedAt))
    }

    // MARK: - #268: the record's two stored copies

    /// A world with a refused Unpair (#343) whose live marker's removal and
    /// record's file write the Mac both refused; the preferences copy is
    /// taken.
    static func unrecorded(_ world: PairingWorld, changes: @escaping @MainActor () -> Void = {}) throws {
        _ = try Self.paired(world, changes: changes)
        world.items.setFailDeletes(true)
        world.markerMedium.setFailDeletes(true)
        world.unpairMedium.setFailWrites(true)
        world.watchOrder()
        world.controller.unpair()
    }

    /// The keychain refused the deletion and the Mac refused both the live
    /// marker's removal and the record's file write, the preferences copy
    /// taken: the kill switch ran first, the pane has its own line (the
    /// running NapCat still refuses the key) and the log says the Unpair is
    /// not saved yet.
    @Test func aRefusedUnpairWhoseMarkerAndFileTheMacRefusedHasItsOwnLine() throws {
        let world = PairingWorld()
        try Self.unrecorded(world)
        #expect(world.controller.paneState == .unpairUnrecorded && world.controller.paired == .unpairOutstanding)
        #expect(world.audits == [.unpairFailed, .unpairUnrecorded], "\(world.audits)")
        let order = world.order.all
        let asked: [String] = ["killSwitch", "marker.delete", "keychain.read", "record.write", "copy.write", "keychain.delete"]
        #expect(Array(order.prefix(asked.count)) == asked, "\(order)")
        #expect(world.markerMedium.storedValue != nil && world.unpairMedium.storedValue == nil, "vacuity: neither taken")
        #expect(world.unpairCopy.storedValue != nil, "vacuity: the preferences copy taken")
    }

    /// Then the Mac takes the marker's removal, the file still refused: the
    /// next menu or Settings opening removes it, the pane says Unpair failed
    /// as before (its own line gone, and it hears of that) and the log says
    /// `pairing.unpairRecorded`.
    @Test func theNextRefreshEndsTheLineOnceTheMarkersRemovalLands() throws {
        let world = PairingWorld()
        var changes = 0
        try Self.unrecorded(world) { changes += 1 }
        let heard = changes
        world.markerMedium.setFailDeletes(false)
        world.controller.refreshPaired()
        #expect(world.markerMedium.storedValue == nil && !world.liveMarker.removalOwed, "the marker is gone")
        #expect(world.unpairMedium.storedValue == nil, "vacuity: the file still refused")
        #expect(world.controller.paneState == .unpairFailed)
        #expect(world.audits == [.unpairFailed, .unpairUnrecorded, .unpairRecorded], "\(world.audits)")
        #expect(changes == heard + 1, "the pane hears that its line changed")
        world.controller.refreshPaired()
        #expect(world.audits.count == 3 && world.controller.paneState == .unpairFailed, "no further line")
    }

    /// Or the Mac takes the file, the marker's removal still refused: the
    /// next menu or Settings opening writes it, the pane says Unpair failed
    /// as before (its own line gone, and it hears of that), the log says
    /// `pairing.unpairRecorded`, and a relaunch still reads the refusal.
    @Test func theNextRefreshWritesTheFileOnceTheMacTakesIt() throws {
        let world = PairingWorld()
        var changes = 0
        try Self.unrecorded(world) { changes += 1 }
        let heard = changes
        world.unpairMedium.setFailWrites(false)
        world.controller.refreshPaired()
        let digest = UnpairRecord.digest(of: world.items.read())
        #expect(world.unpairMedium.storedValue == UnpairRecord.text(of: UnpairRecord.Named(item: digest)), "the file holds the record")
        #expect(world.controller.paneState == .unpairFailed)
        #expect(world.audits == [.unpairFailed, .unpairUnrecorded, .unpairRecorded], "\(world.audits)")
        #expect(changes == heard + 1, "the pane hears that its line changed")
        world.controller.refreshPaired()
        #expect(world.audits.count == 3 && world.unpairMedium.writeCount == 3, "the file kept: not written again, and no further line")

        let relaunch = PairingWorld(items: world.items, unpairMedium: world.unpairMedium, unpairCopy: world.unpairCopy)
        relaunch.controller.refreshPaired()
        #expect(relaunch.controller.paneState == .unpairFailed && relaunch.audits.isEmpty)
    }

    /// The quit's call tries what is owed and reads no keychain: the
    /// marker's removal taken, it lands and the log says so; still refused,
    /// with the file, the log says the Unpair is not saved yet and the pane
    /// is as it was.
    @Test func theQuitTriesWhatIsOwedAgainAndReadsNoKeychain() throws {
        for removalTaken in [true, false] {
            let world = PairingWorld()
            try Self.unrecorded(world)
            let reads = world.items.readCount
            let audits = world.audits.count
            world.markerMedium.setFailDeletes(!removalTaken)
            world.controller.keepUnpairRecord()
            #expect(world.items.readCount == reads, "removal taken \(removalTaken): no keychain read")
            #expect(world.unpairMedium.storedValue == nil, "removal taken \(removalTaken): the file still refused")
            #expect((world.markerMedium.storedValue == nil) == removalTaken, "removal taken \(removalTaken)")
            let lines: [PairingAudit] = Array(world.audits.dropFirst(audits))
            #expect(lines == [removalTaken ? .unpairRecorded : .unpairUnrecorded], "removal taken \(removalTaken): \(lines)")
            #expect(world.controller.paneState == (removalTaken ? .unpairFailed : .unpairUnrecorded), "removal taken \(removalTaken)")
        }
    }

    /// Try Again while the Mac has accepted neither the marker's removal
    /// nor the file's write: the deletion goes through, the refusal ends
    /// with no `pairing.unpairRecorded` line, and later refreshes write
    /// nothing, even once the Mac would take a write.
    @Test func tryAgainWhileUnrecordedEndsItWithNoRecordedLine() throws {
        let world = PairingWorld()
        try Self.unrecorded(world)
        world.items.setFailDeletes(false)
        world.controller.retryUnpair()
        #expect(world.controller.paneState == .notPaired && world.items.storedValue == nil)
        #expect(world.audits == [.unpairFailed, .unpairUnrecorded, .unpaired], "\(world.audits)")
        let writes = (world.unpairMedium.writeCount, world.unpairCopy.writeCount)
        world.unpairMedium.setFailWrites(false)
        world.unpairCopy.setFailWrites(false)
        world.controller.refreshPaired()
        world.controller.keepUnpairRecord()
        #expect(world.unpairMedium.writeCount == writes.0 && world.unpairCopy.writeCount == writes.1, "nothing owed after it")
        #expect(world.unpairMedium.storedValue == nil && world.unpairCopy.storedValue == nil)
    }

    /// One write refused, while the Mac accepted the marker's removal or
    /// the file's write (#343): the file refused with the marker removed,
    /// or the preferences copy refused with the marker's removal refused
    /// too. The refused Unpair's own line and log, as before; the try again
    /// that lands what is owed logs nothing.
    @Test func oneWriteRefusedIsTheRefusedUnpairsLineAndItsRetryIsSilent() throws {
        for fileRefused in [true, false] {
            let world = PairingWorld()
            _ = try Self.paired(world)
            world.items.setFailDeletes(true)
            let refusing = fileRefused ? world.unpairMedium : world.unpairCopy
            let taking = fileRefused ? world.unpairCopy : world.unpairMedium
            refusing.setFailWrites(true)
            world.markerMedium.setFailDeletes(!fileRefused)
            world.controller.unpair()
            #expect(world.controller.paneState == .unpairFailed && world.audits == [.unpairFailed], "file refused \(fileRefused)")
            #expect(refusing.storedValue == nil && taking.storedValue != nil, "file refused \(fileRefused): vacuity: one copy")
            #expect((world.markerMedium.storedValue == nil) == fileRefused, "file refused \(fileRefused): vacuity: the marker")
            refusing.setFailWrites(false)
            world.markerMedium.setFailDeletes(false)
            world.controller.refreshPaired()
            #expect(world.unpairMedium.storedValue == world.unpairCopy.storedValue, "file refused \(fileRefused): the copy written")
            #expect(world.markerMedium.storedValue == nil, "file refused \(fileRefused): the marker removed")
            #expect(world.audits == [.unpairFailed], "file refused \(fileRefused): no line for it")
        }
    }

    /// The marker's removal counted at Unpair, the record's file and
    /// preferences writes both refused: the refused Unpair's own line and
    /// log (#343).
    @Test func aRefusedUnpairWhoseMarkerWasRemovedIsTheRefusedUnpairsLine() throws {
        let world = PairingWorld()
        _ = try Self.paired(world)
        world.items.setFailDeletes(true)
        world.unpairMedium.setFailWrites(true)
        world.unpairCopy.setFailWrites(true)
        world.controller.unpair()
        #expect(world.markerMedium.storedValue == nil && !world.liveMarker.removalOwed, "vacuity: the marker's removal counted")
        #expect(world.unpairMedium.storedValue == nil && world.unpairCopy.storedValue == nil, "vacuity: neither copy taken")
        #expect(world.controller.paneState == .unpairFailed && world.controller.paired == .unpairOutstanding)
        #expect(world.audits == [.unpairFailed], "\(world.audits)")
    }

    /// A pairing committed while the Mac has accepted neither the marker's
    /// removal nor the file's write replaces the key and ends the record; a
    /// later refused Unpair whose writes are taken logs no
    /// `pairing.unpairRecorded` line.
    @Test func aPairingCommittedWhileUnrecordedEndsIt() async throws {
        let world = PairingWorld()
        try Self.unrecorded(world)
        let response = try PhoneHalf.response()
        world.records.answer(.found(.response(response)))
        world.controller.begin()
        await world.advance(to: 2.5)
        world.controller.codesMatch()
        let phone = try #require(PairedPhone(publicKey: response.publicKey, pairedAt: world.clock))
        #expect(world.controller.paneState == .paired(phone.fingerprint, since: phone.pairedAt))
        world.controller.cancel()
        await world.controller.settle()
        #expect(world.controller.paneState == .paired(phone.fingerprint, since: phone.pairedAt))

        world.unpairMedium.setFailWrites(false)
        world.unpairCopy.setFailWrites(false)
        world.controller.unpair()
        #expect(world.controller.paneState == .unpairFailed && world.audits.last == .unpairFailed)
        #expect(!world.audits.contains(.unpairRecorded), "\(world.audits)")
    }

    /// A stored item NapCat cannot read — a text not this build's, or a
    /// read the keychain refuses — has its own pane state (no longer Not
    /// paired), and Unpair, the same confirmed Unpair, removes it. Refused,
    /// it is an outstanding Unpair like any other.
    @Test func anUnreadableItemHasItsOwnStateAndUnpairRemovesIt() throws {
        let world = PairingWorld()
        world.items.replaceValue("not a pairing")
        world.controller.refreshPaired()
        #expect(world.controller.paired == .unreadable && world.controller.paneState == .unreadable)
        world.items.setReadAnswer(.failed(status: -25308))
        world.controller.refreshPaired()
        #expect(world.controller.paneState == .unreadable, "a refused read too")
        world.items.setReadAnswer(nil)
        world.controller.begin()
        #expect(!world.controller.state.rotating && world.controller.paneState == .pairing, "a pairing begun is a first one")
        world.controller.cancel()

        world.controller.unpair()
        #expect(world.items.storedValue == nil && world.controller.paneState == .notPaired)
        #expect(world.killSwitches == 1 && world.audits.last == .unpaired)

        let refused = PairingWorld()
        refused.items.replaceValue("not a pairing")
        refused.controller.refreshPaired()
        refused.items.setFailDeletes(true)
        refused.controller.unpair()
        #expect(refused.controller.paneState == .unpairFailed && refused.items.storedValue == "not a pairing")
    }

    // MARK: - #339: the live marker

    /// A stored key no live marker names (a key an earlier version stored):
    /// not paired, its own pane state, and `pairing.notLive` logged once as
    /// the reading becomes so, not at every read. A pairing begun from it is
    /// a first one (the sheet never says an old pairing keeps working), and
    /// Codes Match makes the new key live.
    @Test func aStoredKeyWithNoMarkerIsNotLiveAndPairingAgainMakesItLive() async throws {
        let world = PairingWorld()
        let old = try #require(PairedPhone(publicKey: Array(P256.Signing.PrivateKey().publicKey.x963Representation),
                                           pairedAt: Date(timeIntervalSince1970: 1_700_000_000)))
        world.items.replaceValue(PairedKeyStore.text(of: old))
        var changes = 0
        world.controller.onPaneChange = { changes += 1 }
        world.controller.refreshPaired()
        #expect(world.controller.paired == .notLive && world.controller.paneState == .notLive)
        #expect(world.audits == [.notLive] && changes == 1, "\(world.audits)")
        world.controller.refreshPaired()
        #expect(world.audits == [.notLive] && changes == 1, "once per change, not per read")
        #expect(world.markerMedium.writeCount == 0, "no read writes a marker")

        let response = try PhoneHalf.response()
        world.records.answer(.found(.response(response)))
        world.controller.begin()
        #expect(!world.controller.state.rotating && world.controller.sheetContent.title == "Pair iPhone")
        #expect(world.audits.last == .begun(rotating: false) && world.controller.paneState == .pairing)
        await world.advance(to: 2.5)
        world.controller.codesMatch()
        let phone = try #require(PairedPhone(publicKey: response.publicKey, pairedAt: world.clock))
        #expect(world.controller.paired == .paired(phone))
        let item = try #require(UnpairRecord.digest(of: .found(PairedKeyStore.text(of: phone))))
        #expect(world.markerMedium.storedValue == PairingLiveMarker.text(naming: item), "the marker names the new item")
        world.controller.cancel()
        await world.controller.settle()
        #expect(world.controller.paneState == .paired(phone.fingerprint, since: phone.pairedAt))
        #expect(world.audits.filter { $0 == .notLive }.count == 1)

        world.markerMedium.replaceValue(nil)
        world.controller.refreshPaired()
        #expect(world.controller.paneState == .notLive && world.audits.filter { $0 == .notLive }.count == 2,
                "logged again as the reading becomes not live again")
    }

    /// Over a live pairing, Codes Match whose marker write the Mac refuses,
    /// or takes without the marker reading back: the ceremony ends
    /// save-failed, the marker is removed, and the new key, stored, counts as
    /// no pairing. The sheet says only that the pairing could not be saved,
    /// with no note that the current pairing keeps working.
    @Test func aMarkerWriteThatDoesNotCountEndsSaveFailedAndNotLive() async throws {
        for refused in [true, false] {
            let world = PairingWorld()
            _ = try Self.paired(world)
            #expect(world.markerMedium.storedValue != nil, "refused \(refused): vacuity: the old pairing is live")
            let response = try PhoneHalf.response()
            world.records.answer(.found(.response(response)))
            world.controller.begin()
            await world.advance(to: 2.5)
            if refused { world.markerMedium.setFailWrites(true) } else { world.markerMedium.setReadAnswer(.notFound) }
            world.controller.codesMatch()
            let phone = try #require(PairedPhone(publicKey: response.publicKey, pairedAt: world.clock))
            #expect(world.controller.state.phase == .ended(.saveFailed), "refused \(refused)")
            let sheet: PairingSheetContent = world.controller.sheetContent
            #expect(world.controller.state.rotating && sheet.title == "Pair a New iPhone", "refused \(refused): a rotation")
            #expect(sheet.subtitle == nil, "refused \(refused): no note says the current pairing keeps working")
            let failed = PanelLine(text: "Failed — the pairing could not be saved. Start over to try again.", severity: .error)
            #expect(sheet.status == failed, "refused \(refused)")
            #expect(world.items.storedValue == PairedKeyStore.text(of: phone), "refused \(refused): the new key is stored")
            #expect(world.markerMedium.storedValue == nil, "refused \(refused): no marker is left")
            #expect(world.controller.paired == .notLive, "refused \(refused): and it counts as no pairing")
            world.controller.cancel()
            await world.controller.settle()
            #expect(world.controller.paneState == .notLive && world.audits.contains(.ended(.saveFailed)), "refused \(refused)")
        }
    }

    /// A pairing made after an Unpair in the same run is live: a marker
    /// write that counted ends "removed this run".
    @Test func aPairingAfterAnUnpairInTheSameRunIsLive() async throws {
        let world = PairingWorld()
        _ = try Self.paired(world)
        world.controller.unpair()
        #expect(world.controller.paneState == .notPaired && world.markerMedium.storedValue == nil)
        let response = try PhoneHalf.response()
        world.records.answer(.found(.response(response)))
        world.controller.begin()
        await world.advance(to: 2.5)
        world.controller.codesMatch()
        let phone = try #require(PairedPhone(publicKey: response.publicKey, pairedAt: world.clock))
        #expect(world.controller.paired == .paired(phone))
        world.controller.cancel()
        world.controller.refreshPaired()
        #expect(world.controller.paneState == .paired(phone.fingerprint, since: phone.pairedAt))
    }

    /// A marker removal the Mac refused at Unpair stays owed and is tried
    /// again first — as the menu or Settings opens, and at the quit, after
    /// the kill switch — before the record's owed writes; the quit reads no
    /// keychain. Once it lands, nothing more is asked of the marker. (#343:
    /// with the file's write refused too, the pane says the Unpair is not
    /// saved yet until then.)
    @Test func anOwedMarkerRemovalLandsAtTheRefreshAndTheQuitBeforeTheRecord() throws {
        for quit in [false, true] {
            let world = PairingWorld()
            _ = try Self.paired(world)
            world.items.setFailDeletes(true)
            world.markerMedium.setFailDeletes(true)
            world.unpairMedium.setFailWrites(true)
            world.controller.unpair()
            #expect(world.controller.paneState == .unpairUnrecorded && world.liveMarker.removalOwed, "quit \(quit): vacuity: owed")
            #expect(world.markerMedium.storedValue != nil, "quit \(quit): vacuity: the marker is still stored")
            #expect(world.liveMarker.reading() == nil, "quit \(quit): this run counts it as removed")
            world.markerMedium.setFailDeletes(false)
            world.unpairMedium.setFailWrites(false)
            world.watchOrder()
            let reads = world.items.readCount
            let start = world.order.all.count
            if quit { world.controller.keepUnpairRecord() } else { world.controller.refreshPaired() }
            let order: [String] = Array(world.order.all.dropFirst(start))
            #expect(Array(order.prefix(3)) == ["marker.delete", "marker.read", "record.write"], "quit \(quit): \(order)")
            #expect(world.markerMedium.storedValue == nil && !world.liveMarker.removalOwed, "quit \(quit): it landed")
            if quit { #expect(world.items.readCount == reads, "the quit reads no keychain") }
            let landed = world.order.all.count
            world.controller.keepUnpairRecord()
            #expect(!world.order.all.dropFirst(landed).contains { $0.hasPrefix("marker.") }, "quit \(quit): nothing more owed")
        }
    }

    /// Unpair… from a stored key no live marker names removes the item:
    /// not paired.
    @Test func unpairFromANotLiveKeyRemovesIt() throws {
        let world = PairingWorld()
        let phone = try #require(PairedPhone(publicKey: Array(P256.Signing.PrivateKey().publicKey.x963Representation),
                                             pairedAt: world.clock))
        world.items.replaceValue(PairedKeyStore.text(of: phone))
        world.controller.refreshPaired()
        #expect(world.controller.paneState == .notLive)
        world.controller.unpair()
        #expect(world.items.storedValue == nil && world.controller.paneState == .notPaired)
        #expect(world.killSwitches == 1 && world.audits == [.notLive, .unpaired], "\(world.audits)")
    }

    /// Zero idle cost: no tick before a ceremony, none after one ends.
    @Test func nothingTicksWhileNoCeremonyIsLive() async {
        let world = PairingWorld()
        world.controller.refreshPaired()
        #expect(world.liveTickers == 0)
        world.controller.begin()
        #expect(world.liveTickers == 1)
        await world.advance(to: 300)
        #expect(world.liveTickers == 0 && world.controller.state.phase == .ended(.expired))
        #expect(world.records.fetches.count <= Int(300 / PairingCeremonyState.pollInterval))
    }

    /// The window's last minute and last ten seconds are announced, once
    /// each; the seconds between are not.
    @Test func theCountdownIsAnnouncedAtOneMinuteAndTenSecondsOnly() async {
        let world = PairingWorld()
        world.controller.begin()
        let opening = world.announcements
        for second in stride(from: 1.0, through: 299, by: 1) { await world.advance(to: second) }
        let countdowns = world.announcements.dropFirst(opening.count).filter { $0.hasPrefix("Code expires in") }
        #expect(countdowns == ["Code expires in 1:00", "Code expires in 0:10"])
    }

    /// S-PAIR-C1.5 (the C1 security delta check's (b)): a live ceremony's shell gives the code away
    /// through no way of describing it — dumped whole, its state reflected —
    /// because the state that holds the nonce redacts itself.
    @Test func aLiveControllerPrintsAndReflectsNoCode() throws {
        let world = PairingWorld()
        world.controller.begin()
        let payload = try #require(world.controller.sheetContent.qrPayload)
        let secrets = Redaction.secrets(payload: payload, nonce: PhoneHalf.nonce)
        #expect(world.controller.state.holdsNonce, "vacuity: the ceremony is live")
        for (name, value) in [("the controller", world.controller as Any), ("its state", world.controller.state),
                              ("its sheet", world.controller.sheetContent)] {
            #expect(Redaction.leaks(value, secrets: secrets).isEmpty, "\(name) leaks through \(Redaction.leaks(value, secrets: secrets))")
        }
    }

    /// S-PAIR-C1.5, the C1.5 security review's R1 (its RP1 probe wrote a fake
    /// key into the slot through `[controller].customMirror.descendant(0,
    /// "keys", "items")`): no reflection from any wrapper — an array's, an
    /// optional's, the controller's own mirror, the slot's — reaches the slot
    /// or its item, so nothing is written by that route; the controller and
    /// the slot print and dump as fixed words. A control: an unredacted
    /// holder of the same item is reached by the same route. (`Mirror`
    /// routes only: the runtimes' own readers ignore the redaction —
    /// `PairingStructureTests.nothingDeclaresARuntimeEntryPoint` and
    /// `nothingCallsTheObjCRuntimeOrLooksUpByName` stop them; raw-pointer
    /// reads remain the accepted R-1 residual.)
    @Test func noReflectionReachesThePairedKeySlot() throws {
        let world = PairingWorld()
        let controller: PairingController = world.controller
        let slot = world.keys
        let attacker = try #require(PairedPhone(publicKey: Array(P256.Signing.PrivateKey().publicKey.x963Representation),
                                                pairedAt: world.clock))
        let routes: [(String, Any?)] = [
            ("RP1: an array's customMirror.descendant", [controller].customMirror.descendant(0, "keys", "items")),
            ("RP1 through an optional", Optional(controller).customMirror.descendant("some", "keys", "items")),
            ("the controller's own mirror", Mirror(reflecting: controller).descendant("keys", "items")),
            ("the slot, by its label", Mirror(reflecting: controller).descendant("keys")),
            ("the record source, by its label", Mirror(reflecting: controller).descendant("source")),
            ("the slot's item, from the slot", Mirror(reflecting: slot).descendant("items")),
            ("the slot's item, through an array", [slot].customMirror.descendant(0, "items")),
            ("#247: the slot's Unpair record, by its label", Mirror(reflecting: slot).descendant("unpairs")),
            ("#339: the slot's live marker, by its label", Mirror(reflecting: slot).descendant("liveMarker")),
        ]
        for (name, reached) in routes {
            #expect(reached == nil, "\(name) reached a part")
            #expect((reached as? any TopicStore)?.write(PairedKeyStore.text(of: attacker)) == nil)
        }
        world.controller.refreshPaired()
        #expect(world.items.writeCount == 0 && world.controller.paneState == .notPaired, "nothing was written")
        for (name, value, word) in [("the controller", controller as Any, "pairing (redacted)"),
                                    ("the slot", slot as Any, "paired key slot (redacted)")] {
            #expect(Mirror(reflecting: value).children.isEmpty, "\(name) reflects a part")
            var dumped = ""
            dump(value, to: &dumped)
            for text in [String(describing: value), String(reflecting: value), dumped] {
                #expect(text.contains(word) && !text.contains("items") && !text.contains("keys"), "\(name): \(text)")
            }
        }
        struct Slot { let items: any TopicStore }
        struct Holder { let keys: Slot }
        #expect([Holder(keys: Slot(items: world.items))].customMirror.descendant(0, "keys", "items") is any TopicStore,
                "vacuity: the route reaches an unredacted holder's item")
    }

    /// The redaction leaves the controller observable: the sheet (SwiftUI's
    /// `@ObservedObject`) still hears every change.
    @Test func theRedactedControllerStillPublishes() {
        let world = PairingWorld()
        var changes = 0
        let watch = world.controller.objectWillChange.sink { changes += 1 }
        world.controller.begin()
        #expect(changes > 0, "a change the sheet would not hear")
        watch.cancel()
    }

    /// Hidden while not key or occluded (S1b), announced; back on key.
    @Test func theSheetHidesTheCodeWhileNotVisible() {
        let world = PairingWorld()
        world.controller.begin()
        world.controller.setVisible(false)
        #expect(world.controller.sheetContent.screen == .hidden && world.controller.sheetContent.qrPayload == nil)
        #expect(world.announcements.last == "Note: " + PairingSheetContent.hiddenLine, "its severity word first")
        #expect(world.controller.state.holdsNonce, "hiding burns nothing")
        world.controller.setVisible(true)
        #expect(world.controller.sheetContent.screen == .code)
    }
}

/// #355: the shell's Mac key, over the enclave played with software keys:
/// made, bounded and self-tested before a ceremony begins; held in one
/// member exactly while the ceremony holds a nonce; handed to the slot's one
/// write by Codes Match; and a pairing of the earlier form reads "pair
/// again", for display alone.
@MainActor
struct PairingControllerMacKeyTests {
    /// The controller holds a block exactly while the ceremony holds a nonce.
    static func invariant(_ world: PairingWorld, _ step: String) {
        #expect(world.controller.holdsMacKeyBlock == world.controller.state.holdsNonce, "\(step): a block without a nonce, or none with one")
    }

    @Test func beginMakesTheMacKeyAndTheQRCarriesItsPublicHalf() {
        let world = PairingWorld()
        world.controller.begin()
        #expect(world.enclave.makeCount == 1 && world.enclave.signCount == 1, "made, then self-tested once")
        #expect(world.controller.holdsMacKeyBlock)
        #expect(world.controller.sheetContent.qrPayload == PhoneHalf.payload())
        #expect(world.items.writeCount == 0 && world.markerMedium.writeCount == 0, "nothing is stored at Begin")
        #expect(world.audits == [.begun(rotating: false)])
        Self.invariant(world, "begun")
    }

    struct Refusal: Sendable {
        let name: String
        let setUp: @Sendable (SoftwareMacEnclave) -> Void
        let audit: PairingAudit
    }

    nonisolated static let refusals: [Refusal] = [
        Refusal(name: "no enclave, or it made no key", setUp: { $0.setMakeFails(true) }, audit: .macKeyUnavailable),
        Refusal(name: "a block of 4,097 bytes", setUp: { $0.setPadding(4_097 - 32) }, audit: .macKeyOutOfBound),
        Refusal(name: "a key whose self-test fails", setUp: { $0.setRestoresAs(P256.Signing.PrivateKey()) }, audit: .macKeySelfTestFailed),
        Refusal(name: "a key the enclave will not sign with", setUp: { $0.setSignFails(true) }, audit: .macKeySelfTestFailed),
        Refusal(name: "a key whose signature its public half does not check", setUp: { $0.setSignsAs(P256.Signing.PrivateKey()) },
                audit: .macKeySelfTestFailed),
    ]

    /// No Mac key: no ceremony — no sheet, no remembered name, no fetch, no
    /// tick, nothing stored, no block held — a closed code, and the pane
    /// says this Mac cannot pair. A Begin that then passes clears it.
    @Test(arguments: refusals.indices)
    func noMacKeyBeginsNothing(_ index: Int) async {
        let row = Self.refusals[index]
        let world = PairingWorld()
        row.setUp(world.enclave)
        var paneChanges = 0
        world.controller.onPaneChange = { paneChanges += 1 }
        world.controller.begin()
        await world.controller.settle()
        #expect(world.controller.state.phase == .idle && !world.controller.state.holdsNonce, "\(row.name)")
        #expect(!world.controller.holdsMacKeyBlock, "\(row.name)")
        #expect(world.sheets.isEmpty && world.remembered == nil && world.liveTickers == 0 && world.records.fetches.isEmpty, "\(row.name)")
        #expect(world.items.writeCount == 0 && world.markerMedium.writeCount == 0, "\(row.name): nothing stored")
        #expect(world.audits == [row.audit], "\(row.name)")
        #expect(world.controller.paneState == .macKeyUnavailable && paneChanges == 1, "\(row.name)")
        #expect(MenuStateModel.pairingStatusLine(world.controller.paneState).text == MenuStateModel.pairingMacKeyUnavailableLine)

        let fixed = PairingWorld(items: world.items, unpairMedium: world.unpairMedium, unpairCopy: world.unpairCopy,
                                 markerMedium: world.markerMedium)
        fixed.controller.begin()
        #expect(fixed.controller.paneState == .pairing && fixed.controller.holdsMacKeyBlock, "\(row.name): a good Begin pairs")
    }

    /// The bound's edge: a block of exactly 4,096 bytes begins a ceremony.
    @Test func aBlockOf4096BytesBegins() {
        let world = PairingWorld()
        world.enclave.setPadding(4_096 - 32)
        world.controller.begin()
        #expect(world.controller.holdsMacKeyBlock && world.controller.state.holdsNonce)
        #expect(world.audits == [.begun(rotating: false)])
    }

    /// A Begin refused for want of a key over a live ceremony leaves it as
    /// it was: its nonce, its code and its block.
    @Test func aRefusedBeginLeavesALiveCeremonyAsItWas() {
        let world = PairingWorld()
        world.controller.begin()
        let payload = world.controller.sheetContent.qrPayload
        world.enclave.setMakeFails(true)
        world.nonce = PhoneHalf.otherNonce
        world.controller.begin()
        #expect(world.controller.sheetContent.qrPayload == payload && payload != nil)
        #expect(world.controller.holdsMacKeyBlock && world.records.deletions.isEmpty)
        #expect(world.audits == [.begun(rotating: false), .macKeyUnavailable])
        Self.invariant(world, "refused over a live ceremony")
    }

    /// A new Begin over a live ceremony replaces the block: the QR carries
    /// the new key's public half, and the old one is checked no more.
    @Test func aNewBeginReplacesTheBlock() async throws {
        let second = P256.Signing.PrivateKey()
        let world = PairingWorld(enclave: SoftwareMacEnclave(keys: [PairingV2Fixture.macPrivateKey, second]))
        world.controller.begin()
        world.nonce = PhoneHalf.otherNonce
        world.controller.begin()
        let secondMac = Array(second.publicKey.x963Representation)
        #expect(world.controller.sheetContent.qrPayload == PairingV2.payload(nonce: PhoneHalf.otherNonce, macKey: secondMac))
        #expect(world.controller.holdsMacKeyBlock)
        Self.invariant(world, "begun again")
        world.records.answer(.found(.response(try PhoneHalf.response(nonce: PhoneHalf.otherNonce))))
        await world.advance(to: 2.5)
        #expect(world.controller.state.phase == .ended(.refused), "a response for the first key is refused")
        Self.invariant(world, "refused")
    }

    /// Every end drops the block: expired, each refusal, codes differ,
    /// cancel while showing or comparing, a failed save, a commit.
    @Test func everyEndDropsTheBlock() async throws {
        let ends: [(String, (PairingWorld) async throws -> Void)] = [
            ("expired", { await $0.advance(to: 300) }),
            ("a refusal", { world in
                world.records.answer(.found(.response(try PhoneHalf.response(macNonce: PhoneHalf.otherNonce))))
                await world.advance(to: 2.5)
            }),
            ("an earlier-form response", { world in
                world.records.answer(.found(.response(try PhoneHalf.earlierResponse())))
                await world.advance(to: 2.5)
            }),
            ("codes differ", { world in
                world.records.answer(.found(.response(try PhoneHalf.response())))
                await world.advance(to: 2.5)
                Self.invariant(world, "comparing")
                world.controller.codesDiffer()
            }),
            ("cancel while showing", { $0.controller.cancel() }),
            ("cancel while comparing", { world in
                world.records.answer(.found(.response(try PhoneHalf.response())))
                await world.advance(to: 2.5)
                world.controller.cancel()
            }),
            ("a failed save", { world in
                world.records.answer(.found(.response(try PhoneHalf.response())))
                await world.advance(to: 2.5)
                world.items.setFailWrites(true)
                world.controller.codesMatch()
            }),
            ("a commit", { world in
                world.records.answer(.found(.response(try PhoneHalf.response())))
                await world.advance(to: 2.5)
                world.controller.codesMatch()
            }),
        ]
        for (name, end) in ends {
            let world = PairingWorld()
            world.controller.begin()
            #expect(world.controller.holdsMacKeyBlock, "\(name): vacuity")
            try await end(world)
            await world.controller.settle()
            #expect(!world.controller.holdsMacKeyBlock && !world.controller.state.holdsNonce, "\(name): the block survived")
        }
    }

    /// Codes Match stores the block the enclave made, in the one item, and
    /// the signer then signs with it; nothing was written before.
    @Test func codesMatchStoresTheEnclavesBlockAndTheSignerSignsWithIt() async throws {
        let response = try PhoneHalf.response()
        let world = PairingWorld(records: ScriptedPairingRecords([.found(.response(response))]))
        world.controller.begin()
        await world.advance(to: 2.5)
        #expect(world.items.writeCount == 0, "nothing is written before Codes Match")
        world.controller.codesMatch()
        let phone = try #require(PairedPhone(publicKey: response.publicKey, macKey: PairingV2Fixture.macKey, pairedAt: world.clock))
        #expect(world.items.storedValue == PairingV2Fixture.itemText(phone, block: PairingV2Fixture.macBlock))
        #expect(world.controller.paired == .paired(phone))
        #expect(world.markerMedium.storedValue?.hasPrefix(PairingLiveMarker.header + "\n") == true)
        let nonce = [UInt8](repeating: 3, count: 32)
        guard case .signed(let signature) = MacSigner(keys: world.keys, enclave: world.enclave).sign(.selfTest(nonce: nonce)) else {
            Issue.record("the stored block does not sign")
            return
        }
        let message = try #require(PairingV2.selfTestMessage(nonce: nonce))
        #expect(PairingV2Fixture.macPrivateKey.publicKey.isValidSignature(try P256.Signing.ECDSASignature(rawRepresentation: signature),
                                                                          for: SHA256.hash(data: message)))
    }

    /// The commit's self-test over the stored block fails (the enclave
    /// restores another key, or a key whose signature its public half does
    /// not check): not saved, the stored item counts as no pairing, no block
    /// held.
    @Test func aFailedSelfTestAtTheCommitEndsNotSaved() async throws {
        let failures: [(String, (SoftwareMacEnclave) -> Void)] = [
            ("another key restored", { $0.setRestoresAs(P256.Signing.PrivateKey()) }),
            ("a signature the public half does not check", { $0.setSignsAs(P256.Signing.PrivateKey()) }),
        ]
        for (name, fail) in failures {
            let world = PairingWorld(records: ScriptedPairingRecords([.found(.response(try PhoneHalf.response()))]))
            world.controller.begin()
            await world.advance(to: 2.5)
            fail(world.enclave)
            world.controller.codesMatch()
            #expect(world.controller.state.phase == .ended(.saveFailed), "\(name)")
            #expect(world.items.storedValue != nil && world.markerMedium.storedValue == nil, "\(name)")
            #expect(world.markerMedium.writeCount == 0, "\(name): no marker is written")
            #expect(world.controller.paired == .notLive && !world.controller.holdsMacKeyBlock, "\(name)")
        }
    }

    /// The commit reads back another pairing, whole and valid (another
    /// phone, another Mac key, a block that passes the self-test): it is
    /// not the text written, so no marker is written and the pairing is not
    /// saved.
    @Test func aReadBackOfAnotherPairingAtTheCommitEndsNotSaved() async throws {
        let otherBlock = PairingV2Fixture.block(of: P256.Signing.PrivateKey())
        let otherPhone = try #require(PairedPhone(publicKey: Array(P256.Signing.PrivateKey().publicKey.x963Representation),
                                                  macKey: otherBlock.macKey, pairedAt: Date(timeIntervalSince1970: 1_800_000_000)))
        let otherText = PairingV2Fixture.itemText(otherPhone, block: otherBlock)
        #expect(PairedKeyStore.phone(from: otherText) == otherPhone && PairingV2Fixture.selfTest(otherBlock),
                "vacuity: the read-back is a whole pairing whose block passes the self-test")
        let world = PairingWorld(records: ScriptedPairingRecords([.found(.response(try PhoneHalf.response()))]))
        world.controller.begin()
        await world.advance(to: 2.5)
        let items = world.items
        items.setObserver { call in
            if call == "write" { items.setReadAnswer(.found(otherText)) }
        }
        world.controller.codesMatch()
        #expect(items.writeCount == 1, "vacuity: the pairing was written")
        #expect(world.controller.state.phase == .ended(.saveFailed))
        #expect(world.markerMedium.writeCount == 0 && world.markerMedium.storedValue == nil, "no marker is written")
        #expect(world.controller.paired == .notLive && !world.controller.holdsMacKeyBlock)
    }

    /// With a marker of the earlier form and the earlier pairing's item in
    /// the login keychain, this build reads no pairing: the pane says to
    /// pair again (its line and rows), the verifier answers no paired key,
    /// the arming check does not arm, and no query reaches the earlier
    /// item's configuration.
    @Test func anEarlierPairingReadsPairAgainAndNothingElse() async throws {
        let keychain = TwoItemKeychain()
        keychain.seedEarlierItem("napcat-paired-v1\nkey:04\nfingerprint:000000000000\npaired:1800000000\n")
        let markerMedium = FakeTopicStore("napcat-pairing-live-v1\nitem:" + String(repeating: "ab", count: 32) + "\n")
        let keys = PairedKeyStore(items: KeychainTopicStore(item: .pairingV2, calls: keychain.api),
                                  unpairs: UnpairRecord(medium: FakeTopicStore(), preference: FakeTopicStore()),
                                  liveMarker: PairingLiveMarker(medium: markerMedium))
        let controller = PairingController(source: ScriptedPairingRecords(), keys: keys, enclave: SoftwareMacEnclave(),
                                           readRemembered: { nil }, writeRemembered: { _ in }, makeNonce: { nil }, killSwitch: {},
                                           willCommit: {}, didCommit: {}, audit: { _ in }, makeTicker: { fire in ManualPairingTicker(fire) {} })
        controller.refreshPaired()
        #expect(controller.paired == .notPaired)
        #expect(controller.paneState == .pairAgain)
        #expect(MenuStateModel.pairingStatusLine(.pairAgain).text == MenuStateModel.pairingPairAgainLine)
        #expect(MenuStateModel.pairingRows(.pairAgain).count == 2)
        #expect(DecisionVerifier.verify(try DecisionVerifierTests.signed(), copy: DecisionVerifierTests.copy, keys: keys) { _ in }
                == .unverified(.noPairedKey))
        #expect(!RemoteApprovalsController.armingCheck(toggleOn: { true }, recordPath: { true }, keys: keys)())
        #expect(!keychain.queries.isEmpty, "vacuity: the slot was read")
        for query in keychain.queries {
            #expect(query[kSecUseDataProtectionKeychain as String] as? Bool == true, "a query outside the data-protection keychain")
            #expect(query[kSecAttrAccount as String] as? String == KeychainItemName.pairingV2.account, "a query for another item")
        }
        // The earlier marker is read for display alone: with no marker of the
        // earlier form the pane says not paired; a pairing made now ends it.
        markerMedium.replaceValue(nil)
        controller.refreshPaired()
        #expect(controller.paneState == .notPaired)
    }
}
