// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship (see PLAN.md decision log 2026-07-09).
import AppKit
import Testing
@testable import NapCat
import NapCatWire

// MARK: - Test doubles (shared with PersistenceTests)

/// Fake sleep feed: records start/stop and lets a test synthesize the full
/// IOKit message table without registering anything with the system.
final class RecordingSystemSleepSource: SystemSleepSource, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable (SystemSleepEvent, SystemSleepAck) -> Void)?
    private var starts = 0
    private var stops = 0

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return handler != nil
    }

    var startCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return starts
    }

    var stopCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return stops
    }

    func start(handler: @escaping @Sendable (SystemSleepEvent, SystemSleepAck) -> Void) {
        lock.lock()
        self.handler = handler
        starts += 1
        lock.unlock()
    }

    func stop() {
        lock.lock()
        handler = nil
        stops += 1
        lock.unlock()
    }

    /// Synthesize one notification and return its ack recorder.
    @discardableResult
    func deliver(_ event: SystemSleepEvent) -> AckRecorder {
        let recorder = AckRecorder()
        lock.lock()
        let handler = self.handler
        lock.unlock()
        handler?(event, recorder.ack)
        return recorder
    }
}

/// Counts how many times the ack ACTION actually ran (must be exactly one per
/// notification, however many code paths call `allow()`).
final class AckRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var performed = 0
    private(set) lazy var ack = SystemSleepAck { [self] in
        lock.lock()
        performed += 1
        lock.unlock()
    }

    var performedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return performed
    }
}

/// Records sends and holds their completions until a test releases them —
/// so `sendInFlight` stays open and late completions can be replayed.
final class DeferredMessageSender: MessageSender, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [RecordedMessageSend] = []
    private var pending: [@Sendable (MessageSendOutcome) -> Void] = []

    var sends: [RecordedMessageSend] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func send(
        _ kind: LidGuardMessageKind,
        to destination: NtfyDestination,
        at firedAt: Date,
        completion: @escaping @Sendable (MessageSendOutcome) -> Void
    ) {
        lock.lock()
        recorded.append(RecordedMessageSend(kind: kind, destination: destination, firedAt: firedAt))
        pending.append(completion)
        lock.unlock()
    }

    /// Deliver every held completion (oldest first).
    func completeAll(_ outcome: MessageSendOutcome) {
        lock.lock()
        let handlers = pending
        pending = []
        lock.unlock()
        for handler in handlers { handler(outcome) }
    }
}

/// Injected WALL clock. Tests advance it by hand, including by "a whole night"
/// to prove the cooldown survives a sleep.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Double

    init(_ start: Double) { value = start }

    var now: Double {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func advance(_ seconds: Double) {
        lock.lock()
        value += seconds
        lock.unlock()
    }
}

/// Stands in for the main-actor B1 detection sample.
final class BusySampleStub: @unchecked Sendable {
    private let lock = NSLock()
    private var sample: LidGuardBusySample?
    private var calls = 0

    init(_ sample: LidGuardBusySample? = LidGuardBusySample(taskInFlight: true, sessionCount: 1)) {
        self.sample = sample
    }

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    func set(_ newValue: LidGuardBusySample?) {
        lock.lock()
        sample = newValue
        lock.unlock()
    }

    func provider() -> ClaudeBusyProvider {
        { [self] in
            lock.lock()
            calls += 1
            let value = sample
            lock.unlock()
            return value
        }
    }
}

/// Everything one controller test needs, wired to fakes only. No IOKit
/// registration, no network, no real publish — `make test` can never reach
/// ntfy.sh or any other host — and no keychain: the topic lives in a
/// `FakeTopicStore` (pass the same one to a second harness to "relaunch").
/// `domain` is the name of the app's own persistent domain the controller
/// moves the old topic key from: a test that plants that key passes its
/// suite's name; nil is a fresh name no test writes (no old key at all).
final class LidGuardHarness {
    let defaults: UserDefaults
    let domain: String
    let topicStore: FakeTopicStore
    let source = RecordingSystemSleepSource()
    let mirror = ObservedStayAwakeMirror()
    let busy = BusySampleStub()
    let clock = TestClock(1_000_000)
    let sender: MessageSender
    let controller: LidGuardController

    init(defaults: UserDefaults, domain: String? = nil, sender: MessageSender,
         topicStore: FakeTopicStore = FakeTopicStore()) {
        self.defaults = defaults
        self.domain = domain ?? "com.muratalkan.napcat.tests.unwritten.\(UUID().uuidString)"
        self.sender = sender
        self.topicStore = topicStore
        mirror.set(false)
        controller = LidGuardController(
            defaults: defaults,
            domain: self.domain,
            topicStore: topicStore,
            sleepSource: source,
            sender: sender,
            stayAwakeMirror: mirror,
            busyProvider: busy.provider(),
            now: { [clock] in clock.now }
        )
    }

    /// enabled ∧ usable topic ∧ primed, then register. The topic goes in
    /// through `setTopic` — the app's only way to change it (keychain, then
    /// memory) — and THEN the priming, which a changed topic clears.
    func arm(topic: String = "napcat-lid-8f3k2p") {
        defaults.set(true, forKey: DefaultsKey.lidGuardEnabled)
        controller.setTopic(topic)
        defaults.set(clock.now, forKey: DefaultsKey.lidGuardPrimedAt)
        controller.refreshArming()
    }
}

func withLidGuardHarness(
    sender: MessageSender = RecordingMessageSender(),
    topicStore: FakeTopicStore = FakeTopicStore(),
    _ body: (LidGuardHarness) -> Void
) {
    let defaults = ScratchDefaults()
    defer { defaults.discard() }
    body(LidGuardHarness(defaults: defaults, domain: defaults.suite, sender: sender, topicStore: topicStore))
}

// MARK: - Tests

/// Track B / B2 delivery behaviour: the IOKit message table, the
/// acknowledgment discipline, single-flight, the wall-clock cooldown across a
/// sleep gap, arming/disarming, and the test-send priming rule.
struct LidGuardControllerTests {
    // MARK: Message table

    /// The idle-sleep poll must be answered IMMEDIATELY and without evaluating
    /// anything — an unanswered CanSystemSleep delays every sleep on the
    /// machine, so an armed NapCat must be invisible here.
    @Test func canSystemSleepIsAllowedImmediatelyWithNoPolicy() {
        withLidGuardHarness { harness in
            let sender = harness.sender as! RecordingMessageSender
            harness.arm()
            let ack = harness.source.deliver(.canSystemSleep)
            #expect(ack.performedCount == 1)
            #expect(sender.sends.isEmpty)
            #expect(harness.busy.callCount == 0, "no policy evaluation on CanSystemSleep")
        }
    }

