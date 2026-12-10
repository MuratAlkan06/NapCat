import Foundation
import NapCatSeam
import NapCatWire
import os

// Remote approvals, slice S1: NapCat's end of the seam — the listener, which
// checks that each peer runs as this user (not yet which program it is), and
// the intake behind it. Design: design/remote-approvals.md.
//
// Built and started ONLY behind the Mac toggle (slice S2:
// RemoteApprovalsController, lint-locked) and stopped by its kill switch;
// with the toggle off NapCat has no socket, so a channel server finds
// nothing of NapCat's to connect to (another program of this user could
// listen at the path; this build's channel server, version 4, passes an
// answer back to Claude Code only for a listed command it marked itself,
// #326). The app's host is armed by the toggle's
// arming check alone (#316), read as each prompt opens; any false term
// keeps the prompt on this Mac (fail-dark). Its queue is the intake's: every
// frame, close and event runs there, CloudKit's answer for a save included
// (#299: it arrives through
// `withIntakeLater`, always after the save call has returned). #308: while
// a prompt it holds is forwarded, and never otherwise, a timer on that
// queue lets each prompt's window run out and asks for the forwarded
// prompts' decisions (`pollDecisions`); the door schedules it, and it stops
// with the last forwarded prompt, the kill switch and the host's release.
// #312: while it listens and a deletion is owed, and never otherwise, a
// second timer on that queue sends each deletion whose time has come
// (`withdrawDue`); the door and a start that listens schedule it, and it
// stops when none is owed, with the kill switch and with the host's release.

/// The audit trail's log category (`approvals`): one closed-vocabulary line
/// per event, never prompt text, a request ID, a session ID or the topic.
enum ApprovalAuditLog {
    private static let logger = Logger(subsystem: "com.muratalkan.napcat", category: "approvals")

    static func record(_ event: ApprovalAuditEvent) {
        logger.notice("\(event.code, privacy: .public)")
    }
}

/// The production sources the intake takes injected.
enum ApprovalSources {
    /// 128 bits from the system's cryptographically secure generator (the
    /// stdlib's, backed by the kernel's CSPRNG on Apple platforms), or nil
    /// for the one all-zero value.
    static func randomPromptID() -> PromptID? {
        var generator = SystemRandomNumberGenerator()
        return PromptID(high: generator.next(), low: generator.next())
    }

    /// Monotonic seconds that keep counting through sleep (the prompt's TTL
    /// is wall time on the phone).
    static func monotonicSeconds() -> Int {
        Int(clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1_000_000_000)
    }
}

final class ApprovalSeamHost: @unchecked Sendable {
    /// What one host holds at most, and for how long a server may sit idle.
    struct Limits: Sendable {
        /// Servers connected at once; one more is closed unread.
        var maxConnections = 64
        /// A server that sends nothing for this long while none of its
        /// prompts waits on the phone is disconnected (it reconnects with its
        /// next prompt); while one waits, the TTL is checked instead.
        var idleSeconds: Double = 60
        /// Part of a frame left unfinished this long closes the connection.
        var stallSeconds: Double = SeamSocket.stallTimeoutSeconds
        /// #308: how often, while a prompt is forwarded, its window is
        /// checked and its decision asked for. A starting value.
        var decisionPollSeconds: Double = 3
        /// #312: how often, while it listens and a deletion is owed, the
        /// deletions whose time has come are sent.
        var withdrawalSeconds: Double = 10

        static let standard = Limits()
    }

    let queue = DispatchQueue(label: "com.muratalkan.napcat.approvals.seam")
    private let listener: SeamListener
    private let audit: (ApprovalAuditEvent) -> Void
    private let limits: Limits
    /// #308: asks for the forwarded prompts' decisions; run by the poll's
    /// fire alone, on the seam's queue.
    private let pollDecisions: () -> Void
    /// #312: whether a deletion is owed, and the step that sends the ones
    /// whose time has come; run on the seam's queue, by the deletion timer
    /// (and the first by the door's epilogue and a start that listens)
    /// alone.
    private let withdrawalsOwed: () -> Bool
    private let withdrawDue: () -> Void
    private var connections: [ApprovalIntake.ConnectionKey: SeamConnection] = [:]
    /// One one-shot timer per connection, re-armed by every frame: there is
    /// nothing scheduled while nobody is connected.
    private var idleTimers: [ApprovalIntake.ConnectionKey: DispatchSourceTimer] = [:]
    /// #308: the one repeating timer that runs while a held prompt is
    /// forwarded, and nil otherwise.
    private var decisionPoll: DispatchSourceTimer?
    /// #312: the one repeating timer that runs while the host listens and a
    /// deletion is owed, and nil otherwise.
    private var withdrawalTimer: DispatchSourceTimer?
    private var nextKey = 0
    private var intake: ApprovalIntake?

