import NapCatWire
import ServiceManagement

// MARK: - Settings window composition (Panel 2.0 slice W, issue #78)
//
// What each Settings pane shows, composed ONLY from MenuStateModel's existing
// pure mappings: the views in SettingsPanes.swift render these rows and never
// classify anything. Every function here is pure (`nonisolated static`) and
// table-tested in SettingsWindowTests; the model's thin wrappers feed them its
// published mirrors.

/// One pane of the Settings window, in toolbar order. The raw value is what
/// `DefaultsKey.settingsSelectedPane` stores.
enum SettingsPane: String, CaseIterable, Sendable {
    case general
    case alerts
    case claude

    /// The toolbar label — and the window title while the pane is showing.
    var title: String {
        switch self {
        case .general: return "General"
        case .alerts: return "Alerts"
        case .claude: return "Claude"
        }
    }

    /// The toolbar symbol (the render precedent: gearshape / bell / terminal).
    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .alerts: return "bell"
        case .claude: return "terminal"
        }
    }

    /// The pane the window opens on: the stored one while it is a known pane
    /// this build shows, otherwise the first available pane. Never a guess
    /// from a junk value.
    nonisolated static func restored(stored: Any?, available: [SettingsPane]) -> SettingsPane {
        let fallback = available.first ?? .general
        guard let raw = stored as? String, let pane = SettingsPane(rawValue: raw), available.contains(pane) else {
            return fallback
        }
        return pane
    }
}

/// One row of a Settings pane (a grouped-form cell). Rows carry the strings
/// and states the mappings produced, so a table test can read a pane's whole
/// content without rendering it.
enum SettingsRow: Equatable, Sendable {
    /// The Launch at Login checkbox (OBSERVED SMAppService status), its
    /// caption while the status needs the user, and the System Settings link.
    case launchAtLogin(isOn: Bool, caption: PanelLine?, showsSettingsShortcut: Bool)
    /// The charge-limit cell: the live header ("Pause charging at 90%") with
    /// the switch, the 50–100 % slider, and the feature caption at any
    /// severity.
    case chargeLimit(header: String, isOn: Bool, switchEnabled: Bool, limit: Int, sliderEnabled: Bool,
                     caption: PanelLine?)
    /// A plain, non-interactive fact in place of a control (issue #84: the
    /// firmware-gated charge limit) or under a line (#142: the way out of a
    /// full iCloud): an info glyph and the text, both secondary. A plain
    /// string, NOT a `PanelLine`: it carries no severity, so it never raises
    /// the gear badge and needs no panel home.
    case note(String)
    /// A status line in full, at whatever severity its mapping gave it
    /// (severity icon + text when not nominal).
    case line(PanelLine)
    /// "ntfy settings…" — the EXISTING hardened editor (masked topic, server,
    /// validation; not rewritten here) — and the test send with its shipped
    /// feedback (`SendFeedbackButton`).
    case ntfyButtons
    /// The session alerts' run-floor popup (issue #34): the stored floor, the
    /// rows it offers ("Immediately" among them, issue #242), and the
    /// caption under it, which follows the floor.
    case minimumRun(label: String, seconds: Int, choices: [Int], caption: String)
    /// Project names in alerts: the switch's title and who can read a name.
    /// Its state is the model's published mirror, `projectNamesEnabled`.
    case projectNames(title: String, hint: String)
    /// The phone transport checkbox (F3 stage 1) and its hint.
    case phoneAlerts(title: String, isOn: Bool, hint: String)
    /// #309: "Lock when the lid closes" — the switch (drawn disabled while
    /// the lock is unavailable) and what it does.
    case lidCloseLock(isOn: Bool, enabled: Bool, caption: String)
    /// The detection kill switch (F3, 2026-10-18) and what pausing costs.
    case pauseDetection(isOn: Bool, caption: String)
    /// Where the busy hook comes from: the full installer command, the words
    /// around it, and the note for disk-image installs.
    case hookInstall(intro: String, command: String, note: String)
    /// Issue #111: "Check for Updates…" (disabled while a check is out) and
    /// the passive caption beside it. A plain string, like `.note`: the
    /// update state is never a problem, so it carries no severity — no gear
    /// badge, no panel twin.
    case updateCheck(checking: Bool, caption: String)
    /// The automatic-check checkbox and its disclosure of what the request
    /// exposes.
    case updateAuto(isOn: Bool, disclosure: String)
    /// F4 slice S2: the remote-approvals switch (the panel row's twin; off is
    /// the kill switch), its status while on, and what it does.
    case remoteApprovals(isOn: Bool, caption: PanelLine?, hint: String)
    /// F4 replies: the Replies switch, its lines (the stop or where it
    /// stands, then what the host's own off left), and what it does.
    case replies(isOn: Bool, lines: [PanelLine], hint: String)
    /// #303: the prompt lifetime popup — the lifetime in force, the rows it
    /// offers and the caption under it. Plain strings, like the run floor's:
    /// no severity, so no gear badge and no panel home.
    case promptLifetime(label: String, seconds: Int, choices: [Int], caption: String)
    /// F4 slice S-PAIR-C1 (#168): the pairing's state-word-first line, the
    /// paired phone's code (selectable, monospaced, always shown while one is
    /// paired: public by design, the audit anchor) and, never paired, what
    /// pairing does.
    case pairingStatus(line: PanelLine, fingerprint: PairingFingerprint?, hint: String?)
    /// Never paired: Pair iPhone…. Paired: Pair a New iPhone… and Unpair….
    /// #240, after a refused Unpair (`retry`): Try Again, then Pair iPhone….
    case pairingButtons(paired: Bool, retry: Bool = false)
    /// #252: the Remote approvals group's Advanced section, collapsed until
    /// opened (the view's own state, in memory only): what it is about, why
    /// nothing in it can change in this build, a switch for each riskier
    /// kind of prompt, whether the iPhone may turn them on, and what is
    /// never sent. Plain strings, like `.note`: no severity, so no gear
    /// badge and no panel home. Every control is drawn disabled over its
    /// constant value; none has a setter.
    case approvalsAdvanced(title: String, intro: String, unavailable: String, switches: [SettingsFixedToggle],
                           phone: SettingsFixedToggle, never: String)
}

