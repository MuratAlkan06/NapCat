import Foundation
@testable import NapCatPhone
import Testing
import UIKit

/// How Settings is reached (#92): a gear in the main screen's header opens
/// it as a sheet, drawn in the chosen palette. SwiftUI composition cannot be
/// driven headlessly, so the composition is locked over the source, and the
/// lock is run against mutated copies so it can fail.
@Suite struct SettingsReachabilityTests {
    static let rootFile = "\(CloudKitStructureTests.appDir)/NapCatPhoneApp.swift"

    /// Comments removed and whitespace collapsed: the code's shape only.
    static func flat(_ text: String) -> String {
        CloudKitStructureTests.codeOnly(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func rootCode() throws -> String {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        return try #require(app.first { $0.path == rootFile }).text
    }

    /// AMENDED (#194): the main screen is handed the prompts waiting here and
    /// the way to open one.
    /// AMENDED (#368): and how many replies the live board shows, with the
    /// way to open them.
    /// AMENDED (#409): and the way to open Settings, which its header's gear
    /// takes; the navigation bar, which held the gear, is not shown.
    /// AMENDED (#422, deliberate): each way is an event of the root's one
    /// function (was: a flag of its own set by each).
    /// AMENDED (#437, deliberate): and what the screen says of each answer,
    /// read for now (was: the prompts and the way to open one).
    /// AMENDED (#453, deliberate): and what it says of the pairing, from the key
    /// state the inbox holds (was: nothing of it).
    static let stack = "NavigationStack { ReceiverScreen(alerts: feed.alerts, connection: feed.connection, fetch: feed.fetch, "
        + "requests: inbox.pendingRequests, open: { hear(.chosen(.prompt($0.id))) }, answerLines: inbox.answerLines(at: .now), "
        + "replies: inbox.replies?.cards(at: .now).count ?? 0, openReplies: { hear(.chosen(.replies)) }, "
        + "pairingLine: PairingLine.line(for: inbox.keyHealth, inbox.biometry.kind), "
        + "openSettings: { hear(.chosen(.settings)) })"
    static let noBar = ".toolbar(.hidden, for: .navigationBar) }"
    /// The gear's way through the screen: its header is there whatever the
    /// list says, above what scrolls, and hands the tap on.
    static let screenFile = "\(CloudKitStructureTests.appDir)/Screen/ReceiverScreen.swift"
    static let headerFile = "\(CloudKitStructureTests.appDir)/Screen/MainHeader.swift"
    static let header = "var body: some View { VStack(spacing: 0) { "
        + "MainHeader(connection: connection, scrolled: scrolled, openSettings: openSettings) blocks } "
        + ".background(theme.ground.ignoresSafeArea()) .tint(theme.accent) } private var blocks: some View { ScrollView {"
    static let gear = "private var settings: some View { SettingsGearButton(action: openSettings) }"
    /// AMENDED (S-PAIR-C1.6, #172): Settings is handed the live inbox's
    /// pairing, for its Pair with Mac row. AMENDED (#194): and the root's
    /// remote-approvals switch, bound, for its row. AMENDED (#194 polish):
    /// and the prompts are read once as it closes (`PushWiringTests`).
    /// AMENDED (#368): and the root's Replies switch, bound, and the live
    /// stop, for their rows.
    /// AMENDED (#422, deliberate): one sheet over the root's one value, whole:
    /// what it shows for each, and the close, an event like the others (was:
    /// Settings' own sheet, one of four).
    static let sheetLine: String = ".sheet(item: Binding(get: { sheet }, set: { if $0 == nil { hear(.closed) } })) { shown in"
    static let sheet: String = sheetLine + " switch shown { case .settings: "
        + "SettingsScreen(palette: $palette, notifications: feed.notificationPermission, pairing: inbox.pairing, "
        + "replies: $repliesOn, stop: inbox.stop, approvals: $approvals) "
        + "case .pairing: if let pairing { PairingSheet(ceremony: pairing.ceremony, camera: pairing.camera) } "
        + "case .prompt(let id): PendingRequestSheet(inbox: inbox, id: id) "
        + "case .replies: if let board = inbox.replies { ReplySheet(board: board, waiting: inbox.pendingRequests.count) } } }"
    /// What a launch opens on, through the same function (#422).
    static let launch: String = "let first = RootSheet.atLaunch(opensSettings: opensSettings, pairs: pairing != nil, "
        + "prompt: inbox.requests.first?.id) _sheet = State(initialValue: RootSheet.next(nil, after: .launched(first)))"
    static let palette = ".environment(\\.theme, ThemeID.fallback.theme(palette: palette))"

    /// The main screen sits in a navigation stack and is handed the way to
    /// raise the sheet flag, for its header's gear; the sheet holds
    /// Settings with the stored palette and the feed's permission; and the
    /// palette is applied outside the sheet, so Settings is drawn in it.
    static func compositionFailures(_ text: String) -> [String] {
        let code = flat(text)
        var failures: [String] = []
        for (name, shape) in [("stack", stack), ("no bar", noBar), ("sheet", sheet), ("palette", palette)]
        where !code.contains(shape) {
            failures.append("missing \(name): \(shape)")
        }
        if let bar = code.range(of: noBar), let stackRange = code.range(of: stack),
           bar.lowerBound < stackRange.upperBound {
            failures.append("the bar must be hidden on the main screen inside the stack")
        }
        if let sheetRange = code.range(of: sheet), let paletteRange = code.range(of: palette),
           paletteRange.lowerBound < sheetRange.upperBound {
            failures.append("the palette must be applied outside the sheet")
        }
        return failures
    }

    @Test func theGearOpensSettingsAsASheetInThePalette() throws {
        let failures = Self.compositionFailures(try Self.rootCode())
        #expect(failures.isEmpty, "\(failures)")
    }

    @Test func theCompositionLockCatchesEachBreach() throws {
        let code = try Self.rootCode()
        let mutants = [
            code.replacingOccurrences(of: "                .toolbar(.hidden, for: .navigationBar)\n", with: ""),
            code.replacingOccurrences(of: "openSettings: { hear(.chosen(.settings)) }", with: "openSettings: { }"),
            code.replacingOccurrences(of: ",\n                           openSettings: { hear(.chosen(.settings)) })", with: ")"),
            code.replacingOccurrences(of: ".sheet(item:", with: ".fullScreenCover(item:"),
            code.replacingOccurrences(of: "notifications: feed.notificationPermission", with: "notifications: .on"),
            code.replacingOccurrences(of: "pairing: inbox.pairing", with: "pairing: nil"),
            code.replacingOccurrences(of: "approvals: $approvals)", with: "approvals: .constant(true))"),
            code.replacingOccurrences(of: "NavigationStack {", with: "Group {"),
            // #368: the Replies switch or the stop left out of Settings.
            code.replacingOccurrences(of: "replies: $repliesOn, stop: inbox.stop,", with: "stop: inbox.stop,"),
            code.replacingOccurrences(of: "replies: $repliesOn, stop: inbox.stop,", with: "replies: $repliesOn,"),
        ]
        for mutant in mutants {
            #expect(mutant != code, "a mutation did not apply")
            #expect(!Self.compositionFailures(mutant).isEmpty)
        }
        // The palette applied inside the sheet only: Settings would still be
        // themed, the main screen would not.
        let moved = code
            .replacingOccurrences(of: "        .environment(\\.theme, ThemeID.fallback.theme(palette: palette))\n", with: "")
            .replacingOccurrences(of: "approvals: $approvals)\n",
                                  with: "approvals: $approvals)\n.environment(\\.theme, ThemeID.fallback.theme(palette: palette))\n")
        #expect(moved != code)
        #expect(!Self.compositionFailures(moved).isEmpty)
        // The palette applied before (inside) the sheet modifier.
        let early = code
            .replacingOccurrences(of: "        .environment(\\.theme, ThemeID.fallback.theme(palette: palette))\n", with: "")
            .replacingOccurrences(of: "        .sheet(item:",
                                  with: "        .environment(\\.theme, ThemeID.fallback.theme(palette: palette))\n        .sheet(item:")
        #expect(early != code)
        #expect(Self.compositionFailures(early) == ["the palette must be applied outside the sheet"])
    }

    static func headerFailures(screen: String, header: String) -> [String] {
        let code = flat(screen)
        var failures: [String] = []
        if !code.contains(Self.header) { failures.append("missing header: \(Self.header)") }
        if CloudKitStructureTests.occurrences(of: "MainHeader(", in: code) != 1 { failures.append("one header") }
        let headerCode = flat(header)
        if !headerCode.contains(gear) { failures.append("missing gear: \(gear)") }
        // Both of its layouts end their first row on the gear.
        if CloudKitStructureTests.occurrences(of: " settings }", in: headerCode) != 2 { failures.append("a layout without the gear") }
        return failures
    }

    /// The header holds the gear in both of its layouts and hands the tap
    /// on; it is on the screen always, with the scroll view below it, never
    /// under it.
    @Test func theHeadersGearTakesTheTapToTheRoot() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let screen = try #require(app.first { $0.path == Self.screenFile }).text
        let header = try #require(app.first { $0.path == Self.headerFile }).text
        #expect(Self.headerFailures(screen: screen, header: header).isEmpty, "\(Self.headerFailures(screen: screen, header: header))")
        let mutants = [
            (screen.replacingOccurrences(of: "openSettings: openSettings)", with: "openSettings: {})"), header),
            (screen.replacingOccurrences(of: "        VStack(spacing: 0) {\n", with: "        ZStack(alignment: .top) {\n"), header),
            (screen.replacingOccurrences(of: "openSettings: openSettings)\n            blocks\n        }\n",
                                         with: "openSettings: openSettings).hidden()\n            blocks\n        }\n"), header),
            (screen, header.replacingOccurrences(of: "SettingsGearButton(action: openSettings)", with: "SettingsGearButton(action: {})")),
            (screen, header.replacingOccurrences(of: "accessibilitySortPriority(1)\n                settings\n", with: "accessibilitySortPriority(1)\n")),
        ]
        for (mutantScreen, mutantHeader) in mutants {
            #expect(mutantScreen != screen || mutantHeader != header, "a mutation did not apply")
            #expect(!Self.headerFailures(screen: mutantScreen, header: mutantHeader).isEmpty)
        }
    }

    /// Settings has one way in: only the root builds it (besides its own
    /// previews), and only the gear (or the screenshot launch argument)
    /// asks for it.
    /// AMENDED (#422, deliberate): the gear's event is the one line that
    /// chooses Settings (was: the one that raised its flag).
    @Test func theRootIsTheOnlyWayIn() throws {
        let app = try CloudKitStructureTests.swiftFiles(under: CloudKitStructureTests.appDir)
        let builders = app.filter { Self.flat($0.text).contains("SettingsScreen(palette:") }.map(\.path)
        #expect(builders == [Self.rootFile, "\(CloudKitStructureTests.appDir)/Settings/SettingsScreen.swift"])
        let root = Self.flat(try Self.rootCode())
        #expect(CloudKitStructureTests.occurrences(of: ".settings", in: root) == 3, "the gear, the sheet and the launch argument")
        #expect(CloudKitStructureTests.occurrences(of: "hear(.chosen(.settings))", in: root) == 1)
        #expect(root.contains("init(feed: AlertFeed, inbox: RequestInbox, pairing: FixturePairing? = nil, opensSettings: Bool = false)"))
        #expect(root.contains("private let opensSettings = LaunchOptions.fromLaunchArguments().screen == .settings"))
    }

    /// The Mac panel's settings glyph, in the theme's icon family; VoiceOver
    /// reads the screen's name.
    @Test func theGearIsTheMacPanelsGlyph() {
        #expect(SettingsGearButton.symbol == "gearshape")
        #expect(UIImage(systemName: SettingsGearButton.symbol) != nil)
        #expect(UIImage(systemName: "\(SettingsGearButton.symbol).fill") != nil)
        #expect(SettingsScreen.title == "Settings")
    }

    // MARK: The screenshot launch argument

    @Test func aLaunchOpensOnTheMainScreenByDefault() {
        #expect(LaunchOptions().screen == .receiver)
        #expect(LaunchOptions { _ in nil }.screen == .receiver)
        #expect(LaunchOptions { $0 == "NapCatScreen" ? "drawer" : nil } == LaunchOptions())
    }

    /// `-NapCatScreen settings` opens Settings and changes nothing else; in
    /// particular it never forces fixtures on a device build.
    @Test func theScreenArgumentOpensSettingsAndNothingElse() {
        let options = LaunchOptions { $0 == "NapCatScreen" ? "settings" : nil }
        #expect(options.screen == .settings)
        #expect(options.fixtureRequested == false)
        #expect(AlertSourceKind.select(options: options, liveCapable: true) == .cloudKit)
        var expected = LaunchOptions()
        expected.screen = .settings
        #expect(options == expected)
    }
}
