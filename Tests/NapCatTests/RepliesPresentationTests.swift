// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import Testing
@testable import NapCat

/// What the owner sees of Replies: one group with one switch in Settings ›
/// Claude, where it stands, and one of three fixed lines after the host
/// turned Replies off by itself, shown under the switch and, in words that
/// say where the switch is, at the panel's top level until the owner turns
/// Replies on again, NapCat quit and opened again in between included; and,
/// while Replies are on and offers do not get through, one line that says why.
/// Through the real Replies controller and its real host.
@MainActor
struct RepliesPresentationTests {
    nonisolated static let unconfirmed = "Replies are off — a session reported a reply it could not confirm. Its words may still be in "
        + "that conversation: type nothing there, and clear or close it. Turn Replies on here to resume."
    nonisolated static let noWord = "Replies are off — no word from a session after a reply. Its words may still be in that "
        + "conversation: type nothing there, and clear or close it. Turn Replies on here to resume."
    nonisolated static let command = "Replies are off — a session reported a reply as a command. Check that session, then turn Replies on here to resume."
    /// The panel's twins: the same report, and where the switch is.
    nonisolated static let unconfirmedPanel = "Replies are off — a session reported a reply it could not confirm. Its words may still be in "
        + "that conversation: type nothing there, and clear or close it. Turn Replies on in Settings › Claude to resume."
    nonisolated static let noWordPanel = "Replies are off — no word from a session after a reply. Its words may still be in that "
        + "conversation: type nothing there, and clear or close it. Turn Replies on in Settings › Claude to resume."
    nonisolated static let commandPanel = "Replies are off — a session reported a reply as a command. Check that session, then turn Replies on "
        + "in Settings › Claude to resume."

    /// Why offers do not get through, under the switch and in the panel.
    nonisolated static let troubles: [(RepliesTrouble, settings: String, panel: String)] = [
        (.iCloud, "Replies not getting through iCloud — check this Mac's internet, iCloud sign-in and iCloud storage",
         "Replies not getting through iCloud — check this Mac's internet, iCloud sign-in and iCloud storage"),
        (.sessions, "Replies cannot reach Claude Code sessions — turn Replies off and on here",
         "Replies cannot reach Claude Code sessions — turn Replies off and on in Settings › Claude"),
        (.key, "Replies not getting through — this Mac's key did not sign; pair your iPhone again",
         "Replies not getting through — this Mac's key did not sign; pair your iPhone again in Settings › Claude"),
    ]

    /// The panel's two lines for Replies while a re-arm is out.
    static let turningBackOn = PanelLine(text: "Replies turning back on — checking that the stop is cleared", severity: .info)
    static let stillStopped = PanelLine(text: "Replies still stopped from your iPhone — turn on in Settings › Claude to resume", severity: .warning)

    static let nominal = PanelLine(text: "Idle", severity: .nominal)

    /// The Replies row, when the pane has one.
    static func row(_ model: MenuStateModel) -> (isOn: Bool, lines: [PanelLine], hint: String)? {
        for case .replies(let isOn, let lines, let hint) in model.claudePane.sections.flatMap(\.rows) { return (isOn, lines, hint) }
        return nil
    }

    // MARK: - The three lines

    /// The host's five values, each to its one fixed line under the switch
    /// and its one twin in the panel: a warning, with its icon.
    @Test func eachValueHasItsOneLine() {
        let expected: [(ReplyLinkHost.Halt, String, String)] = [
            (.kept, Self.unconfirmed, Self.unconfirmedPanel), (.late, Self.unconfirmed, Self.unconfirmedPanel),
            (.mismatch, Self.unconfirmed, Self.unconfirmedPanel), (.noWord, Self.noWord, Self.noWordPanel),
            (.command, Self.command, Self.commandPanel),
        ]
        for (halt, text, panelText) in expected {
            let line = MenuStateModel.repliesNoteLine(RepliesNote(halt))
            #expect(line == PanelLine(text: text, severity: .warning), "\(halt)")
            #expect(MenuStateModel.repliesNotePanelLine(RepliesNote(halt)) == PanelLine(text: panelText, severity: .warning), "\(halt)")
            #expect(MenuStateModel.placement(ofSettingsLine: line.severity) == .topLevel && MenuStateModel.severitySymbol(line.severity) != nil)
        }
        let texts = Set(RepliesNote.allCases.map { MenuStateModel.repliesNoteLine($0).text })
        let panelTexts = Set(RepliesNote.allCases.map { MenuStateModel.repliesNotePanelLine($0).text })
        #expect(texts == [Self.unconfirmed, Self.noWord, Self.command] && panelTexts == [Self.unconfirmedPanel, Self.noWordPanel, Self.commandPanel])
        #expect(texts.union(panelTexts).allSatisfy { !$0.contains("Esc") && $0.rangeOfCharacter(from: .decimalDigits) == nil })
    }

