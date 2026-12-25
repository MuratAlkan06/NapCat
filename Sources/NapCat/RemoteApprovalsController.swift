import Foundation
import NapCatSeam
import NapCatWire
import os

// F4 slice S2: the Mac toggle for remote approvals, a THIN SHELL around the
// pure `RemoteApprovalsState`: it reads and writes the stored toggle,
// performs the effects the state machine returns, and owns the seam host.
// It also keeps the prompt lifetime in force (#303), which each prompt
// takes as it opens. Design: design/remote-approvals.md.
//
// BEHIND THE TOGGLE ONLY (lint-locked, ApprovalChannelStructureTests): the
// seam host is built in exactly one place, `approvalsHost`, called only by
// `failDarkHost`, and started only by `listen()`, which runs for a
// switched-on toggle alone; the managed-settings probe runs only as the
// state machine's `.probe` effect, which it returns only while on. Off —
// the default — nothing exists: no socket, no listener, no probe, no timer.
// At launch, whatever the toggle says, the record path deletes the records of
// the prompts a past run remembered (`withdrawRememberedPrompts`; #312).
//
// ARMED AT ONE CHECK (#316, lint-locked): the host's one armed closure is
// the arming check (`armingCheck`), read on the seam's queue as each prompt
// opens, in this order: the switch's latch, the record path (this build can
// reach iCloud: the process's own entitlement), the app's one paired-key
// slot (`.paired` alone), and the latch again. Only while every one reads
// true is a prompt the category gate forwards (a listed command alone)
// saved, through the record store (#299), for the paired iPhone to show;
// any false term, and any fact that cannot be read, keeps the prompt on
// this Mac. Nothing is cached: each prompt reads each fact. Arming is the
// Mac's decision alone, not the iPhone's. The channel server passes an
// answer back to Claude Code only while its own answer switch is on, and
// then only for a listed command it marked itself (#326); every other
// dialog is answered in the terminal.

extension WaitingPromptCounts {
    /// Counts per kind. Exhaustive on purpose: a new gate tool does not
    /// compile until it has its own count.
    init(_ tools: [ApprovalTool]) {
        self.init()
        for tool in tools {
            switch tool {
            case .bash: bash += 1
            case .write: write += 1
            case .edit: edit += 1
            case .notebookEdit: notebookEdit += 1
            case .read: read += 1
            }
        }
    }
}

/// Whether the toggle is on and listening, as one in-process fact any queue
/// can read without waiting on another (#213). Off at construction. The
/// toggle writes it at one site, `run(_:)`, from each new state and before
/// that state's effects run, so the kill switch turns it off before the host
/// stops. Built once, by `makeIfEnabled`, and held by the toggle alone; it
/// is read at its declaration and (#308) by the one gate closure of
/// `makeIfEnabled`, which the wiring reads on the seam's queue before each
/// decision reading is handed to the verifier and (#326) once more
/// after the verifier returned, and (#316) which the arming check reads as
/// each prompt opens, before and after the slot's read (lint-locked).
final class RemoteApprovalsLatch: Sendable {
    private let latched = OSAllocatedUnfairLock(initialState: false)

    /// From any queue; waits on no queue but the lock's own brief hold.
    var isLatchedOn: Bool { latched.withLock { $0 } }

    /// The toggle's one write, on the main actor.
    @MainActor func setLatched(_ on: Bool) {
        latched.withLock { $0 = on }
    }
}

@MainActor
final class RemoteApprovalsController {
    /// Builds the seam host for a socket path (the production factory calls
    /// `failDarkHost`; tests inject their own).
    typealias HostFactory = (_ socketPath: String) -> ApprovalSeamHost