    @Test func willSleepWithAClaudeTaskSendsOnceAndAcknowledgesOnce() {
        withLidGuardHarness { harness in
            let sender = harness.sender as! RecordingMessageSender
            harness.arm()
            let ack = harness.source.deliver(.systemWillSleep)

            #expect(sender.sends.count == 1)
            #expect(sender.sends[0].destination
                    == NtfyDestination(server: "https://ntfy.sh", topic: "napcat-lid-8f3k2p"))
            #expect(sender.sends[0].kind == .lidAlert(busySessionCount: 1))
            #expect(ack.performedCount == 1)
            #expect(harness.controller.lastSendOutcome == .accepted)
            #expect(harness.controller.lastSendOutcomeAt == harness.clock.now)
        }
    }

    /// Ack exactly once, whichever path gets there: the fast path, the hold
    /// path, and the force-ack timer all funnel through the same token.
    @Test func acknowledgmentIsPerformedExactlyOnce() {
        withLidGuardHarness { harness in
            harness.arm()
            let ack = harness.source.deliver(.systemWillSleep)
            #expect(ack.performedCount == 1)
            // Simulate the force-ack timer firing after the handler already
            // acknowledged.
            ack.ack.allow()
            ack.ack.allow()
            #expect(ack.performedCount == 1)
            #expect(ack.ack.allowCallCount == 3)
        }
    }

    @Test func willSleepWithoutAClaudeTaskAcknowledgesAndSendsNothing() {
        withLidGuardHarness { harness in
            let sender = harness.sender as! RecordingMessageSender
            harness.arm()
            harness.busy.set(LidGuardBusySample(taskInFlight: false, sessionCount: 0))
            let ack = harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.isEmpty)
            #expect(ack.performedCount == 1)
        }
    }

    /// A busy sample that cannot be taken inside the budget must SKIP, never
    /// fire blind — and must still acknowledge.
    @Test func unavailableBusySampleSkipsButStillAcknowledges() {
        withLidGuardHarness { harness in
            let sender = harness.sender as! RecordingMessageSender
            harness.arm()
            harness.busy.set(nil)
            let ack = harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.isEmpty)
            #expect(ack.performedCount == 1)
        }
    }

    @Test func wakeEventsNeedNoAcknowledgmentAndSendNothing() {
        withLidGuardHarness { harness in
            let sender = harness.sender as! RecordingMessageSender
            harness.arm()
            let willPowerOn = harness.source.deliver(.systemWillPowerOn)
            let hasPoweredOn = harness.source.deliver(.systemHasPoweredOn)
            #expect(willPowerOn.performedCount == 0)
            #expect(hasPoweredOn.performedCount == 0)
            #expect(sender.sends.isEmpty)
        }
    }

    // MARK: Stay-awake mirror

    @Test func stayAwakeObservedTrueSuppressesTheAlert() {
        withLidGuardHarness { harness in
            let sender = harness.sender as! RecordingMessageSender
            harness.arm()
            harness.mirror.set(true)
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.isEmpty, "Stay Awake is on — the Mac is not sleeping on us")
        }
    }

    /// Unknown (pmset unreadable) fires: deliberate fail-toward-notify.
    @Test func unreadableStayAwakeStateStillFires() {
        withLidGuardHarness { harness in
            let sender = harness.sender as! RecordingMessageSender
            harness.arm()
            harness.mirror.set(nil)
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.count == 1)
        }
    }

    /// The guarded human error: Stay Awake toggled OFF seconds before the lid
    /// closes. The mirror is written at SleepStateController's choke point, so
    /// the gate sees `false`, not the stale `true`.
    @Test func aJustToggledOffStayAwakeStateIsVisibleToTheGate() {
        withLidGuardHarness { harness in
            let sender = harness.sender as! RecordingMessageSender
            harness.mirror.set(true)
            harness.arm()
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.isEmpty)

            // …user toggles Stay Awake off; the controller publishes it.
            let sleepController = SleepStateControllerMirrorProbe.publish(false, to: harness.mirror)
            #expect(sleepController == false)
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.count == 1)
        }
    }

    // MARK: Cooldown (wall clock across a sleep gap)

    @Test func cooldownBlocksARepeatThenExpiresAcrossAnOvernightSleep() {
        withLidGuardHarness { harness in
            let sender = harness.sender as! RecordingMessageSender
            harness.arm()
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.count == 1)

            // A dark wake a minute later must NOT double-notify.
            harness.clock.advance(60)
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.count == 1)

            // Overnight: a WALL clock has advanced 8 h while the Mac slept, so
            // the cooldown is genuinely over. (An uptime clock would still read
            // ~60 s here and the guard would never fire again.)
            harness.clock.advance(8 * 3_600)
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.count == 2)
        }
    }

    // MARK: Single flight

    @Test func aSecondAlertIsNeverSentWhileOneIsStillInFlight() {
        let deferredSender = DeferredMessageSender()
        withLidGuardHarness(sender: deferredSender) { harness in
            harness.arm()
            harness.source.deliver(.systemWillSleep)
            #expect(deferredSender.sends.count == 1)

            // Cooldown out of the way — the only remaining blocker is the send
            // that never completed.
            harness.clock.advance(LidGuardTuning.cooldownSeconds + 1)
            harness.source.deliver(.systemWillSleep)
            #expect(deferredSender.sends.count == 1, "single-flight must hold")

            // Waking clears the in-flight state (no retry-on-wake; the orphaned
            // request's outcome is still collected by the sender).
            harness.source.deliver(.systemHasPoweredOn)
            harness.clock.advance(LidGuardTuning.cooldownSeconds + 1)
            harness.source.deliver(.systemWillSleep)
            #expect(deferredSender.sends.count == 2)
        }
    }

    /// N1 (security review 2026-09-09): the cooldown is claimed BEFORE the
    /// publish, so a send the sender refuses SYNCHRONOUSLY — its own
    /// single-flight still holding an orphaned request, or an unusable address —
    /// used to spend the whole 15-minute window on a message that never left the
    /// Mac, silencing the next real sleep. An inline `sendFailed` now rolls the
    /// claim back.
    @Test func aSynchronouslyRefusedPublishDoesNotSpendTheCooldown() {
        let sender = RecordingMessageSender(outcome: .sendFailed("another message is still being sent"))
        withLidGuardHarness(sender: sender) { harness in
            harness.arm()
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.count == 1)
            #expect(harness.controller.lastSendOutcome == .sendFailed("another message is still being sent"))

            // Immediately again — well inside the cooldown. Because nothing was
            // published, the guard must still be allowed to try.
            harness.clock.advance(1)
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.count == 2, "a refused publish must not burn the cooldown")

            // …and once one is really accepted, the cooldown applies as usual.
            sender.setOutcome(.accepted)
            harness.clock.advance(1)
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.count == 3)
            harness.clock.advance(60)
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.count == 3, "an accepted publish spends the cooldown")
        }
    }

    /// The rollback is keyed on the OUTCOME, not on the timing: an outcome that
    /// means the request DID leave (unconfirmed) still spends the cooldown —
    /// "we do not know" must not become "send another one".
    @Test func anUnconfirmedPublishStillSpendsTheCooldown() {
        let sender = RecordingMessageSender(outcome: .timedOutUnconfirmed)
        withLidGuardHarness(sender: sender) { harness in
            harness.arm()
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.count == 1)
            harness.clock.advance(60)
            harness.source.deliver(.systemWillSleep)
            #expect(sender.sends.count == 1)
        }
    }

    // MARK: Arming

    /// The OFF and half-configured states must leave ZERO sleep-path
    /// footprint: no registration at all.
    @Test func theSleepHookIsRegisteredOnlyWhenFullyArmed() {
        withLidGuardHarness { harness in
            let controller = harness.controller
            controller.refreshArming()
            #expect(!harness.source.isRunning, "off → nothing registered")

            controller.setEnabled(true)
            #expect(controller.armingState == .needsTopic)
            #expect(!harness.source.isRunning)

            controller.setTopic("napcat-lid-8f3k2p")
            #expect(controller.armingState == .needsTestSend)
            #expect(!harness.source.isRunning, "an unprimed feature must not register")

            // A successful test send primes it — and only then do we register.
            controller.sendTestMessage()
            #expect(controller.armingState == .armed)
            #expect(harness.source.isRunning)
            #expect(controller.isObservingSleep)

            controller.setEnabled(false)
            #expect(!harness.source.isRunning)
            #expect(harness.source.stopCount == 1)
        }
    }

    @Test func repeatedRefreshDoesNotReRegister() {
        withLidGuardHarness { harness in
            harness.arm()
            harness.controller.refreshArming()
            harness.controller.refreshArming()
            #expect(harness.source.startCount == 1)
        }
    }

    @Test func shutdownDropsTheRegistration() {
        withLidGuardHarness { harness in
            harness.arm()
            #expect(harness.source.isRunning)
            harness.controller.disarmForShutdown()
            #expect(!harness.source.isRunning)
        }
    }

    /// Defense in depth: even if a notification somehow reached a disarmed
    /// controller, the gate refuses and the power change is still acknowledged.
    @Test func aDisarmedControllerRefusesButStillAcknowledges() {
        withLidGuardHarness { harness in
            let sender = harness.sender as! RecordingMessageSender
            let recorder = AckRecorder()
            harness.controller.handle(.systemWillSleep, ack: recorder.ack)
            #expect(sender.sends.isEmpty)
            #expect(recorder.performedCount == 1)
        }
    }

    // MARK: Test send / priming

    @Test func onlyASuccessfulTestSendPrimesTheFeature() {
        let sender = RecordingMessageSender(outcome: .rejected(404))
        withLidGuardHarness(sender: sender) { harness in
            let controller = harness.controller
            controller.setEnabled(true)
            controller.setTopic("napcat-lid-8f3k2p")

            controller.sendTestMessage()
            #expect(sender.sends.count == 1)
            #expect(sender.sends[0].kind == .test)
            #expect(controller.primedAt == 0, "a refused publish must not arm anything")
            #expect(controller.armingState == .needsTestSend)
            #expect(controller.lastSendOutcome == .rejected(404))

            sender.setOutcome(.accepted)
            controller.sendTestMessage()
            #expect(controller.primedAt == harness.clock.now)
            #expect(controller.armingState == .armed)
        }
    }

    /// An UNCONFIRMED publish must not prime either: "we do not know" is not a
    /// proof that the phone got it.
    @Test func anUnconfirmedTestSendDoesNotPrime() {
        let sender = RecordingMessageSender(outcome: .timedOutUnconfirmed)
        withLidGuardHarness(sender: sender) { harness in
            harness.controller.setEnabled(true)
            harness.controller.setTopic("napcat-lid-8f3k2p")
            harness.controller.sendTestMessage()
            #expect(harness.controller.primedAt == 0)
            #expect(harness.controller.armingState == .needsTestSend)
        }
    }

    /// A test send that lands AFTER the user changed the topic must never arm
    /// the new (untested) one — otherwise a mistyped topic could be trusted
    /// with the lid-close message without anyone ever proving it works.
    @Test func aLateTestSendNeverPrimesADifferentTopic() {
        let sender = DeferredMessageSender()
        withLidGuardHarness(sender: sender) { harness in
            let controller = harness.controller
            controller.setEnabled(true)
            controller.setTopic("napcat-first-topic")
            controller.sendTestMessage()
            #expect(sender.sends.count == 1)
            #expect(sender.sends[0].destination.topic == "napcat-first-topic")

            // The user re-opens the editor and switches topic while the first
            // test is still in flight.
            controller.setTopic("napcat-second-topic")
            #expect(controller.primedAt == 0)

            // Now the FIRST test's success arrives.
            sender.completeAll(.accepted)
            #expect(controller.primedAt == 0, "the tested topic is no longer the stored one")
            #expect(controller.armingState == .needsTestSend)
            #expect(!harness.source.isRunning)
        }
    }

    /// The same rule for the SERVER half of the destination.
    @Test func aLateTestSendNeverPrimesADifferentServer() {
        let sender = DeferredMessageSender()
        withLidGuardHarness(sender: sender) { harness in
            let controller = harness.controller
            controller.setEnabled(true)
            controller.setTopic("napcat-lid-8f3k2p")
            controller.sendTestMessage()
            #expect(sender.sends[0].destination.server == "https://ntfy.sh")

            controller.setServer("https://ntfy.example.com")
            sender.completeAll(.accepted)
            #expect(controller.primedAt == 0, "the tested server is no longer the stored one")
            #expect(controller.armingState == .needsTestSend)
        }
    }

    /// …and the ordinary case still primes.
    @Test func aTestSendForTheStoredDestinationPrimesOnCompletion() {
        let sender = DeferredMessageSender()
        withLidGuardHarness(sender: sender) { harness in
            harness.controller.setEnabled(true)
            harness.controller.setTopic("napcat-lid-8f3k2p")
            harness.controller.sendTestMessage()
            sender.completeAll(.accepted)
            #expect(harness.controller.primedAt == harness.clock.now)
            #expect(harness.controller.armingState == .armed)
        }
    }

    @Test func changingTheTopicRequiresANewTestSend() {
        withLidGuardHarness { harness in
            harness.arm()
            #expect(harness.controller.armingState == .armed)

            harness.controller.setTopic("napcat-other-topic")
            #expect(harness.controller.storedTopic == "napcat-other-topic")
            #expect(harness.controller.primedAt == 0)
            #expect(harness.controller.armingState == .needsTestSend)
            #expect(!harness.source.isRunning, "changing the topic disarms until re-primed")
        }
    }

    @Test func changingTheServerRequiresANewTestSend() {
        withLidGuardHarness { harness in
            harness.arm()
            #expect(harness.controller.storedServer == LidGuardTuning.defaultNtfyServer)

            #expect(harness.controller.setServer("https://ntfy.example.com:8443/")
                    == .valid("https://ntfy.example.com:8443"))
            #expect(harness.controller.storedServer == "https://ntfy.example.com:8443")
            #expect(harness.controller.primedAt == 0)
            #expect(harness.controller.armingState == .needsTestSend)
            #expect(!harness.source.isRunning)
        }
    }

    /// Re-saving the SAME values must not disarm a working configuration.
    @Test func reSavingTheSameSettingsKeepsThePriming() {
        withLidGuardHarness { harness in
            harness.arm()
            let primed = harness.controller.primedAt
            harness.controller.setTopic("  napcat-lid-8f3k2p  ")
            harness.controller.setServer("https://ntfy.sh")
            #expect(harness.controller.primedAt == primed)
            #expect(harness.controller.armingState == .armed)
            #expect(harness.source.isRunning)
        }
    }

    /// Clearing the server field reverts to the public instance.
    @Test func clearingTheServerFallsBackToThePublicInstance() {
        withLidGuardHarness { harness in
            harness.controller.setServer("https://ntfy.example.com")
            #expect(harness.controller.storedServer == "https://ntfy.example.com")
            #expect(harness.controller.setServer("") == .empty)
            #expect(harness.controller.storedServer == LidGuardTuning.defaultNtfyServer)
        }
    }

    @Test func anUnusableTopicIsNotStoredAndSendsNothing() {
        withLidGuardHarness { harness in
            let sender = harness.sender as! RecordingMessageSender
            harness.arm()
            #expect(harness.controller.setTopic("bad/topic") == .invalid)
            #expect(harness.controller.storedTopic == "napcat-lid-8f3k2p", "the previous value is kept")
            #expect(harness.topicStore.storedValue == "napcat-lid-8f3k2p", "nor is the keychain touched")
            #expect(sender.sends.isEmpty)
        }
        // And an unusable STORED value (a hand edit in Keychain Access) keeps
        // the feature inert from launch on.
        withLidGuardHarness(topicStore: FakeTopicStore("bad/topic")) { harness in
            let sender = harness.sender as! RecordingMessageSender
            harness.defaults.set(true, forKey: DefaultsKey.lidGuardEnabled)
            harness.defaults.set(harness.clock.now, forKey: DefaultsKey.lidGuardPrimedAt)
            #expect(harness.controller.storedTopic == "bad/topic", "read raw, so the menu can say it is unusable")
            #expect(harness.controller.armingState == .needsTopic)
            harness.controller.sendTestMessage()
            #expect(sender.sends.isEmpty)
        }
    }

    @Test func anUnusableServerIsNotStoredAndSendsNothing() {
        withLidGuardHarness { harness in
            let sender = harness.sender as! RecordingMessageSender
            harness.arm()
            #expect(harness.controller.setServer("http://ntfy.sh") == .invalid)
            #expect(harness.controller.storedServer == LidGuardTuning.defaultNtfyServer,
                    "the previous value is kept")

            harness.defaults.set("http://ntfy.sh", forKey: DefaultsKey.lidGuardNtfyServer)
            #expect(harness.controller.armingState == .needsTopic)
            harness.controller.sendTestMessage()
            #expect(sender.sends.isEmpty)
        }
    }

    // MARK: Issue #103 — the topic is in the keychain, read once, kept in memory

    /// Saving goes keychain first, memory second: a new topic is written to
    /// the store, an unchanged one touches nothing, a cleared one deletes the
    /// item. Each CHANGE clears the priming, as before.
    @Test func savingTheTopicWritesTheKeychainOnlyWhenItChanges() {
        withLidGuardHarness { harness in
            let store = harness.topicStore
            harness.arm()
            #expect(store.storedValue == "napcat-lid-8f3k2p")
            #expect(store.writeCount == 1)

            harness.controller.setTopic("  napcat-lid-8f3k2p  ")
            #expect(store.writeCount == 1, "an unchanged topic is not rewritten")
            #expect(harness.controller.armingState == .armed)

            harness.controller.setTopic("napcat-other-topic")
            #expect(store.storedValue == "napcat-other-topic" && store.writeCount == 2)
            #expect(harness.controller.primedAt == 0)

            #expect(harness.controller.setTopic("") == .empty)
            #expect(store.storedValue == nil && store.deleteCount == 1, "clearing the topic deletes the item")
            #expect(harness.controller.storedTopic == "")
            harness.controller.setTopic("")
            #expect(store.deleteCount == 1, "an already-empty topic deletes nothing")
            #expect(!harness.controller.topicSaveFailed)
        }
    }

    /// If the keychain refuses the save, NOTHING changes: the previous topic
    /// stays in memory and in the keychain, still primed and armed — and the
    /// controller says so, so the editor can come back instead of closing.
    @Test func aRefusedKeychainSaveKeepsThePreviousTopicAndItsPriming() {
        withLidGuardHarness { harness in
            let store = harness.topicStore
            harness.arm()
            let primed = harness.controller.primedAt
            store.setFailWrites(true)
            store.setFailDeletes(true)

            #expect(harness.controller.setTopic("napcat-new-5r2t8y") == .valid("napcat-new-5r2t8y"))
            #expect(harness.controller.topicSaveFailed)
            #expect(harness.controller.storedTopic == "napcat-lid-8f3k2p")
            #expect(harness.controller.primedAt == primed)
            #expect(harness.controller.armingState == .armed)
            #expect(harness.source.isRunning)

            harness.controller.setTopic("")
            #expect(harness.controller.topicSaveFailed, "a refused delete is a refused save too")
            #expect(harness.controller.storedTopic == "napcat-lid-8f3k2p")

            #expect(harness.controller.setTopic("bad/topic") == .invalid)
            #expect(!harness.controller.topicSaveFailed, "each save reports for itself")

            store.setFailWrites(false)
            harness.controller.setTopic("napcat-new-5r2t8y")
            #expect(!harness.controller.topicSaveFailed)
            #expect(harness.controller.storedTopic == "napcat-new-5r2t8y")
            #expect(harness.controller.primedAt == 0)
        }
    }

    /// The runtime half of LidGuardStructureTests' sleep-path lint: after the
    /// ONE startup read, no number of sleeps, polls or wakes touches the
    /// store again, and a change made behind the app's back is invisible to
    /// the alert — the sleep path publishes to the in-memory topic.
    @Test func theSleepPathReadsTheInMemoryTopicNeverTheStore() {
        let store = FakeTopicStore("napcat-lid-8f3k2p")
        withLidGuardHarness(topicStore: store) { harness in
            let sender = harness.sender as! RecordingMessageSender
            #expect(store.readCount == 1, "one read, at construction")
            harness.arm()
            #expect(store.writeCount == 0, "arming with the same topic writes nothing")

            store.replaceValue("napcat-changed-elsewhere")
            for _ in 0..<3 {
                harness.source.deliver(.canSystemSleep)
                harness.source.deliver(.systemWillSleep)
                harness.source.deliver(.systemWillPowerOn)
                harness.source.deliver(.systemHasPoweredOn)
                harness.clock.advance(LidGuardTuning.cooldownSeconds + 1)
            }
            #expect(sender.sends.count == 3)
            #expect(sender.sends.allSatisfy { $0.destination.topic == "napcat-lid-8f3k2p" })
            #expect(store.readCount == 1 && store.writeCount == 0 && store.deleteCount == 0,
                    "the sleep path never reaches the store")
        }
    }

    // MARK: Track C finish alert — own toggle, SHARED destination + priming

    /// The two toggles are independent: lid OFF + finish ON with a valid,
    /// primed destination arms the finish alert only — and the finish toggle
    /// never registers the lid guard's IOKit sleep hook.
    @Test func theFinishAlertArmsOnItsOwnToggleWithTheLidGuardOff() {
        withLidGuardHarness { harness in
            harness.controller.setTopic("napcat-lid-8f3k2p")
            harness.defaults.set(harness.clock.now, forKey: DefaultsKey.lidGuardPrimedAt)
            harness.controller.setFinishAlertEnabled(true)

            #expect(harness.controller.finishAlertArmingState == .armed)
            #expect(harness.controller.armingState == .off, "the lid guard keeps its own toggle")
            #expect(!harness.source.isRunning, "the finish toggle must not register the sleep hook")
        }
    }

    @Test func theFinishAlertNeedsTheSharedTestSend() {
        withLidGuardHarness { harness in
            harness.controller.setFinishAlertEnabled(true)
            harness.controller.setTopic("napcat-lid-8f3k2p")
            #expect(harness.controller.primedAt == 0)
            #expect(harness.controller.finishAlertArmingState == .needsTestSend)

            // The ONE priming test send arms both features.
            harness.controller.setEnabled(true)
            harness.controller.sendTestMessage()
            #expect(harness.controller.finishAlertArmingState == .armed)
            #expect(harness.controller.armingState == .armed)
        }
    }

    @Test func theFinishAlertNeedsTheSharedTopic() {
        withLidGuardHarness { harness in
            harness.controller.setFinishAlertEnabled(true)
            #expect(harness.controller.finishAlertArmingState == .needsTopic)
            // An unusable stored server is "no destination" for both features.
            harness.controller.setTopic("napcat-lid-8f3k2p")
            harness.defaults.set(harness.clock.now, forKey: DefaultsKey.lidGuardPrimedAt)
            harness.defaults.set("http://ntfy.sh", forKey: DefaultsKey.lidGuardNtfyServer)
            #expect(harness.controller.finishAlertArmingState == .needsTopic)
        }
    }

    /// Finish toggle off ⇒ `.off`, even with the lid guard fully armed.
    @Test func theFinishAlertIsOffWhenItsToggleIsOff() {
        withLidGuardHarness { harness in
            harness.arm()
            #expect(harness.controller.armingState == .armed)
            #expect(!harness.controller.finishAlertEnabled)
            #expect(harness.controller.finishAlertArmingState == .off)

            harness.controller.setFinishAlertEnabled(true)
            #expect(harness.controller.finishAlertArmingState == .armed)
            harness.controller.setFinishAlertEnabled(false)
            #expect(harness.controller.finishAlertArmingState == .off)
            #expect(harness.controller.armingState == .armed, "the lid guard is unaffected")
            #expect(harness.source.isRunning, "…and so is its sleep registration")
        }
    }

    /// The toggle persists under its own key and round-trips across a
    /// relaunch (a second controller on the same defaults).
    @Test func theFinishAlertTogglePersistsAndRoundTrips() {
        withLidGuardHarness { harness in
            harness.controller.setFinishAlertEnabled(true)
            #expect(harness.defaults.bool(forKey: DefaultsKey.claudeFinishAlertEnabled))
            #expect(harness.defaults.object(forKey: DefaultsKey.lidGuardEnabled) == nil)
            let relaunched = LidGuardHarness(defaults: harness.defaults, sender: RecordingMessageSender())
            #expect(relaunched.controller.finishAlertEnabled)

            harness.controller.setFinishAlertEnabled(false)
            #expect(harness.defaults.object(forKey: DefaultsKey.claudeFinishAlertEnabled) as? Bool == false)
            #expect(!relaunched.controller.finishAlertEnabled)
        }
    }

    /// SHARED priming: changing the topic or the server clears `primedAt`, so
    /// both features disarm together until the next successful test send.
    @Test func changingTheSharedDestinationDisarmsBothFeatures() {
        withLidGuardHarness { harness in
            harness.arm()
            harness.controller.setFinishAlertEnabled(true)
            #expect(harness.controller.finishAlertArmingState == .armed)

            harness.controller.setTopic("napcat-other-topic")
            #expect(harness.controller.armingState == .needsTestSend)
            #expect(harness.controller.finishAlertArmingState == .needsTestSend)

            harness.controller.sendTestMessage()
            #expect(harness.controller.finishAlertArmingState == .armed)

            harness.controller.setServer("https://ntfy.example.com")
            #expect(harness.controller.armingState == .needsTestSend)
            #expect(harness.controller.finishAlertArmingState == .needsTestSend)
        }
    }

    /// Track C wiring: the arming-refresh hook runs at the END of EVERY
    /// `refreshArming()` — including the "already registered" early return
    /// and the priming that completes inside the test-send callback — so any
    /// toggle / topic / server / priming change reconciles the finish alert.
    @Test func theArmingRefreshHookRunsAfterEveryRefresh() {
        final class HookCounter: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            private var sawRegistered: [Bool] = []
            func bump(registered: Bool) {
                lock.lock()
                value += 1
                sawRegistered.append(registered)
                lock.unlock()
            }
            var count: Int {
                lock.lock()
                defer { lock.unlock() }
                return value
            }
            var registrations: [Bool] {
                lock.lock()
                defer { lock.unlock() }
                return sawRegistered
            }
        }
        withLidGuardHarness { harness in
            let counter = HookCounter()
            let source = harness.source
            harness.controller.setArmingRefreshHook { counter.bump(registered: source.isRunning) }

            harness.controller.refreshArming()                    // not armed
            #expect(counter.count == 1)
            harness.arm()                                         // setTopic (not primed yet), then registers
            #expect(counter.count == 3)
            #expect(counter.registrations == [false, false, true], "the hook runs AFTER the registration change")
            harness.controller.refreshArming()                    // already registered (early return)
            #expect(counter.count == 4)
            harness.controller.setFinishAlertEnabled(true)
            #expect(counter.count == 5)
            harness.controller.setTopic("napcat-other-topic")     // clears priming
            #expect(counter.count == 6)
            harness.controller.sendTestMessage()                  // primes (inline completion)
            #expect(counter.count == 7)
            harness.controller.setServer("https://ntfy.example.com") // clears priming → deregisters
            #expect(counter.count == 8)
            #expect(counter.registrations.last == false)
            harness.controller.setEnabled(false)                  // already deregistered (early return)
            #expect(counter.count == 9)

            harness.controller.setArmingRefreshHook(nil)
            harness.controller.refreshArming()
            #expect(counter.count == 9, "a cleared hook is never called")
        }
    }
}

