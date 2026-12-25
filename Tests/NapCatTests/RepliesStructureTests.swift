// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing

/// The Replies switch's locks, each a pure function over the sources' text
/// that catches its canaries and reads its over-match controls as the tree
/// (the host's name and its one construction are the host suite's lock 1):
/// 1. the policy is pure, and changed by the controller's `run` alone;
/// 2. of the host's members the controller names the initializer, `start`,
///    `kill` and what it told alone, at pinned lines: never its queue, its
///    mint door or its evidence door;
/// 2b. the host's door for a reply record, and its door for one that does
///    not read as a reply (#395), are each called on one line, the reply
///    rounds';
/// 3. the road is pinned whole: the off funnel, the trip sink, the
///    construction, the start, the owner's gesture, the stored off, the
///    armed file's making and removal, the map from what the host told to
///    what the owner reads, and what the offers' side tells: its hand-over,
///    the reading of the flow's codes, the line and its twin (#425); with no
///    `default`;
/// 4. the controller is built in its factory alone, pinned whole;
/// 5. the armed file's name stands on one line of the app and on the link
///    helper's one, its path at its sites, its removal is called on three,
///    and nothing reads it;
/// 6. the host's file names neither the main queue nor the main actor;
/// 7. the controller logs closed codes on one line; one of them carries a
///    number, how many slots' reply records are still kept (#388);
/// 8. the stop, the stored switch and the kept note: the re-arm is asked
///    for, dropped and answered at pinned lines; the stored switch is written
///    by its controller and by the stop's own write alone; and the note's
///    code is named on its declaration and on the controller's one read, one
///    write and one removal, applied on the launch's one line, and read again
///    by the two read-backs alone (#394);
/// 9. every call the app makes on the controller is on its line: one
///    factory call, one owner's switch, one act each for an opening, a
///    commit, an Unpair, a stop and a quit, and a launch's two, in order:
///    the deletion of the remembered reply records, then the stored switch's
///    reading (AMENDED, #388, deliberate; was: one act for a launch);
/// 10. the switch's test files touch nothing live;
/// 11. the reading of the pairing is told to the policy at two lines: the
///     slot's own reading, and the one closure a refused signature runs,
///     which takes nothing and tells `false` alone (#388). That closure's
///     builder and the class of refusals that runs it are pinned whole with
///     lock 3's.
struct RepliesStructureTests {
    typealias Sources = ApprovalChannelStructureTests.Sources
    typealias RecordPath = ApprovalRecordPathStructureTests
    typealias WholePin = DecisionSinkStructureTests.WholePin
    typealias Host = ReplyLinkHostStructureTests

    static let policyFile = Host.policyFile
    static let switchFile = Host.switchFile
    static let toggleFile = ApprovalChannelStructureTests.toggleFile
    static let gateFile = "RemoteStopGate.swift"

    /// `sources` with `old` in the controller replaced by `new`.
    static func swapped(_ sources: Sources, _ old: String, _ new: String) -> Sources {
        Host.mutate(sources, switchFile) { $0.replacingOccurrences(of: old, with: new) }
    }

    // MARK: - 1. A pure policy

