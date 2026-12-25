import NapCatWire
import ServiceManagement
import SwiftUI

// MARK: - Panel presentation types (UI redesign, 2026-10-18 — PLAN.md
// "UI Redesign — Menu Panel"; design frozen the same day on one layout)

/// How loud a panel line is. Decided ONLY by the pure mappings below — the
/// view never classifies a string as a warning. Anything above `.nominal`
/// renders with an icon AND text (never color alone).
enum PanelSeverity: Int, Comparable, CaseIterable, Sendable {
    case nominal, info, warning, error

    static func < (lhs: PanelSeverity, rhs: PanelSeverity) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// One rendered status line plus its severity.
struct PanelLine: Equatable, Sendable {
    let text: String
    let severity: PanelSeverity
}

/// Where a line renders. See `MenuStateModel.placement(ofSettingsLine:)`.
enum PanelTier: Equatable, Sendable {
    /// In the panel (and in its Settings pane).
    case topLevel
    /// In its Settings pane only.
    case settings
}

/// Every SF Symbol name the panel uses, in one place so a unit test can prove
/// each resolves on this macOS (a missing symbol renders as nothing at all).
enum PanelSymbol {
    static let stayAwake = "cup.and.saucer"
    /// The icon-only Lock Screen button (2026-10-21 declutter), in the
    /// battery header's top-right corner since 2026-10-22 — no longer a
    /// leading-column row symbol.
    static let lockScreen = "lock.display"
    static let chargeLimit = "battery.75percent"
    static let lidAlert = "bell"
    /// Track C (finish + waiting pushes): a finish flag, distinct from the
    /// lid alert's bell.
    static let sessionAlerts = "flag.checkered"
    static let desktop = "desktopcomputer"
    static let charging = "bolt.fill"
    static let battery = "battery.100"
    static let info = "info.circle"
    static let warning = "exclamationmark.triangle.fill"
    static let error = "xmark.octagon.fill"
    /// After "Sent" on the test-send button once ntfy accepted it (#67).
    static let sent = "checkmark"
    /// The footer's Settings gear (slice W, issue #78).
    static let settings = "gearshape"
    /// F4 slice S2: the Remote approvals row — a checked shield, distinct
    /// from the two alert glyphs.
    static let remoteApprovals = "checkmark.shield"

    static let all = [stayAwake, lockScreen, chargeLimit, lidAlert, sessionAlerts,
                      desktop, charging, battery, info, warning, error, sent, settings, remoteApprovals]
}

/// The test-send button's phase (#67): transient view state owned by
/// `SendFeedbackButton` and moved ONLY by `MenuStateModel.testSendPhase(_:on:)`.
enum TestSendPhase: CaseIterable, Equatable, Sendable {
    case idle, sending, sent
}

/// What moves the test-send button.
enum TestSendEvent: Equatable, Sendable {
    case tapped
    /// The lid lane recorded a send outcome (`lidGuardLastOutcomeAt` moved).
    case outcome(MessageSendOutcome?)
    /// `PanelMotion.sentRevert` elapsed.
    case revertElapsed
}

/// What the test-send button renders in one phase.
struct TestSendButtonPresentation: Equatable, Sendable {
    let title: String
    /// Drawn after the title; nil except on success.
    let symbol: String?
    let enabled: Bool
}

/// Owner ruling (e), 2026-11-20: where a flipped-ON Stay Awake switch stands
/// while pmset has not confirmed it. Moved ONLY by
/// `MenuStateModel.stayAwakeTurnOnPhase(_:on:)`, held by
/// `StayAwakeTurnOnFeedback`.
enum StayAwakeTurnOnPhase: Equatable, Sendable {
    /// Nothing pending.
    case idle
    /// Flipped ON, inside `PanelMotion.turnOnCaptionDelay`: no caption yet,
    /// so a fast confirm never flashes one.
    case waiting
    /// The hold ran out unconfirmed: the row says "Turning on…".
    case showing
}

/// What moves the Stay Awake turn-on phase.
enum StayAwakeTurnOnEvent: Equatable, Sendable {
    /// The user flipped the switch ON. Flipping it OFF is not an event: the
    /// disable path is unchanged.
    case flippedOn
    /// `PanelMotion.turnOnCaptionDelay` elapsed since the flip.
    case holdElapsed
    /// A published observed `pmset -g` state (nil = unreadable).
    case observed(Bool?)
    /// The menu is opening: every panel session starts clean, so a failed
    /// attempt (reported by its own alert) never leaves a stale caption.
    case panelOpened
}

/// The Stay Awake turn-on feedback (owner ruling e): the phase plus its one
/// timer, behind an injected clock (`after`).
///
/// It is its own ObservableObject, deliberately apart from the model. The
/// switch renders the OBSERVED state (ADR §6), and any model publish
/// re-renders it, so a flip published through the model would snap the
/// switch back off before pmset confirms. Only `StayAwakeCaptionSlot`
/// observes this object, so a flip re-renders the caption slot and never the
/// switch.
@MainActor
final class StayAwakeTurnOnFeedback: ObservableObject {
    /// Runs `fire` once, `delay` seconds from now.
    typealias Clock = @MainActor (_ delay: Double, _ fire: @escaping @MainActor @Sendable () -> Void) -> Void

    /// The production clock: a main-actor task sleep. Tests inject a manual
    /// clock instead, so no test ever sleeps.
    static let taskClock: Clock = { delay, fire in
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            fire()
        }
    }

    @Published private(set) var phase = StayAwakeTurnOnPhase.idle
    private let after: Clock
    /// Identifies the live hold, so a hold left over from an earlier flip
    /// can never promote a newer one.
    private var holdID = 0

    init(after: @escaping Clock = StayAwakeTurnOnFeedback.taskClock) {
        self.after = after
    }

    /// The switch flipped ON. Starts the hold from idle only; a repeat flip
    /// while one is pending changes nothing.
    func flippedOn() {
        guard phase == .idle else { return }
        apply(.flippedOn)
        holdID &+= 1
        let id = holdID
        after(PanelMotion.turnOnCaptionDelay) { [weak self] in
            guard let self, self.holdID == id else { return }
            self.apply(.holdElapsed)
        }
    }

    func observed(_ value: Bool?) { apply(.observed(value)) }

    func panelOpened() { apply(.panelOpened) }

    /// Publishes only a real change (the model refreshes often).
    private func apply(_ event: StayAwakeTurnOnEvent) {
        let next = MenuStateModel.stayAwakeTurnOnPhase(phase, on: event)
        if next != phase { phase = next }
    }
}

/// Observable bridge between the controllers and the SwiftUI menu panel
/// (P3b rich-menu decision). Views bind to the @Published mirrors, which are
/// re-read from the controllers on every change hook and menu open — the UI
/// renders OBSERVED state, never cached intent (ADR §6).
///
/// All display logic lives in the pure `nonisolated static` mappings below
/// (unit-tested); the class itself only mirrors values and forwards actions.
@MainActor
final class MenuStateModel: ObservableObject {
    // MARK: Published mirrors

    @Published private(set) var batteryPercent: Int?
    @Published private(set) var isCharging = false
    @Published private(set) var adapterConnected = false
    @Published private(set) var hasBattery = true
    /// Observed `pmset -g` SleepDisabled; nil = unreadable.
    @Published private(set) var stayAwakeObserved: Bool?
    @Published private(set) var featureState: ChargeLimitFeatureState = .off
    @Published private(set) var limit = ChargeLimiter.defaultLimit
    @Published private(set) var limitEnabled = false
    /// SMAppService status snapshot (source of truth — PLAN.md §11); the
    /// live service is queried on menu open, never persisted to defaults.
    @Published private(set) var loginItemStatus: SMAppService.Status = .notRegistered
    /// Whether the private lock entry point resolves on this OS. Fixed for
    /// the process lifetime (resolved once at launch).
    @Published private(set) var lockScreenAvailable = false

    // Locking when the lid closes (#309) mirrors. No controller (debugBattery
    // mode) or no lid ⇒ no Settings row and never a line.
    @Published private(set) var lidCloseLockVisible = false
    @Published private(set) var lidCloseLockOn = false
    /// When the last lid-close lock was not confirmed (in memory only).
    @Published private(set) var lidCloseLockFailureAt: Double?
    /// The lid could not be watched at the last arming refresh.
    @Published private(set) var lidCloseLockSignalFailed = false

    // Track B (READ-ONLY detection) mirrors — sampled on menu open only.
    @Published private(set) var claudeTaskInFlight = false
    @Published private(set) var claudeHoldingAwake = false
    @Published private(set) var claudeHookInstalled = false
    @Published private(set) var claudeHookEverSeen = false
    @Published private(set) var claudeHookLastSeenSeconds: Int?
    @Published private(set) var claudeDetectionPaused = false
    /// S7: the installed hook copy's version stamp (nil = absent / no stamp).
    @Published private(set) var claudeInstalledHookVersion: Int?

    // Track B / B2 (lid-close alert) mirrors. `lidGuardTopic` is a SECRET (the
    // ntfy topic is the feed's only password). It is PRIVATE since the panel
    // redesign: the views cannot even read it — they get only the never-echo
    // derivations (`lidTopicStatus`, `lidAlertTestSendAvailable`). The editor
    // reads the controller directly.
    @Published private(set) var lidGuardEnabled = false
    @Published private var lidGuardTopic = ""
    @Published private(set) var lidGuardServer = LidGuardTuning.defaultNtfyServer
    @Published private(set) var lidGuardArming: LidGuardArmingState = .off
    @Published private(set) var lidGuardLastOutcome: MessageSendOutcome?
    @Published private(set) var lidGuardLastOutcomeAt: Double?

    // Track C (session alerts: finish + waiting buzz) mirrors. The toggle is
    // the lid guard's `claudeFinishAlertEnabled`; the rest comes off the
    // finish-alert controller, which exposes no topic at all.
    @Published private(set) var finishAlertEnabled = false
    @Published private(set) var finishAlertDisplayState: FinishAlertDisplayState = .off
    @Published private(set) var finishAlertLastOutcome: MessageSendOutcome?
    @Published private(set) var finishAlertLastOutcomeAt: Double?
    @Published private(set) var finishAlertLastKind: LidGuardMessageKind?
    /// Alert healing (issue #23): healing is armed AND the session lane is
    /// OFFLINE (holding). False whenever healing is disarmed — no line then.
    @Published private(set) var sessionAlertsOffline = false
    /// Issue #34: the run floor the controller applies (clamped, live). It
    /// feeds the "Session alerts" group of the ntfy settings editor and
    /// Settings › Alerts only — the panel never renders it.
    @Published private(set) var finishAlertMinimumRunSeconds = FinishAlertTuning.minimumRunSeconds
    /// Project names in alerts: the stored switch, in Settings › Alerts only.
    @Published private(set) var projectNamesEnabled = false

    // F3 stage 1 (phone transport) mirrors — the composite sender's toggle,
    // whether this build can use iCloud (probed only while the toggle is on),
    // and the last CloudKit attempt. Outcome categories only, never content.
    @Published private(set) var phoneTransportEnabled = false
    @Published private(set) var phoneTransportAvailable = false
    @Published private(set) var phoneLastOutcome: MessageSendOutcome?
    @Published private(set) var phoneLastOutcomeAt: Double?
    @Published private(set) var phoneLastFallback: MessageSendOutcome?

    // Issue #111 (update check) mirrors — stored state plus this session's
    // last result. No controller (debugBattery mode) ⇒ no Updates group and
    // never an update line.
    @Published private(set) var updateCheckAutoEnabled = true
    @Published private(set) var updateCheckInFlight = false
    @Published private(set) var updateCheckLastResult: UpdateCheckResult?
    @Published private(set) var updateCheckLastAttempt: Double?
    /// The stored latest release, only while it is newer than the running
    /// app (re-validated by the controller at every read).
    @Published private(set) var updateKnownNewer: ReleaseVersion?

    // F4 slice S2 (remote approvals) mirrors — the toggle's OBSERVED phase
    // and the managed-settings reading taken while it is on. No controller
    // (debugBattery mode) ⇒ off, no row, no line.
    @Published private(set) var remoteApprovalsPhase: RemoteApprovalsPhase = .off
    @Published private(set) var remoteApprovalsFinding: ChannelPolicyFinding?
    /// The pairing mirror (#205): whether an iPhone is paired, as the
    /// pairing controller last read its slot (re-read at every menu and
    /// Settings open). No pairing controller, a slot that could not be
    /// read, or (#240) a refused Unpair, is not paired.
    @Published private(set) var remoteApprovalsPaired = false
    /// #303 mirror: the prompt lifetime in force, in seconds, as the
    /// controller last applied it. No controller ⇒ the default.
    @Published private(set) var remoteApprovalsLifetimeSeconds = RemoteApprovalsPolicy.defaultPromptLifetimeSeconds
    /// #316 mirror: whether this build can reach iCloud for approvals, as
    /// the controller's record-path fact read at the last refresh (the
    /// arming check reads the fact itself as each prompt opens). No
    /// controller ⇒ false.
    @Published private(set) var remoteApprovalsRecordPath = false
    /// Stop remote control mirror: whether a remote stop keeps the toggle
    /// off, whether the owner's re-arm is out, and whether the last one did
    /// not confirm the stop gone, as the controller last ran it. No
    /// controller ⇒ false.
    @Published private(set) var remoteApprovalsStopped = false
    @Published private(set) var remoteApprovalsRearming = false
    @Published private(set) var remoteApprovalsRearmFailed = false
    // F4 replies mirrors: where the Replies switch stands, what the host's
    // own off left for the owner to read, why offers do not get through
    // while it is on, and whether the re-arm that is out was asked for by
    // this switch. No controller (debugBattery mode) ⇒ off, no row, no line.
    @Published private(set) var repliesPhase: RepliesPhase = .off
    @Published private(set) var repliesNote: RepliesNote?
    @Published private(set) var repliesTrouble: RepliesTrouble?
    @Published private(set) var repliesRearming = false
    /// F4 slice S-PAIR-C1 mirror — what Settings › Claude shows for the
    /// pairing. No controller (debugBattery mode) ⇒ nil, no rows.
    @Published private(set) var pairingPane: PairingPaneState?

