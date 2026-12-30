import Foundation
import NapCatWire
@testable import NapCatPhone
import SwiftUI
import Testing
import UIKit

/// One sheet at a time (#422): the one value and its one function, for every
/// value against every event; the wait of a tapped push, which any sheet
/// ends; the root's one sheet over them; and the root itself, on a screen,
/// over scripted sources. Fakes only.
@MainActor @Suite(.serialized) struct RootSheetTests {
    typealias F = RequestFixtures

    nonisolated static let shown: [RootSheet] = [.settings, .pairing, .prompt(F.id(1)), .prompt(F.id(2)), .replies]
    /// Both events of a tapped push, for each it can ask for, and its sheet.
    nonisolated static let asked: [(event: RootSheet.Event, sheet: RootSheet)] = [
        (.tapped(.replies), .replies), (.tapped(.prompt(F.id(3))), .prompt(F.id(3))),
        (.read(F.id(1)), .prompt(F.id(1))), (.read(F.id(3)), .prompt(F.id(3))),
    ]

    // MARK: The function

    /// A tapped push, its prompt at hand or read since, opens it from nothing
    /// alone; whatever is up stays as it is.
    @Test func aTappedPushOpensFromNothingAlone() {
        for (event, sheet) in Self.asked {
            #expect(RootSheet.next(nil, after: event) == sheet)
            for up in Self.shown { #expect(RootSheet.next(up, after: event) == up, "\(up) \(event)") }
        }
    }

    /// Closing gives nothing, whatever was up and whatever came meanwhile.
    @Test func aCloseGivesNothing() {
        for up in Self.shown + [nil] {
            #expect(RootSheet.next(up, after: .closed) == nil)
            for (event, _) in Self.asked { #expect(RootSheet.next(RootSheet.next(up ?? .settings, after: event), after: .closed) == nil) }
        }
    }

    @Test func theOwnersChoiceAndTheLaunchGiveTheirs() {
        for chosen in Self.shown { #expect(RootSheet.next(nil, after: .chosen(chosen)) == chosen) }
        for first in Self.shown + [nil] { #expect(RootSheet.next(nil, after: .launched(first)) == first) }
        let prompt: PromptID = F.id(1)
        #expect(RootSheet.atLaunch(opensSettings: false, pairs: false, prompt: nil) == nil)
        #expect(RootSheet.atLaunch(opensSettings: false, pairs: false, prompt: prompt) == .prompt(prompt))
        #expect(RootSheet.atLaunch(opensSettings: false, pairs: true, prompt: nil) == .pairing)
        for pairs in [false, true] {
            for asked in [nil, prompt] { #expect(RootSheet.atLaunch(opensSettings: true, pairs: pairs, prompt: asked) == .settings) }
        }
    }

    @Test func whatIsReadAsEachSheetCloses() {
        for up in Self.shown {
            #expect(up.readsPromptsAsItCloses == (up == .settings || up == .pairing), "\(up)")
            #expect(up.readsRepliesAsItCloses == (up == .settings), "\(up)")
        }
    }

    /// As the app enters the background a prompt gives nothing, and every other
    /// value itself. After that a prompt chosen again gives its sheet; a push
    /// tapped gives its own from nothing, and changes nothing under a sheet
    /// that stayed.
    @Test func theBackgroundClosesAPromptAlone() {
        let closing: [RootSheet] = [.prompt(F.id(1)), .prompt(F.id(2))]
        let staying: [RootSheet] = [.settings, .pairing, .replies]
        #expect(Set(closing + staying) == Set(Self.shown), "every value")
        for up in closing + [nil] {
            #expect(RootSheet.next(up, after: .left) == nil, "\(String(describing: up))")
            for (event, sheet) in Self.asked { #expect(RootSheet.next(RootSheet.next(up, after: .left), after: event) == sheet, "\(event)") }
            for prompt in closing { #expect(RootSheet.next(RootSheet.next(up, after: .left), after: .chosen(prompt)) == prompt) }
        }
        for up in staying {
            #expect(RootSheet.next(up, after: .left) == up)
            for (event, _) in Self.asked { #expect(RootSheet.next(RootSheet.next(up, after: .left), after: event) == up, "\(up) \(event)") }
        }
    }

    // MARK: Nothing waits

    /// A push tapped with a sheet up is over at once: its prompt, at hand or
    /// read later, opens neither then nor once the sheet has closed.
    @Test func aTapUnderASheetOpensNothing() async {
        let clock = TestClock()
        let (here, later) = (F.request(1, createdAt: clock.now), F.request(2, createdAt: clock.now))
        let inbox = PromptSyncTests.inbox(clock, ScriptedPromptSource(snapshots: [[here], [here, later]]))
        await inbox.syncPrompts(switchedOn: true)
        inbox.sheetIs(up: true)
        inbox.open(here.id)
        #expect(inbox.opening == nil, "at hand")
        inbox.open(later.id)
        await inbox.refreshPrompts()
        #expect(inbox.entries[later.id] != nil && inbox.opening == nil, "read while the sheet is up")
        inbox.sheetIs(up: false)
        await inbox.refreshPrompts()
        #expect(inbox.opening == nil, "after it closed")
        inbox.open(later.id)
        #expect(inbox.opening == later.id, "tapped with no sheet up")
    }

    /// A push tapped with no sheet up waits for its prompt until any sheet
    /// opens, and no longer.
    @Test func aSheetEndsTheWait() async {
        let clock = TestClock()
        let later = F.request(2, createdAt: clock.now)
        for closes in [false, true] {
            let inbox = PromptSyncTests.inbox(clock, ScriptedPromptSource(snapshots: [[], [later]]))
            await inbox.syncPrompts(switchedOn: true)
            inbox.sheetIs(up: false)
            inbox.open(later.id)
            #expect(inbox.opening == nil, "not read yet")
            inbox.sheetIs(up: true)
            if closes { inbox.sheetIs(up: false) }
            await inbox.refreshPrompts()
            #expect(inbox.entries[later.id] != nil && inbox.opening == nil, "closed \(closes)")
        }
        let inbox = F.inbox(clock)
        inbox.receive([later])
        inbox.open(later.id)
        #expect(inbox.opening == later.id)
        inbox.sheetIs(up: true)
        #expect(inbox.opening == nil, "a sheet opened first")
    }

    @Test func anOfferPushWaitsForNothingEither() throws {
        let board = ReplyBoardTests.board(try ReplyWorld())
        board.sheetIs(up: true)
        board.open()
        #expect(!board.opening)
        board.sheetIs(up: false)
        #expect(!board.opening)
        board.open()
        #expect(board.opening, "tapped with no sheet up")
        board.sheetIs(up: true)
        #expect(!board.opening, "a sheet opened first")
        board.sheetIs(up: false)
        #expect(!board.opening)
    }

    // MARK: The root

    /// The main screen itself, both switches on, over scripted sources; its
    /// scene phase is the test's.
    @MainActor final class Root {
        let clock: TestClock
        let requests: [PendingRequest]
        let source: ScriptedPromptSource
        let inbox: RequestInbox
        let live: LiveView
        let phase = OutcomeFeelTests.Model(ScenePhase.active)
        private let name = "root-sheet-\(UUID().uuidString)"

        /// `now` is the clock's one moment. `answers` hold each match and each
        /// save until the test lets it go; without them both come at once.
        /// With `isTakenBack` the third read, and each after it, no longer
        /// offers the first request. `replies` is the inbox's board, if any.
        init(at now: Date = Date(), answers: Answers? = nil, isTakenBack: Bool = false, replies: ReplyBoard? = nil) throws {
            let clock = TestClock(now)
            self.clock = clock
            requests = [1, 2].map { F.request($0, createdAt: clock.now, preview: #"{"command":"make \#($0)"}"#) }
            let source = ScriptedPromptSource(snapshots: [[requests[0]], requests] + (isTakenBack ? [[requests[1]]] : []))
            self.source = source
            let inbox: RequestInbox = answers.map {
                RequestInbox(writer: $0, biometrics: $0, keyring: RequestFixtures.pairedKeyring(), prompts: source, clock: { clock.now })
            } ?? PromptSyncTests.inbox(clock, source, replies: replies)
            self.inbox = inbox
            let defaults = try #require(UserDefaults(suiteName: name))
            defaults.set(true, forKey: ApprovalsSwitch.storageKey)
            live = try LiveView(OutcomeFeelTests.Host(model: phase) { phase in
                ReceiverRoot(feed: NotificationTapTests.feed(), inbox: inbox).defaultAppStorage(defaults).environment(\.scenePhase, phase)
            }, size: CGSize(width: 375, height: 667))
        }

        func close() {
            live.close()
            UserDefaults.standard.removePersistentDomain(forName: name)
        }

        /// What the sheet that is up shows; nil with none up.
        var up: String? {
            guard live.window.rootViewController?.presentedViewController != nil else { return nil }
            let words: [String] = Accessible.words(live.window)
            if words.contains(where: { $0.contains("Input: make 1") || $0.contains(": make 1") }) { return "1" }
            if words.contains(where: { $0.contains(": make 2") }) { return "2" }
            return words.contains(SettingsScreen.aboutHeader) ? "Settings" : "\(words)"
        }

        func press(_ words: String) async throws {
            _ = try #require(Accessible.buttons(live.window, words).first, "\(words)").accessibilityActivate()
        }

        func tap(_ request: PendingRequest) async throws {
            inbox.open(request.id)
            await inbox.refreshPrompts()
        }

        /// Whether the sheet comes to be `sheet`'s, and still is a while later.
        func shows(_ sheet: String?) async throws -> Bool {
            let came: Bool = try await Accessible.wait(live) { up == sheet }
            try await live.run(for: .milliseconds(900))
            return came && up == sheet
        }
    }

    /// A tapped push opens its prompt with no sheet up; with one up it opens
    /// nothing, nor once that sheet closes; Settings' opening reads nothing and
    /// its close reads the prompts once, and a prompt's close reads nothing.
    @Test func theRootShowsOneSheetAtATime() async throws {
        try await Accessible.on {
            let root = try Root()
            defer { root.close() }
            #expect(try await root.shows(nil))
            try await root.tap(root.requests[0])
            #expect(try await root.shows("1"))
            try await root.tap(root.requests[1])
            #expect(try await root.shows("1"), "the open one stays")
            #expect(root.inbox.pendingRequests.count == 2)
            var reads: Int = root.source.calls.count
            try await root.press(PendingRequestScreen.closeTitle)
            #expect(try await root.shows(nil), "nothing opens by itself")
            #expect(root.source.calls.count == reads, "nothing is read")
            try await root.press("Settings")
            #expect(try await root.shows("Settings"))
            #expect(root.source.calls.count == reads, "nothing is read as Settings opens")
            try await root.tap(root.requests[1])
            #expect(try await root.shows("Settings"))
            reads = root.source.calls.count
            try await root.press(SettingsScreen.done)
            #expect(try await root.shows(nil))
            #expect(root.source.calls.count == reads + 1, "read once as Settings closes")
            try await root.tap(root.requests[1])
            #expect(try await root.shows("2"))
        }
    }

    // MARK: One value in the source

    typealias Source = CloudKitStructureTests.Source
    static let rootFile = SettingsReachabilityTests.rootFile
    static let modelFile = "\(CloudKitStructureTests.appDir)/Model/RootSheet.swift"

    static let nextHead = "static func next(_ shown: RootSheet?, after event: Event) -> RootSheet? {"
    /// AMENDED (#435, deliberate): a sixth event, the app entering the
    /// background, on which a prompt alone gives nothing (was: five events).
    static let nextBody = "switch event { case .launched(let first): first case .chosen(let chosen): chosen case .tapped(let asked): shown ?? asked "
        + "case .read(let prompt): shown ?? .prompt(prompt) case .closed: nil case .left: if case .prompt = shown { nil } else { shown } }"
    /// Each line of the root that names its value.
    /// AMENDED (#453, deliberate): one line more, which says that the main
    /// screen is in view: no sheet up and the app active (was: five).
    static let valueSites: [String: [String: Int]] = ["NapCatPhoneApp.swift": [
        "@State private var sheet: RootSheet?": 1,
        "sheet = RootSheet.next(sheet, after: event)": 2,
        SettingsReachabilityTests.sheetLine: 1,
        PushWiringTests.closeHead: 1,
        ".onChange(of: sheet != nil, initial: true) { _, isUp in": 1,
        ".onChange(of: sheet == nil && scenePhase == .active) { _, isInView in": 1,
    ]]
    /// Each way in, and the close.
    /// AMENDED (#435, deliberate): eight lines, with the app entering the
    /// background, there alone and with no animation (was: seven).
    static let events: [String: [String: Int]] = ["NapCatPhoneApp.swift": [
        "private func hear(_ event: RootSheet.Event) {": 1,
        "requests: inbox.pendingRequests, open: { hear(.chosen(.prompt($0.id))) },": 1,
        "replies: inbox.replies?.cards(at: .now).count ?? 0, openReplies: { hear(.chosen(.replies)) },": 1,
        "openSettings: { hear(.chosen(.settings)) })": 1,
        SettingsReachabilityTests.sheetLine: 1,
        "hear(.tapped(.replies))": 1,
        "if inbox.entries[id] != nil { hear(.read(id)) }": 1,
        backgroundLine: 1,
    ]]
    static let backgroundLine = #"if phase == .background { withTransaction(\.disablesAnimations, true) { hear(.left) } }"#
    static let waitHead = ".onChange(of: sheet != nil, initial: true) { _, isUp in"
    static let waitBody = "inbox.sheetIs(up: isUp) inbox.replies?.sheetIs(up: isUp)"

    static func rootFailures(_ app: [Source]) -> [String] {
        let root: [Source] = app.filter { $0.path == rootFile }
        var failures: [String] = ReplyStructureTests.pinned(nextHead, nextBody, in: modelFile, app, what: "the next value")
        failures += ReplyStructureTests.sites(#"(?<![.\w])_?sheet\b(?!Is)"#, valueSites.mapValues { $0.merging([launchLine: 1]) { a, _ in a } }, root,
                                              rule: "one value says what the root presents")
        failures += ReplyStructureTests.sites(#"\bhear\s*\("#, events, root, rule: "each way in goes through the one function")
        failures += ReplyStructureTests.pinned(waitHead, waitBody, in: rootFile, app, what: "any sheet ends a tapped push's wait")
        failures += ReplyStructureTests.sites(#"\bsheetIs\b"#, [
            "NapCatPhoneApp.swift": ["inbox.sheetIs(up: isUp)": 1, "inbox.replies?.sheetIs(up: isUp)": 1],
            "Model/RequestInbox.swift": ["func sheetIs(up isUp: Bool) {": 1], "Model/ReplyComposer.swift": ["func sheetIs(up isUp: Bool) {": 1],
        ], app, rule: "the root alone says whether a sheet is up")
        for (path, text) in ReplyStructureTests.code(root) {
            let sheets: Int = CloudKitStructureTests.matches(#"\.\s*(?:sheet|fullScreenCover|popover|inspector)\s*\("#, in: text).count
            if sheets != 1 { failures.append("\(path) presents one sheet, over the one value: \(sheets)") }
        }
        return failures
    }
    static let launchLine = "_sheet = State(initialValue: RootSheet.next(nil, after: .launched(first)))"

    @Test func theRootPresentsOneValue() throws {
        let app: [Source] = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        #expect(Self.rootFailures(app).isEmpty, "\(Self.rootFailures(app))")
        func change(_ path: String, _ old: String, _ new: String) -> [Source] {
            ReplyStructureTests.mutate(app, path) { $0.replacingOccurrences(of: old, with: new) }
        }
        ReplyStructureTests.checkCanaries([
            ("a tapped push that replaces the sheet", change(Self.modelFile, "shown ?? asked", "asked")),
            ("a tapped prompt set past the function", change(Self.rootFile, "hear(.read(id))", "sheet = .prompt(id)")),
            ("a second sheet", change(Self.rootFile, "        .task { await feed.start() }\n",
                                      "        .sheet(isPresented: .constant(false)) { EmptyView() }\n        .task { await feed.start() }\n")),
            ("a value kept for after the close", change(Self.rootFile, "    private func hear(", "    @State private var nextSheet: RootSheet?\n    private func hear(")
                .map { $0.path == Self.rootFile ? ($0.path, $0.text.replacingOccurrences(of: "hear(.closed)", with: "sheet = nextSheet")) : $0 }),
            ("the wait left standing", change(Self.rootFile, "            inbox.sheetIs(up: isUp)\n", "")),
            ("the background closes every sheet", change(Self.modelFile, "case .left: if case .prompt = shown { nil } else { shown }", "case .left: nil")),
            ("the background heard while the app is only inactive",
             change(Self.rootFile, Self.backgroundLine, Self.backgroundLine.replacingOccurrences(of: "== .background", with: "!= .active"))),
            ("the background not heard", change(Self.rootFile, "            \(Self.backgroundLine)\n", "")),
            ("the close animated", change(Self.rootFile, Self.backgroundLine, "if phase == .background { hear(.left) }")),
            ("a prompt's sheet set to nothing past the function",
             change(Self.rootFile, Self.backgroundLine, Self.backgroundLine.replacingOccurrences(of: "hear(.left)", with: "sheet = nil"))),
        ], app, Self.rootFailures)
    }
}
