@testable import NapCatPhone
import Testing
import UserNotifications

/// How pushes and the permission row reach the user. The delegate itself
/// is never driven here: it only forwards to `AlertFeed.refresh()`, which
/// `AlertFeedTests` covers.
@Suite struct PushWiringTests {
    /// A push while the app is open still presents: banner, sound and a
    /// Notification Center entry, exactly that set (no badge).
    @Test func aForegroundPushPresentsBannerListAndSound() {
        #expect(ForegroundPresentation.options == [.banner, .list, .sound])
    }

    /// The Settings affordance resolves to the system's deep link.
    @Test func thePermissionRowOpensNotificationSettings() {
        #expect(PermissionRow.settingsURL != nil)
    }

    // MARK: Prompt pushes (F4, #194)

    typealias Source = CloudKitStructureTests.Source
    static let delegateFile: String = "\(CloudKitStructureTests.appDir)/PhoneAppDelegate.swift"
    static let rootFile: String = SettingsReachabilityTests.rootFile

    /// Each of the delegate's three push callbacks tries the prompt
    /// subscription's push first: a prompt push reads the prompts (with the
    /// switch as last set), a tapped one opens its prompt first, and only
    /// what is not a prompt push goes to the alert feed. Whitespace collapsed.
    /// AMENDED (#368): an offer push is tried next: it reads the reply board
    /// once (with the Replies switch as last set), and a tapped one opens the
    /// replies first; nothing of the offer is taken from the push.
    static let delegateShapes: [String] = [
        "if CloudKitAlertSource.pushedPromptID(in: userInfo) != nil { await inbox.refreshPrompts() return .noData } "
            + "if CloudKitAlertSource.isOfferPush(userInfo) { await receiveOffer(opens: false) return .noData } "
            + "guard feed.isLive else { return .noData } return await feed.receivePush(",
        "willPresent notification: UNNotification ) async -> UNNotificationPresentationOptions { "
            + "let userInfo = notification.request.content.userInfo "
            + "if let prompt = CloudKitAlertSource.pushedPromptID(in: userInfo) { await receivePrompt(prompt, opens: false) } "
            + "else if CloudKitAlertSource.isOfferPush(userInfo) { await receiveOffer(opens: false) } "
            + "else { await receivePush(named: feed.pushedRecordName(in: userInfo)) } return ForegroundPresentation.options }",
        "didReceive response: UNNotificationResponse ) async { let userInfo = response.notification.request.content.userInfo "
            + "if let prompt = CloudKitAlertSource.pushedPromptID(in: userInfo) { await receivePrompt(prompt, opens: true) } "
            + "else if CloudKitAlertSource.isOfferPush(userInfo) { await receiveOffer(opens: true) } "
            + "else { await receivePush(named: feed.pushedRecordName(in: userInfo)) } }",
        "private func receivePrompt(_ id: PromptID, opens: Bool) async { if opens { inbox.open(id) } await inbox.refreshPrompts() }",
        "private func receiveOffer(opens: Bool) async { guard let board = inbox.replies else { return } if opens { board.open() } "
            + "await board.refresh() }",
    ]
    /// The app delegate's hearing of the background (#445): one statement on
    /// one line, with no queue; off the main thread its block stops the app.
    static let hearingLine: String = "_ = center.addObserver(forName: UIScene.didEnterBackgroundNotification, object: nil, queue: nil) "
        + "{ _ in MainActor.assumeIsolated { inbox.enteredBackground() } }"
    /// The function that registers it, whole: once for each delegate, with
    /// nothing around it; on the default center unless one is handed in. And
    /// the launch's own, whole, which hands in none.
    static let hearingHead: String = "init(feed: AlertFeed, inbox: RequestInbox, center: NotificationCenter = .default) {"
    static let hearingBody: String = "self.feed = feed self.inbox = inbox super.init() " + hearingLine
    static let launchHead: String = "override convenience init() {"
    static let launchBody: String = "self.init(feed: AlertFeed.make(options: LaunchOptions.fromLaunchArguments(), now: Date()), "
        + "inbox: RequestInbox.make(options: LaunchOptions.fromLaunchArguments(), now: Date()))"
    /// The root opens what a tapped push asked for, once the inbox holds it.
    /// AMENDED (#422, deliberate): it is an event of the root's one function,
    /// which opens it from nothing alone (was: the prompt set as the sheet's).
    static let openShape: String = ".onChange(of: inbox.opening, initial: true) { _, id in guard let id else { return } "
        + "if inbox.entries[id] != nil { hear(.read(id)) } inbox.opened() }"

