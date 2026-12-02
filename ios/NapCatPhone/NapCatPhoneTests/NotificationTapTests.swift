import Foundation
import NapCatWire
@testable import NapCatPhone
import Testing
import UIKit
import UserNotifications

/// The system makes notifications and their responses only for a real
/// push. These stand-ins are decoded from an empty archive and answer with
/// the parts a test gives them.
final class StandInNotification: UNNotification {
    var standInRequest = UNNotificationRequest(identifier: "stand-in", content: UNMutableNotificationContent(), trigger: nil)
    override var request: UNNotificationRequest { standInRequest }
}

final class StandInResponse: UNNotificationResponse {
    var standInNotification: UNNotification?
    override var notification: UNNotification { standInNotification ?? super.notification }
}

/// One value handed to a thread of the test's own, once, and read there
/// alone.
struct Handoff<Value>: @unchecked Sendable {
    let value: Value
}

/// What a test's system callbacks saw, kept across threads: for each
/// completion-handler call and each change of the inbox's `opening`,
/// whether it came on the main thread, and what each completion handed
/// back.
final class MainThreadLog: @unchecked Sendable {
    private let lock = NSLock()
    private var completionThreads: [Bool] = []
    private var completionValues: [UInt] = []
    private var changeThreads: [Bool] = []

    func completed(_ value: UInt = 0) {
        let main = Thread.isMainThread
        lock.lock()
        completionThreads.append(main)
        completionValues.append(value)
        lock.unlock()
    }

    func changed() {
        let main = Thread.isMainThread
        lock.lock()
        changeThreads.append(main)
        lock.unlock()
    }

    var completions: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return completionThreads
    }

    var values: [UInt] {
        lock.lock()
        defer { lock.unlock() }
        return completionValues
    }

    var changes: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return changeThreads
    }
}

/// The delegate's push callbacks, driven the way the system drives them:
/// through their completion-handler form, over fixture feeds and inboxes.
/// The notification center's two are called from the main thread, as the
/// system calls them, and from a thread of the test's own. The system
/// requires each completion handler to be called on the main thread; each
/// is seen called once, there, after the callback's work, and every change
/// the work makes to what the screen opens happens there too.
@MainActor
@Suite struct NotificationTapTests {
    typealias F = RequestFixtures

    /// Where a callback is called from.
    enum Caller: CaseIterable, Sendable {
        case mainThread
        case ownThread
    }

    // MARK: Stand-ins and driving

    static func emptyArchive() throws -> NSKeyedUnarchiver {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        archiver.finishEncoding()
        return try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
    }

    /// The notification for a push carrying `userInfo`.
    static func notification(_ userInfo: [AnyHashable: Any]) throws -> UNNotification {
        let notification = try #require(StandInNotification(coder: try emptyArchive()))
        let content = UNMutableNotificationContent()
        content.userInfo = userInfo
        notification.standInRequest = UNNotificationRequest(identifier: "stand-in", content: content, trigger: nil)
        return notification
    }

    /// The owner's tap on that notification.
    static func response(_ userInfo: [AnyHashable: Any]) throws -> UNNotificationResponse {
        let response = try #require(StandInResponse(coder: try emptyArchive()))
        response.standInNotification = try notification(userInfo)
        return response
    }

    /// A feed whose pushes go to `source`.
    static func feed(_ source: ScriptedSource = ScriptedSource(account: .available, alerts: [])) -> AlertFeed {
        AlertFeed(source: source, notifications: FixedNotificationGate(connection: .connected), isLive: true)
    }

    /// An inbox whose first read (the root's first sync, switch on) finds
    /// nothing and whose next finds `request`.
    static func inbox(_ clock: TestClock, _ source: ScriptedPromptSource) async -> RequestInbox {
        let inbox = PromptSyncTests.inbox(clock, source)
        await inbox.syncPrompts(switchedOn: true)
        return inbox
    }

    /// Records every change of what the screen opens next (the observation
    /// fires once, as the value is about to change).
    static func track(_ inbox: RequestInbox, into log: MainThreadLog) {
        withObservationTracking { _ = inbox.opening } onChange: { log.changed() }
    }

    /// Makes `call` from `caller`: at once on the main thread, or started on
    /// a thread of the test's own (returning at once).
    static func call(from caller: Caller, _ call: @escaping @Sendable () -> Void) {
        switch caller {
        case .mainThread: call()
        case .ownThread: Thread(block: call).start()
        }
    }