/// Small shim so the mirror test reads like the real publish path.
enum SleepStateControllerMirrorProbe {
    static func publish(_ value: Bool?, to mirror: ObservedStayAwakeMirror) -> Bool? {
        mirror.set(value)
        return mirror.value
    }
}

// MARK: - F4: the secrets the remote-approvals gate looks for

/// One way a launch finds the alert-topic item (and the plaintext value an
/// older build left, which the launch moves first), and what remote
/// approvals read it as. Synthetic values only; fakes only.
struct TopicItemRow: Sendable, CustomTestStringConvertible {
    enum Reading: Equatable, Sendable {
        case absent
        case value(String)
        case unreadable
    }

    let name: String
    /// The plaintext value under the retired defaults key (nil: none).
    var legacy: String? = nil
    /// The keychain item's value (nil: no item).
    var item: String? = nil
    /// What every read of the item answers instead (nil: the item).
    var readAnswer: TopicStoreRead? = nil
    var failWrites = false
    var failDeletes = false
    /// What remote approvals read.
    let reading: Reading
    /// The topic the alerts are sent to this session (nil: none), as before.
    let sentTo: String?

    var testDescription: String { name }

    static let topic = "napcat-lid-8f3k2p"

    static let all: [TopicItemRow] = [
        TopicItemRow(name: "no item", reading: .absent, sentTo: nil),
        TopicItemRow(name: "an item with a valid value", item: topic, reading: .value(topic), sentTo: topic),
        TopicItemRow(name: "an empty item", item: "", reading: .unreadable, sentTo: nil),
        TopicItemRow(name: "an item of spaces", item: "   ", reading: .unreadable, sentTo: nil),
        TopicItemRow(name: "not in normal form: a leading space", item: " " + topic, reading: .unreadable, sentTo: topic),
        TopicItemRow(name: "not in normal form: a trailing newline", item: topic + "\n", reading: .unreadable, sentTo: topic),
        TopicItemRow(name: "not in normal form: tabs", item: "\t" + topic + "\t", reading: .unreadable, sentTo: topic),
        TopicItemRow(name: "not valid: a slash", item: "napcat/lid", reading: .unreadable, sentTo: nil),
        TopicItemRow(name: "not valid: over 64 characters", item: String(repeating: "a", count: 65),
                     reading: .unreadable, sentTo: nil),
        TopicItemRow(name: "not valid: outside ASCII", item: "napcät", reading: .unreadable, sentTo: nil),
        TopicItemRow(name: "an item the keychain did not return", item: topic,
                     readAnswer: .failed(status: errSecUserCanceled), reading: .unreadable, sentTo: nil),
        TopicItemRow(name: "an item that is not text", item: topic,
                     readAnswer: .failed(status: errSecDecode), reading: .unreadable, sentTo: nil),
        TopicItemRow(name: "moved: a valid value", legacy: topic, reading: .value(topic), sentTo: topic),
        TopicItemRow(name: "moved: an empty value (the item deleted)", legacy: "", item: "napcat-older-2b7x5c",
                     reading: .absent, sentTo: nil),
        TopicItemRow(name: "moved: not in normal form", legacy: topic + " ", reading: .unreadable, sentTo: topic),
        TopicItemRow(name: "kept: a valid value", legacy: topic, failWrites: true, reading: .unreadable, sentTo: topic),
        TopicItemRow(name: "kept: a valid value, the item holding another", legacy: topic, item: "napcat-older-2b7x5c",
                     failWrites: true, reading: .unreadable, sentTo: topic),
        TopicItemRow(name: "kept: the read-back differs", legacy: topic,
                     readAnswer: .found("napcat-older-2b7x5c"), reading: .unreadable, sentTo: topic),
        TopicItemRow(name: "kept: the read-back fails", legacy: topic,
                     readAnswer: .failed(status: errSecInteractionNotAllowed), reading: .unreadable, sentTo: topic),
        TopicItemRow(name: "kept: an empty value", legacy: "", item: "napcat-older-2b7x5c", failDeletes: true,
                     reading: .unreadable, sentTo: nil),
        TopicItemRow(name: "kept: not in normal form", legacy: " " + topic, failWrites: true,
                     reading: .unreadable, sentTo: topic),
    ]

