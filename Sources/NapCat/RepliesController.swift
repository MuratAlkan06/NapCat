import Foundation
import NapCatSeam
import NapCatWire
import os

// F4 replies: the Mac's Replies switch, a THIN SHELL around the pure
// `RepliesState`: it reads and writes the stored switch, performs the
// effects the state machine returns, and owns the reply link's host and the
// armed file. Design: design/remote-approvals.md, "The Replies switch".
//
// BEHIND THE SWITCH ONLY (lint-locked, RepliesStructureTests): the host is
// built in exactly one place, `liveHost`, and started only by `listen()`,
// the state machine's `.start` effect, which it returns for a switched-on
// switch alone, once the pairing read paired. Off — the default — no host is
// started: no socket, no link, no armed file and no offer. The deletion of
// the reply records NapCat remembers runs whatever the switch says. The host
// is built at most once a run and kept, stopped, after an off, so its hourly
// count outlives an off and an on.
//
// ONE OFF FUNNEL (`end`, pinned whole): every way Replies end hands the host
// its cause and waits for the host's own stop, then removes the armed file.
// No reading of the pairing comes before either.
//
// THE HOST'S OWN OFF: when a session reports a reply it could not confirm,
// reports one as a command, or sends no word, the host has stopped before it
// tells. Its sink (`haltSink`, pinned whole) removes the armed file and
// hands the value over without waiting; the main actor's step then writes
// the line's code and the stored switch off, reads each back and leaves the
// line for the owner. Only the owner's switch-on here turns Replies on again.
//
// THE LINE OUTLIVES THE RUN: its code is one of three (`RepliesNote`), kept in
// the app's own preferences and read once a run, as the controller is built.
// A run that finds one starts off and kept off, with that line, and writes
// neither the switch nor the code. The owner's switch-on here, once the store
// confirms it, removes the code.
//
// WHAT BECOMES OF AN OFFER reaches the policy as one closed value
// (`offeredSink`, pinned whole), handed over without waiting. It has no
// effect there: it shows one line, or takes it away.
//
// The main actor waits on the link queue through the host's `start` and
// `kill` alone; the link queue never waits on the main actor. The pairing is
// read off the main actor, since the keychain can be slow to answer.
//
// UNPRIVILEGED — no sudo, no subprocess. This file builds the sources that
// offer, sign and delete, and hands each what it needs; it makes no offer and
// signs nothing itself.

/// The controller's log lines: a closed vocabulary. What the host turned
/// Replies off for is the host's own line, once.
enum RepliesAudit: Equatable, Sendable {
    case listening
    case listenFailed
    case ended(ReplyKillCause)
    case armedFileNotMade
    case armedFileNotRemoved
    /// The stored switch did not read back as off: this run stays off all
    /// the same.
    case offNotReadBack
    /// The line's code did not read back as written: the line shows in this
    /// run and Replies stay off all the same.
    case noteNotReadBack
    /// The line's code did not read back as gone: the owner's switch-on
    /// stands for this run.
    case noteNotCleared
    /// What is stored under the line's key names no line: none is shown, and
    /// the value is left where it is.
    case noteUnknown
    /// A slot's reply records are confirmed deleted for the last time, and
    /// how many slots are still kept: that number alone.
    case recordsDeleted(stillKept: Int)
    /// What became of a report or its offer, of a slot's status and of a
    /// round's replies: each that part's own closed code.
    case offer(ReplyOfferLine)
    case offerStatus(ReplyStatusLine)
    case offerRound(ReplyRoundLine)
    /// The build's own iCloud database is not there: no offer is made.
    case noOffers

    var code: String {
        switch self {
        case .listening: "replies.listening"
        case .listenFailed: "replies.listenFailed"
        case .ended(let cause): "replies.ended.\(cause.rawValue)"
        case .armedFileNotMade: "replies.armed.notMade"
        case .armedFileNotRemoved: "replies.armed.notRemoved"
        case .offNotReadBack: "replies.off.notReadBack"
        case .noteNotReadBack: "replies.note.notReadBack"
        case .noteNotCleared: "replies.note.notCleared"
        case .noteUnknown: "replies.note.unknown"
        case .recordsDeleted(let stillKept): "replies.records.deleted.stillKept.\(stillKept)"
        case .offer(let line): line.code
        case .offerStatus(let line): line.code
        case .offerRound(let line): line.code
        case .noOffers: "replies.offers.none"
        }
    }
}