    /// Owner ruling (e): the Stay Awake turn-on feedback. In-memory UI state,
    /// held OUTSIDE the published mirrors on purpose (see
    /// `StayAwakeTurnOnFeedback`).
    let stayAwakeTurnOn: StayAwakeTurnOnFeedback

    // MARK: Wiring

    private let power: PowerInterface
    private let sleep: SleepStateController
    private let limiter: ChargeLimiter
    private let loginItem: LoginItemController?
    private let screenLock: ScreenLockController?
    /// Non-nil only in debugBattery mode — enables the hidden debug section.
    private let simulator: DebugPowerSimulator?
    /// Non-nil outside debugBattery mode — drives the Claude detection section.
    private let detection: ClaudeActivityController?
    /// Non-nil outside debugBattery mode — drives the lid-alert controls (B2).
    private let lidGuard: LidGuardController?
    /// Non-nil outside debugBattery mode — drives the session-alerts row
    /// (Track C). Read only; arming is MenuContentView's job.
    private let finishAlert: FinishAlertController?
    /// Non-nil outside debugBattery mode — the composite sender, for the
    /// phone transport toggle and its line (F3 stage 1).
    private let phoneTransport: CompositeMessageSender?
    /// Non-nil outside debugBattery mode — the update check (issue #111).
    private let updateCheck: UpdateCheckController?
    /// Non-nil outside debugBattery mode — the remote-approvals toggle and
    /// kill switch (F4 slice S2).
    private let remoteApprovals: RemoteApprovalsController?
    /// Non-nil beside the toggle: the Replies switch (F4 replies).
    private let replies: RepliesController?
    /// Non-nil beside the toggle — the pairing ceremony and the paired-key
    /// slot (F4 slice S-PAIR-C1).
    private let pairing: PairingController?
    /// Non-nil outside debugBattery mode — the lid-close lock's switch and
    /// lines (#309). Arming is MenuContentView's job.
    private let lidLock: LidLockController?

    /// Stay-awake needs NSAlert flows and menu dismissal — owned by
    /// MenuContentView, reached through this hook.
    var requestStayAwakeToggle: ((Bool) -> Void)?
    var requestQuit: (() -> Void)?
    /// Lock Screen dismisses the menu and may present a failure alert —
    /// owned by MenuContentView, reached through this hook.
    var requestLockScreen: (() -> Void)?
    /// B2 actions that need AppKit flows (the topic/server modal) or an
    /// off-main command (the test send) — owned by MenuContentView.
    var requestLidGuardToggle: ((Bool) -> Void)?
    var requestLidGuardSettingsPrompt: (() -> Void)?
    var requestLidGuardTestSend: (() -> Void)?
    /// Track C: the session-alerts toggle may kick off the shared priming test
    /// send — owned by MenuContentView, like the lid toggle.
    var requestFinishAlertToggle: ((Bool) -> Void)?
    /// Track C: told after the detection pause flag flips, so the owner can
    /// re-gate the finish alert (MenuContentView).
    var onDetectionPausedChange: (() -> Void)?
    /// Slice W: the footer gear opens the Settings window — a window, so it
    /// goes through MenuContentView's dismissal gateway like ⌘, does.
    var requestOpenSettings: (() -> Void)?
    /// Slice W: Settings › Alerts' run-floor popup. MenuContentView saves it
    /// through the ntfy editor's own save path (one clamp, only when changed).
    var requestSessionAlertsFloorChange: ((Int) -> Void)?
    /// S-PAIR-C1: Unpair… always asks first (an AppKit alert), so it goes
    /// through MenuContentView.
    var requestUnpair: (() -> Void)?

    var debugControlsVisible: Bool { simulator != nil }
    var claudeDetectionVisible: Bool { detection != nil }
    var lidGuardVisible: Bool { lidGuard != nil }
    /// The session-alerts row needs both halves: the lid guard owns the toggle
    /// key + the shared destination/priming, the controller owns the state.
    var finishAlertVisible: Bool { lidGuard != nil && finishAlert != nil }
    /// The phone toggle lives with the alerts' delivery settings, so it needs
    /// the lid guard (Settings › Alerts) as well as the composite.
    var phoneTransportVisible: Bool { lidGuard != nil && phoneTransport != nil }
    /// Settings › General's Updates group (issue #111).
    var updateCheckVisible: Bool { updateCheck != nil }
    /// F4 slice S2: the Remote approvals row and its Settings › Claude group.
    var remoteApprovalsVisible: Bool { remoteApprovals != nil }
    /// F4 replies: the switch exists beside the approvals toggle.
    var repliesVisible: Bool { replies != nil }

    init(
        power: PowerInterface,
        sleep: SleepStateController,
        limiter: ChargeLimiter,
        loginItem: LoginItemController? = nil,
        screenLock: ScreenLockController? = nil,
        simulator: DebugPowerSimulator? = nil,
        detection: ClaudeActivityController? = nil,
        lidGuard: LidGuardController? = nil,
        finishAlert: FinishAlertController? = nil,
        phoneTransport: CompositeMessageSender? = nil,
        updateCheck: UpdateCheckController? = nil,
        remoteApprovals: RemoteApprovalsController? = nil,
        replies: RepliesController? = nil,
        pairing: PairingController? = nil,
        lidLock: LidLockController? = nil,
        stayAwakeTurnOn: StayAwakeTurnOnFeedback = StayAwakeTurnOnFeedback()
    ) {
        self.power = power
        self.sleep = sleep
        self.limiter = limiter
        self.loginItem = loginItem
        self.screenLock = screenLock
        self.simulator = simulator
        self.detection = detection
        self.lidGuard = lidGuard
        self.finishAlert = finishAlert
        self.phoneTransport = phoneTransport
        self.updateCheck = updateCheck
        self.remoteApprovals = remoteApprovals
        self.replies = replies
        self.pairing = pairing
        self.lidLock = lidLock
        self.stayAwakeTurnOn = stayAwakeTurnOn
        refresh()
    }

    /// Re-reads every mirror from the controllers.
    func refresh() {
        batteryPercent = power.batteryPercent
        isCharging = power.isCharging
        adapterConnected = power.adapterConnected
        hasBattery = power.hasBattery
        stayAwakeObserved = sleep.observedSleepDisabled
        // Ruling (e): an observed ON is the turn-on's confirm.
        stayAwakeTurnOn.observed(stayAwakeObserved)
        featureState = limiter.featureState
        limit = limiter.limit
        limitEnabled = limiter.enabled
        // Cached snapshot only — MenuContentView refreshes the live status
        // on menu open (constructing the model must not query the service).
        loginItemStatus = loginItem?.status ?? .notRegistered
        lockScreenAvailable = screenLock?.isAvailable ?? false
        // #309 mirrors — read straight off the controller (main actor).
        lidCloseLockVisible = lidLock?.hasLid ?? false
        lidCloseLockOn = lidLock?.isEnabled ?? false
        lidCloseLockFailureAt = lidLock?.lastFailureAt
        lidCloseLockSignalFailed = lidLock?.signalFailed ?? false
        // Track B mirrors — the controller is re-sampled by MenuContentView
        // on menu open before this refresh runs.
        claudeTaskInFlight = detection?.taskInFlight ?? false
        claudeHoldingAwake = detection?.claudeHoldingAwake ?? false
        claudeHookInstalled = detection?.hookInstalled ?? false
        claudeHookEverSeen = detection?.hookEverSeen ?? false
        claudeHookLastSeenSeconds = detection?.lastSeenSeconds
        claudeDetectionPaused = detection?.detectionPaused ?? false
        claudeInstalledHookVersion = detection?.installedHookVersion
        // B2 mirrors — read straight off the (thread-safe) controller.
        lidGuardEnabled = lidGuard?.isEnabled ?? false
        lidGuardTopic = lidGuard?.storedTopic ?? ""
        lidGuardServer = lidGuard?.storedServer ?? LidGuardTuning.defaultNtfyServer
        lidGuardArming = lidGuard?.armingState ?? .off
        lidGuardLastOutcome = lidGuard?.lastSendOutcome
        lidGuardLastOutcomeAt = lidGuard?.lastSendOutcomeAt
        // Track C mirrors. No controller (debugBattery mode) ⇒ off, nothing
        // sent — the stored toggle alone never makes the row claim "on".
        finishAlertEnabled = finishAlert != nil && (lidGuard?.finishAlertEnabled ?? false)
        finishAlertDisplayState = finishAlert?.displayState ?? .off
        finishAlertLastOutcome = finishAlert?.lastSendOutcome
        finishAlertLastOutcomeAt = finishAlert?.lastSendOutcomeAt
        finishAlertLastKind = finishAlert?.lastSendKind
        sessionAlertsOffline = finishAlert?.connectivityOffline ?? false
        finishAlertMinimumRunSeconds = finishAlert?.minimumRunSeconds ?? FinishAlertTuning.minimumRunSeconds
        projectNamesEnabled = finishAlert != nil && (lidGuard?.projectNamesEnabled ?? false)
        // F3 stage 1 mirrors. Stored state only — reading the snapshot never
        // checks the iCloud account and never sends.
        let phone = phoneTransport?.phoneSnapshot
        phoneTransportEnabled = phone?.enabled ?? false
        phoneTransportAvailable = phone?.available ?? false
        phoneLastOutcome = phone?.lastOutcome
        phoneLastOutcomeAt = phone?.lastOutcomeAt
        phoneLastFallback = phone?.lastFallback
        // Issue #111 mirrors. Stored state only — reading never checks.
        updateCheckAutoEnabled = updateCheck?.autoEnabled ?? true
        updateCheckInFlight = updateCheck?.inFlight ?? false
        updateCheckLastResult = updateCheck?.lastResult
        updateCheckLastAttempt = updateCheck?.lastAttempt
        updateKnownNewer = updateCheck?.knownNewer
        // F4 slice S2 mirrors. Observed state only — reading never listens,
        // never probes.
        remoteApprovalsPhase = remoteApprovals?.phase ?? .off
        remoteApprovalsRecordPath = remoteApprovals?.recordPath ?? false
        remoteApprovalsStopped = remoteApprovals?.stopped ?? false
        remoteApprovalsRearming = remoteApprovals?.rearming ?? false
        remoteApprovalsRearmFailed = remoteApprovals?.rearmFailed ?? false
        repliesPhase = replies?.phase ?? .off
        repliesNote = replies?.note
        repliesTrouble = replies?.trouble
        repliesRearming = remoteApprovals?.rearmingReplies ?? false
        remoteApprovalsFinding = remoteApprovals?.finding
        remoteApprovalsLifetimeSeconds = remoteApprovals?.promptLifetimeSeconds ?? RemoteApprovalsPolicy.defaultPromptLifetimeSeconds
        // S-PAIR-C1 mirror: the controller's last read of the slot (it is
        // re-read as the menu or Settings opens, never here).
        pairingPane = pairing?.paneState
        // #205: the same read, for the Remote approvals row's caption — and
        // (#240) not paired while a refused Unpair stands, so switching the
        // toggle back on then says to pair first.
        remoteApprovalsPaired = switch pairingPane { case .paired?, .rotating?: true; default: false }
    }

    // MARK: Actions (forwarded)

    /// Flipping ON starts the turn-on feedback BEFORE forwarding, so a confirm
    /// published during the forward clears it. Flipping OFF only forwards, as
    /// it always has.
    func setStayAwake(_ desired: Bool) {
        if desired { stayAwakeTurnOn.flippedOn() }
        requestStayAwakeToggle?(desired)
    }
    func lockScreen() { requestLockScreen?() }

    /// Settings › General's "Lock when the lid closes" switch: the
    /// controller writes it and re-arms (no AppKit flow, so no hook).
    func setLidCloseLockEnabled(_ enabled: Bool) {
        lidLock?.setLidCloseLockEnabled(enabled)
        refresh()
    }

    func openSettings() { requestOpenSettings?() }
    func setLimitEnabled(_ enabled: Bool) { limiter.setEnabled(enabled) }
    func setLimit(_ newLimit: Int) { limiter.setLimit(newLimit) }
    func quit() { requestQuit?() }

    func setLaunchAtLogin(_ enabled: Bool) {
        loginItem?.setEnabled(enabled)
        refresh()
    }

    func openLoginItemsSettings() {
        loginItem?.openSystemSettingsLoginItems()
    }

    func setSimulatedPercent(_ percent: Int) {
        simulator?.batteryPercent = min(100, max(0, percent))
    }

    func setSimulatedAdapter(_ connected: Bool) {
        simulator?.adapterConnected = connected
    }

    /// Kill switch (create/remove the DISABLED flag). NapCat writing its OWN
    /// state dir is allowed — this NEVER touches ~/.claude/settings.json.
    func setDetectionPaused(_ paused: Bool) {
        detection?.setPaused(paused)
        onDetectionPausedChange?()
        refresh()
    }