    /// Whether the launch's move writes the item: only one the keychain
    /// accepts (a write, or a delete for an empty value).
    var moveWrites: Bool {
        guard let legacy else { return false }
        return legacy.isEmpty ? !failDeletes : !failWrites
    }

    /// A lid guard launched over this row's defaults and store (both fakes:
    /// an isolated suite and a `FakeTopicStore`).
    func launch(_ body: (LidGuardHarness) -> Void) {
        let defaults = ScratchDefaults()
        defer { defaults.discard() }
        if let legacy { defaults.set(legacy, forKey: RetiredDefaultsKey.lidGuardNtfyTopic) }
        let store = FakeTopicStore(item)
        store.setFailWrites(failWrites)
        store.setFailDeletes(failDeletes)
        if let readAnswer { store.setReadAnswer(readAnswer) }
        body(LidGuardHarness(defaults: defaults, domain: defaults.suite, sender: RecordingMessageSender(), topicStore: store))
    }

    /// The floor's topic as a `Reading` (its bytes as text: the rows' values
    /// are ASCII).
    static func reading(_ topic: ApprovalFloorTopic) -> Reading {
        switch topic {
        case .absent: return .absent
        case .value(let bytes): return .value(String(decoding: bytes, as: UTF8.self))
        case .unreadable: return .unreadable
        }
    }
}

