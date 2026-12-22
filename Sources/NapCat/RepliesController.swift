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
// switch alone, once the pairing read paired. Off — the default — nothing
// exists: no socket, no link, no timer, no armed file. The host is built at
// most once a run and kept, stopped, after an off, so its hourly count
// outlives an off and an on.
//
// ONE OFF FUNNEL (`end`, pinned whole): every way Replies end hands the host
// its cause and waits for the host's own stop, then removes the armed file.
// No reading of the pairing comes before either.
//
// THE HOST'S OWN OFF: when a session reports a reply it could not confirm,
// reports one as a command, or sends no word, the host has stopped before it
// tells. Its sink (`haltSink`, pinned whole) removes the armed file and
// hands the value over without waiting; the main actor's step then writes
// the stored switch off, reads it back and leaves the line for the owner.
// Only the owner's switch-on here turns Replies on again.
//
// The main actor waits on the link queue through the host's `start` and
// `kill` alone; the link queue never waits on the main actor. The pairing is
// read off the main actor, since the keychain can be slow to answer.
//
// UNPRIVILEGED — no sudo, no subprocess, no CloudKit. Nothing here makes an
// offer, reads an answer or signs a status.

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

    var code: String {
        switch self {
        case .listening: "replies.listening"
        case .listenFailed: "replies.listenFailed"
        case .ended(let cause): "replies.ended.\(cause.rawValue)"
        case .armedFileNotMade: "replies.armed.notMade"
        case .armedFileNotRemoved: "replies.armed.notRemoved"
        case .offNotReadBack: "replies.off.notReadBack"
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
    /// Builds the host around the sink its own off is told to (`liveHost` in
    /// the app; tests inject their own socket and slot).
    typealias HostFactory = (_ halted: @escaping @Sendable (ReplyLinkHost.Halt) -> Void) -> ReplyLinkHost

    private let armedFile: String
    /// Whether this build reaches iCloud: a fact of the build, read once.
    private let reachable: Bool
    private let readSwitch: () -> StoredReplies
    private let writeSwitch: (Bool) -> Void
    /// Reads whether an iPhone is paired, off the main actor, and answers
    /// from there.
    private let readSlot: (@escaping @Sendable (Bool) -> Void) -> Void
    /// The app's one stopped fact.
    private let stopInForce: () -> Bool
    /// The one road to the owner's re-arm, and its dropping.
    private let askRearm: () -> Void
    private let dropRearm: () -> Void
    private let makeHost: HostFactory
    private let audit: (RepliesAudit) -> Void

    private(set) var state = RepliesState()
    /// Built on the first start, never before, and at most once.
    private var host: ReplyLinkHost?
    /// Each reading's own number: one that returns under another, or after
    /// Replies ended, is dropped.
    private var readings = 0
    private var changeHandler: (() -> Void)?

    /// Construction removes an armed file a past run left, whatever the
    /// switch reads, so none is there before a host can start.
    init(armedFile: String, reachable: Bool, readSwitch: @escaping () -> StoredReplies,
         writeSwitch: @escaping (Bool) -> Void,
         readSlot: @escaping (@escaping @Sendable (Bool) -> Void) -> Void,
         stopInForce: @escaping () -> Bool, askRearm: @escaping () -> Void, dropRearm: @escaping () -> Void,
         makeHost: @escaping HostFactory, audit: @escaping (RepliesAudit) -> Void = RepliesLog.record) {
        self.armedFile = armedFile
        self.reachable = reachable
        self.readSwitch = readSwitch
        self.writeSwitch = writeSwitch
        self.readSlot = readSlot
        self.stopInForce = stopInForce
        self.askRearm = askRearm
        self.dropRearm = dropRearm
        self.makeHost = makeHost
        self.audit = audit
        RepliesArmedFile.remove(at: armedFile)
    }

    /// The single construction site, pinned whole: nil whenever the approvals
    /// toggle is absent, and nil without a home directory to put the socket
    /// in. The one stopped fact and the one re-arm are the approvals
    /// toggle's, reached through it alone; with it gone, a stop reads in
    /// force. `keys` is the app's one paired-key slot. The switch is read
    /// from the app's own domain and the search list (`stored`), and written
    /// here and by the stop's own write alone.
    static func makeIfEnabled(remoteApprovals: RemoteApprovalsController?, keys: PairedKeyStore,
                              defaults: UserDefaults) -> RepliesController? {
        guard let remoteApprovals, let home = SeamPaths.homeDirectory() else { return nil }
        let domain = Bundle.main.bundleIdentifier ?? ""
        let socketPath = home + "/" + SeamPaths.directoryRelativePath + "/" + ReplyLinkPaths.socketName
        let controller = RepliesController(
            armedFile: RepliesArmedFile.path(home: home),
            reachable: remoteApprovals.recordPath,
            readSwitch: { Self.stored(defaults, domain: domain) },
            writeSwitch: { defaults.set($0, forKey: DefaultsKey.remoteApprovalsRepliesEnabled) },
            readSlot: Self.slotReader(keys),
            stopInForce: { [weak remoteApprovals] in remoteApprovals?.stopInForce ?? true },
            askRearm: { [weak remoteApprovals] in remoteApprovals?.rearmForReplies() },
            dropRearm: { [weak remoteApprovals] in remoteApprovals?.dropRearm() },
            makeHost: { Self.liveHost(socketPath: socketPath, keys: keys, halted: $0) })
        remoteApprovals.join(controller)
        return controller
    }

    /// The host's ONE construction (lint-locked): the app's one slot for the
    /// verifier, the table's own cap as the lifetime, which reads nothing,
    /// and the sink its own off is told to.
    nonisolated static func liveHost(socketPath: String, keys: PairedKeyStore,
                                     halted: @escaping @Sendable (ReplyLinkHost.Halt) -> Void) -> ReplyLinkHost {
        ReplyLinkHost(socketPath: socketPath, keys: keys, lifetime: { ReplySlotTable.lifetimeCapSeconds }, halted: halted)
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

    // MARK: - What Settings and the panel render

    var phase: RepliesPhase { state.phase }
    /// What the host's own off left for the owner to read.
    var note: RepliesNote? { state.note }

    /// Called (on the main actor) after every change they render.
    func setChangeHandler(_ handler: (() -> Void)?) {
        changeHandler = handler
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
        case .storeOff:
            storeOff()
        case .readSlot:
            readPairing()
        case .start:
            listen()
        case .makeArmedFile:
            if !RepliesArmedFile.make(at: armedFile) { audit(.armedFileNotMade) }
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
        let host = self.host ?? makeHost(Self.haltSink(armedFile: armedFile, controller: self))
        self.host = host
        let started = host.start()
        audit(started ? .listening : .listenFailed)
        run(.started(started))
    }
}