    /// Every way the prompts are read: at launch, on every return to the
    /// foreground, on a pull, as the switch changes (the root, with the
    /// owner's switch), and on a prompt push (the delegate, with the switch
    /// as last set). No other line, and nothing that runs on a timer.
    /// AMENDED (#194 polish): and once as Settings closes and as the
    /// launch's pairing sheet closes (the root, with the owner's switch), so
    /// a stored on that a pairing made there turns effective is read at once.
    /// AMENDED (#422, deliberate): the root's one sheet has one line that reads
    /// the prompts as it closes, for the two values that say so
    /// (`closeReads`, and `RootSheetTests` for every value) (was: a line on
    /// each of the two sheets).
    static let closeHead: String = ".onChange(of: sheet) { closed, _ in"
    static let closePromptsSync: String = "if closed.readsPromptsAsItCloses { Task { await inbox.syncPrompts(switchedOn: approvals) } }"
    static let closeRepliesSync: String = "if closed.readsRepliesAsItCloses { Task { await inbox.replies?.sync(switchedOn: repliesOn) } }"
    static let closeBody: String = "guard let closed else { return } " + closePromptsSync + " " + closeRepliesSync
    static let sheetFile: String = "\(CloudKitStructureTests.appDir)/Model/RootSheet.swift"
    static let closeReads: [(head: String, body: String)] = [
        ("var readsPromptsAsItCloses: Bool {", "switch self { case .settings, .pairing: true case .prompt, .replies: false }"),
        ("var readsRepliesAsItCloses: Bool {", "switch self { case .settings: true case .pairing, .prompt, .replies: false }"),
    ]
    static let readSites: [(word: String, sites: [String: Int])] = [
        ("syncPrompts", CloudKitStructureTests.appSites([
            "Model/RequestInbox.swift": ["func syncPrompts(switchedOn stored: Bool) async {": 1, "await syncPrompts(switchedOn: switchedOn)": 1],
            "NapCatPhoneApp.swift": ["await inbox.syncPrompts(switchedOn: approvals)": 1, ".task { await inbox.syncPrompts(switchedOn: approvals) }": 1,
                                    "Task { await inbox.syncPrompts(switchedOn: approvals) }": 1, "Task { await inbox.syncPrompts(switchedOn: on) }": 1,
                                    closePromptsSync: 1]])),
        ("refreshPrompts", CloudKitStructureTests.appSites([
            "Model/RequestInbox.swift": ["func refreshPrompts() async {": 1],
            "PhoneAppDelegate.swift": ["await inbox.refreshPrompts()": 2]])),
        // AMENDED (#368): and the replies opened by a tapped offer push.
        ("open", CloudKitStructureTests.appSites([
            "Model/RequestInbox.swift": ["func open(_ id: PromptID) {": 1],
            "Model/ReplyComposer.swift": ["func open() {": 1],
            "PhoneAppDelegate.swift": ["if opens { inbox.open(id) }": 1, "if opens { board.open() }": 1]])),
    ]
    static let timerWords: String = #"\b(?:Timer|sleep|asyncAfter|DispatchSourceTimer|TimelineView|periodic|repeatForever)\b"#
    static let timerFreeFiles: [String] = ["Model/RequestInbox.swift", "Live/LivePromptSource.swift", "PhoneAppDelegate.swift",
                                           "NapCatPhoneApp.swift", "Live/LiveReplySource.swift", "Model/ReplyComposer.swift"]

    static func promptPushFailures(_ app: [Source]) -> [String] {
        var failures: [String] = []
        let delegate: String = SettingsReachabilityTests.flat(app.first { $0.path == delegateFile }?.text ?? "")
        for shape in delegateShapes where !delegate.contains(shape) {
            failures.append("the delegate lost '\(shape)'")
        }
        if !SettingsReachabilityTests.flat(app.first { $0.path == rootFile }?.text ?? "").contains(openShape) {
            failures.append("the root lost '\(openShape)'")
        }
        for (head, body, path) in [(closeHead, closeBody, rootFile)] + closeReads.map({ ($0.head, $0.body, sheetFile) }) {
            let text: String = CloudKitStructureTests.codeOnly(app.first { $0.path == path }?.text ?? "")
            if CloudKitStructureTests.body(after: head, in: text).map(SettingsReachabilityTests.flat) != body {
                failures.append("\(path) lost '\(head) \(body) }': what is read as a sheet closes")
            }
        }
        let stripped: [Source] = app.map { ($0.path, RecordPathStructureTests.literalsEmptied(CloudKitStructureTests.codeOnly($0.text))) }
        for (word, sites) in readSites {
            let pattern: String = word == "open" ? #"\b(?:func\s+|\.\s*)open\s*\("# : #"\b"# + word + #"\b"#
            failures += CloudKitStructureTests.appSiteFailures(pattern, in: stripped, allowed: sites,
                                                               rule: "the prompts are read, and a prompt opened, at the pinned sites alone")
        }
        for file in timerFreeFiles {
            let path: String = "\(CloudKitStructureTests.appDir)/\(file)"
            if CloudKitStructureTests.hits(timerWords, in: stripped.first { $0.path == path }?.text ?? "") {
                failures.append("\(path) holds a timer — the prompts are never read on one")
            }
        }
        return failures
    }

