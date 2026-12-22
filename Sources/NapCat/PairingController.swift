import Foundation
import NapCatWire
import os
import Security

// F4 slice S-PAIR-C1 (#168, Refs #161): the THIN SHELL around the pure
// `PairingCeremonyState` — it makes the nonce, keeps the clock, runs the
// one-second tick while a ceremony is live, performs the effects the state
// machine returns (the record seam, the paired-key slot, the remembered
// record name, the audit), and owns Unpair. Design:
// design/remote-approvals.md, "Slice S-PAIR".
//
// ZERO IDLE COST: no timer, no fetch and no CloudKit traffic while no
// ceremony is live; the tick and the polls live and die with the sheet.
//
// LIVE TRANSPORT (S-PAIR-C1.5, #170): the app's record seam is
// `CloudKitPairingRecords` (the record path's file), fetching and deleting
// the pairing record by its derived name through the probe-gated live
// database. FAIL-DARK where iCloud is not there for it — no account, no
// network, no Production schema or zone yet, a build with no iCloud
// entitlement: the fetch reads "unreachable", the sheet says "Waiting —
// iCloud is unreachable; still trying", and the ceremony ends with its
// window; no other surface appears. Nothing here arms anything: the stored
// key is read by no decision path until S-PAIR-C2.
//
// #355, PAIRING V2: before a ceremony begins the shell makes the Mac's new
// pairing key through the enclave seam (`MacEnclave`): the key made, its
// block within its bound, and a self-test signature over a fresh nonce
// checked with its public half. Any failure: no ceremony, nothing stored, a
// closed log code, and the pane says this Mac cannot pair. The key's block
// is held in ONE private, unpublished member (`macKeyBlock`) and nowhere
// else: never in the ceremony's state, events or effects. Codes Match hands
// it to the slot's one write, which checks it was made with the candidate's
// Mac key; the shell's copy goes in that same call, whatever the write
// returned, and at every other end: after every event the shell holds a
// block exactly while the ceremony holds a nonce. Nothing is ever written
// before Codes Match.
// UNPRIVILEGED — no sudo, no PLAN §4 command, no subprocess.

/// The repeating one-second tick a live ceremony runs on.
@MainActor
protocol PairingTicker: AnyObject {
    func cancel()
}

/// The app's tick: a main-run-loop timer in the common modes.
@MainActor
final class TimerPairingTicker: PairingTicker {
    private var timer: Timer?

    init(_ fire: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { fire() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
    }
}

/// What Settings › Claude shows for the pairing (the pane's state).
enum PairingPaneState: Equatable, Sendable {
    case notPaired
    /// A ceremony is live and no phone was paired.
    case pairing
    case paired(PairingFingerprint, since: Date)
    /// A ceremony is live over a paired phone, whose key keeps working
    /// until the new code is confirmed.
    case rotating(PairingFingerprint, since: Date)
    /// #240: Unpair asked the keychain to delete the key and the keychain
    /// refused. #247: the slot reads the Unpair as outstanding
    /// (`PairedPhoneRead.unpairOutstanding`) until a deletion or a new
    /// pairing goes through, across relaunches.
    case unpairFailed
    /// #268: as `unpairFailed`, while the Mac has accepted neither the
    /// removal of the live marker nor the write of the record's file
    /// (#343): NapCat refuses the key, and keeps trying to save the Unpair.
    case unpairUnrecorded
    /// #247: an item is stored that NapCat cannot read (the keychain refused
    /// the read, or the text is not a pairing this build reads) and no
    /// Unpair of it is outstanding: no pairing, with Unpair… to remove it.
    case unreadable
    /// #339: a key is stored and reads as a pairing, and no live marker
    /// names it (`PairedPhoneRead.notLive`): no pairing, with Pair a New
    /// iPhone… to pair again and Unpair… to remove it.
    case notLive
    /// #355: no pairing is stored, and the live marker's file holds a
    /// marker of the earlier pairing's form: the iPhone was paired by an
    /// earlier version, and is paired again here.
    case pairAgain
    /// #355: no pairing is stored, and the last Pair iPhone… began nothing:
    /// this Mac made no pairing key (no Secure Enclave, or the key failed
    /// its checks).
    case macKeyUnavailable
}

@MainActor
final class PairingController: ObservableObject, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    typealias TickerFactory = (@escaping @MainActor () -> Void) -> any PairingTicker