/// #252: one control of the Advanced section — its label, its caption and
/// the value it is drawn with. Nothing sets it: there is no stored value,
/// defaults key or model action behind it.
struct SettingsFixedToggle: Equatable, Sendable {
    let title: String
    let caption: String
    let isOn: Bool
}

/// One titled group of rows.
struct SettingsSection: Equatable, Sendable {
    let title: String?
    let rows: [SettingsRow]
}

/// A whole pane: its sections, then at most one small footnote.
struct SettingsPaneContent: Equatable, Sendable {
    let sections: [SettingsSection]
    let footnote: String?
}

extension MenuStateModel {
    // MARK: Panes

    /// The panes this wiring can show, in toolbar order: Alerts only with the
    /// lid guard, Claude only with the detection stack (both absent in
    /// debugBattery mode, like their panel rows).
    nonisolated static func settingsPanes(alertsVisible: Bool, claudeVisible: Bool) -> [SettingsPane] {
        [.general] + (alertsVisible ? [.alerts] : []) + (claudeVisible ? [.claude] : [])
    }

    var settingsPanes: [SettingsPane] {
        Self.settingsPanes(alertsVisible: lidGuardVisible, claudeVisible: claudeDetectionVisible)
    }

    /// `now` dates the History lines' relative times.
    func settingsContent(for pane: SettingsPane, now: Double) -> SettingsPaneContent {
        switch pane {
        case .general: return generalPane(now: now)
        case .alerts: return alertsPane(now: now)
        case .claude: return claudePane
        }
    }

    // MARK: General

    /// `now` dates the Updates caption's "checked 2h ago" and the lid-close
    /// lock's failure line.
    func generalPane(now: Double) -> SettingsPaneContent {
        Self.generalPane(loginStatus: loginItemStatus, featureState: featureState, limit: limit,
                         limitEnabled: limitEnabled, lockAvailable: lockScreenAvailable,
                         lidCloseLock: lidCloseLockVisible ? (
                             isOn: lidCloseLockOn, enabled: lockScreenAvailable,
                             status: lidCloseLockStatus(now: now)) : nil,
                         updates: updateCheckVisible ? (
                             autoEnabled: updateCheckAutoEnabled, checking: updateCheckInFlight,
                             caption: Self.updateCheckCaption(checking: updateCheckInFlight,
                                                              lastResult: updateCheckLastResult,
                                                              newer: updateKnownNewer,
                                                              lastAttempt: updateCheckLastAttempt, now: now)) : nil)
    }