    private let socketPath: String
    /// Whether the toggle is on and listening (`RemoteApprovalsLatch`),
    /// written by `run(_:)` alone.
    private let latch: RemoteApprovalsLatch
    private let readStored: () -> Bool
    private let writeStored: (Bool) -> Void
    /// #303: the prompt lifetime in force, its store read through its one
    /// reader, and its store written.
    private let promptLifetime: PromptLifetimeInForce
    private let readPromptLifetime: () -> Int
    private let writePromptLifetime: (Int) -> Void
    /// #312: the launch pass over the remembered prompts.
    private let withdrawRemembered: () -> Void
    /// #316: the record path's fact, the one the arming check reads, kept
    /// for the menu's caption to mirror. It decides nothing here.
    private let recordPathFact: @Sendable () -> Bool
    private let makeHost: HostFactory
    private let probe: () -> ChannelPolicyFinding
    private let audit: (ApprovalAuditEvent) -> Void
    /// Stop remote control: the stopped fact the record store reads and
    /// sets (`RemoteStopGate`); every event this toggle runs reads it first.
    private let stopGate: RemoteStopGate
    /// The re-arm's two operations, through a record writer of its own: the
    /// stop record's one deletion, and a stop-only read.
    private let deleteStop: (@escaping @Sendable (Bool) -> Void) -> Void
    private let readStop: (@escaping @Sendable (StopPresence) -> Void) -> Void
    /// Each re-arm's own number: a step that returns under another is
    /// dropped.
    private var rearms = 0
    /// F4 replies: whose switch asked for the re-arm that is out. Only a
    /// switch that asked is turned on by it; `run(_:)` forgets both as soon
    /// as no re-arm is out.
    private struct Askers: OptionSet {
        let rawValue: Int
        static let approvals = Askers(rawValue: 1)
        static let replies = Askers(rawValue: 2)
    }
    private var askers: Askers = [] {
        didSet { if state.rearming, askers != oldValue { changeHandler?() } }
    }
    /// F4 replies: the Replies switch, which a remote stop ends too
    /// (`join`).
    private weak var replies: RepliesController?
    private var changeHandler: (() -> Void)?

    private(set) var state = RemoteApprovalsState()
    /// Built on the first switch-on, never before. Kept after the kill switch
    /// (stopped: no socket, no listener, no connection, no timer), so a
    /// save's outcome that arrives for a prompt the kill switch withdrew
    /// still reaches the record store, which deletes a late record once
    /// more. Private, so
    /// nothing outside this file can start it again behind the switch
    /// (lint-locked; tests see the host through their own factory).
    private var host: ApprovalSeamHost?
    /// Where the last read for a waiting alert left off (`waitingPrompts`),
    /// handed back at the next read, so a prompt is new to one read at most.
    /// Kept here, on the main actor; opaque, never a prompt's ID.
    private var relayMark: PromptRelayMark?

    /// `readStored` / `writeStored` are the stored toggle
    /// (`DefaultsKey.remoteApprovalsAnswersEnabled` in the app, #326;
    /// the keys it used before are retired, `RetiredDefaultsKey`, and never
    /// read): the read is the toggle as `RemoteApprovalsPolicy.enabled`
    /// reads it (`storedToggle`). `latch` is written by this toggle alone.
    /// `promptLifetime` is the lifetime in force, the cell the host factory
    /// reads; `readPromptLifetime` / `writePromptLifetime` are its store
    /// (`DefaultsKey.remoteApprovalsPromptLifetimeSeconds` in the app, read
    /// through `storedPromptLifetime`). `withdrawRemembered` (#312) is the
    /// launch pass, run by `withdrawRememberedPrompts` alone. `recordPath`
    /// (#316) is the record path's fact, as the production factory hands it
    /// to the arming check too. `stopGate` is the stopped fact, the one the
    /// production factory hands the record store; `deleteStop` and
    /// `readStop` are the re-arm's two operations.
    init(socketPath: String, latch: RemoteApprovalsLatch, readStored: @escaping () -> Bool,
         writeStored: @escaping (Bool) -> Void,
         promptLifetime: PromptLifetimeInForce, readPromptLifetime: @escaping () -> Int,
         writePromptLifetime: @escaping (Int) -> Void,
         withdrawRemembered: @escaping () -> Void,
         recordPath: @escaping @Sendable () -> Bool,
         stopGate: RemoteStopGate,
         deleteStop: @escaping (@escaping @Sendable (Bool) -> Void) -> Void,
         readStop: @escaping (@escaping @Sendable (StopPresence) -> Void) -> Void,
         makeHost: @escaping HostFactory, probe: @escaping () -> ChannelPolicyFinding,
         audit: @escaping (ApprovalAuditEvent) -> Void = ApprovalAuditLog.record) {
        self.socketPath = socketPath
        self.latch = latch
        self.readStored = readStored
        self.writeStored = writeStored
        self.promptLifetime = promptLifetime
        self.readPromptLifetime = readPromptLifetime
        self.writePromptLifetime = writePromptLifetime
        self.withdrawRemembered = withdrawRemembered
        self.recordPathFact = recordPath
        self.stopGate = stopGate
        self.deleteStop = deleteStop
        self.readStop = readStop
        self.makeHost = makeHost
        self.probe = probe
        self.audit = audit
    }