    // MARK: B2 actions (forwarded — the model never sends anything itself)

    func setLidGuardEnabled(_ enabled: Bool) { requestLidGuardToggle?(enabled) }
    func editLidGuardSettings() { requestLidGuardSettingsPrompt?() }
    func sendLidGuardTestMessage() { requestLidGuardTestSend?() }

    // MARK: Track C action (forwarded — same rule as the lid toggle)

    func setFinishAlertEnabled(_ enabled: Bool) { requestFinishAlertToggle?(enabled) }

    /// Slice W: the run floor picked in Settings › Alerts (issue #34's key).
    func setFinishAlertMinimumRunSeconds(_ seconds: Int) { requestSessionAlertsFloorChange?(seconds) }

    /// Project names in alerts, switched in Settings › Alerts. A stored
    /// switch: no AppKit flow, and nothing is sent, armed or disarmed.
    func setProjectNamesEnabled(_ enabled: Bool) {
        lidGuard?.setProjectNamesEnabled(enabled)
        refresh()
    }

    // MARK: F3 stage 1 action — a stored toggle; no AppKit flow, no send

    func setPhoneTransportEnabled(_ enabled: Bool) {
        phoneTransport?.setPhoneTransportEnabled(enabled)
        refresh()
    }

    // MARK: Issue #111 actions — the update check (no AppKit flow: a manual
    // check that finds a newer release opens its page itself)

    /// "Check for Updates…": always checks (one at a time).
    func checkForUpdates() {
        updateCheck?.checkNow()
        refresh()
    }

    func setUpdateCheckAutoEnabled(_ enabled: Bool) {
        updateCheck?.setAutoEnabled(enabled)
        refresh()
    }

    // MARK: F4 slice S2 action — the remote-approvals toggle; off is the kill
    // switch. No AppKit flow: the menu stays open.

    func setRemoteApprovalsEnabled(_ enabled: Bool) {
        remoteApprovals?.setEnabled(enabled)
        refresh()
    }

    /// F4 replies: the Replies switch in Settings › Claude. Off ends every
    /// open reply at once.
    func setRepliesEnabled(_ enabled: Bool) {
        replies?.setReplies(enabled)
        refresh()
    }

    /// #303: the prompt lifetime picked in Settings › Claude. A stored
    /// preference: no AppKit flow, and nothing listens, stops or withdraws.
    func setPromptLifetimeSeconds(_ seconds: Int) {
        remoteApprovals?.setPromptLifetime(seconds)
        refresh()
    }

    // MARK: F4 slice S-PAIR-C1 actions — the pairing sheet opens off the
    // Settings window (MenuContentView presents it as the ceremony begins);
    // Unpair… asks first.

    func beginPairing() { pairing?.begin() }
    func unpair() { requestUnpair?() }

    /// #240: Try Again, after a refused Unpair. The owner already confirmed
    /// the Unpair, so no alert: the controller's retry runs it again.
    func retryUnpair() {
        pairing?.retryUnpair()
        refresh()
    }

    // MARK: Panel presentation — what the panel renders (thin wrappers over
    // the pure mappings; the views compose these and never classify).

    var lockScreenStatus: PanelLine { Self.lockScreenStatus(available: lockScreenAvailable) }

    /// #309: the lid-close lock's line — a failed lock, or a lid that could
    /// not be watched — and nothing otherwise (never a "locked" line).
    func lidCloseLockStatus(now: Double) -> PanelLine? {
        Self.lidCloseLockStatus(failureAt: lidCloseLockFailureAt, signalFailed: lidCloseLockSignalFailed, now: now)
    }

    var chargeLimitCaption: PanelLine? { Self.chargeLimitCaption(for: featureState) }
    var chargeLimitRowVisible: Bool { Self.chargeLimitRowVisible(for: featureState) }
    var launchAtLoginCaption: PanelLine? { Self.launchAtLoginCaption(for: loginItemStatus) }

    /// The footer's status caption (Panel 2.0 slice P): the Claude status.
    /// Without the detection stack (debugBattery mode) there is no Claude
    /// state to report, so there is no caption at all rather than an "idle"
    /// nobody observed.
    var footerLabel: PanelLine? {
        guard claudeDetectionVisible else { return nil }
        return Self.claudeFooterLabel(inFlight: claudeTaskInFlight, paused: claudeDetectionPaused)
    }

    /// Settings › Claude; present only while true.
    var claudeAwakeLine: PanelLine? { Self.claudeHoldingAwakeLine(holdingAwake: claudeHoldingAwake) }

    /// A warning only while the lid alert or session alerts are switched on
    /// (H1); otherwise it stays in Settings › Claude.
    var hookStatus: PanelLine {
        Self.claudeHookStatus(
            installed: claudeHookInstalled,
            everSeen: claudeHookEverSeen,
            lastSeenSeconds: claudeHookLastSeenSeconds,
            lidAlertEnabled: lidGuardEnabled,
            sessionAlertsEnabled: finishAlertEnabled
        )
    }

    /// Settings › Claude (S7); absent when there is
    /// nothing to add to `hookStatus`.
    var hookVersionStatus: PanelLine? {
        Self.claudeHookVersionStatus(installedVersion: claudeInstalledHookVersion,
                                     expectedVersion: ClaudeBusyConstants.hookVersion,
                                     markerDirExists: claudeHookInstalled)
    }

    var lidStatus: PanelLine {
        Self.lidAlertStatus(
            for: lidGuardArming,
            lastOutcome: lidGuardLastOutcome,
            detectionPaused: claudeDetectionPaused
        )
    }

    /// Never the topic itself — only whether one is set / usable.
    var lidTopicStatus: PanelLine { Self.lidAlertTopicStatus(lidGuardTopic) }
    var lidServerStatus: PanelLine { Self.lidAlertServerStatus(lidGuardServer) }

    func lidLastSend(now: Double) -> PanelLine {
        Self.lidAlertLastSend(outcome: lidGuardLastOutcome, at: lidGuardLastOutcomeAt, now: now)
    }

    var lidAlertTestSendAvailable: Bool {
        Self.lidAlertTestSendAvailable(server: lidGuardServer, topic: lidGuardTopic)
    }

    /// The session-alerts SLOT (the caption under the Session alerts row):
    /// the alert-healing offline warning while the lane is offline, else the
    /// session status line — so offline > 429 hold > nominal.
    var finishAlertStatus: PanelLine {
        Self.sessionAlertsSlot(offline: sessionAlertsOffline, status: finishAlertStatusWithoutOffline)
    }

    /// The session status line itself, before the offline precedence. The
    /// gear badge reads this one: the offline warning has no Settings home.
    private var finishAlertStatusWithoutOffline: PanelLine {
        Self.finishAlertStatus(for: finishAlertDisplayState, lastOutcome: finishAlertLastOutcome,
                               lastOutcomeAt: finishAlertLastOutcomeAt,
                               lidLastOutcome: lidGuardLastOutcome, lidLastOutcomeAt: lidGuardLastOutcomeAt)
    }

    func finishAlertLastSend(now: Double) -> PanelLine {
        Self.finishAlertLastSend(outcome: finishAlertLastOutcome, kind: finishAlertLastKind,
                                 at: finishAlertLastOutcomeAt, now: now)
    }

    /// F3 stage 1: the phone transport's line (nil while the toggle
    /// is off — nothing to report — or without the composite).
    func phoneAlertStatus(now: Double) -> PanelLine? {
        guard phoneTransportVisible else { return nil }
        return Self.phoneAlertLine(enabled: phoneTransportEnabled, available: phoneTransportAvailable,
                                   outcome: phoneLastOutcome, at: phoneLastOutcomeAt, now: now,
                                   fallback: phoneLastFallback)
    }

    /// #142: what Settings › Alerts adds under that line while iCloud's
    /// storage is full.
    var phoneAlertHint: String? {
        Self.phoneAlertHint(enabled: phoneTransportEnabled, available: phoneTransportAvailable,
                            outcome: phoneLastOutcome, at: phoneLastOutcomeAt)
    }

    /// Issue #111: the panel's ONE update line, only while a newer release
    /// is known (nil without the update check).
    var updateAvailableLine: PanelLine? { Self.updateAvailableLine(newer: updateKnownNewer) }

    /// F4 slice S2: the switch renders the OBSERVED phase, never the stored
    /// intent.
    var remoteApprovalsEnabled: Bool { remoteApprovalsPhase != .off }

    /// The Remote approvals row's caption (shown in the card while not
    /// nominal; in full in Settings › Claude). #205: on with no
    /// iPhone paired, it says to pair one first. #316: on and paired, it
    /// says whether this build can reach iCloud (the record-path mirror).
    /// The caption mirrors the facts at the last refresh; the arming check
    /// reads them again as each prompt opens. Stop remote control: while a
    /// remote stop keeps the toggle off, the caption says so instead
    /// (`remoteStopLine`); the panel's card has its own words for a stop
    /// (`remoteApprovalsPanelStatus`).
    var remoteApprovalsStatus: PanelLine {
        if let stop = Self.remoteStopLine(stopped: remoteApprovalsStopped, rearming: remoteApprovalsRearming,
                                          rearmFailed: remoteApprovalsRearmFailed) {
            stop
        } else {
            Self.remoteApprovalsStatus(phase: remoteApprovalsPhase, hold: RemoteApprovalsPolicy.hold(
                enabled: remoteApprovalsEnabled, paired: remoteApprovalsPaired, recordPath: remoteApprovalsRecordPath))
        }
    }

    /// The Remote approvals row's caption in the panel: `remoteApprovalsStatus`,
    /// but a stop names both switches it turned off and where the Replies
    /// switch is, since the panel has one of the two. While the Replies
    /// switch alone asked for the re-arm, the row speaks for its own switch
    /// and `repliesRearmPanelLine` for the other.
    var remoteApprovalsPanelStatus: PanelLine {
        let repliesAloneAsked: Bool = repliesRearming && !remoteApprovalsRearming
        guard repliesVisible, !repliesAloneAsked else { return remoteApprovalsStatus }
        return Self.remoteStopPanelLine(stopped: remoteApprovalsStopped, rearming: remoteApprovalsRearming,
                                        rearmFailed: remoteApprovalsRearmFailed) ?? remoteApprovalsStatus
    }

    /// F4 replies: the switch renders where Replies stand, never the stored
    /// intent.
    var repliesEnabled: Bool { repliesPhase != .off }

    /// Where the Replies switch stands (nil without its controller), under
    /// the switch in Settings › Claude: while Replies are on and offers do
    /// not get through, that, in place of the line that it listens.
    var repliesStatus: PanelLine? {
        guard repliesVisible else { return nil }
        return repliesTrouble.map(Self.repliesTroubleLine) ?? Self.repliesStatus(phase: repliesPhase)
    }

    /// The same below the panel's cards while it is not nominal, in words
    /// that say what to do from there.
    var repliesPanelStatus: PanelLine? {
        guard repliesVisible else { return nil }
        return repliesTrouble.map(Self.repliesTroublePanelLine) ?? Self.repliesPanelStatus(phase: repliesPhase)
    }

    /// What the host's own off left for the owner to read, under the switch
    /// until the owner turns Replies on again.
    var repliesNoteLine: PanelLine? { repliesNote.map(Self.repliesNoteLine) }

    /// The same at the panel's top level, in words that say where the switch
    /// is.
    var repliesNotePanelLine: PanelLine? { repliesNote.map(Self.repliesNotePanelLine) }

    /// The remote stop's line as the Replies switch shows it, the approvals
    /// row's own words. The panel shows the stop on that row, and while a
    /// re-arm is out what Replies do in `repliesRearmPanelLine`.
    var repliesStopLine: PanelLine? {
        guard repliesVisible else { return nil }
        return Self.remoteStopLine(stopped: remoteApprovalsStopped, rearming: repliesRearming, rearmFailed: remoteApprovalsRearmFailed)
    }

    /// What Replies do while a re-arm is out, in the panel, whose Remote
    /// approvals row then speaks for its own switch alone: turning back on
    /// too, or, when that switch alone asked, still stopped.
    var repliesRearmPanelLine: PanelLine? {
        guard repliesVisible, remoteApprovalsStopped, repliesRearming || remoteApprovalsRearming else { return nil }
        return Self.repliesRearmPanelLine(asked: repliesRearming)
    }

    /// Settings › Claude's channel-policy line, while the toggle is on (the
    /// probe runs only then).
    var remoteApprovalsPolicyLine: PanelLine? {
        guard remoteApprovalsVisible else { return nil }
        return Self.remoteApprovalsPolicyLine(finding: remoteApprovalsFinding)
    }

    /// Settings › Claude's pairing line as the panel words it (nil without
    /// the pairing controller), at the pane's severity. #240: a refused
    /// Unpair makes it a warning, so it has its twin below the cards
    /// (`ClaudeSurfacedLines`), saying where to try again.
    var pairingLine: PanelLine? { pairingPane.map(Self.pairingPanelLine) }

    /// Badge on the footer's Settings gear (slice W, issue #78): the worst
    /// severity among the SETTINGS-RESIDENT lines — those whose home or fix
    /// is a pane of the Settings window — over the panes this wiring shows.
    /// The problems themselves are already surfaced at top level; the badge
    /// says where their setting lives. Lines whose home is a panel row (the
    /// charge-limit caption) are not counted: the panel row is where they
    /// surface and where they are acted on. The Claude status is NOT counted
    /// (2026-10-21): it is the footer's own caption and carries its own
    /// warning there — and a paused Claude never raises the badge, not even
    /// through its echoes: the lid line counts with the severity it would
    /// have WITHOUT the pause, and the session line's `.paused` (only ever
    /// armed-but-paused) counts as nominal. Every non-pause problem still
    /// counts (a failed send, a missing topic, a missing hook an alert
    /// needs, …).
    var settingsBadge: PanelSeverity {
        Self.worstSeverity(settingsPanes.flatMap(settingsResidentSeverities))
    }