enum RepliesLog {
    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "replies")

    static func record(_ line: RepliesAudit) {
        logger.notice("\(line.code, privacy: .public)")
    }
}

/// The armed file: an empty file, there exactly while Replies are on, that
/// tells a session's side whether to try the reply link. It is never
/// authority: the host's socket is the door, and NapCat never reads the
/// file.
enum RepliesArmedFile {
    static let name = "napcat-reply-armed"

    /// Its path, in the approvals folder.
    static func path(home: String) -> String {
        home + "/" + SeamPaths.directoryRelativePath + "/" + name
    }

    /// Made empty and owner-only, by exclusive create, following no link; a
    /// name already there is removed first. False when it could not be made.
    static func make(at path: String) -> Bool {
        unlink(path)
        let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return false }
        return close(descriptor) == 0
    }

    /// The one removal, from any queue: true when nothing is there any more.
    /// A removal that fails is one closed code.
    @discardableResult
    static func remove(at path: String) -> Bool {
        if unlink(path) == 0 || errno == ENOENT { return true }
        RepliesLog.record(.armedFileNotRemoved)
        return false
    }
}

@MainActor
final class RepliesController {
    /// Builds the host around the one closure that tells the policy of a
    /// reading, the one that tells it what became of an offer, and the sink
    /// its own off is told to (`liveHost` in the app; tests inject their own
    /// socket and slot).
    typealias HostFactory = (_ unpaired: @escaping @Sendable () -> Void, _ offered: @escaping @Sendable (RepliesOfferReport) -> Void, _ halted: @escaping @Sendable (ReplyLinkHost.Halt) -> Void) -> ReplyLinkHost

    private let armedFile: String
    /// Whether this build reaches iCloud: a fact of the build, read once.
    private let reachable: Bool
    private let readSwitch: () -> StoredReplies
    private let writeSwitch: (Bool) -> Void
    /// The kept line: read from the app's own domain alone, written as its
    /// code, and removed.
    private let readNote: () -> StoredRepliesNote
    private let writeNote: (RepliesNote) -> Void
    private let clearNote: () -> Void
    /// Reads whether an iPhone is paired, off the main actor, and answers
    /// from there.
    private let readSlot: (@escaping @Sendable (Bool) -> Void) -> Void
    /// The app's one stopped fact.
    private let stopInForce: () -> Bool
    /// The one road to the owner's re-arm, and its dropping.
    private let askRearm: () -> Void
    private let dropRearm: () -> Void
    private let makeHost: HostFactory
    /// Hands the sweep of the remembered reply records to their queue.
    private let sweepRecords: () -> Void
    private let audit: (RepliesAudit) -> Void

    private(set) var state = RepliesState()
    /// Built on the first start, never before, and at most once.
    private var host: ReplyLinkHost?
    /// Each reading's own number: one that returns under another, or after
    /// Replies ended, is dropped.
    private var readings = 0
    private var changeHandler: (() -> Void)?

    /// Construction removes an armed file a past run left, whatever the
    /// switch reads, so none is there before a host can start. Then the line
    /// a past run kept is read, once a run and before the stored switch is
    /// first applied; a value that names no line is one closed code.
    init(armedFile: String, reachable: Bool, readSwitch: @escaping () -> StoredReplies,
         writeSwitch: @escaping (Bool) -> Void, readNote: @escaping () -> StoredRepliesNote,
         writeNote: @escaping (RepliesNote) -> Void, clearNote: @escaping () -> Void,
         readSlot: @escaping (@escaping @Sendable (Bool) -> Void) -> Void,
         stopInForce: @escaping () -> Bool, askRearm: @escaping () -> Void, dropRearm: @escaping () -> Void,
         sweepRecords: @escaping () -> Void,
         makeHost: @escaping HostFactory, audit: @escaping (RepliesAudit) -> Void = RepliesLog.record) {
        self.armedFile = armedFile
        self.reachable = reachable
        self.readSwitch = readSwitch
        self.writeSwitch = writeSwitch
        self.readNote = readNote
        self.writeNote = writeNote
        self.clearNote = clearNote
        self.readSlot = readSlot
        self.stopInForce = stopInForce
        self.askRearm = askRearm
        self.dropRearm = dropRearm
        self.sweepRecords = sweepRecords
        self.makeHost = makeHost
        self.audit = audit
        RepliesArmedFile.remove(at: armedFile)
        let kept = readNote()
        if let note = kept.note { run(.noteKept(note)) } else if !kept.isGone { audit(.noteUnknown) }
    }