    /// Startup (Launch at Login, relocated from Details › General), Charge
    /// Limit (hidden entirely without a battery — ADR §12 — with the same
    /// enable rules as the panel's controls and every feature caption; one
    /// note in place of the controls while the firmware gates charge
    /// control — #84), Lock Screen availability — then (#309, while the
    /// lid-close lock exists and this Mac has a lid) its switch with its
    /// caption and its line, when there is one — and (issue #111) Updates —
    /// the check button with its caption, then the automatic-check checkbox
    /// with its disclosure — while the update check exists (nil in
    /// debugBattery mode).
    nonisolated static func generalPane(
        loginStatus: SMAppService.Status,
        featureState: ChargeLimitFeatureState,
        limit: Int,
        limitEnabled: Bool,
        lockAvailable: Bool,
        lidCloseLock: (isOn: Bool, enabled: Bool, status: PanelLine?)? = nil,
        updates: (autoEnabled: Bool, checking: Bool, caption: String)? = nil
    ) -> SettingsPaneContent {
        let login = launchAtLoginPresentation(for: loginStatus)
        var sections = [SettingsSection(title: "Startup", rows: [
            .launchAtLogin(isOn: login.isOn, caption: launchAtLoginCaption(for: loginStatus),
                           showsSettingsShortcut: login.showSettingsShortcut),
        ])]
        if featureState == .controlUnavailable {
            // #84: nothing here can act, so the switch and the slider give
            // way to the one note. The saved toggle and limit stay stored for
            // when the menu-open probe sees the keys again.
            sections.append(SettingsSection(title: "Charge Limit", rows: [.note(chargeControlUnavailableText)]))
        } else if featureState != .hidden {
            let supported = featureState != .notSupported
            sections.append(SettingsSection(title: "Charge Limit", rows: [
                .chargeLimit(header: limitLabel(limit: limit), isOn: limitEnabled, switchEnabled: supported,
                             limit: limit, sliderEnabled: supported && limitEnabled,
                             caption: chargeLimitCaption(for: featureState)),
            ]))
        }
        var lock: [SettingsRow] = [.line(lockScreenStatus(available: lockAvailable))]
        if let lidCloseLock {
            lock.append(.lidCloseLock(isOn: lidCloseLock.isOn, enabled: lidCloseLock.enabled, caption: lidCloseLockCaption))
            if let status = lidCloseLock.status { lock.append(.line(status)) }
        }
        sections.append(SettingsSection(title: "Lock Screen", rows: lock))
        if let updates {
            sections.append(SettingsSection(title: "Updates", rows: [
                .updateCheck(checking: updates.checking, caption: updates.caption),
                .updateAuto(isOn: updates.autoEnabled, disclosure: updateCheckDisclosure),
            ]))
        }
        return SettingsPaneContent(sections: sections, footnote: nil)
    }

    // MARK: Alerts

    func alertsPane(now: Double) -> SettingsPaneContent {
        Self.alertsPane(
            server: lidServerStatus,
            topic: lidTopicStatus,
            lidLastSend: lidLastSend(now: now),
            sessionAlerts: finishAlertVisible
                ? (minimumRunSeconds: finishAlertMinimumRunSeconds, lastSend: finishAlertLastSend(now: now)) : nil,
            phoneHint: phoneAlertHint,
            phone: phoneTransportVisible ? (isOn: phoneTransportEnabled, line: phoneAlertStatus(now: now)) : nil)
    }