    /// One pane's Settings-resident severities.
    func settingsResidentSeverities(_ pane: SettingsPane) -> [PanelSeverity] {
        switch pane {
        case .general:
            return Self.generalResidentSeverities(
                loginStatus: loginItemStatus, lockAvailable: lockScreenAvailable,
                lidCloseLock: Self.lidCloseLockSeverity(failureAt: lidCloseLockFailureAt,
                                                        signalFailed: lidCloseLockSignalFailed))
        case .alerts:
            return alertsResidentSeverities
        case .claude:
            // The hook liveness / version lines and the awake fact. The
            // Claude status itself is the footer label, which carries its own
            // (paused) warning — never counted.
            guard claudeDetectionVisible else { return [] }
            // F4 slice S2: the channel-policy line (nominal in this slice,
            // so it raises no badge; counted so a later warning would). The
            // Remote approvals status is not counted — its home is the panel
            // row's caption, where it surfaces and is acted on.
            // S-PAIR-C1: the pairing line (nominal in every state but a
            // refused Unpair, #240, whose warning raises the badge). F4
            // replies: a host that could not listen, what the host's own off
            // left and offers that do not get through. No paired iPhone and
            // no iCloud raise no badge, as on the Remote approvals row; the
            // stop is that row's.
            return [hookStatus.severity, claudeAwakeLine?.severity ?? .nominal, hookVersionStatus?.severity ?? .nominal,
                    remoteApprovalsPolicyLine?.severity ?? .nominal, pairingLine?.severity ?? .nominal,
                    repliesVisible ? Self.repliesBadgeSeverity(phase: repliesPhase) : .nominal, repliesNoteLine?.severity ?? .nominal,
                    repliesTrouble.map { Self.repliesTroubleLine($0).severity } ?? .nominal]
        }
    }

    /// Alerts: everything whose fix is the pane's Destination (the ntfy
    /// editor, the test send) — the lid and session status lines, counted
    /// WITHOUT the detection pause (the footer caption carries the pause),
    /// the topic and server lines —
    /// plus the History lines and the phone transport line.
    private var alertsResidentSeverities: [PanelSeverity] {
        guard lidGuardVisible else { return [] }
        let lidWithoutThePause = Self.lidAlertStatus(
            for: lidGuardArming, lastOutcome: lidGuardLastOutcome, detectionPaused: false)
        var severities = [lidWithoutThePause.severity, lidTopicStatus.severity, lidServerStatus.severity,
                          Self.lidAlertLastSendSeverity(lidGuardLastOutcome, at: lidGuardLastOutcomeAt)]
        if finishAlertVisible {
            let sessionWithoutThePause = finishAlertDisplayState == .paused
                ? .nominal : finishAlertStatusWithoutOffline.severity
            severities += [sessionWithoutThePause,
                           Self.finishAlertLastSendSeverity(finishAlertLastOutcome, at: finishAlertLastOutcomeAt)]
        }
        if phoneTransportVisible {
            severities.append(Self.phoneAlertSeverity(enabled: phoneTransportEnabled, available: phoneTransportAvailable,
                                                      outcome: phoneLastOutcome, at: phoneLastOutcomeAt))
        }
        return severities
    }

    /// General: the Launch at Login caption (approval / not found), the
    /// Lock Screen availability line and (#309) the lid-close lock's line.
    nonisolated static func generalResidentSeverities(loginStatus: SMAppService.Status,
                                                      lockAvailable: Bool,
                                                      lidCloseLock: PanelSeverity) -> [PanelSeverity] {
        [launchAtLoginCaption(for: loginStatus)?.severity ?? .nominal, lockScreenStatus(available: lockAvailable).severity,
         lidCloseLock]
    }

    // MARK: - Pure display mappings (unit-tested)

    nonisolated static func percentText(_ percent: Int?) -> String {
        percent.map { "\($0)%" } ?? "—"
    }

    /// 0…1 for the battery gauge; unknown renders empty, never a guess.
    nonisolated static func gaugeFraction(_ percent: Int?) -> Double {
        Double(min(100, max(0, percent ?? 0))) / 100
    }

    nonisolated static func batteryHeadline(hasBattery: Bool, percent: Int?) -> String {
        hasBattery ? "Battery \(percentText(percent))" : "NapCat"
    }

    nonisolated static func chargingStatusLine(
        hasBattery: Bool,
        percent: Int?,
        isCharging: Bool,
        adapterConnected: Bool
    ) -> String {
        guard hasBattery else { return "Desktop Mac — no battery" }
        if isCharging { return "Charging" }
        if adapterConnected {
            return percent == 100 ? "Fully charged" : "On AC power — not charging"
        }
        return "On battery"
    }

    /// Toggle equivalent of the P2 checkmark semantics: definite observed
    /// states render on/off; unreadable renders off WITH a caption — never a
    /// silent false state.
    nonisolated static func stayAwakeToggle(forObserved observed: Bool?) -> (isOn: Bool, caption: String?) {
        switch observed {
        case .some(true): return (true, nil)
        case .some(false): return (false, nil)
        case .none: return (false, "Unknown — the sleep state could not be read")
        }
    }

    /// Lock Screen button from the OBSERVED capability of this OS: the button
    /// is live only when the private lock entry point actually resolved. When
    /// it did not, the button is disabled and the panel says so instead of
    /// failing on click — there is no alternative mechanism to fall back to
    /// (PLAN.md decision log 2026-08-13).
    nonisolated static func lockScreenPresentation(
        available: Bool
    ) -> (enabled: Bool, caption: String?) {
        available
            ? (true, nil)
            : (false, "Lock Screen: unavailable on this version of macOS — use Apple menu › Lock Screen (⌃⌘Q)")
    }

    nonisolated static func limitLabel(limit: Int) -> String {
        limit >= 100 ? "No limit — charge to 100%" : "Pause charging at \(limit)%"
    }

    /// Launch-at-login checkbox from the OBSERVED SMAppService status —
    /// same never-guess rule as the stay-awake toggle. `.requiresApproval`
    /// renders off with guidance plus a System Settings shortcut;
    /// `.notFound` explains itself instead of failing silently.
    nonisolated static func launchAtLoginPresentation(
        for status: SMAppService.Status
    ) -> (isOn: Bool, caption: String?, showSettingsShortcut: Bool) {
        switch status {
        case .enabled:
            return (true, nil, false)
        case .notRegistered:
            return (false, nil, false)
        case .requiresApproval:
            return (false, "Waiting for approval — System Settings › General › Login Items", true)
        case .notFound:
            return (false, "Not found — toggle again to re-register this copy of NapCat", false)
        @unknown default:
            return (false, nil, false)
        }
    }

    /// Issue #58: this macOS exposes no charge-control key. A plain statement
    /// of the limitation — no error wording, no instruction to act. Since
    /// #84 it is not a panel caption: the panel hides the Charge Limit row in
    /// this state and Settings › General carries this as its one plain note.
    nonisolated static let chargeControlUnavailableText = "Unavailable on this version of macOS"

    /// Issue #84: the panel's Charge Limit row shows only where charge
    /// control can act or be set up — hidden without a battery (ADR §12) and
    /// while the firmware gates control (#58). The menu-open probe re-runs
    /// for the gated state, so the row returns, with the saved toggle and
    /// limit, as soon as the keys read back again.
    nonisolated static func chargeLimitRowVisible(for state: ChargeLimitFeatureState) -> Bool {
        state != .hidden && state != .controlUnavailable
    }

    /// Feature-state messaging line under the charge-limit controls — the
    /// Charge Limit row's caption (canon C2: a fragment, its state word
    /// first, never repeating the row title). The `.error` message is the
    /// limiter's own. `.controlUnavailable` has none: its row is hidden (#84).
    nonisolated static func featureMessage(for state: ChargeLimitFeatureState) -> String? {
        switch state {
        case .hidden, .off, .controlUnavailable:
            return nil
        case .notSupported:
            return "Unavailable — needs an Apple Silicon Mac; Stay Awake still works here"
        case .setupRequired:
            return "Setup needed — run “sudo ./scripts/setup.sh” in the NapCat folder, then reopen this menu"
        case .active:
            return "Charging — pauses at the limit"
        case .paused:
            return "Paused at the limit"
        case .error(let message):
            return message
        }
    }

    // MARK: - Track B (Claude detection) presentation (READ-ONLY display)

    /// The Claude status: the footer's caption (2026-10-21 declutter — it
    /// replaced the tier-1 Claude row; since Panel 2.0 slice P a caption
    /// beside the Settings gear rather than a disclosure's text). A short
    /// FIXED vocabulary: these three strings are the only ones ever rendered
    /// there, so the footer can never be pushed out of shape by free-form
    /// text. Paused (the kill switch) wins over everything: it is a
    /// non-nominal state the user must see at a glance, because while paused
    /// no busy marker exists and the lid alert can never fire (the 2026-10-18
    /// root cause). The Pause toggle lives in Settings › Claude (F3), behind
    /// the gear beside it.
    nonisolated static func claudeFooterLabel(inFlight: Bool, paused: Bool) -> PanelLine {
        if paused { return PanelLine(text: "Claude: paused", severity: .warning) }
        return PanelLine(text: inFlight ? "Claude: running" : "Claude: idle", severity: .nominal)
    }

    /// "Claude is holding the Mac awake" left the glance tier on 2026-10-21:
    /// a nominal Settings › Claude line, present ONLY while the sleep-assertion reader
    /// says so. That reader is NOT the busy signal, so this can be true while
    /// the task is idle — the line is independent of the footer label.
    nonisolated static func claudeHoldingAwakeLine(holdingAwake: Bool) -> PanelLine? {
        holdingAwake ? PanelLine(text: "Claude is holding the Mac awake", severity: .nominal) : nil
    }

    /// Explanation under the Pause toggle (Settings › Claude): pausing is legitimate
    /// but has a non-obvious consequence for the lid and session alerts.
    nonisolated static let pauseDetectionCaption =
        "Stops reading Claude busy markers. While paused the lid and session alerts cannot fire."

    /// Settings › Claude's busy-hook pointer (slice W, issue #78): the full
    /// installer command — exactly as the disk image's READ ME gives it — the
    /// words around it, and the disk-image note the Setup Required alert
    /// carries too. A fixed vocabulary: nothing here depends on state.
    nonisolated static let claudeHookInstallIntro =
        "Run this in Terminal from the NapCat repository, then open a new Claude session:"
    nonisolated static let claudeHookInstallCommand = "./scripts/install-claude-busy-hook.sh"
    nonisolated static let claudeHookInstallNote =
        "Installed from the disk image? Clone github.com/MuratAlkan06/NapCat first."

    /// Hook liveness with its severity: "last seen …" is nominal. A long gap
    /// is NOT flagged — it may simply mean Claude has not been used.
    ///
    /// Not installed / never seen are problems (they surface in the panel) ONLY
    /// while an alert that needs the hook is switched on — the lid alert or
    /// session alerts (UI audit H1, owner ruling 2026-11-19). With both off,
    /// nothing depends on the hook, so a fresh install that only wants Stay
    /// Awake must not open on a warning: the SAME text is nominal and tucks
    /// stays in Settings › Claude. Neither toggle has a default, so a
    /// caller cannot silently get the quiet line.
    nonisolated static func claudeHookStatus(
        installed: Bool,
        everSeen: Bool,
        lastSeenSeconds: Int?,
        lidAlertEnabled: Bool,
        sessionAlertsEnabled: Bool
    ) -> PanelLine {
        let healthy = installed && everSeen && lastSeenSeconds != nil
        let anAlertNeedsTheHook = lidAlertEnabled || sessionAlertsEnabled
        return PanelLine(
            text: claudeHookLine(installed: installed, everSeen: everSeen, lastSeenSeconds: lastSeenSeconds),
            severity: healthy || !anAlertNeedsTheHook ? .nominal : .warning
        )
    }

    /// Hook-liveness line from the marker-dir state. Dir absent ⇒ not
    /// installed; present but the hook has never run ⇒ not seen yet; otherwise
    /// the relative time of the last marker activity.
    nonisolated static func claudeHookLine(
        installed: Bool,
        everSeen: Bool,
        lastSeenSeconds: Int?
    ) -> String {
        guard installed else {
            return "Busy hook: not installed — run install-claude-busy-hook.sh from the NapCat repository"
        }
        guard everSeen, let seconds = lastSeenSeconds else {
            return "Busy hook: not seen yet — run install-claude-busy-hook.sh from the NapCat repository"
        }
        return "Busy hook: last seen \(ClaudeActivityPolicy.relativeTime(seconds: seconds))"
    }