    /// The single construction site, pinned whole: nil whenever the approvals
    /// toggle is absent, and nil without a home directory to put the socket
    /// in. The one stopped fact and the one re-arm are the approvals
    /// toggle's, reached through it alone; with it gone, a stop reads in
    /// force. `keys` is the app's one paired-key slot. The switch is read
    /// from the app's own domain and the search list (`stored`), and written
    /// here and by the stop's own write alone. The kept line is read from the
    /// app's own domain alone (`storedNote`), and written and removed here
    /// alone. The remembered reply record names are read here from the app's
    /// own domain alone and handed to their one store, built here whatever
    /// the switch says over the reply records' database, asked for here once.
    /// Nothing that offers or signs is built here.
    static func makeIfEnabled(remoteApprovals: RemoteApprovalsController?, keys: PairedKeyStore,
                              defaults: UserDefaults) -> RepliesController? {
        guard let remoteApprovals, let home = SeamPaths.homeDirectory() else { return nil }
        let domain = Bundle.main.bundleIdentifier ?? ""
        let socketPath = home + "/" + SeamPaths.directoryRelativePath + "/" + ReplyLinkPaths.socketName
        let queue = DispatchQueue(label: "com.muratalkan.napcat.replies.offers")
        let database = CloudKitMessageSender.makeLiveReplyDatabase()
        let names = database.map {
            ReplyRecordNames(stored: Self.storedRecordNames(defaults, domain: domain), database: $0, queue: queue, clock: ReplyClock.now,
                             keep: { @Sendable in UserDefaults.standard.set($0, forKey: DefaultsKey.remoteApprovalsRememberedReplies) },
                             stillKept: { RepliesLog.record(.recordsDeleted(stillKept: $0)) })
        }
        let stop = remoteApprovals.stopForOffers
        let controller = RepliesController(
            armedFile: RepliesArmedFile.path(home: home),
            reachable: remoteApprovals.recordPath,
            readSwitch: { Self.stored(defaults, domain: domain) },
            writeSwitch: { defaults.set($0, forKey: DefaultsKey.remoteApprovalsRepliesEnabled) },
            readNote: { Self.storedNote(defaults, domain: domain) },
            writeNote: { defaults.set($0.rawValue, forKey: DefaultsKey.remoteApprovalsRepliesOffNote) },
            clearNote: { defaults.removeObject(forKey: DefaultsKey.remoteApprovalsRepliesOffNote) },
            readSlot: Self.slotReader(keys),
            stopInForce: { [weak remoteApprovals] in remoteApprovals?.stopInForce ?? true },
            askRearm: { [weak remoteApprovals] in remoteApprovals?.rearmForReplies() },
            dropRearm: { [weak remoteApprovals] in remoteApprovals?.dropRearm() },
            sweepRecords: { queue.async { names?.sweep() } },
            makeHost: { Self.liveHost(socketPath: socketPath, keys: keys, database: database, names: names, queue: queue, stop: stop, unpaired: $0, offered: $1, halted: $2) })
        remoteApprovals.join(controller)
        return controller
    }