    /// Destination (the server and topic lines — the topic NEVER echoed —
    /// then the existing ntfy editor and the test send), the session alerts'
    /// run floor and the switch for project names, History (the last message per lane, then the phone line's
    /// hint when it has one, #142), the Phone alerts (beta) checkbox, and the
    /// topic-secrecy note as the pane's one footnote. The session and phone
    /// parts exist only while their controllers do (nil in debugBattery mode,
    /// like their panel rows).
    nonisolated static func alertsPane(
        server: PanelLine,
        topic: PanelLine,
        lidLastSend: PanelLine,
        sessionAlerts: (minimumRunSeconds: Int, lastSend: PanelLine)?,
        phoneHint: String? = nil,
        phone: (isOn: Bool, line: PanelLine?)?
    ) -> SettingsPaneContent {
        var sections = [SettingsSection(title: "Destination", rows: [.line(server), .line(topic), .ntfyButtons])]
        if let sessionAlerts {
            let floor = sessionAlerts.minimumRunSeconds
            sections.append(SettingsSection(title: sessionAlertsFloorGroupTitle, rows: [
                .minimumRun(label: sessionAlertsFloorLabel, seconds: floor,
                            choices: sessionAlertsFloorChoices(seconds: floor),
                            caption: sessionAlertsFloorCaption(seconds: floor)),
                .projectNames(title: projectNamesTitle, hint: projectNamesHint),
            ]))
        }
        var history: [SettingsRow] = [.line(lidLastSend)]
        if let sessionAlerts { history.append(.line(sessionAlerts.lastSend)) }
        if let line = phone?.line {
            history.append(.line(line))
            if let phoneHint { history.append(.note(phoneHint)) }
        }
        sections.append(SettingsSection(title: "History", rows: history))
        if let phone {
            sections.append(SettingsSection(title: nil, rows: [
                .phoneAlerts(title: phoneTransportToggleTitle, isOn: phone.isOn, hint: phoneTransportToggleHint),
            ]))
        }
        return SettingsPaneContent(sections: sections, footnote: lidAlertTopicSecrecyNote)
    }

    // MARK: Claude

    var claudePane: SettingsPaneContent {
        Self.claudePane(status: Self.claudeFooterLabel(inFlight: claudeTaskInFlight, paused: claudeDetectionPaused),
                        hook: hookStatus, hookVersion: hookVersionStatus, awake: claudeAwakeLine,
                        paused: claudeDetectionPaused,
                        approvals: remoteApprovalsVisible
                            ? (isOn: remoteApprovalsEnabled, status: remoteApprovalsStatus,
                               policy: remoteApprovalsPolicyLine) : nil,
                        promptLifetime: remoteApprovalsLifetimeSeconds,
                        pairing: pairingPane,
                        replies: repliesStatus.map { (isOn: repliesEnabled, status: repliesStopLine ?? $0, note: repliesNoteLine) })
    }

    /// Detection (the Claude status — the footer label's own words — the
    /// hook liveness and version lines, the holding-awake fact, then the
    /// Pause detection switch with its cost), the busy hook's installer
    /// pointer with the full command, and (F4 slice S2, while the toggle
    /// exists — not in debugBattery mode) Remote approvals: the switch with
    /// its status while on and its hint, then the channel-policy line while
    /// a reading exists — and (S-PAIR-C1, #168, while the pairing controller
    /// exists, whatever the switch says) the pairing rows: its line, with
    /// the paired code, then its buttons — then (#303, given a lifetime,
    /// whatever the switch and the pairing say) the prompt lifetime popup —
    /// and last (#252), whatever the switch and the pairing say, the
    /// Advanced section, one constant. Then (F4 replies, while its
    /// controller exists) the Replies switch, in a group of its own: its
    /// status while on or not nominal, and what the host's own off left.
    nonisolated static func claudePane(
        status: PanelLine,
        hook: PanelLine,
        hookVersion: PanelLine?,
        awake: PanelLine?,
        paused: Bool,
        approvals: (isOn: Bool, status: PanelLine, policy: PanelLine?)? = nil,
        promptLifetime: Int? = nil,
        pairing: PairingPaneState? = nil,
        replies: (isOn: Bool, status: PanelLine, note: PanelLine?)? = nil
    ) -> SettingsPaneContent {
        var detection: [SettingsRow] = [.line(status), .line(hook)]
        if let hookVersion { detection.append(.line(hookVersion)) }
        if let awake { detection.append(.line(awake)) }
        detection.append(.pauseDetection(isOn: paused, caption: pauseDetectionCaption))
        var sections = [
            SettingsSection(title: "Detection", rows: detection),
            SettingsSection(title: "Busy hook", rows: [
                .hookInstall(intro: claudeHookInstallIntro, command: claudeHookInstallCommand,
                             note: claudeHookInstallNote),
            ]),
        ]
        if let approvals {
            var rows: [SettingsRow] = [.remoteApprovals(isOn: approvals.isOn,
                                                        caption: approvals.isOn || approvals.status.severity != .nominal ? approvals.status : nil,
                                                        hint: remoteApprovalsHint)]
            if let policy = approvals.policy { rows.append(.line(policy)) }
            if let pairing { rows += pairingRows(pairing) }
            if let promptLifetime {
                rows.append(.promptLifetime(label: promptLifetimeLabel, seconds: promptLifetime,
                                            choices: RemoteApprovalsPolicy.promptLifetimeChoices, caption: promptLifetimeCaption))
            }
            rows.append(approvalsAdvancedRow)
            sections.append(SettingsSection(title: remoteApprovalsToggleTitle, rows: rows))
        }
        if let replies {
            let status: [PanelLine] = replies.isOn || replies.status.severity != .nominal ? [replies.status] : []
            sections.append(SettingsSection(title: repliesGroupTitle, rows: [
                .replies(isOn: replies.isOn, lines: status + [replies.note].compactMap { $0 }, hint: repliesHint),
            ]))
        }
        return SettingsPaneContent(sections: sections, footnote: nil)
    }

