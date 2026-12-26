// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat
@testable import NapCatWire

/// The session alerts wired as in the app but for the edges: the real lid
/// guard (the switch, the topic, the hook's flag) and the real reader over
/// marker files in a TEMP folder; the topic store, the defaults, the watcher,
/// the timers and the sender are fakes. Nothing reads or writes the real
/// marker folder, defaults or keychain, and nothing is published.
@MainActor
final class ProjectNamesHarness {
    static let t0 = 1_800_000_000
    static let topic = "napcat-test-8f3k2p"
    nonisolated static let ids = (1...4).map { "a420000\($0)-0000-4abc-8def-00000000000\($0)" }

    let root: URL
    let dir: URL
    let defaults = ScratchDefaults()
    let topicStore: FakeTopicStore
    let scheduler = ManualScheduler()
    let factory = WatcherFactory()
    let clock = NowBox(Double(t0))
    let sender: MessageSender
    let lid: LidGuardController
    let connectivity: ConnectivitySimulator?
    let store: MarkerDirectoryStore
    private(set) var controller: FinishAlertController!
    /// Every session a project file was asked for, in order.
    private(set) var reads: [String] = []

    /// `folder` false: the marker folder is not there yet.
    init(names: Bool, sender: MessageSender, topicStore: FakeTopicStore = FakeTopicStore(topic), folder: Bool = true,
         connectivity: ConnectivitySimulator? = nil) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("napcat-project-names-\(UUID().uuidString)")
        dir = root.appendingPathComponent("claude-busy")
        try FileManager.default.createDirectory(at: folder ? dir : root, withIntermediateDirectories: true)
        self.sender = sender
        self.topicStore = topicStore
        self.connectivity = connectivity
        defaults.set(true, forKey: DefaultsKey.claudeFinishAlertEnabled)
        defaults.set(Double(Self.t0), forKey: DefaultsKey.lidGuardPrimedAt)
        if names { defaults.set(true, forKey: DefaultsKey.alertProjectNamesEnabled) }
        lid = Self.makeLid(defaults, topicStore, sender, dir)
        store = MarkerDirectoryStore(root: dir, installedHookURL: root.appendingPathComponent("no-hook"))
        let store = self.store, factory = self.factory, clock = self.clock
        controller = FinishAlertController(
            store: store, markerDirURL: dir, config: lid, sender: sender, makeWatcher: { factory.make($0) },
            scheduler: scheduler, now: { clock.value }, connectivity: connectivity,
            projectName: { [weak self] id in
                self?.reads.append(id)
                return store.projectName(sessionID: id)
            })
    }

    static func makeLid(_ defaults: ScratchDefaults, _ topicStore: FakeTopicStore, _ sender: MessageSender,
                        _ dir: URL) -> LidGuardController {
        LidGuardController(defaults: defaults, domain: defaults.suite, topicStore: topicStore,
                           sleepSource: RecordingSystemSleepSource(), sender: sender,
                           stayAwakeMirror: ObservedStayAwakeMirror(), busyProvider: { nil }, markerDirURL: dir)
    }

    func cleanup() {
        defaults.discard()
        try? FileManager.default.removeItem(at: root)
    }

    var flag: URL { dir.appendingPathComponent(ClaudeBusyConstants.projectNamesFlagName) }
    var flagThere: Bool { FileManager.default.fileExists(atPath: flag.path) }
    func projectFile(_ id: String) -> URL { dir.appendingPathComponent(id + ClaudeBusyConstants.projectFileSuffix) }

    /// A marker as the hook writes one, 10 minutes into its run, with the
    /// session's project file placed first when `project` is given.
    func put(_ id: String, project: String? = nil, event: String = ClaudeBusyConstants.setEvent, age: Int = 600) {
        if let project { keep(id, project) }
        let start = Self.t0 - age
        let line = "v1 ts=\(start) event=\(event) pid=1 src=unknown ep=\(start)\n"
        FileManager.default.createFile(atPath: dir.appendingPathComponent(id).path, contents: Data(line.utf8))
    }

    func keep(_ id: String, _ project: String) {
        FileManager.default.createFile(atPath: projectFile(id).path, contents: Data(project.utf8))
    }

    /// The marker goes, as at the end of a turn; the project file stays.
    func finish(_ id: String) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(id)) }

    var kinds: [LidGuardMessageKind] {
        ((sender as? RecordingMessageSender)?.sends ?? (sender as? DeferredMessageSender)?.sends ?? []).map(\.kind)
    }
    /// The name each sent alert carries, nil for one that carries none.
    var names: [String?] { kinds.map { $0.project?.text } }

    /// The watcher reports a change, the debounce fires, and every hop lands.
    func settle() async {
        factory.latest?.deliver(.contentsChanged)
        await drainMain()
        scheduler.pending(delay: FinishAlertTuning.debounceSeconds).last?.fire()
        await drainMain()
    }

    /// Fires whatever waits `delay` seconds.
    func fire(after delay: TimeInterval) async {
        clock.value += delay
        for work in scheduler.pending(delay: delay) { work.fire() }
        await drainMain()
    }
}

@MainActor
struct AlertProjectNamesTests {
    typealias H = ProjectNamesHarness
    typealias Kind = LidGuardMessageKind
    static let waiting = ClaudeBusyConstants.waitingEventToken