    /// `peerReader` is injectable so tests can present a foreign peer.
    /// `pollDecisions` (#308): what the poll runs while a prompt is
    /// forwarded; it is never handed to the intake. `withdrawalsOwed` and
    /// `withdrawDue` (#312): what the deletion timer reads and runs; never
    /// handed to the intake either.
    init(socketPath: String, armed: @escaping () -> Bool, secrets: @escaping () -> [String]?,
         records: ApprovalRecordSink, audit: @escaping (ApprovalAuditEvent) -> Void = ApprovalAuditLog.record,
         newPromptID: @escaping () -> PromptID? = ApprovalSources.randomPromptID,
         now: @escaping () -> Int = ApprovalSources.monotonicSeconds,
         promptLifetime: @escaping () -> Int = { ApprovalWire.promptTimeToLiveSeconds },
         pollDecisions: @escaping () -> Void = {},
         withdrawalsOwed: @escaping () -> Bool = { false },
         withdrawDue: @escaping () -> Void = {},
         peerReader: @escaping (Int32) -> SeamPeer? = SeamSocket.peer(of:), limits: Limits = .standard) {
        listener = SeamListener(socketPath: socketPath, queue: queue, peerReader: peerReader,
                                stallTimeout: limits.stallSeconds)
        self.audit = audit
        self.limits = limits
        self.pollDecisions = pollDecisions
        self.withdrawalsOwed = withdrawalsOwed
        self.withdrawDue = withdrawDue
        intake = ApprovalIntake(armed: armed, secrets: secrets, newPromptID: newPromptID, now: now, records: records,
                                sendFrame: { [weak self] key, line in self?.connections[key]?.send(line) },
                                closeConnection: { [weak self] key in self?.connections[key]?.close() },
                                audit: audit, promptLifetime: promptLifetime)
    }

    /// Starts listening (from any queue but the host's own: it waits on
    /// it). False when the seam's directory or socket path is unusable;
    /// nothing then listens, and nothing is scheduled. #312: once it
    /// listens, the deletion timer is scheduled if a deletion is owed and
    /// none is, so one still due from before the last stop is sent without
    /// waiting for the door.
    func start() -> Bool {
        dispatchPrecondition(condition: .notOnQueue(queue))
        return queue.sync {
            guard listener.start(onConnection: { [weak self] in self?.accept($0) },
                                 onRefused: { [weak self] in self?.audit(.peerRefused) }) else { return false }
            scheduleWithdrawalsIfOwed()
            return true
        }
    }

    /// The kill switch (from any queue but the host's own): every open
    /// prompt is withdrawn, every server is disconnected, the decision poll
    /// stops (#308), the deletion timer stops (#312: a deletion it could not
    /// confirm is kept, for a start that listens or the next launch), and
    /// the socket is removed.
    func stop() {
        dispatchPrecondition(condition: .notOnQueue(queue))
        queue.sync {
            intake?.killSwitch()
            let open = Array(connections.values)
            connections.removeAll()
            for connection in open { connection.close() }
            for timer in idleTimers.values { timer.cancel() }
            idleTimers.removeAll()
            decisionPoll?.cancel()
            decisionPoll = nil
            withdrawalTimer?.cancel()
            withdrawalTimer = nil
            listener.stop()
        }
    }

    /// #308: whether the decision poll is scheduled (from any queue but the
    /// host's own: it waits on it).
    var isPollingDecisions: Bool {
        dispatchPrecondition(condition: .notOnQueue(queue))
        return queue.sync { decisionPoll != nil }
    }

    /// #312: whether the deletion timer is scheduled (from any queue but the
    /// host's own: it waits on it).
    var isWithdrawalTimerScheduled: Bool {
        dispatchPrecondition(condition: .notOnQueue(queue))
        return queue.sync { withdrawalTimer != nil }
    }

    /// Runs `body` with the intake on the seam's queue, and waits for it (how
    /// the toggle reads the waiting prompts, and a later slice delivers the
    /// phone's decisions; CloudKit's answers take `withIntakeLater`). The intake is
    /// bound plainly, never through a member call on the optional, so no
    /// extension can stand in at this door (pinned whole:
    /// DecisionSinkStructureTests).
    func withIntake<Result>(_ body: (ApprovalIntake) -> Result) -> Result? {
        dispatchPrecondition(condition: .notOnQueue(queue))
        return queue.sync {
            guard let intake else { return nil }
            return body(intake)
        }
    }