    /// The single construction site, gated by the debug-sim wiring predicate
    /// (checked FIRST): nil in debugBattery mode, and nil without the lid
    /// guard (it holds the alert topic, a secret the gate keeps on the Mac —
    /// or, when the topic could not be read, the fail-closed nil)
    /// or without a home directory to put the socket in. Construction does
    /// no I/O but one read: the remembered prompts (#312), from the app's
    /// own domain (`storedRememberedPrompts`); nothing listens until a read
    /// of the stored toggle finds it on. The socket path comes from the user database, like the
    /// channel server's, so both land on the same socket. The toggle is
    /// read from the app's own domain (`storedToggle`). The record store's
    /// database is the live one, asked for only on a first save or
    /// retraction (#299), which the host makes only for a prompt the arming
    /// check let through. The toggle's one latch is built here and handed to
    /// the toggle alone (#213); #308: its read, as a closure, is the host's
    /// gate on the decision path, and (#316) the arming check's first and
    /// last term. The prompt lifetime (#303) is one cell, at the default
    /// until the first `reconcile()` reads the app's own domain
    /// (`storedPromptLifetime`); the host reads the cell, never the store.
    /// #308: `keys` is the app's one paired-key slot, the one the pairing
    /// controller writes, handed to the verifier at each verification and
    /// (#316) to the arming check, and kept in no member. #312: the
    /// remembered list is built here once, handed to the host's record
    /// store and to the launch pass, and written through one keyed write.
    /// #316: the record path's fact is this process's own iCloud
    /// entitlement (`CloudKitEntitlementProbe`: an ad-hoc build and the test
    /// runner read false), read through one closure handed to the arming
    /// check and to the toggle, whose caption mirrors it. Stop remote
    /// control: `stop` is the app's one stopped fact, read from its flag,
    /// handed to the host's record store and to the toggle; once a found
    /// stop is persisted and the fact set, its act runs the toggle's kill
    /// switch on the main actor (`remoteStopFound`), and the Replies
    /// switch's. The owner's re-arm
    /// reaches the live database through a record writer of its own (asked
    /// for on its first operation), for the stop's deletion and read alone.
    static func makeIfEnabled(debugBattery: Bool, lidGuard: LidGuardController?,
                              keys: PairedKeyStore,
                              stop: RemoteStopGate,
                              defaults: UserDefaults = .standard) -> RemoteApprovalsController? {
        guard RemoteApprovalsPolicy.remoteApprovalsMayBeConstructed(debugBattery: debugBattery) else { return nil }
        guard let lidGuard, let home = SeamPaths.homeDirectory() else { return nil }
        let lifetime = PromptLifetimeInForce(RemoteApprovalsPolicy.defaultPromptLifetimeSeconds)
        let latch = RemoteApprovalsLatch()
        let recordPath: @Sendable () -> Bool = { CloudKitEntitlementProbe.isEntitled }
        let remembered = RememberedPromptList(Self.storedRememberedPrompts(defaults, domain: Bundle.main.bundleIdentifier ?? ""),
                                              write: { @Sendable in UserDefaults.standard.set($0, forKey: DefaultsKey.remoteApprovalsRememberedPrompts) })
        let stopRecords = ApprovalRecordWriter(database: { CloudKitMessageSender.makeLiveApprovalsDatabase() })
        let controller = RemoteApprovalsController(
            socketPath: SeamPaths.socketPath(home: home),
            latch: latch,
            readStored: { Self.storedToggle(defaults, domain: Bundle.main.bundleIdentifier ?? "") },
            writeStored: { defaults.set($0, forKey: DefaultsKey.remoteApprovalsAnswersEnabled) },
            promptLifetime: lifetime,
            readPromptLifetime: { Self.storedPromptLifetime(defaults, domain: Bundle.main.bundleIdentifier ?? "") },
            writePromptLifetime: { defaults.set($0, forKey: DefaultsKey.remoteApprovalsPromptLifetimeSeconds) },
            withdrawRemembered: { remembered.withdrawAll(database: { CloudKitMessageSender.makeLiveApprovalsDatabase() }) },
            recordPath: recordPath,
            stopGate: stop,
            deleteStop: { stopRecords.deleteStop(completion: $0) },
            readStop: { stopRecords.readStop(completion: $0) },
            makeHost: { Self.failDarkHost(socketPath: $0, secrets: { @Sendable in lidGuard.approvalSecrets },
                                          promptLifetime: { @Sendable in lifetime.currentSeconds },
                                          keys: keys,
                                          toggleOn: { @Sendable in latch.isLatchedOn },
                                          recordPath: recordPath,
                                          remembered: remembered,
                                          stop: stop,
                                          database: { CloudKitMessageSender.makeLiveApprovalsDatabase() }) },
            probe: { ChannelPolicyProbe.probe() })
        stop.setAction { [weak controller] in Task { @MainActor in controller?.remoteStopFound() } }
        return controller
    }