    @Published private(set) var state = PairingCeremonyState()
    /// The clock as of the last event: the sheet's countdown reads it.
    @Published private(set) var now: Date
    /// The slot, as last read (`refreshPaired`).
    @Published private(set) var paired = PairedPhoneRead.notPaired
    /// #355: as of the last refresh, no pairing is stored and the live
    /// marker's file holds a marker of the earlier form (display only).
    @Published private(set) var earlierPairing = false
    /// #355: the last Pair iPhone… began nothing for want of the Mac's
    /// pairing key; a begin that passes clears it.
    @Published private(set) var macKeyRefused = false

    /// The sheet must show (true) or close (false).
    var onSheetChange: ((Bool) -> Void)?
    /// What Settings › Claude shows changed.
    var onPaneChange: (() -> Void)?
    /// A VoiceOver announcement: a transition's new line, or the window's
    /// last minute and last ten seconds.
    var announce: ((String) -> Void)?

    private let source: any PairingRecordSource
    private let keys: PairedKeyStore
    /// #355: the enclave seam the Mac's pairing key is made and self-tested
    /// through.
    private let enclave: any MacEnclave
    /// #355: THE provisional Mac key block of the live ceremony, and its one
    /// holder: made by `begin()`, handed to the slot's one write by Codes
    /// Match, dropped at every end. Never published, printed or stored.
    private var macKeyBlock: MacKeyBlock?
    private let readRemembered: () -> String?
    private let writeRemembered: (String?) -> Void
    private let makeNonce: () -> [UInt8]?
    private let clock: () -> Date
    private let killSwitch: () -> Void
    /// F4 replies: what runs before and after every commit. Before the
    /// slot's one write, whatever the slot holds, every open reply ends;
    /// once the commit effect has returned, Replies are read again, once.
    private let willCommit: () -> Void
    private let didCommit: () -> Void
    private let audit: (PairingAudit) -> Void
    private let makeTicker: TickerFactory
    private var ticker: (any PairingTicker)?
    /// Bumped by every begin, so a late fetch for an earlier ceremony is
    /// dropped.
    private var generation = 0
    /// The record work under way (fetches, deletions), for `settle()`.
    private var work: [Task<Void, Never>] = []

    init(source: any PairingRecordSource, keys: PairedKeyStore, enclave: any MacEnclave,
         readRemembered: @escaping () -> String?, writeRemembered: @escaping (String?) -> Void,
         makeNonce: @escaping () -> [UInt8]? = PairingController.secureNonce,
         clock: @escaping () -> Date = Date.init, killSwitch: @escaping () -> Void,
         willCommit: @escaping () -> Void, didCommit: @escaping () -> Void,
         audit: @escaping (PairingAudit) -> Void = PairingLog.record,
         makeTicker: @escaping TickerFactory = { TimerPairingTicker($0) }) {
        self.source = source
        self.keys = keys
        self.enclave = enclave
        self.readRemembered = readRemembered
        self.writeRemembered = writeRemembered
        self.makeNonce = makeNonce
        self.clock = clock
        self.killSwitch = killSwitch
        self.willCommit = willCommit
        self.didCommit = didCommit
        self.audit = audit
        self.makeTicker = makeTicker
        now = clock()
    }

    /// The app's controller, beside the remote-approvals toggle it stops on
    /// Unpair (none in debugBattery mode, like the toggle). Construction does
    /// no I/O: the slot is read when Settings opens, and the live database is
    /// built on the record source's first fetch or deletion. The remembered
    /// name is read from the app's own persistent domain only
    /// (`rememberedName`). #355: the enclave seam is this Mac's Secure
    /// Enclave, built here alone. F4 replies: Unpair's kill switch ends
    /// every open reply and switches Replies off, then the toggle; a commit
    /// ends every open reply first and has Replies read again after.
    static func makeIfEnabled(remoteApprovals: RemoteApprovalsController?, replies: RepliesController?, keys: PairedKeyStore,
                              defaults: UserDefaults) -> PairingController? {
        guard let remoteApprovals else { return nil }
        let domain = Bundle.main.bundleIdentifier ?? ""
        return PairingController(
            source: CloudKitPairingRecords(database: { CloudKitMessageSender.makeLivePairingDatabase() }), keys: keys,
            enclave: MacEnclaveSigner(),
            readRemembered: { Self.rememberedName(in: defaults.persistentDomain(forName: domain)) },
            writeRemembered: { name in
                if let name { defaults.set(name, forKey: DefaultsKey.pairingRecordToDelete) }
                else { defaults.removeObject(forKey: DefaultsKey.pairingRecordToDelete) }
            },
            killSwitch: { [weak remoteApprovals, weak replies] in replies?.unpaired(); remoteApprovals?.setEnabled(false) },
            willCommit: { [weak replies] in replies?.pairingReplaced() }, didCommit: { [weak replies] in replies?.reconcile() })
    }