    /// Waits for a first completion, at most `limit`, then `grace` more for
    /// any second one. Never longer.
    static func settle(_ log: MainThreadLog, limit: Duration = .seconds(30), grace: Duration = .milliseconds(300)) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        while log.completions.isEmpty, clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: grace)
    }

    @Test func theStandInsCarryTheirPush() throws {
        let push = CloudKitRequestRecordTests.promptPush()
        #expect(CloudKitAlertSource.pushedPromptID(in: try Self.response(push).notification.request.content.userInfo)
            == CloudKitRequestRecordTests.id)
        #expect(CloudKitAlertSource.pushedPromptID(in: try Self.notification(push).request.content.userInfo)
            == CloudKitRequestRecordTests.id)
    }

    // MARK: The callbacks

    /// A tapped prompt push: its prompt is read and opened, on the main
    /// thread, and the completion handler is called once, there.
    @Test(arguments: Caller.allCases)
    func aTappedPromptOpensAndCompletesOnTheMainThreadOnce(from caller: Caller) async throws {
        let clock = TestClock()
        let request = F.request(1, createdAt: clock.now)
        let source = ScriptedPromptSource(snapshots: [[], [request]])
        let inbox = await Self.inbox(clock, source)
        let delegate = PhoneAppDelegate(feed: Self.feed(), inbox: inbox)
        let log = MainThreadLog()
        Self.track(inbox, into: log)
        let center = Handoff(value: UNUserNotificationCenter.current())
        let response = Handoff(value: try Self.response(CloudKitRequestRecordTests.promptPush(recordName: request.id.hex)))
        Self.call(from: caller) {
            let handler: any UNUserNotificationCenterDelegate = delegate
            handler.userNotificationCenter?(center.value, didReceive: response.value) { log.completed() }
        }
        try await Self.settle(log)
        #expect(log.completions == [true], "once, on the main thread")
        #expect(inbox.opening == request.id, "the tapped prompt opens")
        #expect(log.changes == [true], "what the screen opens changed on the main thread")
        #expect(source.calls == ["ensure", "snapshot", "snapshot"], "the prompts were read once more")
    }

    /// A tapped alert push: the record it names is fetched into the list,
    /// and the completion handler is called once, on the main thread.
    @Test(arguments: Caller.allCases)
    func aTappedAlertFetchesItsRecordAndCompletesOnTheMainThreadOnce(from caller: Caller) async throws {
        let pushed = AlertFeedTests.alert("session-2", minutesAgo: 0)
        let source = ScriptedSource(account: .available, alerts: [], stored: [pushed])
        let feed = Self.feed(source)
        let delegate = PhoneAppDelegate(feed: feed, inbox: F.inbox(TestClock()))
        let log = MainThreadLog()
        let center = Handoff(value: UNUserNotificationCenter.current())
        let response = Handoff(value: try Self.response(ScriptedSource.push(naming: pushed.id)))
        Self.call(from: caller) {
            let handler: any UNUserNotificationCenterDelegate = delegate
            handler.userNotificationCenter?(center.value, didReceive: response.value) { log.completed() }
        }
        try await Self.settle(log)
        #expect(log.completions == [true], "once, on the main thread")
        #expect(feed.alerts == [pushed])
        #expect(await source.directFetches == [pushed.id])
    }

    /// A prompt push while the app is open: the prompts are read, nothing
    /// opens, and the completion handler is called once, on the main
    /// thread, with the foreground presentation.
    @Test(arguments: Caller.allCases)
    func aPromptPushOnScreenReadsAndCompletesOnTheMainThreadOnce(from caller: Caller) async throws {
        let clock = TestClock()
        let request = F.request(1, createdAt: clock.now)
        let source = ScriptedPromptSource(snapshots: [[], [request]])
        let inbox = await Self.inbox(clock, source)
        let delegate = PhoneAppDelegate(feed: Self.feed(), inbox: inbox)
        let log = MainThreadLog()
        let center = Handoff(value: UNUserNotificationCenter.current())
        let notification = Handoff(value: try Self.notification(CloudKitRequestRecordTests.promptPush(recordName: request.id.hex)))
        Self.call(from: caller) {
            let handler: any UNUserNotificationCenterDelegate = delegate
            handler.userNotificationCenter?(center.value, willPresent: notification.value) { log.completed($0.rawValue) }
        }
        try await Self.settle(log)
        #expect(log.completions == [true], "once, on the main thread")
        #expect(log.values == [ForegroundPresentation.options.rawValue])
        #expect(inbox.pendingRequests.map(\.id) == [request.id], "the prompts were read")
        #expect(inbox.opening == nil, "a push on screen opens nothing")
    }

    /// The app delegate's own push callback (a push the system hands it
    /// while the app runs): for a prompt push, the prompts are read and the
    /// completion handler is called once, on the main thread.
    @Test func aPromptPushToTheAppReadsAndCompletesOnTheMainThreadOnce() async throws {
        let clock = TestClock()
        let request = F.request(1, createdAt: clock.now)
        let source = ScriptedPromptSource(snapshots: [[], [request]])
        let inbox = await Self.inbox(clock, source)
        let delegate = PhoneAppDelegate(feed: Self.feed(), inbox: inbox)
        let log = MainThreadLog()
        Self.deliver(CloudKitRequestRecordTests.promptPush(recordName: request.id.hex), to: delegate, log: log)
        try await Self.settle(log)
        #expect(log.completions == [true], "once, on the main thread")
        #expect(log.values == [UIBackgroundFetchResult.noData.rawValue])
        #expect(inbox.pendingRequests.map(\.id) == [request.id], "the prompts were read")
    }

    /// As the system hands the app a push: on the main thread, through the
    /// completion-handler form.
    static func deliver(_ push: [AnyHashable: Any], to delegate: PhoneAppDelegate, log: MainThreadLog) {
        let app: any UIApplicationDelegate = delegate
        app.application?(UIApplication.shared, didReceiveRemoteNotification: push,
                         fetchCompletionHandler: { @Sendable result in log.completed(result.rawValue) })
    }

    // MARK: The declarations

    static let delegateFile: String = PushWiringTests.delegateFile
    /// The notification center's two callbacks, each declared on the main
    /// actor, once. Comments removed, whitespace collapsed.
    static let mainActorCallbacks: [String] = [
        "@MainActor func userNotificationCenter( _ center: UNUserNotificationCenter, willPresent notification: UNNotification ) "
            + "async -> UNNotificationPresentationOptions {",
        "@MainActor func userNotificationCenter( _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse ) "
            + "async {",
    ]
    /// The app delegate's own callbacks are on the main actor through its
    /// conformance, pinned as declared.
    nonisolated static let conformance: String =
        "final class PhoneAppDelegate: NSObject, UIApplicationDelegate, @preconcurrency UNUserNotificationCenterDelegate {"
    /// Ways out of the main actor: an opted-out member, a detached task, a
    /// dispatch queue.
    static let offMainPatterns: [String] = [#"\bnonisolated\b"#, #"\bdetached\b"#, #"\bDispatchQueue\b"#]

    static func isolationFailures(_ delegate: String) -> [String] {
        var failures: [String] = []
        let flat: String = SettingsReachabilityTests.flat(delegate)
        for callback in mainActorCallbacks where CloudKitStructureTests.occurrences(of: callback, in: flat) != 1 {
            failures.append("the delegate lost '\(callback)' — the callback runs on the main actor")
        }
        if !flat.contains(conformance) {
            failures.append("the delegate lost '\(conformance)'")
        }
        let code: String = RecordPathStructureTests.literalsEmptied(CloudKitStructureTests.codeOnly(delegate))
        for pattern in offMainPatterns where CloudKitStructureTests.hits(pattern, in: code) {
            failures.append("'\(pattern)' in the delegate — its push callbacks stay on the main actor")
        }
        return failures
    }

    @Test func theNotificationCallbacksAreDeclaredOnTheMainActor() throws {
        let app: [CloudKitStructureTests.Source] = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let delegate: String = try #require(app.first { $0.path == Self.delegateFile }).text
        #expect(Self.isolationFailures(delegate).isEmpty, "\(Self.isolationFailures(delegate))")
        let tapHead: String = "    @MainActor\n    func userNotificationCenter(\n        _ center: UNUserNotificationCenter,\n"
            + "        didReceive response:"
        let bannerHead: String = "    @MainActor\n    func userNotificationCenter(\n        _ center: UNUserNotificationCenter,\n"
            + "        willPresent notification:"
        let mutants: [(String, String)] = [
            ("the tap callback opted out", delegate.replacingOccurrences(of: tapHead, with: tapHead.replacingOccurrences(
                of: "    @MainActor\n    func", with: "    nonisolated func"))),
            ("the banner callback opted out", delegate.replacingOccurrences(of: bannerHead, with: bannerHead.replacingOccurrences(
                of: "    @MainActor\n    func", with: "    nonisolated func"))),
            ("the tap callback's annotation dropped", delegate.replacingOccurrences(of: tapHead, with: tapHead.replacingOccurrences(
                of: "    @MainActor\n", with: ""))),
            ("the tap's work detached", delegate.replacingOccurrences(of: "await receivePrompt(prompt, opens: true)",
                                                                       with: "Task.detached { await self.receivePrompt(prompt, opens: true) }")),
            ("an opted-out helper", delegate + "\nextension PhoneAppDelegate { nonisolated func spare() {} }\n"),
            ("the conformance redeclared", delegate.replacingOccurrences(of: "UIApplicationDelegate, @preconcurrency",
                                                                          with: "@preconcurrency")),
            ("the completion moved to a queue", delegate.replacingOccurrences(of: "        return ForegroundPresentation.options\n",
                                                                               with: "        DispatchQueue.global().sync {}\n"
                                                                                   + "        return ForegroundPresentation.options\n")),
        ]
        for (name, mutant) in mutants {
            #expect(mutant != delegate, "canary '\(name)' did not apply")
            #expect(!Self.isolationFailures(mutant).isEmpty, "canary '\(name)' must fail the lock")
        }
        // Over-match controls: a comment and a string naming the words, and
        // words that only contain them.
        #expect(Self.isolationFailures(delegate + "\n/// never nonisolated, never Task.detached\nlet spareNote = \"nonisolated\"\n"
                                       + "let undetached = 1, isolatedCount = 2\n").isEmpty)
    }
}