    /// The host's ONE construction (lint-locked): the app's one slot for the
    /// verifier, the table's own cap as the lifetime, which reads nothing,
    /// the sink its own off is told to, and the offers' three sinks, each one
    /// hand-over that never waits. Built with it, at the first start and not
    /// before, each on one line: the writer, the signer, the status desk, the
    /// reply rounds and the offer flow (lint-locked). The flow's code is
    /// logged, then told to `offered` where it counts (`offerReport`); a
    /// refused signature is told as no pairing (`saysUnpaired`) or, when it
    /// is not, to `offered` where it counts (`refusalReport`).
    nonisolated static func liveHost(socketPath: String, keys: PairedKeyStore, database: (any ReplyRecordDatabase)?, names: ReplyRecordNames?,
                                     queue: DispatchQueue, stop: (isStopped: @Sendable () -> Bool, isThere: @Sendable () -> Void),
                                     unpaired: @escaping @Sendable () -> Void, offered: @escaping @Sendable (RepliesOfferReport) -> Void,
                                     halted: @escaping @Sendable (ReplyLinkHost.Halt) -> Void) -> ReplyLinkHost {
        let doors = ReplyOfferDoors()
        let flow: ReplyOfferFlow?
        if let database, let names {
            let refused: @Sendable (MacSignerRefusal) -> Void = {
                if Self.saysUnpaired($0) { unpaired() } else if let report = Self.refusalReport($0) { offered(report) }
            }
            let writer = ReplyRecordWriter(database: database)
            let signer = MacSigner(keys: keys, enclave: MacEnclaveSigner())
            let desk = ReplyStatusDesk(signer: signer, writer: writer, queue: queue, clock: ReplyClock.now,
                                       noStatusCount: { doors.noStatusCount }, refused: refused, audit: { RepliesLog.record(.offerStatus($1)) })
            let rounds = ReplyRounds(doors: doors, names: names, queue: queue, clock: ReplyClock.now, isStopped: stop.isStopped, audit: { RepliesLog.record(.offerRound($0)) })
            flow = ReplyOfferFlow(doors: doors, database: database, names: names, signer: signer, writer: writer, desk: desk, rounds: rounds, queue: queue,
                                  clock: ReplyClock.now, isStopped: stop.isStopped, stopIsThere: stop.isThere, refused: refused,
                                  audit: {
                                      RepliesLog.record(.offer($0))
                                      if let report = Self.offerReport($0) { offered(report) }
                                  })
        } else {
            flow = nil
            RepliesLog.record(.noOffers)
        }
        let host = ReplyLinkHost(socketPath: socketPath, keys: keys, lifetime: { ReplySlotTable.lifetimeCapSeconds }, idle: idleSink(flow, on: queue), tail: tailSink(flow, on: queue), status: statusSink(flow, on: queue), halted: halted)
        doors.host = host
        return host
    }

    /// The host's three sinks into the offer flow (each pinned whole): one
    /// hand-over to the flow's queue, which the link queue never waits for.
    /// With no flow each does nothing. They keep the flow to the end of the
    /// run, so a start after an off uses the same one. The idle sink reads
    /// the flow's clock once, right before its hand-over, and hands that
    /// reading over with the report.
    nonisolated static func idleSink(_ flow: ReplyOfferFlow?, on queue: DispatchQueue) -> (ReplyLinkID, Int) -> Void {
        { link, episode in
            guard let flow else { return }
            let reading: ReplyClockReading = flow.clock()
            queue.async { flow.reported(link, episode, at: reading) }
        }
    }

    nonisolated static func tailSink(_ flow: ReplyOfferFlow?, on queue: DispatchQueue) -> (ReplyLinkID, Int, ReplyNoTail?, String, [UInt8]) -> Void {
        { link, episode, why, label, tail in queue.async { flow?.tailed(link, episode, why, label: label, tail: tail) } }
    }

    nonisolated static func statusSink(_ flow: ReplyOfferFlow?, on queue: DispatchQueue) -> (ReplySlotID, ReplyStatusCode, [UInt8]) -> Void {
        { slot, code, reply in queue.async { flow?.ended(slot, code, reply: reply) } }
    }

    /// The host's trip sink (pinned whole), run on the link queue in the
    /// turn that stopped the host: the armed file goes, then the value is
    /// handed to the main actor without waiting.
    nonisolated static func haltSink(armedFile: String, controller: RepliesController) -> @Sendable (ReplyLinkHost.Halt) -> Void {
        { [weak controller] halt in
            RepliesArmedFile.remove(at: armedFile)
            Task { @MainActor in controller?.hostEnded(halt) }
        }
    }

    /// The one closure that tells the policy the pairing no longer reads
    /// paired (pinned whole): from any queue, without waiting. It takes
    /// nothing, and what the policy hears is a reading of `false` alone.
    nonisolated static func unpairedSink(controller: RepliesController) -> @Sendable () -> Void {
        { [weak controller] in Task { @MainActor in controller?.run(.slotRead(false)) } }
    }

    /// The one closure that tells the policy what became of an offer (pinned
    /// whole): from any queue, without waiting. What the policy hears is the
    /// closed value alone, which says nothing of the pairing.
    nonisolated static func offeredSink(controller: RepliesController) -> @Sendable (RepliesOfferReport) -> Void {
        { [weak controller] report in Task { @MainActor in controller?.run(.offered(report)) } }
    }