    /// S7 — is the INSTALLED hook copy the version this build expects? The
    /// installer copies the script once, so a checkout update leaves the old
    /// copy running until it is re-run. Equal ⇒ nominal; older ⇒ a warning
    /// naming the fix (a new Claude session is needed to load the new copy);
    /// no readable stamp while the marker dir exists ⇒ a warning (an install
    /// that predates the stamp). No stamp AND no marker dir ⇒ nil: the
    /// "not installed" hook line already says it. NEWER than this build (the
    /// checkout moved on but NapCat was not rebuilt) ⇒ info: nothing is
    /// broken, but the two halves no longer match.
    nonisolated static func claudeHookVersionStatus(
        installedVersion: Int?,
        expectedVersion: Int,
        markerDirExists: Bool
    ) -> PanelLine? {
        guard let installedVersion else {
            guard markerDirExists else { return nil }
            return PanelLine(text: "Busy hook: installed copy has no version stamp — re-run the installer",
                             severity: .warning)
        }
        if installedVersion < expectedVersion {
            return PanelLine(text: "Busy hook: installed copy is out of date — re-run "
                                + "scripts/install-claude-busy-hook.sh and open a new Claude session",
                             severity: .warning)
        }
        if installedVersion > expectedVersion {
            return PanelLine(text: "Busy hook: installed copy is newer than this NapCat — rebuild NapCat to match",
                             severity: .info)
        }
        return PanelLine(text: "Busy hook: installed copy is current", severity: .nominal)
    }

    // MARK: - Track B / B2 (lid-close alert) presentation

    /// Primary line: what the feature will do right now, and if it is not
    /// armed, the NEXT step. Modeled on `featureMessage(for:)` — the Lid
    /// alert row's caption, so (canon C2) a fragment with its state word
    /// first and no "Lid alert:" prefix repeating the row title.
    ///
    /// Honesty downgrade: `primedAt` (hence `.armed`) survives in UserDefaults
    /// even after the feed stops working — a deleted topic, a self-hosted
    /// instance that now needs auth, a typo'd server. When the LAST send was
    /// refused or failed outright, the armed line must NOT claim "armed"; it
    /// names the fix instead. The arming logic itself is untouched; only the
    /// DISPLAYED wording changes.
    ///
    /// Second downgrade (F2, 2026-10-18): while Claude detection is PAUSED the
    /// guard is still registered and hears every sleep, but no busy marker can
    /// exist, so the gate always skips — armed+paused can NEVER fire. Plain
    /// "armed" there is what hid the five-week outage. Paused takes precedence
    /// over a failed last send because it is the stronger claim (cannot fire at
    /// all); the failed send still shows on its own line (`lidAlertLastSend`),
    /// which surfaces in the panel as an error. `detectionPaused` has no default on
    /// purpose — a caller that forgets it must not get the dishonest line.
    nonisolated static func lidAlertStatusLine(
        for state: LidGuardArmingState,
        lastOutcome: MessageSendOutcome?,
        detectionPaused: Bool
    ) -> String {
        switch state {
        case .off:
            return "Off"
        case .needsTopic:
            return "Not armed — set an ntfy topic in Settings"
        case .needsTestSend:
            return "Not armed — send the test message in Settings to check your phone gets it"
        case .armed:
            if detectionPaused {
                return "Cannot fire — Claude detection is paused"
            }
            switch lastOutcome {
            case .rejected?, .sendFailed?:
                return "Failed — the last message did not go out; re-run Send test message in Settings"
            default:
                return "Armed — a best-effort push if this Mac sleeps mid-task"
            }
        }
    }

    /// The status line with its severity. Off is a choice (nominal); a switched-
    /// on feature that is not armed yet, or armed but unable to fire, is a
    /// warning; armed with a failed last publish is an error.
    nonisolated static func lidAlertStatus(
        for state: LidGuardArmingState,
        lastOutcome: MessageSendOutcome?,
        detectionPaused: Bool
    ) -> PanelLine {
        let text = lidAlertStatusLine(for: state, lastOutcome: lastOutcome, detectionPaused: detectionPaused)
        let severity: PanelSeverity
        switch state {
        case .off:
            severity = .nominal
        case .needsTopic, .needsTestSend:
            severity = .warning
        case .armed:
            if detectionPaused {
                severity = .warning
            } else if case .rejected? = lastOutcome {
                severity = .error
            } else if case .sendFailed? = lastOutcome {
                severity = .error
            } else {
                severity = .nominal
            }
        }
        return PanelLine(text: text, severity: severity)
    }

    nonisolated static func lidAlertTopicStatus(_ topic: String) -> PanelLine {
        let invalid = LidGuardPolicy.validateTopic(topic) == .invalid
        return PanelLine(text: lidAlertTopicLine(topic), severity: invalid ? .warning : .nominal)
    }

    nonisolated static func lidAlertServerStatus(_ server: String) -> PanelLine {
        let invalid = LidGuardPolicy.validateServer(server) == .invalid
        return PanelLine(text: lidAlertServerLine(server), severity: invalid ? .warning : .nominal)
    }

    /// A refused or failed publish is an error; "unconfirmed" is a warning
    /// (we do not know, and it does not prime); accepted / none are nominal.
    /// Same guard as `lidAlertLastSendCaption`: no timestamp ⇒ the caption says
    /// "none", so the severity must not claim otherwise.
    nonisolated static func lidAlertLastSendSeverity(_ outcome: MessageSendOutcome?, at: Double?) -> PanelSeverity {
        guard at != nil else { return .nominal }
        switch outcome {
        case nil, .accepted?: return .nominal
        case .timedOutUnconfirmed?: return .warning
        case .rejected?, .sendFailed?: return .error
        }
    }

    nonisolated static func lidAlertLastSend(outcome: MessageSendOutcome?, at: Double?, now: Double) -> PanelLine {
        PanelLine(
            text: lidAlertLastSendCaption(outcome: outcome, at: at, now: now),
            severity: lidAlertLastSendSeverity(outcome, at: at)
        )
    }

    /// Topic row. THE TOPIC IS NEVER ECHOED: on ntfy the topic name is the only
    /// password on the feed, so a panel that anyone can screenshot must say
    /// whether one is set, not what it is. The editor is where it is visible.
    nonisolated static func lidAlertTopicLine(_ topic: String) -> String {
        switch LidGuardPolicy.validateTopic(topic) {
        case .valid:
            return "Topic: set (hidden — it is the password to your feed)"
        case .empty:
            return "Topic: none set"
        case .invalid:
            return "Topic: not usable — letters, digits, “_” and “-” only, "
                + "max \(LidGuardTuning.maxTopicLength) characters"
        }
    }

    /// Server row. The server is NOT a secret, so it is shown in full; an
    /// unusable stored value says so instead of silently falling back.
    nonisolated static func lidAlertServerLine(_ server: String) -> String {
        switch LidGuardPolicy.validateServer(server) {
        case .valid(let value):
            return "Server: \(value)"
        case .empty:
            return "Server: \(LidGuardTuning.defaultNtfyServer)"
        case .invalid:
            return "Server: not usable — it must be an https address like \(LidGuardTuning.defaultNtfyServer)"
        }
    }

    /// PERSISTENT last-send row: outcome + when. "Accepted by ntfy" is the
    /// honest ceiling — the server has the message (and holds it 12 h), but the
    /// push to the phone is asynchronous.
    nonisolated static func lidAlertLastSendCaption(
        outcome: MessageSendOutcome?,
        at: Double?,
        now: Double
    ) -> String {
        guard let outcome, let at else { return "Last message: none since NapCat started" }
        let when = ClaudeActivityPolicy.relativeTime(seconds: Int(max(0, now - at)))
        switch outcome {
        case .accepted:
            return "Last message: accepted by ntfy \(when)"
        case .rejected(let status):
            return "Last message: refused by the server \(when) (HTTP \(status)) — check the topic and server"
        case .timedOutUnconfirmed:
            return "Last message: unconfirmed \(when) — it may still have gone out"
        case .sendFailed(let detail):
            return "Last message: failed \(when) — \(detail)"
        }
    }

    /// Inline error for the ntfy settings editor, or nil when both fields can
    /// be saved as entered.
    ///
    /// HONESTY (security review 2026-09-09): the controller deliberately KEEPS
    /// the previous value when a field is `.invalid`. The modal used to discard
    /// that result, so a typo'd topic looked saved while the panel went on
    /// claiming the feature was armed against the OLD one. The editor now
    /// validates before committing and re-presents itself with this message.
    ///
    /// `.empty` is NOT an error: clearing the topic switches the feature off at
    /// the source, and clearing the server reverts to the public instance.
    nonisolated static func lidAlertSettingsError(
        topic: TopicValidation,
        server: ServerValidation
    ) -> String? {
        var problems: [String] = []
        if topic == .invalid {
            // The topic field opens masked (issue #10), so the user cannot see
            // the typo — point at the checkbox that reveals it (UI audit M3).
            problems.append("The topic can only contain letters, digits, “_” and “-”, "
                + "up to \(LidGuardTuning.maxTopicLength) characters. "
                + "Tick \(TopicFieldVisibility.checkboxTitle) to check what you typed.")
        }
        if server == .invalid {
            problems.append("The server must be an https address with no path, "
                + "like \(LidGuardTuning.defaultNtfyServer).")
        }
        guard !problems.isEmpty else { return nil }
        return (["Nothing was saved."] + problems).joined(separator: " ")
    }

    /// Issue #103 (F-3): the soft caption the ntfy editor shows in its
    /// caption band while the topic field holds a USABLE topic that is short
    /// (under `LidGuardTuning.recommendedMinTopicLength`), or the one the
    /// Generate button just produced. A fragment (canon C2), its state word
    /// first; advice only, never a reason Save fails. Nil otherwise — empty,
    /// unusable (Save names that) or long enough. Never echoes the topic.
    nonisolated static func lidAlertTopicHint(_ topic: String, generated: String?) -> String? {
        guard case .valid(let value) = LidGuardPolicy.validateTopic(topic) else { return nil }
        if let generated, value == generated { return lidAlertGeneratedTopicHint }
        return value.unicodeScalars.count < LidGuardTuning.recommendedMinTopicLength ? lidAlertShortTopicHint : nil
    }

    nonisolated static let lidAlertShortTopicHint =
        "Short — a topic under \(LidGuardTuning.recommendedMinTopicLength) characters is easier to guess. "
        + "\(TopicFieldVisibility.generateButtonTitle) makes a long random one."

    nonisolated static let lidAlertGeneratedTopicHint =
        "Generated — tick \(TopicFieldVisibility.checkboxTitle) to copy it into the ntfy app on your phone, then Save."

    /// The editor's caption when both fields were usable but the keychain
    /// refused the topic (issue #103): the controller kept the previous
    /// topic, so the editor comes back instead of closing as if it saved.
    /// Fits the editor's reserved error band (MenuPanelStructureTests).
    nonisolated static let lidAlertTopicNotSavedError =
        "The topic was not saved — the keychain refused it, so NapCat kept the previous one. Save again to retry."

    /// Standing security note: on ntfy there is no account, so the topic name
    /// is the whole access-control story. Settings › Alerts' footnote, under
    /// "ntfy settings…" (kept, not removed — the user has not signed off on
    /// dropping it).
    nonisolated static let lidAlertTopicSecrecyNote =
        "Anyone who knows your topic name can read — and post to — your alerts. "
        + "Pick a long, unguessable name and keep it private."

    /// The test send is offered only when there is something to publish TO.
    nonisolated static func lidAlertTestSendAvailable(server: String, topic: String) -> Bool {
        LidGuardPolicy.destination(server: server, topic: topic) != nil
    }

    /// #67: the test-send button acknowledges the tap at once. A tap moves it
    /// to `.sending`; the lid lane's NEXT recorded outcome ends that — only
    /// `.accepted` earns `.sent`, anything else goes straight back to `.idle`
    /// (the surfaced last-send line stays the one error signal); `.sent`
    /// reverts when its hold elapses. An outcome outside `.sending` (a
    /// priming send from a toggle, say) never moves the button.
    nonisolated static func testSendPhase(_ phase: TestSendPhase, on event: TestSendEvent) -> TestSendPhase {
        switch (phase, event) {
        case (_, .tapped):
            return .sending
        case (.sending, .outcome(let outcome)):
            return outcome == .accepted ? .sent : .idle
        case (.sent, .revertElapsed):
            return .idle
        default:
            return phase
        }
    }

    /// The button in each phase: "Sending…" is always disabled (no second
    /// send while one is out); idle and "Sent" follow the destination's
    /// availability.
    nonisolated static func testSendButton(phase: TestSendPhase, available: Bool) -> TestSendButtonPresentation {
        switch phase {
        case .idle:
            return TestSendButtonPresentation(title: "Send test message", symbol: nil, enabled: available)
        case .sending:
            return TestSendButtonPresentation(title: "Sending…", symbol: nil, enabled: false)
        case .sent:
            return TestSendButtonPresentation(title: "Sent", symbol: PanelSymbol.sent, enabled: available)
        }
    }

    // MARK: - Track C (session alerts: finish + waiting pushes) presentation