/// The lid guard owns the topic, so it answers what the category gate must
/// keep on the Mac: the in-memory topic, exactly the value the alerts are
/// sent to; nothing when there is no item — and nil (fail closed) while an
/// item exists that holds no valid value this session could read, or the
/// launch could not finish moving the topic into the keychain, until a new
/// topic is saved.
struct LidGuardApprovalSecretsTests {
    /// An alert-topic item that exists reads as unreadable unless it holds a
    /// valid value, read from the item itself at launch; that value is
    /// handed over exactly as the alerts are sent to it, and only no item at
    /// all is absent. A launch that could not finish the move reads as
    /// unreadable. The alerts' own topic is what it was, and only a move the
    /// keychain accepts writes the item.
    @Test(arguments: TopicItemRow.all)
    func anAlertTopicItemReadsAsUnreadableUnlessItHoldsAValidValue(_ row: TopicItemRow) {
        row.launch { harness in
            let secrets = harness.controller.approvalSecrets
            #expect(TopicItemRow.reading(ApprovalIntake.floorTopic(secrets)) == row.reading)
            switch row.reading {
            case .absent: #expect(secrets == [])
            case .value(let value): #expect(secrets == [value])
            case .unreadable: #expect(secrets == nil)
            }
            #expect(harness.controller.storedDestination?.topic == row.sentTo, "the alerts are sent where they were")
            if case .value(let value) = row.reading {
                #expect(harness.controller.storedDestination?.topic == value, "the gate is handed the value alerts are sent to")
            }
            if !row.moveWrites {
                #expect(harness.topicStore.storedValue == row.item, "the launch leaves the item as it was")
            }
        }
    }

    /// Saving a valid topic over an item that held no valid value makes it
    /// known; clearing it deletes the item, and then there is none.
    @Test func aSavedTopicReplacesAnItemWithNoValidValue() {
        TopicItemRow(name: "an empty item", item: "", reading: .unreadable, sentTo: nil).launch { harness in
            #expect(harness.controller.approvalSecrets == nil)
            harness.controller.setTopic("")
            #expect(harness.controller.approvalSecrets == nil, "an empty save over an empty item touches nothing")
            #expect(harness.topicStore.storedValue == "")
            harness.controller.setTopic("napcat-new-2m8x4k")
            #expect(harness.controller.approvalSecrets == ["napcat-new-2m8x4k"])
        }
        TopicItemRow(name: "not in normal form", item: " " + TopicItemRow.topic, reading: .unreadable,
                     sentTo: TopicItemRow.topic).launch { harness in
            harness.controller.setTopic("")
            #expect(harness.topicStore.storedValue == nil, "cleared: the item is deleted")
            #expect(harness.controller.approvalSecrets == [], "and then there is none")
        }
    }

    /// Over every launch the gate reads as unreadable, a save the keychain
    /// refuses changes nothing: the gate is still told unreadable and the
    /// alerts keep their topic. A saved topic is then what the gate is
    /// handed.
    @Test(arguments: TopicItemRow.all.filter { $0.reading == .unreadable })
    func anUnreadableTopicStaysUnreadableUntilATopicIsSaved(_ row: TopicItemRow) {
        row.launch { harness in
            let store = harness.topicStore
            let item = store.storedValue
            store.setFailWrites(true)
            #expect(harness.controller.setTopic("napcat-new-2m8x4k") == .valid("napcat-new-2m8x4k"))
            #expect(harness.controller.topicSaveFailed)
            #expect(harness.controller.approvalSecrets == nil, "a refused save changes nothing")
            #expect(harness.controller.storedDestination?.topic == row.sentTo, "the alerts keep their topic")
            #expect(store.storedValue == item)

            store.setFailWrites(false)
            harness.controller.setTopic("napcat-new-2m8x4k")
            #expect(!harness.controller.topicSaveFailed)
            #expect(harness.controller.approvalSecrets == ["napcat-new-2m8x4k"], "a saved topic is what the gate is handed")
            #expect(harness.controller.storedDestination?.topic == "napcat-new-2m8x4k")
            #expect(store.storedValue == "napcat-new-2m8x4k")
        }
    }