    /// What the offer flow's code tells the policy (pinned whole): one arm
    /// for each code, no `default`. nil tells it nothing.
    nonisolated static func offerReport(_ line: ReplyOfferLine) -> RepliesOfferReport? {
        switch line {
        case .published: .published
        case .replaced: nil
        case .overtaken: nil
        case .stopInForce: nil
        case .stopThere: nil
        case .stopUnread: .unanswered
        case .noTail: nil
        case .notAsked: nil
        case .nothingShown: nil
        case .notMinted: nil
        case .endedFirst: nil
        case .notSigned: nil
        case .notConfirmed: .unanswered
        case .notSaved: .notSaved
        case .nameTaken: nil
        case .timeOver: nil
        case .slept: nil
        case .lookUnread: nil
        }
    }

    /// Whether a refused signature is told to the policy as a reading of the
    /// slot is (pinned whole): one arm for each refusal, no `default`.
    /// Nothing whose signature was refused is written.
    nonisolated static func saysUnpaired(_ refusal: MacSignerRefusal) -> Bool {
        switch refusal {
        case .noPairing: true
        case .unpairOutstanding: true
        case .notLive: true
        case .unreadable: false
        case .messageRefused: false
        case .restoreRefused: false
        case .keyMismatch: false
        case .signatureRefused: false
        }
    }

    /// What a refused signature tells the policy of the offers (pinned
    /// whole): one arm for each refusal, no `default`. The three that say this
    /// Mac's key did not sign; none of them is told as no pairing. nil tells
    /// it nothing.
    nonisolated static func refusalReport(_ refusal: MacSignerRefusal) -> RepliesOfferReport? {
        switch refusal {
        case .noPairing: nil
        case .unpairOutstanding: nil
        case .notLive: nil
        case .unreadable: nil
        case .messageRefused: nil
        case .restoreRefused: .notSigned
        case .keyMismatch: .notSigned
        case .signatureRefused: .notSigned
        }
    }

    /// The reading of the pairing, off the main actor: `.paired` alone
    /// counts. A slot that cannot be read, or one an outstanding Unpair
    /// holds, reads as no pairing.
    nonisolated static func slotReader(_ keys: PairedKeyStore) -> (@escaping @Sendable (Bool) -> Void) -> Void {
        { answer in
            DispatchQueue.global(qos: .userInitiated).async {
                if case .paired = keys.read() { answer(true) } else { answer(false) }
            }
        }
    }