    /// Primary line under the "Session alerts" toggle (canon C2: a fragment,
    /// state word first, no "Session alerts:" prefix) — the lid grammar
    /// (off / set a topic / send the test message / armed / failed-send
    /// downgrade) plus the two states only the finish alert has. `.armed` here
    /// already means the marker-dir watcher is RUNNING (the controller reports
    /// `.hookNotInstalled` otherwise), and `.paused` is the F2 downgrade: on,
    /// but no busy marker can exist, so nothing can fire. A refused or failed
    /// LAST session send must not read "armed" either — it names the fix
    /// (re-run the test send; for a 429 it says alerts are being held, B-1),
    /// and a STRICTLY LATER accepted lid-lane send (that test send, or a lid
    /// alert) clears the downgrade: see
    /// `finishAlertSendDowngraded`. The "Last session alert" History line is
    /// unaffected — it stays the truthful history.
    nonisolated static func finishAlertStatusLine(
        for state: FinishAlertDisplayState,
        lastOutcome: MessageSendOutcome?,
        lastOutcomeAt: Double?,
        lidLastOutcome: MessageSendOutcome?,
        lidLastOutcomeAt: Double?
    ) -> String {
        switch state {
        case .off:
            return "Off"
        case .needsTopic:
            return "Not armed — set an ntfy topic in Settings"
        case .needsTestSend:
            return "Not armed — send the test message in Settings to check your phone gets it"
        case .paused:
            return "Cannot fire — Claude detection is paused"
        case .hookNotInstalled:
            return "Not armed — install the Claude busy hook first (see below)"
        case .armed:
            if finishAlertSendDowngraded(lastOutcome: lastOutcome, lastOutcomeAt: lastOutcomeAt,
                                         lidLastOutcome: lidLastOutcome, lidLastOutcomeAt: lidLastOutcomeAt) {
                if finishAlertRateLimited(lastOutcome) {
                    return "Held — ntfy is rate-limiting this Mac; alerts are folded for a while"
                }
                return "Failed — the last message did not go out; re-run Send test message in Settings"
            }
            return "Armed — a push when a Claude session finishes or waits for you"
        }
    }

    /// Alert healing (issue #23): the ONE fixed top-level warning while
    /// healing is armed and the session lane is OFFLINE. Neutral and true in
    /// both arming modes (session alerts held; lid alerts still attempted,
    /// so they may not get through).
    nonisolated static let sessionAlertsOfflineLine = PanelLine(
        text: "Offline — session alerts are held until the connection returns; lid alerts may be missed",
        severity: .warning)

    /// The session-alerts slot's precedence: offline > the status line (whose
    /// own armed branch puts the 429-hold caption above nominal).
    nonisolated static func sessionAlertsSlot(offline: Bool, status: PanelLine) -> PanelLine {
        offline ? sessionAlertsOfflineLine : status
    }

    /// B-1: the last session send was refused with HTTP 429. The controller
    /// then holds the session lane (events fold, one message when the hold
    /// ends), so the caption says so — a WARNING, not the generic error:
    /// "re-run Send test message" is the wrong advice for a rate limit (it
    /// would only burn more quota). Same recovery rule as the generic
    /// downgrade (`finishAlertSendDowngraded`).
    nonisolated static func finishAlertRateLimited(_ outcome: MessageSendOutcome?) -> Bool {
        outcome == .rejected(429)
    }

    /// The status line with its severity. Off is a choice (nominal); switched
    /// on but unable to fire (no topic, untested, paused, nothing to watch) is
    /// a warning; armed with a refused / failed last send (not yet recovered
    /// by a later accepted lid-lane send) is an error — except a 429, which is
    /// a warning: alerts are held and folded, not lost (B-1).
    nonisolated static func finishAlertStatus(
        for state: FinishAlertDisplayState,
        lastOutcome: MessageSendOutcome?,
        lastOutcomeAt: Double?,
        lidLastOutcome: MessageSendOutcome?,
        lidLastOutcomeAt: Double?
    ) -> PanelLine {
        let text = finishAlertStatusLine(for: state, lastOutcome: lastOutcome, lastOutcomeAt: lastOutcomeAt,
                                         lidLastOutcome: lidLastOutcome, lidLastOutcomeAt: lidLastOutcomeAt)
        let severity: PanelSeverity
        switch state {
        case .off:
            severity = .nominal
        case .needsTopic, .needsTestSend, .paused, .hookNotInstalled:
            severity = .warning
        case .armed:
            let downgraded = finishAlertSendDowngraded(
                lastOutcome: lastOutcome, lastOutcomeAt: lastOutcomeAt,
                lidLastOutcome: lidLastOutcome, lidLastOutcomeAt: lidLastOutcomeAt)
            if !downgraded {
                severity = .nominal
            } else {
                severity = finishAlertRateLimited(lastOutcome) ? .warning : .error
            }
        }
        return PanelLine(text: text, severity: severity)
    }

    /// The armed-line downgrade: the last SESSION send was refused or failed
    /// and has not been RECOVERED since. The caption tells the user to re-run
    /// the test send, so doing that — or any lid-lane send ntfy ACCEPTED (both
    /// lanes publish to the one shared destination) — STRICTLY LATER than the
    /// failed session send proves the path works again. Equal timestamps, an unconfirmed / refused / failed
    /// lid send, or a missing timestamp on either side never count.
    nonisolated static func finishAlertSendDowngraded(
        lastOutcome: MessageSendOutcome?,
        lastOutcomeAt: Double?,
        lidLastOutcome: MessageSendOutcome?,
        lidLastOutcomeAt: Double?
    ) -> Bool {
        switch lastOutcome {
        case .rejected?, .sendFailed?: break
        case nil, .accepted?, .timedOutUnconfirmed?: return false
        }
        guard lidLastOutcome == .accepted, let lidLastOutcomeAt, let lastOutcomeAt else { return true }
        return !(lidLastOutcomeAt > lastOutcomeAt)
    }

    /// Same mapping as `lidAlertLastSendSeverity`: refused / failed ⇒ error,
    /// unconfirmed ⇒ warning, accepted / none ⇒ nominal, and no timestamp ⇒
    /// nominal (the caption then says "none").
    nonisolated static func finishAlertLastSendSeverity(_ outcome: MessageSendOutcome?, at: Double?) -> PanelSeverity {
        guard at != nil else { return .nominal }
        switch outcome {
        case nil, .accepted?: return .nominal
        case .timedOutUnconfirmed?: return .warning
        case .rejected?, .sendFailed?: return .error
        }
    }

    nonisolated static func finishAlertLastSend(
        outcome: MessageSendOutcome?,
        kind: LidGuardMessageKind?,
        at: Double?,
        now: Double
    ) -> PanelLine {
        PanelLine(
            text: finishAlertLastSendCaption(outcome: outcome, kind: kind, at: at, now: now),
            severity: finishAlertLastSendSeverity(outcome, at: at)
        )
    }

    /// The last SESSION alert (finish or waiting buzz), in the shape of
    /// `lidAlertLastSendCaption`: outcome + when, plus which kind it was in a
    /// closed word. In-memory like the lid's — nothing until a send this run.
    nonisolated static func finishAlertLastSendCaption(
        outcome: MessageSendOutcome?,
        kind: LidGuardMessageKind?,
        at: Double?,
        now: Double
    ) -> String {
        guard let outcome, let at else { return "Last session alert: none since NapCat started" }
        let when = ClaudeActivityPolicy.relativeTime(seconds: Int(max(0, now - at))) + finishAlertKindLabel(kind)
        switch outcome {
        case .accepted:
            return "Last session alert: accepted by ntfy \(when)"
        case .rejected(let status):
            return "Last session alert: refused by the server \(when) (HTTP \(status)) — check the topic and server"
        case .timedOutUnconfirmed:
            return "Last session alert: unconfirmed \(when) — it may still have gone out"
        case .sendFailed(let detail):
            return "Last session alert: failed \(when) — \(detail)"
        }
    }

    /// Closed vocabulary: which session-alert kind went out. The lid kinds
    /// never reach this controller; they get no label.
    nonisolated static func finishAlertKindLabel(_ kind: LidGuardMessageKind?) -> String {
        switch kind {
        case .sessionFinished?: return " (finished)"
        case .needsAttention?: return " (waiting)"
        case .connectionRestored?: return " (connection restored)"
        case .lidAlert?, .test?, nil: return ""
        }
    }

    // MARK: - F3 stage 1 (phone transport) presentation

    /// The Settings › Alerts checkbox's title.
    nonisolated static let phoneTransportToggleTitle = "Phone alerts (beta)"

    /// Its tooltip / VoiceOver hint: what switching it on changes.
    nonisolated static let phoneTransportToggleHint =
        "Sends alerts to the NapCat iPhone app through your iCloud first; ntfy stays the fallback."

    /// The ONE phone-transport line, from a CLOSED vocabulary: the toggle,
    /// this build's entitlement, and the last CloudKit attempt's outcome
    /// category + age — never a record, a body or an address. The failure
    /// detail is one of `CloudKitMessageSender`'s fixed sentences.
    /// - off → nil (no line at all);
    /// - on in a build without the iCloud entitlement → info: it is on but
    ///   cannot work, so it surfaces in the panel;
    /// - none yet / accepted → nominal ("accepted by iCloud" is the honest
    ///   ceiling, like "accepted by ntfy": the push to the phone is async);
    /// - unconfirmed → warning (it may have landed; ntfy was NOT used — the
    ///   double-buzz rule);
    /// - failed → warning (iCloud refused the alert or did not confirm it;
    ///   ntfy was used instead);
    /// - refused because the account's iCloud storage is full (#142) → the
    ///   same warning in its own words, with what `fallback`, ntfy's answer
    ///   for that alert, was.
    nonisolated static func phoneAlertLine(
        enabled: Bool,
        available: Bool,
        outcome: MessageSendOutcome?,
        at: Double?,
        now: Double,
        fallback: MessageSendOutcome? = nil
    ) -> PanelLine? {
        guard enabled else { return nil }
        let severity = phoneAlertSeverity(enabled: enabled, available: available, outcome: outcome, at: at)
        guard available else {
            return PanelLine(text: "Phone alerts: unavailable in this build — it is not signed for iCloud, "
                                + "so alerts go to ntfy", severity: severity)
        }
        guard let outcome, let at else {
            return PanelLine(text: "Phone alert: none since NapCat started", severity: severity)
        }
        let when = ClaudeActivityPolicy.relativeTime(seconds: Int(max(0, now - at)))
        switch outcome {
        case .accepted:
            return PanelLine(text: "Phone alert: accepted by iCloud \(when)", severity: severity)
        case .timedOutUnconfirmed:
            return PanelLine(text: "Phone alert: unconfirmed \(when) — it may still reach your phone",
                             severity: severity)
        case .sendFailed where CloudKitMessageSender.isStorageFull(outcome):
            return PanelLine(text: phoneStorageFullText(when: when, fallback: fallback), severity: severity)
        case .sendFailed(let detail):
            return PanelLine(text: "Phone alert: failed \(when) — \(detail); ntfy was used instead",
                             severity: severity)
        case .rejected:
            return PanelLine(text: "Phone alert: refused by iCloud \(when)", severity: severity)
        }
    }

    /// #142: a phone alert iCloud refused for a full account: the subject, as
    /// in the lane's other lines, then the state word. It tells that ONE
    /// alert's story, and only as far as ntfy answered for it: every later
    /// alert tries iCloud again, so nothing here is "paused", and what ntfy
    /// does with the next one is not known yet.
    nonisolated static func phoneStorageFullText(when: String, fallback: MessageSendOutcome?) -> String {
        let ending: String
        switch fallback {
        case nil: ending = "trying ntfy instead"
        case .accepted?: ending = "the alert went out over ntfy"
        case .timedOutUnconfirmed?: ending = "ntfy did not confirm the alert"
        case .rejected?, .sendFailed?: ending = "ntfy did not take the alert either"
        }
        return "Phone alert: refused \(when) — iCloud storage is full; \(ending)"
    }

    /// #142: the way out, in Settings only, exactly while the line above is
    /// the storage one.
    nonisolated static let phoneStorageHint =
        "To get phone alerts through iCloud again, free up space in iCloud or upgrade your iCloud plan."

    nonisolated static func phoneAlertHint(
        enabled: Bool,
        available: Bool,
        outcome: MessageSendOutcome?,
        at: Double?
    ) -> String? {
        guard enabled, available, at != nil, let outcome, CloudKitMessageSender.isStorageFull(outcome) else { return nil }
        return phoneStorageHint
    }

    /// The line's severity alone (it does not depend on the clock), for the
    /// gear badge.
    nonisolated static func phoneAlertSeverity(
        enabled: Bool,
        available: Bool,
        outcome: MessageSendOutcome?,
        at: Double?
    ) -> PanelSeverity {
        guard enabled else { return .nominal }
        guard available else { return .info }
        guard at != nil else { return .nominal }
        switch outcome {
        case nil, .accepted?: return .nominal
        case .timedOutUnconfirmed?, .sendFailed?, .rejected?: return .warning
        }
    }

    // MARK: - Issue #111 (update check) presentation

    /// Settings › General › Updates: the passive caption beside "Check for
    /// Updates…" — C2 fragments, state word first. Precedence: checking, a
    /// failed check this session, a known newer release, up to date this
    /// session, then the last attempt (from an earlier session — its outcome
    /// is not kept), then never.
    ///
    /// A plain String, never a `PanelLine`: an available update — let alone a
    /// failed check — is not a problem, so under the iron rule the whole
    /// update state is NOMINAL. The caption carries no severity, never raises
    /// the gear badge and needs no panel twin; a failed check produces no
    /// panel output at all.
    nonisolated static func updateCheckCaption(checking: Bool, lastResult: UpdateCheckResult?, newer: ReleaseVersion?,
                                               lastAttempt: Double?, now: Double) -> String {
        if checking { return "Checking…" }
        if lastResult == .failed { return "Couldn’t check — try again later" }
        if let newer { return "Update available — \(newer.tag); Check for Updates… opens its release page" }
        let when = lastAttempt.map { ClaudeActivityPolicy.relativeTime(seconds: Int(max(0, now - $0))) }
        if lastResult == .upToDate { return when.map { "Up to date — checked \($0)" } ?? "Up to date" }
        return when.map { "Checked \($0)" } ?? "Not checked yet"
    }