    /// Every line of the policy's I/O-free rule: the approvals policy's
    /// banned names, and no import at all.
    static func purityFailures(_ sources: Sources) -> [String] {
        let code: String = LidGuardStructureTests.codeOnly(RecordPath.text(policyFile, in: sources))
        guard code.contains("struct RepliesState") else { return ["\(policyFile) is not read — the lock would be vacuous"] }
        var failures: [String] = RemoteApprovalsStructureTests.bannedTokens.filter { code.contains($0) }
            .map { "'\($0)' in \(policyFile) — the policy stays I/O-free" }
        failures += Host.importLines(code).map { "'\($0)' in \(policyFile) — the policy imports nothing" }
        failures += Host.sites(sources, #"\bRepliesState\b"#, [
            policyFile: ["struct RepliesState: Equatable, Sendable {": 1], switchFile: ["private(set) var state = RepliesState()": 1],
        ], "the policy's state is kept by the controller alone")
        failures += Host.sites(sources.filter { $0.name == switchFile }, #"\bstate\b"#, [switchFile: [
            "private(set) var state = RepliesState()": 1, "var phase: RepliesPhase { state.phase }": 1,
            // AMENDED (#425, deliberate): the panel's reading of why offers do
            // not get through joins, nine lines (was: eight).
            "var note: RepliesNote? { state.note }": 1, "var trouble: RepliesTrouble? { state.trouble }": 1, "if !state.enabled { storeOff() }": 1, "let before = state": 1,
            "for effect in state.apply(event, stopped: stopInForce(), reachable: reachable) {": 1,
            "if state != before { changeHandler?() }": 1, "guard state.enabled else { return }": 1,
        ]], "the state is changed by run alone, with the stopped fact read as the event runs")
        return RecordPath.unique(failures)
    }

    @Test func thePolicyIsPureAndRunIsItsOneWriter() throws {
        let sources = try RecordPath.uncutPathSources()
        let run: String = "        let before = state\n"
        let canaries: [(String, Sources)] = [
            ("a defaults read in the policy", Host.appended(sources, Self.policyFile, "\nlet zz = User" + "Defaults.standard")),
            ("an import", Host.mutate(sources, Self.policyFile) { "import Foundation\n" + $0 }),
            ("a second state", Host.appended(sources, "MenuStateModel.swift", "\nlet zz = RepliesState()")),
            ("a second apply", Self.swapped(sources, run, run + "        _ = state.apply(.started(true), stopped: false, reachable: true)\n")),
            ("the stopped fact left out", Self.swapped(sources, "stopped: stopInForce(), reachable", "stopped: false, reachable")),
            ("the state replaced", Self.swapped(sources, run, run + "        state = RepliesState()\n")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Host.appended(sources, Self.switchFile, "\nenum ZZ { static let stateCount = 0, zzRepliesState = 1 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never state = RepliesState()"))),
        ]
        Host.expectCanaries(sources, Self.purityFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 2. The host's doors the switch uses

    // AMENDED (#388, deliberate): the start hands the host factory the
    // closure of no pairing beside the trip sink (was: the trip sink alone).
    // AMENDED (#425, deliberate): and the closure that tells what became of
    // an offer between the two (was: the two alone).
    static let startLine = "let host = self.host ?? makeHost(Self.unpairedSink(controller: self), Self.offeredSink(controller: self), "
        + "Self.haltSink(armedFile: armedFile, controller: self))"
    // AMENDED (#388, deliberate): and the three lines of `liveHost`: the host
    // it builds, handed to the offers' doors and returned (was: none).
    static let hostSites: [String: Int] = [
        "private var host: ReplyLinkHost?": 1, "host?.kill(cause)": 1, startLine: 2, "self.host = host": 2, "let started = host.start()": 1,
        Host.construction: 1, "doors.host = host": 2, "return host": 1,
    ]

    /// #395: the reply rounds' one call of the host's door for a reply.
    static let evidenceLine = "doors.host?.receive(evidence)"
    /// The table's code for a refused mint: the one line outside the host's
    /// file the pattern reads, a text.
    static let mintRefusedCode = #"case .mintRefused(let reason): "reply.mint.refused." + reason.rawValue"#

    /// `sources`: `uncutPathSources()`.
    static func memberFailures(_ sources: Sources) -> [String] {
        let app: Sources = sources.filter { $0.name != Host.hostFile }
        return Host.sites(sources.filter { $0.name == switchFile }, #"\bhost\b"#, [switchFile: hostSites],
                          "the controller names its host where it keeps it, starts it and kills it, and nowhere else")
            + Host.sites(app, #"\bReplyLinkHost\s*\.\s*(?!Halt\b)"#, [:], "outside its file the host's type is named for its construction and what it told alone")
            + Host.sites(app, #"\bmakeHost\s*\("#, [switchFile: [startLine: 1], ApprovalChannelStructureTests.toggleFile: [
                "let host = self.host ?? makeHost(socketPath)": 1]], "a host is made where it is started")
            // AMENDED (#388, deliberate): the offer flow's one call reaches
            // the mint door (was: nothing outside the host's file).
            + Host.sites(app, #"\.\s*mint\b"#, [Host.slotsFile: [mintRefusedCode: 1], ReplyOfferFlowStructureTests.file: [ReplyOfferFlowStructureTests.mintLine: 1]],
                         "outside the host's file the offer flow's one call alone reaches its mint door")
            // AMENDED (#395, deliberate): the reply rounds' one call reaches
            // the host's door for a reply record (was: nothing in the app
            // hands the host one; the one call is the approvals intake's).
            + Host.sites(app.filter { !$0.name.hasPrefix("Sources/") }, #"\.\s*receive\b"#,
                         [ApprovalChannelStructureTests.hostFile: ["self?.intake?.receive($0, from: key)": 1], Host.roundsFile: [evidenceLine: 1]],
                         "the reply rounds hand the reply host a record on one line; the other call is the approvals intake's")
    }

    @Test func theSwitchUsesTwoDoorsOfTheHost() throws {
        let sources = try RecordPath.uncutPathSources()
        let funnel: String = "        host?.kill(cause)\n"
        let canaries: [(String, Sources)] = [
            ("a mint", Self.swapped(sources, funnel, funnel + "        _ = host?.mint(on: id, shown: shown)\n")),
            ("an evidence handed in", Self.swapped(sources, funnel, funnel + "        host?.receive(evidence)\n")),
            ("a second evidence line in the rounds", Host.appended(sources, Host.roundsFile, "\nfunc zz(_ h: H, _ e: E) { h.receive(e) }")),
            ("the host's queue", Self.swapped(sources, funnel, funnel + "        host?.queue.sync {}\n")),
            ("the host handed out", Host.appended(sources, Self.switchFile, "\nextension RepliesController { var zz: Any? { host } }")),
            ("a second start", Self.swapped(sources, funnel, funnel + "        _ = host?.start()\n")),
            ("the host's version named", Host.appended(sources, "MenuStateModel.swift", "\nlet zz = ReplyLinkHost.lowestVersion")),
            ("a host made and kept elsewhere", Self.swapped(sources, funnel, funnel + "        let zz = makeHost({ _ in })\n")),
            ("a host made with no closure of no pairing", Self.swapped(sources, "makeHost(Self.unpairedSink(controller: self), Self", "makeHost({}, Self")),
            ("a host made with a deaf closure for the offers", Self.swapped(sources, "Self.offeredSink(controller: self), Self", "{ _ in }, Self")),
            ("a mint from the app", Host.appended(sources, "NapCatApp.swift", "\nfunc zz(_ h: Spare) { h.mint(on: id, shown: s) }")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Host.appended(sources, Self.switchFile, "\nenum ZZ { static let hostCount = 0, mints = 1, received = 2 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never host.mint(on:), never host.queue"))),
        ]
        Host.expectCanaries(sources, Self.memberFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 2b. The host's door for a record that does not read as a reply

    /// The door's declaration, and its one caller's line.
    // AMENDED (#395, deliberate): and the reply rounds' one call (was: its
    // declaration alone, with no caller).
    static let recordDoorLine = "func recordRefused(_ slot: ReplySlotID) {"
    static let recordDoorCall = "doors.host?.recordRefused(slot)"
    static let recordDoorSites: [String: [String: Int]] = [Host.hostFile: [recordDoorLine: 1], Host.roundsFile: [recordDoorCall: 1]]

    /// `sources`: `uncutPathSources()`.
    static func recordDoorFailures(_ sources: Sources) -> [String] {
        Host.sites(sources, #"\brecordRefused\b"#, recordDoorSites,
                   "the reply rounds alone hand the reply host a record that does not read as a reply, on one line")
    }

    @Test func theRecordDoorHasOneCaller() throws {
        let sources = try RecordPath.uncutPathSources()
        let funnel: String = "        host?.kill(cause)\n"
        let taken: String = "        queue.async { [weak self] in self?.refuseRecord(slot) }\n"
        let canaries: [(String, Sources)] = [
            ("a call from the app", Host.appended(sources, "NapCatApp.swift", "\nfunc zz(_ h: Spare, _ s: S) { h.recordRefused(s) }")),
            ("a second call in the rounds", Host.appended(sources, Host.roundsFile, "\nfunc zz(_ h: H, _ s: S) { h.recordRefused(s) }")),
            ("the rounds' call gone", Host.mutate(sources, Host.roundsFile) { $0.replacingOccurrences(of: Self.recordDoorCall, with: "break") }),
            ("a call from the Replies switch", Self.swapped(sources, funnel, funnel + "        host?.recordRefused(slot)\n")),
            ("a call from the offer flow", Host.appended(sources, Host.offerFlowFile, "\nfunc zz(_ h: H, _ s: S) { h.recordRefused(s) }")),
            ("the door taken unapplied", Host.appended(sources, "MenuStateModel.swift", "\nfunc zz(_ h: H) -> (S) -> Void { h.recordRefused }")),
            ("a call in the host's own file", Host.appended(sources, Host.hostFile, "\nfunc zz(_ h: H, _ s: S) { h.recordRefused(s) }")),
            ("the door gone", Host.host(sources, "    " + Self.recordDoorLine + "\n" + taken, "    func zz(_ slot: ReplySlotID) {\n" + taken)),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the word", Host.appended(sources, Self.switchFile, "\nenum ZZ { static let recordRefusedCount = 0, zzrecordRefused = 1 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never host.recordRefused(slot)"))),
        ]
        Host.expectCanaries(sources, Self.recordDoorFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 3. The road, whole

    static let endWhole = "private func end(_ cause: ReplyKillCause) { host?.kill(cause) RepliesArmedFile.remove(at: armedFile) }"
    static let sinkWhole = "nonisolated static func haltSink(armedFile: String, controller: RepliesController) -> @Sendable (ReplyLinkHost.Halt) -> Void {"
        + " { [weak controller] halt in RepliesArmedFile.remove(at: armedFile) Task { @MainActor in controller?.hostEnded(halt) } } }"
    // AMENDED (#388, deliberate): the host is built last, over the offer
    // flow and what it is made of, each on one line (was: the host alone).
    // AMENDED (#395, deliberate): the reply rounds are built on one line
    // between the desk's and the flow's, and the flow's line hands them over
    // (was: without them).
    // AMENDED (#425, deliberate): the head takes the closure for what became
    // of an offer on the line of no pairing's, and the flow's code is logged,
    // then told to it where it counts (was: without it; logged alone).
    static let hostWhole = [
        "nonisolated static func liveHost(socketPath: String, keys: PairedKeyStore, database: (any ReplyRecordDatabase)?, names: ReplyRecordNames?,",
        "queue: DispatchQueue, stop: (isStopped: @Sendable () -> Bool, isThere: @Sendable () -> Void),",
        "unpaired: @escaping @Sendable () -> Void, offered: @escaping @Sendable (RepliesOfferReport) -> Void, halted: @escaping @Sendable (ReplyLinkHost.Halt) -> Void) -> ReplyLinkHost {",
        "let doors = ReplyOfferDoors() let flow: ReplyOfferFlow? if let database, let names {",
        // AMENDED (#425, deliberate): a refusal that is not told as no pairing
        // is told to the offers' closure where it counts (was: the class
        // alone).
        "let refused: @Sendable (MacSignerRefusal) -> Void = { " + refusedLine + " }",
        writerLine, signerLine, deskLine,
        "noStatusCount: { doors.noStatusCount }, refused: refused, audit: { RepliesLog.record(.offerStatus($1)) })",
        roundsLine, flowLine, flowClockLine,
        "audit: { RepliesLog.record(.offer($0)) if let report = Self.offerReport($0) { offered(report) } })",
        "} else { flow = nil RepliesLog.record(.noOffers) }", Host.construction, "doors.host = host return host }",
    ].joined(separator: " ")
    static let refusedLine = "if Self.saysUnpaired($0) { unpaired() } else if let report = Self.refusalReport($0) { offered(report) }"
    static let writerLine = "let writer = ReplyRecordWriter(database: database)"
    static let signerLine = "let signer = MacSigner(keys: keys, enclave: MacEnclaveSigner())"
    static let deskLine = "let desk = ReplyStatusDesk(signer: signer, writer: writer, queue: queue, clock: ReplyClock.now,"
    static let roundsLine = "let rounds = ReplyRounds(doors: doors, names: names, queue: queue, clock: ReplyClock.now, isStopped: stop.isStopped, "
        + "audit: { RepliesLog.record(.offerRound($0)) })"
    static let flowLine = "flow = ReplyOfferFlow(doors: doors, database: database, names: names, signer: signer, writer: writer, desk: desk, "
        + "rounds: rounds, queue: queue,"
    static let flowClockLine = "clock: ReplyClock.now, isStopped: stop.isStopped, stopIsThere: stop.isThere, refused: refused,"
    /// #388: the host's three sinks into the offer flow, each one hand-over
    /// to the flow's queue, which the link queue does not wait for.
    static let idleSinkHead = "nonisolated static func idleSink(_ flow: ReplyOfferFlow?, on queue: DispatchQueue) -> (ReplyLinkID, Int) -> Void {"
    // AMENDED (#429, deliberate): the tail sink takes why the host asked for
    // no tail beside a label and a tail's bytes (was: these two alone).
    static let tailSinkHead = "nonisolated static func tailSink(_ flow: ReplyOfferFlow?, on queue: DispatchQueue) -> (ReplyLinkID, Int, ReplyNoTail?, String, [UInt8]) -> Void {"
    static let statusSinkHead = "nonisolated static func statusSink(_ flow: ReplyOfferFlow?, on queue: DispatchQueue) -> (ReplySlotID, ReplyStatusCode, [UInt8]) -> Void {"
    // AMENDED (#429, deliberate): the flow's clock is read once, right before
    // the one hand-over, and that reading goes with the report (was: the
    // hand-over alone).
    static let idleSinkWhole = idleSinkHead + " { link, episode in guard let flow else { return } let reading: ReplyClockReading = flow.clock()"
        + " queue.async { flow.reported(link, episode, at: reading) } } }"
    static let tailSinkWhole = tailSinkHead + " { link, episode, why, label, tail in queue.async { flow?.tailed(link, episode, why, label: label, tail: tail) } } }"
    static let statusSinkWhole = statusSinkHead + " { slot, code, reply in queue.async { flow?.ended(slot, code, reply: reply) } } }"
    static let endedWhole = "private func hostEnded(_ halt: ReplyLinkHost.Halt) { run(.halted(halt)) }"
    static let listenWhole = "private func listen() { guard state.enabled else { return } " + startLine + " self.host = host"
        + " let started = host.start() audit(started ? .listening : .listenFailed) run(.started(started)) }"
    static let setWhole = "func setReplies(_ on: Bool) { guard on else { return run(.switchedOff) }"
        + " guard !stopInForce() else { return run(.switchedOnUnderStop) } switchOn() }"
    static let clearedWhole = "func stopCleared(asked: Bool) { guard asked, !stopInForce() else { return storeOff() } switchOn() }"
    static let onWhole = "private func switchOn() { writeSwitch(true) run(.switchedOn(readSwitch().readsOn)) if !state.enabled { storeOff() } }"
    static let offWhole = "private func storeOff() { writeSwitch(false) if !readSwitch().readsOff { audit(.offNotReadBack) } }"
    static let performWhole = "private func perform(_ effect: RepliesEffect) { switch effect { case .end(let cause): readings += 1 end(cause)"
        // AMENDED (#394, deliberate): the note's code is written and read
        // back, and removed and read back as gone (was: without the two).
        + " audit(.ended(cause)) case .storeNote(let note): writeNote(note) " + noteReadBackLine
        + " case .clearNote: clearNote() " + noteGoneLine
        + " case .storeOff: storeOff() case .readSlot: readPairing() case .start: listen()"
        // AMENDED (#425, deliberate): an armed file that could not be made is
        // logged, then told to the policy (was: logged alone).
        + " case .makeArmedFile: " + makeLine
        + " case .askRearm: askRearm() case .dropRearm: dropRearm() } }"
    static let noteReadBackLine = "if readNote().note != note { audit(.noteNotReadBack) }"
    static let noteGoneLine = "if !readNote().isGone { audit(.noteNotCleared) }"
    static let makeWhole = "static func make(at path: String) -> Bool { unlink(path)"
        + " let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)"
        + " guard descriptor >= 0 else { return false } return close(descriptor) == 0 }"
    static let removeWhole = "static func remove(at path: String) -> Bool { if unlink(path) == 0 || errno == ENOENT { return true }"
        + " RepliesLog.record(.armedFileNotRemoved) return false }"
    static let noteWhole = "init(_ halt: ReplyLinkHost.Halt) { self = switch halt { case .kept, .late, .mismatch: .unconfirmed"
        + " case .noWord: .noWord case .command: .command } }"
    static let factoryWhole = [
        "static func makeIf" + "Enabled(remoteApprovals: RemoteApprovalsController?, keys: PairedKeyStore,",
        "defaults: User" + "Defaults) -> RepliesController? {",
        "guard let remoteApprovals, let home = SeamPaths.home" + "Directory() else { return nil }",
        #"let domain = Bundle.main.bundleIdentifier ?? """#,
        #"let socketPath = home + "/" + SeamPaths.directoryRelativePath + "/" + ReplyLinkPaths.socketName"#,
        // AMENDED (#388, deliberate): the offers' queue, the reply database's
        // one value and the names' one store are built before the controller
        // (was: the controller alone).
        queueLine, databaseLine, "let names = database.map {", namesLine, namesKeepLine, namesToldLine, "}",
        "let stop = remoteApprovals.stopForOffers", buildLine, armedPathLine, "reachable: remoteApprovals.recordPath,",
        "readSwitch: { Self.stored(defaults, domain: domain) },", keyWriteLine,
        // AMENDED (#394, deliberate): the kept note's reader, its write and
        // its removal join (was: the switch's two alone).
        noteReaderLine, noteWriteLine, noteClearLine, "readSlot: Self.slotReader(keys),",
        "stopInForce: { [weak remoteApprovals] in remoteApprovals?.stopInForce ?? true },", askLine, dropLine, sweepLine,
        hostLine, joinLine, "return controller", "}",
    ].joined(separator: " ")
    // AMENDED (#425, deliberate): three closures, in the head's order (was:
    // two, without the offers').
    static let hostLine = "makeHost: { Self.liveHost(socketPath: socketPath, keys: keys, database: database, names: names, queue: queue, stop: stop,"
        + " unpaired: $0, offered: $1, halted: $2) })"
    static let queueLine = #"let queue = DispatchQueue(label: "com.muratalkan.napcat.replies.offers")"#
    static let databaseLine = "let database = " + PhoneTransportStructureTests.replyFactoryCall
    /// The names' store, on one line, over the value read from the app's own
    /// domain, with its one keyed write and the one line it is counted on.
    static let namesLine = "ReplyRecordNames(stored: Self.storedRecordNames(defaults, domain: domain), database: $0, queue: queue, clock: ReplyClock.now,"
    static let namesKeepLine = "keep: { @Sendable in User" + "Defaults.standard.set($0, forKey: DefaultsKey.remoteApprovalsRememberedReplies) },"
    static let namesToldLine = "stillKept: { RepliesLog.record(.recordsDeleted(stillKept: $0)) })"
    static let namesReadLine = "defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsRememberedReplies]"
    static let sweepLine = "sweepRecords: { queue.async { names?.sweep() } },"
    /// #388: the launch member, whole: nothing in a build that does not reach
    /// iCloud, else the one hand-over.
    static let launchWhole = "func deleteRememberedRecords() { guard reachable else { return } sweepRecords() }"
    static let buildLine = "let controller = RepliesController("
    static let armedPathLine = "armedFile: RepliesArmedFile.path(home: home),"
    static let keyWriteLine = "writeSwitch: { defaults.set($0, forKey: DefaultsKey.remoteApprovalsRepliesEnabled) },"
    /// #394: the kept note: its one reader, handed over on one line, its one
    /// write, of a note's own code, and its one removal.
    static let noteReadLine = "StoredRepliesNote(own: defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsRepliesOffNote])"
    static let noteReaderHead = "nonisolated static func storedNote(_ defaults: User" + "Defaults, domain: String) -> StoredRepliesNote {"
    static let noteReaderLine = "readNote: { Self.storedNote(defaults, domain: domain) },"
    static let noteWriteLine = "writeNote: { defaults.set($0.rawValue, forKey: DefaultsKey.remoteApprovalsRepliesOffNote) },"
    static let noteClearLine = "clearNote: { defaults.removeObject(forKey: DefaultsKey.remoteApprovalsRepliesOffNote) },"
    /// The launch's one reading, and the one line that applies it.
    static let noteLaunchLine = "let kept = readNote()"
    static let noteAppliedLine = "if let note = kept.note { run(.noteKept(note)) } else if !kept.isGone { audit(.noteUnknown) }"
    static let askLine = "askRearm: { [weak remoteApprovals] in remoteApprovals?.rearmForReplies() },"
    static let dropLine = "dropRearm: { [weak remoteApprovals] in remoteApprovals?.dropRearm() },"
    static let joinLine = "remoteApprovals.join(controller)"
    /// The stop's own write, whole: both switches off and the flag, read
    /// back.
    static let persistWhole = "static func persistStop(_ defaults: User" + "Defaults, domain: String) -> Bool {"
        + " defaults.set(false, forKey: DefaultsKey.remoteApprovalsAnswersEnabled) " + stopWriteLine
        + " defaults.set(true, forKey: DefaultsKey.remoteControlStopped)"
        + " let own: Any? = defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteControlStopped]"
        + " return !RemoteApprovalsController.storedToggle(defaults, domain: domain)"
        + " && RepliesController.stored(defaults, domain: domain).readsOff && isTrue(own) }"
    static let stopWriteLine = "defaults.set(false, forKey: DefaultsKey.remoteApprovalsRepliesEnabled)"
    /// The three fixed lines' one function, whole, with no `default`.
    static let lineWhole = "nonisolated static func repliesNoteLine(_ note: RepliesNote) -> PanelLine { switch note {"
        + " case .unconfirmed: PanelLine(text: repliesUnconfirmedText, severity: .warning)"
        + " case .noWord: PanelLine(text: repliesNoWordText, severity: .warning)"
        + " case .command: PanelLine(text: repliesCommandText, severity: .warning) } }"
    /// And their twins' at the panel's top level.
    static let panelLineWhole = "nonisolated static func repliesNotePanelLine(_ note: RepliesNote) -> PanelLine { switch note {"
        + " case .unconfirmed: PanelLine(text: repliesUnconfirmedPanelText, severity: .warning)"
        + " case .noWord: PanelLine(text: repliesNoWordPanelText, severity: .warning)"
        + " case .command: PanelLine(text: repliesCommandPanelText, severity: .warning) } }"
    /// #388: the one closure that tells the policy of no pairing, and the
    /// class of refusals that runs it: eight arms, no `default`.
    static let unpairedWhole = "nonisolated static func unpairedSink(controller: RepliesController) -> @Sendable () -> Void {"
        + " { [weak controller] in Task { @MainActor in controller?.run(.slotRead(false)) } } }"
    static let refusalWhole = "nonisolated static func saysUnpaired(_ refusal: MacSignerRefusal) -> Bool { switch refusal {"
        + " case .noPairing: true case .unpairOutstanding: true case .notLive: true case .unreadable: false case .messageRefused: false"
        + " case .restoreRefused: false case .keyMismatch: false case .signatureRefused: false } }"
    /// #425: the one closure that tells the policy what became of an offer,
    /// and the reading of the flow's codes that runs it: eighteen arms, no
    /// `default`.
    // AMENDED (#429, deliberate): one arm, nil, for each of the flow's four
    // new codes (was: fourteen arms).
    static let offeredWhole = "nonisolated static func offeredSink(controller: RepliesController) -> @Sendable (RepliesOfferReport) -> Void {"
        + " { [weak controller] report in Task { @MainActor in controller?.run(.offered(report)) } } }"
    static let reportWhole = "nonisolated static func offerReport(_ line: ReplyOfferLine) -> RepliesOfferReport? { switch line {"
        + " case .published: .published case .replaced: nil case .overtaken: nil case .stopInForce: nil case .stopThere: nil"
        + " case .stopUnread: .unanswered case .noTail: nil case .notAsked: nil case .nothingShown: nil case .notMinted: nil case .endedFirst: nil"
        + " case .notSigned: nil case .notConfirmed: .unanswered case .notSaved: .notSaved case .nameTaken: nil"
        + " case .timeOver: nil case .slept: nil case .lookUnread: nil } }"
    /// #425: and the reading of the signer's refusals for the same closure:
    /// eight arms, no `default`.
    static let refusalReportWhole = "nonisolated static func refusalReport(_ refusal: MacSignerRefusal) -> RepliesOfferReport? { switch refusal {"
        + " case .noPairing: nil case .unpairOutstanding: nil case .notLive: nil case .unreadable: nil case .messageRefused: nil"
        + " case .restoreRefused: .notSigned case .keyMismatch: .notSigned case .signatureRefused: .notSigned } }"
    /// #425: the line for offers that do not get through, and its twin at the
    /// panel's top level.
    static let troubleWhole = "nonisolated static func repliesTroubleLine(_ trouble: RepliesTrouble) -> PanelLine { switch trouble {"
        + " case .iCloud: PanelLine(text: repliesICloudText, severity: .warning)"
        + " case .sessions: PanelLine(text: repliesSessionsText, severity: .warning)"
        + " case .key: PanelLine(text: repliesKeyText, severity: .warning) } }"
    static let troublePanelWhole = "nonisolated static func repliesTroublePanelLine(_ trouble: RepliesTrouble) -> PanelLine { switch trouble {"
        + " case .iCloud: PanelLine(text: repliesICloudText, severity: .warning)"
        + " case .sessions: PanelLine(text: repliesSessionsPanelText, severity: .warning)"
        + " case .key: PanelLine(text: repliesKeyPanelText, severity: .warning) } }"
    // AMENDED (#388, deliberate): the two above, the launch member and the
    // host's three sinks join (was: seventeen pins).
    // AMENDED (#425, deliberate): twenty-eight, with the offers' closure, the
    // readings of the flow's codes and of the signer's refusals, the line and
    // its twin (was: twenty-three).
    static let pins: [WholePin] = [
        (switchFile, #"\bfunc\s+offeredSink\b"#, offeredWhole), (switchFile, #"\bfunc\s+offerReport\b"#, reportWhole),
        (switchFile, #"\bfunc\s+refusalReport\b"#, refusalReportWhole),
        ("MenuStateModel.swift", #"\bfunc\s+repliesTroubleLine\b"#, troubleWhole),
        ("MenuStateModel.swift", #"\bfunc\s+repliesTroublePanelLine\b"#, troublePanelWhole),
        (switchFile, #"\bfunc\s+idleSink\b"#, idleSinkWhole), (switchFile, #"\bfunc\s+tailSink\b"#, tailSinkWhole),
        (switchFile, #"\bfunc\s+statusSink\b"#, statusSinkWhole),
        (switchFile, #"\bfunc\s+deleteRememberedRecords\b"#, launchWhole),
        (switchFile, #"\bfunc\s+unpairedSink\b"#, unpairedWhole), (switchFile, #"\bfunc\s+saysUnpaired\b"#, refusalWhole),
        ("MenuStateModel.swift", #"\bfunc\s+repliesNoteLine\b"#, lineWhole),
        ("MenuStateModel.swift", #"\bfunc\s+repliesNotePanelLine\b"#, panelLineWhole),
        (switchFile, #"\bfunc\s+makeIfEnabled\b"#, factoryWhole), (gateFile, #"\bfunc\s+persistStop\b"#, persistWhole),
        (switchFile, #"\bfunc\s+end\b"#, endWhole), (switchFile, #"\bfunc\s+haltSink\b"#, sinkWhole), (switchFile, #"\bfunc\s+liveHost\b"#, hostWhole),
        (switchFile, #"\bfunc\s+hostEnded\b"#, endedWhole), (switchFile, #"\bfunc\s+listen\b"#, listenWhole),
        (switchFile, #"\bfunc\s+setReplies\b"#, setWhole), (switchFile, #"\bfunc\s+stopCleared\b"#, clearedWhole),
        (switchFile, #"\bfunc\s+switchOn\b"#, onWhole), (switchFile, #"\bfunc\s+storeOff\b"#, offWhole),
        (switchFile, #"\bfunc\s+perform\b"#, performWhole), (switchFile, #"\bfunc\s+make\b"#, makeWhole),
        (switchFile, #"\bfunc\s+remove\b"#, removeWhole), (policyFile, #"\binit\b"#, noteWhole),
    ]

    /// The line's arm for iCloud, in both functions.
    static let troubleArm = "case .iCloud: PanelLine(text: repliesICloudText, severity: .warning)"

    /// `sources`: `uncutPathSources()`.
    static func roadFailures(_ sources: Sources) -> [String] {
        DecisionSinkStructureTests.wholeFailures(sources, pins)
            + Host.sites(sources.filter { $0.name == policyFile || $0.name == switchFile }, #"\bdefault\s*:"#, [:],
                         "no switch of the Replies files has a default arm: a new value is a reviewed change")
    }

    @Test func theRoadIsPinnedWhole() throws {
        let sources = try RecordPath.uncutPathSources()
        let hop: String = "            Task { @MainActor in controller?.hostEnded(halt) }\n"
        let goes: String = "            RepliesArmedFile.remove(at: armedFile)\n"
        let canaries: [(String, Sources)] = [
            ("the kill handed to another queue", Self.swapped(sources, "        host?.kill(cause)\n",
                                                              "        let host = self.host\n        DispatchQueue.global().async { host?.kill(cause) }\n")),
            ("the armed file kept by an off", Self.swapped(sources, "        host?.kill(cause)\n        RepliesArmedFile.remove(at: armedFile)\n", "        host?.kill(cause)\n")),
            ("the armed file gone before the stop", Self.swapped(sources, "        host?.kill(cause)\n        RepliesArmedFile.remove(at: armedFile)\n",
                                                                "        RepliesArmedFile.remove(at: armedFile)\n        host?.kill(cause)\n")),
            ("the sink's removal behind the hand-off", Self.swapped(sources, goes + hop, hop + goes)),
            ("the hand-off made to wait", Self.swapped(sources, hop, "            DispatchQueue.main.sync { controller?.hostEnded(halt) }\n")),
            ("what was told starts the host", Self.swapped(sources, "        run(.halted(halt))\n", "        run(.halted(halt))\n        listen()\n")),
            ("a value given another note", Host.mutate(sources, Self.policyFile) {
                $0.replacingOccurrences(of: "case .kept, .late, .mismatch: .unconfirmed", with: "case .kept, .late: .unconfirmed\n        case .mismatch: .command") }),
            ("a default arm in the map", Host.mutate(sources, Self.policyFile) {
                $0.replacingOccurrences(of: "        case .command: .command\n", with: "        default: .command\n") }),
            ("a panel line given another note's words", Host.mutate(sources, "MenuStateModel.swift") {
                $0.replacingOccurrences(of: "case .noWord: PanelLine(text: repliesNoWordPanelText", with: "case .noWord: PanelLine(text: repliesCommandPanelText") }),
            // #394: the kept note's code.
            ("the note's code not read back", Self.swapped(sources, "            " + Self.noteReadBackLine + "\n", "")),
            ("the note's removal not read back", Self.swapped(sources, "            " + Self.noteGoneLine + "\n", "")),
            ("the note's code with more beside it", Self.swapped(sources, "defaults.set($0.rawValue, forKey", "defaults.set($0.rawValue + zzClaim, forKey")),
            ("the note's code written from elsewhere", Self.swapped(sources, Self.noteWriteLine, "writeNote: zzWrite,")),
            ("the note's code left by its removal", Self.swapped(sources, Self.noteClearLine, "clearNote: {},")),
            ("the stored off not read back", Self.swapped(sources, "        if !readSwitch().readsOff { audit(.offNotReadBack) }\n", "")),
            ("the armed file made before the answer", Self.swapped(sources, "        let started = host.start()\n",
                                                                   "        _ = RepliesArmedFile.make(at: armedFile)\n        let started = host.start()\n")),
            ("the owner's on written with a stop in force", Self.swapped(sources, "        guard !stopInForce() else { return run(.switchedOnUnderStop) }\n",
                                                                        "        writeSwitch(true)\n        guard !stopInForce() else { return run(.switchedOnUnderStop) }\n")),
            ("the armed file made through a link", Self.swapped(sources, " | O_EXCL | O_NOFOLLOW", "")),
            // #388: the host's sinks, each one hand-over that waits for nothing.
            ("an idle sink that waits", Self.swapped(sources, "queue.async { flow.reported(link, episode, at: reading) }",
                                                     "queue.sync { flow.reported(link, episode, at: reading) }")),
            // #429: the clock read in the flow's turn, and after the hand-over.
            ("a report's time read as the flow takes it in", Self.swapped(sources, "flow.reported(link, episode, at: reading)", "flow.reported(link, episode, at: flow.clock())")),
            ("a report's time read by another clock", Self.swapped(sources, "ReplyClockReading = flow.clock()", "ReplyClockReading = zzNow()")),
            ("a second statement in the tail sink", Self.swapped(sources, "in queue.async { flow?.tailed(", "in zz(tail); queue.async { flow?.tailed(")),
            // #429: a hand-over that waits, for a refusal alone.
            ("a tail sink that waits for a refusal", Self.swapped(sources, "in queue.async { flow?.tailed(link, episode, why, label: label, tail: tail) }",
                                                                 "in if why != nil { queue.sync { flow?.tailed(link, episode, why, label: label, tail: tail) } } else { queue.async {} }")),
            ("a status sink on another queue", Self.swapped(sources, "{ slot, code, reply in queue.async {", "{ slot, code, reply in DispatchQueue.global().async {")),
            // #395: the rounds.
            ("the rounds with a stopped fact of their own", Self.swapped(sources, "queue: queue, clock: ReplyClock.now, isStopped: stop.isStopped, audit",
                                                                        "queue: queue, clock: ReplyClock.now, isStopped: { false }, audit")),
            ("the rounds left out of the flow", Self.swapped(sources, "desk: desk, rounds: rounds, queue", "desk: desk, rounds: zzRounds, queue")),
            ("the host left out of the offers' doors", Self.swapped(sources, "        doors.host = host\n", "")),
            ("the start with no closure of no pairing", Self.swapped(sources, "makeHost(Self.unpairedSink(controller: self), Self", "makeHost({}, Self")),
            // AMENDED (#425, deliberate): over the line as it is now (was: the
            // class alone).
            ("a class of refusals of the host's own", Self.swapped(sources, Self.refusedLine, "unpaired()")),
            ("a refusal of the key told as no pairing", Self.swapped(sources, Self.refusedLine,
                                                                    "if Self.saysUnpaired($0) || Self.refusalReport($0) != nil { unpaired() }")),
            ("a refusal of the key told to nobody", Self.swapped(sources, Self.refusedLine, "if Self.saysUnpaired($0) { unpaired() }")),
            ("a default arm in the reading of the refusals", Self.swapped(sources, "        case .signatureRefused: .notSigned\n", "        default: .notSigned\n")),
            ("an unreadable key told as one that did not sign", Self.swapped(sources, "        case .unreadable: nil\n", "        case .unreadable: .notSigned\n")),
            // #425: what became of an offer: its hand-over, the reading of
            // the flow's codes, and the line's two functions.
            ("a hand-over of a report that waits", Self.swapped(sources, "report in Task { @MainActor in controller?.run(.offered(report)) } }",
                                                                "report in DispatchQueue.main.sync { controller?.run(.offered(report)) } }")),
            ("a hand-over of a report that raises another event", Self.swapped(sources, "controller?.run(.offered(report))", "controller?.run(.switchedOff)")),
            ("a default arm in the reading of the flow's codes", Self.swapped(sources, "        case .nameTaken: nil\n", "        default: nil\n")),
            ("the flow's code told to nobody", Self.swapped(sources, "if let report = Self.offerReport($0) { offered(report) }", "")),
            ("the flow's code told as no pairing", Self.swapped(sources, "if let report = Self.offerReport($0) { offered(report) }",
                                                                "if Self.offerReport($0) != nil { unpaired() }")),
            ("a default arm in the line", Host.mutate(sources, "MenuStateModel.swift") {
                $0.replacingOccurrences(of: "case .sessions: PanelLine(text: repliesSessionsText", with: "default: PanelLine(text: repliesSessionsText") }),
            ("a default arm in the line's twin", Host.mutate(sources, "MenuStateModel.swift") {
                $0.replacingOccurrences(of: "case .sessions: PanelLine(text: repliesSessionsPanelText", with: "default: PanelLine(text: repliesSessionsPanelText") }),
            ("the panel given the words under the switch", Host.mutate(sources, "MenuStateModel.swift") {
                $0.replacingOccurrences(of: "repliesSessionsPanelText, severity", with: "repliesSessionsText, severity") }),
            ("an armed file that could not be made logged alone", Self.swapped(sources, "audit(.armedFileNotMade); run(.armedFileNotMade)",
                                                                               "audit(.armedFileNotMade)")),
            ("the line shown as a calm fact", Host.mutate(sources, "MenuStateModel.swift") {
                $0.replacingOccurrences(of: Self.troubleArm, with: "case .iCloud: PanelLine(text: repliesICloudText, severity: .info)") }),
            // #388: the launch member and the factory's parts.
            ("a sweep where the build does not reach iCloud", Self.swapped(sources, "        guard reachable else { return }\n        sweepRecords()\n", "        sweepRecords()\n")),
            ("a signer built in the factory", Self.swapped(sources, "        let controller = RepliesController(\n",
                                                          "        let signer = MacSigner(keys: keys, enclave: zzEnclave)\n        let controller = RepliesController(\n")),
            ("the names handed over as something else", Self.swapped(sources, "stored: Self.storedRecordNames(defaults, domain: domain)", "stored: zzStored")),
            // #388: a refused signature's class and what it runs.
            ("a default arm in the class of refusals", Self.swapped(sources, "        case .signatureRefused: false\n", "        default: false\n")),
            ("an arm moved into the class", Self.swapped(sources, "        case .unreadable: false\n", "        case .unreadable: true\n")),
            ("the hand-over taking a reading", Self.swapped(sources, "        { [weak controller] in Task { @MainActor in controller?.run(.slotRead(false)) } }\n",
                                                            "        { [weak controller] in Task { @MainActor in controller?.run(.slotRead(zzPaired)) } }\n")),
        ]
        let controls: [(String, Sources)] = [
            ("whitespace and comments", Self.swapped(sources, "        host?.kill(cause)\n", "        // the host's own stop\n        host?.kill(  cause  )\n"
                .replacingOccurrences(of: "(  cause  )", with: "(cause)"))),
        ]
        Host.expectCanaries(sources, Self.roadFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 4. One controller

    /// Where the four targets build the controller: its factory alone.
    static let controllerSites: [String: [String: Int]] = [switchFile: [buildLine: 1]]

    /// `sources`: `uncutPathSources()`.
    static func controllerFailures(_ sources: Sources) -> [String] {
        Host.sites(sources, RecordPath.constructionPattern("RepliesController") + "|" + RecordPath.indirectConstructionPattern("RepliesController"),
                   controllerSites, "the Replies controller is built at its one pinned site, however spelled")
    }

    @Test func theControllerIsBuiltAtItsPinnedSiteAlone() throws {
        let sources = try RecordPath.uncutPathSources()
        let canaries: [(String, Sources)] = [
            ("a controller built in the app", Host.appended(sources, "NapCatApp.swift", "\nlet zz = RepliesController(armedFile: p)")),
            ("an initializer named", Host.appended(sources, "MenuStateModel.swift", "\nlet zz = RepliesController.init(armedFile: p)")),
            ("an alias", Host.appended(sources, "MenuStateModel.swift", "\ntypealias ZZ = RepliesController")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain it", Host.appended(sources, "MenuStateModel.swift", "\nlet repliesControllerCount = 0, zzRepliesController = 1")),
        ]
        Host.expectCanaries(sources, Self.controllerFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 5. The armed file

    static let nameLine = #"static let name = "napcat-reply-armed""#
    /// AMENDED (the reply link's helper, deliberate): the name also ends the
    /// helper's own constant for the file's place, on its one line, by path.
    /// `RepliesControllerTests` keeps the two places equal.
    static let linkPlaceLine = #"public static let armedFileRelativePath = SeamPaths.directoryRelativePath + "/napcat-reply-armed""#
    static let nameSites: [String: [String: Int]] = [switchFile: [nameLine: 1], LinkStructureTests.pathsPath: [linkPlaceLine: 1]]
    static let removalLine = "RepliesArmedFile.remove(at: armedFile)"
    // AMENDED (#425, deliberate): and tells the policy so (was: logs it alone).
    static let makeLine = "if !RepliesArmedFile.make(at: armedFile) { audit(.armedFileNotMade); run(.armedFileNotMade) }"
    /// The type's lines: its declaration, its removal on three (the trip
    /// sink, the off funnel and the controller's construction, which is
    /// launch), its making on one.
    static let armedTypeSites: [String: [String: Int]] = [switchFile: ["enum RepliesArmedFile {": 1, removalLine: 3, makeLine: 1,
                                                                        armedPathLine: 1]]
    /// The path's lines in the controller.
    static let armedPathSites: [String: Int] = [
        "private let armedFile: String": 1, "self.armedFile = armedFile": 2, removalLine: 3, makeLine: 1, startLine: 2, armedPathLine: 1,
        "init(armedFile: String, reachable: Bool, readSwitch: @escaping () -> StoredReplies,": 1,
        "nonisolated static func haltSink(armedFile: String, controller: RepliesController) -> @Sendable (ReplyLinkHost.Halt) -> Void {": 1,
    ]

    /// `sources`: `uncutPathSources()`.
    static func armedFailures(_ sources: Sources) -> [String] {
        Host.sites(sources, #"(?i)napcat-reply-armed"#, nameSites, "the armed file's name stands on one line of the app and on the link helper's one")
            + Host.sites(sources, #"\bRepliesArmedFile\b"#, armedTypeSites, "the armed file is made on one line and removed on three, and nothing reads it")
            + Host.sites(sources, #"\barmedFile\b"#, [switchFile: armedPathSites], "the armed file's path is held by the controller and handed to its making and removal alone")
            + Host.sites(sources.filter { $0.name == switchFile }, #"\b(?:contentsOf\w*|FileManager|FileHandle|Data|InputStream|fopen|read|pread|stat|lstat|access|fstat)\s*[(.]"#,
                         [switchFile: ["if case .paired = keys.read() { answer(true) } else { answer(false) }": 1]],
                         "the controller reads no file")
    }

    @Test func theArmedFileIsMadeOnceRemovedAtThreeLinesAndNeverRead() throws {
        let sources = try RecordPath.uncutPathSources()
        let launch: String = "        self.audit = audit\n        RepliesArmedFile.remove(at: armedFile)\n"
        let funnel: String = "        host?.kill(cause)\n"
        let canaries: [(String, Sources)] = [
            ("a stale file kept at launch", Self.swapped(sources, launch, "        self.audit = audit\n")),
            ("a second making", Self.swapped(sources, funnel, funnel + "        _ = RepliesArmedFile.make(at: armedFile)\n")),
            ("the name spelled again", Host.appended(sources, "NapCatApp.swift", "\nlet zz = \"napcat-reply-armed\"")),
            ("the name in another target", Host.appended(sources, "Sources/NapCatSeam/SeamSocket.swift", "\nlet zz = \"/NapCat-Reply-Armed\"")),
            // The link helper's one line, as it is, once, in its own file.
            ("the name spelled again beside the link's line", Host.appended(sources, LinkStructureTests.pathsPath, "\nlet zz = \"napcat-reply-armed\"")),
            ("the link's line said twice", Host.appended(sources, LinkStructureTests.pathsPath, "\nenum ZZ {\n    " + Self.linkPlaceLine + "\n}")),
            ("the link's line in its shell", Host.appended(sources, LinkStructureTests.shellPath, "\nenum ZZ {\n    " + Self.linkPlaceLine + "\n}")),
            ("the link's line naming another place", Host.mutate(sources, LinkStructureTests.pathsPath) {
                $0.replacingOccurrences(of: "SeamPaths.directoryRelativePath + \"/napcat-reply-armed\"", with: "\"Library/napcat-reply-armed\"") }),
            ("the file read", Self.swapped(sources, funnel, funnel + "        guard FileManager.default.fileExists(atPath: armedFile) else { return }\n")),
            ("the file read by a call", Self.swapped(sources, funnel, funnel + "        _ = access(zzPath, F_OK)\n")),
            ("the path handed out", Host.appended(sources, Self.switchFile, "\nextension RepliesController { var zz: String { armedFile } }")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Host.appended(sources, Self.switchFile, "\nenum ZZ { static let armedFileCount = 0, zzRepliesArmedFile = 1 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never read napcat-reply-armed"))),
        ]
        Host.expectCanaries(sources, Self.armedFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 6. The link queue never waits on the main actor

    static let mainPattern: String = #"\bMainActor\b|\bDispatchQueue\s*\.\s*main\b|\.\s*main\b|\bRunLoop\b|\bOperationQueue\b|\bCFRunLoop\w*|\bdispatchMain\b"#
        + #"|\bperformSelector\w*|\bTask\b|\bThread\b"#

    /// `sources`: `uncutPathSources()`.
    static func mainFailures(_ sources: Sources) -> [String] {
        Host.hostSites(sources, mainPattern, [:], "the host names neither the main queue nor the main actor")
            + Host.sites(sources.filter { $0.name == switchFile }, #"\.\s*sync\b|\bDispatchSemaphore\b|\bDispatchGroup\b|\.\s*wait\b|\bassumeIsolated\b"#, [:],
                         "the controller waits on no queue by name: only the host's two doors wait")
    }

    @Test func theLinkQueueNeverWaitsOnTheMainActor() throws {
        let sources = try RecordPath.uncutPathSources()
        let stop: String = "        running = false\n"
        #expect(RecordPath.text(Host.hostFile, in: sources).contains(stop), "vacuity: the canaries' anchor")
        let canaries: [(String, Sources)] = [
            ("the main queue in the host's stop", Host.host(sources, stop, stop + "        DispatchQueue.main.sync {}\n")),
            ("the main actor in the host's stop", Host.host(sources, stop, stop + "        Task { @MainActor in }\n")),
            ("a wait in the controller", Self.swapped(sources, "        host?.kill(cause)\n", "        host?.kill(cause)\n        DispatchQueue.main.sync {}\n")),
            ("a semaphore in the controller", Host.appended(sources, Self.switchFile, "\nlet zz = DispatchSemaphore(value: 0)")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Host.appended(sources, Host.hostFile, "\nenum ZZ { static let mainCount = 0, tasks = 1, threads = 2 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never DispatchQueue.main, never @MainActor"))),
        ]
        Host.expectCanaries(sources, Self.mainFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 7. Closed codes

    static let endedCode = #"case .ended(let cause): "replies.ended.\(cause.rawValue)""#
    static let keptCode = #"case .recordsDeleted(let stillKept): "replies.records.deleted.stillKept.\(stillKept)""#

    /// #395: a round's own closed code, as each part's own.
    static let roundCode = "case .offerRound(let line): line.code"

    /// `sources`: `uncutPathSources()`.
    static func logFailures(_ sources: Sources) -> [String] {
        let files: Sources = sources.filter { $0.name == switchFile || $0.name == policyFile }
        return Host.sites(files, #"\bLogger\b"#, [switchFile: [Host.loggerLine: 1]], "the Replies files have one logger")
            + Host.sites(files, Host.printerPattern, [switchFile: [Host.logLine: 1]], "the controller logs on one line and prints nothing")
            + Host.sites(files, #"\\\("#, [switchFile: [Host.logLine: 1, endedCode: 1, keptCode: 1]],
                         // AMENDED (#388, deliberate): and that number (was: the first two).
                         "a closed code, a cause's code and how many slots are still kept are all the Replies files interpolate")
            // AMENDED (#395, deliberate): the rounds' one code joins: named
            // where it is declared, spelled and written (was: no such code).
            + Host.sites(files, #"\bofferRound\b"#, [switchFile: ["case offerRound(ReplyRoundLine)": 1, roundCode: 1, roundsLine: 1]],
                         "a line of the rounds is that part's own closed code, written on one line")
    }

    @Test func theControllerLogsClosedCodes() throws {
        let sources = try RecordPath.uncutPathSources()
        let canaries: [(String, Sources)] = [
            ("what the host told logged again", Self.swapped(sources, "        run(.halted(halt))\n",
                                                             "        RepliesLog.zz.notice(\"\\(String(describing: halt), privacy: .public)\")\n        run(.halted(halt))\n")),
            ("a print", Self.swapped(sources, "        host?.kill(cause)\n", "        host?.kill(cause)\n        print(cause)\n")),
            ("a slot in the deletion's line", Self.swapped(sources, "stillKept.\\(stillKept)\"", "stillKept.\\(stillKept).\\(zzSlot)\"")),
            ("a value beside the rounds' code", Self.swapped(sources, Self.roundCode, "case .offerRound(let line): line.code + zzSlot")),
            ("a second logger", Host.appended(sources, Self.policyFile, "\nlet zz = Logger(subsystem: \"zz\", category: \"zz\")")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Host.appended(sources, Self.switchFile, "\nenum ZZ { static let printed = 0, loggers = 1 }")),
        ]
        Host.expectCanaries(sources, Self.logFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 8. The stop and the stored switch

    static let clearedCall = "replies?.stopCleared(asked: asked.contains(.replies))"
    /// Every line that names what joins the two switches, the stored
    /// switch's key, and the kept note's.
    static let stopSites: [(pattern: String, allowed: [String: [String: Int]], rule: String)] = [
        (#"\brearmForReplies\b"#, [toggleFile: ["func rearmForReplies() {": 1], switchFile: [askLine: 1]],
         "the Replies switch asks for the re-arm at one line"),
        (#"\baskRearm\b"#, [switchFile: [
            "private let askRearm: () -> Void": 1, "self.askRearm = askRearm": 2, askLine: 1,
            "stopInForce: @escaping () -> Bool, askRearm: @escaping () -> Void, dropRearm: @escaping () -> Void,": 1,
            "askRearm()": 1, "case .askRearm:": 1],
                             policyFile: ["case askRearm": 1, "return stopped ? underStop() + [.askRearm] : []": 1]],
         "the re-arm is asked for by the owner's switch-on with a stop in force alone"),
        (#"\bstopCleared\b"#, [toggleFile: [clearedCall: 1], switchFile: ["func stopCleared(asked: Bool) {": 1]],
         "Replies hear of a cleared stop from the re-arm's last step alone"),
        (#"\bremoteStopArrived\b"#, [toggleFile: ["replies?.remoteStopArrived()": 1], switchFile: ["func remoteStopArrived() {": 1]],
         "Replies hear of a stop from the stop's one act alone"),
        (#"\baskers\b"#, [toggleFile: [
            "private var askers: Askers = [] {": 1, "didSet { if state.rearming, askers != oldValue { changeHandler?() } }": 1,
            "var rearming: Bool { state.rearming && askers.contains(.approvals) }": 1,
            "var rearmingReplies: Bool { state.rearming && askers.contains(.replies) }": 1, "askers.insert(.approvals)": 1,
            "askers.insert(.replies)": 1, "if !state.rearming { askers = [] }": 1, "let asked = askers": 1]],
         "who asked is noted by each switch's own on, and forgotten once no re-arm is out"),
        (#"\bremoteApprovalsRepliesEnabled\b"#, [
            "DefaultsKeys.swift": [#"static let remoteApprovalsRepliesEnabled = "remoteApprovalsRepliesEnabled""#: 2],
            gateFile: [stopWriteLine: 1],
            switchFile: [keyWriteLine: 1, PairingStructureTests.repliesReadLine: 1,
                         "searched: defaults.object(forKey: DefaultsKey.remoteApprovalsRepliesEnabled))": 1]],
         "the stored switch is written by its controller and the stop's own write, and read by its one reader"),
        // #394: the kept note.
        (#"\bremoteApprovalsRepliesOffNote\b"#, [
            "DefaultsKeys.swift": [#"static let remoteApprovalsRepliesOffNote = "remoteApprovalsRepliesOffNote""#: 2],
            switchFile: [noteReadLine: 1, noteWriteLine: 1, noteClearLine: 1]],
         "the kept note's key is named on its declaration, its one read, its one write and its one removal alone"),
        (#"\bstoredNote\b"#, [switchFile: [noteReaderHead: 1, noteReaderLine: 1]], "the kept note has one reader, handed over by the factory alone"),
        (#"\breadNote\b"#, [switchFile: [
            "private let readNote: () -> StoredRepliesNote": 1, "self.readNote = readNote": 2, noteReaderLine: 1,
            "writeSwitch: @escaping (Bool) -> Void, readNote: @escaping () -> StoredRepliesNote,": 1,
            noteLaunchLine: 1, noteReadBackLine: 1, noteGoneLine: 1]],
         "the kept note is read at launch, once, and by the two read-backs"),
        (#"\bnoteKept\b"#, [switchFile: [noteAppliedLine: 1], policyFile: ["case noteKept(RepliesNote)": 1, "case .noteKept(let kept):": 1]],
         "the kept note reaches the state on the launch's one line"),
        (#"\b(?:writeNote|clearNote|storeNote)\b"#, [
            switchFile: [
                "private let writeNote: (RepliesNote) -> Void": 1, "private let clearNote: () -> Void": 1,
                "writeNote: @escaping (RepliesNote) -> Void, clearNote: @escaping () -> Void,": 2,
                "self.writeNote = writeNote": 2, "self.clearNote = clearNote": 2, noteWriteLine: 1, noteClearLine: 1,
                "case .storeNote(let note):": 1, "writeNote(note)": 1, "case .clearNote:": 1, "clearNote()": 1],
            policyFile: [
                "case storeNote(RepliesNote)": 1, "case clearNote": 1, "return [keepOff(.repliesOff), .storeNote(told), .storeOff]": 1,
                "return reachable ? [.clearNote] + effects : effects + [.clearNote]": 2]],
         "the note is kept by the host's own off and removed by the owner's confirmed on, each on one line of the policy"),
    ]

    /// `sources`: `uncutPathSources()`.
    static func stopFailures(_ sources: Sources) -> [String] {
        RecordPath.unique(stopSites.flatMap { Host.sites(sources, $0.pattern, $0.allowed, $0.rule) })
    }

    @Test func theStopAndTheStoredSwitchStayAtTheirLines() throws {
        let sources = try RecordPath.uncutPathSources()
        let app = "NapCatApp.swift"
        let canaries: [(String, Sources)] = [
            ("the re-arm asked for by a refresh", Host.mutate(sources, "MenuStateModel.swift") { $0 + "\nfunc zz(_ c: RemoteApprovalsController) { c.rearmForReplies() }" }),
            ("the re-arm asked for by a stored on", Self.swapped(sources, "        run(.stored(readSwitch().readsOn))\n",
                                                                "        run(.stored(readSwitch().readsOn))\n        askRearm()\n")),
            ("a stop reported cleared at launch", Host.appended(sources, app, "\nfunc zz(_ c: RepliesController) { c.stopCleared(asked: true) }")),
            ("Replies asked for by the approvals switch", Host.mutate(sources, Self.toggleFile) {
                $0.replacingOccurrences(of: "        askers.insert(.approvals)\n", with: "        askers = [.approvals, .replies]\n") }),
            ("the stored switch written elsewhere", Host.appended(sources, app, "\nfunc zz(d: User" + "Defaults) { d.set(true, forKey: DefaultsKey.remoteApprovalsRepliesEnabled) }")),
            ("the key by its text", Host.appended(sources, app, "\nlet zz = \"remoteApprovalsRepliesEnabled\"")),
            ("the kept note written elsewhere", Host.appended(sources, app, "\nfunc zz(d: User" + "Defaults) { d.set(zz, forKey: DefaultsKey.remoteApprovalsRepliesOffNote) }")),
            ("the kept note read elsewhere", Host.appended(sources, "MenuStateModel.swift",
                                                           "\nfunc zz(d: User" + "Defaults) -> Any? { d.object(forKey: DefaultsKey.remoteApprovalsRepliesOffNote) }")),
            ("the kept note's key by its text", Host.appended(sources, app, "\nlet zz = \"remoteApprovalsRepliesOffNote\"")),
            ("the kept note read through the search list", Self.swapped(
                sources, "defaults.persistentDomain(forName: domain)?[DefaultsKey.remoteApprovalsRepliesOffNote]",
                "defaults.object(forKey: DefaultsKey.remoteApprovalsRepliesOffNote)")),
            ("a second reader of the kept note", Host.appended(sources, app, "\nfunc zz(d: User" + "Defaults) -> Bool { RepliesController.storedNote(d, domain: n).isGone }")),
            ("the kept note applied at every opening", Self.swapped(sources, "        run(.stored(readSwitch().readsOn))\n",
                                                                     "        if let note = readNote().note { run(.noteKept(note)) }\n        run(.stored(readSwitch().readsOn))\n")),
            ("a kept note told by the app", Host.appended(sources, app, "\nlet zz = RepliesEvent.noteKept(.command)")),
            ("the kept note removed by every stored off", Self.swapped(sources, "        writeSwitch(false)\n", "        writeSwitch(false)\n        clearNote()\n")),
            ("the kept note's declaration gone", Host.mutate(sources, "DefaultsKeys.swift") {
                $0.replacingOccurrences(of: "static let remoteApprovalsRepliesOffNote = \"remoteApprovalsRepliesOffNote\"", with: "") }),
            ("the stop's write without the Replies switch", Host.mutate(sources, Self.gateFile) { $0.replacingOccurrences(of: Self.stopWriteLine, with: "") }),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Host.appended(sources, Self.toggleFile, "\nenum ZZ { static let askersCount = 0, zzaskRearm = 1, readNotes = 2, zzstoredNote = 3 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never rearmForReplies(), never stopCleared(asked:), never readNote()"))),
        ]
        Host.expectCanaries(sources, Self.stopFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 9. The app's calls

    /// Every call on a Replies controller in the app, by file; the pane's
    /// own values named `replies` stand with them. A code or a queue's label
    /// spelled `replies.` is a text.
    static let callSites: [String: [String: Int]] = [
        // AMENDED (#388, deliberate): and the launch's deletion (was: two calls).
        "NapCatApp.swift": [launchCall: 1, "replies?.reconcile()": 1, "replies?.shutdown()": 1],
        "PairingController.swift": [PairingStructureTests.killSwitchLine: 1, PairingStructureTests.commitHooksLine: 2],
        toggleFile: [clearedCall: 1, "replies?.remoteStopArrived()": 1],
        "MenuContentView.swift": ["replies?.setChangeHandler { [weak self] in": 1, "replies?.reconcile()": 2],
        // AMENDED (#425, deliberate): and why offers do not get through (was:
        // the phase and the note).
        "MenuStateModel.swift": ["repliesPhase = replies?.phase ?? .off": 1, "repliesNote = replies?.note": 1, "repliesTrouble = replies?.trouble": 1,
                                 "replies?.setReplies(enabled)": 1],
        "SettingsContent.swift": [
            "let status: [PanelLine] = replies.isOn || replies.status.severity != .nominal ? [replies.status] : []": 3,
            ".replies(isOn: replies.isOn, lines: status + [replies.note].compactMap { $0 }, hint: repliesHint),": 2],
    ]
    static let launchCall = "replies?.deleteRememberedRecords()"
    static let factoryCall = "let replies = RepliesController.make"
        + "IfEnabled(remoteApprovals: approvals, keys: keys, defaults: defaults)"
    /// The launch's deletion comes right after the approvals' own, and before
    /// the first call that can start a host.
    static func launchOrderFailures(_ sources: Sources) -> [String] {
        let app: String = RecordPath.text("NapCatApp.swift", in: sources)
        let passes: String = "        approvals?.withdrawRememberedPrompts()\n        " + launchCall + "\n"
        guard let deletion = app.range(of: passes), let start = app.range(of: "replies?.reconcile()") else {
            return ["the launch's deletion does not stand right after the approvals' pass"]
        }
        return deletion.upperBound <= start.lowerBound ? [] : ["the launch's deletion comes after the stored switch's reading"]
    }

    /// `sources`: `uncutPathSources()`.
    static func callFailures(_ sources: Sources) -> [String] {
        launchOrderFailures(sources) + Host.sites(sources, #"(?<!["\.])\breplies\s*[?!]?\s*\.\s*\w+"#, callSites, "each call on the Replies controller stands on its line")
            + Host.sites(sources, #"\bRepliesController\s*\.\s*make\w+"#, ["NapCatApp.swift": [factoryCall: 1]],
                         "the app's wiring alone calls the Replies factory")
            + Host.sites(sources, #"\bsetReplies(?:Enabled)?\b"#, [
                "MenuStateModel.swift": ["func setRepliesEnabled(_ enabled: Bool) {": 1, "replies?.setReplies(enabled)": 1],
                "SettingsPanes.swift": ["set: { model.setRepliesEnabled($0) }": 1], switchFile: ["func setReplies(_ on: Bool) {": 1],
            ], "the owner's switch in Settings alone turns Replies on or off")
    }

    @Test func theAppsCallsStandOnTheirLines() throws {
        let sources = try RecordPath.uncutPathSources()
        let app = "NapCatApp.swift"
        let canaries: [(String, Sources)] = [
            ("a quit without the kill", Host.mutate(sources, app) { $0.replacingOccurrences(of: "        replies?.shutdown()\n", with: "") }),
            ("Replies turned on at launch", Host.mutate(sources, app) {
                $0.replacingOccurrences(of: "        replies?.reconcile()\n", with: "        replies?.reconcile()\n        replies?.setReplies(true)\n") }),
            ("the launch's deletion after the switch's reading", Host.mutate(sources, app) {
                $0.replacingOccurrences(of: "        replies?.deleteRememberedRecords()\n", with: "")
                    .replacingOccurrences(of: "        replies?.reconcile()\n", with: "        replies?.reconcile()\n        replies?.deleteRememberedRecords()\n") }),
            ("a second deletion", Host.appended(sources, app, "\nfunc zz(_ replies: RepliesController?) { replies?.deleteRememberedRecords() }")),
            ("Replies turned on by the menu", Host.appended(sources, "MenuContentView.swift", "\nfunc zz(_ m: MenuStateModel) { m.setRepliesEnabled(true) }")),
            ("a second factory call", Host.appended(sources, "MenuStateModel.swift", "\nlet zz = RepliesController.make" + "IfEnabled(remoteApprovals: a, keys: k, defaults: d)")),
            ("a stop told by the menu", Host.appended(sources, "MenuContentView.swift", "\nextension MenuContentView { func zz() { replies?.remoteStopArrived() } }")),
            ("Unpair without Replies", Host.mutate(sources, "PairingController.swift") { $0.replacingOccurrences(of: "replies?.unpaired(); ", with: "") }),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the words", Host.appended(sources, app, "\nenum ZZ { static let repliesCount = 0, zzreplies = 1 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never replies?.setReplies(true)"))),
        ]
        Host.expectCanaries(sources, Self.callFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 11. The reading of the pairing

    static let slotReadLine = "run(.slotRead(paired))"
    static let unpairedLine = "{ [weak controller] in Task { @MainActor in controller?.run(.slotRead(false)) } }"
    /// Every line that names the event: the two that raise it, and the
    /// policy's own.
    static let readingSites: [String: [String: Int]] = [
        switchFile: [slotReadLine: 1, unpairedLine: 1],
        policyFile: ["case slotRead(Bool)": 1, "case .stored where stopped, .switchedOn where stopped, .slotRead where stopped, .started where stopped:": 1,
                     "case .slotRead(let paired):": 1, "return slotRead(paired, reachable: reachable)": 1,
                     "private mutating func slotRead(_ paired: Bool, reachable: Bool) -> [RepliesEffect] {": 1],
    ]

    /// `sources`: `uncutPathSources()`.
    static func readingFailures(_ sources: Sources) -> [String] {
        Host.sites(sources, #"\bslotRead\b"#, readingSites, "the policy is told of the pairing by the slot's reading and by the one closure that says it is gone")
    }

    @Test func theReadingOfThePairingIsToldAtTwoLines() throws {
        let sources = try RecordPath.uncutPathSources()
        let canaries: [(String, Sources)] = [
            ("a third line", Self.swapped(sources, "        host?.kill(cause)\n", "        host?.kill(cause)\n        run(.slotRead(true))\n")),
            ("the closure telling a pairing", Self.swapped(sources, "run(.slotRead(false))", "run(.slotRead(true))")),
            ("told by the app", Host.appended(sources, "NapCatApp.swift", "\nlet zz = RepliesEvent.slotRead(false)")),
        ]
        let controls: [(String, Sources)] = [
            ("names that only contain the word", Host.appended(sources, Self.switchFile, "\nenum ZZ { static let slotReads = 0, zzslotRead = 1 }"
                + LidGuardStructureTests.wholeLineCommentsRemoved("\n/// never run(.slotRead(true))"))),
        ]
        Host.expectCanaries(sources, Self.readingFailures, canaries: canaries, controls: controls)
    }

    // MARK: - 10. The test files that touch nothing live

    @Test func theSwitchsTestFilesJoinTheNothingLiveList() {
        for file in ["RepliesPolicyTests.swift", "RepliesControllerTests.swift", "RepliesStructureTests.swift", "RepliesPairingTests.swift",
                     "RepliesStopTests.swift", "RepliesPresentationTests.swift"] {
            #expect(RemoteApprovalsStructureTests.s2TestFiles.contains(file), "\(file) is read by the approvals toggle's list")
        }
    }
}