    // MARK: Pairing (S-PAIR-C1, #168)

    nonisolated static let pairingNotPairedLine = "Not paired — remote answers need a paired iPhone"
    nonisolated static let pairingNotPairedHint =
        "Pairing stores the iPhone's public key on this Mac. Pairing alone sends nothing: prompts go to the iPhone only while Remote approvals is on. While the code is up, the Mac looks for the iPhone's reply in your iCloud, and it asks iCloud to delete that reply when the pairing ends."
    nonisolated static let pairingRunningLine = "Pairing — scan the code with your iPhone"
    nonisolated static let pairingRotatingLine = "Rotating — the current pairing keeps working until you confirm the new code"
    nonisolated static let pairButtonTitle = "Pair iPhone…"
    nonisolated static let pairNewButtonTitle = "Pair a New iPhone…"
    nonisolated static let unpairButtonTitle = "Unpair…"
    nonisolated static let unpairAlertTitle = "Unpair iPhone?"
    nonisolated static let unpairAlertText =
        "NapCat turns Remote approvals and Replies off and asks your keychain to remove this iPhone's key. If the key can't be removed, Settings tells you. Pairing again takes about two minutes."
    nonisolated static let unpairAlertConfirm = "Unpair"
    nonisolated static let unpairAlertCancel = "Cancel"
    /// #240: what Settings › Claude says after the keychain refused Unpair's
    /// deletion, what the panel says below the cards (it has no Try Again,
    /// so it says where to find one), and the button.
    nonisolated static let unpairFailedLine =
        "Unpair failed — the iPhone's key couldn't be removed from your keychain"
    nonisolated static let unpairFailedPanelLine = "Unpair failed — try again in Settings › Claude"
    nonisolated static let unpairRetryButtonTitle = "Try Again"
    nonisolated static let unpairRetryAccessibilityLabel = "Try again to remove the iPhone's key"
    /// #268: what Settings › Claude says after a refused Unpair while the
    /// Mac has accepted neither the removal of the live marker nor the write
    /// of the record's file (#343), and the panel's twin below the cards.
    /// The buttons are the refused Unpair's.
    nonisolated static let unpairUnrecordedLine =
        "Unpair failed — the iPhone's key is still in your keychain; NapCat refuses that key and keeps trying to save the Unpair"
    nonisolated static let unpairUnrecordedPanelLine = "Unpair failed — not saved yet; try again in Settings › Claude"
    /// #247: what Settings › Claude says while an item is stored that
    /// NapCat cannot read, and what the panel says below the cards (where to
    /// remove it).
    nonisolated static let pairingUnreadableLine =
        "Key unreadable — the iPhone's key stored in your keychain can't be read"
    nonisolated static let pairingUnreadablePanelLine = "Key unreadable — remove it or pair again in Settings › Claude"
    /// #339: what Settings › Claude says while a key is stored that no live
    /// marker names, and what the panel says below the cards (where to pair
    /// again).
    nonisolated static let pairingNotLiveLine =
        "Pairing not live — pair your iPhone again; NapCat counts the stored key as no pairing until then"
    nonisolated static let pairingNotLivePanelLine = "Pairing not live — pair again in Settings › Claude"
    /// #355: what Settings › Claude says while the iPhone's pairing is of an
    /// earlier version's form (no pairing counts until it is paired again),
    /// and the panel's twin.
    nonisolated static let pairingPairAgainLine =
        "Pair again — your iPhone was paired by an earlier version of NapCat; remote answers need a new pairing"
    nonisolated static let pairingPairAgainPanelLine = "Pair again — pair your iPhone in Settings › Claude"
    /// #355: what Settings › Claude says after Pair iPhone… began nothing for
    /// want of this Mac's pairing key, and the panel's twin.
    nonisolated static let pairingMacKeyUnavailableLine =
        "Can't pair — this Mac couldn't make its pairing key in its Secure Enclave"
    nonisolated static let pairingMacKeyUnavailablePanelLine = "Can't pair — see Settings › Claude"