    /// After a launch that could not finish moving the topic into the
    /// keychain, the gate is told unreadable while the session holds the
    /// value that launch kept: re-saving that value touches nothing (an
    /// unchanged topic is never rewritten), so it stays unreadable until a
    /// relaunch, which retries the move and hands over the value it moved. A
    /// cleared topic deletes the item, and then there is none.
    @Test func aSaveAfterAnUnfinishedMoveDecidesWhatTheGateIsTold() {
        let kept = TopicItemRow(name: "kept: a valid value, the item holding another", legacy: TopicItemRow.topic,
                                item: "napcat-older-2b7x5c", failWrites: true, reading: .unreadable,
                                sentTo: TopicItemRow.topic)
        kept.launch { harness in
            let store = harness.topicStore
            store.setFailWrites(false)
            let writes = store.writeCount
            #expect(harness.controller.setTopic(TopicItemRow.topic) == .valid(TopicItemRow.topic))
            #expect(store.writeCount == writes, "re-saving the kept value touches nothing")
            #expect(harness.controller.approvalSecrets == nil, "so the gate is still told unreadable")
            #expect(store.storedValue == "napcat-older-2b7x5c")
            #expect(harness.controller.storedDestination?.topic == TopicItemRow.topic)

            let relaunch = LidGuardHarness(defaults: harness.defaults, domain: harness.domain,
                                           sender: RecordingMessageSender(), topicStore: store)
            #expect(relaunch.controller.approvalSecrets == [TopicItemRow.topic], "the relaunch finishes the move")
            #expect(store.storedValue == TopicItemRow.topic)
        }
        kept.launch { harness in
            harness.controller.setTopic("")
            #expect(harness.topicStore.storedValue == nil, "cleared: the item is deleted")
            #expect(harness.controller.approvalSecrets == [], "and then there is none")
        }
    }

    @Test func theTopicIsTheSecretAndNoTopicIsNone() {
        withLidGuardHarness(topicStore: FakeTopicStore("napcat-lid-8f3k2p")) { harness in
            #expect(harness.controller.approvalSecrets == ["napcat-lid-8f3k2p"])
        }
        withLidGuardHarness(topicStore: FakeTopicStore()) { harness in
            #expect(harness.controller.approvalSecrets == [], "no topic configured: nothing to withhold, not nil")
        }
    }

    @Test(arguments: [errSecDecode, errSecUserCanceled, errSecInteractionNotAllowed, errSecAuthFailed])
    func anUnreadableTopicFailsClosedUntilANewOneIsSaved(_ status: OSStatus) {
        let store = FakeTopicStore("napcat-lid-8f3k2p")
        store.setReadAnswer(.failed(status: status))
        withLidGuardHarness(topicStore: store) { harness in
            #expect(harness.controller.storedTopic == "", "the session starts without the topic")
            #expect(harness.controller.approvalSecrets == nil, "the gate cannot look for a topic it does not know")

            store.setFailWrites(true)
            harness.controller.setTopic("napcat-new-2m8x4k")
            #expect(harness.controller.topicSaveFailed)
            #expect(harness.controller.approvalSecrets == nil, "a refused save changes nothing")

            store.setFailWrites(false)
            harness.controller.setTopic("napcat-new-2m8x4k")
            #expect(harness.controller.approvalSecrets == ["napcat-new-2m8x4k"], "a saved topic is known again")
        }
    }
}

// MARK: - #262: a topic saved or cleared after an unfinished move survives a relaunch

/// The NAMES of the keys a test's defaults were asked to remove — never a
/// value — so a test can tell a removal that never ran from one that found
/// nothing to remove.
final class RemovalRecord {
    private let lock = NSLock()
    private var removed: [String] = []
    private var refusing = false

    func count(of key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return removed.filter { $0 == key }.count
    }

    func refuse(_ on: Bool) {
        lock.lock()
        refusing = on
        lock.unlock()
    }

    /// Records the name; false when removals are refused.
    func takes(_ key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        removed.append(key)
        return !refusing
    }
}

/// Defaults over a real suite that record the names of the keys removed
/// through them. `refuseRemovals(true)` makes each removal record its name
/// and remove nothing: a delete that does not take.
final class RemovalRecordingDefaults: UserDefaults {
    private let record = RemovalRecord()

    func removals(of key: String) -> Int { record.count(of: key) }
    func refuseRemovals(_ on: Bool) { record.refuse(on) }

    override func removeObject(forKey defaultName: String) {
        if record.takes(defaultName) { super.removeObject(forKey: defaultName) }
    }
}

/// The same over a test's own `ScratchDefaults`.
final class RemovalRecordingScratchDefaults: ScratchDefaults {
    private let record = RemovalRecord()

    func removals(of key: String) -> Int { record.count(of: key) }
    func refuseRemovals(_ on: Bool) { record.refuse(on) }

    override func removeObject(forKey defaultName: String) {
        if record.takes(defaultName) { super.removeObject(forKey: defaultName) }
    }
}

/// One Mac across launches: an isolated defaults suite and one fake
/// keychain item, both kept from launch to launch. Each `launch()` builds
/// what a launch does: fresh defaults over the suite — the app's own
/// domain — searching `alsoSearched` too, when set, standing in for
/// another domain in the search list, and a fresh lid guard over them and
/// the item.
struct TopicRelaunches {
    let own: ScratchDefaults
    let store: FakeTopicStore
    let alsoSearched: String?

    var suite: String { own.suite }

    func launch() -> (harness: LidGuardHarness, defaults: RemovalRecordingScratchDefaults) {
        let defaults = RemovalRecordingScratchDefaults(over: own)
        if let alsoSearched { defaults.addSuite(named: alsoSearched) }
        return (LidGuardHarness(defaults: defaults, domain: suite, sender: RecordingMessageSender(), topicStore: store),
                defaults)
    }
}

/// `body` over a second isolated suite holding `value` under the retired
/// topic key: another domain for a `TopicRelaunches` to search. Its domain
/// is removed again afterwards.
func withAnotherDomain(holding value: String, _ body: (String) -> Void) {
    let outside = ScratchDefaults()
    defer { outside.discard() }
    outside.set(value, forKey: RetiredDefaultsKey.lidGuardNtfyTopic)
    body(outside.suite)
}

/// `body` over one Mac whose defaults hold `legacy` under the retired key
/// (nil: no key) and whose keychain item holds `item` (nil: no item).
func withTopicRelaunches(legacy: String?, item: String?, alsoSearched: String? = nil,
                         _ body: (TopicRelaunches) -> Void) {
    let seed = ScratchDefaults()
    defer { seed.discard() }
    if let legacy { seed.set(legacy, forKey: RetiredDefaultsKey.lidGuardNtfyTopic) }
    body(TopicRelaunches(own: seed, store: FakeTopicStore(item), alsoSearched: alsoSearched))
}

/// Issue #262: a launch that could not finish moving the topic into the
/// keychain keeps the plaintext copy, for the next launch to retry. A topic
/// the user then saves or clears, once the keychain accepts it, retires
/// that copy, so the next launch reads the user's choice and moves nothing
/// over it. A save the keychain refuses keeps the copy, and the next launch
/// retries the move as before. Synthetic values; fakes only.
struct TopicSavedAfterAnUnfinishedMoveTests {
    static let kept = "alerts-kept-4k8q2z"
    static let older = "alerts-older-2b7x5c"
    static let rotated = "alerts-rotated-7q4w2e"
    static let legacyKey = RetiredDefaultsKey.lidGuardNtfyTopic

    typealias Launch = (harness: LidGuardHarness, defaults: RemovalRecordingScratchDefaults)

    /// How a launch's read-back of the topic it moved can fail to match.
    enum ReadBack: CaseIterable {
        case anotherValue, nothing, failure

        var answer: TopicStoreRead {
            switch self {
            case .anotherValue: return .found(TopicSavedAfterAnUnfinishedMoveTests.older)
            case .nothing: return .notFound
            case .failure: return .failed(status: errSecInteractionNotAllowed)
            }
        }
    }

    /// A launch whose move `unfinish` leaves unfinished — by default the
    /// keychain refuses the write — after which the keychain answers as
    /// usual again: the alerts keep the plaintext `value`, the gate is told
    /// unreadable, and the key stays.
    private func keptLaunch(_ mac: TopicRelaunches, value: String = Self.kept,
                            unfinish: (FakeTopicStore, Bool) -> Void = { $0.setFailWrites($1) }) -> Launch {
        unfinish(mac.store, true)
        let launch = mac.launch()
        unfinish(mac.store, false)
        #expect(launch.harness.controller.storedTopic == value, "kept: the alerts keep the plaintext value")
        #expect(launch.harness.controller.approvalSecrets == nil, "kept: the gate is told unreadable")
        #expect(launch.defaults.string(forKey: Self.legacyKey) == value, "kept: the key stays")
        return launch
    }

    /// After a kept launch, a new topic saved and accepted, then a relaunch:
    /// the save retired the plaintext key, and the relaunch reads `saved`
    /// from the item, moves nothing over it and hands it to the gate.
    private func expectTheSaveSurvivesARelaunch(_ mac: TopicRelaunches, _ first: Launch,
                                                saving raw: String, saved: String) {
        #expect(first.harness.controller.setTopic(raw) == .valid(saved))
        #expect(!first.harness.controller.topicSaveFailed)
        #expect(first.harness.controller.approvalSecrets == [saved], "as before: known once saved")
        #expect(first.defaults.object(forKey: Self.legacyKey) == nil, "the save retired the plaintext copy")
        #expect(first.defaults.removals(of: Self.legacyKey) == 1)

        let writes = mac.store.writeCount
        let deletes = mac.store.deleteCount
        let next = mac.launch()
        #expect(mac.store.storedValue == saved, "no retried move wrote or deleted over it")
        #expect(mac.store.writeCount == writes && mac.store.deleteCount == deletes, "the relaunch moves nothing")
        #expect(next.defaults.object(forKey: Self.legacyKey) == nil, "the plaintext key is gone")
        #expect(next.defaults.removals(of: Self.legacyKey) == 0)
        #expect(next.harness.controller.storedTopic == saved, "the relaunch reads the saved topic")
        #expect(next.harness.controller.approvalSecrets == [saved], "the gate is handed the saved topic")
    }