    /// The stored toggle as NapCat reads it (#205): what the app's OWN
    /// persistent domain (`domain`: its name) holds, and what the defaults
    /// search list reads — ON only when both are a Bool `true`
    /// (`RemoteApprovalsPolicy.enabled`). A launch argument, a per-host
    /// value, the global domain or a registered default can never turn it
    /// on, since only the app's own domain is read for that; one that
    /// outranks the app's domain (a launch argument, a managed setting, a
    /// per-host value written with `defaults -currentHost`) can turn it off.
    /// #316, #326: only the switch's own key is read; the keys it used
    /// before (`RetiredDefaultsKey`) never are.
    nonisolated static func storedToggle(_ defaults: UserDefaults, domain: String) -> Bool {
        RemoteApprovalsPolicy.enabled(stored: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsAnswersEnabled],
                                      searched: defaults.object(forKey: DefaultsKey.remoteApprovalsAnswersEnabled))
    }

    /// The prompt lifetime as NapCat reads it (#303): what the app's OWN
    /// persistent domain (`domain`: its name) holds, as
    /// `RemoteApprovalsPolicy.promptLifetimeSeconds` reads it — one of the
    /// six choices, or 30 minutes for anything else. Only that domain is
    /// read: a launch argument, a per-host value, the global domain or a
    /// registered default never sets it.
    nonisolated static func storedPromptLifetime(_ defaults: UserDefaults, domain: String) -> Int {
        RemoteApprovalsPolicy.promptLifetimeSeconds(stored: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsPromptLifetimeSeconds])
    }

    /// The remembered prompts as NapCat reads them (#312): what the app's
    /// OWN persistent domain (`domain`: its name) holds, as it is; nil when
    /// nothing is there. Only that domain is read: a launch argument, a
    /// per-host value, the global domain, another domain or a registered
    /// default never names a prompt (`RememberedPromptList.reading`).
    nonisolated static func storedRememberedPrompts(_ defaults: UserDefaults, domain: String) -> Any? {
        defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsRememberedPrompts]
    }

    /// #316: the arming check, read on the seam's queue as each prompt
    /// opens, in this order: the switch's latch (off: nothing more is read),
    /// the record path, the app's one paired-key slot (`.paired` alone), and
    /// the latch again, after the slot's read returned. Any false term keeps
    /// the prompt on this Mac; a slot that cannot be read, or one an
    /// outstanding Unpair holds, reads as no pairing. Nothing is cached:
    /// every prompt reads every fact (lint-locked, pinned whole).
    nonisolated static func armingCheck(toggleOn: @escaping @Sendable () -> Bool,
                                        recordPath: @escaping @Sendable () -> Bool,
                                        keys: PairedKeyStore) -> @Sendable () -> Bool {
        {
            guard toggleOn(), recordPath() else { return false }
            guard case .paired = keys.read() else { return false }
            return toggleOn()
        }
    }

    /// The app's one host: the ONE call of the wiring (`approvalsHost`),
    /// armed by the arming check alone (#316: `armingCheck` over `toggleOn`,
    /// `recordPath` and `keys`), so a prompt the category gate forwards is
    /// saved for the paired iPhone only while every term reads true as it
    /// opens, and stays on this Mac otherwise (fail-dark on any false term:
    /// then its record store is asked to save nothing, and `database` is
    /// not asked for). Its closures run on the seam's queue, hence
    /// `@Sendable`; `promptLifetime` is read there once as each prompt opens
    /// (#303); `keys` and `toggleOn` are passed through (#308), and so is
    /// `remembered` (#312).
    nonisolated static func failDarkHost(socketPath: String, secrets: @escaping @Sendable () -> [String]?,
                                         promptLifetime: @escaping @Sendable () -> Int,
                                         keys: PairedKeyStore,
                                         toggleOn: @escaping @Sendable () -> Bool,
                                         recordPath: @escaping @Sendable () -> Bool,
                                         remembered: RememberedPromptList,
                                         stop: RemoteStopGate,
                                         database: @escaping @Sendable () -> (any ApprovalRecordDatabase)?,
                                         audit: @escaping @Sendable (ApprovalAuditEvent) -> Void = ApprovalAuditLog.record,
                                         peerReader: @escaping @Sendable (Int32) -> SeamPeer? = SeamSocket.peer(of:))
        -> ApprovalSeamHost {
        approvalsHost(socketPath: socketPath, armed: armingCheck(toggleOn: toggleOn, recordPath: recordPath, keys: keys),
                      secrets: secrets, database: database, audit: audit,
                      keys: keys, toggleOn: toggleOn,
                      remembered: remembered,
                      stop: stop,
                      promptLifetime: promptLifetime, peerReader: peerReader)
    }

    /// The ONE construction of the seam host, and its wiring (#299): the
    /// record store over the writer over `database` (asked for on the
    /// first save or retraction, never before), `armed` passed through, and
    /// each save's outcome handed, from whatever queue CloudKit answers on,
    /// through the host's door (`withIntakeLater`) to the seam's queue,
    /// where the store settles it and the prompt's lifecycle hears it
    /// (`.saveAccepted` or `.saveFailed`), always after the save call has
    /// returned. Nothing here holds the host strongly: a host released by
    /// then drops the outcome; the stopped host the toggle keeps still takes
    /// it, so a record that lands after the kill switch is deleted once more
    /// by the record store, while the intake still holds its prompt and
    /// after it has let it go. Called by `failDarkHost` alone (lint-locked);
    /// tests call it with their own `armed`, database and clock. #303: the
    /// host's intake opens each prompt with `promptLifetime`, and the store
    /// is handed the host's own monotonic clock (`now`), so each record
    /// states the end its lifecycle fixed.
    ///
    /// #308: the host's poll runs the store's ask step (the store held
    /// weakly) every `decisionPollSeconds` while a prompt is forwarded. Each
    /// round's answer is handed, from whatever queue CloudKit answers on,
    /// through the host's later door to the seam's queue, where the store
    /// reads each decision record once and, for each reading, `toggleOn`
    /// (the toggle's latch) is read first: only while it reads on is the
    /// reading handed to the verifier, with `keys`, the app's one slot.
    /// #326: the intake reads `toggleOn` once more after the verifier
    /// returned, and drops the result if it reads off. A released host
    /// drops a late round; the stopped host the toggle keeps still takes
    /// it, and the gate then reads off.
    ///
    /// #312: the store remembers each prompt in `remembered` before its save
    /// is submitted. Each deletion's outcome is handed, from whatever queue
    /// CloudKit answers on, through the host's later door to the seam's
    /// queue, where the store settles it; the host's deletion timer runs the
    /// store's due step (the store held weakly) every `withdrawalSeconds`
    /// while the host listens and a deletion is owed. A released host drops
    /// a late outcome; the stopped host the toggle keeps still takes it, and
    /// schedules nothing.
    ///
    /// The stop gate (`stop`) goes to the record store alone: the store
    /// reads its fact at its own gates, and every decision round names the
    /// stop, judged before any decision of the round. Each forward waits
    /// for a stop read of its own: each read's answer is handed, from
    /// whatever queue CloudKit answers on, through the host's later door to
    /// the seam's queue, where the store submits or keeps each waiting
    /// forward (`stopAnswered`). A released host drops a late answer.
    nonisolated static func approvalsHost(socketPath: String, armed: @escaping () -> Bool,
                                          secrets: @escaping @Sendable () -> [String]?,
                                          database: @escaping @Sendable () -> (any ApprovalRecordDatabase)?,
                                          audit: @escaping @Sendable (ApprovalAuditEvent) -> Void,
                                          keys: PairedKeyStore,
                                          toggleOn: @escaping @Sendable () -> Bool,
                                          remembered: RememberedPromptList,
                                          stop: RemoteStopGate,
                                          promptLifetime: @escaping @Sendable () -> Int,
                                          now: @escaping @Sendable () -> Int = ApprovalSources.monotonicSeconds,
                                          decisionPollSeconds: Double = ApprovalSeamHost.Limits.standard.decisionPollSeconds,
                                          withdrawalSeconds: Double = ApprovalSeamHost.Limits.standard.withdrawalSeconds,
                                          peerReader: @escaping @Sendable (Int32) -> SeamPeer?) -> ApprovalSeamHost {
        // The store is built before the host it is handed to, so the
        // outcome's road is set once both exist (nothing is saved before).
        let outcomes = OSAllocatedUnfairLock<@Sendable (PromptID, ApprovalRecordOutcome) -> Void>(initialState: { _, _ in })
        let rounds = OSAllocatedUnfairLock<@Sendable (DecisionRound) -> Void>(initialState: { _ in })
        let withdrawals = OSAllocatedUnfairLock<@Sendable (PromptID, ApprovalRecordOutcome) -> Void>(initialState: { _, _ in })
        let stopReads = OSAllocatedUnfairLock<@Sendable (StopRead) -> Void>(initialState: { _ in })
        let records = CloudKitApprovalRecords(writer: ApprovalRecordWriter(database: database),
                                              ticks: now,
                                              remembered: remembered,
                                              stop: stop,
                                              onStopRead: { read in stopReads.withLock { $0 }(read) },
                                              onDecisions: { round in rounds.withLock { $0 }(round) },
                                              onWithdrawal: { id, outcome in withdrawals.withLock { $0 }(id, outcome) },
                                              onSaveOutcome: { id, outcome in outcomes.withLock { $0 }(id, outcome) })
        let limits = ApprovalSeamHost.Limits(decisionPollSeconds: decisionPollSeconds, withdrawalSeconds: withdrawalSeconds)
        let host = ApprovalSeamHost(socketPath: socketPath, armed: armed, secrets: secrets, records: records, audit: audit,
                                    now: now, promptLifetime: promptLifetime, pollDecisions: { [weak records] in records?.askForDecisions() },
                                    withdrawalsOwed: { [weak records] in records?.owesWithdrawals == true }, withdrawDue: { [weak records] in records?.withdrawDue() },
                                    peerReader: peerReader, limits: limits)
        outcomes.withLock { $0 = { [weak host, weak records] id, outcome in
            guard let records else { return }
            host?.withIntakeLater { intake in intake.apply(records.settle(outcome, for: id) ? .saveAccepted : .saveFailed, to: id) }
        } }
        rounds.withLock { $0 = { [weak host, weak records] round in
            guard let records else { return }
            host?.withIntakeLater { intake in
                for reading in records.arrive(round) where toggleOn() {
                    intake.receiveDecision(reading.evidence, copy: reading.copy, keys: keys, toggleOn: toggleOn)
                }
            }
        } }
        withdrawals.withLock { $0 = { [weak host, weak records] id, outcome in
            guard let records else { return }
            host?.withIntakeLater { _ in records.settleWithdrawal(outcome, for: id) }
        } }
        stopReads.withLock { $0 = { [weak host, weak records] read in
            guard let records else { return }
            host?.withIntakeLater { _ in records.stopAnswered(read) }
        } }
        return host
    }

    // MARK: - What the menu and Settings render

    var phase: RemoteApprovalsPhase { state.phase }
    var enabled: Bool { state.enabled }
    /// The managed-settings reading, while on.
    var finding: ChannelPolicyFinding? { state.finding }
    /// #303: the prompt lifetime in force, in seconds — what the next
    /// prompt opens with.
    var promptLifetimeSeconds: Int { promptLifetime.currentSeconds }
    /// #316: whether this build can reach iCloud for approvals, as the
    /// arming check reads it — for the caption alone.
    var recordPath: Bool { recordPathFact() }
    /// Stop remote control: whether a remote stop keeps the toggle off, as
    /// the last event this toggle ran found it; whether the owner's re-arm
    /// is out; whether the last one did not confirm the stop gone.
    /// F4 replies: `rearming` and `rearmingReplies` say whose switch asked.
    var stopped: Bool { state.stopped }
    var rearming: Bool { state.rearming && askers.contains(.approvals) }
    var rearmingReplies: Bool { state.rearming && askers.contains(.replies) }
    var rearmFailed: Bool { state.rearmFailed }

    /// What a waiting buzz may say about the permission prompts wired
    /// sessions just relayed, and what the alert lane needs to tell whether
    /// the phone's own prompt push covers a wait: one read of the intake
    /// (`ApprovalIntake.waitingPromptRead`), as counts only. Per kind, those
    /// the gate would forward that opened in the last
    /// `ApprovalIntake.waitingContextSeconds`, and of those the ones with
    /// evidence; how many prompts were relayed since the previous read and
    /// in the last `ApprovalIntake.newPromptSeconds`, and how many of those
    /// are known to have evidence. Every read moves the mark on. Nothing
    /// while not listening — off, the host is never even reached, and the
    /// mark stays.
    func waitingPrompts() -> WaitingPromptContext {
        guard state.phase == .listening, let host else { return .none }
        let mark = relayMark
        let prompts = host.withIntake { $0.waitingPromptRead(after: mark, within: ApprovalIntake.waitingContextSeconds) }
        guard let prompts else { return .none }
        relayMark = prompts.mark
        return WaitingPromptContext(counts: WaitingPromptCounts(prompts.recent),
                                    countsWithEvidence: WaitingPromptCounts(prompts.recentWithEvidence),
                                    newPrompts: prompts.newPrompts, newPromptsWithEvidence: prompts.newPromptsWithEvidence)
    }

    /// #312: the launch pass, whatever the toggle says — the app calls it
    /// once, before the stored toggle is first read: the records of the
    /// prompts a past run remembered are deleted, by their IDs.
    func withdrawRememberedPrompts() {
        withdrawRemembered()
    }

    /// Called (on the main actor) after every change the menu renders.
    func setChangeHandler(_ handler: (() -> Void)?) {
        changeHandler = handler
    }

    // MARK: - Driving the toggle

    /// Applies the stored prompt lifetime, then the stored toggle: at
    /// launch, and before every refresh.
    func reconcile() {
        applyStoredPromptLifetime()
        run(.toggle(readStored()))
    }

    /// The menu or the Settings window opened: the stored toggle again (it
    /// may have been written outside NapCat), then — while on — a fresh
    /// policy reading and a retry of a socket that could not be opened. A
    /// kept owner's off stays off, whatever the store reads (#213).
    func refresh() {
        reconcile()
        run(.refresh)
    }

    /// The user flipped the toggle (the menu, Settings, or Unpair's kill
    /// switch). Off is the kill switch, run in process at once and never
    /// read back (#205), and kept (#213): until the owner's next switch-on
    /// in NapCat, no read of the store turns the feature on. The off is
    /// still written, for the next launch. On is written, then read back,
    /// so a stored value that disagrees keeps it off (and releases no kept
    /// off); a vetoed on is written back off, so what is stored matches
    /// what the switch shows. With a remote stop in force, on writes
    /// nothing and stays off: it asks for the re-arm (`rearm`), which turns
    /// it on only once the stop record is confirmed gone.
    func setEnabled(_ enabled: Bool) {
        guard enabled else {
            run(.ownerOff)
            writeStored(false)
            return
        }
        askers.insert(.approvals)
        guard !stopGate.isStopped else { return run(.ownerOn(readStored())) }
        writeStored(true)
        let readBack = readStored()
        run(.ownerOn(readBack))
        if !readBack { writeStored(false) }
    }

    /// NapCat is quitting: a hard stop — the kill switch, final.
    func shutdown() {
        run(.shutdown)
    }

    /// Stop remote control: the stop gate's act, on the main actor, after
    /// both switches' off and the flag were written and the fact set: the
    /// kill switch, and the toggle kept off; then the Replies switch's.
    func remoteStopFound() {
        run(.remoteStop)
        replies?.remoteStopArrived()
    }

    // MARK: - The Replies switch and the stop

    /// F4 replies: the wiring's one call, by the Replies controller's
    /// factory.
    func join(_ replies: RepliesController) {
        self.replies = replies
    }

    /// The app's one stopped fact, as the Replies switch reads it.
    var stopInForce: Bool { stopGate.isStopped }

    /// The one stopped fact's read and the handler a found stop runs, as the
    /// reply offers' own round reaches them: each from any queue.
    var stopForOffers: (isStopped: @Sendable () -> Bool, isThere: @Sendable () -> Void) {
        ({ [stopGate] in stopGate.isStopped }, { [stopGate] in stopGate.stopFound() })
    }

    /// The owner's Replies switch-on at the Mac with a stop in force: the
    /// one re-arm, asked for as this toggle's own switch-on asks for it, or
    /// joined while one is out. Raised with `false`, so it never turns
    /// remote approvals on.
    func rearmForReplies() {
        guard stopGate.isStopped else { return }
        askers.insert(.replies)
        run(.ownerOn(false))
    }

    /// The owner's Replies switch-off while a re-arm is out drops it, as
    /// this toggle's own off does: it turns nothing on.
    func dropRearm() {
        guard state.rearming else { return }
        run(.ownerOff)
    }

    /// #303: the owner picked a prompt lifetime (Settings › Claude). It is
    /// written as handed, then the store is applied, so the lifetime in
    /// force is what the store reads as (anything off the list: 30
    /// minutes). Prompts that open after it take it; a prompt already open
    /// keeps its own end. Nothing is withdrawn, rebuilt or started.
    func setPromptLifetime(_ seconds: Int) {
        writePromptLifetime(seconds)
        applyStoredPromptLifetime()
    }

    /// The ONE write of the lifetime in force: the store, through its one
    /// reader.
    private func applyStoredPromptLifetime() {
        promptLifetime.adoptSeconds(readPromptLifetime())
    }

    /// The latch's one write (#213): from the new state, before any of its
    /// effects is performed (a nested run, for an outcome an effect reports,
    /// writes again from its own new state). Stop remote control: a stop
    /// the gate holds and this toggle has not run yet is run first, so no
    /// event is judged as if it were not in force.
    private func run(_ event: RemoteApprovalsEvent) {
        let before = state
        var effects: [RemoteApprovalsEffect] = stopGate.isStopped && !state.stopped ? state.apply(.remoteStop) : []
        effects += state.apply(event)
        if !state.rearming { askers = [] }
        latch.setLatched(state.phase == .listening)
        for effect in effects {
            perform(effect)
        }
        if state != before { changeHandler?() }
    }

    private func perform(_ effect: RemoteApprovalsEffect) {
        switch effect {
        case .startListening:
            listen()
        case .stopListening:
            host?.stop()
            audit(.stopped)
        case .probe:
            run(.probed(probe()))
        case .rearm:
            rearm()
        }
    }

    /// THE re-arm (pinned whole), the `.rearm` effect alone, from the
    /// owner's switch-on at the Mac (this toggle's or the Replies switch's)
    /// with a stop in force, once while one is out: 1 the stop record's one deletion; 2 on only if the stop's own
    /// result read deleted or already gone; 3 a stop-only read, begun from
    /// that result; 4 on only on absent; 5–6 the flag cleared and read back,
    /// then the fact, at the gate's one clearing site, only if no stop was
    /// found since the re-arm began; 7 each switch that asked, and no other:
    /// this toggle's on written and read back, and the toggle turned on as
    /// the owner's on would; then the Replies switch the same way. Every step
    /// carries the re-arm's own number and the toggle's state: one that
    /// returns under another number, or after the owner's off, Unpair's
    /// kill switch, a stop found or the quit, turns nothing on and clears
    /// nothing. Any other outcome keeps the toggle off, the flag and the
    /// fact, with one closed code and the failed line. No timer, no retry.
    private func rearm() {
        rearms += 1
        let number = rearms
        let generation = stopGate.currentGeneration
        guard stopGate.isStopped else { return rearmEnded(.rearmNotCleared) }
        deleteStop { gone in Task { @MainActor [weak self] in self?.rearmDeleted(gone, number: number, generation: generation) } }
    }

    private func rearmDeleted(_ gone: Bool, number: Int, generation: Int) {
        guard number == rearms, state.rearming else { return }
        guard gone else { return rearmEnded(.rearmNotDeleted) }
        readStop { presence in Task { @MainActor [weak self] in self?.rearmRead(presence, number: number, generation: generation) } }
    }

    private func rearmRead(_ presence: StopPresence, number: Int, generation: Int) {
        guard number == rearms, state.rearming else { return }
        guard presence == .absent else { return rearmEnded(presence == .stopped ? .rearmStillThere : .rearmUnreached) }
        guard stopGate.clear(ifGeneration: generation) else { return rearmEnded(.rearmNotCleared) }
        stopGate.log(.rearmed)
        let asked = askers
        if asked.contains(.approvals) { writeStored(true) }
        let readBack = asked.contains(.approvals) && readStored()
        run(.rearmed(readBack))
        if !readBack || state.stopped { writeStored(false) }
        replies?.stopCleared(asked: asked.contains(.replies))
    }

    /// A re-arm that did not confirm the stop gone: one closed code, and
    /// the toggle stays off, the stop in force.
    private func rearmEnded(_ code: RemoteStopAudit) {
        stopGate.log(code)
        run(.rearmFailed)
    }

    /// The ONE place the seam host is built and started — only for a
    /// switched-on toggle.
    private func listen() {
        guard state.enabled else { return }
        let host = self.host ?? makeHost(socketPath)
        self.host = host
        let started = host.start()
        audit(started ? .listening : .listenFailed)
        run(.listened(started))
    }
}

/// #303: the prompt lifetime in force, in seconds — one value, written on
/// the main actor by the toggle's apply step alone and read from any queue:
/// the seam's queue reads it once as each prompt opens, and never reads
/// the store. A read takes the lock for one load and waits on no queue.
final class PromptLifetimeInForce: Sendable {
    private let seconds: OSAllocatedUnfairLock<Int>

    /// `initial`: the value in force until the first write.
    init(_ initial: Int) {
        seconds = OSAllocatedUnfairLock(initialState: initial)
    }

    /// The lifetime in force, from any queue.
    var currentSeconds: Int { seconds.withLock { $0 } }

    /// The one write, on the main actor.
    @MainActor func adoptSeconds(_ value: Int) {
        seconds.withLock { $0 = value }
    }
}