    /// Every line that sends the owner to a switch the panel does not have
    /// says where it is; under the switch itself, "here" is enough.
    @Test func thePanelsWordsSayWhereTheSwitchIs() {
        for note in RepliesNote.allCases {
            let here = MenuStateModel.repliesNoteLine(note).text
            let there = MenuStateModel.repliesNotePanelLine(note).text
            #expect(here.hasSuffix("urn Replies on here to resume.") && !here.contains("Settings"), "\(note)")
            #expect(there == here.replacingOccurrences(of: "Replies on here", with: "Replies on in Settings › Claude"), "\(note): one report, two places")
        }
        for text in [MenuStateModel.remoteStopPanelText, MenuStateModel.remoteStopFailedPanelText] {
            #expect(text.contains("Remote approvals and Replies are off") && text.hasSuffix("Replies: Settings › Claude."), "\(text)")
        }
    }

    /// A stop in the panel names both switches it turned off, at the
    /// Settings line's own severity; the row's own re-arm keeps its line.
    @Test func thePanelsStopNamesBothSwitches() {
        let rows: [(stopped: Bool, rearming: Bool, failed: Bool, text: String?)] = [
            (true, false, false, "Stopped from your iPhone — Remote approvals and Replies are off; turn each one back on. Replies: Settings › Claude."),
            (true, false, true, "Still stopped — could not confirm the stop is cleared. Remote approvals and Replies are off; turn one on to try again. "
                + "Replies: Settings › Claude."),
            (true, true, false, "Turning back on — checking that the stop is cleared"),
            (false, false, false, nil), (false, false, true, nil), (false, true, false, nil),
        ]
        for row in rows {
            let line = MenuStateModel.remoteStopPanelLine(stopped: row.stopped, rearming: row.rearming, rearmFailed: row.failed)
            let own = MenuStateModel.remoteStopLine(stopped: row.stopped, rearming: row.rearming, rearmFailed: row.failed)
            #expect(line?.text == row.text && line?.severity == own?.severity, "\(row)")
        }
    }

    /// Under the switch, and in the panel: one line, one severity. The two
    /// reasons with a next step say it as seen from where they show, so no
    /// line under the switch gives the panel's directions.
    @Test func eachPhaseHasItsOneLine() {
        let rows: [(RepliesPhase, String, panel: String?, PanelSeverity)] = [
            (.off, "Off", nil, .nominal), (.on, "On — listening for Claude Code sessions on this Mac", nil, .nominal),
            (.unavailable(.checking), "Checking the paired iPhone", nil, .nominal),
            (.unavailable(.noICloud), "Replies not listening — this build cannot reach iCloud", nil, .info),
            (.unavailable(.notPaired), "Replies not listening — pair your iPhone first",
             "Replies not listening — pair your iPhone in Settings › Claude", .info),
            (.unavailable(.notListening), "Replies not listening — could not start; reopen Settings to retry",
             "Replies not listening — could not start; reopen the menu to retry", .warning),
        ]
        for (phase, text, panel, severity) in rows {
            #expect(MenuStateModel.repliesStatus(phase: phase) == PanelLine(text: text, severity: severity), "\(phase)")
            #expect(MenuStateModel.repliesPanelStatus(phase: phase) == PanelLine(text: panel ?? text, severity: severity), "\(phase)")
            #expect(!text.contains("Settings ›") && !text.contains("menu"), "\(phase): the panel's directions under the switch")
        }
        #expect(rows.count == RepliesHold.allCases.count + 2)
    }