    /// `Paired — iPhone, since Nov 24, 2026`.
    nonisolated static func pairingPairedLine(since: Date) -> String {
        "Paired — iPhone, since " + since.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// The pairing's status line: nominal in every state but two (never
    /// paired is the default, not a problem), so it raises no gear badge
    /// then. #240: a refused Unpair is a warning — the badge, and the
    /// panel's twin below the cards — and so (#247) is an item NapCat cannot
    /// read, and (#268) a refused Unpair while the Mac has accepted neither
    /// the removal of the live marker nor the write of the record's file
    /// (#343), and (#339) a stored key no live marker names.
    /// ("Changed" is reserved: no honest signal for it exists, so it is not
    /// shown.)
    nonisolated static func pairingStatusLine(_ pane: PairingPaneState) -> PanelLine {
        switch pane {
        case .notPaired: return PanelLine(text: pairingNotPairedLine, severity: .nominal)
        case .pairing: return PanelLine(text: pairingRunningLine, severity: .nominal)
        case .paired(_, let since): return PanelLine(text: pairingPairedLine(since: since), severity: .nominal)
        case .rotating: return PanelLine(text: pairingRotatingLine, severity: .nominal)
        case .unpairFailed: return PanelLine(text: unpairFailedLine, severity: .warning)
        case .unpairUnrecorded: return PanelLine(text: unpairUnrecordedLine, severity: .warning)
        case .unreadable: return PanelLine(text: pairingUnreadableLine, severity: .warning)
        case .notLive: return PanelLine(text: pairingNotLiveLine, severity: .warning)
        case .pairAgain: return PanelLine(text: pairingPairAgainLine, severity: .warning)
        case .macKeyUnavailable: return PanelLine(text: pairingMacKeyUnavailableLine, severity: .warning)
        }
    }

    /// The pairing line's panel twin: the pane's line, at the pane's
    /// severity, in the panel's words where they differ — #240, after a
    /// refused Unpair, where to try again (#268: and, while the Mac has
    /// accepted neither the removal of the live marker nor the write of the
    /// record's file (#343), that it is not saved yet); #247,
    /// for an item NapCat cannot read, where to remove it; #339, for a stored
    /// key no live marker names, where to pair again.
    nonisolated static func pairingPanelLine(_ pane: PairingPaneState) -> PanelLine {
        let line = pairingStatusLine(pane)
        switch pane {
        case .unpairFailed: return PanelLine(text: unpairFailedPanelLine, severity: line.severity)
        case .unpairUnrecorded: return PanelLine(text: unpairUnrecordedPanelLine, severity: line.severity)
        case .unreadable: return PanelLine(text: pairingUnreadablePanelLine, severity: line.severity)
        case .notLive: return PanelLine(text: pairingNotLivePanelLine, severity: line.severity)
        case .pairAgain: return PanelLine(text: pairingPairAgainPanelLine, severity: line.severity)
        case .macKeyUnavailable: return PanelLine(text: pairingMacKeyUnavailablePanelLine, severity: line.severity)
        case .notPaired, .pairing, .paired, .rotating: return line
        }
    }

    nonisolated static func pairingRows(_ pane: PairingPaneState) -> [SettingsRow] {
        switch pane {
        case .notPaired, .pairing:
            return [.pairingStatus(line: pairingStatusLine(pane), fingerprint: nil, hint: pairingNotPairedHint),
                    .pairingButtons(paired: false)]
        case .pairAgain, .macKeyUnavailable:
            // #355: no pairing counts; Pair iPhone… pairs (again).
            return [.pairingStatus(line: pairingStatusLine(pane), fingerprint: nil, hint: nil), .pairingButtons(paired: false)]
        case .paired(let fingerprint, _), .rotating(let fingerprint, _):
            return [.pairingStatus(line: pairingStatusLine(pane), fingerprint: fingerprint, hint: nil), .pairingButtons(paired: true)]
        case .unpairFailed, .unpairUnrecorded:
            return [.pairingStatus(line: pairingStatusLine(pane), fingerprint: nil, hint: nil),
                    .pairingButtons(paired: false, retry: true)]
        case .unreadable, .notLive:
            // #247: no code to show; Pair a New iPhone… replaces the item,
            // and Unpair… (the same confirmed Unpair) removes it. #339: the
            // same for a stored key no live marker names.
            return [.pairingStatus(line: pairingStatusLine(pane), fingerprint: nil, hint: nil), .pairingButtons(paired: true)]
        }
    }

    // MARK: Advanced (#252)

    /// The Advanced section's words: the riskier kinds of prompt, each with
    /// its caption; whether the iPhone may turn them on; what is never
    /// sent; and why nothing in the section can change in this build
    /// (`advancedUnavailable`).
    nonisolated static let advancedTitle = "Advanced"
    nonisolated static let advancedIntro =
        "Riskier kinds of prompt. Each stays on this Mac until you turn its switch on, and then stays on until you turn it off. Turning one on needs Touch ID or your password."
    nonisolated static let advancedUnavailable =
        "Not available yet — these stay on this Mac in this version."
    nonisolated static let advancedAdminTitle = "Admin commands"
    nonisolated static let advancedAdminCaption =
        "sudo and similar commands, system folders. One Allow can change the whole Mac."
    nonisolated static let advancedClaudeSettingsTitle = "Claude settings and startup files"
    nonisolated static let advancedClaudeSettingsCaption =
        "Claude's settings and hooks, git hooks, shell startup files. A change here can run later, or stop Claude asking at all."
    nonisolated static let advancedSecretsTitle = "Secrets"
    nonisolated static let advancedSecretsCaption =
        "Key, token and password files, and commands holding a credential. Their text goes to your iPhone through iCloud."
    nonisolated static let advancedPhoneTitle = "Let my iPhone turn these on"
    nonisolated static let advancedPhoneCaption =
        "A notice on the iPhone can turn one on with Face ID. Off: only this Mac can."
    nonisolated static let advancedNeverSent =
        "Never sent, and there is no switch for it: NapCat's own pairing and settings, your alert topic, your keychain, and Claude Code's helper list."

    /// The section, the same in every state this build can reach: the three
    /// switches off, the iPhone checkbox ticked, each drawn disabled.
    nonisolated static var approvalsAdvancedRow: SettingsRow {
        .approvalsAdvanced(
            title: advancedTitle, intro: advancedIntro, unavailable: advancedUnavailable,
            switches: [
                SettingsFixedToggle(title: advancedAdminTitle, caption: advancedAdminCaption, isOn: false),
                SettingsFixedToggle(title: advancedClaudeSettingsTitle, caption: advancedClaudeSettingsCaption, isOn: false),
                SettingsFixedToggle(title: advancedSecretsTitle, caption: advancedSecretsCaption, isOn: false),
            ],
            phone: SettingsFixedToggle(title: advancedPhoneTitle, caption: advancedPhoneCaption, isOn: true),
            never: advancedNeverSent)
    }
}