    /// Where the lid alert goes on the next sleep with a Claude task in
    /// flight: armed by hand (toggle + priming), never through `setTopic`,
    /// then one sleep through the sleep path itself.
    private func alertTopics(_ harness: LidGuardHarness) -> [String] {
        harness.defaults.set(true, forKey: DefaultsKey.lidGuardEnabled)
        harness.defaults.set(harness.clock.now, forKey: DefaultsKey.lidGuardPrimedAt)
        harness.controller.refreshArming()
        harness.source.deliver(.systemWillSleep)
        let sender = harness.sender as! RecordingMessageSender
        return sender.sends.map(\.destination.topic)
    }

    /// Kept launch, then a new topic saved and accepted, then a relaunch:
    /// the item holds the new topic, the plaintext key is gone, the
    /// relaunch moves nothing over it, the alerts go to it and the gate is
    /// handed it.
    @Test func aTopicSavedAfterAnUnfinishedMoveIsWhatTheNextLaunchReads() {
        withTopicRelaunches(legacy: Self.kept, item: Self.older) { mac in
            let first = keptLaunch(mac)
            #expect(first.harness.controller.setTopic(Self.rotated) == .valid(Self.rotated))
            #expect(!first.harness.controller.topicSaveFailed)
            #expect(first.harness.controller.approvalSecrets == [Self.rotated], "as before: known once saved")
            #expect(first.defaults.object(forKey: Self.legacyKey) == nil, "the save retired the plaintext copy")
            #expect(first.defaults.removals(of: Self.legacyKey) == 1)

            let writes = mac.store.writeCount
            let next = mac.launch()
            #expect(mac.store.storedValue == Self.rotated, "no retried move wrote the old value over it")
            #expect(mac.store.writeCount == writes && mac.store.deleteCount == 0, "the relaunch moves nothing")
            #expect(next.defaults.object(forKey: Self.legacyKey) == nil)
            #expect(next.harness.controller.storedTopic == Self.rotated)
            let secrets = next.harness.controller.approvalSecrets
            #expect(secrets == [Self.rotated], "the gate is handed the saved topic")
            #expect(TopicItemRow.reading(ApprovalIntake.floorTopic(secrets)) == .value(Self.rotated))
            #expect(alertTopics(next.harness) == [Self.rotated], "the alerts go to it")
        }
    }

    /// A launch that could not finish moving an EMPTY value (a topic cleared
    /// in an older build: the keychain refused the delete), then a new topic
    /// saved and accepted, then a relaunch: the relaunch reads the new
    /// topic, and no retried move deletes it.
    @Test func aTopicSavedAfterAnUnfinishedMoveOfAnEmptyValueIsWhatTheNextLaunchReads() {
        withTopicRelaunches(legacy: "", item: Self.older) { mac in
            let first = keptLaunch(mac, value: "", unfinish: { $0.setFailDeletes($1) })
            expectTheSaveSurvivesARelaunch(mac, first, saving: Self.rotated, saved: Self.rotated)
        }
    }

    /// A launch whose move the keychain accepted but whose read-back did not
    /// match — it read another value, found nothing, or failed — then a new
    /// topic saved and accepted, then a relaunch with the keychain answering
    /// as usual: the relaunch reads the new topic.
    @Test(arguments: ReadBack.allCases)
    func aTopicSavedAfterAMoveWhoseReadBackDidNotMatchIsWhatTheNextLaunchReads(_ readBack: ReadBack) {
        withTopicRelaunches(legacy: Self.kept, item: Self.older) { mac in
            let first = keptLaunch(mac, unfinish: { store, on in store.setReadAnswer(on ? readBack.answer : nil) })
            #expect(mac.store.storedValue == Self.kept, "the move's write was accepted")
            expectTheSaveSurvivesARelaunch(mac, first, saving: Self.rotated, saved: Self.rotated)
        }
    }

    /// A launch that could not finish moving a padded value (not in normal
    /// form), then the editor's prefill saved unchanged — which saves it
    /// trimmed — then a relaunch: the relaunch reads the trimmed topic, and
    /// no retried move writes the padded value back.
    @Test func aPaddedTopicSavedAfterAnUnfinishedMoveIsWhatTheNextLaunchReads() {
        let padded = "  " + Self.kept + "  "
        withTopicRelaunches(legacy: padded, item: Self.older) { mac in
            let first = keptLaunch(mac, value: padded)
            expectTheSaveSurvivesARelaunch(mac, first, saving: padded, saved: Self.kept)
        }
    }

    /// Kept launch, then the topic cleared and accepted, then a relaunch:
    /// no item, no plaintext key, no topic. The old value is not re-created.
    @Test func aTopicClearedAfterAnUnfinishedMoveStaysClearedAfterARelaunch() {
        withTopicRelaunches(legacy: Self.kept, item: Self.older) { mac in
            let first = keptLaunch(mac)
            #expect(first.harness.controller.setTopic("") == .empty)
            #expect(!first.harness.controller.topicSaveFailed)
            #expect(mac.store.storedValue == nil, "cleared: the item is deleted")
            #expect(first.harness.controller.approvalSecrets == [], "as before: then there is none")
            #expect(first.defaults.object(forKey: Self.legacyKey) == nil, "the clear retired the plaintext copy")

            let next = mac.launch()
            #expect(mac.store.storedValue == nil, "the old value is not re-created")
            #expect(mac.store.writeCount == 1, "only the kept launch's refused write")
            #expect(next.defaults.object(forKey: Self.legacyKey) == nil)
            #expect(next.harness.controller.storedTopic == "")
            #expect(next.harness.controller.approvalSecrets == [], "no topic, as before")
            #expect(alertTopics(next.harness).isEmpty, "no topic, no alert")
        }
    }

    /// Kept launch, then a save or a clear the keychain refuses, then a
    /// relaunch: as before. The plaintext key is untouched (no removal is
    /// even tried) and the session keeps the kept value; the relaunch
    /// retries the move, and the kept value — not the refused one — is moved
    /// into the item and is the topic again.
    @Test func aRefusedSaveAfterAnUnfinishedMoveLeavesTheRetryAsBefore() {
        withTopicRelaunches(legacy: Self.kept, item: Self.older) { mac in
            let first = keptLaunch(mac)
            mac.store.setFailWrites(true)
            #expect(first.harness.controller.setTopic(Self.rotated) == .valid(Self.rotated))
            #expect(first.harness.controller.topicSaveFailed)
            #expect(first.harness.controller.storedTopic == Self.kept)
            #expect(first.harness.controller.approvalSecrets == nil, "still unreadable")
            #expect(first.defaults.string(forKey: Self.legacyKey) == Self.kept, "the plaintext copy is untouched")
            #expect(first.defaults.removals(of: Self.legacyKey) == 0, "no removal is tried")
            #expect(mac.store.storedValue == Self.older)

            mac.store.setFailWrites(false)
            let next = mac.launch()
            #expect(next.harness.controller.storedTopic == Self.kept, "the retried move: the kept value again")
            #expect(mac.store.storedValue == Self.kept)
            #expect(next.defaults.object(forKey: Self.legacyKey) == nil, "moved, then deleted")
            #expect(next.harness.controller.approvalSecrets == [Self.kept])
        }
        withTopicRelaunches(legacy: Self.kept, item: Self.older) { mac in
            let first = keptLaunch(mac)
            mac.store.setFailDeletes(true)
            #expect(first.harness.controller.setTopic("") == .empty)
            #expect(first.harness.controller.topicSaveFailed, "a refused clear")
            #expect(first.defaults.string(forKey: Self.legacyKey) == Self.kept, "the plaintext copy is untouched")
            #expect(first.defaults.removals(of: Self.legacyKey) == 0, "no removal is tried")

            let next = mac.launch()
            #expect(next.harness.controller.storedTopic == Self.kept, "the retried move: the kept value again")
            #expect(mac.store.storedValue == Self.kept)
        }
    }