    /// While a re-arm is out the panel says what Replies do: turning back on
    /// is calm, still stopped is a warning, with its icon, that says where
    /// to turn them on.
    @Test func aRearmSaysWhatRepliesDo() {
        let asked = MenuStateModel.repliesRearmPanelLine(asked: true)
        let notAsked = MenuStateModel.repliesRearmPanelLine(asked: false)
        #expect(asked == Self.turningBackOn && notAsked == Self.stillStopped)
        for line in [asked, notAsked] {
            let shows: Bool = MenuStateModel.placement(ofSettingsLine: line.severity) == .topLevel
            #expect(shows && MenuStateModel.severitySymbol(line.severity) != nil && line.text.hasPrefix("Replies "), "\(line)")
        }
    }

    /// The gear's badge: no iCloud and no paired iPhone raise none, as on
    /// the Remote approvals row, though the panel still says so in words; a
    /// host that could not listen does.
    @Test func onlyAFailureToListenRaisesTheGearsBadge() {
        let rows: [(RepliesPhase, PanelSeverity)] = [
            (.off, .nominal), (.on, .nominal), (.unavailable(.checking), .nominal), (.unavailable(.noICloud), .nominal),
            (.unavailable(.notPaired), .nominal), (.unavailable(.notListening), .warning),
        ]
        for (phase, badge) in rows {
            #expect(MenuStateModel.repliesBadgeSeverity(phase: phase) == badge, "\(phase)")
        }
        #expect(rows.count == RepliesHold.allCases.count + 2)
        for hold in [RepliesHold.noICloud, .notPaired] {
            #expect(MenuStateModel.placement(ofSettingsLine: MenuStateModel.repliesStatus(phase: .unavailable(hold)).severity) == .topLevel, "\(hold)")
        }
    }

    /// Why offers do not get through: one fixed line for each reason under
    /// the switch and one in the panel, a warning with its icon, with no
    /// number in it. Only the panel's says where the switch is.
    @Test func eachReasonOffersDoNotGetThroughHasItsOneLine() {
        #expect(Self.troubles.map(\.0) == RepliesTrouble.allCases)
        for (trouble, settings, panel) in Self.troubles {
            let line = MenuStateModel.repliesTroubleLine(trouble)
            let twin = MenuStateModel.repliesTroublePanelLine(trouble)
            #expect(line == PanelLine(text: settings, severity: .warning), "\(trouble)")
            #expect(twin == PanelLine(text: panel, severity: .warning), "\(trouble)")
            #expect(MenuStateModel.placement(ofSettingsLine: line.severity) == .topLevel && MenuStateModel.severitySymbol(line.severity) != nil)
            for text in [line.text, twin.text] {
                #expect(text.rangeOfCharacter(from: .decimalDigits) == nil && text.hasPrefix("Replies "), "\(trouble)")
            }
            #expect(!line.text.contains("Settings ›"), "\(trouble): the panel's directions under the switch")
        }
    }

    // MARK: - The Settings group