    /// "Update available — vX.Y.Z", only while a newer release is known.
    ///
    /// INFO, NEVER MORE. Under the iron rule the update state is NOMINAL: an
    /// available update is not a problem, so this line is not a Settings
    /// line's twin and never goes through `placement(ofSettingsLine:)`; it is
    /// never a warning, never counted by the gear badge, never shown by the
    /// status item's icon; and a failed or stale check has no panel output
    /// at all (UpdateCheckStructureTests / MenuPanelStructureTests).
    nonisolated static func updateAvailableLine(newer: ReleaseVersion?) -> PanelLine? {
        guard let newer else { return nil }
        return PanelLine(text: "Update available — \(newer.tag)", severity: .info)
    }

    /// The disclosure under "Check for updates automatically": what it
    /// contacts, how often, and everything the request exposes.
    nonisolated static let updateCheckDisclosure = "Contacts \(GitHubReleaseChecker.apiHost) about once a day, "
        + "when you open the menu or Settings. The request exposes your IP address, the app name and version "
        + "in the User-Agent, and standard macOS HTTPS headers; nothing else is sent. Nothing is downloaded "
        + "or installed."

    // MARK: - F4 slice S2 (remote approvals) presentation

    /// The panel row's title — and the Settings group's.
    nonisolated static let remoteApprovalsToggleTitle = "Remote approvals"

    /// The Settings switch's label: under the group title it says what the
    /// switch turns on — a preview that sends the listed prompts to the
    /// paired iPhone — so the off state promises nothing more.
    nonisolated static let remoteApprovalsSettingsToggleTitle = "Preview: listed prompts to iPhone"

    /// The panel switch's VoiceOver name: the row title and the same
    /// qualifier (the panel shows no caption while off).
    nonisolated static let remoteApprovalsAccessibilityLabel = "Remote approvals, preview"

    /// Under the Settings switch: what it does — with an iPhone paired, in a
    /// build that can reach iCloud (#316, as the caption says), the listed
    /// prompts go to the paired iPhone through iCloud, to be allowed or
    /// denied there with Face ID or Touch ID, every other prompt stays on
    /// this Mac — the one change it makes you can see on the Mac, what the
    /// gate keeps, from its fixed lists, and every Read whatever its path —
    /// that the gate judges the prompt, not what a command then does, that
    /// an answer reaches the prompt's dialog only when the paired iPhone's
    /// key signed it, and that off is the kill switch.
    nonisolated static let remoteApprovalsHint =
        "NapCat listens for permission prompts from Claude Code sessions set up for it. With an iPhone paired, in a "
        + "build that can reach iCloud, a prompt for one of a short list of build, test and status commands is sent "
        + "to that iPhone through your iCloud, where you can allow or deny it with Face ID or Touch ID; every other "
        + "prompt stays on this Mac. A waiting push can count some of them by kind (“— 1 Bash permission prompt”). "
        + "Prompts NapCat's gate recognizes as privileged, settings or secret — a fixed list of commands and "
        + "locations — are never counted and never sent. Read prompts are never counted or sent either, whatever "
        + "file they name. The gate reads the prompt, not what a command goes on to do. NapCat passes an answer to "
        + "the prompt's dialog only when the paired iPhone's key signed it. The terminal dialog always stays "
        + "answerable. Off withdraws every prompt at once."

    /// The Remote approvals row's caption (canon C2: a fragment, state word
    /// first, no row-title prefix). Off is a choice (nominal). On (#316),
    /// with an iPhone paired and a build that can reach iCloud (`hold` nil),
    /// it says the listed prompts go to the iPhone; on and paired in a build
    /// that cannot (`hold` `.noRecordPath`), or with any hold it does not
    /// name, it says everything stays local — calm info, so it shows under
    /// the row while on. A socket that could not be opened is a warning:
    /// switched on, but not even listening — said in user words, with the
    /// next step (every menu or Settings open tries again).
    /// #205: listening with no iPhone paired (`hold`), the row says to
    /// pair one first, and where — calm info like local only, since nothing
    /// is wrong; a socket that could not be opened still shows first.
    nonisolated static func remoteApprovalsStatus(phase: RemoteApprovalsPhase, hold: RemoteApprovalsHold?) -> PanelLine {
        switch phase {
        case .off:
            return PanelLine(text: "Off", severity: .nominal)
        case .listening where hold == .notPaired:
            return PanelLine(text: "Not paired — pair your iPhone in Settings › Claude", severity: .info)
        case .listening where hold == nil:
            return PanelLine(text: "Armed — prompts for listed commands go to your iPhone", severity: .info)
        case .listening:
            return PanelLine(text: "Local only — this build cannot reach iCloud", severity: .info)
        case .unavailable:
            return PanelLine(text: "Not listening — could not start; reopen the menu to retry", severity: .warning)
        }
    }

    /// Stop remote control: the Remote approvals row's caption while a
    /// remote stop keeps the toggle off — a warning, so it shows with its
    /// icon in the panel's card and under the Settings switch: stopped; the
    /// owner's re-arm out (calm info); the last re-arm not confirmed. nil
    /// otherwise. (Stand-in words, on the design-pass list.)
    nonisolated static func remoteStopLine(stopped: Bool, rearming: Bool, rearmFailed: Bool) -> PanelLine? {
        guard stopped else { return nil }
        if rearming { return PanelLine(text: "Turning back on — checking that the stop is cleared", severity: .info) }
        if rearmFailed {
            return PanelLine(text: "Still stopped — could not confirm the stop is cleared; turn on to try again", severity: .warning)
        }
        return PanelLine(text: "Stopped from your iPhone — turn on here to resume", severity: .warning)
    }

    /// The same stop in the panel's words, at the same severity: it turned
    /// both switches off, and the Replies switch is in Settings › Claude. The
    /// row's own re-arm keeps its line.
    nonisolated static func remoteStopPanelLine(stopped: Bool, rearming: Bool, rearmFailed: Bool) -> PanelLine? {
        let line: PanelLine? = remoteStopLine(stopped: stopped, rearming: rearming, rearmFailed: rearmFailed)
        guard let line, !rearming else { return line }
        return PanelLine(text: rearmFailed ? remoteStopFailedPanelText : remoteStopPanelText, severity: line.severity)
    }

    nonisolated static let remoteStopPanelText =
        "Stopped from your iPhone — Remote approvals and Replies are off; turn each one back on. Replies: Settings › Claude."
    nonisolated static let remoteStopFailedPanelText =
        "Still stopped — could not confirm the stop is cleared. Remote approvals and Replies are off; turn one on to try again. Replies: Settings › Claude."

    // MARK: - F4 replies presentation (stand-in words, on the design list)

    /// The Settings group's title.
    nonisolated static let repliesGroupTitle = "Replies"

    /// The Settings switch's label.
    nonisolated static let repliesToggleTitle = "Preview: replies from your iPhone"

    /// Under the Settings switch: what on does on this Mac and what it sends
    /// through iCloud, that off is at once, and that no other place turns
    /// Replies on.
    nonisolated static let repliesHint =
        "While on, NapCat listens on this Mac for Claude Code sessions "
        + "that take replies from your paired iPhone, and sends the end of Claude's last message to it through your iCloud. "
        + "Off ends every open reply at once. Only this switch, on this Mac, turns Replies on."

    /// Where the switch stands: one line for each phase and each closed
    /// reason, in the words under the switch.
    nonisolated static func repliesStatus(phase: RepliesPhase) -> PanelLine {
        switch phase {
        case .off:
            PanelLine(text: "Off", severity: .nominal)
        case .on:
            PanelLine(text: "On — listening for Claude Code sessions on this Mac", severity: .nominal)
        case .unavailable(.checking):
            PanelLine(text: "Checking the paired iPhone", severity: .nominal)
        case .unavailable(.noICloud):
            PanelLine(text: "Replies not listening — this build cannot reach iCloud", severity: .info)
        case .unavailable(.notPaired):
            PanelLine(text: "Replies not listening — pair your iPhone first", severity: .info)
        case .unavailable(.notListening):
            PanelLine(text: "Replies not listening — could not start; reopen Settings to retry", severity: .warning)
        }
    }

    /// Its twin in the panel, at the same severity: the two reasons with a
    /// next step say it as seen from there.
    nonisolated static func repliesPanelStatus(phase: RepliesPhase) -> PanelLine {
        let line: PanelLine = repliesStatus(phase: phase)
        return switch phase {
        case .unavailable(.notPaired):
            PanelLine(text: "Replies not listening — pair your iPhone in Settings › Claude", severity: line.severity)
        case .unavailable(.notListening):
            PanelLine(text: "Replies not listening — could not start; reopen the menu to retry", severity: line.severity)
        case .off, .on, .unavailable(.checking), .unavailable(.noICloud): line
        }
    }

    /// The gear's badge for where the switch stands. No iCloud and no paired
    /// iPhone are calm facts, shown in words and with no badge, as the
    /// Remote approvals row's are; a socket that could not be opened counts.
    nonisolated static func repliesBadgeSeverity(phase: RepliesPhase) -> PanelSeverity {
        switch phase {
        case .unavailable(.noICloud), .unavailable(.notPaired): .nominal
        case .off, .on, .unavailable(.checking), .unavailable(.notListening): repliesStatus(phase: phase).severity
        }
    }

    /// The panel's line for Replies while a re-arm is out: calm when their
    /// own switch asked, alone or with the other; a warning when it did not,
    /// since they stay stopped, with where to turn them on.
    nonisolated static func repliesRearmPanelLine(asked: Bool) -> PanelLine {
        asked ? PanelLine(text: "Replies turning back on — checking that the stop is cleared", severity: .info)
            : PanelLine(text: "Replies still stopped from your iPhone — turn on in Settings › Claude to resume", severity: .warning)
    }

    /// THE line for what the host's own off left (pinned whole): one fixed
    /// text each. A warning, so it shows with its icon under the switch.
    nonisolated static func repliesNoteLine(_ note: RepliesNote) -> PanelLine {
        switch note {
        case .unconfirmed: PanelLine(text: repliesUnconfirmedText, severity: .warning)
        case .noWord: PanelLine(text: repliesNoWordText, severity: .warning)
        case .command: PanelLine(text: repliesCommandText, severity: .warning)
        }
    }

    /// Its twin at the panel's top level (pinned whole), which has no Replies
    /// switch: the same report, and where the switch is.
    nonisolated static func repliesNotePanelLine(_ note: RepliesNote) -> PanelLine {
        switch note {
        case .unconfirmed: PanelLine(text: repliesUnconfirmedPanelText, severity: .warning)
        case .noWord: PanelLine(text: repliesNoWordPanelText, severity: .warning)
        case .command: PanelLine(text: repliesCommandPanelText, severity: .warning)
        }
    }

    nonisolated static let repliesUnconfirmedText =
        "Replies are off — a session reported a reply it could not confirm. Its words may still be in that conversation: type nothing there, and clear or close it. Turn Replies on here to resume."
    nonisolated static let repliesNoWordText =
        "Replies are off — no word from a session after a reply. Its words may still be in that conversation: type nothing there, and clear or close it. Turn Replies on here to resume."
    nonisolated static let repliesCommandText =
        "Replies are off — a session reported a reply as a command. Check that session, then turn Replies on here to resume."
    nonisolated static let repliesUnconfirmedPanelText =
        "Replies are off — a session reported a reply it could not confirm. Its words may still be in that conversation: type nothing there, and clear or close it. Turn Replies on in Settings › Claude to resume."
    nonisolated static let repliesNoWordPanelText =
        "Replies are off — no word from a session after a reply. Its words may still be in that conversation: type nothing there, and clear or close it. Turn Replies on in Settings › Claude to resume."
    nonisolated static let repliesCommandPanelText =
        "Replies are off — a session reported a reply as a command. Check that session, then turn Replies on in Settings › Claude to resume."

    /// THE line for offers that do not get through while Replies are on
    /// (pinned whole): one fixed text each, with what to do. A warning, so it
    /// shows with its icon.
    nonisolated static func repliesTroubleLine(_ trouble: RepliesTrouble) -> PanelLine {
        switch trouble {
        case .iCloud: PanelLine(text: repliesICloudText, severity: .warning)
        case .sessions: PanelLine(text: repliesSessionsText, severity: .warning)
        case .key: PanelLine(text: repliesKeyText, severity: .warning)
        }
    }

    /// Its twin at the panel's top level (pinned whole): the same reason, and
    /// where the switch is when the step is there.
    nonisolated static func repliesTroublePanelLine(_ trouble: RepliesTrouble) -> PanelLine {
        switch trouble {
        case .iCloud: PanelLine(text: repliesICloudText, severity: .warning)
        case .sessions: PanelLine(text: repliesSessionsPanelText, severity: .warning)
        case .key: PanelLine(text: repliesKeyPanelText, severity: .warning)
        }
    }

    nonisolated static let repliesICloudText =
        "Replies not getting through iCloud — check this Mac's internet, iCloud sign-in and iCloud storage"
    nonisolated static let repliesSessionsText =
        "Replies cannot reach Claude Code sessions — turn Replies off and on here"
    nonisolated static let repliesSessionsPanelText =
        "Replies cannot reach Claude Code sessions — turn Replies off and on in Settings › Claude"
    nonisolated static let repliesKeyText =
        "Replies not getting through — this Mac's key did not sign; pair your iPhone again"
    nonisolated static let repliesKeyPanelText =
        "Replies not getting through — this Mac's key did not sign; pair your iPhone again in Settings › Claude"