    /// With no plaintext copy (every launch after the move), a save and a
    /// clear behave as before and no removal of the retired key is even
    /// tried: there is nothing to retire.
    @Test func withNoPlaintextCopyASaveAndAClearTryNoRemoval() {
        withTopicRelaunches(legacy: nil, item: Self.older) { mac in
            let first = mac.launch()
            #expect(first.harness.controller.approvalSecrets == [Self.older])
            first.harness.controller.setTopic(Self.rotated)
            #expect(mac.store.storedValue == Self.rotated)
            #expect(first.harness.controller.approvalSecrets == [Self.rotated])
            #expect(mac.launch().harness.controller.storedTopic == Self.rotated, "a relaunch reads it")

            first.harness.controller.setTopic("")
            #expect(mac.store.storedValue == nil)
            #expect(first.harness.controller.approvalSecrets == [])
            #expect(first.defaults.removals(of: Self.legacyKey) == 0, "nothing to retire: no removal is tried")
            #expect(mac.launch().harness.controller.storedTopic == "")
        }
    }

    /// #285: a copy of the old key that another domain in the defaults
    /// search list sets too (here a second suite, standing in for a launch
    /// argument, a per-host setting, the global domain or a managed one) is
    /// not NapCat's. After a kept launch, a save retires the app's own copy
    /// and leaves that one alone; the next launch moves nothing and reads
    /// the saved topic, and so does the one after it.
    @Test func aCopyInAnotherDomainIsIgnoredAndTheSaveSurvivesARelaunch() {
        withAnotherDomain(holding: Self.kept) { other in
            withTopicRelaunches(legacy: Self.kept, item: Self.older, alsoSearched: other) { mac in
                let first = keptLaunch(mac)
                #expect(first.harness.controller.setTopic(Self.rotated) == .valid(Self.rotated))
                #expect(!first.harness.controller.topicSaveFailed, "the save stands")
                #expect(first.harness.controller.approvalSecrets == [Self.rotated])
                #expect(first.defaults.removals(of: Self.legacyKey) == 1, "the app's own copy was retired")
                #expect(first.defaults.persistentDomain(forName: mac.suite)?[Self.legacyKey] == nil)
                #expect(first.defaults.object(forKey: Self.legacyKey) != nil, "vacuity: the other domain still sets it")

                for _ in 0..<2 {
                    let writes = mac.store.writeCount
                    let next = mac.launch()
                    #expect(mac.store.storedValue == Self.rotated, "the other copy is not moved over the saved topic")
                    #expect(mac.store.writeCount == writes && mac.store.deleteCount == 0, "the relaunch moves nothing")
                    #expect(next.defaults.removals(of: Self.legacyKey) == 0)
                    #expect(next.harness.controller.storedTopic == Self.rotated, "the relaunch reads the saved topic")
                    #expect(next.harness.controller.approvalSecrets == [Self.rotated])
                }
            }
        }
    }
}

/// Issue #285: the launch's move and the save's retire step read and delete
/// the old plaintext topic key only in the app's own persistent domain. A
/// copy set anywhere else in the defaults search list (here a second suite)
/// is never moved into the keychain, never retried and never deleted: the
/// topic is whatever it would be with no old key at all. Synthetic values;
/// fakes only.
struct TopicCopyOutsideTheOwnDomainTests {
    static let planted = "alerts-planted-5r8t1y"
    static let older = "alerts-older-2b7x5c"
    static let kept = "alerts-kept-4k8q2z"
    static let rotated = "alerts-rotated-7q4w2e"
    static let legacyKey = RetiredDefaultsKey.lidGuardNtfyTopic

    /// What a launch reads with no old key at all, over a fresh suite and
    /// item `item`: the topic, the gate's secrets and the store's counts.
    private func controlLaunch(item: String?) -> (topic: String, secrets: [String]?, reads: Int) {
        var result: (topic: String, secrets: [String]?, reads: Int) = ("", nil, 0)
        withTopicRelaunches(legacy: nil, item: item) { mac in
            let launch = mac.launch()
            result = (launch.harness.controller.storedTopic, launch.harness.controller.approvalSecrets, mac.store.readCount)
        }
        return result
    }

    /// The old key only in another domain, with an item and without: no
    /// launch moves it — no write, no delete, no removal — and the topic,
    /// the gate's secrets and the one startup read are what a launch with
    /// no old key gets. A save then tries no removal either.
    @Test(arguments: [TopicCopyOutsideTheOwnDomainTests.older, nil])
    func aCopyOnlyInAnotherDomainIsNeverMoved(_ item: String?) {
        let control = controlLaunch(item: item)
        withAnotherDomain(holding: Self.planted) { other in
            withTopicRelaunches(legacy: nil, item: item, alsoSearched: other) { mac in
                var reads = 0
                for _ in 0..<2 {
                    let launch = mac.launch()
                    reads += control.reads
                    #expect(launch.defaults.string(forKey: Self.legacyKey) == Self.planted,
                            "vacuity: the search list sees the other copy")
                    #expect(mac.store.writeCount == 0 && mac.store.deleteCount == 0, "nothing is moved")
                    #expect(mac.store.storedValue == item, "the item is untouched")
                    #expect(mac.store.readCount == reads, "one startup read, as with no old key")
                    #expect(launch.defaults.removals(of: Self.legacyKey) == 0, "nothing is deleted")
                    #expect(launch.harness.controller.storedTopic == control.topic)
                    #expect(launch.harness.controller.approvalSecrets == control.secrets, "the gate: as with no old key")
                }
                let session = mac.launch()
                #expect(session.harness.controller.setTopic(Self.rotated) == .valid(Self.rotated))
                #expect(session.defaults.removals(of: Self.legacyKey) == 0, "the save retires nothing")
                #expect(session.defaults.string(forKey: Self.legacyKey) == Self.planted, "the other copy is left alone")
                #expect(mac.launch().harness.controller.storedTopic == Self.rotated, "the saved topic survives")
            }
        }
    }

    /// The old key in the app's own domain AND another one: the launch moves
    /// the own copy (written, read back, deleted once) and hands it to the
    /// gate; the other copy is ignored at this launch and the next, and a
    /// save in a later session retires nothing.
    @Test func theOwnCopyIsMovedOnceAndTheOtherIsIgnored() {
        withAnotherDomain(holding: Self.planted) { other in
            withTopicRelaunches(legacy: Self.kept, item: Self.older, alsoSearched: other) { mac in
                let first = mac.launch()
                #expect(mac.store.storedValue == Self.kept, "the own copy is moved")
                #expect(mac.store.writeCount == 1)
                #expect(first.defaults.removals(of: Self.legacyKey) == 1, "and deleted once")
                #expect(first.defaults.persistentDomain(forName: mac.suite)?[Self.legacyKey] == nil)
                #expect(first.harness.controller.storedTopic == Self.kept)
                #expect(first.harness.controller.approvalSecrets == [Self.kept], "moved and checked gone: readable")
                #expect(first.defaults.string(forKey: Self.legacyKey) == Self.planted,
                        "vacuity: the search list still sees the other copy")

                let next = mac.launch()
                #expect(mac.store.storedValue == Self.kept && mac.store.writeCount == 1, "the next launch moves nothing")
                #expect(next.defaults.removals(of: Self.legacyKey) == 0)
                #expect(next.harness.controller.storedTopic == Self.kept)
                #expect(next.harness.controller.approvalSecrets == [Self.kept])
                #expect(next.harness.controller.setTopic(Self.rotated) == .valid(Self.rotated))
                #expect(next.defaults.removals(of: Self.legacyKey) == 0, "the save retires nothing")
                #expect(mac.launch().harness.controller.storedTopic == Self.rotated)
                #expect(mac.store.storedValue == Self.rotated, "the other copy never reaches the item")
            }
        }
    }

    /// A delete of the app's own copy that does not take: the launch does
    /// not count the move as done — the copy stays, the gate is told
    /// unreadable, the alerts keep the value — and a save that cannot
    /// retire the copy answers false. Once deletes take again, the next
    /// launch moves the copy and it is gone.
    @Test func aDeleteThatDoesNotTakeLeavesTheMoveUnfinished() {
        withTopicRelaunches(legacy: Self.kept, item: Self.older) { mac in
            let defaults = RemovalRecordingScratchDefaults(over: mac.own)
            defaults.refuseRemovals(true)
            #expect(TopicKeychainMigration.run(defaults: defaults, domain: mac.suite, store: mac.store) == .kept(Self.kept))
            #expect(defaults.removals(of: Self.legacyKey) == 1, "the delete was tried")
            #expect(mac.store.storedValue == Self.kept, "written and read back")
            #expect(!TopicKeychainMigration.retireLegacyKey(defaults: defaults, domain: mac.suite), "still set")

            let stuck = LidGuardHarness(defaults: defaults, domain: mac.suite, sender: RecordingMessageSender(),
                                        topicStore: mac.store)
            #expect(stuck.controller.storedTopic == Self.kept, "the alerts keep the value")
            #expect(stuck.controller.approvalSecrets == nil, "an unfinished move: the gate is told unreadable")

            let next = mac.launch()
            #expect(next.defaults.removals(of: Self.legacyKey) == 1)
            #expect(next.defaults.persistentDomain(forName: mac.suite)?[Self.legacyKey] == nil, "moved, then gone")
            #expect(next.harness.controller.approvalSecrets == [Self.kept])
        }
    }
}