    /// The stored switch as NapCat reads it: what the app's OWN persistent
    /// domain (`domain`: its name) holds, and what the defaults search list
    /// reads (`StoredReplies`).
    nonisolated static func stored(_ defaults: UserDefaults, domain: String) -> StoredReplies {
        StoredReplies(own: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsRepliesEnabled],
                      searched: defaults.object(forKey: DefaultsKey.remoteApprovalsRepliesEnabled))
    }

    /// The kept line as NapCat reads it: what the app's OWN persistent domain
    /// (`domain`: its name) holds under its key, never the search list. The
    /// launch's reading and both read-backs go through it.
    nonisolated static func storedNote(_ defaults: UserDefaults, domain: String) -> StoredRepliesNote {
        StoredRepliesNote(own: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsRepliesOffNote])
    }

    /// The remembered reply record names as they are stored: what the app's
    /// OWN persistent domain (`domain`: its name) holds under their key,
    /// never the search list, as it is (`ReplyRecordNames.reading`).
    nonisolated static func storedRecordNames(_ defaults: UserDefaults, domain: String) -> Any? {
        defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsRememberedReplies]
    }

    // MARK: - What Settings and the panel render

    var phase: RepliesPhase { state.phase }
    /// What the host's own off left for the owner to read, in this run or in
    /// a past one.
    var note: RepliesNote? { state.note }
    /// Why offers do not get through while Replies are on; nil while none is
    /// known.
    var trouble: RepliesTrouble? { state.trouble }

    /// Called (on the main actor) after every change they render.
    func setChangeHandler(_ handler: (() -> Void)?) {
        changeHandler = handler
    }

    /// The launch pass, whatever the switch says (pinned whole): the app
    /// calls it once, before the stored switch is first read, and the reply
    /// records a past run remembered are deleted by their names. Nothing in
    /// a build that does not reach iCloud.
    func deleteRememberedRecords() {
        guard reachable else { return }
        sweepRecords()
    }

    // MARK: - Driving the switch

    /// Applies the stored switch, with a fresh reading of the pairing while
    /// it reads on: at launch, whenever the menu or Settings opens, and once
    /// after a pairing was committed. A kept off stays off.
    func reconcile() {
        run(.stored(readSwitch().readsOn))
    }

    /// The owner flipped the switch at this Mac. Off ends every open reply
    /// at once, then is written, and is kept until the next switch-on here.
    /// With a remote stop in force, on writes nothing and starts nothing: it
    /// asks for the re-arm.
    func setReplies(_ on: Bool) {
        guard on else { return run(.switchedOff) }
        guard !stopInForce() else { return run(.switchedOnUnderStop) }
        switchOn()
    }

    /// The owner's re-arm cleared a remote stop. Replies come on only if
    /// their own switch asked for it (`asked`); otherwise they stay off, as
    /// the stop wrote them.
    func stopCleared(asked: Bool) {
        guard asked, !stopInForce() else { return storeOff() }
        switchOn()
    }

    /// The owner's on: written, read back and applied with its read-back. An
    /// on that ends off is written back off, so what is stored matches what
    /// the switch shows.
    private func switchOn() {
        writeSwitch(true)
        run(.switchedOn(readSwitch().readsOn))
        if !state.enabled { storeOff() }
    }

    /// Unpair, or its Try Again: before the pairing's key is touched.
    func unpaired() {
        run(.unpaired)
    }

    /// A pairing is about to be committed, whatever the slot holds: every
    /// open reply ends first. The stored switch stays.
    func pairingReplaced() {
        run(.pairingReplaced)
    }

    /// The remote stop's act: the stored switch is off already.
    func remoteStopArrived() {
        run(.remoteStop)
    }

    /// NapCat is quitting: every open reply ends, no status is waited for,
    /// and the stored switch stays as it is.
    func shutdown() {
        run(.shutdown)
    }

    /// What the host's own off was told for.
    private func hostEnded(_ halt: ReplyLinkHost.Halt) {
        run(.halted(halt))
    }

    private func run(_ event: RepliesEvent) {
        let before = state
        for effect in state.apply(event, stopped: stopInForce(), reachable: reachable) {
            perform(effect)
        }
        if state != before { changeHandler?() }
    }

    private func perform(_ effect: RepliesEffect) {
        switch effect {
        case .end(let cause):
            readings += 1
            end(cause)
            audit(.ended(cause))
        case .storeNote(let note):
            writeNote(note)
            if readNote().note != note { audit(.noteNotReadBack) }
        case .clearNote:
            clearNote()
            if !readNote().isGone { audit(.noteNotCleared) }
        case .storeOff:
            storeOff()
        case .readSlot:
            readPairing()
        case .start:
            listen()
        case .makeArmedFile:
            if !RepliesArmedFile.make(at: armedFile) { audit(.armedFileNotMade); run(.armedFileNotMade) }
        case .askRearm:
            askRearm()
        case .dropRearm:
            dropRearm()
        }
    }

    /// THE off funnel (pinned whole): the host's stop with its cause, waited
    /// for, then the armed file's removal.
    private func end(_ cause: ReplyKillCause) {
        host?.kill(cause)
        RepliesArmedFile.remove(at: armedFile)
    }

    /// The stored off, read back from the app's own domain and the search
    /// list. One that does not read back is one closed code.
    private func storeOff() {
        writeSwitch(false)
        if !readSwitch().readsOff { audit(.offNotReadBack) }
    }

    private func readPairing() {
        readings += 1
        let number = readings
        readSlot { [weak self] paired in Task { @MainActor in self?.pairingRead(paired, number: number) } }
    }

    private func pairingRead(_ paired: Bool, number: Int) {
        guard number == readings else { return }
        run(.slotRead(paired))
    }

    /// The ONE place the host is built and started — only for a switched-on
    /// switch whose pairing read paired.
    private func listen() {
        guard state.enabled else { return }
        let host = self.host ?? makeHost(Self.unpairedSink(controller: self), Self.offeredSink(controller: self), Self.haltSink(armedFile: armedFile, controller: self))
        self.host = host
        let started = host.start()
        audit(started ? .listening : .listenFailed)
        run(.started(started))
    }
}