    @Test func aPromptPushIsReadFirstAndATapOpensItsPrompt() throws {
        let app: [Source] = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.promptPushFailures(app).isEmpty, "\(Self.promptPushFailures(app))")
        let delegate: String = Self.delegateFile
        let root: String = Self.rootFile
        let inbox: String = "\(CloudKitStructureTests.appDir)/Model/RequestInbox.swift"
        func mutate(_ path: String, _ transform: (String) -> String) -> [Source] {
            app.map { $0.path == path ? ($0.path, transform($0.text)) : $0 }
        }
        let mutants: [(String, [Source])] = [
            ("an alert push tried first", mutate(delegate) {
                $0.replacingOccurrences(of: "        if let prompt = CloudKitAlertSource.pushedPromptID(in: userInfo) {\n            await receivePrompt(prompt, opens: true)",
                                        with: "        if feed.pushedRecordName(in: userInfo) == nil, let prompt = CloudKitAlertSource.pushedPromptID(in: userInfo) {\n"
                                            + "            await receivePrompt(prompt, opens: true)") }),
            ("a tap that opens nothing", mutate(delegate) {
                $0.replacingOccurrences(of: "await receivePrompt(prompt, opens: true)", with: "await receivePrompt(prompt, opens: false)") }),
            ("a banner that opens its prompt", mutate(delegate) {
                $0.replacingOccurrences(of: "await receivePrompt(prompt, opens: false)", with: "await receivePrompt(prompt, opens: true)") }),
            ("a background prompt push read as an alert", mutate(delegate) {
                $0.replacingOccurrences(of: "        if CloudKitAlertSource.pushedPromptID(in: userInfo) != nil {\n            await inbox.refreshPrompts()\n"
                                            + "            return .noData\n        }\n", with: "") }),
            ("the root opens nothing", mutate(root) { $0.replacingOccurrences(of: "{ hear(.read(id)) }", with: "{ _ = id }") }),
            ("the root opens late (not at launch)", mutate(root) {
                $0.replacingOccurrences(of: ".onChange(of: inbox.opening, initial: true)", with: ".onChange(of: inbox.opening)") }),
            ("a read on a timer", mutate(root) {
                $0.replacingOccurrences(of: "        .task { await inbox.syncPrompts(switchedOn: approvals) }\n",
                                        with: "        .task { while true { await inbox.syncPrompts(switchedOn: approvals); try? await Task.sleep(for: .seconds(60)) } }\n") }),
            ("a read from a new site", mutate("\(CloudKitStructureTests.appDir)/Model/AlertFeed.swift") {
                $0 + "\nfunc spare(_ i: RequestInbox) async { await i.refreshPrompts() }" }),
            ("a prompt opened from a new site", mutate(root) {
                $0.replacingOccurrences(of: "            inbox.opened()\n", with: "            inbox.opened()\n            inbox.open(id)\n") }),
            ("a timer in the inbox", mutate(inbox) { $0 + "\nlet spareTimer = Timer.publish(every: 60, on: .main, in: .common)" }),
            // #194 polish: one read as each sheet that can change the
            // pairing closes, and no other sheet's.
            // AMENDED (#422, deliberate): the same four, on the root's one
            // line and the value that says which close reads (was: on each
            // sheet's own line).
            ("no read as Settings closes", mutate(root) {
                $0.replacingOccurrences(of: "            " + Self.closePromptsSync + "\n", with: "") }),
            ("no read as the launch's pairing sheet closes", mutate(Self.sheetFile) {
                $0.replacingOccurrences(of: "case .settings, .pairing: true\n        case .prompt, .replies: false",
                                        with: "case .settings: true\n        case .pairing, .prompt, .replies: false") }),
            ("a read as a prompt's sheet closes", mutate(Self.sheetFile) {
                $0.replacingOccurrences(of: "case .settings, .pairing: true\n        case .prompt, .replies: false",
                                        with: "case .settings, .pairing, .prompt: true\n        case .replies: false") }),
            ("a read as any sheet closes", mutate(root) {
                $0.replacingOccurrences(of: "if closed.readsPromptsAsItCloses { Task {", with: "do { Task {") }),
            ("a read on a timer once Settings closes", mutate(root) {
                $0.replacingOccurrences(of: Self.closePromptsSync,
                                        with: "if closed.readsPromptsAsItCloses { Task { while true { await inbox.syncPrompts(switchedOn: approvals); "
                                            + "try? await Task.sleep(for: .seconds(60)) } } }") }),
        ]
        for (name, mutant) in mutants {
            #expect(mutant.map { $0.text } != app.map { $0.text }, "canary '\(name)' did not apply")
            #expect(!Self.promptPushFailures(mutant).isEmpty, "canary '\(name)' was NOT caught")
        }
        // Over-match controls: words that only contain the pinned ones, a
        // string naming them, and a whole-line comment.
        #expect(Self.promptPushFailures(mutate(inbox) {
            $0 + "\nlet syncPromptsCount = 1, opened2 = 2, isOpen = true, sleepy = \"Timer\"\n/// never syncPrompts on a Timer\n"
        }).isEmpty)
    }

    // MARK: The background (#445)

    @MainActor static func hearingFailures(_ app: [Source]) -> [String] {
        var failures: [String] = ReplyStructureTests.pinned(hearingHead, hearingBody, in: delegateFile, app,
                                                            what: "the background heard once for each delegate, with no condition")
        failures += ReplyStructureTests.pinned(launchHead, launchBody, in: delegateFile, app, what: "the launch's delegate, on the default center")
        let code: String = ReplyStructureTests.text(delegateFile, in: app)
        for head in [hearingHead, launchHead] where CloudKitStructureTests.occurrences(of: head, in: code) != 1 {
            failures.append("the delegate declares '\(head)' once")
        }
        if CloudKitStructureTests.hits(#"#\s*(?:if|else|elseif)\b"#, in: code) { failures.append("nothing in the delegate stands under a compile-time condition") }
        failures += ReplyStructureTests.sites(#"\bPhoneAppDelegate\b"#, [
            "PhoneAppDelegate.swift": [NotificationTapTests.conformance: 1],
            "NapCatPhoneApp.swift": ["@UIApplicationDelegateAdaptor(PhoneAppDelegate.self) private var appDelegate": 1],
        ], app, rule: "the system makes the app's one delegate")
        return CloudKitStructureTests.unique(failures)
    }

    /// The launch's delegate hears the background on the default center, once
    /// and on every launch: the function that registers the hearing is the
    /// pinned one, whole, and so is the launch's own initializer.
    @MainActor @Test func theLaunchsDelegateHearsTheBackgroundOnTheDefaultCenter() throws {
        let app: [Source] = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.hearingFailures(app).isEmpty, "\(Self.hearingFailures(app))")
        let line: String = "        " + Self.hearingLine + "\n"
        func change(_ old: String, _ new: String) -> [Source] {
            ReplyStructureTests.mutate(app, Self.delegateFile) { $0.replacingOccurrences(of: old, with: new) }
        }
        ReplyStructureTests.checkCanaries([
            ("the background not heard", change(line, "")),
            ("the background heard for a live feed alone", change(line, "        if feed.isLive {\n    " + line + "        }\n")),
            ("the background heard in one build alone", change(line, "        #if DEBUG\n" + line + "        #endif\n")),
            ("the background heard twice", change(line, line + line)),
            ("the whole function under a compile-time condition", ReplyStructureTests.mutate(app, Self.delegateFile) {
                $0.replacingOccurrences(of: "    " + Self.hearingHead + "\n", with: "    #if DEBUG\n    " + Self.hearingHead + "\n")
                    .replacingOccurrences(of: line + "    }\n", with: line + "    }\n    #endif\n") }),
            ("another center by default", change("center: NotificationCenter = .default", "center: NotificationCenter = NotificationCenter()")),
            ("the launch's delegate on a center of its own",
             change("inbox: RequestInbox.make(options: LaunchOptions.fromLaunchArguments(), now: Date()))",
                    "inbox: RequestInbox.make(options: LaunchOptions.fromLaunchArguments(), now: Date()), center: NotificationCenter())")),
            ("a second delegate", ReplyStructureTests.mutate(app, Self.rootFile) {
                $0 + "\n@MainActor func spare(f: AlertFeed, i: RequestInbox) -> AnyObject { PhoneAppDelegate(feed: f, inbox: i) }" }),
        ], app, Self.hearingFailures)
    }
}