    /// The group is last, there with its controller alone; its status shows
    /// while on or not nominal, and a stop and a line both show.
    @Test func theGroupHoldsTheSwitchAndItsLines() {
        let pane = { (replies: (isOn: Bool, status: PanelLine, note: PanelLine?)?) in
            MenuStateModel.claudePane(status: Self.nominal, hook: Self.nominal, hookVersion: nil, awake: nil, paused: false, replies: replies)
        }
        #expect(!pane(nil).sections.contains { $0.title == "Replies" })
        let off = PanelLine(text: "Off", severity: .nominal)
        let on = PanelLine(text: "On", severity: .nominal)
        let stop = PanelLine(text: "Stopped", severity: .warning)
        let note = PanelLine(text: "Told", severity: .warning)
        let rows: [(Bool, PanelLine, PanelLine?, [PanelLine])] = [
            (false, off, nil, []), (true, on, nil, [on]), (false, off, note, [note]), (false, stop, note, [stop, note]), (false, stop, nil, [stop]),
        ]
        for (isOn, status, line, lines) in rows {
            let last = pane((isOn: isOn, status: status, note: line)).sections.last
            #expect(last == SettingsSection(title: "Replies", rows: [.replies(isOn: isOn, lines: lines, hint: MenuStateModel.repliesHint)]))
        }
        #expect(MenuStateModel.repliesToggleTitle == "Preview: replies from your iPhone")
        // AMENDED (#388, deliberate): the hint says first that this version
        // does not deliver replies yet, and that on sends the end of Claude's
        // last message through iCloud (was: that this version does not offer
        // replies yet, then what on does on this Mac alone), since on now
        // makes offers and no reply is delivered.
        // AMENDED (#395, deliberate): the hint starts with what on does (was:
        // that this version does not deliver replies yet), since a reply now
        // reaches its session.
        #expect(MenuStateModel.repliesHint == "While on, NapCat listens on this Mac for Claude Code "
            + "sessions that take replies from your paired iPhone, and sends the end of Claude's last message to it through your iCloud. "
            + "Off ends every open reply at once. Only this switch, on this Mac, turns Replies on.")
    }

    // MARK: - Through the model

    @Test func withoutItsControllerThereIsNoGroupAndNoLine() async throws {
        try await SettingsWindowTests.withClaudeModel(replies: nil) { model in
            #expect(!model.repliesVisible && Self.row(model) == nil && model.repliesStatus == nil && model.repliesNoteLine == nil)
            #expect(model.repliesStopLine == nil && !model.repliesEnabled && model.repliesNotePanelLine == nil && model.repliesRearmPanelLine == nil)
            #expect(model.repliesPanelStatus == nil)
            model.setRepliesEnabled(true)
            #expect(!model.repliesEnabled)
        }
    }

    /// Without it a re-arm of the Remote approvals switch has no line about
    /// Replies.
    @Test func withoutItsControllerARearmSaysNothingOfReplies() async throws {
        let (approvals, world, _) = try RepliesStopTests.joined()
        try await SettingsWindowTests.withClaudeModel(replies: nil, approvals: approvals.controller) { model in
            model.setRemoteApprovalsEnabled(true)
            #expect(model.remoteApprovalsStopped && model.remoteApprovalsRearming, "vacuity: the re-arm is out")
            #expect(model.repliesRearmPanelLine == nil)
        }
        RepliesStopTests.finish(approvals, world)
    }

    /// Through the model: no paired iPhone and no iCloud leave the gear as
    /// it was, and show in words.
    @Test(arguments: [true, false])
    func theCalmReasonsRaiseNoBadge(_ reachable: Bool) async throws {
        let world = try RepliesWorld(reachable: reachable)
        world.paired = false
        try await SettingsWindowTests.withClaudeModel(replies: world.controller) { model in
            let calm = model.settingsBadge
            model.setRepliesEnabled(true)
            let hold: RepliesHold = reachable ? .notPaired : .noICloud
            await world.spin { world.controller.phase == .unavailable(hold) }
            model.refresh()
            #expect(model.repliesPhase == .unavailable(hold) && model.repliesStatus?.severity == .info)
            #expect(model.settingsBadge == calm && calm == .nominal, "the gear is as it was")
            world.controller.shutdown()
        }
    }

    /// While Replies are on and an offer did not get through, one line says
    /// so in place of the line that they listen, the switch still on; the
    /// panel says it once, and the gear has its badge. An opening leaves it
    /// there. The next published offer, and an off, take all of it away.
    @Test(arguments: [(RepliesOfferReport.notSaved, RepliesTrouble.iCloud), (.notSigned, .key)], [true, false])
    func anOfferThatDoesNotGetThroughShowsInBothPlaces(_ told: (RepliesOfferReport, RepliesTrouble), _ isPublished: Bool) async throws {
        let (report, trouble) = told
        let world = try RepliesWorld()
        try await SettingsWindowTests.withClaudeModel(replies: world.controller) { model in
            world.controller.setChangeHandler { model.refresh() }
            let calm = model.settingsBadge
            #expect(calm == .nominal && model.repliesTrouble == nil)
            model.setRepliesEnabled(true)
            await world.spin { model.repliesPhase == .on }
            let listening: PanelLine = MenuStateModel.repliesStatus(phase: .on)
            #expect(Self.row(model)?.lines == [listening] && model.repliesPanelStatus == listening && model.settingsBadge == calm)
            world.tell(report)
            await world.spin { model.repliesTrouble != nil }
            world.controller.reconcile()
            await world.settle()
            model.refresh()
            let line: PanelLine = MenuStateModel.repliesTroubleLine(trouble)
            #expect(Self.row(model)?.lines == [line] && Self.row(model)?.isOn == true && model.repliesPhase == .on)
            #expect(model.repliesPanelStatus == MenuStateModel.repliesTroublePanelLine(trouble))
            #expect(model.repliesNotePanelLine == nil && model.repliesRearmPanelLine == nil, "the panel says it once")
            let own: [PanelSeverity] = model.settingsResidentSeverities(.claude).filter { $0 == .warning }
            #expect(model.settingsBadge == .warning && own.count == 1, "\(own)")
            if isPublished { world.tell(.published) } else { model.setRepliesEnabled(false) }
            await world.spin { model.repliesTrouble == nil }
            model.refresh()
            #expect(model.repliesTrouble == nil && model.settingsBadge == calm)
            let left: [PanelLine] = isPublished ? [listening] : []
            #expect(Self.row(model)?.lines == left && Self.row(model)?.isOn == isPublished)
            let written: [Bool] = isPublished ? [true] : [true, false]
            #expect(world.values == written, "the line writes no switch")
            world.controller.shutdown()
        }
    }

    /// An armed file that could not be made shows its line in both places
    /// from the start on, each saying where the switch is from there.
    @Test func anArmedFileThatCannotBeMadeShowsInBothPlaces() async throws {
        let world = try RepliesWorld()
        try FileManager.default.createDirectory(atPath: world.armedFile, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: world.link.root.path + "/link")
        try await SettingsWindowTests.withClaudeModel(replies: world.controller) { model in
            world.controller.setChangeHandler { model.refresh() }
            model.setRepliesEnabled(true)
            await world.spin { model.repliesPhase == .on }
            let line: PanelLine = MenuStateModel.repliesTroubleLine(.sessions)
            #expect(Self.row(model)?.lines == [line] && Self.row(model)?.isOn == true)
            #expect(model.repliesPanelStatus == MenuStateModel.repliesTroublePanelLine(.sessions) && model.settingsBadge == .warning)
            world.controller.shutdown()
        }
    }

    /// The switch forwards to the controller; a firing's line stands, with
    /// the gear's badge, through openings and until the next switch-on.
    @Test(arguments: [("kept", unconfirmed, unconfirmedPanel), ("no word", noWord, noWordPanel), ("command", command, commandPanel)])
    func aFiringsLineStandsUntilTheOwnerTurnsRepliesOn(_ name: String, _ text: String, _ panelText: String) async throws {
        let world = try RepliesWorld()
        try await SettingsWindowTests.withClaudeModel(replies: world.controller) { model in
            world.controller.setChangeHandler { model.refresh() }
            #expect(Self.row(model)?.isOn == false && Self.row(model)?.lines.isEmpty == true)
            let calm = model.settingsBadge
            model.setRepliesEnabled(true)
            await world.spin { model.repliesPhase == .on }
            #expect(Self.row(model)?.isOn == true)
            #expect(Self.row(model)?.lines == [MenuStateModel.repliesStatus(phase: .on)] && model.repliesNoteLine == nil)
            try RepliesControllerTests.fire(world, name)
            await world.spin { model.repliesNoteLine != nil }
            let line = PanelLine(text: text, severity: .warning)
            world.controller.reconcile()
            model.refresh()
            #expect(model.repliesNoteLine == line && Self.row(model)?.lines == [line] && Self.row(model)?.isOn == false)
            #expect(model.repliesNotePanelLine == PanelLine(text: panelText, severity: .warning))
            #expect(model.settingsBadge == max(calm, .warning) && model.repliesStatus?.severity == .nominal)
            model.setRepliesEnabled(true)
            await world.spin { model.repliesPhase == .on }
            #expect(model.repliesNoteLine == nil && model.repliesNotePanelLine == nil && model.settingsBadge == calm)
            model.setRepliesEnabled(false)
            #expect(Self.row(model)?.isOn == false && !world.link.socketExists)
        }
    }

    /// NapCat quits and opens again: from the model's first refresh the same
    /// line stands under the switch, which is off, and its twin in the panel,
    /// with the gear's badge, whatever the stored switch reads. The owner's
    /// switch-on takes all three away, for the next launch too.
    @Test(arguments: [("kept", unconfirmed, unconfirmedPanel), ("no word", noWord, noWordPanel), ("command", command, commandPanel)])
    func aFiringsLineIsThereAgainWhenNapCatOpensAgain(_ name: String, _ text: String, _ panelText: String) async throws {
        let first = try RepliesWorld()
        try await RepliesControllerTests.told(first, name)
        first.controller.shutdown()
        let line = PanelLine(text: text, severity: .warning)
        let panelLine = PanelLine(text: panelText, severity: .warning)
        for stored in [false, true] {
            first.stored = stored
            let next = try first.relaunched()
            try await SettingsWindowTests.withClaudeModel(replies: next.controller) { model in
                next.controller.setChangeHandler { model.refresh() }
                model.refresh()
                #expect(Self.row(model)?.lines == [line] && Self.row(model)?.isOn == false, "before the stored switch is read")
                next.controller.reconcile()
                await next.settle()
                model.refresh()
                #expect(Self.row(model)?.lines == [line] && Self.row(model)?.isOn == false && !model.repliesEnabled)
                #expect(model.repliesNoteLine == line && model.repliesNotePanelLine == panelLine)
                #expect(MenuStateModel.placement(ofSettingsLine: panelLine.severity) == .topLevel && model.settingsBadge == .warning)
                model.setRepliesEnabled(true)
                await next.spin { model.repliesPhase == .on }
                #expect(model.repliesNoteLine == nil && model.repliesNotePanelLine == nil && model.settingsBadge == .nominal)
                next.controller.shutdown()
            }
            let last = try next.relaunched()
            try await SettingsWindowTests.withClaudeModel(replies: last.controller) { model in
                model.refresh()
                #expect(model.repliesNoteLine == nil && model.repliesNotePanelLine == nil && Self.row(model)?.lines.isEmpty == true)
            }
        }
    }

    /// Opened again with a stop in force too: both lines show, in both
    /// places, and the re-arm Replies asked for takes both away.
    @Test func aKeptLineShowsBesideAStopsLine() async throws {
        let (approvals, world, _) = try RepliesStopTests.joined(stored: true, kept: "command")
        try await SettingsWindowTests.withClaudeModel(replies: world.controller, approvals: approvals.controller) { model in
            world.controller.reconcile()
            model.refresh()
            let stopped = try #require(MenuStateModel.remoteStopLine(stopped: true, rearming: false, rearmFailed: false))
            let line = PanelLine(text: Self.command, severity: .warning)
            #expect(Self.row(model)?.lines == [stopped, line] && Self.row(model)?.isOn == false)
            #expect(model.repliesNotePanelLine == PanelLine(text: Self.commandPanel, severity: .warning))
            #expect(model.remoteApprovalsPanelStatus == PanelLine(text: MenuStateModel.remoteStopPanelText, severity: .warning))
            model.setRepliesEnabled(true)
            await RepliesStopTests.confirmGone(approvals)
            await world.spin { world.controller.phase == .on }
            model.refresh()
            #expect(model.repliesPhase == .on && model.repliesNoteLine == nil && model.repliesNotePanelLine == nil)
            #expect(!model.remoteApprovalsStopped && world.kept == nil)
        }
        RepliesStopTests.finish(approvals, world)
    }

    /// With a stop in force the group shows the stop's own line, beside a
    /// firing's; the re-arm shows under the switch that asked for it. In the
    /// panel the stop's row names both switches, and Replies have a line of
    /// their own while a re-arm is out, whoever asked for it.
    @Test func aStopShowsUnderTheSwitchBesideAFiringsLine() async throws {
        let (approvals, world, gate) = try RepliesStopTests.joined(stopped: false)
        try await SettingsWindowTests.withClaudeModel(replies: world.controller, approvals: approvals.controller) { model in
            await world.turnOn()
            try RepliesControllerTests.fire(world, "command")
            await world.spin { world.controller.note != nil }
            gate.stopFound()
            await world.spin { approvals.controller.stopped }
            model.refresh()
            let stopped = try #require(MenuStateModel.remoteStopLine(stopped: true, rearming: false, rearmFailed: false))
            let rearming = try #require(MenuStateModel.remoteStopLine(stopped: true, rearming: true, rearmFailed: false))
            let line = PanelLine(text: Self.command, severity: .warning)
            #expect(Self.row(model)?.lines == [stopped, line] && model.remoteApprovalsStatus == stopped)
            let both = PanelLine(text: MenuStateModel.remoteStopPanelText, severity: .warning)
            #expect(model.remoteApprovalsPanelStatus == both && model.repliesRearmPanelLine == nil)
            model.setRepliesEnabled(true)
            #expect(Self.row(model)?.lines == [rearming, line] && Self.row(model)?.isOn == false)
            #expect(model.remoteApprovalsStatus == stopped, "the approvals switch did not ask")
            #expect(model.repliesRearmPanelLine == Self.turningBackOn, "the panel says it too")
            #expect(model.remoteApprovalsPanelStatus == stopped, "the row speaks for its own switch")
            model.setRemoteApprovalsEnabled(true)
            #expect(model.remoteApprovalsStatus == rearming, "and joins")
            #expect(model.remoteApprovalsPanelStatus == rearming && model.repliesRearmPanelLine == Self.turningBackOn, "a line for each switch")
            RepliesStopTests.finish(approvals, world)
        }
    }

    /// A re-arm the Remote approvals switch alone asked for: in Settings the
    /// Replies switch keeps the stop's warning, and the panel warns too, that
    /// Replies are still stopped and where to turn them on, until that switch
    /// joins or the re-arm ends.
    @Test(arguments: [true, false])
    func aRearmForApprovalsAloneSaysRepliesStayStopped(_ joins: Bool) async throws {
        let (approvals, world, _) = try RepliesStopTests.joined()
        try await SettingsWindowTests.withClaudeModel(replies: world.controller, approvals: approvals.controller) { model in
            let stopped = try #require(MenuStateModel.remoteStopLine(stopped: true, rearming: false, rearmFailed: false))
            let rearming = try #require(MenuStateModel.remoteStopLine(stopped: true, rearming: true, rearmFailed: false))
            #expect(model.repliesRearmPanelLine == nil, "the stop's own row names both")
            model.setRemoteApprovalsEnabled(true)
            #expect(model.remoteApprovalsPanelStatus == rearming && Self.row(model)?.lines == [stopped])
            #expect(model.repliesRearmPanelLine == Self.stillStopped)
            if joins {
                model.setRepliesEnabled(true)
                #expect(Self.row(model)?.lines == [rearming] && model.repliesRearmPanelLine == Self.turningBackOn)
            }
            await RepliesStopTests.confirmGone(approvals)
            model.refresh()
            #expect(!model.remoteApprovalsStopped && model.repliesRearmPanelLine == nil, "the re-arm has ended")
        }
        RepliesStopTests.finish(approvals, world)
    }

    /// A re-arm the Replies switch asked for that is not confirmed: the
    /// panel's row says so for both switches, and the line goes.
    @Test func aRearmNotConfirmedNamesBothSwitches() async throws {
        let (approvals, world, _) = try RepliesStopTests.joined()
        try await SettingsWindowTests.withClaudeModel(replies: world.controller, approvals: approvals.controller) { model in
            model.setRepliesEnabled(true)
            #expect(model.repliesRearmPanelLine != nil)
            RemoteStopRearmTests.answerDeletion(approvals, 0, [.batchSucceeded])
            await RemoteStopRearmTests.spin { approvals.controller.rearmFailed }
            model.refresh()
            #expect(model.repliesRearmPanelLine == nil)
            #expect(model.remoteApprovalsPanelStatus == PanelLine(text: MenuStateModel.remoteStopFailedPanelText, severity: .warning))
            #expect(Self.row(model)?.lines == [model.remoteApprovalsStatus], "in Settings each switch keeps the stop's own words")
            RepliesStopTests.finish(approvals, world)
        }
    }
}