    /// Runs `body` with the intake on the seam's queue LATER (#299: how
    /// CloudKit's answer for a save reaches the prompt's lifecycle; #308: and
    /// each decision round). Callable from any queue, that one included: it
    /// never waits, so `body` always runs after the call has returned. The
    /// host is held weakly until then (a host released by then runs
    /// nothing), and the intake is bound plainly, as `withIntake` binds it.
    /// #308: then, as the one road to a forwarded prompt runs through here,
    /// the decision poll is scheduled if a held prompt is forwarded and none
    /// is; #312: and the deletion timer, if the host listens, a deletion is
    /// owed and none is (pinned whole: DecisionSinkStructureTests).
    func withIntakeLater(_ body: @escaping @Sendable (ApprovalIntake) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            guard let intake else { return }
            body(intake)
            schedulePollIfForwarded()
            scheduleWithdrawalsIfOwed()
        }
    }

    /// A host released without `stop()` leaves nothing running: its timers
    /// are cancelled here, the decision poll (#308) and the deletion timer
    /// (#312) with them, its
    /// connections close as they are released, and its listener removes the
    /// socket as it goes. (Every closure the host hands out holds it weakly,
    /// so none can outlive it.)
    deinit {
        for timer in idleTimers.values { timer.cancel() }
        decisionPoll?.cancel()
        withdrawalTimer?.cancel()
    }

    /// #308: whether a prompt the intake holds is forwarded (its save
    /// confirmed, its window open, not answered or withdrawn).
    private var hasForwardedPrompt: Bool {
        intake?.prompts.values.contains { $0.lifecycle.phase == .forwarded } == true
    }

    /// #308: the decision poll's one scheduling, from the later door: a
    /// repeating timer on the seam's queue, every
    /// `Limits.decisionPollSeconds`, holding the host weakly — only while a
    /// held prompt is forwarded and none is scheduled. It never waits.
    private func schedulePollIfForwarded() {
        guard decisionPoll == nil, hasForwardedPrompt else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in self?.decisionPollFired() }
        timer.schedule(deadline: .now() + limits.decisionPollSeconds, repeating: limits.decisionPollSeconds)
        decisionPoll = timer
        timer.resume()
    }

    /// #308: each fire lets each prompt's window run out first; then, with
    /// no held prompt forwarded, the poll stops, and otherwise it asks for
    /// the forwarded prompts' decisions.
    private func decisionPollFired() {
        intake?.tick()
        guard hasForwardedPrompt else {
            decisionPoll?.cancel()
            decisionPoll = nil
            return
        }
        pollDecisions()
    }

    /// #312: the deletion timer's one scheduling, from the later door and
    /// from a start that listens: a repeating timer on the seam's queue,
    /// every `Limits.withdrawalSeconds`, holding the host weakly — only
    /// while the host listens, a deletion is owed and none is scheduled. It
    /// never waits.
    private func scheduleWithdrawalsIfOwed() {
        guard withdrawalTimer == nil, listener.isListening, withdrawalsOwed() else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in self?.withdrawalTimerFired() }
        timer.schedule(deadline: .now() + limits.withdrawalSeconds, repeating: limits.withdrawalSeconds)
        withdrawalTimer = timer
        timer.resume()
    }

    /// #312: each fire sends the deletions whose time has come; then, with
    /// none owed, the timer stops.
    private func withdrawalTimerFired() {
        withdrawDue()
        guard withdrawalsOwed() else {
            withdrawalTimer?.cancel()
            withdrawalTimer = nil
            return
        }
    }

    private func accept(_ connection: SeamConnection) {
        guard connections.count < limits.maxConnections else {
            connection.close()
            audit(.connectionLimit)
            return
        }
        nextKey += 1
        let key = nextKey
        connections[key] = connection
        connection.start(onLine: { [weak self] in
                             self?.intake?.receive($0, from: key)
                             self?.armIdleTimer(key)
                         },
                         onClose: { [weak self] in
                             self?.idleTimers.removeValue(forKey: key)?.cancel()
                             self?.connections[key] = nil
                             self?.intake?.connectionClosed(key)
                         })
        armIdleTimer(key)
    }

    /// (Re)starts the connection's idle clock.
    private func armIdleTimer(_ key: ApprovalIntake.ConnectionKey) {
        guard connections[key] != nil else { return }
        let timer: DispatchSourceTimer
        if let existing = idleTimers[key] {
            timer = existing
        } else {
            timer = DispatchSource.makeTimerSource(queue: queue)
            timer.setEventHandler { [weak self] in self?.idleTimerFired(key) }
            idleTimers[key] = timer
            timer.resume()
        }
        timer.schedule(deadline: .now() + limits.idleSeconds)
    }

    /// Idle: let the TTL withdraw what it may, then keep the link only while
    /// one of its prompts still waits on the phone.
    private func idleTimerFired(_ key: ApprovalIntake.ConnectionKey) {
        guard let connection = connections[key] else { return }
        intake?.tick()
        if intake?.holdsOpenPrompt(from: key) == true {
            armIdleTimer(key)
        } else {
            connection.close()
        }
    }
}