    private func withNames(_ names: Bool = true, sender: MessageSender = RecordingMessageSender(),
                           topicStore: FakeTopicStore = FakeTopicStore(H.topic), folder: Bool = true,
                           connectivity: ConnectivitySimulator? = nil, _ body: (H) async throws -> Void) async throws {
        let harness = try H(names: names, sender: sender, topicStore: topicStore, folder: folder, connectivity: connectivity)
        defer { harness.cleanup() }
        try await body(harness)
    }

    // MARK: Off

    /// Switched off, the default: a project file that is there is never
    /// opened, and each alert is the one it was, whatever the files hold.
    @Test func offNoProjectFileIsOpenedAndNoAlertIsNamed() async throws {
        try await withNames(false) { h in
            FileManager.default.createFile(atPath: h.flag.path, contents: nil)
            h.put(H.ids[0], project: "garden")
            h.controller.reconcile()
            h.put(H.ids[1], project: "garden")
            await h.settle()
            h.put(H.ids[1], project: "garden", event: Self.waiting)
            await h.settle()
            h.finish(H.ids[0])
            await h.settle()
            await h.fire(after: 30)
            #expect(h.reads.isEmpty, "no project file is opened")
            #expect(h.kinds == [Kind.needsAttention(minutes: 10, stillWorking: 1),
                                Kind.sessionFinished(minutes: 10, folded: 1, stillWorking: 1)])
            #expect(!h.flagThere, "and a flag that was there is gone")
            #expect(FileManager.default.fileExists(atPath: h.projectFile(H.ids[0]).path), "the hook's files are the hook's to remove")
        }
    }

    // MARK: On

    @Test func onEachKindOfSessionAlertNamesItsProject() async throws {
        try await withNames { h in
            h.put(H.ids[0], project: "garden")
            h.put(H.ids[1], project: "orchard")
            h.controller.reconcile()
            h.put(H.ids[1], event: ClaudeBusyConstants.waitingQuestionEventToken)
            await h.settle()
            h.finish(H.ids[0])
            await h.settle()
            await h.fire(after: 30)
            #expect(h.names == ["orchard", "garden"])
            #expect(h.kinds.map { LidGuardPolicy.messageBody(kind: $0, clockTime: "") } == [
                "Claude is asking you a question in “orchard” — 10 min in — 1 other still working on this Mac",
                "A Claude session finished in “garden” after 10 min — 1 still working on this Mac",
            ])
            #expect(h.controller.lastSendKind?.project == nil, "what the app keeps of a send holds no name")
        }
    }

    /// The lid alert, the test message and the restore push never name one,
    /// with the switch on and a named session tracked.
    @Test func theOtherAlertsAreNeverNamed() async throws {
        let sender = RecordingMessageSender(outcome: .sendFailed("offline"))
        let path = ConnectivitySimulator()
        try await withNames(sender: sender, connectivity: path) { h in
            h.put(H.ids[0], project: "garden")
            h.controller.reconcile()
            await drainMain()
            h.lid.sendTestMessage()
            h.finish(H.ids[0])
            await h.settle()
            #expect(h.controller.connectivityOffline)
            h.clock.value += 600
            sender.setOutcome(.accepted)
            h.controller.menuOpened()
            await drainMain()
            #expect(h.names == [nil, "garden", "garden", nil])
            #expect(h.kinds.first == Kind.test)
            #expect(h.kinds.last == Kind.connectionRestored(minutes: 10, deliveredLate: 1, dropped: 0, lidMissed: 0))
        }
    }

    // MARK: An alert is always sent

    /// A name that holds the topic, one the rule refuses, and a topic this
    /// session could not read: one alert each, without a name.
    @Test func anAlertWhoseNameIsLeftOutIsStillSentOnce() async throws {
        let unreadable = FakeTopicStore(H.topic)
        let rows: [(String, FakeTopicStore, String, String?)] = [
            ("the topic itself", FakeTopicStore(H.topic), H.topic, nil),
            ("a name that holds it", FakeTopicStore(H.topic), "notes " + H.topic, nil),
            ("a refused name", FakeTopicStore(H.topic), "jardín", nil),
            ("control", FakeTopicStore(H.topic), "garden", "garden"),
        ]
        for (what, topicStore, project, name) in rows {
            try await withNames(topicStore: topicStore) { h in
                h.put(H.ids[0], project: project)
                h.controller.reconcile()
                h.finish(H.ids[0])
                await h.settle()
                #expect(h.names == [name], "\(what)")
                let payload = CloudKitMessageSender.makePayload(kind: try #require(h.kinds.first), firedAt: Date(timeIntervalSince1970: 1))
                #expect(CloudKitMessageSender.makeRecord(payload).allKeys().count == (name == nil ? 3 : 4), "\(what)")
            }
        }
        // A launch that could not finish moving the topic into the keychain
        // sends to the value it has, and calls it unreadable.
        try await withNames(topicStore: unreadable) { h in
            unreadable.setReadAnswer(.found(" " + H.topic))
            let lid = H.makeLid(h.defaults, unreadable, h.sender, h.dir)
            #expect(lid.approvalSecrets == nil && lid.storedDestination?.topic == H.topic, "setup: usable, and not known whole")
            let garden = try #require(Self.name("garden"))
            let destination = try #require(lid.storedDestination)
            #expect(lid.alertProjectLabel(garden, for: destination) == nil)
            #expect(h.lid.alertProjectLabel(garden, for: destination)?.text == "garden", "control: a topic that is known")
        }
    }

    enum Road: String, CaseIterable, Sendable { case iCloud, ntfy }

    /// A name with a dot between two letters or digits, by each road: one
    /// alert, with the sentence and the fields of one that names no project.
    /// A name whose dots all stand elsewhere is in both.
    @Test(arguments: Road.allCases)
    func aNameWithADotBetweenLettersOrDigitsIsLeftOut(road: Road) async throws {
        let rows: [(project: String, name: String?)] = AlertProjectLabelTests.dottedInside.map { ($0, nil) }
            + AlertProjectLabelTests.dottedElsewhere.map { ($0, $0) }
        for row in rows {
            let store = FakeAlertStore()
            let ntfy = RecordingMessageSender()
            let roads = ScratchDefaults()
            defer { roads.discard() }
            roads.set(road == .iCloud, forKey: DefaultsKey.phoneTransportEnabled)
            let phone = CloudKitMessageSender(isEntitled: { true }, makeStore: { store })
            let sender = CompositeMessageSender(ntfy: ntfy, phone: phone, defaults: roads, isEntitled: { true })
            try await withNames(sender: sender) { h in
                h.put(H.ids[0], project: row.project)
                h.controller.reconcile()
                h.finish(H.ids[0])
                await h.settle()
                await h.fire(after: FinishAlertTuning.batchWindowSeconds)
                #expect(h.reads == [H.ids[0]], "its project file was read")
            }
            #expect(store.saved.count == (road == .iCloud ? 1 : 0), "\(row.project)")
            #expect(ntfy.sends.count == (road == .ntfy ? 1 : 0), "\(row.project)")
            let sentence: String = row.name.map { "A Claude session finished in “\($0)” after 10 min — none still working on this Mac" }
                ?? "A Claude session finished after 10 min — none still working"
            switch road {
            case .iCloud:
                let record = CloudKitMessageSender.makeRecord(try #require(store.saved.first))
                let fields: Set<String> = row.name == nil ? ["body", "lane", "firedAt"] : ["body", "lane", "firedAt", "project"]
                #expect(Set(record.allKeys()) == fields, "\(row.project)")
                #expect(record["body"] as? String == sentence)
                #expect(record["project"] as? String == row.name)
            case .ntfy:
                let sent = try #require(ntfy.sends.first)
                #expect(sent.kind.project?.text == row.name, "\(row.project)")
                let body = LidGuardPolicy.messageBody(kind: sent.kind, clockTime: "")
                let request = try #require(NtfyMessageSender.makeRequest(destination: sent.destination, kind: sent.kind, body: body))
                #expect(request.httpBody == Data(sentence.utf8))
            }
        }
    }

    // MARK: The send door

    enum Wait: String, CaseIterable, Sendable { case queue, retry, hold, outage }
    enum Change: String, CaseIterable, Sendable { case switchOff, topicBecomesTheName, nothing }

    /// A finish waits for its send: behind another one, for its one retry,
    /// through ntfy's hold, or through an outage. The name is asked for
    /// again at the send itself: with the switch off by then, or with a new
    /// topic the name holds, the alert goes out once, unnamed.
    @Test(arguments: Wait.allCases, Change.allCases)
    func aNameIsTestedAgainAtTheSend(wait: Wait, change: Change) async throws {
        let recording = RecordingMessageSender(outcome: wait == .hold ? .rejected(429) : .sendFailed("offline"))
        let deferred = DeferredMessageSender()
        let sender: MessageSender = wait == .queue ? deferred : recording
        try await withNames(sender: sender, connectivity: wait == .outage ? ConnectivitySimulator() : nil) { h in
            let name = "garden-notes-7k2"
            @MainActor func apply() {
                switch change {
                case .switchOff: h.lid.setProjectNamesEnabled(false)
                case .topicBecomesTheName:
                    h.lid.setTopic(name)
                    h.defaults.set(Double(H.t0), forKey: DefaultsKey.lidGuardPrimedAt)
                case .nothing: break
                }
            }
            for id in H.ids[0...2] { h.put(id, project: name) }
            h.controller.reconcile()
            await drainMain()
            let expected: String? = change == .nothing ? name : nil
            switch wait {
            case .queue:
                // One waits, one finishes: two messages, the second queued.
                h.put(H.ids[1], event: Self.waiting)
                h.finish(H.ids[0])
                await h.settle()
                #expect(h.names == [name], "the first is out")
                apply()
                deferred.completeAll(.accepted)
                await drainMain()
                #expect(h.names == [name, expected])
            case .retry:
                h.finish(H.ids[0])
                await h.settle()
                #expect(h.names == [name])
                apply()
                recording.setOutcome(.accepted)
                await h.fire(after: FinishAlertTuning.retryDelaySeconds)
                #expect(h.names == [name, expected])
            case .hold:
                h.finish(H.ids[0])
                await h.settle()
                h.finish(H.ids[1])
                await h.settle()
                #expect(h.names == [name], "held")
                apply()
                recording.setOutcome(.accepted)
                await h.fire(after: FinishAlertTuning.rateLimitHoldSeconds)
                #expect(h.names == [name, expected])
            case .outage:
                h.finish(H.ids[0])
                await h.settle()
                #expect(h.names == [name] && h.controller.connectivityOffline)
                apply()
                recording.setOutcome(.accepted)
                h.clock.value += FinishAlertTuning.batchWindowSeconds + 10
                h.controller.menuOpened()
                await drainMain()
                #expect(h.names == [name, expected])
            }
            #expect(h.kinds.count == 2, "\(wait.rawValue), \(change.rawValue): sent once each")
        }
    }

    // MARK: One name or none

    private static func name(_ text: String) -> SessionProjectName? {
        UntestedProjectName(fileBytes: Array(text.utf8)).map(SessionProjectName.init(untested:))
    }

    /// The names of one kind's folded events, and the one name they give.
    @Test func anAlertNamesAProjectOnlyWhenAllItsEventsShareIt() {
        let a = Self.name("garden"), b = Self.name("orchard")
        #expect(a != nil && b != nil && a != b)
        let rows: [(events: [SessionProjectName?], state: FinishAlertProject)] = [
            ([], .noneYet), ([a], .one(a)), ([a, a], .one(a)), ([a, b], .mixed), ([a, nil], .mixed), ([nil, a], .mixed),
            ([nil], .one(nil)), ([nil, nil], .one(nil)), ([a, b, a], .mixed), ([a, b, b], .mixed), ([nil, a, a], .mixed),
        ]
        for row in rows {
            var finishes = FinishAlertDigest(), waits = FinishAlertDigest()
            for (index, name) in row.events.enumerated() {
                finishes.fold(.finished(minutes: 5, project: name), stillWorking: 0, at: Double(index))
                waits.fold(.waiting(minutes: 5, project: name), stillWorking: 0, at: Double(index))
            }
            #expect(finishes.finishedProject == row.state && finishes.waitingProject == .noneYet)
            #expect(waits.waitingProject == row.state && waits.finishedProject == .noneYet)
            #expect(finishes.messages().allSatisfy { $0.project == nil }, "a message waits unnamed")
            #expect(finishes.messagesWithEventCounts().map(\.project) == (row.events.isEmpty ? [] : [row.state]))
        }
    }

    /// A message that folds back in brings its state, by the same rule.
    @Test func anAbsorbedMessageBringsItsProject() {
        let a = Self.name("garden"), b = Self.name("orchard")
        let states: [FinishAlertProject] = [.one(a), .one(b), .one(nil), .mixed]
        for held in states {
            for absorbed in states {
                var digest = FinishAlertDigest()
                for state in [held, absorbed] {
                    digest.absorb(.sessionFinished(minutes: 5, folded: 1, stillWorking: 0), project: state, stillWorking: 0, at: 0)
                    digest.absorb(.needsAttention(minutes: 5, stillWorking: 0), project: state, stillWorking: 0, at: 0)
                }
                let expected: FinishAlertProject = held == absorbed ? held : .mixed
                #expect(digest.finishedProject == expected && digest.waitingProject == expected)
            }
        }
        var digest = FinishAlertDigest()
        digest.absorb(.test, project: .one(a), stillWorking: 0, at: 0)
        digest.absorb(.connectionRestored(minutes: 1, deliveredLate: 0, dropped: 0, lidMissed: 0), project: .one(a), stillWorking: 0, at: 0)
        #expect(digest == FinishAlertDigest())
    }

    /// A named finish beside a wait of two projects keeps its name.
    @Test func finishesAndWaitsAreNamedApart() async throws {
        try await withNames { h in
            h.put(H.ids[0], project: "garden")
            h.put(H.ids[1], project: "orchard")
            h.put(H.ids[2], project: "garden")
            h.controller.reconcile()
            h.put(H.ids[1], event: Self.waiting)
            h.put(H.ids[2], event: Self.waiting)
            h.finish(H.ids[0])
            await h.settle()
            #expect(h.names == [nil, "garden"])
            #expect(h.kinds.map { LidGuardPolicy.messageBody(kind: $0, clockTime: "") } == [
                "Claude is waiting for you — 1 other still working",
                "A Claude session finished in “garden” after 10 min — 2 still working on this Mac",
            ])
        }
    }

    /// Two finishes held together through an outage are named only when both
    /// are of one project.
    @Test(arguments: ["garden", "orchard"])
    func twoHeldFinishesShareANameOrHaveNone(second: String) async throws {
        let sender = RecordingMessageSender(outcome: .sendFailed("offline"))
        try await withNames(sender: sender, connectivity: ConnectivitySimulator()) { h in
            h.put(H.ids[0], project: "garden")
            h.put(H.ids[1], project: second)
            h.controller.reconcile()
            await drainMain()
            h.finish(H.ids[0])
            await h.settle()
            sender.setOutcome(.accepted)
            h.clock.value += FinishAlertTuning.batchWindowSeconds + 10
            h.finish(H.ids[1])
            await h.settle()
            #expect(h.kinds.count == 2)
            #expect(h.names == ["garden", second == "garden" ? "garden" : nil])
            guard case .sessionFinished(_, let folded, _, _) = h.kinds.last else {
                Issue.record("the held finishes are one alert, got \(h.kinds)")
                return
            }
            #expect(folded == 2)
        }
    }

    /// A finish that waits behind another alert when ntfy asks for a pause
    /// folds back into what is held with its own name.
    @Test(arguments: ["garden", "orchard"])
    func aQueuedFinishFoldsBackWithItsName(second: String) async throws {
        let sender = DeferredMessageSender()
        try await withNames(sender: sender) { h in
            for (id, name) in zip(H.ids, ["garden", "meadow", second, "meadow"]) { h.put(id, project: name) }
            h.controller.reconcile()
            h.put(H.ids[1], event: Self.waiting)
            h.finish(H.ids[0])
            await h.settle()
            #expect(h.names == ["meadow"], "the wait is out, the finish waits behind it")
            h.finish(H.ids[2])
            await h.settle()
            sender.completeAll(.rejected(429))
            await drainMain()
            await h.fire(after: FinishAlertTuning.rateLimitHoldSeconds)
            #expect(h.names == ["meadow", second == "garden" ? "garden" : nil])
            guard case .sessionFinished(_, let folded, _, _) = h.kinds.last else {
                Issue.record("the two finishes are one alert, got \(h.kinds)")
                return
            }
            #expect(folded == 2)
        }
    }

    /// A retry keeps its own name, whatever is held beside it by then.
    @Test func aRetryKeepsItsOwnName() async throws {
        let sender = RecordingMessageSender(outcome: .sendFailed("offline"))
        try await withNames(sender: sender) { h in
            h.put(H.ids[0], project: "garden")
            h.put(H.ids[1], project: "orchard")
            h.controller.reconcile()
            h.finish(H.ids[0])
            await h.settle()
            h.finish(H.ids[1])
            await h.settle()
            #expect(h.names == ["garden"], "the second finish is held")
            sender.setOutcome(.accepted)
            let waiting = h.scheduler.pending(delay: FinishAlertTuning.retryDelaySeconds)
            #expect(waiting.count == 2, "the retry and the batch window")
            waiting.first?.fire()
            await drainMain()
            #expect(h.names == ["garden", "garden"], "the retry")
            await h.fire(after: FinishAlertTuning.batchWindowSeconds)
            #expect(h.names == ["garden", "garden", "orchard"])
        }
    }

    // MARK: When a project file is read

    /// Once, as the tracking starts: at the baseline as the watcher arms, and
    /// for a session that appears later. Never again while it is tracked: not
    /// at its next prompts, and not when its file appears or changes.
    @Test func aProjectFileIsReadOnceAsTrackingStarts() async throws {
        try await withNames { h in
            h.put(H.ids[0], project: "garden")
            h.put(H.ids[1])
            h.controller.reconcile()
            #expect(h.reads == [H.ids[0], H.ids[1]], "the baseline")
            h.put(H.ids[2], project: "orchard")
            await h.settle()
            #expect(h.reads == H.ids[0...2].map { $0 }, "a new session")
            // Later prompts, with a changed file and with one that is new.
            h.put(H.ids[0], project: "meadow", age: 500)
            h.put(H.ids[1], project: "meadow", age: 500)
            await h.settle()
            await h.settle()
            #expect(h.reads.count == 3, "a tracked session's file is not looked at again")
            #expect(h.controller.tracked[H.ids[0]]?.project == Self.name("garden"))
            #expect(h.controller.tracked[H.ids[1]]?.project == nil)
            // Its marker goes and comes back: tracked anew, and read.
            h.finish(H.ids[1])
            await h.settle()
            h.put(H.ids[1], age: 400)
            await h.settle()
            #expect(h.reads == H.ids[0...2] + [H.ids[1]])
            #expect(h.controller.tracked[H.ids[1]]?.project == Self.name("meadow"))
            await h.fire(after: 30)
            h.finish(H.ids[0])
            await h.settle()
            #expect(h.names == [nil, "garden"], "a late name is a missing name")
            let stored: [String: Any] = h.defaults.persistentDomain(forName: h.defaults.suite) ?? [:]
            let kept: String = stored.values.map { (value: Any) -> String in String(describing: value) }.joined()
            #expect(!kept.contains("garden") && !kept.contains("meadow"), "nothing is stored")
        }
    }

    /// The policy's own rule, whatever names it is handed: a session that is
    /// tracked keeps what it started with, no name included, and its events
    /// carry that. A new session takes the name read for it.
    @Test func aTrackedSessionKeepsTheNameItStartedWith() throws {
        let now = 1_800_000_000
        let garden = try #require(Self.name("garden"))
        let orchard = try #require(Self.name("orchard"))
        func marker(_ id: String, _ event: String, _ ts: Int) -> IdentifiedBusyMarker {
            IdentifiedBusyMarker(sessionID: id, marker: BusyMarker(ts: ts, event: event, pid: 1, src: "unknown"))
        }
        let start = [H.ids[0], H.ids[1]].map { marker($0, ClaudeBusyConstants.setEvent, now - 600) }
        let tracked = FinishAlertPolicy.baseline(current: start, now: now - 600, projects: [H.ids[0]: garden])
        let prompts = [H.ids[0], H.ids[1], H.ids[2]].map { marker($0, ClaudeBusyConstants.setEvent, now) }
        let others: [String: SessionProjectName] = [H.ids[0]: orchard, H.ids[1]: orchard, H.ids[2]: orchard]
        let after = FinishAlertPolicy.observe(previous: tracked, current: prompts, now: now, projects: others)
        #expect(after.tracked[H.ids[0]]?.project == garden)
        #expect(after.tracked[H.ids[1]] != nil && after.tracked[H.ids[1]]?.project == nil)
        #expect(after.tracked[H.ids[2]]?.project == orchard)
        let ended = FinishAlertPolicy.observe(previous: after.tracked, current: [prompts[2]], now: now + 60, projects: others)
        let names: [SessionProjectName?] = ended.events.map { event in
            if case .finished(_, let project) = event { return project }
            return orchard
        }
        #expect(names.count == 2 && names.contains(garden) && names.contains(nil))
    }

    /// A session tracked before the switch went on stays unnamed until its
    /// tracking starts anew.
    @Test func aSessionTrackedBeforeTheSwitchStaysUnnamed() async throws {
        try await withNames(false) { h in
            h.put(H.ids[0], project: "garden")
            h.controller.reconcile()
            h.lid.setProjectNamesEnabled(true)
            h.controller.reconcile()
            h.put(H.ids[0], project: "garden", age: 500)
            await h.settle()
            #expect(h.reads.isEmpty)
            h.finish(H.ids[0])
            await h.settle()
            #expect(h.names == [nil])
        }
    }

    // MARK: The bounded read

    /// From 4 s on, every 0.5 s, a background open of the FIFO's write end
    /// (non-blocking) hands a read blocked on it an EOF, so such a read fails
    /// the elapsed check below instead of hanging the run. A copy of the
    /// marker tests' helper, which is private there.
    private nonisolated static func releaseReadsBlockedOn(_ path: String) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: .global())
        timer.schedule(deadline: .now() + 4, repeating: 0.5)
        timer.setEventHandler {
            let writer = open(path, O_WRONLY | O_NONBLOCK)
            if writer >= 0 { close(writer) }
        }
        timer.resume()
        return timer
    }

    /// Only a regular file of 1 to 255 bytes is read, and then whole; the
    /// rest gives no name, and nothing blocks. The elapsed check is the real
    /// bound. The time limit is only a backstop, as in the marker tests: in
    /// this `@MainActor` suite it also counts the wait for the main actor.
    @Test(.timeLimit(.minutes(30)))
    func aProjectFileIsReadWholeOrNotAtAll() async throws {
        try await withNames { h in
            @MainActor func text() -> String? { h.store.projectName(sessionID: H.ids[0])?.untested.text }
            @MainActor func clear() { try? FileManager.default.removeItem(at: h.projectFile(H.ids[0])) }
            let path = h.projectFile(H.ids[0]).path
            #expect(text() == nil, "no file")
            h.keep(H.ids[0], "garden")
            #expect(text() == "garden", "control")
            // 255 bytes that the rule makes one short label, and one more.
            let whole = "my" + String(repeating: " ", count: 247) + "garden"
            h.keep(H.ids[0], whole)
            #expect(whole.utf8.count == 255 && text() == "my garden", "read whole")
            h.keep(H.ids[0], whole + "s")
            #expect(text() == nil, "256 bytes are not a shorter name")
            h.keep(H.ids[0], "")
            #expect(text() == nil, "empty")
            clear()
            h.keep(H.ids[1], "garden")
            try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: h.projectFile(H.ids[1]).path)
            #expect(text() == nil, "a link is not followed")
            clear()
            try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: "/dev/zero")
            #expect(text() == nil, "a link to a device")
            clear()
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
            #expect(text() == nil, "a folder")
            clear()
            try #require(mkfifo(path, 0o600) == 0, "setup: mkfifo failed (errno \(errno))")
            let started = Date()
            let releaser = Self.releaseReadsBlockedOn(path)
            #expect(text() == nil, "a FIFO, without waiting for a writer")
            releaser.cancel()
            #expect(Date().timeIntervalSince(started) < 3, "the read must not block on a FIFO")
            for foreign in ["", "NOTES", "../" + H.ids[0], H.ids[0] + ".project"] {
                #expect(h.store.projectName(sessionID: foreign) == nil, "'\(foreign)' is no session")
            }
        }
        // A device is no regular file.
        let devices = MarkerDirectoryStore(root: URL(fileURLWithPath: "/dev"))
        #expect(devices.projectName(sessionID: "null") == nil)
    }

    /// The read asks for one byte past the cap, so a file that grows after
    /// its size was taken is refused rather than cut: by the source's text.
    @Test func aFileThatGrowsIsNeverCut() throws {
        let code = try FinishAlertStructureTests.shipped("BusyMarkerStore.swift")
        let start = try #require(code.range(of: "func projectName(sessionID: String) -> SessionProjectName? {"))
        let body = code[start.upperBound...].prefix(700).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(body.contains("guard let result = Self.readRegularFilePrefix(path: url.path, limit: cap + 1, maxSize: cap),"))
        #expect(body.contains("result.bytes.count <= cap else { return nil }"))
    }

    // MARK: The flag

    /// The switch writes the flag and takes it away; what the hook kept stays.
    @Test func theSwitchWritesTheFlagAndRemovesNothingElse() async throws {
        try await withNames(false) { h in
            h.put(H.ids[0], project: "garden")
            let before = try FileManager.default.contentsOfDirectory(atPath: h.dir.path).sorted()
            h.lid.setProjectNamesEnabled(true)
            #expect(h.lid.projectNamesEnabled && h.flagThere)
            #expect(FileManager.default.contents(atPath: h.flag.path) == Data(), "the flag holds nothing")
            #expect(!ClaudeBusyConstants.isValidSessionID(h.flag.lastPathComponent) && h.store.identifiedMarkers().count == 1)
            h.lid.setProjectNamesEnabled(false)
            #expect(!h.lid.projectNamesEnabled && !h.flagThere)
            #expect(try FileManager.default.contentsOfDirectory(atPath: h.dir.path).sorted() == before, "no project file is removed")
        }
    }

    /// At launch and at each reconcile the flag is made to say what the key
    /// says, whatever is there; while the two agree nothing is written.
    @Test(arguments: [false, true])
    func eachReconcileMakesTheFlagSayWhatTheKeySays(on: Bool) async throws {
        try await withNames(on) { h in
            if !on { FileManager.default.createFile(atPath: h.flag.path, contents: nil) }
            #expect(h.flagThere != on, "setup: the two differ, and nothing has run yet")
            h.controller.reconcile()
            #expect(h.flagThere == on, "the first one, at launch")
            if on { try FileManager.default.removeItem(at: h.flag) } else { FileManager.default.createFile(atPath: h.flag.path, contents: nil) }
            h.controller.reconcile()
            #expect(h.flagThere == on, "a later one")
            let old = Date(timeIntervalSince1970: 1_000)
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: h.dir.path)
            h.controller.reconcile()
            let time = try FileManager.default.attributesOfItem(atPath: h.dir.path)[.modificationDate] as? Date
            #expect(time == old, "nothing is written while they agree")
        }
    }

    /// The launch and every later wiring point reach that step through
    /// `reconcile()`, whether or not the session alerts are on.
    @Test func theFlagFollowsWithTheSessionAlertsOff() async throws {
        try await withNames { h in
            h.lid.setFinishAlertEnabled(false)
            h.controller.reconcile()
            #expect(h.flagThere && !h.controller.isWatching)
        }
    }

    /// The marker folder is never made for the flag; once the hook has made
    /// it, the flag follows.
    @Test func theMarkerFolderIsNeverMadeForTheFlag() async throws {
        try await withNames(folder: false) { h in
            h.lid.setProjectNamesEnabled(true)
            h.controller.reconcile()
            #expect(!FileManager.default.fileExists(atPath: h.dir.path))
            #expect(h.lid.projectNamesEnabled, "the switch is on all the same")
            try FileManager.default.createDirectory(at: h.dir, withIntermediateDirectories: true)
            h.controller.reconcile()
            #expect(h.flagThere)
        }
    }

    /// A write or a removal that fails changes no state and is tried again:
    /// the key alone decides, so with it off a flag that stays names nothing.
    @Test(arguments: [true, false])
    func aFlagThatCannotBeChangedChangesNoState(on: Bool) async throws {
        try await withNames(!on) { h in
            if !on { FileManager.default.createFile(atPath: h.flag.path, contents: nil) }
            h.put(H.ids[0], project: "garden")
            @MainActor func lock(_ locked: Bool) throws {
                try FileManager.default.setAttributes([.posixPermissions: locked ? 0o500 : 0o700], ofItemAtPath: h.dir.path)
            }
            try lock(true)
            defer { try? lock(false) }
            h.lid.setProjectNamesEnabled(on)
            #expect(h.lid.projectNamesEnabled == on && h.flagThere != on, "the folder refused")
            h.controller.reconcile()
            #expect(h.lid.projectNamesEnabled == on && h.flagThere != on)
            #expect(h.reads == (on ? [H.ids[0]] : []), "the key decides what is read")
            try lock(false)
            h.finish(H.ids[0])
            await h.settle()
            #expect(h.names == [on ? "garden" : nil], "and what is named")
            h.controller.reconcile()
            #expect(h.flagThere == on, "tried again")
        }
    }

    /// The app's own wiring: the real marker folder is named in the lid
    /// guard's one factory, and the reader in the finish alert's.
    @Test func theAppWiresTheFlagAndTheReader() throws {
        let lid = LidGuardStructureTests.codeOnly(try FinishAlertStructureTests.shipped("LidGuardController.swift"))
        #expect(lid.components(separatedBy: "markerDirURL: ClaudeBusyConstants.markerDirURL").count == 2)
        #expect(lid.components(separatedBy: "ClaudeBusyConstants.markerDirURL").count == 2)
        #expect(lid.contains("markerDirURL: URL? = nil"), "a controller that is told no folder touches none")
        let finish = LidGuardStructureTests.codeOnly(try FinishAlertStructureTests.shipped("FinishAlertController.swift"))
        #expect(finish.contains("projectName: { store.projectName(sessionID: $0) }"))
        #expect(finish.components(separatedBy: "config.syncProjectNamesFlag()").count == 2)
    }

    // MARK: The log

    /// One closed word for each alert sent.
    @Test func theLogsWordIsClosed() throws {
        let garden = Self.name("garden")
        let plain = Kind.sessionFinished(minutes: 5, folded: 2, stillWorking: 0)
        let named = LidGuardPolicy.naming(plain, try AlertProjectLabelTests.label("garden"))
        #expect(FinishAlertPolicy.nameWord(named, .one(garden)) == "one")
        #expect(FinishAlertPolicy.nameWord(plain, .mixed) == "mixed")
        #expect(FinishAlertPolicy.nameWord(plain, .one(garden)) == "none", "left out at the send, for whatever reason")
        #expect(FinishAlertPolicy.nameWord(plain, .one(nil)) == "none")
        #expect(FinishAlertPolicy.nameWord(.test, .noneYet) == "none")
    }

    /// What a log call of the app's alert path may not name: a label, an
    /// untested name, its text, or a path in the marker folder.
    static let unloggable = ["label", "project.name", "project.text", "kind.project", ".untested", ".text", "projectNames", "readProjectName",
                             "markerDirURL", "flag.path", "sessionID", "payload", "record[", "names["]
    static let alertFiles = ["LidGuardController.swift", "FinishAlertController.swift", "NtfyMessageSender.swift",
                             "CloudKitMessageSender.swift", "CompositeMessageSender.swift"]

    static func logFailures(_ code: String) -> [String] {
        LidGuardStructureTests.logCalls(in: code).flatMap { call in
            unloggable.filter { call.text.contains($0) }.map { "'\($0)' in \(call.text)" }
        }
    }

    @Test func noLogLineHoldsANameOrAPath() throws {
        var calls = 0
        for file in Self.alertFiles {
            let code = LidGuardStructureTests.codeOnly(try FinishAlertStructureTests.shipped(file))
            calls += LidGuardStructureTests.logCalls(in: code).count
            #expect(Self.logFailures(code) == [], "\(file)")
            for leak in ["\\(label.text, privacy: .private)", "\\(item.project.name, privacy: .public)", "\\(kind.project)", "\\(flag.path)"] {
                let changed = code + "\nfunc zz() { Self.logger.notice(\"zz \(leak)\") }\n"
                #expect(!Self.logFailures(changed).isEmpty, "'\(leak)' must fail the lock")
            }
        }
        #expect(calls >= 20, "vacuity: the alert path logs (\(calls))")
        let finish = LidGuardStructureTests.codeOnly(try FinishAlertStructureTests.shipped("FinishAlertController.swift"))
        let words = LidGuardStructureTests.logCalls(in: finish).filter { $0.text.contains("named=") }
        #expect(words.count == 1 && words[0].text.contains("\\(FinishAlertPolicy.nameWord(kind, item.project), privacy: .public)"))
        let lid = LidGuardStructureTests.codeOnly(try FinishAlertStructureTests.shipped("LidGuardController.swift"))
        let flagLines = LidGuardStructureTests.logCalls(in: lid).filter { $0.text.contains("project names") }
        #expect(flagLines.map(\.text) == [".error(\"lid guard: project names flag=unchanged\")"])
    }

    // MARK: The switch in Settings › Alerts

    /// The real model over the harness's lid guard, and fakes for the rest.
    private func withModel(_ h: H, finishAlert: FinishAlertController?, _ body: (MenuStateModel) -> Void) {
        let power = DebugPowerSimulator(batteryPercent: 80, adapterConnected: true)
        body(MenuStateModel(power: power, sleep: SleepStateController(),
                            limiter: ChargeLimiter(power: power, isAppleSilicon: true, defaults: h.defaults),
                            screenLock: ScreenLockController(), lidGuard: h.lid, finishAlert: finishAlert))
    }

    @Test func theSwitchIsOffOnAFreshInstallAndIsRemembered() async throws {
        try await withNames(false) { h in
            #expect(DefaultsKey.alertProjectNamesEnabled == "alertProjectNamesEnabled")
            #expect(h.defaults.object(forKey: DefaultsKey.alertProjectNamesEnabled) == nil && !h.lid.projectNamesEnabled)
            h.lid.setProjectNamesEnabled(true)
            let next = H.makeLid(h.defaults, h.topicStore, h.sender, h.dir)
            #expect(next.projectNamesEnabled, "a relaunch reads it back")
            next.setProjectNamesEnabled(false)
            #expect(!h.lid.projectNamesEnabled, "read live, never cached")
        }
    }

    /// Through the model: the row stands under the run floor, its state is
    /// the stored switch, and switching it sends nothing and arms nothing.
    @Test func theAlertsPaneShowsTheSwitch() async throws {
        try await withNames(false) { h in
            withModel(h, finishAlert: h.controller) { model in
                #expect(!model.projectNamesEnabled)
                let sections = model.settingsContent(for: .alerts, now: 0).sections
                let session = sections.first { $0.title == "Session alerts" }
                #expect(session?.rows.last == .projectNames(title: "Project names in alerts", hint: MenuStateModel.projectNamesHint))
                #expect(session?.rows.count == 2)
                model.setProjectNamesEnabled(true)
                #expect(model.projectNamesEnabled && h.lid.projectNamesEnabled && h.flagThere)
                model.setProjectNamesEnabled(false)
                #expect(!model.projectNamesEnabled && !h.lid.projectNamesEnabled && !h.flagThere)
                #expect(h.kinds.isEmpty && !h.controller.isWatching)
            }
            // Without the session alerts there is no row, and nothing is on.
            h.lid.setProjectNamesEnabled(true)
            withModel(h, finishAlert: nil) { model in
                #expect(!model.projectNamesEnabled)
                let rows = model.settingsContent(for: .alerts, now: 0).sections.flatMap(\.rows)
                #expect(!rows.contains { if case .projectNames = $0 { return true } else { return false } })
            }
        }
    }

    /// The words, and the switch's own title as its VoiceOver name: the row
    /// draws a labelled switch and its hint as text beside it.
    @Test func theSwitchSaysWhoCanReadAName() throws {
        #expect(MenuStateModel.projectNamesTitle == "Project names in alerts")
        #expect(MenuStateModel.projectNamesHint == "When on, a session alert can also name its project: the last part of the session's folder name. "
            + "The name can be read wherever the alert is: on your iPhone's lock screen, in your iCloud alert records, which Apple can read, "
            + "and on your ntfy topic, which the ntfy server and anyone who knows the topic can read.")
        let panes = try MenuPanelStructureTests.code("SettingsPanes.swift")
        let start = try #require(panes.range(of: "case let .projectNames(title, hint):"))
        let row = panes[start.upperBound...]
        let body = row[..<(row.range(of: "\n        case ")?.lowerBound ?? row.endIndex)]
        for piece in ["Toggle(title, isOn: Binding(", "get: { model.projectNamesEnabled }", "set: { model.setProjectNamesEnabled($0) }",
                      ".toggleStyle(.switch)", "Text(hint)", ".fixedSize(horizontal: false, vertical: true)"] {
            #expect(body.contains(piece), "'\(piece)'")
        }
        for hidden in ["labelsHidden", "accessibilityHidden", "accessibilityLabel"] { #expect(!body.contains(hidden), "'\(hidden)'") }
    }
}