    /// What the file tier of Claude Code's managed settings says about the
    /// per-session development flag (in user words, "the preview option") —
    /// a Settings › Claude line with its subject label. nil while no reading
    /// exists (the toggle is off).
    ///
    /// Every reading is NOMINAL in this slice, so it lives in Settings alone:
    /// no reading changes what NapCat does (the arming check reads none of
    /// it), none is NapCat's to fix, and the probe cannot see
    /// the plan that decides whether one matters. The panel keeps its twin
    /// (`ClaudeSurfacedLines`), so a reading a later slice makes actionable —
    /// raised to a warning — surfaces at top level by construction.
    nonisolated static func remoteApprovalsPolicyLine(finding: ChannelPolicyFinding?) -> PanelLine? {
        guard let finding else { return nil }
        let optionNeeded = "each session must start with the preview option"
        let text: String
        switch finding {
        case .noFilePolicy:
            text = "Claude Code policy: no file on this Mac — \(optionNeeded)"
        case .defaultAllowlist:
            text = "Claude Code policy: Anthropic's channel list applies — \(optionNeeded)"
        case .allowlistOmitsNapCat:
            text = "Claude Code policy: the organization's channel list leaves out NapCat — \(optionNeeded)"
        case .allowlistNamesNapCat:
            text = "Claude Code policy: the organization's channel list includes NapCat — on that plan, sessions "
                + "need no preview option"
        case .channelsNotEnabled:
            text = "Claude Code policy: channels turned off — on an organization plan, no session can reach NapCat"
        case .unreadable:
            text = "Claude Code policy: unclear to NapCat — \(optionNeeded)"
        }
        return PanelLine(text: text, severity: .nominal)
    }

    // MARK: - #303: the prompt lifetime (Settings › Claude)

    /// The popup's leading label, under Remote approvals.
    nonisolated static let promptLifetimeLabel = "Prompt lifetime:"

    /// The popup's VoiceOver name; its value is the selected row's text.
    nonisolated static let promptLifetimeAccessibilityLabel = "Prompt lifetime"

    /// Under the popup: what the lifetime bounds, and that a change applies
    /// to prompts that arrive after it. Plain text, no severity: the row is
    /// a stored preference, true whether or not the switch is on.
    nonisolated static let promptLifetimeCaption = "How long a prompt sent to your iPhone can be answered there. "
        + "After that, only this Mac can answer it. A change applies to prompts that arrive from now on."

    /// A choice as the popup shows it, in whole minutes: "30 minutes" (every
    /// choice is five minutes or more). Each choice gets its own text (a
    /// popup merges rows with the same title).
    nonisolated static func promptLifetimeText(seconds: Int) -> String {
        "\(seconds / 60) minutes"
    }

    // MARK: - Issue #34: the run-floor group of the ntfy settings editor

    /// The "Session alerts" group's title in the "ntfy settings…" editor —
    /// the same name as the panel row it configures. The group holds ONE
    /// popup of preset floors for `finishAlertMinimumRunSeconds`; it never
    /// appears in the panel itself.
    nonisolated static let sessionAlertsFloorGroupTitle = "Session alerts"

    /// The popup's leading label: its VoiceOver name's own words (issue
    /// #242 — the old "Only alert for runs longer than:" could not lead
    /// into "Immediately").
    nonisolated static let sessionAlertsFloorLabel = "Minimum run before alerting:"

    /// The popup's VoiceOver name; its value is the selected row's text.
    nonisolated static let sessionAlertsFloorAccessibilityLabel = "Minimum run before alerting"

    /// Under the popup, small and secondary: what the floor shown does. Any
    /// floor above 0 keeps the original words. "Immediately" (issue #242)
    /// says that nothing is too short to alert, and the one limit that
    /// remains: the watcher reads the marker folder only once it has been
    /// quiet for the debounce (`FinishAlertTuning.debounceSeconds`), so a run
    /// or wait over within it may never be seen.
    nonisolated static func sessionAlertsFloorCaption(seconds: Int) -> String {
        guard seconds == FinishAlertTuning.immediatelySeconds else { return "Shorter runs finish silently." }
        return "Every finish and wait alerts. One that's over within about "
            + "\(Int(FinishAlertTuning.debounceSeconds)) seconds can be missed."
    }

    // MARK: - Project names in alerts (Settings › Alerts, "Session alerts")

    /// The switch's title: also its VoiceOver name.
    nonisolated static let projectNamesTitle = "Project names in alerts"

    /// Under the switch: what a session alert then says, and who can read it.
    /// Plain text, no severity: true whether or not the switch is on.
    nonisolated static let projectNamesHint =
        "When on, a session alert can also name its project: the last part of the session's folder name. "
        + "The name can be read wherever the alert is: on your iPhone's lock screen, in your iCloud alert records, "
        + "which Apple can read, and on your ntfy topic, which the ntfy server and anyone who knows the topic can read."

    /// The popup's preset floors in seconds, ascending: "Immediately" (0,
    /// issue #242), both clamp bounds and the 60 s default (pre-selected
    /// while nothing is stored). There is no reset row — "1 minute" is the
    /// default.
    nonisolated static let sessionAlertsFloorPresets = [FinishAlertTuning.immediatelySeconds, 30, 60, 120, 300, 600]

    /// The popup's rows for a (clamped) floor: the presets, plus — only when
    /// the floor is not one of them, e.g. 90 set with `defaults write` — ONE
    /// extra row for it, in order. Opening the editor shows a stored value as
    /// it is instead of snapping it to a preset; only a Save of a different
    /// choice writes the key.
    nonisolated static func sessionAlertsFloorChoices(seconds: Int) -> [Int] {
        guard !sessionAlertsFloorPresets.contains(seconds) else { return sessionAlertsFloorPresets }
        return (sessionAlertsFloorPresets + [seconds]).sorted()
    }

    /// A floor as the popup shows it: "Immediately" for no floor (issue
    /// #242), else a formatted duration, never raw seconds above 59 — "30
    /// seconds", "1 minute", "10 minutes", "1 min 30 s". Each floor gets its
    /// own text (a popup merges rows with the same title).
    nonisolated static func sessionAlertsFloorText(seconds: Int) -> String {
        if seconds == FinishAlertTuning.immediatelySeconds { return "Immediately" }
        let minutes = seconds / 60
        let rest = seconds % 60
        if minutes == 0 { return rest == 1 ? "1 second" : "\(rest) seconds" }
        if rest == 0 { return minutes == 1 ? "1 minute" : "\(minutes) minutes" }
        return "\(minutes) min \(rest) s"
    }

    // MARK: - Panel tiers + severity (UI redesign 2026-10-18)

    /// THE IRON RULE, in one place: a line whose home is a Settings pane
    /// stays ONLY there while it is nominal. Anything else — error, setup
    /// required, send failed, hook missing, an armed downgrade — renders at
    /// top level in the panel too, exactly once (Panel 2.0 slice P: below the
    /// cards). Settings may hold settings, never a problem's only home.
    nonisolated static func placement(ofSettingsLine severity: PanelSeverity) -> PanelTier {
        severity == .nominal ? .settings : .topLevel
    }

    /// A badge's severity: the worst of the given severities.
    nonisolated static func worstSeverity(_ severities: [PanelSeverity]) -> PanelSeverity {
        severities.max() ?? .nominal
    }

    /// Leading icon for a non-nominal line (icon + text, never color alone);
    /// nil for nominal lines.
    nonisolated static func severitySymbol(_ severity: PanelSeverity) -> String? {
        switch severity {
        case .nominal: return nil
        case .info: return PanelSymbol.info
        case .warning: return PanelSymbol.warning
        case .error: return PanelSymbol.error
        }
    }

    /// VoiceOver prefix — the icon is decorative, so the meaning is spoken.
    nonisolated static func severityAccessibilityPrefix(_ severity: PanelSeverity) -> String? {
        switch severity {
        case .nominal: return nil
        case .info: return "Note"
        case .warning: return "Warning"
        case .error: return "Error"
        }
    }

    /// Unreadable sleep state is a warning (never a silent "off").
    nonisolated static func stayAwakeCaption(forObserved observed: Bool?) -> PanelLine? {
        stayAwakeToggle(forObserved: observed).caption.map { PanelLine(text: $0, severity: .warning) }
    }

    /// Owner ruling (e): the transient acknowledgment under a flipped-ON
    /// switch that pmset has not confirmed within the hold.
    nonisolated static let stayAwakeTurningOnText = "Turning on…"

    /// How the turn-on phase moves. A flip starts the hold from idle; the hold
    /// elapsing unconfirmed shows the caption; an observed ON (the confirm)
    /// clears it, as does the menu opening. An observed OFF or unreadable state
    /// changes nothing: the command may still be running.
    nonisolated static func stayAwakeTurnOnPhase(_ phase: StayAwakeTurnOnPhase,
                                                 on event: StayAwakeTurnOnEvent) -> StayAwakeTurnOnPhase {
        switch (phase, event) {
        case (.idle, .flippedOn):
            return .waiting
        case (.waiting, .holdElapsed):
            return .showing
        case (_, .observed(true)), (_, .panelOpened):
            return .idle
        default:
            return phase
        }
    }

    /// The Stay Awake row's caption slot. Precedence: the unreadable-state
    /// warning, then "Turning on…" (nominal: the panel's quiet caption style,
    /// shown while the hold has run out unconfirmed), then nothing.
    nonisolated static func stayAwakeSlot(observed: Bool?, turnOn: StayAwakeTurnOnPhase) -> PanelLine? {
        if let unreadable = stayAwakeCaption(forObserved: observed) { return unreadable }
        guard turnOn == .showing, observed != true else { return nil }
        return PanelLine(text: stayAwakeTurningOnText, severity: .nominal)
    }

    /// Lock Screen availability as a Settings-home line (Settings › General)
    /// since the button became an icon: nominal while the lock entry point
    /// resolved; the disabled-lock explanation is a warning (the button
    /// cannot work), so it surfaces in the panel too.
    nonisolated static func lockScreenStatus(available: Bool) -> PanelLine {
        if let caption = lockScreenPresentation(available: available).caption {
            return PanelLine(text: caption, severity: .warning)
        }
        return PanelLine(text: "Lock Screen: available — locks and turns the display off; the Mac keeps running",
                         severity: .nominal)
    }

    // MARK: Locking when the lid closes (#309)

    /// Settings › General › Lock Screen: the switch's title and caption.
    nonisolated static let lidCloseLockTitle = "Lock when the lid closes"
    nonisolated static let lidCloseLockCaption =
        "With Stay Awake on and no other display connected, closing the lid locks your Mac and turns its display off, like the lock icon; so does disconnecting the last other display while the lid is closed. Your Mac keeps running."
    /// The line while the lid could not be watched.
    nonisolated static let lidCloseLockSignalFailedText =
        "Lock when the lid closes isn't working — watching the lid or displays failed. Quit and reopen NapCat."

    /// `Lid lock failed 5m ago — …`.
    nonisolated static func lidCloseLockFailedText(when: String) -> String {
        "Lid lock failed \(when) — your Mac stayed unlocked. Lock it with the lock icon or ⌃⌘Q."
    }

    /// The lid-close lock's line, a Settings-home line with its top-level
    /// twin: a lock that was not confirmed is an error (it says when); else
    /// a lid that could not be watched is a warning; else nothing. Never
    /// nominal or info: no line ever says a lock happened.
    nonisolated static func lidCloseLockStatus(failureAt: Double?, signalFailed: Bool, now: Double) -> PanelLine? {
        if let failureAt {
            let when = ClaudeActivityPolicy.relativeTime(seconds: Int(max(0, now - failureAt)))
            return PanelLine(text: lidCloseLockFailedText(when: when), severity: .error)
        }
        if signalFailed {
            return PanelLine(text: lidCloseLockSignalFailedText, severity: .warning)
        }
        return nil
    }

    /// The line's severity for the gear badge — the line's own, which does
    /// not depend on the time.
    nonisolated static func lidCloseLockSeverity(failureAt: Double?, signalFailed: Bool) -> PanelSeverity {
        lidCloseLockStatus(failureAt: failureAt, signalFailed: signalFailed, now: failureAt ?? 0)?.severity ?? .nominal
    }

    /// Charge-limit message with severity: a write/verify error is an error,
    /// missing setup is a warning, Intel (permanently unsupported) is info —
    /// calm, never the error treatment; "charging normally" / "paused at the
    /// limit" are nominal. An OS without charge-control keys (#58) has no
    /// caption at all — its row is hidden (#84) — so it never reaches the
    /// switch.
    nonisolated static func chargeLimitCaption(for state: ChargeLimitFeatureState) -> PanelLine? {
        guard let text = featureMessage(for: state) else { return nil }
        let severity: PanelSeverity
        switch state {
        case .error: severity = .error
        case .setupRequired: severity = .warning
        case .notSupported: severity = .info
        case .hidden, .off, .controlUnavailable, .active, .paused: severity = .nominal
        }
        return PanelLine(text: text, severity: severity)
    }

    /// Compact trailing value for rows that do not show `limitLabel`.
    nonisolated static func chargeLimitValueText(limit: Int) -> String {
        limit >= 100 ? "No limit" : "\(limit)%"
    }

    /// Waiting-for-approval and not-found both need the user — warnings, so
    /// the Launch at Login row surfaces in the panel while either is showing.
    nonisolated static func launchAtLoginCaption(for status: SMAppService.Status) -> PanelLine? {
        launchAtLoginPresentation(for: status).caption.map { PanelLine(text: $0, severity: .warning) }
    }
}