    /// The remembered record name as the app's OWN persistent domain holds
    /// it (`domain`: that domain's contents), never through the defaults
    /// search list — where a launch argument, the global domain or a
    /// registered default could supply a name for the launch to delete a
    /// record by. nil unless it is text; its shape is checked at the
    /// deletion (`deleteRememberedRecord`).
    nonisolated static func rememberedName(in domain: [String: Any]?) -> String? {
        domain?[DefaultsKey.pairingRecordToDelete] as? String
    }

    /// 32 bytes from the system's cryptographic random source, or nil if it
    /// fails (then no ceremony begins).
    nonisolated static func secureNonce() -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: 32)
        return SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess ? bytes : nil
    }

    // MARK: - What Settings and the sheet render

    /// A refused Unpair shows first, in every phase: the slot reads it as
    /// outstanding (#247), whether or not the item itself still reads; and
    /// (#268) on a line of its own while the Mac has accepted neither the
    /// removal of the live marker nor the write of the record's file (#343).
    var paneState: PairingPaneState {
        let running: Bool
        switch state.phase {
        case .showing, .comparing, .committing: running = true
        case .idle, .paired, .ended: running = false
        }
        switch paired {
        case .unpairOutstanding: return keys.unpairStanding == .unrecorded ? .unpairUnrecorded : .unpairFailed
        case .paired(let phone):
            return running ? .rotating(phone.fingerprint, since: phone.pairedAt) : .paired(phone.fingerprint, since: phone.pairedAt)
        case .unreadable: return running ? .pairing : .unreadable
        case .notLive: return running ? .pairing : .notLive
        case .notPaired: return running ? .pairing : macKeyRefused ? .macKeyUnavailable : earlierPairing ? .pairAgain : .notPaired
        }
    }

    /// #355: whether the shell holds a Mac key block (for the tests: it does
    /// exactly while the ceremony holds a nonce).
    var holdsMacKeyBlock: Bool { macKeyBlock != nil }

    var sheetContent: PairingSheetContent {
        PairingSheetContent.make(state, now: now.timeIntervalSince1970)
    }

    // MARK: - Driving the ceremony

    /// Re-reads the slot (Settings opening, and after every change to it),
    /// after trying again any write of the outstanding-Unpair record this
    /// run still owes (#268). #339: `pairing.notLive` is logged when this
    /// refresh finds the reading changed to `.notLive`. #355: with no
    /// pairing stored, the live marker's file is read for a marker of the
    /// earlier form (display only; no keychain read).
    func refreshPaired() {
        keepUnpairRecord()
        let read = keys.read()
        let earlier = read == .notPaired && keys.holdsEarlierPairing
        guard read != paired || earlier != earlierPairing else { return }
        paired = read
        earlierPairing = earlier
        if read == .notLive { audit(.notLive) }
        onPaneChange?()
    }

    /// Pair iPhone… / Pair a New iPhone… / Start Over. #355: the Mac's new
    /// pairing key is made first (`makeMacKey`); without it nothing begins,
    /// and a live ceremony stays as it was.
    func begin() {
        refreshPaired()
        guard let nonce = makeNonce() else {
            audit(.nonceUnavailable)
            return
        }
        guard let block = makeMacKey(avoiding: nonce) else { return }
        macKeyRefused = false
        macKeyBlock = block
        generation += 1
        // #240: after a refused Unpair the owner asked for the key to go, so
        // a pairing begun then is a first one (the slot reads it as no
        // pairing, #247): its sheet never says the old pairing keeps working.
        let rotating = if case .paired = paired { true } else { false }
        run(.begin(nonce: nonce, macKey: block.macKey, rotating: rotating, now: clock().timeIntervalSince1970))
    }

    /// #355: the Mac's new pairing key, through the enclave seam: made, its
    /// block within its bound, and its self-test passed over a fresh nonce
    /// from the system's random source that is not the ceremony's
    /// (`MacSigner.selfTest`). nil otherwise, with a closed log code, and
    /// the pane says this Mac cannot pair; nothing is stored.
    private func makeMacKey(avoiding nonce: [UInt8]) -> MacKeyBlock? {
        guard let block = enclave.makeKey() else { return refuseMacKey(.macKeyUnavailable) }
        guard block.isWithinBound else { return refuseMacKey(.macKeyOutOfBound) }
        guard let testNonce = Self.secureNonce(), testNonce != nonce,
              MacSigner.selfTest(block, nonce: testNonce, enclave: enclave) else { return refuseMacKey(.macKeySelfTestFailed) }
        return block
    }

    /// #355: a refused Mac key: its line logged, and the pane told.
    private func refuseMacKey(_ line: PairingAudit) -> MacKeyBlock? {
        audit(line)
        let paneBefore = paneState
        macKeyRefused = true
        if paneState != paneBefore { onPaneChange?() }
        return nil
    }

    func cancel() { run(.cancel) }
    func codesMatch() { run(.codesMatch(now: clock().timeIntervalSince1970)) }
    func codesDiffer() { run(.codesDiffer) }

    /// The sheet became key and unoccluded (true), or stopped being so.
    func setVisible(_ visible: Bool) {
        guard visible != state.visible else { return }
        run(.visible(visible))
    }

    /// The one-second tick (the ticker's; tests call it by hand).
    func tick() { run(.tick(now: clock().timeIntervalSince1970)) }

    /// Unpair, after the owner confirmed it: Replies and the remote-approvals
    /// toggle go off through the kill switch FIRST (#247), so no refused or
    /// slow deletion can leave either on; then the slot records the item as the one
    /// to remove and asks the keychain to delete it. A refused deletion
    /// leaves the slot reading the Unpair as outstanding (#240, #247), so the
    /// pane says so, across relaunches; one that goes through ends it.
    func unpair() {
        killSwitch()
        let gone = keys.unpair()
        audit(gone ? .unpaired : .unpairFailed)
        refreshPaired()
    }

    /// #240: Try Again, after a refused Unpair — already confirmed, so no
    /// alert: the kill switch, then the outstanding Unpair's own deletion
    /// (#247). Try Again deletes only while the record holds what the slot
    /// reads. Nothing while the pane shows no refusal.
    func retryUnpair() {
        guard paired == .unpairOutstanding else { return }
        killSwitch()
        let gone = keys.retryUnpair()
        audit(gone ? .unpaired : .unpairFailed)
        refreshPaired()
    }

    /// #268: writes this run's outstanding-Unpair record to each stored copy
    /// still owed (#339: after the live marker's removal this run still
    /// owes) — as the menu or Settings opens, as a pairing begins,
    /// after each Unpair or Try Again (`refreshPaired`), and as NapCat quits,
    /// after the kill switch. It reads no slot. While the Mac has accepted
    /// neither the removal of the live marker nor the write of the record's
    /// file (#343), each try logs `pairing.unpairUnrecorded`; the try at
    /// which it first accepts either logs `pairing.unpairRecorded`. The
    /// pane hears of it when it moves into or out of that state.
    func keepUnpairRecord() {
        let before = keys.unpairStanding
        keys.keepUnpairRecord()
        let after = keys.unpairStanding
        if after == .unrecorded {
            audit(.unpairUnrecorded)
        } else if before == .unrecorded, after == .kept {
            audit(.unpairRecorded)
        }
        if (before == .unrecorded) != (after == .unrecorded) { onPaneChange?() }
    }

    /// Launch: a record name remembered from a ceremony that never ended
    /// (NapCat quit or crashed mid-pairing) is deleted by that name, and
    /// forgotten once it is gone. The nonce was never stored. Only a pairing
    /// record name's shape is acted on (64 lowercase hex digits,
    /// `PairingResponseCheck.isRecordName`): anything else names no record
    /// this Mac made, so nothing is deleted by it, and it is forgotten.
    func deleteRememberedRecord() {
        guard state.phase == .idle, let name = readRemembered() else { return }
        guard PairingResponseCheck.isRecordName(name) else {
            writeRemembered(nil)
            audit(.leftoverMalformed)
            return
        }
        work.append(Task { [weak self] in
            guard let self else { return }
            let gone = await source.delete(recordName: name)
            if gone, readRemembered() == name { writeRemembered(nil) }
            audit(gone ? .leftoverDeleted : .leftoverKept)
        })
    }

    /// Waits for the record work under way (tests).
    func settle() async {
        while !work.isEmpty {
            let pending = work
            work = []
            for task in pending { await task.value }
        }
    }

    // MARK: - Effects

    private func run(_ event: PairingEvent) {
        let before = state
        let paneBefore = paneState
        let secondsBefore = state.secondsLeft(now: now.timeIntervalSince1970)
        now = clock()
        var events = [event]
        var slotChanged = false
        while !events.isEmpty {
            for effect in state.apply(events.removeFirst()) {
                switch perform(effect) {
                case .none: break
                case .some(let next):
                    events.append(next)
                    slotChanged = true
                }
            }
        }
        // #240, #247: a new key written replaces the one Unpair could not
        // remove, and the slot then reads it as the pairing.
        if slotChanged {
            paired = keys.read()
            didCommit()
        }
        // #355: the Mac key block lives exactly as long as the nonce.
        if !state.holdsNonce { macKeyBlock = nil }
        let live = state.phase.isLive
        if live, ticker == nil { ticker = makeTicker { [weak self] in self?.tick() } }
        if !live { ticker?.cancel(); ticker = nil }
        if (before.phase == .idle) != (state.phase == .idle) { onSheetChange?(state.phase != .idle) }
        if let line = PairingSheetContent.announcement(from: before, to: state, secondsBefore: secondsBefore,
                                                       secondsAfter: state.secondsLeft(now: now.timeIntervalSince1970)) {
            announce?(line)
        }
        if paneState != paneBefore { onPaneChange?() }
    }

    /// Performs one effect; a commit returns the keychain write's outcome
    /// as the next event.
    private func perform(_ effect: PairingEffect) -> PairingEvent? {
        switch effect {
        case .rememberRecord(let name):
            writeRemembered(name)
        case .fetch(let name):
            let generation = self.generation
            work.append(Task { [weak self] in
                guard let self else { return }
                let fetched = await source.fetch(recordName: name)
                guard generation == self.generation else { return }
                run(.fetched(fetched, now: clock().timeIntervalSince1970))
            })
        case .delete(let name):
            work.append(Task { [weak self] in
                guard let self else { return }
                if await source.delete(recordName: name), readRemembered() == name { writeRemembered(nil) }
            })
        case .commit(let candidate):
            // F4 replies: what this pairing replaces ends first, before the
            // slot's one write and whatever the slot holds.
            willCommit()
            // #355: the block goes to the slot's one write, and the shell's
            // copy goes now, whatever the write returns. The slot checks the
            // block was made with the candidate's Mac key, and self-tests it
            // as stored, over a fresh nonce that is not the ceremony's.
            let block = macKeyBlock
            macKeyBlock = nil
            guard let block, let phone = PairedPhone(publicKey: candidate.response.publicKey, macKey: candidate.macKey,
                                                     pairedAt: clock()) else { return .committed(false) }
            return .committed(keys.commit(phone, block: block, selfTest: { kept in
                guard let testNonce = Self.secureNonce(), !state.isNonce(testNonce) else { return false }
                return MacSigner.selfTest(kept, nonce: testNonce, enclave: enclave)
            }))
        case .audit(let line):
            audit(line)
        }
        return nil
    }

    // MARK: - Never printed, dumped or reflected (S-PAIR-C1.5, the C1.5 security review's R1)

    /// The shell holds the paired-key slot (PairingStructureTests lock 7): it
    /// prints, debug-prints, dumps and reflects as a fixed word and nothing
    /// more, so no print, description or `Mirror`-based walk — a `Mirror`, or
    /// `customMirror.descendant` from any wrapper, an array or an optional —
    /// reaches the slot through it. It does NOT stop runtime reflection: the
    /// Swift runtime's field reader and the ObjC runtime's ivar reader both
    /// ignore `CustomReflectable` and read the stored fields as declared.
    /// Lock 7's bans stop them — the Swift one by name, the ObjC one by its C
    /// API — not this redaction; raw-pointer reads remain the accepted R-1
    /// residual. The conformance is the class's own, on its declaration (an
    /// extension of the controller is banned, lock 6).
    nonisolated var description: String { "pairing (redacted)" }
    nonisolated var debugDescription: String { description }
    nonisolated var customMirror: Mirror { Mirror(self, children: [], displayStyle: .class) }
}

/// The `pairing` log category: closed codes only (`PairingAudit.code`).
enum PairingLog {
    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "pairing")

    static func record(_ event: PairingAudit) {
        logger.notice("\(event.code, privacy: .public)")
    }
}
