// AppKit, not Foundation: an explicit `import Foundation` next to `import
// Testing` triggers the _Testing_Foundation cross-import overlay, which the
// CLT frameworks dir does not ship.
import AppKit
import CloudKit
import Testing
@testable import NapCat

/// #142: iCloud refuses a phone alert because the account's storage is full.
/// The panel and Settings › Alerts then show one line that says so and what
/// ntfy did with that alert, Settings adds the way out, and the next alert
/// iCloud accepts clears both. Fakes only: no container, no network.
@MainActor
struct PhoneStorageFullTests {
    nonisolated static let now = 1_800_000_000.0
    nonisolated static let full = MessageSendOutcome.sendFailed(CloudKitMessageSender.quotaExceededText)
    nonisolated static let hint =
        "To get phone alerts through iCloud again, free up space in iCloud or upgrade your iCloud plan."

    // MARK: - The words

    struct WordsRow: CustomTestStringConvertible, Sendable {
        let name: String
        let fallback: MessageSendOutcome?
        let text: String
        var testDescription: String { name }
    }

    nonisolated static let wordsRows: [WordsRow] = [
        WordsRow(name: "ntfy accepted it", fallback: .accepted,
                 text: "Phone alert: refused 2m ago — iCloud storage is full; the alert went out over ntfy"),
        WordsRow(name: "ntfy has not answered yet", fallback: nil,
                 text: "Phone alert: refused 2m ago — iCloud storage is full; trying ntfy instead"),
        WordsRow(name: "ntfy's server refused it", fallback: .rejected(403),
                 text: "Phone alert: refused 2m ago — iCloud storage is full; ntfy did not take the alert either"),
        WordsRow(name: "it never left for ntfy", fallback: .sendFailed("this Mac had no internet connection"),
                 text: "Phone alert: refused 2m ago — iCloud storage is full; ntfy did not take the alert either"),
        WordsRow(name: "ntfy gave no answer", fallback: .timedOutUnconfirmed,
                 text: "Phone alert: refused 2m ago — iCloud storage is full; ntfy did not confirm the alert"),
    ]

    /// Icon and text at the lane's own failure severity, spoken with its
    /// prefix; and only an alert ntfy accepted is said to have gone out.
    @Test(arguments: wordsRows)
    func theLineSaysWhatNtfyDidWithTheAlert(_ row: WordsRow) throws {
        let line = try #require(MenuStateModel.phoneAlertLine(enabled: true, available: true, outcome: Self.full,
                                                              at: Self.now - 120, now: Self.now, fallback: row.fallback))
        #expect(line == PanelLine(text: row.text, severity: .warning))
        #expect(MenuStateModel.phoneAlertSeverity(enabled: true, available: true, outcome: Self.full, at: Self.now - 120)
                == .warning, "the gear badge agrees")
        #expect(MenuStateModel.placement(ofSettingsLine: line.severity) == .topLevel)
        #expect(MenuStateModel.severitySymbol(line.severity) != nil, "never color alone")
        #expect(PanelSeverityTint.spoken(line) == "Warning: " + row.text)
        #expect(line.text.contains("went out") == (row.fallback == .accepted))
    }

    struct HintRow: CustomTestStringConvertible, Sendable {
        let name: String
        var enabled = true
        var available = true
        var outcome: MessageSendOutcome? = PhoneStorageFullTests.full
        var at: Double? = PhoneStorageFullTests.now
        let shows: Bool
        var testDescription: String { name }
    }

    nonisolated static let hintRows: [HintRow] = [
        HintRow(name: "storage full", shows: true),
        HintRow(name: "switched off", enabled: false, shows: false),
        HintRow(name: "a build without iCloud", available: false, shows: false),
        HintRow(name: "no time", at: nil, shows: false),
        HintRow(name: "nothing yet", outcome: nil, at: nil, shows: false),
        HintRow(name: "accepted", outcome: .accepted, shows: false),
        HintRow(name: "unconfirmed", outcome: .timedOutUnconfirmed, shows: false),
        HintRow(name: "refused by a server", outcome: .rejected(403), shows: false),
        HintRow(name: "another failure", outcome: .sendFailed(CloudKitMessageSender.serverRejectedText), shows: false),
    ]

    /// The hint and the storage line come and go together.
    @Test(arguments: hintRows)
    func theHintGoesWithTheStorageLine(_ row: HintRow) {
        let hint = MenuStateModel.phoneAlertHint(enabled: row.enabled, available: row.available,
                                                 outcome: row.outcome, at: row.at)
        #expect(hint == (row.shows ? Self.hint : nil))
        let line = MenuStateModel.phoneAlertLine(enabled: row.enabled, available: row.available,
                                                 outcome: row.outcome, at: row.at, now: Self.now, fallback: .accepted)
        #expect((line?.text.contains("iCloud storage is full") ?? false) == row.shows)
    }

    // MARK: - The reason

    /// Over every CloudKit code, in each form the sender can receive it: only
    /// `quotaExceeded` reads as a full account.
    @Test func onlyTheQuotaCodeReadsAsAFullAccount() {
        var checked = 0
        for raw in 0...64 {
            guard let code = CKError.Code(rawValue: raw), CloudKitMessageSender.codeName(code) != nil else { continue }
            checked += 1
            let error: NSError = CloudKitMessageSenderTests.ck(code)
            let outcomes: [(form: String, outcome: MessageSendOutcome?)] = [
                ("the whole request", CloudKitMessageSender.classifySave(error)),
                ("one record of a partial failure",
                 CloudKitMessageSender.classifySave(CloudKitMessageSenderTests.partial([error]))),
                ("the record's own result", CloudKitMessageSender.classifySave(CloudKitRecordRefusal(error: error))),
                ("the account check", CloudKitMessageSender.accountRefusal(status: .available, error: error)),
            ]
            for (form, outcome) in outcomes {
                let isFull: Bool = outcome.map(CloudKitMessageSender.isStorageFull) ?? false
                #expect(isFull == (code == .quotaExceeded), "code \(raw), \(form)")
            }
        }
        #expect(checked >= 35, "vacuity: the CloudKit code space was enumerated")
        for outcome: MessageSendOutcome in [.accepted, .timedOutUnconfirmed, .rejected(25),
                                            .sendFailed(CompositeMessageSender.busyLaneText)] {
            #expect(!CloudKitMessageSender.isStorageFull(outcome), "\(outcome)")
        }
    }

    // MARK: - Through the model

    struct Rig {
        let lid: LidGuardHarness
        let defaults: ScratchDefaults
        let phone: ScriptedSender
        let ntfy: ScriptedSender
        let model: MenuStateModel

        /// One test message, iCloud's answer, then ntfy's when it is asked.
        @MainActor func send(iCloud: MessageSendOutcome, ntfy answer: MessageSendOutcome? = nil) {
            lid.controller.sendTestMessage()
            phone.release(iCloud)
            if let answer { ntfy.release(answer) }
            model.refresh()
        }

        @MainActor var line: PanelLine? { model.phoneAlertStatus(now: PhoneStorageFullTests.now) }

        /// Settings › Alerts' History, from the phone's line on.
        @MainActor var history: [SettingsRow] {
            let sections = model.alertsPane(now: PhoneStorageFullTests.now).sections
            return Array(sections.first { $0.title == "History" }?.rows.dropFirst() ?? [])
        }
    }

    /// An armed lid guard whose sender is a composite over two transports
    /// that answer when told to, and the model the way the app builds it.
    private func withRig(phone sender: (any MessageSender)? = nil, _ body: (Rig) throws -> Void) throws {
        let defaults = ScratchDefaults()
        defer { defaults.discard() }
        defaults.set(true, forKey: DefaultsKey.phoneTransportEnabled)
        let log = TransportLog()
        let phone = ScriptedSender("phone", log: log)
        let ntfy = ScriptedSender("ntfy", log: log)
        phone.hold()
        ntfy.hold()
        let composite = CompositeMessageSender(ntfy: ntfy, phone: sender ?? phone, defaults: defaults,
                                               isEntitled: { true }, now: { Self.now })
        let lid = LidGuardHarness(defaults: defaults, sender: composite)
        lid.arm()
        try body(Rig(lid: lid, defaults: defaults, phone: phone, ntfy: ntfy,
                     model: Self.model(defaults: defaults, lid: lid, composite: composite)))
    }

    private static func model(defaults: UserDefaults, lid: LidGuardHarness,
                              composite: CompositeMessageSender) -> MenuStateModel {
        let power = DebugPowerSimulator(batteryPercent: 80, adapterConnected: true)
        return MenuStateModel(power: power, sleep: SleepStateController(),
                              limiter: ChargeLimiter(power: power, isAppleSilicon: true, defaults: defaults),
                              screenLock: ScreenLockController(), lidGuard: lid.controller, phoneTransport: composite)
    }

    nonisolated static func refused(_ ending: String) -> PanelLine {
        PanelLine(text: "Phone alert: refused just now — iCloud storage is full; " + ending, severity: .warning)
    }

    /// Settings shows the panel's own line and the hint under it; each step
    /// of the alert moves both; the next alert iCloud accepts clears both.
    @Test func thePanelAndSettingsShowOneLineUntilICloudAcceptsAnAlert() throws {
        try withRig { rig in
            rig.send(iCloud: Self.full)
            #expect(rig.line == Self.refused("trying ntfy instead"))
            #expect(rig.history == [.line(Self.refused("trying ntfy instead")), .note(Self.hint)])

            rig.ntfy.release(.accepted)
            rig.model.refresh()
            #expect(rig.line == Self.refused("the alert went out over ntfy"))
            #expect(rig.history == [.line(Self.refused("the alert went out over ntfy")), .note(Self.hint)])
            #expect(rig.model.settingsBadge >= .warning)

            rig.send(iCloud: Self.full)
            #expect(rig.line == Self.refused("trying ntfy instead"), "a new alert starts without the last one's answer")
            rig.ntfy.release(.rejected(403))
            rig.model.refresh()
            #expect(rig.line == Self.refused("ntfy did not take the alert either"))
            #expect(rig.history == [.line(Self.refused("ntfy did not take the alert either")), .note(Self.hint)])

            rig.send(iCloud: .accepted)
            let accepted = PanelLine(text: "Phone alert: accepted by iCloud just now", severity: .nominal)
            #expect(rig.line == accepted, "nominal: gone from the panel")
            #expect(rig.history == [.line(accepted)], "and the hint with it")
        }
    }

    /// Every alert still asks iCloud first, whatever it answered before.
    @Test func aFullICloudIsStillAskedFirst() throws {
        try withRig { rig in
            for sent in 1...3 {
                rig.send(iCloud: Self.full, ntfy: .accepted)
                #expect(rig.phone.sends.count == sent && rig.ntfy.sends.count == sent)
            }
        }
    }

    /// Any other failure after it shows its own line, whatever ntfy answered,
    /// without the hint.
    @Test func anotherFailureShowsItsOwnLine() throws {
        try withRig { rig in
            let failed = PanelLine(text: "Phone alert: failed just now — iCloud could not be reached; "
                                       + "ntfy was used instead", severity: .warning)
            for answer: MessageSendOutcome in [.accepted, .rejected(403)] {
                rig.send(iCloud: Self.full, ntfy: .accepted)
                rig.send(iCloud: .sendFailed(CloudKitMessageSender.unreachableText), ntfy: answer)
                #expect(rig.line == failed, "\(answer)")
                #expect(rig.history == [.line(failed)], "\(answer)")
            }
            rig.send(iCloud: .timedOutUnconfirmed)
            #expect(rig.line?.text == "Phone alert: unconfirmed just now — it may still reach your phone")
            #expect(rig.history.count == 1)
        }
    }

    /// With ntfy no longer set up nothing more is tried anywhere, and the
    /// line still tells only what became of the alert that was.
    @Test func withoutNtfyTheLinePromisesNoComingAlert() throws {
        try withRig { rig in
            rig.send(iCloud: Self.full, ntfy: .accepted)
            rig.lid.controller.setTopic("")
            rig.lid.controller.sendTestMessage()
            rig.model.refresh()
            #expect(rig.phone.sends.count == 1 && rig.ntfy.sends.count == 1, "no topic: no alert is tried at all")
            #expect(rig.line == Self.refused("the alert went out over ntfy"))
            #expect(rig.model.lidStatus == PanelLine(text: "Not armed — set an ntfy topic in Settings", severity: .warning),
                    "the missing topic has its own line")
        }
    }

    /// The lane's last send is kept in memory: a relaunch starts with none,
    /// and the next refusal brings the line back.
    @Test func aRelaunchStartsWithoutTheLine() throws {
        try withRig { rig in
            rig.send(iCloud: Self.full, ntfy: .accepted)
            let phone = ScriptedSender("phone", log: TransportLog(), outcome: Self.full)
            let relaunched = CompositeMessageSender(ntfy: ScriptedSender("ntfy", log: TransportLog()), phone: phone,
                                                    defaults: ScratchDefaults(over: rig.defaults),
                                                    isEntitled: { true }, now: { Self.now })
            let model = Self.model(defaults: rig.defaults, lid: rig.lid, composite: relaunched)
            #expect(model.phoneAlertStatus(now: Self.now)
                    == PanelLine(text: "Phone alert: none since NapCat started", severity: .nominal))
            #expect(model.phoneAlertHint == nil)
            relaunched.send(.test, to: CompositeMessageSenderTests.destination,
                            at: CompositeMessageSenderTests.firedAt) { _ in }
            model.refresh()
            #expect(model.phoneAlertStatus(now: Self.now) == Self.refused("the alert went out over ntfy"))
        }
    }

    /// The real CloudKit sender on its real save operation, in each form
    /// iCloud's refusal arrives.
    @Test func everyFormOfTheRefusalReachesTheLine() throws {
        let quota: NSError = CloudKitMessageSenderTests.ck(.quotaExceeded)
        let forms: [(name: String, steps: [OperationDrivenStore.Step])] = [
            ("the record's own result in a successful batch", [.recordFailed(quota), .batchSucceeded]),
            ("the record's own result in a partial failure",
             [.recordFailed(quota), .batchFailed(CloudKitMessageSenderTests.partial([quota]))]),
            ("the whole request", [.batchFailed(quota)]),
        ]
        for (name, steps) in forms {
            let sender = CloudKitRecordResultTests.cloudKitSender(steps)
            try withRig(phone: sender) { rig in
                rig.lid.controller.sendTestMessage()
                rig.ntfy.release(.accepted)
                rig.model.refresh()
                #expect(rig.line == Self.refused("the alert went out over ntfy"), "\(name)")
                #expect(rig.history.last == .note(Self.hint), "\(name)")
            }
        }
    }
}
